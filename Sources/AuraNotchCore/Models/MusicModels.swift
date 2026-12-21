import Foundation

public enum MusicPlayerSource: String, CaseIterable, Codable, Identifiable, Sendable {
    case autoDetect = "autoDetect"
    case appleMusic = "appleMusic"
    case spotify = "spotify"
    case sodaMusic = "sodaMusic"
    case browserMedia = "browserMedia"
    case ambientSynth = "ambientSynth"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .autoDetect: return "自动识别系统播放源"
        case .appleMusic: return "Apple Music"
        case .spotify: return "Spotify"
        case .sodaMusic: return "汽水音乐"
        case .browserMedia: return "Safari / Chrome 网页音频"
        case .ambientSynth: return "内置心流声场 (离线可用)"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .autoDetect: return "waveform.badge.magnifyingglass"
        case .appleMusic: return "music.note"
        case .spotify: return "dot.radiowaves.left.and.right"
        case .sodaMusic: return "bubbles.and.sparkles.fill"
        case .browserMedia: return "safari.fill"
        case .ambientSynth: return "sparkles.tv.fill"
        }
    }
}

public enum AmbientSoundscapePreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case midnightRain = "midnightRain"
    case cyberLoFi = "cyberLoFi"
    case deepOcean = "deepOcean"
    case libraryCafe = "libraryCafe"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .midnightRain: return "夜雨霓虹 · Midnight Rain"
        case .cyberLoFi: return "星际脉动 · Cyber Focus 432Hz"
        case .deepOcean: return "深海潮汐 · Deep Ocean Waves"
        case .libraryCafe: return "暖冬书馆 · Warm Vinyl Drone"
        }
    }

    public var artist: String {
        switch self {
        case .midnightRain: return "AuraNotch Sound Lab"
        case .cyberLoFi: return "AuraNotch Synth Engine"
        case .deepOcean: return "AuraNotch Acoustic"
        case .libraryCafe: return "AuraNotch Lo-Fi Studio"
        }
    }

    public var accentHex: String {
        switch self {
        case .midnightRain: return "#38BDF8"
        case .cyberLoFi: return "#A855F7"
        case .deepOcean: return "#14B8A6"
        case .libraryCafe: return "#F59E0B"
        }
    }

    public var defaultLyricsLRC: String {
        switch self {
        case .midnightRain:
            return """
            [00:00.00]🌧️ 夜雨轻敲窗棂 · 进入深度心流状态
            [00:06.00]放下外界纷扰，每一次呼吸都无比清晰
            [00:12.00]小空间的大智慧，信息触手可及
            [00:18.00]灵感在雨声中悄然生长，专注此刻
            [00:24.00]代码与思绪如水般顺滑流淌
            [00:30.00]在优雅与效率之间，不做选择题
            [00:36.00]保持节奏，你离目标又近了一步
            """
        case .cyberLoFi:
            return """
            [00:00.00]✨ 432Hz 双耳节拍同步启动 · 神经专注增强
            [00:06.00]星河在刘海岛畔缓缓流转，点亮屏幕微光
            [00:12.00]沉浸式流光歌词，伴随每一次律动跳跃
            [00:18.00]屏蔽杂音，让核心任务成为唯一焦点
            [00:24.00]无论白昼或深夜，AuraNotch 始终陪伴在侧
            [00:30.00]心流不息，创造不止
            """
        case .deepOcean:
            return """
            [00:00.00]🌊 潮汐呼吸节律 · 吸气四秒，呼气六秒
            [00:07.00]深海静谧无声，唯有低频波浪温柔环绕
            [00:14.00]释放肩颈紧绷，让大脑重回平静与敏锐
            [00:21.00]每一朵浪花都在为你洗去疲惫
            [00:28.00]宁静致远，蓄力前行
            """
        case .libraryCafe:
            return """
            [00:00.00]☕ 暖意午后书馆 · 黑胶底噪与微风轻拂
            [00:06.00]翻开今日待办清单，从容勾选每一项成就
            [00:12.00]一杯手冲的时间，完成一段漂亮的创作
            [00:18.00]把繁琐交给工具，把热爱留给自己
            [00:24.00]温暖而坚定，享受专注的每一分钟
            """
        }
    }
}

public struct LyricLine: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var timeSeconds: Double
    public var text: String

    public init(id: UUID = UUID(), timeSeconds: Double, text: String) {
        self.id = id
        self.timeSeconds = timeSeconds
        self.text = text
    }
}

public struct NowPlayingTrack: Equatable, Codable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var durationSeconds: Double
    public var elapsedSeconds: Double
    public var isPlaying: Bool
    public var sourceName: String
    public var accentHex: String
    public var lyrics: [LyricLine]

    public init(
        title: String,
        artist: String,
        album: String = "AuraNotch Stream",
        durationSeconds: Double = 42.0,
        elapsedSeconds: Double = 0.0,
        isPlaying: Bool = false,
        sourceName: String = "AuraNotch Synth",
        accentHex: String = "#38BDF8",
        lyrics: [LyricLine] = []
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSeconds = max(1, durationSeconds)
        self.elapsedSeconds = max(0, elapsedSeconds)
        self.isPlaying = isPlaying
        self.sourceName = sourceName
        self.accentHex = accentHex
        self.lyrics = lyrics
    }
}

public struct LRCParser {
    /// Expands one or more leading timestamps per lyric and sorts by playback time.
    public static func parse(_ rawLRC: String) -> [LyricLine] {
        let lines = rawLRC.components(separatedBy: .newlines)
        var result: [LyricLine] = []

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            if trimmed.hasPrefix("["), trimmed.contains("]") {
                // Support KRC/QRC karaoke millisecond lines: [38896,4287]<0,164,0>词<...>
                if let end = trimmed.firstIndex(of: "]") {
                    let bracketBody = trimmed[trimmed.index(after: trimmed.startIndex)..<end]
                    let krcParts = bracketBody.split(separator: ",", omittingEmptySubsequences: false)
                    if krcParts.count == 2,
                       let startMs = Double(krcParts[0]),
                       Double(krcParts[1]) != nil {
                        let rawText = trimmed[trimmed.index(after: end)...]
                        let cleaned = stripInlineAngleTags(rawText).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleaned.isEmpty {
                            result.append(LyricLine(timeSeconds: startMs / 1000.0, text: cleaned))
                        }
                        continue
                    }
                }

                var remaining = trimmed[...]
                var timestamps: [Double] = []
                while remaining.first == "[", let end = remaining.firstIndex(of: "]") {
                    let parts = remaining[..<end].dropFirst().split(separator: ":", omittingEmptySubsequences: false)
                    guard parts.count == 2,
                          let minutes = Double(parts[0]),
                          let seconds = Double(parts[1]) else { break }

                    timestamps.append(minutes * 60 + seconds)
                    remaining = remaining[remaining.index(after: end)...].drop(while: { $0.isWhitespace })
                }

                // Ignore metadata and empty cues, but preserve bracketed text after timestamps.
                guard !timestamps.isEmpty, !remaining.isEmpty else { continue }
                let text = stripInlineAngleTags(remaining).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                for timestamp in timestamps {
                    result.append(LyricLine(timeSeconds: timestamp, text: text))
                }
                continue
            }
            // Fallback plain line spaced by 5s when user pastes untimed lyrics
            let fallbackTime = Double(result.count) * 5.0
            result.append(LyricLine(timeSeconds: fallbackTime, text: trimmed))
        }

        return result.sorted { $0.timeSeconds < $1.timeSeconds }
    }

    /// Strips only well-formed karaoke timing tags such as `<0,164,0>` (KRC/QRC word timings).
    /// Plain lyric text containing `<` (e.g. `1 < 2`, `a <b> c`) is preserved verbatim instead of being truncated.
    private static func stripInlineAngleTags(_ input: Substring) -> String {
        guard input.contains("<") else { return String(input) }
        let chars = Array(input)
        var output = String()
        output.reserveCapacity(chars.count)
        var idx = 0
        while idx < chars.count {
            if chars[idx] == "<", let close = chars[(idx + 1)...].firstIndex(of: ">") {
                let inner = String(chars[(idx + 1)..<close])
                let parts = inner.split(separator: ",", omittingEmptySubsequences: false)
                let isTimingTag = (2...4).contains(parts.count) && parts.allSatisfy { part in
                    let token = part.trimmingCharacters(in: .whitespaces)
                    return !token.isEmpty && token.allSatisfy(\.isNumber)
                }
                if isTimingTag {
                    idx = close + 1
                    continue
                }
            }
            output.append(chars[idx])
            idx += 1
        }
        return output
    }

    /// Resolves the current active lyric line and the next upcoming lyric line for a given playback time.
    /// Before the first lyric timestamp (e.g. instrumental intro), `current` is `nil`, `next` is the first line, and `index` is `-1`.
    public static func activeAndNextLine(in lyrics: [LyricLine], at elapsedSeconds: Double, loopDuration: Double = 42.0) -> (current: LyricLine?, next: LyricLine?, index: Int) {
        guard !lyrics.isEmpty else { return (nil, nil, 0) }
        let effectiveTime = loopDuration > 0 ? elapsedSeconds.truncatingRemainder(dividingBy: loopDuration) : elapsedSeconds

        if effectiveTime < lyrics[0].timeSeconds {
            return (nil, lyrics[0], -1)
        }

        var activeIndex = 0
        for (idx, line) in lyrics.enumerated() {
            if effectiveTime >= line.timeSeconds {
                activeIndex = idx
            } else {
                break
            }
        }

        let currentLine = lyrics[activeIndex]
        let nextIndex = (activeIndex + 1) % lyrics.count
        let nextLine = lyrics.count > 1 ? lyrics[nextIndex] : nil
        return (currentLine, nextLine, activeIndex)
    }
}
