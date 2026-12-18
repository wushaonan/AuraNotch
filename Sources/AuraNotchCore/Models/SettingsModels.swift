import Foundation

public struct WeatherSnapshot: Codable, Equatable, Sendable {
    public var city: String
    public var temperatureCelsius: Double
    public var highCelsius: Double
    public var lowCelsius: Double
    public var conditionText: String
    public var sfSymbol: String
    public var humidityPercent: Int
    public var windSpeedKph: Double
    public var hourlyForecast: [HourlyForecastPoint]
    public var updatedAt: Date

    public struct HourlyForecastPoint: Identifiable, Codable, Equatable, Sendable {
        public var id: String
        public var hourLabel: String
        public var tempCelsius: Double
        public var sfSymbol: String

        public init(id: String = UUID().uuidString, hourLabel: String, tempCelsius: Double, sfSymbol: String) {
            self.id = id
            self.hourLabel = hourLabel
            self.tempCelsius = tempCelsius
            self.sfSymbol = sfSymbol
        }
    }

    public init(
        city: String = "上海",
        temperatureCelsius: Double = 22.0,
        highCelsius: Double = 25.0,
        lowCelsius: Double = 17.0,
        conditionText: String = "晴间多云",
        sfSymbol: String = "cloud.sun.fill",
        humidityPercent: Int = 58,
        windSpeedKph: Double = 12.0,
        hourlyForecast: [HourlyForecastPoint] = [
            HourlyForecastPoint(hourLabel: "现在", tempCelsius: 22.0, sfSymbol: "cloud.sun.fill"),
            HourlyForecastPoint(hourLabel: "14:00", tempCelsius: 24.0, sfSymbol: "sun.max.fill"),
            HourlyForecastPoint(hourLabel: "17:00", tempCelsius: 21.0, sfSymbol: "cloud.sun.fill"),
            HourlyForecastPoint(hourLabel: "20:00", tempCelsius: 19.0, sfSymbol: "moon.stars.fill")
        ],
        updatedAt: Date = Date()
    ) {
        self.city = city
        self.temperatureCelsius = temperatureCelsius
        self.highCelsius = highCelsius
        self.lowCelsius = lowCelsius
        self.conditionText = conditionText
        self.sfSymbol = sfSymbol
        self.humidityPercent = humidityPercent
        self.windSpeedKph = windSpeedKph
        self.hourlyForecast = hourlyForecast
        self.updatedAt = updatedAt
    }
}

public struct ClipboardHistoryItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var text: String
    public var isPinned: Bool
    public var copiedAt: Date

    public init(id: UUID = UUID(), text: String, isPinned: Bool = false, copiedAt: Date = Date()) {
        self.id = id
        self.text = text
        self.isPinned = isPinned
        self.copiedAt = copiedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        self.isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        self.copiedAt = try c.decodeIfPresent(Date.self, forKey: .copiedAt) ?? Date()
    }
}

public struct UpcomingMeetingEvent: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var startDate: Date
    public var endDate: Date
    public var location: String
    public var meetingURL: String?
    public var sourceName: String

    public init(
        id: String,
        title: String,
        startDate: Date,
        endDate: Date,
        location: String = "",
        meetingURL: String? = nil,
        sourceName: String = "日程"
    ) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.location = location
        self.meetingURL = meetingURL
        self.sourceName = sourceName
    }

    public func isOngoing(at now: Date = Date()) -> Bool {
        startDate <= now && endDate > now
    }

    public func minutesUntilStart(from now: Date = Date()) -> Int {
        Int((startDate.timeIntervalSince(now) / 60.0).rounded(.up))
    }
}

public struct FileShelfItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var filePath: String
    public var fileName: String
    public var fileExtension: String
    public var fileSizeBytes: Int64
    public var isDirectory: Bool
    public var addedAt: Date

    public var isImage: Bool {
        guard !isDirectory else { return false }
        let ext = fileExtension.lowercased()
        return ["png", "jpg", "jpeg", "webp", "heic", "gif", "tiff"].contains(ext)
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }

    public init(
        id: UUID = UUID(),
        filePath: String,
        fileName: String,
        fileExtension: String,
        fileSizeBytes: Int64,
        isDirectory: Bool = false,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.filePath = filePath
        self.fileName = fileName
        self.fileExtension = fileExtension
        self.fileSizeBytes = fileSizeBytes
        self.isDirectory = isDirectory
        self.addedAt = addedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, filePath, fileName, fileExtension, fileSizeBytes, isDirectory, addedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.filePath = try c.decode(String.self, forKey: .filePath)
        self.fileName = try c.decode(String.self, forKey: .fileName)
        self.fileExtension = try c.decodeIfPresent(String.self, forKey: .fileExtension) ?? "file"
        self.fileSizeBytes = try c.decodeIfPresent(Int64.self, forKey: .fileSizeBytes) ?? 0
        self.isDirectory = try c.decodeIfPresent(Bool.self, forKey: .isDirectory) ?? false
        self.addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
    }
}

public struct QuickActionShortcut: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var subtitle: String
    public var sfSymbol: String
    public var accentHex: String
    public var actionKind: ActionKind

    public enum ActionKind: String, Codable, Sendable {
        case toggleDarkMode
        case interactiveScreenshot
        case scrollingScreenshot
        case lockScreen
        case cleanClipboard
        case toggleDesktopIcons
        case openActivityMonitor
        case triggerHydrationAlert
        case openFloatingAICapsule
        case cleanMemoryAndDisk
    }

    public init(
        id: String,
        title: String,
        subtitle: String,
        sfSymbol: String,
        accentHex: String,
        actionKind: ActionKind
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.sfSymbol = sfSymbol
        self.accentHex = accentHex
        self.actionKind = actionKind
    }

    public static let defaultShortcuts: [QuickActionShortcut] = [
        QuickActionShortcut(
            id: "dark_mode",
            title: "深浅色外观切换",
            subtitle: "一键切换系统暗黑/明亮模式",
            sfSymbol: "moon.circle.fill",
            accentHex: "#6366F1",
            actionKind: .toggleDarkMode
        ),
        QuickActionShortcut(
            id: "screenshot",
            title: "区域选定截屏",
            subtitle: "调用 macOS 原生选区截图",
            sfSymbol: "viewfinder.rectangular",
            accentHex: "#38BDF8",
            actionKind: .interactiveScreenshot
        ),
        QuickActionShortcut(
            id: "scrolling_screenshot",
            title: "滚动长截屏",
            subtitle: "框选区域后滚动自动无缝拼接长图",
            sfSymbol: "rectangle.expand.vertical",
            accentHex: "#0EA5E9",
            actionKind: .scrollingScreenshot
        ),
        QuickActionShortcut(
            id: "ai_capsule",
            title: "唤起 AI 悬浮胶囊",
            subtitle: "快捷键 ⌥+1 随时提问",
            sfSymbol: "sparkles.rectangle.stack.fill",
            accentHex: "#A855F7",
            actionKind: .openFloatingAICapsule
        ),
        QuickActionShortcut(
            id: "clean_clipboard",
            title: "净化剪贴板格式",
            subtitle: "去除富文本样式保留纯文本",
            sfSymbol: "doc.on.clipboard.fill",
            accentHex: "#10B981",
            actionKind: .cleanClipboard
        ),
        QuickActionShortcut(
            id: "desktop_icons",
            title: "桌面图标显隐",
            subtitle: "演示/录屏时一键隐藏桌面文件",
            sfSymbol: "menubar.dock.rectangle",
            accentHex: "#F59E0B",
            actionKind: .toggleDesktopIcons
        ),
        QuickActionShortcut(
            id: "clean_memory_disk",
            title: "清理缓存释放空间",
            subtitle: "释放内存缓存与临时归档文件",
            sfSymbol: "sparkles.rectangle.stack",
            accentHex: "#14B8A6",
            actionKind: .cleanMemoryAndDisk
        ),
        QuickActionShortcut(
            id: "lock_screen",
            title: "立即锁定屏幕",
            subtitle: "离开工位保护隐私安全",
            sfSymbol: "lock.shield.fill",
            accentHex: "#EF4444",
            actionKind: .lockScreen
        )
    ]
}

public struct AuraNotchSettings: Codable, Equatable, Sendable {
    // Morphology & Visuals
    public var morphology: NotchMorphology
    public var materialStyle: NotchMaterialStyle
    public var leftBadgeStyle: CompactLeftBadgeStyle
    public var rightWingMode: CompactRightWingMode
    public var customSymbolName: String
    public var notchPetStyle: NotchPetStyle
    public var showPullCordAnimation: Bool
    public var showPinButtonInNotch: Bool
    public var hideInFullscreenApps: Bool

    // Geometry, Display & Responsiveness
    public var selectedScreenIndex: Int
    /// Collapsed (compact) island horizontal width offset in points.
    public var compactWidthOffset: Double
    /// Collapsed (compact) island vertical height offset in points.
    public var compactHeightOffset: Double
    /// Expanded island horizontal width offset in points.
    public var widthOffset: Double
    /// Expanded island vertical height offset in points.
    public var heightOffset: Double
    public var collapseDebounceMs: Int
    public var expandOnHover: Bool
    public var nonActivatingHoverMode: Bool

    // Cockpit Widgets (Adaptive flex width)
    public var enabledCockpitWidgets: [CockpitWidgetKind]
    public var adaptiveStretchWidgets: Bool

    // Scratchpad
    public var scratchpadText: String
    public var scratchpadColorTheme: NoteColorTheme
    public var scratchpadFontSize: Double

    // Music & Lyrics
    public var showSongTitleInCompact: Bool
    public var showLyricsInCompact: Bool
    public var enableBottomLeftLyricDanmaku: Bool
    public var preferredMusicSource: MusicPlayerSource
    public var customLyricsLRC: String

    // AI Assistant & Hotkeys
    public var selectedAIModel: AIModelPreset
    public var customAIBaseURL: String
    public var customAIModelName: String
    public var aiAPIKey: String
    public var enableOption1FloatingCapsule: Bool
    public var enableOptionTildeNotchToggle: Bool

    // Health & System Reminders
    public var enableHydrationReminder: Bool
    public var hydrationIntervalMinutes: Int
    public var enableSedentaryReminder: Bool
    public var sedentaryIntervalMinutes: Int
    public var enableBedtimeReminder: Bool
    public var bedtimeHour: Int
    public var enableChargingAnimation: Bool
    public var enableActiveAppLinkageNotification: Bool
    public var notificationSoundEnabled: Bool

    // Weather & Third-Party Integrations
    public var weatherCity: String
    public var didaSync: DidaSyncConfig
    public var openCode: OpenCodeConfig
    public var enableClipboardHistory: Bool
    public var enableHardwareHUD: Bool
    public var enableBluetoothPopup: Bool
    public var enableSystemCalendarSync: Bool
    public var wecomICSURL: String
    public var enableAutomaticUpdateCheck: Bool
    public var appLanguage: AppLanguage
    public var enableResourceGuardAlerts: Bool

    public init(
        morphology: NotchMorphology = .classicNotch,
        materialStyle: NotchMaterialStyle = .liquidGlass,
        leftBadgeStyle: CompactLeftBadgeStyle = .timeProgressDay,
        rightWingMode: CompactRightWingMode = .lyricsTicker,
        customSymbolName: String = "sparkles",
        notchPetStyle: NotchPetStyle = .pixelCat,
        showPullCordAnimation: Bool = true,
        showPinButtonInNotch: Bool = true,
        hideInFullscreenApps: Bool = false,
        selectedScreenIndex: Int = 0,
        compactWidthOffset: Double = 0,
        compactHeightOffset: Double = 0,
        widthOffset: Double = 0,
        heightOffset: Double = 0,
        collapseDebounceMs: Int = 150,
        expandOnHover: Bool = true,
        nonActivatingHoverMode: Bool = true,
        enabledCockpitWidgets: [CockpitWidgetKind] = CockpitWidgetKind.allCases,
        adaptiveStretchWidgets: Bool = true,
        scratchpadText: String = "💡 临时灵感速记：\n• 双击刘海或悬停即刻展开效率岛\n• 拖拽任意图片/文档到暂存区一键压缩转换\n• 按 ⌥ + 1 随时呼出 AI 悬浮胶囊",
        scratchpadColorTheme: NoteColorTheme = .amber,
        scratchpadFontSize: Double = 13.0,
        showSongTitleInCompact: Bool = true,
        showLyricsInCompact: Bool = true,
        enableBottomLeftLyricDanmaku: Bool = false,
        preferredMusicSource: MusicPlayerSource = .autoDetect,
        customLyricsLRC: String = "",
        selectedAIModel: AIModelPreset = .deepSeekV3,
        customAIBaseURL: String = "https://api.deepseek.com/v1",
        customAIModelName: String = "deepseek-chat",
        aiAPIKey: String = "",
        enableOption1FloatingCapsule: Bool = true,
        enableOptionTildeNotchToggle: Bool = true,
        enableHydrationReminder: Bool = true,
        hydrationIntervalMinutes: Int = 45,
        enableSedentaryReminder: Bool = true,
        sedentaryIntervalMinutes: Int = 60,
        enableBedtimeReminder: Bool = true,
        bedtimeHour: Int = 23,
        enableChargingAnimation: Bool = true,
        enableActiveAppLinkageNotification: Bool = true,
        notificationSoundEnabled: Bool = true,
        weatherCity: String = "上海",
        didaSync: DidaSyncConfig = DidaSyncConfig(),
        openCode: OpenCodeConfig = OpenCodeConfig(),
        enableClipboardHistory: Bool = true,
        enableHardwareHUD: Bool = true,
        enableBluetoothPopup: Bool = true,
        enableSystemCalendarSync: Bool = false,
        wecomICSURL: String = "",
        enableAutomaticUpdateCheck: Bool = true,
        appLanguage: AppLanguage = .system,
        enableResourceGuardAlerts: Bool = true
    ) {
        self.morphology = morphology
        self.materialStyle = materialStyle
        self.leftBadgeStyle = leftBadgeStyle
        self.rightWingMode = rightWingMode
        self.customSymbolName = customSymbolName
        self.notchPetStyle = notchPetStyle
        self.showPullCordAnimation = showPullCordAnimation
        self.showPinButtonInNotch = showPinButtonInNotch
        self.hideInFullscreenApps = hideInFullscreenApps
        self.selectedScreenIndex = max(0, selectedScreenIndex)
        self.compactWidthOffset = compactWidthOffset
        self.compactHeightOffset = compactHeightOffset
        self.widthOffset = widthOffset
        self.heightOffset = heightOffset
        self.collapseDebounceMs = collapseDebounceMs
        self.expandOnHover = expandOnHover
        self.nonActivatingHoverMode = nonActivatingHoverMode
        self.enabledCockpitWidgets = enabledCockpitWidgets
        self.adaptiveStretchWidgets = adaptiveStretchWidgets
        self.scratchpadText = scratchpadText
        self.scratchpadColorTheme = scratchpadColorTheme
        self.scratchpadFontSize = scratchpadFontSize
        self.showSongTitleInCompact = showSongTitleInCompact
        self.showLyricsInCompact = showLyricsInCompact
        self.enableBottomLeftLyricDanmaku = enableBottomLeftLyricDanmaku
        self.preferredMusicSource = preferredMusicSource
        self.customLyricsLRC = customLyricsLRC
        self.selectedAIModel = selectedAIModel
        self.customAIBaseURL = customAIBaseURL
        self.customAIModelName = customAIModelName
        self.aiAPIKey = aiAPIKey
        self.enableOption1FloatingCapsule = enableOption1FloatingCapsule
        self.enableOptionTildeNotchToggle = enableOptionTildeNotchToggle
        self.enableHydrationReminder = enableHydrationReminder
        self.hydrationIntervalMinutes = hydrationIntervalMinutes
        self.enableSedentaryReminder = enableSedentaryReminder
        self.sedentaryIntervalMinutes = sedentaryIntervalMinutes
        self.enableBedtimeReminder = enableBedtimeReminder
        self.bedtimeHour = bedtimeHour
        self.enableChargingAnimation = enableChargingAnimation
        self.enableActiveAppLinkageNotification = enableActiveAppLinkageNotification
        self.notificationSoundEnabled = notificationSoundEnabled
        self.weatherCity = weatherCity
        self.didaSync = didaSync
        self.openCode = openCode
        self.enableClipboardHistory = enableClipboardHistory
        self.enableHardwareHUD = enableHardwareHUD
        self.enableBluetoothPopup = enableBluetoothPopup
        self.enableSystemCalendarSync = enableSystemCalendarSync
        self.wecomICSURL = wecomICSURL
        self.enableAutomaticUpdateCheck = enableAutomaticUpdateCheck
        self.appLanguage = appLanguage
        self.enableResourceGuardAlerts = enableResourceGuardAlerts
    }

    enum CodingKeys: String, CodingKey {
        case morphology, materialStyle, leftBadgeStyle, rightWingMode, customSymbolName, notchPetStyle
        case showPullCordAnimation, showPinButtonInNotch, hideInFullscreenApps
        case selectedScreenIndex, compactWidthOffset, compactHeightOffset, widthOffset, heightOffset, collapseDebounceMs, expandOnHover, nonActivatingHoverMode
        case enabledCockpitWidgets, adaptiveStretchWidgets
        case scratchpadText, scratchpadColorTheme, scratchpadFontSize
        case showSongTitleInCompact, showLyricsInCompact, enableBottomLeftLyricDanmaku, preferredMusicSource, customLyricsLRC
        case selectedAIModel, customAIBaseURL, customAIModelName, aiAPIKey, enableOption1FloatingCapsule, enableOptionTildeNotchToggle
        case enableHydrationReminder, hydrationIntervalMinutes, enableSedentaryReminder, sedentaryIntervalMinutes
        case enableBedtimeReminder, bedtimeHour, enableChargingAnimation, enableActiveAppLinkageNotification, notificationSoundEnabled
        case weatherCity, didaSync, openCode
        case enableClipboardHistory, enableHardwareHUD, enableBluetoothPopup, enableSystemCalendarSync, wecomICSURL, enableAutomaticUpdateCheck, appLanguage, enableResourceGuardAlerts
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AuraNotchSettings()
        self.morphology = (try? c.decodeIfPresent(NotchMorphology.self, forKey: .morphology)) ?? d.morphology
        self.materialStyle = (try? c.decodeIfPresent(NotchMaterialStyle.self, forKey: .materialStyle)) ?? d.materialStyle
        self.leftBadgeStyle = (try? c.decodeIfPresent(CompactLeftBadgeStyle.self, forKey: .leftBadgeStyle)) ?? d.leftBadgeStyle
        self.rightWingMode = (try? c.decodeIfPresent(CompactRightWingMode.self, forKey: .rightWingMode)) ?? d.rightWingMode
        self.customSymbolName = (try? c.decodeIfPresent(String.self, forKey: .customSymbolName)) ?? d.customSymbolName
        self.notchPetStyle = (try? c.decodeIfPresent(NotchPetStyle.self, forKey: .notchPetStyle)) ?? d.notchPetStyle
        self.showPullCordAnimation = (try? c.decodeIfPresent(Bool.self, forKey: .showPullCordAnimation)) ?? d.showPullCordAnimation
        self.showPinButtonInNotch = (try? c.decodeIfPresent(Bool.self, forKey: .showPinButtonInNotch)) ?? d.showPinButtonInNotch
        self.hideInFullscreenApps = (try? c.decodeIfPresent(Bool.self, forKey: .hideInFullscreenApps)) ?? d.hideInFullscreenApps
        self.selectedScreenIndex = max(0, (try? c.decodeIfPresent(Int.self, forKey: .selectedScreenIndex)) ?? d.selectedScreenIndex)
        self.widthOffset = min(max((try? c.decodeIfPresent(Double.self, forKey: .widthOffset)) ?? d.widthOffset, -300), 300)
        self.heightOffset = min(max((try? c.decodeIfPresent(Double.self, forKey: .heightOffset)) ?? d.heightOffset, -160), 260)
        // Migrate legacy configs seamlessly: if `compactWidthOffset` was not persisted yet, inherit previous `widthOffset` clamped to compact bounds
        let decodedCompactW = (try? c.decodeIfPresent(Double.self, forKey: .compactWidthOffset)) ?? self.widthOffset
        self.compactWidthOffset = min(max(decodedCompactW, -160), 240)
        self.compactHeightOffset = min(max((try? c.decodeIfPresent(Double.self, forKey: .compactHeightOffset)) ?? d.compactHeightOffset, -18), 40)
        self.collapseDebounceMs = min(max((try? c.decodeIfPresent(Int.self, forKey: .collapseDebounceMs)) ?? d.collapseDebounceMs, 50), 2000)
        self.expandOnHover = (try? c.decodeIfPresent(Bool.self, forKey: .expandOnHover)) ?? d.expandOnHover
        self.nonActivatingHoverMode = (try? c.decodeIfPresent(Bool.self, forKey: .nonActivatingHoverMode)) ?? d.nonActivatingHoverMode
        if let rawWidgets = try? c.decodeIfPresent([String].self, forKey: .enabledCockpitWidgets) {
            let parsed = rawWidgets.compactMap { CockpitWidgetKind(rawValue: $0) }
            self.enabledCockpitWidgets = parsed.isEmpty ? d.enabledCockpitWidgets : parsed
        } else {
            self.enabledCockpitWidgets = (try? c.decodeIfPresent([CockpitWidgetKind].self, forKey: .enabledCockpitWidgets)) ?? d.enabledCockpitWidgets
        }
        self.adaptiveStretchWidgets = (try? c.decodeIfPresent(Bool.self, forKey: .adaptiveStretchWidgets)) ?? d.adaptiveStretchWidgets
        self.scratchpadText = (try? c.decodeIfPresent(String.self, forKey: .scratchpadText)) ?? d.scratchpadText
        self.scratchpadColorTheme = (try? c.decodeIfPresent(NoteColorTheme.self, forKey: .scratchpadColorTheme)) ?? d.scratchpadColorTheme
        self.scratchpadFontSize = min(max((try? c.decodeIfPresent(Double.self, forKey: .scratchpadFontSize)) ?? d.scratchpadFontSize, 10), 28)
        self.showSongTitleInCompact = (try? c.decodeIfPresent(Bool.self, forKey: .showSongTitleInCompact)) ?? d.showSongTitleInCompact
        self.showLyricsInCompact = (try? c.decodeIfPresent(Bool.self, forKey: .showLyricsInCompact)) ?? d.showLyricsInCompact
        self.enableBottomLeftLyricDanmaku = (try? c.decodeIfPresent(Bool.self, forKey: .enableBottomLeftLyricDanmaku)) ?? d.enableBottomLeftLyricDanmaku
        self.preferredMusicSource = (try? c.decodeIfPresent(MusicPlayerSource.self, forKey: .preferredMusicSource)) ?? d.preferredMusicSource
        self.customLyricsLRC = (try? c.decodeIfPresent(String.self, forKey: .customLyricsLRC)) ?? d.customLyricsLRC
        self.selectedAIModel = (try? c.decodeIfPresent(AIModelPreset.self, forKey: .selectedAIModel)) ?? d.selectedAIModel
        self.customAIBaseURL = (try? c.decodeIfPresent(String.self, forKey: .customAIBaseURL)) ?? d.customAIBaseURL
        self.customAIModelName = (try? c.decodeIfPresent(String.self, forKey: .customAIModelName)) ?? d.customAIModelName
        self.aiAPIKey = (try? c.decodeIfPresent(String.self, forKey: .aiAPIKey)) ?? d.aiAPIKey
        self.enableOption1FloatingCapsule = (try? c.decodeIfPresent(Bool.self, forKey: .enableOption1FloatingCapsule)) ?? d.enableOption1FloatingCapsule
        self.enableOptionTildeNotchToggle = (try? c.decodeIfPresent(Bool.self, forKey: .enableOptionTildeNotchToggle)) ?? d.enableOptionTildeNotchToggle
        self.enableHydrationReminder = (try? c.decodeIfPresent(Bool.self, forKey: .enableHydrationReminder)) ?? d.enableHydrationReminder
        self.hydrationIntervalMinutes = min(max((try? c.decodeIfPresent(Int.self, forKey: .hydrationIntervalMinutes)) ?? d.hydrationIntervalMinutes, 5), 480)
        self.enableSedentaryReminder = (try? c.decodeIfPresent(Bool.self, forKey: .enableSedentaryReminder)) ?? d.enableSedentaryReminder
        self.sedentaryIntervalMinutes = min(max((try? c.decodeIfPresent(Int.self, forKey: .sedentaryIntervalMinutes)) ?? d.sedentaryIntervalMinutes, 10), 480)
        self.enableBedtimeReminder = (try? c.decodeIfPresent(Bool.self, forKey: .enableBedtimeReminder)) ?? d.enableBedtimeReminder
        self.bedtimeHour = min(max((try? c.decodeIfPresent(Int.self, forKey: .bedtimeHour)) ?? d.bedtimeHour, 0), 23)
        self.enableChargingAnimation = (try? c.decodeIfPresent(Bool.self, forKey: .enableChargingAnimation)) ?? d.enableChargingAnimation
        self.enableActiveAppLinkageNotification = (try? c.decodeIfPresent(Bool.self, forKey: .enableActiveAppLinkageNotification)) ?? d.enableActiveAppLinkageNotification
        self.notificationSoundEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .notificationSoundEnabled)) ?? d.notificationSoundEnabled
        self.weatherCity = (try? c.decodeIfPresent(String.self, forKey: .weatherCity)) ?? d.weatherCity
        self.didaSync = (try? c.decodeIfPresent(DidaSyncConfig.self, forKey: .didaSync)) ?? d.didaSync
        self.openCode = (try? c.decodeIfPresent(OpenCodeConfig.self, forKey: .openCode)) ?? d.openCode
        self.enableClipboardHistory = (try? c.decodeIfPresent(Bool.self, forKey: .enableClipboardHistory)) ?? d.enableClipboardHistory
        self.enableHardwareHUD = (try? c.decodeIfPresent(Bool.self, forKey: .enableHardwareHUD)) ?? d.enableHardwareHUD
        self.enableBluetoothPopup = (try? c.decodeIfPresent(Bool.self, forKey: .enableBluetoothPopup)) ?? d.enableBluetoothPopup
        self.enableSystemCalendarSync = (try? c.decodeIfPresent(Bool.self, forKey: .enableSystemCalendarSync)) ?? d.enableSystemCalendarSync
        self.wecomICSURL = (try? c.decodeIfPresent(String.self, forKey: .wecomICSURL)) ?? d.wecomICSURL
        self.enableAutomaticUpdateCheck = (try? c.decodeIfPresent(Bool.self, forKey: .enableAutomaticUpdateCheck)) ?? d.enableAutomaticUpdateCheck
        self.appLanguage = (try? c.decodeIfPresent(AppLanguage.self, forKey: .appLanguage)) ?? d.appLanguage
        self.enableResourceGuardAlerts = (try? c.decodeIfPresent(Bool.self, forKey: .enableResourceGuardAlerts)) ?? d.enableResourceGuardAlerts
    }

    /// Encodes all user preferences while intentionally excluding `aiAPIKey`,
    /// which is stored exclusively in macOS Keychain via `KeychainSecretStore`.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(morphology, forKey: .morphology)
        try c.encode(materialStyle, forKey: .materialStyle)
        try c.encode(leftBadgeStyle, forKey: .leftBadgeStyle)
        try c.encode(rightWingMode, forKey: .rightWingMode)
        try c.encode(customSymbolName, forKey: .customSymbolName)
        try c.encode(notchPetStyle, forKey: .notchPetStyle)
        try c.encode(showPullCordAnimation, forKey: .showPullCordAnimation)
        try c.encode(showPinButtonInNotch, forKey: .showPinButtonInNotch)
        try c.encode(hideInFullscreenApps, forKey: .hideInFullscreenApps)
        try c.encode(selectedScreenIndex, forKey: .selectedScreenIndex)
        try c.encode(compactWidthOffset, forKey: .compactWidthOffset)
        try c.encode(compactHeightOffset, forKey: .compactHeightOffset)
        try c.encode(widthOffset, forKey: .widthOffset)
        try c.encode(heightOffset, forKey: .heightOffset)
        try c.encode(collapseDebounceMs, forKey: .collapseDebounceMs)
        try c.encode(expandOnHover, forKey: .expandOnHover)
        try c.encode(nonActivatingHoverMode, forKey: .nonActivatingHoverMode)
        try c.encode(enabledCockpitWidgets, forKey: .enabledCockpitWidgets)
        try c.encode(adaptiveStretchWidgets, forKey: .adaptiveStretchWidgets)
        try c.encode(scratchpadText, forKey: .scratchpadText)
        try c.encode(scratchpadColorTheme, forKey: .scratchpadColorTheme)
        try c.encode(scratchpadFontSize, forKey: .scratchpadFontSize)
        try c.encode(showSongTitleInCompact, forKey: .showSongTitleInCompact)
        try c.encode(showLyricsInCompact, forKey: .showLyricsInCompact)
        try c.encode(enableBottomLeftLyricDanmaku, forKey: .enableBottomLeftLyricDanmaku)
        try c.encode(preferredMusicSource, forKey: .preferredMusicSource)
        try c.encode(customLyricsLRC, forKey: .customLyricsLRC)
        try c.encode(selectedAIModel, forKey: .selectedAIModel)
        try c.encode(customAIBaseURL, forKey: .customAIBaseURL)
        try c.encode(customAIModelName, forKey: .customAIModelName)
        // Intentionally omit `aiAPIKey` from JSON persistence on disk.
        try c.encode(enableOption1FloatingCapsule, forKey: .enableOption1FloatingCapsule)
        try c.encode(enableOptionTildeNotchToggle, forKey: .enableOptionTildeNotchToggle)
        try c.encode(enableHydrationReminder, forKey: .enableHydrationReminder)
        try c.encode(hydrationIntervalMinutes, forKey: .hydrationIntervalMinutes)
        try c.encode(enableSedentaryReminder, forKey: .enableSedentaryReminder)
        try c.encode(sedentaryIntervalMinutes, forKey: .sedentaryIntervalMinutes)
        try c.encode(enableBedtimeReminder, forKey: .enableBedtimeReminder)
        try c.encode(bedtimeHour, forKey: .bedtimeHour)
        try c.encode(enableChargingAnimation, forKey: .enableChargingAnimation)
        try c.encode(enableActiveAppLinkageNotification, forKey: .enableActiveAppLinkageNotification)
        try c.encode(notificationSoundEnabled, forKey: .notificationSoundEnabled)
        try c.encode(weatherCity, forKey: .weatherCity)
        try c.encode(didaSync, forKey: .didaSync)
        try c.encode(openCode, forKey: .openCode)
        try c.encode(enableClipboardHistory, forKey: .enableClipboardHistory)
        try c.encode(enableHardwareHUD, forKey: .enableHardwareHUD)
        try c.encode(enableBluetoothPopup, forKey: .enableBluetoothPopup)
        try c.encode(enableSystemCalendarSync, forKey: .enableSystemCalendarSync)
        try c.encode(wecomICSURL, forKey: .wecomICSURL)
        try c.encode(enableAutomaticUpdateCheck, forKey: .enableAutomaticUpdateCheck)
        try c.encode(appLanguage, forKey: .appLanguage)
        try c.encode(enableResourceGuardAlerts, forKey: .enableResourceGuardAlerts)
    }
}

/// Pure, layout-independent hotkey matcher for Option+1 (keyCode 18) and Option+`/Option+~ (keyCode 50).
public struct HotkeyMatcher: Sendable {
    public static let kVK_ANSI_1: UInt16 = 18
    public static let kVK_ANSI_Grave: UInt16 = 50

    public static func matchesOption1(
        keyCode: UInt16,
        hasOption: Bool,
        hasCommand: Bool,
        hasControl: Bool,
        hasShift: Bool = false,
        charactersIgnoringModifiers: String?
    ) -> Bool {
        guard hasOption && !hasCommand && !hasControl && !hasShift else { return false }
        if keyCode == kVK_ANSI_1 { return true }
        if let chars = charactersIgnoringModifiers {
            return chars == "1" || chars == "¡"
        }
        return false
    }

    public static func matchesOptionTilde(
        keyCode: UInt16,
        hasOption: Bool,
        hasCommand: Bool,
        hasControl: Bool,
        hasShift: Bool = false,
        charactersIgnoringModifiers: String?
    ) -> Bool {
        guard hasOption && !hasCommand && !hasControl && !hasShift else { return false }
        if keyCode == kVK_ANSI_Grave { return true }
        if let chars = charactersIgnoringModifiers {
            return chars == "`" || chars == "~" || chars == "±" || chars == "§"
        }
        return false
    }
}

