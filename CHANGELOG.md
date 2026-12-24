# Changelog

All notable changes to **AuraNotch** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.2.2] - 2026-12-24

### Added
- **Native Soda Music (汽水音乐) Integration & Synced Lyrics**: Pure-Swift local reader (`QueueCache` gzip + MessagePack `entries.db` KRC extraction) plus Accessibility (`AXUIElement`) live playback / pause / seek progress sync with main/largest-window priority and 5s closed-window backoff; KRC/QRC karaoke timestamp parsing in `LRCParser`; NetEase Cloud Music Chinese lyrics fallback with normalized title + artist verification and negative cache; centered compact lyrics strip directly under the physical notch (#12, thanks @alexwumingqun).
- **Native Scrolling Screenshot**: Zero-dependency ScreenCaptureKit (`SCScreenshotManager`) region capture with floating control HUD, manual or auto-scroll (`CGEvent` wheel injection), coarse-to-fine overlap stitcher (`ScrollingScreenshotStitcher`) with sticky header/footer deduplication, scrollbar trimming, 24,000px safety cap, clipboard copy, File Shelf integration and Save As PNG (#12).
- **Independent Collapsed & Expanded Notch Sizing**: Four independent sliders in Studio (`compactWidthOffset`, `compactHeightOffset`, `widthOffset`, `heightOffset`) with automatic legacy settings migration (#12).
- **Safe Self Memory & Disk Cleanup**: Memory-pressure monitoring plus periodic/manual cleanup restricted to AuraNotch-owned caches and whitelisted temporary artifacts, edge-triggered hysteresis resource guard alerts (RAM ≥88% re-arms ≤80%, disk <15 GB re-arms ≥18 GB), disk free readout, and `.cleanMemoryAndDisk` quick action (#12).
- **Dida365 / TickTick Reliability**: Persisted `pendingDidaCompletions` retry queue flushed before every sync, recurring task `repeatFlag` rules across days, abandoned (`status != 0`) filtering, `inbox` / `/task/completeTasks` fallbacks, and non-recurring completed tasks never reverting to backlog (#12).

### Changed
- Standard `NSApp.mainMenu` (⌘C/⌘V/⌘X/⌘A/⌘Z/⌘W/⌘Q), single-instance guard, IME/sheet-safe `Esc` handling, AirDrop delegate/picker fallback, reliable hover-collapse retry, state flush on terminate, and compact-bar / expanded-panel geometry tuned to sit flush with the hardware notch (#12).
- OpenCode CLI stdout/stderr pipes drained concurrently to avoid >64KB POSIX pipe deadlocks; prompts are passed after `--`; idle CPU throttling plus clipboard secret filtering and `0600` state-file permissions (#12).

### Fixed
- **Pomodoro cycle duration consistency (#7, #8)**: each phase now snapshots its active total duration when started. Editing focus/break settings or toggling auto-start while running or paused no longer changes the in-flight countdown, progress fraction, or recorded session minutes; fresh unstarted phases still pick up relevant duration edits, and new settings apply from the next cycle.
- **LRC pre-first-timestamp lyrics (#9)**: before the first lyric timestamp `current` is now `nil`, `next` points to the first line, and `index == -1` (previously the first line was highlighted early during instrumental intros). Plain lyric text containing `<` is preserved instead of being stripped as a karaoke tag.
- **Dida365 recurring/next-day completion bugs**, duplicate `externalTaskId` crash, and partial project sync data loss (#12).
- **Scrolling screenshot follow-ups**: serialized `ScrollingScreenshotStitcher` access across capture/cancel/compose tasks, included `AuraNotch_ScrollShot_*.png` temp files in self-cleanup, and clearing a developer Live Activity while a hardware HUD is covering it no longer resurrects it after HUD dismissal.
- **Stability & security hardening**: Dida OAuth `state` CSRF validation, ICS nested `VALARM`/`TZID` parsing, Mach port / Bluetooth notification leaks, RT-safe audio PRNG, notification/URL bridge token enforcement, and the Swift 6 `mach_task_self_` warning silenced with `@preconcurrency import Darwin`.
- Expanded `AuraNotchCoreTests` to **36** automated tests (0 failures, 0 Swift 6 warnings). Thanks to @alexwumingqun (PR #12) and @DartsManTei (Issues #7, #8, #9) for their contributions!

### Security & Breaking Notes (`auranotch://` URL Bridge)
- Direct builds generate a local bridge token at `~/.config/auranotch/bridge.token` (`0600`). All state-mutating/UI-spoofable URL routes (`notify`, `progress`, `clear-progress`, `pomodoro`) now require `&token=<bridge.token>` when a bridge token is active, while unauthenticated `auranotch://ask` links safely populate the AI draft input instead of auto-sending. `Scripts/auranotch-cli` automatically reads and appends this token for every command.

## [1.2.1] - 2026-12-16

### Added
- **Bilingual English & Simplified Chinese In-App Localization (`AuraL10n`)**: Zero-dependency Swift 6 concurrency-safe runtime localization following macOS system language automatically (`Follow System` / `English` / `简体中文` live switcher in Studio → Shortcuts & About) across Menu Bar, Notch tabs, Pomodoro, Todos, Update notifications, and Studio Control Center (#7).
- **Official Homebrew Tap (`wushaonan/homebrew-tap`)**: Install and upgrade via `brew install --cask wushaonan/tap/auranotch`, with `Scripts/update_homebrew_cask.sh` and optional GitHub Release workflow automation (#7).
- Expanded `AuraNotchCoreTests` to **25** automated test suites.

## [1.2.0] - 2026-12-16

### Added
- **Built-in GitHub Releases Update Checker (`UpdateCheckService`)**: Zero-dependency SemVer update checker running silently on startup (opt-out toggle in Studio) and on demand via Menu Bar / Studio → Shortcuts & About, surfacing a Notch live banner when a newer official release is available (#6).
- **Dida365 / TickTick Bidirectional Sync (`DidaTickTickSyncService`)**: Configurable China (`dida365.com`) / International (`ticktick.com`) Open API v1 sync with localhost OAuth2 loopback (`127.0.0.1:18765`), Keychain token storage, project filtering, and bidirectional create/complete/delete write-back (#5, thanks @alexwumingqun).
- **OpenCode Local CLI AI Bridge (`AIModelPreset.openCodeCLI`)**: Auto-detects local `opencode`, streams `opencode run --format json` with persistent session context, forwards attachments, and dynamically loads `opencode models` grouped by provider (#5, thanks @alexwumingqun).
- **Drag-to-Expand Notch, Native AirDrop & Privacy-Aware Clipboard History**: Dragging files near the collapsed notch auto-expands File Shelf with native AirDrop dropzone; clipboard history skips concealed/password-manager entries and supports search, pinning, and send-to-AI (#5, thanks @alexwumingqun).
- **Volume/Brightness Notch HUD & Bluetooth Popups (`HardwareHUDMonitor`)**: Real-time CoreAudio volume/mute and display brightness HUD progress bars plus `IOBluetooth` connect/disconnect popups (#5, thanks @alexwumingqun).
- **WeCom ICS & macOS Calendar Meetings (`CalendarMeetingService`)**: EventKit calendars + WeCom ICS subscriptions with Tencent Meeting / WeCom / Feishu / Zoom link extraction, Cockpit countdown, one-click join, and 5-minute pre-meeting alerts (#5, thanks @alexwumingqun).
- Optional Universal Binary (`AURA_UNIVERSAL=1`) build support and `WorkspaceIconCache` (#5, thanks @alexwumingqun).
- Expanded `AuraNotchCoreTests` from 15 to **24** automated regression test suites.

### Changed & Hardened
- Enabled Swift 6 `StrictConcurrency` across `AuraNotchCore`, `AuraNotchApp`, and `AuraNotchCoreTests` with zero warnings (#5, thanks @alexwumingqun).
- Replaced `NSEvent` global key monitor with Carbon `RegisterEventHotKey` (sandbox-compatible, no Accessibility permission required) and lock-free `os_unfair_lock_trylock` real-time CoreAudio spectrum metering (#5, thanks @alexwumingqun).
- Hardened persistence with corrupted JSON auto-backup, Keychain write verification prior to scrubbing legacy secrets, and URL Bridge token authentication (`auranotch-cli`) (#5, thanks @alexwumingqun).
- Moved camera session, File Shelf, Launchpad scanning, and quick actions off `@MainActor`; updated `Resources/PrivacyInfo.xcprivacy` and removed deprecated `codesign --deep` (#5, thanks @alexwumingqun).

## [1.1.0] - 2026-12-14

### Added
- **Developer & AI Agent Live Activity Bridge (`auranotch://` + `Scripts/auranotch-cli`)**: Scriptable URL scheme (`notify`, `progress`, `clear-progress`, `pomodoro`, `ask`) and zero-dependency CLI wrapper (`auranotch-cli run --title ... -- <cmd>`) that streams real-time task progress bars and pass/fail banners into the MacBook Notch for builds, test suites, and AI coding agents like Codex CLI (#4).
- **macOS Keychain Secret Storage (`KeychainSecretStore`)**: Native `Security.framework` storage for AI API keys with automatic legacy plaintext migration and JSON scrubbing on startup (#3).
- **Real Multimodal Vision, Multi-Turn Context & SSE Streaming AI**: Resized JPEG base64 `image_url` payloads, 10-turn conversation history, incremental `URLSession.bytes` SSE streaming, transparent HTTP error reporting, and model-emitted structured `auranotch-action` proposals (#3).
- **Isolated Motion State & Real-Time Audio RMS Metering**: Extracted 180ms spectrum/pet updates into dedicated `NotchMotionState` to eliminate full-store SwiftUI redraws, and added real per-buffer RMS + frequency-weighted energy metering in `AmbientAudioSynthesizer` (#4).
- **Direct vs. App Store Entitlements Split**: Added `Resources/AuraNotch-Direct.entitlements` for GitHub Releases while preserving sandboxed `Resources/AuraNotch.entitlements` with runtime `isRunningInAppSandbox` graceful degradation (#3).
- Expanded `AuraNotchCoreTests` from 9 to 15 automated unit test suites.

### Changed
- Moved all `NSAppleScript` polling and playback controls in `MusicNowPlayingService` off `@MainActor` onto a dedicated background serial queue with re-entrancy protection (#4).
- Fixed LRCLIB `User-Agent` header in `MusicNowPlayingService` and enabled Markdown rendering in `FloatingAICapsuleView` (#3).

## [1.0.1] - 2026-12-14

### Added
- GitHub Actions CI workflow (`.github/workflows/ci.yml`) running `swift test` and `.app` bundle verification on macOS 15.
- Automated macOS DMG & ZIP release workflow (`.github/workflows/release.yml`) with `SHA256SUMS.txt` generation.
- Open-source community governance files (`CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md`, Issue & PR templates).
- Bilingual documentation (English primary `README.md` + Chinese `README_CN.md`) with Retina UI screenshots.

### Fixed
- Fixed `LRCParser.parse` dropping repeated chorus lines when an LRC line contains multiple leading timestamps (e.g. `[00:10.50][01:02.00] [Chorus] Hello`), while preserving bracketed lyric markers and ignoring metadata/empty cues (#1, thanks @DartsManTei).
- Fixed single-line wrapping glitches on the Cockpit calendar month header and compact notch left-wing badges (`NotchCockpitTabView`, `NotchCompactBarView`).

### Changed
- `Scripts/build_app.sh` and `Scripts/package_for_github.sh` now respect the `AURA_VERSION` environment variable for reproducible versioned builds.

## [1.0.0] - 2026-11-11

### Added
- Initial open-source release of **AuraNotch** (`v1.0.0`).
- Physical MacBook camera notch hardware avoidance (`ScreenNotchGeometry`) and multi-monitor floating capsule support.
- 5 visual material styles: Pure Black OLED, Liquid Glass, Ultra-Thin Blur, Aurora Glow, and Transparent HUD.
- Flow Pomodoro timer linked with Todo management, live status transitions, and top-notch notification banners.
- Real-time Now Playing bridge for Apple Music & Spotify, LRCLIB synced lyrics, desktop lyric danmaku, and 4 synthesized ambient soundscapes.
- Cockpit dashboard with numbered day/week/month check-in calendar, weather forecast, and 6-theme quick scratchpad.
- Drag-and-drop File Shelf with batch image conversion (`JPEG`/`PNG`/`TIFF`) and sandboxed ZIP archiving.
- Floating AI Intelligence Capsule (`Option + 1`) supporting DeepSeek, Qwen, Claude, and custom OpenAI-compatible endpoints.
- Native `AuraNotchCoreTests` unit test suite.
