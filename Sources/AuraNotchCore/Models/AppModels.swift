import Foundation

public enum NotchTab: String, CaseIterable, Codable, Identifiable, Sendable {
    case cockpit = "cockpit"
    case todoPomodoro = "todoPomodoro"
    case music = "music"
    case shelfTools = "shelfTools"
    case launchpad = "launchpad"
    case aiChat = "aiChat"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cockpit: return AuraL10n.t("灵动方舱", en: "Cockpit")
        case .todoPomodoro: return AuraL10n.t("待办专注", en: "Focus")
        case .music: return AuraL10n.t("流光声域", en: "Music")
        case .shelfTools: return AuraL10n.t("暂存工具", en: "Shelf")
        case .launchpad: return AuraL10n.t("启动台", en: "Apps")
        case .aiChat: return AuraL10n.t("AI 协作", en: "AI")
        }
    }

    public var iconName: String {
        switch self {
        case .cockpit: return "square.grid.2x2.fill"
        case .todoPomodoro: return "checkmark.circle.badge.clock"
        case .music: return "waveform.badge.music"
        case .shelfTools: return "tray.and.arrow.down.fill"
        case .launchpad: return "square.grid.3x3.fill"
        case .aiChat: return "sparkles"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .cockpit: return "square.grid.2x2.fill"
        case .todoPomodoro: return "timer"
        case .music: return "music.note.list"
        case .shelfTools: return "tray.full.fill"
        case .launchpad: return "square.grid.3x3.fill"
        case .aiChat: return "sparkles"
        }
    }
}

public enum StudioSection: String, CaseIterable, Identifiable, Sendable {
    case dashboard
    case appearance
    case todoCalendar
    case pomodoro
    case musicLyrics
    case aiAssistant
    case notifications
    case shortcutsAbout

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .dashboard: return AuraL10n.t("灵动方舱与小组件", en: "Cockpit & Widgets")
        case .appearance: return AuraL10n.t("外观与多屏调节", en: "Appearance & Displays")
        case .todoCalendar: return AuraL10n.t("待办看板与日历", en: "Todos & Calendar")
        case .pomodoro: return AuraL10n.t("番茄工作法与统计", en: "Pomodoro & Stats")
        case .musicLyrics: return AuraL10n.t("流光声域与歌词", en: "Music & Lyrics")
        case .aiAssistant: return AuraL10n.t("AI 智能协作", en: "AI Assistant")
        case .notifications: return AuraL10n.t("实时通知与健康提醒", en: "Notifications & HUD")
        case .shortcutsAbout: return AuraL10n.t("快捷指令与关于", en: "Shortcuts & About")
        }
    }

    public var subtitle: String {
        switch self {
        case .dashboard: return AuraL10n.t("自定义展开态方舱卡片、自适应布局与临时速记", en: "Customize expanded Cockpit cards, adaptive layout, and scratchpad")
        case .appearance: return AuraL10n.t("刘海/胶囊形态、液态玻璃、多显示器尺寸、宠物与吊绳", en: "Notch/capsule shape, liquid glass materials, multi-monitor layout & language")
        case .todoCalendar: return AuraL10n.t("看板视图、带数字日历热力打卡（日/周/月）与时间线", en: "Kanban board, numbered check-in heatmap calendar, and Dida365/TickTick sync")
        case .pomodoro: return AuraL10n.t("心流专注周期、关联任务与效率复盘", en: "Flow focus intervals, task linkage, and session history")
        case .musicLyrics: return AuraL10n.t("Apple Music/Spotify/浏览器歌词同步、左下角弹幕与白噪音", en: "Apple Music & Spotify synced lyrics, floating danmaku, and ambient soundscapes")
        case .aiAssistant: return AuraL10n.t("DeepSeek/Qwen/GLM/OpenCode CLI 与 Option+1 悬浮胶囊", en: "DeepSeek/Qwen/GLM/OpenAI Vision streaming, OpenCode CLI & Option+1 capsule")
        case .notifications: return AuraL10n.t("喝水、久坐、入睡、充电、硬件 HUD、蓝牙与剪贴板历史", en: "Wellness alerts, charging, volume/brightness HUD, Bluetooth & clipboard history")
        case .shortcutsAbout: return AuraL10n.t("系统快捷指令上岛、版本更新检查与设计理念", en: "Quick system actions, GitHub release update checker, and design principles")
        }
    }

    public var sfSymbol: String {
        switch self {
        case .dashboard: return "rectangle.3.group.fill"
        case .appearance: return "paintbrush.pointed.fill"
        case .todoCalendar: return "calendar.badge.checkmark"
        case .pomodoro: return "flame.fill"
        case .musicLyrics: return "waveform.circle.fill"
        case .aiAssistant: return "brain.head.profile"
        case .notifications: return "bell.badge.waveform.fill"
        case .shortcutsAbout: return "command.square.fill"
        }
    }
}

public enum NotchMorphology: String, CaseIterable, Codable, Identifiable, Sendable {
    case classicNotch = "classicNotch"
    case floatingCapsule = "floatingCapsule"
    case minimalStrip = "minimalStrip"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .classicNotch: return AuraL10n.t("标准刘海融合形态", en: "Classic Notch")
        case .floatingCapsule: return AuraL10n.t("灵动悬浮胶囊形态", en: "Floating Capsule")
        case .minimalStrip: return AuraL10n.t("极简微光顶栏形态", en: "Minimal Top Strip")
        }
    }

    public var description: String {
        switch self {
        case .classicNotch: return AuraL10n.t("与 MacBook 物理刘海无缝融为一体，顶部圆滑内凹过渡", en: "Blends seamlessly with the physical MacBook camera notch")
        case .floatingCapsule: return AuraL10n.t("iPhone 风格独立悬浮灵动胶囊，适合外接显示器与无刘海机型", en: "Floating Dynamic Island pill ideal for external or non-notch displays")
        case .minimalStrip: return AuraL10n.t("收起时仅保留纤细流光状态条，极致节省顶部菜单栏空间", en: "Ultra-slim top status strip when collapsed to save menu bar space")
        }
    }
}

public enum NotchMaterialStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case pureBlack = "pureBlack"
    case liquidGlass = "liquidGlass"
    case ultraThinBlur = "ultraThinBlur"
    case auroraGlow = "auroraGlow"
    case transparentHud = "transparentHud"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pureBlack: return AuraL10n.t("深邃曜石黑 (OLED 刘海隐身)", en: "Pure Black (OLED Stealth)")
        case .liquidGlass: return AuraL10n.t("液态玻璃渐变 (Liquid Glass)", en: "Liquid Glass")
        case .ultraThinBlur: return AuraL10n.t("原生冰晶毛玻璃", en: "Ultra-Thin Frosted Blur")
        case .auroraGlow: return AuraL10n.t("流光霓虹呼吸边框", en: "Aurora Neon Glow")
        case .transparentHud: return AuraL10n.t("无界全透水晶 (适配非刘海屏)", en: "Transparent Crystal HUD")
        }
    }
}

public enum CompactLeftBadgeStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case timeProgressDay = "timeProgressDay"
    case timeProgressWeek = "timeProgressWeek"
    case timeProgressYear = "timeProgressYear"
    case weatherBadge = "weatherBadge"
    case systemLoad = "systemLoad"
    case pomodoroStatus = "pomodoroStatus"
    case customSymbol = "customSymbol"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .timeProgressDay: return "今日时间进度环"
        case .timeProgressWeek: return "本周时间进度环"
        case .timeProgressYear: return "年度时间进度环"
        case .weatherBadge: return "实时天气与温度"
        case .systemLoad: return "CPU / 内存仪表盘"
        case .pomodoroStatus: return "番茄钟专注倒计时"
        case .customSymbol: return "自选个性图标"
        }
    }
}

public enum CompactRightWingMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case lyricsTicker = "lyricsTicker"
    case activeAppLinkage = "activeAppLinkage"
    case networkBattery = "networkBattery"
    case nextTodo = "nextTodo"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .lyricsTicker: return "实时音乐歌词与律动"
        case .activeAppLinkage: return "前台应用实时联动"
        case .networkBattery: return "实时网速与电量状态"
        case .nextTodo: return "当前待办事项提醒"
        }
    }
}

public enum NotchPetStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case none = "none"
    case pixelCat = "pixelCat"
    case cyberCorgi = "cyberCorgi"
    case littleGhost = "littleGhost"
    case astroBot = "astroBot"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: return "关闭宠物"
        case .pixelCat: return "像素黑猫 (Black Cat)"
        case .cyberCorgi: return "赛博柯基 (Cyber Corgi)"
        case .littleGhost: return "小幽灵 (Boo Spirit)"
        case .astroBot: return "星际小机甲 (Astro Bot)"
        }
    }

    public var emojiAvatar: String {
        switch self {
        case .none: return ""
        case .pixelCat: return "🐈‍⬛"
        case .cyberCorgi: return "🐕"
        case .littleGhost: return "👻"
        case .astroBot: return "🤖"
        }
    }
}

public enum NoteColorTheme: String, CaseIterable, Codable, Identifiable, Sendable {
    case pureWhite = "pureWhite"
    case amber = "amber"
    case emerald = "emerald"
    case sky = "sky"
    case rose = "rose"
    case violet = "violet"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pureWhite: return "纯净白"
        case .amber: return "暖阳金"
        case .emerald: return "森系绿"
        case .sky: return "晴空蓝"
        case .rose: return "绯樱粉"
        case .violet: return "星云紫"
        }
    }
}

public enum CockpitWidgetKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case calendarCheckIn = "calendarCheckIn"
    case weatherForecast = "weatherForecast"
    case pomodoroPod = "pomodoroPod"
    case quickScratchpad = "quickScratchpad"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .calendarCheckIn: return AuraL10n.t("数字日历与打卡", en: "Check-In Calendar")
        case .weatherForecast: return AuraL10n.t("实时天气预报", en: "Live Weather")
        case .pomodoroPod: return AuraL10n.t("番茄专注迷你舱", en: "Pomodoro Pod")
        case .quickScratchpad: return AuraL10n.t("高亮临时速记", en: "Quick Scratchpad")
        }
    }

    public var sfSymbol: String {
        switch self {
        case .calendarCheckIn: return "calendar"
        case .weatherForecast: return "cloud.sun.fill"
        case .pomodoroPod: return "timer"
        case .quickScratchpad: return "note.text"
        }
    }
}

public struct LiveNotificationPayload: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var category: NotificationCategory
    public var title: String
    public var subtitle: String
    public var sfSymbol: String
    public var accentHex: String
    public var timestamp: Date

    public enum NotificationCategory: String, CaseIterable, Codable, Sendable {
        case hydration = "喝水提醒"
        case sedentary = "久坐提醒"
        case bedtime = "入睡提醒"
        case weatherAlert = "天气提醒"
        case charging = "充电状态"
        case systemStatus = "系统状态"
        case activeApp = "前台联动"
        case pomodoroDone = "专注完成"
        case pomodoroFocus = "开启专注"
    }

    public init(
        id: UUID = UUID(),
        category: NotificationCategory,
        title: String,
        subtitle: String,
        sfSymbol: String,
        accentHex: String = "#38BDF8",
        timestamp: Date = Date()
    ) {
        self.id = id
        self.category = category
        self.title = title
        self.subtitle = subtitle
        self.sfSymbol = sfSymbol
        self.accentHex = accentHex
        self.timestamp = timestamp
    }
}

/// Pure calculation of Notch geometry across built-in Notch screens and external non-notch monitors.
/// Solves AuraNotch user complaints about external display menu-bar piercing and sluggish resize.
public struct ScreenNotchGeometry: Equatable, Sendable {
    public let hasPhysicalNotch: Bool
    public let screenWidth: Double
    public let screenHeight: Double
    public let menuBarHeight: Double
    public let hardwareNotchWidth: Double
    public let compactWidth: Double
    public let compactHeight: Double
    public let expandedWidth: Double
    public let expandedHeight: Double

    public init(
        screenWidth: Double,
        screenHeight: Double,
        safeAreaTop: Double,
        leftAuxiliaryWidth: Double?,
        rightAuxiliaryWidth: Double?,
        systemStatusBarThickness: Double,
        compactWidthOffset: Double = 0,
        compactHeightOffset: Double = 0,
        userWidthOffset: Double = 0,
        userHeightOffset: Double = 0,
        hideSongTextInCompact: Bool = false,
        showCenteredLyricsStrip: Bool = false
    ) {
        self.screenWidth = screenWidth
        self.screenHeight = screenHeight
        self.hasPhysicalNotch = safeAreaTop > 0

        if safeAreaTop > 0 {
            // Built-in MacBook screen with physical camera housing notch:
            // align top row flush with safeAreaTop, plus optional 20pt centered lyrics row directly underneath.
            let notchBarHeight = max(safeAreaTop, 32.0)
            self.menuBarHeight = notchBarHeight
            if let leftW = leftAuxiliaryWidth, let rightW = rightAuxiliaryWidth, leftW > 0, rightW > 0 {
                let rawNotch = screenWidth - leftW - rightW
                self.hardwareNotchWidth = min(max(rawNotch, 160), 240)
            } else {
                self.hardwareNotchWidth = 188
            }
            let lyricsStripExtra: Double = showCenteredLyricsStrip ? 20.0 : 0.0
            let baseCompactH = notchBarHeight + lyricsStripExtra
            let minCompactH = showCenteredLyricsStrip ? (notchBarHeight + 12.0) : max(24.0, notchBarHeight - 8.0)
            let maxCompactH = baseCompactH + 28.0
            self.compactHeight = min(max(baseCompactH + compactHeightOffset, minCompactH), maxCompactH)
        } else {
            // External monitor or non-notch Mac: match systemStatusBarThickness by default so it never pierces below the menu bar
            // while allowing explicit user height customization via `compactHeightOffset`.
            let cleanBar = max(24, min(32, systemStatusBarThickness))
            self.menuBarHeight = cleanBar
            self.hardwareNotchWidth = 140
            self.compactHeight = min(max(cleanBar + compactHeightOffset, 22.0), 64.0)
        }

        let wingWidth: Double
        if hideSongTextInCompact {
            wingWidth = 56
        } else if self.hasPhysicalNotch && showCenteredLyricsStrip {
            // Lyrics render centered under the notch, so side wings stay slim and avoid crowding menu bar icons
            wingWidth = 64
        } else {
            wingWidth = 86
        }
        let minCompactW = max(200.0, self.hardwareNotchWidth + 32.0)
        let rawCompactW = self.hardwareNotchWidth + (wingWidth * 2) + compactWidthOffset
        self.compactWidth = min(max(rawCompactW, minCompactW), screenWidth - 80)

        let rawExpandedW = 640.0 + userWidthOffset
        self.expandedWidth = min(max(rawExpandedW, 540), screenWidth - 40)

        let rawExpandedH = 316.0 + userHeightOffset
        self.expandedHeight = min(max(rawExpandedH, 230), screenHeight * 0.65)
    }
}

/// Time progress calculator for the compact left badge (Day / Week / Year progress).
public struct TimeProgressCalculator: Sendable {
    private static func dayLengthSeconds(for startOfDay: Date, calendar: Calendar) -> TimeInterval {
        if let nextDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) {
            let delta = nextDay.timeIntervalSince(startOfDay)
            if delta > 0 { return delta }
        }
        return 86400.0
    }

    public static func progress(for style: CompactLeftBadgeStyle, at date: Date = Date(), calendar: Calendar = .current) -> (fraction: Double, label: String) {
        switch style {
        case .timeProgressDay:
            let startOfDay = calendar.startOfDay(for: date)
            let dayLen = dayLengthSeconds(for: startOfDay, calendar: calendar)
            let elapsed = date.timeIntervalSince(startOfDay)
            let fraction = min(max(elapsed / dayLen, 0.0), 1.0)
            return (fraction, "日 \(Int((fraction * 100).rounded()))%")
        case .timeProgressWeek:
            let weekday = calendar.component(.weekday, from: date)
            // Normalize Monday=1...Sunday=7
            let dayIndex = (weekday + 5) % 7
            let startOfDay = calendar.startOfDay(for: date)
            let dayLen = dayLengthSeconds(for: startOfDay, calendar: calendar)
            let dayFraction = min(max(date.timeIntervalSince(startOfDay) / dayLen, 0.0), 1.0)
            let fraction = min(max((Double(dayIndex) + dayFraction) / 7.0, 0.0), 1.0)
            return (fraction, "周 \(Int((fraction * 100).rounded()))%")
        case .timeProgressYear:
            let year = calendar.component(.year, from: date)
            var comps = DateComponents()
            comps.year = year
            comps.month = 1
            comps.day = 1
            let startOfYear = calendar.date(from: comps) ?? date
            comps.year = year + 1
            let endOfYear = calendar.date(from: comps) ?? date.addingTimeInterval(365 * 86400)
            let total = max(endOfYear.timeIntervalSince(startOfYear), 1)
            let elapsed = date.timeIntervalSince(startOfYear)
            let fraction = min(max(elapsed / total, 0.0), 1.0)
            return (fraction, "年 \(Int((fraction * 100).rounded()))%")
        default:
            return (0.5, "")
        }
    }
}
