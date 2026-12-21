import Foundation
import AppKit
import ApplicationServices
import Compression

@MainActor
public final class MusicNowPlayingService {
    /// Dedicated background serial queue so NSAppleScript IPC never stalls the UI main thread.
    private static let appleScriptQueue = DispatchQueue(label: "com.auranotch.applescript", qos: .utility)

    private let synth = AmbientAudioSynthesizer()
    public private(set) var currentPreset: AmbientSoundscapePreset = .midnightRain
    public private(set) var track: NowPlayingTrack
    private var customLyricsOverride: [LyricLine]? = nil
    private var externalPollTickCounter: Int = 0
    private var isPollingExternalApp: Bool = false
    private var lyricsCache: [String: [LyricLine]] = [:]
    private var failedLyricsQueries: Set<String> = []
    private var inflightLyricsQueries: Set<String> = []
    private var lastSodaTrackId: String? = nil
    private var lastSodaSavedAtMs: Int64 = 0
    private var lastSodaQueueModDate: Date? = nil
    private var lastSodaEntriesModDate: Date? = nil
    private var lastSodaHasSyncedLyrics: Bool = false
    private var lastSodaAXElapsed: Double? = nil
    private var sodaAXStaleTicks: Int = 0
    private var sodaAXPendingResumeElapsed: Double? = nil
    private var lastOnExternalTrackUpdate: (@MainActor (NowPlayingTrack) -> Void)? = nil
    private var playbackAnchorDate: Date? = nil
    private var playbackAnchorElapsed: Double = 0.0
    private var lastReportedLyricIndex: Int = -1
    /// Empirical QueueCache write-to-audio lead compensation for 汽水音乐 (~0.52s measured on macOS 15.4).
    public nonisolated static let sodaFlushLeadCompensationSeconds: Double = 0.55

    /// Whether AuraNotch has been granted macOS Accessibility permission (used for live 汽水音乐 progress sync).
    public static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Prompts macOS to display the Accessibility permission dialog and opens System Settings -> Accessibility.
    public static func requestAccessibilityPermission() {
        let promptKey = "AXTrustedCheckOptionPrompt" as CFString
        let options = [promptKey: kCFBooleanTrue!] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Exposes real-time synthesized RMS spectrum bars when the built-in ambient engine is playing.
    public func sampleLiveSpectrumBars() -> [Double]? {
        synth.sampleSpectrumBars()
    }

    public init() {
        let initialPreset = AmbientSoundscapePreset.midnightRain
        self.track = NowPlayingTrack(
            title: initialPreset.title,
            artist: initialPreset.artist,
            album: "AuraNotch 流光声域",
            durationSeconds: 42.0,
            elapsedSeconds: 0.0,
            isPlaying: false,
            sourceName: "内置心流声场",
            accentHex: initialPreset.accentHex,
            lyrics: LRCParser.parse(initialPreset.defaultLyricsLRC)
        )
    }

    public func selectPreset(_ preset: AmbientSoundscapePreset, autoPlay: Bool = true) {
        currentPreset = preset
        customLyricsOverride = nil
        let parsedLyrics = LRCParser.parse(preset.defaultLyricsLRC)
        track = NowPlayingTrack(
            title: preset.title,
            artist: preset.artist,
            album: "AuraNotch 流光声域",
            durationSeconds: 42.0,
            elapsedSeconds: 0.0,
            isPlaying: autoPlay,
            sourceName: "内置心流声场",
            accentHex: preset.accentHex,
            lyrics: parsedLyrics
        )
        if autoPlay {
            synth.start(preset: preset)
            anchorPlaybackClock(elapsed: 0.0, at: Date())
        } else {
            synth.stop()
            clearPlaybackClock(preservingElapsed: 0.0)
        }
    }

    public func togglePlayPause(preferredSource: MusicPlayerSource) {
        if track.sourceName == "Apple Music" {
            runAppleScriptSilently("tell application \"Music\" to playpause")
            track.isPlaying.toggle()
            if track.isPlaying {
                anchorPlaybackClock(elapsed: track.elapsedSeconds, at: Date())
            } else {
                clearPlaybackClock(preservingElapsed: track.elapsedSeconds)
            }
            return
        } else if track.sourceName == "Spotify" {
            runAppleScriptSilently("tell application \"Spotify\" to playpause")
            track.isPlaying.toggle()
            if track.isPlaying {
                anchorPlaybackClock(elapsed: track.elapsedSeconds, at: Date())
            } else {
                clearPlaybackClock(preservingElapsed: track.elapsedSeconds)
            }
            return
        } else if track.sourceName == "汽水音乐" {
            syncPlaybackClock(now: Date())
            track.isPlaying.toggle()
            if track.isPlaying {
                anchorPlaybackClock(elapsed: track.elapsedSeconds, at: Date())
            } else {
                clearPlaybackClock(preservingElapsed: track.elapsedSeconds)
            }
            return
        }

        if track.isPlaying {
            syncPlaybackClock(now: Date())
            synth.stop()
            track.isPlaying = false
            clearPlaybackClock(preservingElapsed: track.elapsedSeconds)
        } else {
            synth.start(preset: currentPreset)
            track.isPlaying = true
            anchorPlaybackClock(elapsed: track.elapsedSeconds, at: Date())
        }
    }

    public func nextTrack() {
        if track.sourceName == "Apple Music" {
            runAppleScriptSilently("tell application \"Music\" to next track")
            return
        } else if track.sourceName == "Spotify" {
            runAppleScriptSilently("tell application \"Spotify\" to next track")
            return
        } else if track.sourceName == "汽水音乐" {
            // Soda Music has no AppleScript interface; do not fall through and launch ambient white noise over it
            return
        }

        let all = AmbientSoundscapePreset.allCases
        if let idx = all.firstIndex(of: currentPreset) {
            let next = all[(idx + 1) % all.count]
            selectPreset(next, autoPlay: track.isPlaying)
        }
    }

    public func previousTrack() {
        if track.sourceName == "Apple Music" {
            runAppleScriptSilently("tell application \"Music\" to previous track")
            return
        } else if track.sourceName == "Spotify" {
            runAppleScriptSilently("tell application \"Spotify\" to previous track")
            return
        } else if track.sourceName == "汽水音乐" {
            // Soda Music has no AppleScript interface; do not fall through and launch ambient white noise over it
            return
        }

        let all = AmbientSoundscapePreset.allCases
        if let idx = all.firstIndex(of: currentPreset) {
            let prev = all[(idx - 1 + all.count) % all.count]
            selectPreset(prev, autoPlay: track.isPlaying)
        }
    }

    public func setVolume(_ volume: Float) {
        synth.volume = max(0.0, min(1.0, volume))
    }

    public func updateCustomLyrics(_ rawLRC: String) {
        let parsed = LRCParser.parse(rawLRC)
        if !parsed.isEmpty {
            customLyricsOverride = parsed
            track.lyrics = parsed
        }
    }

    /// Releases cached lyrics for non-active tracks and resets negative-cache entries under memory pressure or manual cleanup.
    public func trimMemoryCaches() {
        let activeKey = "\(track.artist):::\(track.title)"
        if let activeLyrics = lyricsCache[activeKey] {
            lyricsCache = [activeKey: activeLyrics]
        } else {
            lyricsCache.removeAll(keepingCapacity: false)
        }
        failedLyricsQueries.removeAll(keepingCapacity: false)
    }

    public func tick(deltaSeconds: Double, preferredSource: MusicPlayerSource, onExternalTrackUpdate: (@MainActor (NowPlayingTrack) -> Void)? = nil) {
        if let onExternalTrackUpdate {
            lastOnExternalTrackUpdate = onExternalTrackUpdate
        }
        externalPollTickCounter += 1
        let supportsExternal = preferredSource == .autoDetect || preferredSource == .appleMusic || preferredSource == .spotify || preferredSource == .sodaMusic
        if !synth.isRunning && !isPollingExternalApp && supportsExternal {
            let shouldPollAppleScript = (externalPollTickCounter == 1 || externalPollTickCounter % 3 == 0)
            let runningApps = NSWorkspace.shared.runningApplications
            let runningBundleIds = Set(runningApps.compactMap { $0.bundleIdentifier })
            let isAppleMusicRunning = runningBundleIds.contains("com.apple.Music")
            let isSpotifyRunning = runningBundleIds.contains("com.spotify.client")
            let checkAppleMusic = shouldPollAppleScript && (preferredSource == .autoDetect || preferredSource == .appleMusic) && isAppleMusicRunning
            let checkSpotify = shouldPollAppleScript && (preferredSource == .autoDetect || preferredSource == .spotify) && isSpotifyRunning
            let sodaApp = (preferredSource == .autoDetect || preferredSource == .sodaMusic)
                ? runningApps.first(where: { $0.bundleIdentifier == "com.soda.music" })
                : nil
            // Do not let background Soda Music hijack an actively playing Apple Music / Spotify session in autoDetect mode
            let externalAppleOrSpotifyActive = preferredSource == .autoDetect
                && track.isPlaying
                && ((track.sourceName == "Apple Music" && isAppleMusicRunning) || (track.sourceName == "Spotify" && isSpotifyRunning))
            let checkSodaMusic = sodaApp != nil && !externalAppleOrSpotifyActive
            let sodaPid = sodaApp?.processIdentifier ?? 0

            if !isAppleMusicRunning && track.sourceName == "Apple Music" && track.isPlaying {
                track.isPlaying = false
                clearPlaybackClock(preservingElapsed: track.elapsedSeconds)
                onExternalTrackUpdate?(track)
            }
            if !isSpotifyRunning && track.sourceName == "Spotify" && track.isPlaying {
                track.isPlaying = false
                clearPlaybackClock(preservingElapsed: track.elapsedSeconds)
                onExternalTrackUpdate?(track)
            }
            if !checkSodaMusic && sodaApp == nil && track.sourceName == "汽水音乐" && track.isPlaying {
                track.isPlaying = false
                clearPlaybackClock(preservingElapsed: track.elapsedSeconds)
                lastSodaAXElapsed = nil
                sodaAXStaleTicks = 0
                sodaAXPendingResumeElapsed = nil
                onExternalTrackUpdate?(track)
            }

            if checkAppleMusic || checkSpotify || checkSodaMusic {
                let prevSodaModDate = lastSodaQueueModDate
                let prevSodaEntriesModDate = lastSodaEntriesModDate
                let prevSodaTrackId = lastSodaTrackId
                let prevSodaHasLyrics = lastSodaHasSyncedLyrics
                isPollingExternalApp = true
                Task { [weak self] in
                    let polled = await Self.pollExternalMusicAppOffMainThread(
                        checkAppleMusic: checkAppleMusic,
                        checkSpotify: checkSpotify,
                        checkSodaMusic: checkSodaMusic,
                        sodaPid: sodaPid,
                        lastSodaQueueModDate: prevSodaModDate,
                        lastSodaEntriesModDate: prevSodaEntriesModDate,
                        lastSodaTrackId: prevSodaTrackId,
                        needsSodaLyricsRetry: prevSodaTrackId != nil && !prevSodaHasLyrics
                    )
                    await MainActor.run {
                        guard let self else { return }
                        self.isPollingExternalApp = false
                        guard !self.synth.isRunning else { return }

                        if let modDate = polled.sodaQueueModDate {
                            self.lastSodaQueueModDate = modDate
                        }
                        if let entriesModDate = polled.sodaEntriesModDate {
                            self.lastSodaEntriesModDate = entriesModDate
                        }

                        if var externalTrack = polled.track {
                            let cacheKey = "\(externalTrack.artist):::\(externalTrack.title)"

                            if let sodaId = polled.sodaTrackId {
                                let isSameSodaTrack = (self.lastSodaTrackId == sodaId && self.lastSodaSavedAtMs == polled.sodaSavedAtMs)
                                self.lastSodaTrackId = sodaId
                                self.lastSodaSavedAtMs = polled.sodaSavedAtMs

                                if let localLyrics = polled.sodaSyncedLyrics, !localLyrics.isEmpty {
                                    self.lyricsCache[cacheKey] = localLyrics
                                    self.lastSodaHasSyncedLyrics = true
                                    if self.customLyricsOverride == nil {
                                        externalTrack.lyrics = localLyrics
                                    }
                                } else if let cached = self.lyricsCache[cacheKey], !cached.isEmpty {
                                    self.lastSodaHasSyncedLyrics = true
                                    if self.customLyricsOverride == nil {
                                        externalTrack.lyrics = cached
                                    }
                                } else {
                                    self.lastSodaHasSyncedLyrics = false
                                    self.fetchOnlineLyricsIfNeeded(title: externalTrack.title, artist: externalTrack.artist, cacheKey: cacheKey)
                                }

                                if let customLyrics = self.customLyricsOverride, !customLyrics.isEmpty {
                                    externalTrack.lyrics = customLyrics
                                }

                                if isSameSodaTrack && self.track.sourceName == "汽水音乐" {
                                    if self.track.lyrics != externalTrack.lyrics && !externalTrack.lyrics.isEmpty {
                                        self.track.lyrics = externalTrack.lyrics
                                        self.lastReportedLyricIndex = -1
                                        onExternalTrackUpdate?(self.track)
                                    }
                                } else {
                                    self.lastSodaAXElapsed = nil
                                    self.sodaAXStaleTicks = 0
                                    self.sodaAXPendingResumeElapsed = nil
                                    self.track = externalTrack
                                    if let ax = polled.sodaAXProgress {
                                        if ax.durationSeconds > 10 {
                                            self.track.durationSeconds = ax.durationSeconds
                                        }
                                        self.track.elapsedSeconds = ax.elapsedSeconds
                                        self.track.isPlaying = true
                                        self.anchorPlaybackClock(elapsed: ax.elapsedSeconds + 0.15, at: Date())
                                        self.lastSodaAXElapsed = ax.elapsedSeconds
                                    } else if externalTrack.isPlaying {
                                        // Fresh QueueCache switch without AX window: anchor wall clock to savedAt
                                        let anchorDate = Date(
                                            timeIntervalSince1970: (Double(polled.sodaSavedAtMs) / 1000.0) - Self.sodaFlushLeadCompensationSeconds
                                        )
                                        self.anchorPlaybackClock(elapsed: 0.0, at: anchorDate)
                                        self.syncPlaybackClock(now: Date())
                                    } else {
                                        // Stale QueueCache (e.g. overnight resume) and no AX window: do not fabricate modulo progress
                                        self.clearPlaybackClock(preservingElapsed: 0.0)
                                    }
                                    onExternalTrackUpdate?(self.track)
                                    return
                                }
                            } else {
                                if let customLyrics = self.customLyricsOverride, !customLyrics.isEmpty {
                                    externalTrack.lyrics = customLyrics
                                } else if let cached = self.lyricsCache[cacheKey], !cached.isEmpty {
                                    externalTrack.lyrics = cached
                                } else {
                                    self.fetchOnlineLyricsIfNeeded(title: externalTrack.title, artist: externalTrack.artist, cacheKey: cacheKey)
                                }
                                self.track = externalTrack
                                self.anchorPlaybackClock(elapsed: externalTrack.elapsedSeconds, at: Date())
                                onExternalTrackUpdate?(self.track)
                                return
                            }
                        } else if shouldPollAppleScript && !checkSodaMusic && self.track.isPlaying && (self.track.sourceName == "Apple Music" || self.track.sourceName == "Spotify") {
                            self.track.isPlaying = false
                            self.clearPlaybackClock(preservingElapsed: self.track.elapsedSeconds)
                            onExternalTrackUpdate?(self.track)
                            return
                        }

                        // Apply live Accessibility progress/pause/seek alignment for 汽水音乐 when window is open
                        if checkSodaMusic, self.track.sourceName == "汽水音乐", let ax = polled.sodaAXProgress {
                            self.applySodaAccessibilityProgress(ax, onUpdate: onExternalTrackUpdate)
                        }
                    }
                }
            }
        }

        if let customLyrics = customLyricsOverride, !customLyrics.isEmpty, track.lyrics != customLyrics {
            track.lyrics = customLyrics
        }

        if track.isPlaying {
            if playbackAnchorDate != nil {
                syncPlaybackClock(now: Date())
            } else {
                track.elapsedSeconds += deltaSeconds
                if track.elapsedSeconds >= track.durationSeconds {
                    track.elapsedSeconds = track.elapsedSeconds.truncatingRemainder(dividingBy: track.durationSeconds)
                }
            }
        }
    }

    /// Sub-second wall-clock lyric precision check (called from the 0.18s visualizer timer).
    /// Returns the updated track ONLY when the active lyric line index actually changes, avoiding redundant UI redraws.
    public func advanceWallClockIfLyricLineChanged(now: Date = Date()) -> NowPlayingTrack? {
        guard track.isPlaying, playbackAnchorDate != nil, !track.lyrics.isEmpty else { return nil }
        syncPlaybackClock(now: now)
        let currentIdx = LRCParser.activeAndNextLine(
            in: track.lyrics,
            at: track.elapsedSeconds,
            loopDuration: track.durationSeconds
        ).index
        guard currentIdx != lastReportedLyricIndex else { return nil }
        lastReportedLyricIndex = currentIdx
        return track
    }

    public func anchorPlaybackClock(elapsed: Double, at date: Date) {
        playbackAnchorElapsed = max(0.0, elapsed)
        playbackAnchorDate = date
        lastReportedLyricIndex = -1
    }

    private func clearPlaybackClock(preservingElapsed elapsed: Double) {
        playbackAnchorElapsed = max(0.0, elapsed)
        playbackAnchorDate = nil
    }

    public func syncPlaybackClock(now: Date = Date()) {
        guard track.isPlaying, let anchor = playbackAnchorDate else { return }
        let total = max(0.0, playbackAnchorElapsed + max(0.0, now.timeIntervalSince(anchor)))
        let dur = max(1.0, track.durationSeconds)
        track.elapsedSeconds = total >= dur ? total.truncatingRemainder(dividingBy: dur) : total
    }

    internal func applySodaAccessibilityProgress(
        _ ax: SodaMusicLocalReader.AXProgressSnapshot,
        onUpdate: (@MainActor (NowPlayingTrack) -> Void)?
    ) {
        if ax.durationSeconds > 10 && abs(track.durationSeconds - ax.durationSeconds) > 1.0 {
            track.durationSeconds = ax.durationSeconds
        }

        let prevAX = lastSodaAXElapsed
        lastSodaAXElapsed = ax.elapsedSeconds

        if let prevAX, abs(ax.elapsedSeconds - prevAX) < 0.01 {
            sodaAXPendingResumeElapsed = nil
            sodaAXStaleTicks += 1
            // Two consecutive 1-second polls at the exact same second means 汽水音乐 is paused
            if sodaAXStaleTicks >= 2 && track.isPlaying {
                track.isPlaying = false
                track.elapsedSeconds = ax.elapsedSeconds
                clearPlaybackClock(preservingElapsed: ax.elapsedSeconds)
                onUpdate?(track)
            }
            // If frozen for 6 ticks, drop cached AX element once in case Chromium recycled the node
            if sodaAXStaleTicks == 6 {
                SodaMusicLocalReader.invalidateCachedAccessibilityNode()
            }
            return
        }

        // Timestamp moved
        sodaAXStaleTicks = 0
        let wasPaused = !track.isPlaying

        if wasPaused {
            // While paused, a single jump could be the user scrubbing the timeline rather than pressing Play.
            // Immediately sync lyrics to the scrubbed position without flipping `isPlaying = true`;
            // require a second consecutive natural forward tick (+0.2s .. +4.0s) to confirm resumed playback.
            if let pending = sodaAXPendingResumeElapsed {
                let forwardDelta = ax.elapsedSeconds - pending
                if forwardDelta >= 0.2 && forwardDelta <= 4.0 {
                    sodaAXPendingResumeElapsed = nil
                    track.isPlaying = true
                    anchorPlaybackClock(elapsed: ax.elapsedSeconds + 0.15, at: Date())
                    syncPlaybackClock(now: Date())
                    onUpdate?(track)
                    return
                }
            }
            sodaAXPendingResumeElapsed = ax.elapsedSeconds
            track.elapsedSeconds = ax.elapsedSeconds
            clearPlaybackClock(preservingElapsed: ax.elapsedSeconds)
            onUpdate?(track)
            return
        }

        sodaAXPendingResumeElapsed = nil
        syncPlaybackClock(now: Date())
        let drift = abs(ax.elapsedSeconds - track.elapsedSeconds)
        if playbackAnchorDate == nil || drift >= 1.2 {
            // Re-anchor wall clock to the live AX second (+0.15s midpoint smoothing)
            anchorPlaybackClock(elapsed: ax.elapsedSeconds + 0.15, at: Date())
            syncPlaybackClock(now: Date())
            onUpdate?(track)
        }
    }

    private func fetchOnlineLyricsIfNeeded(title: String, artist: String, cacheKey: String) {
        guard !inflightLyricsQueries.contains(cacheKey), !failedLyricsQueries.contains(cacheKey) else { return }
        inflightLyricsQueries.insert(cacheKey)

        Task { [weak self] in
            var fetchedLRC = await Self.requestLyricsFromLRCLIB(title: title, artist: artist)
            if fetchedLRC == nil {
                fetchedLRC = await Self.requestLyricsFromNetEase(title: title, artist: artist)
            }
            await MainActor.run {
                guard let self else { return }
                defer { self.inflightLyricsQueries.remove(cacheKey) }
                if let rawLRC = fetchedLRC, !rawLRC.isEmpty {
                    let parsed = LRCParser.parse(rawLRC)
                    if !parsed.isEmpty {
                        if self.lyricsCache.count >= 64, let firstKey = self.lyricsCache.keys.first {
                            self.lyricsCache.removeValue(forKey: firstKey)
                        }
                        self.lyricsCache[cacheKey] = parsed
                        if self.track.title == title && self.track.artist == artist && self.customLyricsOverride == nil {
                            self.track.lyrics = parsed
                            self.lastReportedLyricIndex = -1
                            if self.track.sourceName == "汽水音乐" {
                                self.lastSodaHasSyncedLyrics = true
                            }
                            self.lastOnExternalTrackUpdate?(self.track)
                        }
                        return
                    }
                }
                // Negative cache: prevent repeated 1s/3s network & disk storms on instrumental/unindexed songs
                if self.failedLyricsQueries.count >= 128 {
                    self.failedLyricsQueries.removeAll()
                }
                self.failedLyricsQueries.insert(cacheKey)
            }
        }
    }

    private static func requestLyricsFromLRCLIB(title: String, artist: String) async -> String? {
        var comps = URLComponents(string: "https://lrclib.net/api/get")
        comps?.queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist)
        ]
        guard let url = comps?.url else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 4.0
        req.setValue("AuraNotch/1.1 (https://github.com/wushaonan/AuraNotch)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let synced = json["syncedLyrics"] as? String, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return synced
                }
                if let plain = json["plainLyrics"] as? String, !plain.isEmpty {
                    return plain
                }
            }
        } catch {
            // Network failure or sandboxed; fall back gracefully
        }
        return nil
    }

    /// Normalizes song titles / artist names for fuzzy comparison (strips parenthetical edition tags, whitespace & punctuation).
    private nonisolated static func normalizeLyricsMatchText(_ raw: String) -> String {
        var text = raw.lowercased()
        // Strip parenthetical edition/live/version suffixes such as "(Live)", "（伴奏）", "[feat. ...]"
        if let regex = try? NSRegularExpression(pattern: #"\s*[\(\[（【][^\)\]）】]*[\)\]）】]"#) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
        }
        let scalars = text.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || ($0.value >= 0x4E00 && $0.value <= 0x9FFF) }
        return String(String.UnicodeScalarView(scalars))
    }

    /// Scores how well a NetEase Cloud Music search candidate matches the currently playing track.
    /// Returns `0` when mismatched (must be rejected to avoid caching wrong lyrics), higher scores for closer matches.
    public nonisolated static func netEaseSongMatchScore(
        candidateTitle: String,
        candidateArtists: [String],
        expectedTitle: String,
        expectedArtist: String
    ) -> Int {
        let expTitle = normalizeLyricsMatchText(expectedTitle)
        let candTitle = normalizeLyricsMatchText(candidateTitle)
        guard !expTitle.isEmpty, !candTitle.isEmpty else { return 0 }

        let titleExact = (candTitle == expTitle)
        let titleContains = !titleExact && (candTitle.contains(expTitle) || expTitle.contains(candTitle))
            && min(candTitle.count, expTitle.count) >= max(2, max(candTitle.count, expTitle.count) / 2)
        guard titleExact || titleContains else { return 0 }

        let expArtist = normalizeLyricsMatchText(expectedArtist)
        if expArtist.isEmpty {
            return titleExact ? 3 : 2
        }

        let normArtists = candidateArtists.map(normalizeLyricsMatchText).filter { !$0.isEmpty }
        guard !normArtists.isEmpty else {
            return titleExact ? 1 : 0
        }

        // Split multi-artist credits (e.g. "周杰伦 / 费玉清", "A & B") so any overlapping main artist qualifies
        let expectedTokens = expectedArtist
            .components(separatedBy: CharacterSet(charactersIn: "/,&、·+"))
            .map(normalizeLyricsMatchText)
            .filter { !$0.isEmpty }
        let artistMatched = normArtists.contains { candArt in
            candArt == expArtist
                || candArt.contains(expArtist)
                || expArtist.contains(candArt)
                || expectedTokens.contains(where: { tok in candArt == tok || candArt.contains(tok) || tok.contains(candArt) })
        }
        guard artistMatched else { return 0 }
        return titleExact ? 4 : 3
    }

    private static func requestLyricsFromNetEase(title: String, artist: String) async -> String? {
        let keyword = artist.isEmpty ? title : "\(title) \(artist)"
        var searchComps = URLComponents(string: "https://music.163.com/api/search/get")
        searchComps?.queryItems = [
            URLQueryItem(name: "s", value: keyword),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: "5")
        ]
        guard let searchURL = searchComps?.url else { return nil }

        var searchReq = URLRequest(url: searchURL)
        searchReq.timeoutInterval = 4.0
        searchReq.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        searchReq.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")

        do {
            let (searchData, searchResp) = try await URLSession.shared.data(for: searchReq)
            guard let http = searchResp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let root = try JSONSerialization.jsonObject(with: searchData) as? [String: Any],
                  let result = root["result"] as? [String: Any],
                  let songs = result["songs"] as? [[String: Any]] else {
                return nil
            }
            // Rank candidates by title + artist match score and reject mismatched covers/different songs
            let matchedSongs: [(songId: Int, score: Int)] = songs.prefix(5).compactMap { song in
                guard let songId = song["id"] as? Int,
                      let candName = song["name"] as? String else { return nil }
                let rawArtists = (song["artists"] as? [[String: Any]]) ?? (song["ar"] as? [[String: Any]]) ?? []
                let candArtists = rawArtists.compactMap { $0["name"] as? String }
                let score = netEaseSongMatchScore(
                    candidateTitle: candName,
                    candidateArtists: candArtists,
                    expectedTitle: title,
                    expectedArtist: artist
                )
                return score > 0 ? (songId, score) : nil
            }.sorted { $0.score > $1.score }

            for entry in matchedSongs.prefix(3) {
                guard let lyricURL = URL(string: "https://music.163.com/api/song/lyric?id=\(entry.songId)&lv=1") else { continue }
                var lyricReq = URLRequest(url: lyricURL)
                lyricReq.timeoutInterval = 4.0
                lyricReq.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
                lyricReq.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")

                let (lyricData, lyricResp) = try await URLSession.shared.data(for: lyricReq)
                guard let lhttp = lyricResp as? HTTPURLResponse, (200...299).contains(lhttp.statusCode),
                      let lroot = try JSONSerialization.jsonObject(with: lyricData) as? [String: Any],
                      let lrcObj = lroot["lrc"] as? [String: Any],
                      let lyricText = lrcObj["lyric"] as? String else {
                    continue
                }
                let trimmed = lyricText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
        } catch {
            // Network failure or unavailable; ignore gracefully
        }
        return nil
    }

    private struct ExternalPollResult: Sendable {
        let track: NowPlayingTrack?
        let sodaTrackId: String?
        let sodaSavedAtMs: Int64
        let sodaQueueModDate: Date?
        let sodaEntriesModDate: Date?
        let sodaSyncedLyrics: [LyricLine]?
        let sodaAXProgress: SodaMusicLocalReader.AXProgressSnapshot?

        static let empty = ExternalPollResult(track: nil, sodaTrackId: nil, sodaSavedAtMs: 0, sodaQueueModDate: nil, sodaEntriesModDate: nil, sodaSyncedLyrics: nil, sodaAXProgress: nil)
    }

    private static func pollExternalMusicAppOffMainThread(
        checkAppleMusic: Bool,
        checkSpotify: Bool,
        checkSodaMusic: Bool,
        sodaPid: pid_t,
        lastSodaQueueModDate: Date?,
        lastSodaEntriesModDate: Date?,
        lastSodaTrackId: String?,
        needsSodaLyricsRetry: Bool
    ) async -> ExternalPollResult {
        await withCheckedContinuation { continuation in
            appleScriptQueue.async {
                if checkAppleMusic {
                    let script = """
                    tell application "Music"
                        if player state is playing then
                            return (name of current track) & "|||" & (artist of current track) & "|||" & (album of current track) & "|||" & (duration of current track as string) & "|||" & (player position as string)
                        end if
                    end tell
                    return ""
                    """
                    if let out = executeAppleScriptReturningString(script), !out.isEmpty {
                        let parts = out.components(separatedBy: "|||")
                        if parts.count >= 5 {
                            let title = parts[0]
                            let artist = parts[1]
                            let album = parts[2]
                            let dur = Double(parts[3].replacingOccurrences(of: ",", with: ".")) ?? 180.0
                            let pos = Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0.0
                            let track = NowPlayingTrack(
                                title: title,
                                artist: artist,
                                album: album,
                                durationSeconds: dur,
                                elapsedSeconds: pos,
                                isPlaying: true,
                                sourceName: "Apple Music",
                                accentHex: "#FA2D48",
                                lyrics: LRCParser.parse("""
                                [00:00.00]🎵 正在播放：\(title) - \(artist)
                                [00:06.00]来自专辑《\(album)》 · Apple Music 实时同步
                                [00:12.00]流光声域已连接，尽享沉浸式律动体验
                                """)
                            )
                            continuation.resume(returning: ExternalPollResult(track: track, sodaTrackId: nil, sodaSavedAtMs: 0, sodaQueueModDate: nil, sodaEntriesModDate: nil, sodaSyncedLyrics: nil, sodaAXProgress: nil))
                            return
                        }
                    }
                }

                if checkSpotify {
                    let script = """
                    tell application "Spotify"
                        if player state is playing then
                            return (name of current track) & "|||" & (artist of current track) & "|||" & (album of current track) & "|||" & ((duration of current track) / 1000 as string) & "|||" & (player position as string)
                        end if
                    end tell
                    return ""
                    """
                    if let out = executeAppleScriptReturningString(script), !out.isEmpty {
                        let parts = out.components(separatedBy: "|||")
                        if parts.count >= 5 {
                            let title = parts[0]
                            let artist = parts[1]
                            let album = parts[2]
                            let dur = Double(parts[3].replacingOccurrences(of: ",", with: ".")) ?? 180.0
                            let pos = Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0.0
                            let track = NowPlayingTrack(
                                title: title,
                                artist: artist,
                                album: album,
                                durationSeconds: dur,
                                elapsedSeconds: pos,
                                isPlaying: true,
                                sourceName: "Spotify",
                                accentHex: "#1DB954",
                                lyrics: LRCParser.parse("""
                                [00:00.00]🎧 Spotify 正在播放：\(title)
                                [00:06.00]歌手：\(artist) · 专辑《\(album)》
                                [00:12.00]AuraNotch 流光声域实时歌词同步中
                                """)
                            )
                            continuation.resume(returning: ExternalPollResult(track: track, sodaTrackId: nil, sodaSavedAtMs: 0, sodaQueueModDate: nil, sodaEntriesModDate: nil, sodaSyncedLyrics: nil, sodaAXProgress: nil))
                            return
                        }
                    }
                }

                if checkSodaMusic {
                    let axProgress = sodaPid > 0 ? SodaMusicLocalReader.readLiveProgressViaAccessibility(pid: sodaPid) : nil
                    if let sodaResult = pollSodaMusicLocalCache(
                        lastQueueModDate: lastSodaQueueModDate,
                        lastEntriesModDate: lastSodaEntriesModDate,
                        lastTrackId: lastSodaTrackId,
                        needsLyricsRetry: needsSodaLyricsRetry,
                        axProgress: axProgress
                    ) {
                        continuation.resume(returning: sodaResult)
                        return
                    }
                    if let axProgress {
                        continuation.resume(returning: ExternalPollResult(
                            track: nil,
                            sodaTrackId: nil,
                            sodaSavedAtMs: 0,
                            sodaQueueModDate: lastSodaQueueModDate,
                            sodaEntriesModDate: lastSodaEntriesModDate,
                            sodaSyncedLyrics: nil,
                            sodaAXProgress: axProgress
                        ))
                        return
                    }
                }

                continuation.resume(returning: .empty)
            }
        }
    }

    nonisolated private static func pollSodaMusicLocalCache(
        lastQueueModDate: Date?,
        lastEntriesModDate: Date?,
        lastTrackId: String?,
        needsLyricsRetry: Bool,
        axProgress: SodaMusicLocalReader.AXProgressSnapshot?
    ) -> ExternalPollResult? {
        let baseDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/SodaMusic", isDirectory: true)
        let queueURL = baseDir.appendingPathComponent("LunaStorage/QueueCache")
        let entriesURL = baseDir.appendingPathComponent("LunaCacheV2/entries.db")

        guard FileManager.default.fileExists(atPath: queueURL.path) else { return nil }
        let modDate = (try? FileManager.default.attributesOfItem(atPath: queueURL.path)[.modificationDate]) as? Date
        let entriesModDate = (try? FileManager.default.attributesOfItem(atPath: entriesURL.path)[.modificationDate]) as? Date

        let queueUnchanged = (modDate != nil && modDate == lastQueueModDate && lastTrackId != nil)
        let entriesUnchanged = (entriesModDate == lastEntriesModDate)
        // Only re-read disk when QueueCache changed, or when awaiting lyrics AND entries.db actually updated on disk
        if queueUnchanged && (!needsLyricsRetry || entriesUnchanged) {
            return nil
        }

        guard let queueData = try? Data(contentsOf: queueURL),
              let snapshot = SodaMusicLocalReader.parseQueueCache(data: queueData) else {
            return nil
        }

        var syncedLyrics: [LyricLine]? = nil
        if let entriesData = try? Data(contentsOf: entriesURL, options: .mappedIfSafe),
           let rawLyrics = SodaMusicLocalReader.extractSyncedLyrics(trackId: snapshot.trackId, from: entriesData) {
            let parsed = LRCParser.parse(rawLyrics)
            if !parsed.isEmpty {
                syncedLyrics = parsed
            }
        }

        let nowSec = Date().timeIntervalSince1970
        let ageSec = max(0, nowSec - (Double(snapshot.savedAtMs) / 1000.0) + Self.sodaFlushLeadCompensationSeconds)
        let isFreshQueue = ageSec < snapshot.durationSeconds
        let resolvedElapsed: Double
        let resolvedPlaying: Bool
        if let axProgress {
            resolvedElapsed = axProgress.elapsedSeconds
            resolvedPlaying = true
        } else if isFreshQueue {
            resolvedElapsed = ageSec
            resolvedPlaying = true
        } else {
            // QueueCache savedAt is stale (e.g. overnight resume) and AX window is closed: do not fabricate modulo progress
            resolvedElapsed = 0
            resolvedPlaying = false
        }

        let fallbackLyrics = LRCParser.parse("""
        [00:00.00]🫧 汽水音乐正在播放：\(snapshot.title) - \(snapshot.artist)
        [00:06.00]专辑《\(snapshot.album)》 · 流光声域已接入
        """)

        let track = NowPlayingTrack(
            title: snapshot.title,
            artist: snapshot.artist,
            album: snapshot.album,
            durationSeconds: axProgress?.durationSeconds ?? snapshot.durationSeconds,
            elapsedSeconds: resolvedElapsed,
            isPlaying: resolvedPlaying,
            sourceName: "汽水音乐",
            accentHex: snapshot.accentHex,
            lyrics: syncedLyrics ?? fallbackLyrics
        )

        return ExternalPollResult(
            track: track,
            sodaTrackId: snapshot.trackId,
            sodaSavedAtMs: snapshot.savedAtMs,
            sodaQueueModDate: modDate,
            sodaEntriesModDate: entriesModDate,
            sodaSyncedLyrics: syncedLyrics,
            sodaAXProgress: axProgress
        )
    }

    private func runAppleScriptSilently(_ source: String) {
        Self.appleScriptQueue.async {
            var error: NSDictionary?
            if let script = NSAppleScript(source: source) {
                _ = script.executeAndReturnError(&error)
            }
        }
    }

    nonisolated private static func executeAppleScriptReturningString(_ source: String) -> String? {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return nil }
        let desc = script.executeAndReturnError(&error)
        if error != nil { return nil }
        return desc.stringValue
    }
}

/// Pure-Swift local reader for 汽水音乐 (`com.soda.music`) playback queue and synced KRC lyrics cache.
public enum SodaMusicLocalReader {
    public struct TrackSnapshot: Equatable, Sendable {
        public let trackId: String
        public let title: String
        public let artist: String
        public let album: String
        public let durationSeconds: Double
        public let accentHex: String
        public let savedAtMs: Int64
    }

    /// Decompresses an embedded RFC 1952 gzip payload (optionally preceded by a custom header) using Apple's Compression framework.
    public static func decompressGzipPayload(in raw: Data) -> Data? {
        guard raw.count >= 18 else { return nil }
        let bytes = [UInt8](raw)
        // Find gzip magic header 0x1F 0x8B 0x08 (deflate)
        var gzipStart: Int? = nil
        for i in 0...(bytes.count - 10) {
            if bytes[i] == 0x1F && bytes[i + 1] == 0x8B && bytes[i + 2] == 0x08 {
                gzipStart = i
                break
            }
        }
        guard let start = gzipStart else { return nil }
        let flags = bytes[start + 3]
        var offset = start + 10

        // FEXTRA
        if (flags & 0x04) != 0 {
            guard offset + 2 <= bytes.count else { return nil }
            let extraLen = Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
            offset += 2 + extraLen
        }
        // FNAME (zero-terminated)
        if (flags & 0x08) != 0 {
            while offset < bytes.count && bytes[offset] != 0 { offset += 1 }
            offset += 1
        }
        // FCOMMENT (zero-terminated)
        if (flags & 0x10) != 0 {
            while offset < bytes.count && bytes[offset] != 0 { offset += 1 }
            offset += 1
        }
        // FHCRC
        if (flags & 0x02) != 0 {
            offset += 2
        }

        let trailerSize = 8
        guard offset < bytes.count - trailerSize else { return nil }
        let deflateSlice = Array(bytes[offset..<(bytes.count - trailerSize)])

        // Read uncompressed size hint (ISIZE mod 2^32) from gzip trailer, capped safely
        let isize = Int(bytes[bytes.count - 4])
            | (Int(bytes[bytes.count - 3]) << 8)
            | (Int(bytes[bytes.count - 2]) << 16)
            | (Int(bytes[bytes.count - 1]) << 24)
        var dstCapacity = max(65_536, min(max(isize + 4096, deflateSlice.count * 6), 8 * 1024 * 1024))

        for _ in 0..<3 {
            var dst = [UInt8](repeating: 0, count: dstCapacity)
            let decodedCount = deflateSlice.withUnsafeBufferPointer { srcBuf in
                dst.withUnsafeMutableBufferPointer { dstBuf in
                    compression_decode_buffer(
                        dstBuf.baseAddress!,
                        dstBuf.count,
                        srcBuf.baseAddress!,
                        srcBuf.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            if decodedCount > 0 && decodedCount < dstCapacity {
                return Data(dst[0..<decodedCount])
            }
            dstCapacity = min(dstCapacity * 2, 16 * 1024 * 1024)
        }
        return nil
    }

    public static func parseQueueCache(data: Data) -> TrackSnapshot? {
        guard let decompressed = decompressGzipPayload(in: data),
              let root = try? JSONSerialization.jsonObject(with: decompressed) as? [String: Any] else {
            return nil
        }

        var latestQueue: [String: Any]? = nil
        var latestSavedAt: Int64 = -1
        for (_, value) in root {
            guard let queue = value as? [String: Any],
                  let lastKey = queue["lastPlayedKey"] as? String, !lastKey.isEmpty else {
                continue
            }
            let savedAt = (queue["savedAt"] as? NSNumber)?.int64Value ?? 0
            if savedAt >= latestSavedAt {
                latestSavedAt = savedAt
                latestQueue = queue
            }
        }

        guard let queue = latestQueue,
              let lastPlayedKey = queue["lastPlayedKey"] as? String,
              let playables = queue["playables"] as? [[String: Any]] else {
            return nil
        }

        let matched = playables.first { ($0["key"] as? String) == lastPlayedKey } ?? playables.first
        guard let playable = matched else { return nil }
        let trackDict = (playable["track"] as? [String: Any]) ?? playable

        let rawId = (trackDict["id"] as? String)
            ?? (playable["id"] as? String)
            ?? lastPlayedKey.replacingOccurrences(of: "track-", with: "")
        guard let title = (trackDict["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else {
            return nil
        }

        let artistList = ((trackDict["artists"] as? [[String: Any]]) ?? [])
            .compactMap { ($0["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let artist = artistList.isEmpty ? "汽水音乐" : artistList.joined(separator: " / ")

        let album = ((trackDict["album"] as? [String: Any])?["name"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedAlbum = (album?.isEmpty == false) ? album! : title

        let durationMs = (trackDict["duration"] as? NSNumber)?.doubleValue ?? 180_000.0
        let durationSeconds = max(10.0, durationMs > 1000 ? durationMs / 1000.0 : durationMs)

        var accentHex = "#10B981"
        if let colors = trackDict["colors"] as? [String: Any],
           let wave = colors["playing_wave_color"] as? [String: Any],
           let rgb = wave["rgb"] as? String,
           rgb.count == 6 {
            accentHex = "#\(rgb)"
        }

        return TrackSnapshot(
            trackId: rawId,
            title: title,
            artist: artist,
            album: resolvedAlbum,
            durationSeconds: durationSeconds,
            accentHex: accentHex,
            savedAtMs: max(0, latestSavedAt)
        )
    }

    /// Extracts MessagePack-encoded synced KRC/LRC lyrics for `trackId` from `LunaCacheV2/entries.db`.
    public static func extractSyncedLyrics(trackId: String, from entriesData: Data) -> String? {
        guard !trackId.isEmpty,
              let tidData = trackId.data(using: .utf8),
              let hideMarker = "hide_request_lyrics".data(using: .utf8),
              let anchor = "translation_contributor".data(using: .utf8) else {
            return nil
        }

        var searchStart = entriesData.startIndex
        while let tidRange = entriesData.range(of: tidData, in: searchStart..<entriesData.endIndex) {
            let windowEnd = entriesData.index(tidRange.upperBound, offsetBy: 16_384, limitedBy: entriesData.endIndex) ?? entriesData.endIndex
            if let hideRange = entriesData.range(of: hideMarker, in: tidRange.upperBound..<windowEnd) {
                let anchorEnd = entriesData.index(hideRange.upperBound, offsetBy: 120, limitedBy: entriesData.endIndex) ?? entriesData.endIndex
                if let anchorRange = entriesData.range(of: anchor, in: hideRange.upperBound..<anchorEnd) {
                    let idx = anchorRange.upperBound
                    guard idx < entriesData.endIndex else { break }
                    let tag = entriesData[idx]
                    let length: Int
                    let payloadStart: Data.Index

                    if tag >= 0xA0 && tag <= 0xBF {
                        length = Int(tag & 0x1F)
                        payloadStart = entriesData.index(after: idx)
                    } else if tag == 0xD9, idx + 1 < entriesData.endIndex {
                        length = Int(entriesData[idx + 1])
                        payloadStart = idx + 2
                    } else if tag == 0xDA, idx + 2 < entriesData.endIndex {
                        length = (Int(entriesData[idx + 1]) << 8) | Int(entriesData[idx + 2])
                        payloadStart = idx + 3
                    } else if tag == 0xDB, idx + 4 < entriesData.endIndex {
                        length = (Int(entriesData[idx + 1]) << 24)
                            | (Int(entriesData[idx + 2]) << 16)
                            | (Int(entriesData[idx + 3]) << 8)
                            | Int(entriesData[idx + 4])
                        payloadStart = idx + 5
                    } else {
                        length = 0
                        payloadStart = idx
                    }

                    if length > 0, let payloadEnd = entriesData.index(payloadStart, offsetBy: length, limitedBy: entriesData.endIndex) {
                        let text = String(decoding: entriesData[payloadStart..<payloadEnd], as: UTF8.self)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        if !text.isEmpty {
                            return text
                        }
                    }
                }
            }
            searchStart = tidRange.upperBound
        }
        return nil
    }

    public struct AXProgressSnapshot: Equatable, Sendable {
        public let elapsedSeconds: Double
        public let durationSeconds: Double
    }

    private static let axPidLock = NSLock()
    nonisolated(unsafe) private static var lastEnabledAXPid: pid_t = 0
    nonisolated(unsafe) private static var cachedTimeElement: AXUIElement? = nil
    nonisolated(unsafe) private static var cachedTimePid: pid_t = 0
    nonisolated(unsafe) private static var lastFailedAXScanDate: Date = .distantPast

    public static func invalidateCachedAccessibilityNode() {
        axPidLock.lock()
        cachedTimeElement = nil
        axPidLock.unlock()
    }

    /// Parses Soda Music player bar timestamp text such as `"01:05 / 03:48"` or `"1:02:05 / 1:10:00"`.
    public static func parsePlayerBarTimeText(_ raw: String) -> AXProgressSnapshot? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let elapsed = parseClockSeconds(String(parts[0])),
              let duration = parseClockSeconds(String(parts[1])),
              duration >= 5.0,
              elapsed <= duration + 2.0 else {
            return nil
        }
        return AXProgressSnapshot(elapsedSeconds: min(elapsed, duration), durationSeconds: duration)
    }

    private static func parseClockSeconds(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let segs = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard segs.count == 2 || segs.count == 3 else { return nil }
        var total = 0.0
        for (idx, seg) in segs.enumerated() {
            guard !seg.isEmpty, seg.allSatisfy(\.isNumber), let val = Double(seg) else { return nil }
            if idx > 0 && val >= 60 { return nil }
            total = total * 60.0 + val
        }
        return total
    }

    /// Reads the live bottom-bar playback timestamp (`mm:ss / mm:ss`) from 汽水音乐 via official macOS Accessibility API.
    /// Caches the located `AXUIElement` so steady-state polls take 1 single Mach IPC instead of traversing the whole tree.
    public static func readLiveProgressViaAccessibility(pid: pid_t) -> AXProgressSnapshot? {
        guard pid > 0, AXIsProcessTrusted() else { return nil }

        // Fast path: read directly from cached bottom-bar time node (1 IPC call)
        axPidLock.lock()
        let cachedEl = (cachedTimePid == pid) ? cachedTimeElement : nil
        let sinceLastFailedScan = Date().timeIntervalSince(lastFailedAXScanDate)
        axPidLock.unlock()

        if let cachedEl {
            var valObj: AnyObject?
            if AXUIElementCopyAttributeValue(cachedEl, kAXValueAttribute as CFString, &valObj) == .success,
               let text = valObj as? String,
               let snap = parsePlayerBarTimeText(text) {
                return snap
            }
            // Cached node became invalid (e.g. window closed/rebuilt); fall through to full scan
            axPidLock.lock()
            if cachedTimePid == pid {
                cachedTimeElement = nil
            }
            axPidLock.unlock()
        } else if sinceLastFailedScan < 5.0 {
            // Back off full tree walks to every 5s when Soda Music window is closed/minimized
            return nil
        }

        let axApp = AXUIElementCreateApplication(pid)

        axPidLock.lock()
        let needsEnable = (lastEnabledAXPid != pid)
        if needsEnable { lastEnabledAXPid = pid }
        axPidLock.unlock()
        if needsEnable {
            // Standard Chromium/Electron attribute to expose its accessibility tree on macOS
            AXUIElementSetAttributeValue(axApp, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }

        var winsObj: AnyObject?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &winsObj) == .success,
              let windows = winsObj as? [AXUIElement], !windows.isEmpty else {
            return nil
        }

        // Prioritize the main window (and largest window by area) so mini-players or popups cannot override the primary player bar
        var mainWinObj: AnyObject?
        let mainWindow: AXUIElement? = (AXUIElementCopyAttributeValue(axApp, kAXMainWindowAttribute as CFString, &mainWinObj) == .success && mainWinObj != nil && CFGetTypeID(mainWinObj!) == AXUIElementGetTypeID())
            ? (mainWinObj as! AXUIElement)
            : nil

        func windowArea(_ win: AXUIElement) -> CGFloat {
            var sizeObj: AnyObject?
            if AXUIElementCopyAttributeValue(win, kAXSizeAttribute as CFString, &sizeObj) == .success,
               let sv = sizeObj,
               CFGetTypeID(sv) == AXValueGetTypeID() {
                var sz = CGSize.zero
                if AXValueGetValue(sv as! AXValue, .cgSize, &sz) {
                    return max(0, sz.width) * max(0, sz.height)
                }
            }
            return 0
        }

        let orderedWindows: [AXUIElement] = windows.sorted { lhs, rhs in
            let lMain = mainWindow.map { CFEqual(lhs, $0) } ?? false
            let rMain = mainWindow.map { CFEqual(rhs, $0) } ?? false
            if lMain != rMain { return lMain }
            return windowArea(lhs) > windowArea(rhs)
        }

        var bestSnapshot: AXProgressSnapshot? = nil
        var bestElement: AXUIElement? = nil
        var bestY: CGFloat = -.greatestFiniteMagnitude
        var visited = 0

        func walk(_ el: AXUIElement, depth: Int) {
            guard depth <= 22 && visited < 1200 else { return }
            visited += 1
            var roleObj: AnyObject?
            if AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &roleObj) == .success,
               (roleObj as? String) == "AXStaticText" {
                var valObj: AnyObject?
                if AXUIElementCopyAttributeValue(el, kAXValueAttribute as CFString, &valObj) == .success,
                   let text = valObj as? String,
                   text.contains("/"),
                   let snap = parsePlayerBarTimeText(text) {
                    var posObj: AnyObject?
                    var yPos: CGFloat = 0
                    if AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posObj) == .success,
                       let pv = posObj,
                       CFGetTypeID(pv) == AXValueGetTypeID() {
                        var pt = CGPoint.zero
                        if AXValueGetValue(pv as! AXValue, .cgPoint, &pt) {
                            yPos = pt.y
                        }
                    }
                    // The live bottom player bar always sits at the largest Y coordinate in the window
                    if bestSnapshot == nil || yPos >= bestY {
                        bestY = yPos
                        bestSnapshot = snap
                        bestElement = el
                    }
                }
                return
            }

            var childrenObj: AnyObject?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &childrenObj) == .success,
               let children = childrenObj as? [AXUIElement] {
                for child in children {
                    walk(child, depth: depth + 1)
                }
            }
        }

        for win in orderedWindows {
            visited = 0
            walk(win, depth: 1)
            // Stop once the highest-priority (main / largest) window yields a live playback clock
            if bestElement != nil { break }
        }

        if let bestElement {
            axPidLock.lock()
            cachedTimeElement = bestElement
            cachedTimePid = pid
            lastFailedAXScanDate = .distantPast
            axPidLock.unlock()
        } else {
            axPidLock.lock()
            lastFailedAXScanDate = Date()
            axPidLock.unlock()
        }
        return bestSnapshot
    }
}
