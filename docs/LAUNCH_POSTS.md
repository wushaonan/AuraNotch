# AuraNotch Community Launch Kit

Ready-to-post launch copy for international and Chinese developer communities. Feel free to tweak personal details before publishing.

---

## 1. Hacker News (`Show HN`)

**Title:**
`Show HN: AuraNotch – Zero-dependency native Swift 6 macOS Notch with CLI Live Activities`

**URL:**
`https://github.com/wushaonan/AuraNotch`

**First Comment (Author Context):**
> Hi HN! I built **AuraNotch**, an open-source (MIT) macOS 14+ Dynamic Island / Notch workstation written in pure Swift 6 (`SwiftUI` + `AppKit`, zero third-party dependencies).
>
> Most macOS notch apps focus solely on media playback and AirDrop. I wanted something tailored for daily developer & AI workflows while staying strictly native and lightweight:
>
> - **Scriptable Live Activity Bridge (`auranotch://` + `auranotch-cli`)**: Wrap any `swift test`, build command, or AI coding agent (Codex CLI / OpenCode CLI / Claude Code) to stream live progress bars and pass/fail banners into the MacBook notch:
>   `./Scripts/auranotch-cli run --title "Swift Test" -- swift test --disable-sandbox`
> - **Native Soda Music (汽水音乐) & Scrolling Screenshot**: Synced KRC lyrics + Accessibility live progress for 汽水音乐 on macOS, plus a built-in ScreenCaptureKit scrolling long-screenshot tool (manual or auto-scroll, sticky header/footer aware stitching, clipboard + File Shelf + Save As PNG).
> - **Pure Swift 6 Engineering**: Compiled with `StrictConcurrency` (0 warnings), Carbon `RegisterEventHotKey` (no Accessibility permission needed), non-activating `NSPanel` with click-through collapsed hit-testing, lock-free CoreAudio `os_unfair_lock_trylock` RMS spectrum metering, and Keychain-backed secret storage.
> - **Built-in Productivity Modules**: Flow Pomodoro linked with Todos (plus optional Dida365/TickTick bidirectional OAuth2 sync), real Vision base64 + SSE streaming AI capsule (`Option + 1`) & local OpenCode CLI bridge, synced LRCLIB lyrics + synthesized ambient soundscapes, drag-to-expand File Shelf with native AirDrop & privacy-aware clipboard history, volume/brightness HUD, and calendar meeting countdowns.
>
> Install via Homebrew:
> `brew install --cask --no-quarantine wushaonan/tap/auranotch`
> (Note: unsigned open-source build; source & CI/release workflows are all public.)
>
> Would love feedback on the architecture, multi-monitor geometry, or what CLI/agent hooks you'd find most useful in your notch!

---

## 2. Reddit (`r/macapps` & `r/swift`)

**Title (r/macapps):**
`I built AuraNotch – an open-source, zero-dependency native Swift 6 Notch workstation (CLI Live Activities, AirDrop, Clipboard, Pomodoro, Synced Lyrics & AI Capsule)`

**Title (r/swift):**
`AuraNotch: Zero-dependency macOS 14+ Notch app with Swift 6 StrictConcurrency, lock-free AVAudioSourceNode metering, Carbon hotkeys & auranotch:// Live Activities`

**Body:**
> Hey everyone! I've been building **AuraNotch** ([GitHub](https://github.com/wushaonan/AuraNotch)), a free MIT-licensed macOS 14+ Notch Dynamic Island built purely with SwiftUI + AppKit and **zero third-party dependencies**.
>
> **What's inside (v1.2.2):**
> - **Hardware-Aware Notch + External Display Support**: Non-activating `NSPanel` that never steals focus, adapts to built-in MacBook notches and external monitors, with 5 surface materials (OLED Black, Liquid Glass, Frosted Blur, Aurora Glow, Transparent HUD).
> - **Developer & AI Agent Live Activities (`auranotch://`)**: Stream live build/test/Codex CLI progress right into your notch using the bundled `auranotch-cli`.
> - **Flow Pomodoro & Todos**: Linked focus sprints, check-in heatmap calendar, plus optional bidirectional **TickTick / Dida365** sync.
> - **File Shelf, Native AirDrop & Privacy-Aware Clipboard History**: Drag files near the notch to auto-expand, convert images, ZIP archive, AirDrop, and browse clipboard history (automatically skips password manager entries).
> - **Real-Time Lyrics & Ambient Audio**: Apple Music, Spotify & native 汽水音乐 (Soda Music, KRC + Accessibility progress) sync + LRCLIB / NetEase lyrics + 4 synthesized offline soundscapes with real-time RMS audio metering.
> - **Scrolling Long Screenshot & Independent Notch Sizing**: Built-in native scrolling capture/stitching tool, plus 4 independent sliders for collapsed/expanded notch width & height.
> - **Floating AI Capsule (`Option + 1`) & OpenCode CLI**: Multi-turn SSE streaming, real base64 Vision image analysis, Keychain-stored API keys, and local OpenCode CLI support.
> - **Volume/Brightness HUD, Bluetooth popups & Calendar Meetings**: Native HUD progress bars, AirPods connection alerts, and 5-minute pre-meeting countdowns with one-click join.
> - **Bilingual UI**: Automatically follows macOS system language (English / Simplified Chinese) with instant switching in Studio.
>
> **Install via Homebrew:**
> ```bash
> brew install --cask --no-quarantine wushaonan/tap/auranotch
> ```
> Or grab the `.dmg` from [GitHub Releases](https://github.com/wushaonan/AuraNotch/releases/latest) (`swift test` has 36 automated tests, CI runs on macOS 15).
>
> Happy to answer any questions or take feature requests / PRs!

---

## 3. V2EX (`/go/share` 或 `/go/macos`) & 少数派 / 即刻

**标题：**
`[开源] AuraNotch v1.2.2：纯原生 Swift 6 零依赖 macOS 刘海灵动岛（汽水音乐原生歌词、滚动长截屏、Codex/CLI 实时进度条、滴答清单双向同步、AirDrop、剪贴板历史）`

**正文：**
> 折腾了一个纯原生 Swift（SwiftUI + AppKit，**零第三方依赖**、全仓开启 Swift 6 `StrictConcurrency` 0 警告）的 macOS 14+ 刘海灵动岛效率工具 **AuraNotch（流光岛）**，MIT 开源免费，刚刚发了 **v1.2.2**，也配好了 Homebrew 一行安装，欢迎大家试用拍砖！
>
> GitHub 仓库（含 5 张高清截图）：https://github.com/wushaonan/AuraNotch
>
> **和同类刘海工具相比的几个核心特点：**
> 1. **开发者 & AI Agent 实时灵动桥（`auranotch://` + `auranotch-cli`）**：可以把 `swift test`、编译构建或 Codex CLI / OpenCode CLI 任务直接包装进刘海进度条，跑完自动绿灯/红灯提示。
> 2. **本土高频办公场景直接打通**：
>    - **滴答清单 / TickTick 双向同步**（本地 OAuth2 回调 + Keychain 托管）
>    - **企业微信 ICS + 系统日历会议倒计时**（自动提取腾讯会议/企微/飞书/Zoom 链接，会前 5 分钟刘海提醒 + 一键入会）
>    - **OpenCode 本地 CLI 桥接** + **`Option + 1` 全局 AI 悬浮胶囊**（真多轮 SSE 流式 + 真 Base64 Vision 识图，API Key 全走 macOS Keychain 不落盘）
> 3. **日常效率与底层打磨**：
>    - 拖拽文件靠近刘海自动展开 + 原生 AirDrop 投放区 + 图片批量转码/ZIP 归档
>    - 隐私感知剪贴板历史（自动跳过密码管理器条目）
>    - 系统音量/亮度刘海 HUD + 蓝牙/AirPods 连接弹窗
>    - **汽水音乐原生歌词**（KRC 逐字 + 辅助功能实时进度）+ Apple Music / Spotify 实时歌词（LRCLIB / 网易云校验）+ 4 款 `AVAudioSourceNode` 离线合成白噪音（实时无锁 RMS 频谱）
>    - **原生滚动长截屏**（ScreenCaptureKit 框选 + 手动/自动滚动无缝拼接，自动去重吸顶导航/底栏与滚动条）+ 收起态/展开态 4 滑块独立尺寸调节
>    - Carbon 全局热键（免辅助功能权限）、非抢占焦点 `NSPanel`、支持中英文自动切换与内置 GitHub 新版本提醒。
>
> **Homebrew 一行安装（macOS 14+）：**
> ```bash
> brew install --cask --no-quarantine wushaonan/tap/auranotch
> ```
> （开源免费构建暂无 $99 Apple 公证，手动下 DMG 可右键打开或 `xattr -cr /Applications/AuraNotch.app`。）
>
> 最近已经陆续合并了 2 位社区同学的 PR，目前 36 项自动化单测 + macOS 15 CI 全绿。欢迎提 Issue、PR 或在 Discussions 交流想法！
