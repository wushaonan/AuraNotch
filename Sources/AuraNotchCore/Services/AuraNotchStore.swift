import Foundation
import AppKit
import Combine

@MainActor
public final class AuraNotchStore: ObservableObject {
    // MARK: - Island UI State
    @Published public var isExpanded: Bool = false
    @Published public var isPinnedExpanded: Bool = false
    @Published public var activeNotchTab: NotchTab = .cockpit
    @Published public var activeStudioSection: StudioSection = .dashboard
    @Published public var isCameraMirrorActive: Bool = false
    @Published public var isFloatingAICapsuleVisible: Bool = false

    // MARK: - Settings
    @Published public var settings: AuraNotchSettings {
        didSet {
            if settings.appLanguage != oldValue.appLanguage {
                AuraL10n.setLanguage(settings.appLanguage)
            }
            if !isSavingSuppressed && settings.aiAPIKey != oldValue.aiAPIKey {
                secretStore.writeSecret(settings.aiAPIKey, account: AuraNotchSecretAccount.aiAPIKey)
            }
            saveStateToDisk()
        }
    }

    // MARK: - Todo & Calendar State
    @Published public var todos: [TodoItem] {
        didSet { saveStateToDisk() }
    }
    @Published public var todoFilter: TodoFilterMode = .all
    @Published public var todoSortOrder: TodoSortOrder = .priorityDesc
    @Published public var calendarViewSpan: CalendarViewSpan = .month
    @Published public var calendarReferenceDate: Date = Date()

    // MARK: - Dida365 / TickTick Sync State
    @Published public var didaProjects: [DidaProject] = []
    @Published public var isDidaSyncing: Bool = false
    @Published public var didaSyncStatus: String = "未启用"
    @Published public var lastDidaSyncAt: Date? = nil
    /// Persisted retry queue of locally completed Dida task IDs (`taskId -> projectId`) awaiting server confirmation.
    public private(set) var pendingDidaCompletions: [String: String] = [:]
    @Published public var didaAccessToken: String = "" {
        didSet {
            if !isSavingSuppressed && didaAccessToken != oldValue {
                secretStore.writeSecret(didaAccessToken, account: AuraNotchSecretAccount.didaAccessToken)
            }
        }
    }
    @Published public var didaClientSecret: String = "" {
        didSet {
            if !isSavingSuppressed && didaClientSecret != oldValue {
                secretStore.writeSecret(didaClientSecret, account: AuraNotchSecretAccount.didaClientSecret)
            }
        }
    }

    // MARK: - Pomodoro State
    /// Snapshot of the total seconds for the phase that has actually started (running or paused mid-cycle).
    /// `nil` means the current phase is fresh / not yet started, so config edits may still update its remaining time.
    private var activePhaseTotalSeconds: Int? = nil

    @Published public var pomodoroConfig: PomodoroConfiguration {
        didSet {
            // Only update the countdown when the current phase has not started yet (fresh/idle phase).
            // Paused or running cycles keep their snapshotted duration so the in-flight round, progress bar
            // and recorded stats stay consistent; config edits take effect from the next cycle.
            if activePhaseTotalSeconds == nil {
                let freshDuration = pomodoroConfig.durationSeconds(for: pomodoroPhase)
                if pomodoroRemainingSeconds != freshDuration {
                    pomodoroRemainingSeconds = freshDuration
                }
            }
            saveStateToDisk()
        }
    }
    @Published public var pomodoroPhase: PomodoroPhase = .focus
    @Published public var pomodoroRemainingSeconds: Int = 25 * 60
    @Published public var isPomodoroRunning: Bool = false {
        didSet {
            if isPomodoroRunning && activePhaseTotalSeconds == nil {
                activePhaseTotalSeconds = pomodoroConfig.durationSeconds(for: pomodoroPhase)
            }
        }
    }
    @Published public var linkedTodoId: UUID? = nil
    @Published public var completedFocusCyclesInStreak: Int = 0
    @Published public var pomodoroSessions: [PomodoroSessionRecord] {
        didSet { saveStateToDisk() }
    }
    @Published public var focusMinutesByDayKey: [String: Int] {
        didSet { saveStateToDisk() }
    }

    // MARK: - Music & Lyrics State
    @Published public var nowPlaying: NowPlayingTrack
    @Published public var currentSoundscapePreset: AmbientSoundscapePreset = .midnightRain
    @Published public var musicVolume: Float = 0.25 {
        didSet { musicService.setVolume(musicVolume) }
    }

    // MARK: - File Shelf, Clipboard History & Tools State
    @Published public var fileShelfItems: [FileShelfItem] {
        didSet { saveStateToDisk() }
    }
    @Published public var clipboardHistory: [ClipboardHistoryItem] {
        didSet { saveStateToDisk() }
    }
    @Published public var shelfStatusBanner: String? = nil

    // MARK: - Upcoming Meetings (WeCom ICS + macOS Calendar)
    @Published public var upcomingMeetings: [UpcomingMeetingEvent] = []
    @Published public var isRefreshingMeetings: Bool = false

    public var nextMeeting: UpcomingMeetingEvent? {
        let now = Date()
        return upcomingMeetings.first { $0.endDate > now }
    }

    // MARK: - Launchpad State
    @Published public var launchpadEntries: [LaunchpadEntry] = []
    @Published public var launchpadSearchQuery: String = ""
    @Published public var launchpadCategory: LaunchpadEntry.SourceCategory = .all
    @Published public var launchpadSortOrder: LaunchpadSortOrder = .favoritesFirst
    @Published public var currentLaunchpadFolderPath: String? = nil
    @Published public var launchpadCurrentPage: Int = 0
    @Published public var pinnedAppPaths: Set<String> {
        didSet { saveStateToDisk() }
    }
    @Published public var quickActionShortcuts: [QuickActionShortcut] = QuickActionShortcut.defaultShortcuts

    // MARK: - AI Assistant State
    @Published public var aiMessages: [AIChatMessage] {
        didSet { saveStateToDisk() }
    }
    @Published public var pendingAIImageAttachments: [String] = []
    @Published public var pendingAIDraftPrompt: String? = nil
    @Published public var openCodeSessionId: String? = nil
    @Published public var availableOpenCodeModels: [String] = []
    @Published public var isLoadingOpenCodeModels: Bool = false
    @Published public var isAIGenerating: Bool = false

    private var cachedDetectedOpenCodePath: (customPath: String, resolved: String?, checkedAt: Date)? = nil
    public var detectedOpenCodePath: String? {
        let custom = settings.openCode.executablePath
        let now = Date()
        if let cached = cachedDetectedOpenCodePath, cached.customPath == custom {
            // Keep found path cached until custom path changes or manual refresh; expire negative (`nil`) cache after 30s
            if cached.resolved != nil || now.timeIntervalSince(cached.checkedAt) < 30.0 {
                return cached.resolved
            }
        }
        let resolved = AIAssistantService.resolveOpenCodeExecutable(customPath: custom)
        cachedDetectedOpenCodePath = (custom, resolved, now)
        return resolved
    }

    public func invalidateDetectedOpenCodePathCache() {
        cachedDetectedOpenCodePath = nil
    }

    /// Groups `availableOpenCodeModels` by provider prefix (e.g. `opencode`, `amd`, `anthropic`) for clean menus.
    public var groupedOpenCodeModels: [(provider: String, models: [String])] {
        var order: [String] = []
        var map: [String: [String]] = [:]
        for item in availableOpenCodeModels {
            let provider = item.split(separator: "/").first.map(String.init) ?? "other"
            if map[provider] == nil {
                order.append(provider)
            }
            map[provider, default: []].append(item)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    // MARK: - Weather & System Monitor State
    @Published public var weather: WeatherSnapshot = WeatherSnapshot()
    @Published public var systemStatus: SystemStatusSnapshot = SystemStatusSnapshot()

    // MARK: - Live Island Notifications & Developer Live Activity State
    @Published public var activeLiveNotification: LiveNotificationPayload? = nil
    @Published public var activeLiveTask: LiveTaskActivity? = nil
    @Published public var notificationHistory: [LiveNotificationPayload] = []

    /// Isolated high-frequency motion state (spectrum bars & pet walking) to avoid invalidating the main store every 180ms.
    public let motion = NotchMotionState()

    // MARK: - Services
    private let musicService = MusicNowPlayingService()
    private let weatherService = WeatherService()
    private let systemMonitor = SystemMonitorService()
    private let aiService = AIAssistantService()
    private let didaService = DidaTickTickSyncService()
    private let didaOAuthServer = DidaOAuthLoopbackServer()
    private let hardwareMonitor = HardwareHUDMonitor()
    private let meetingService = CalendarMeetingService()
    private let updateService = UpdateCheckService()

    // MARK: - Software Update State
    @Published public var availableUpdate: AppReleaseInfo? = nil
    @Published public var isCheckingForUpdates: Bool = false
    @Published public var updateCheckStatusMessage: String? = nil

    private var activeAirDropService: NSSharingService?
    private var airDropDelegate: AirDropSharingDelegate?
    private var activeSharingPicker: NSSharingServicePicker?
    private var lastPasteboardChangeCount: Int = NSPasteboard.general.changeCount
    public var onTrimUIImageCaches: (@MainActor () -> Void)? = nil
    public var onStartScrollingScreenshot: (@MainActor () -> Void)? = nil
    private var lastMemoryGuardAlertAt: Date = .distantPast
    private var lastDiskGuardAlertAt: Date = .distantPast
    private var isMemoryGuardAlertArmed: Bool = true
    private var isDiskGuardAlertArmed: Bool = true
    nonisolated(unsafe) private var memoryPressureSource: DispatchSourceMemoryPressure?
    private var alertedMeetingIds = Set<String>()
    nonisolated(unsafe) private var hudDismissWorkItem: DispatchWorkItem?
    private var suspendedDeveloperLiveTask: LiveTaskActivity? = nil
    private var hudTickDivisor: Int = 0
    private var collapsedMotionDivisor: Int = 0
    public static let maxClipboardHistoryCount = 50
    public static let maxClipboardEntryLength = 1500

    nonisolated(unsafe) private var mainTickerTimer: Timer?
    nonisolated(unsafe) private var subSecondVisualizerTimer: Timer?
    nonisolated(unsafe) private var notificationDismissWorkItem: DispatchWorkItem?
    nonisolated(unsafe) private var liveTaskDismissWorkItem: DispatchWorkItem?
    nonisolated(unsafe) private var debouncedSaveWorkItem: DispatchWorkItem?
    nonisolated(unsafe) private var workspaceObserver: NSObjectProtocol?
    nonisolated(unsafe) private var wakeObserver: NSObjectProtocol?
    nonisolated(unsafe) private var sleepObserver: NSObjectProtocol?
    nonisolated(unsafe) private var aiGenerationTask: Task<Void, Never>?
    nonisolated(unsafe) private var weatherRefreshTask: Task<WeatherSnapshot, Never>?
    nonisolated(unsafe) private var didaSyncTask: Task<Void, Never>?
    private var pendingDidaOAuthState: String?
    private var minutesSinceDidaSync: Int = 0
    private let storageFileURL: URL
    private let secretStore: SecretStorage
    private let debounceDiskWrites: Bool
    private let urlBridgeToken: String?
    private var isSavingSuppressed = false
    private var isSystemAsleep = false
    private var previousChargingState: Bool = true
    private var minutesSinceHydrationAlert: Int = 0
    private var minutesSinceSedentaryAlert: Int = 0
    private var lastBedtimeAlertDayKey: String = ""
    private var tickCounter: Int = 0
    private var aiSessionEpoch: Int = 0
    private let persistenceQueue = DispatchQueue(label: "com.auranotch.persistence", qos: .utility)

    public static let maxStoredAIMessages = 80
    public static let maxStoredPomodoroSessions = 300
    public static let maxStoredFocusDays = 400

    /// Returns true when the current process is running inside the Mac App Store App Sandbox.
    public static var isRunningInAppSandbox: Bool {
        ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
    }

    public init(
        customStorageURL: URL? = nil,
        startTimers: Bool = true,
        secretStore: SecretStorage? = nil,
        urlBridgeToken: String? = nil
    ) {
        self.debounceDiskWrites = startTimers
        self.secretStore = secretStore ?? (customStorageURL != nil ? InMemorySecretStore() : KeychainSecretStore())
        self.urlBridgeToken = urlBridgeToken ?? Self.loadLocalBridgeToken(createIfMissing: customStorageURL == nil)
        if let customURL = customStorageURL {
            self.storageFileURL = customURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            let dir = appSupport.appendingPathComponent("AuraNotch", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.storageFileURL = dir.appendingPathComponent("auranotch_state_v1.json")
        }

        let defaultSettings = AuraNotchSettings()
        let defaultPomodoro = PomodoroConfiguration()
        let defaultTodos = Self.makeDefaultSampleTodos()
        let defaultFocusMap = Self.makeDefaultSampleFocusMap()
        let defaultAIMessages = Self.makeDefaultSampleAIMessages()

        self.settings = defaultSettings
        self.todos = defaultTodos
        self.pomodoroConfig = defaultPomodoro
        self.pomodoroRemainingSeconds = defaultPomodoro.focusMinutes * 60
        self.pomodoroSessions = [
            PomodoroSessionRecord(
                phase: .focus,
                durationMinutes: 25,
                linkedTodoTitle: "完成 AuraNotch 灵动方舱架构设计",
                completedAt: Date().addingTimeInterval(-3600)
            )
        ]
        self.focusMinutesByDayKey = defaultFocusMap
        self.nowPlaying = musicService.track
        self.fileShelfItems = []
        self.clipboardHistory = []
        self.pinnedAppPaths = [
            "/System/Applications/Notes.app",
            "/System/Applications/Calendar.app",
            "/System/Applications/Reminders.app",
            "/System/Applications/Music.app",
            "/System/Applications/Utilities/Terminal.app"
        ]
        self.aiMessages = defaultAIMessages

        loadStateFromDisk()
        AuraL10n.setLanguage(settings.appLanguage)
        hydrateAndMigrateAPIKey()
        refreshLaunchpadCatalog()
        self.systemStatus = systemMonitor.sampleCurrentStatus()
        self.previousChargingState = systemStatus.isCharging

        if startTimers {
            setupRuntimeTimersAndObservers()
            Task { [weak self] in
                await self?.refreshWeather()
            }
            if settings.didaSync.enabled && !didaAccessToken.isEmpty {
                Task { [weak self] in
                    await self?.syncWithDida(manual: false)
                }
            }
            if settings.selectedAIModel == .openCodeCLI {
                Task { [weak self] in
                    await self?.refreshOpenCodeModels()
                }
            }
            if settings.enableSystemCalendarSync || !settings.wecomICSURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Task { [weak self] in
                    await self?.refreshMeetings()
                }
            }
            if settings.enableAutomaticUpdateCheck {
                Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                    await self?.checkForUpdates(manual: false)
                }
            }
            hardwareMonitor.startBluetoothMonitoring { [weak self] event in
                guard let self, self.settings.enableBluetoothPopup else { return }
                self.triggerLiveNotification(
                    LiveNotificationPayload(
                        category: .systemStatus,
                        title: event.connected ? "已连接：\(event.name)" : "已断开：\(event.name)",
                        subtitle: event.connected ? "蓝牙外设已就绪" : "蓝牙连接已断开",
                        sfSymbol: event.sfSymbol,
                        accentHex: event.connected ? "#38BDF8" : "#94A3B8"
                    )
                )
            }
            // Background hygiene: clean expired (>7d) AuraNotch temporary files 15s after launch
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
                self?.performMemoryAndDiskCleanup(manual: false)
            }
        }
    }

    deinit {
        mainTickerTimer?.invalidate()
        subSecondVisualizerTimer?.invalidate()
        memoryPressureSource?.cancel()
        hudDismissWorkItem?.cancel()
        notificationDismissWorkItem?.cancel()
        liveTaskDismissWorkItem?.cancel()
        debouncedSaveWorkItem?.cancel()
        aiGenerationTask?.cancel()
        weatherRefreshTask?.cancel()
        didaSyncTask?.cancel()
        didaOAuthServer.stop()
        if let observer = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        if let observer = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        if let observer = sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    private static func loadLocalBridgeToken(createIfMissing: Bool) -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let configDir = home.appendingPathComponent(".config/auranotch", isDirectory: true)
        let tokenURL = configDir.appendingPathComponent("bridge.token")
        if let existing = try? String(contentsOf: tokenURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !existing.isEmpty {
            return existing
        }
        guard createIfMissing else { return nil }
        let generated = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        try? FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        try? Data(generated.utf8).write(to: tokenURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tokenURL.path)
        return generated
    }

    // MARK: - Island Expand / Collapse & Navigation

    public func expandIsland() {
        musicService.syncPlaybackClock(now: Date())
        if nowPlaying != musicService.track {
            nowPlaying = musicService.track
        }
        isExpanded = true
    }

    public func collapseIslandIfNotPinned() {
        guard !isPinnedExpanded else { return }
        isExpanded = false
        isCameraMirrorActive = false
    }

    public func togglePinExpanded() {
        isPinnedExpanded.toggle()
        if isPinnedExpanded {
            isExpanded = true
        }
    }

    public func selectNextNotchTab() {
        let all = NotchTab.allCases
        if let idx = all.firstIndex(of: activeNotchTab) {
            activeNotchTab = all[(idx + 1) % all.count]
        }
    }

    public func selectPreviousNotchTab() {
        let all = NotchTab.allCases
        if let idx = all.firstIndex(of: activeNotchTab) {
            activeNotchTab = all[(idx - 1 + all.count) % all.count]
        }
    }

    // MARK: - Todo & Calendar Management

    public var filteredAndSortedTodos: [TodoItem] {
        let filtered = todos.filter { item in
            switch todoFilter {
            case .all: return true
            case .pending: return item.status != .completed
            case .inProgress: return item.status == .inProgress
            case .completed: return item.status == .completed
            case .highPriority: return item.priority == .high || item.priority == .urgent
            }
        }

        return filtered.sorted { lhs, rhs in
            if lhs.isCompleted != rhs.isCompleted {
                return !lhs.isCompleted
            }
            switch todoSortOrder {
            case .priorityDesc:
                if lhs.priority != rhs.priority {
                    return lhs.priority > rhs.priority
                }
                return lhs.createdAt > rhs.createdAt
            case .priorityAsc:
                if lhs.priority != rhs.priority {
                    return lhs.priority < rhs.priority
                }
                return lhs.createdAt < rhs.createdAt
            case .dueDateAsc:
                if lhs.dueDate != rhs.dueDate {
                    return lhs.dueDate < rhs.dueDate
                }
                return lhs.createdAt > rhs.createdAt
            case .dueDateDesc:
                if lhs.dueDate != rhs.dueDate {
                    return lhs.dueDate > rhs.dueDate
                }
                return lhs.createdAt > rhs.createdAt
            case .createdDesc:
                return lhs.createdAt > rhs.createdAt
            case .createdAsc:
                return lhs.createdAt < rhs.createdAt
            }
        }
    }

    public func addTodo(
        title: String,
        notes: String = "",
        categoryTag: String = "工作",
        priority: TodoPriority = .medium,
        dueDate: Date = Date(),
        estimatedPomodoros: Int = 2
    ) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let newItem = TodoItem(
            title: cleanTitle,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            categoryTag: categoryTag,
            priority: priority,
            status: .backlog,
            dueDate: dueDate,
            estimatedPomodoros: max(1, estimatedPomodoros)
        )
        todos.insert(newItem, at: 0)

        if settings.didaSync.enabled && settings.didaSync.autoPushNewTodos && !didaAccessToken.isEmpty {
            let token = didaAccessToken
            let region = settings.didaSync.region
            let targetProjectId = settings.didaSync.defaultProjectId
            let localId = newItem.id
            Task { [weak self] in
                guard let self else { return }
                do {
                    let remote = try await self.didaService.createTask(
                        region: region,
                        accessToken: token,
                        todo: newItem,
                        projectId: targetProjectId
                    )
                    if let idx = self.todos.firstIndex(where: { $0.id == localId }) {
                        self.todos[idx].externalSource = .dida365
                        self.todos[idx].externalTaskId = remote.taskId
                        self.todos[idx].externalProjectId = remote.projectId
                    }
                } catch {
                    self.didaSyncStatus = "新建推送失败：\(error.localizedDescription)"
                }
            }
        }
    }

    public func toggleTodoCompletion(_ id: UUID) {
        guard let idx = todos.firstIndex(where: { $0.id == id }) else { return }
        if todos[idx].status == .completed {
            todos[idx].status = .backlog
            todos[idx].completedAt = nil
            todos[idx].completedForDueDate = nil
            if let extId = todos[idx].externalTaskId {
                pendingDidaCompletions.removeValue(forKey: extId)
                saveStateToDisk()
            }
        } else {
            todos[idx].status = .completed
            todos[idx].completedAt = Date()
            todos[idx].completedForDueDate = todos[idx].dueDate
            if linkedTodoId == id {
                linkedTodoId = nil
            }
            let item = todos[idx]
            pushDidaCompletionIfNeeded(for: item)
        }
    }

    public func updateTodoStatus(_ id: UUID, status: TodoStatus) {
        guard let idx = todos.firstIndex(where: { $0.id == id }) else { return }
        let wasCompleted = todos[idx].status == .completed
        todos[idx].status = status
        if status == .completed {
            todos[idx].completedAt = Date()
            todos[idx].completedForDueDate = todos[idx].dueDate
            if linkedTodoId == id {
                linkedTodoId = nil
            }
            if !wasCompleted {
                pushDidaCompletionIfNeeded(for: todos[idx])
            }
        } else {
            todos[idx].completedAt = nil
            todos[idx].completedForDueDate = nil
            if let extId = todos[idx].externalTaskId {
                pendingDidaCompletions.removeValue(forKey: extId)
                saveStateToDisk()
            }
        }
    }

    private func pushDidaCompletionIfNeeded(for item: TodoItem) {
        guard settings.didaSync.enabled && settings.didaSync.autoSyncCompletion,
              item.isFromDida, let taskId = item.externalTaskId else {
            return
        }
        let projectId = item.externalProjectId ?? "inbox"
        // Always persist into the retry queue first so even offline/app-restart/API failure never loses completion
        pendingDidaCompletions[taskId] = projectId
        saveStateToDisk()

        let token = didaAccessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return }

        let region = settings.didaSync.region
        let title = item.title
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.didaService.completeTask(
                    region: region,
                    accessToken: token,
                    projectId: projectId,
                    taskId: taskId
                )
                self.pendingDidaCompletions.removeValue(forKey: taskId)
                self.saveStateToDisk()
                self.didaSyncStatus = "已同步完成：\(title)"
            } catch {
                self.didaSyncStatus = "完成状态回写暂未成功（将在下次同步自动重试）：\(error.localizedDescription)"
                self.triggerLiveNotification(
                    LiveNotificationPayload(
                        category: .systemStatus,
                        title: AuraL10n.t("滴答完成状态回写暂未成功", en: "Dida365 Sync Retry Queued"),
                        subtitle: "\(error.localizedDescription) · 已本地标记完成，将在下次同步自动重试",
                        sfSymbol: "exclamationmark.arrow.triangle.2.circlepath",
                        accentHex: "#F59E0B"
                    ),
                    playSoundOverride: false
                )
            }
        }
    }

    public func toggleTodoExpandedInIsland(_ id: UUID) {
        guard let idx = todos.firstIndex(where: { $0.id == id }) else { return }
        todos[idx].isExpandedInIsland.toggle()
    }

    public func deleteTodo(_ id: UUID) {
        let removedItem = todos.first(where: { $0.id == id })
        todos.removeAll { $0.id == id }
        if let extId = removedItem?.externalTaskId {
            pendingDidaCompletions.removeValue(forKey: extId)
        }
        if linkedTodoId == id {
            linkedTodoId = nil
        }
        if let item = removedItem,
           settings.didaSync.enabled && settings.didaSync.autoSyncDeletion && !didaAccessToken.isEmpty,
           item.isFromDida, let taskId = item.externalTaskId {
            let projectId = item.externalProjectId ?? "inbox"
            let token = didaAccessToken
            let region = settings.didaSync.region
            Task { [weak self] in
                guard let self else { return }
                do {
                    try await self.didaService.deleteTask(
                        region: region,
                        accessToken: token,
                        projectId: projectId,
                        taskId: taskId
                    )
                } catch {
                    self.didaSyncStatus = "删除回写失败：\(error.localizedDescription)"
                }
            }
        }
    }

    // MARK: - Dida365 / TickTick Sync Actions

    public func toggleDidaSelectedProject(_ projectId: String) {
        if let idx = settings.didaSync.selectedProjectIds.firstIndex(of: projectId) {
            settings.didaSync.selectedProjectIds.remove(at: idx)
        } else {
            settings.didaSync.selectedProjectIds.append(projectId)
        }
    }

    public func beginDidaOAuthInBrowser() {
        let state = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        pendingDidaOAuthState = state
        guard let url = DidaTickTickSyncService.buildOAuthAuthorizeURL(
            region: settings.didaSync.region,
            clientId: settings.didaSync.clientId,
            state: state
        ) else {
            didaSyncStatus = "请先填写有效的 Client ID"
            return
        }
        didaOAuthServer.start(
            onCallback: { [weak self] code, returnedState in
                Task { @MainActor in
                    self?.handleDidaOAuthCallback(code: code, state: returnedState)
                }
            },
            onError: { [weak self] msg in
                Task { @MainActor in
                    self?.didaSyncStatus = msg
                }
            }
        )
        didaSyncStatus = "已在本地监听 \(DidaSyncConfig.oauthRedirectURI)，等待浏览器授权…"
        NSWorkspace.shared.open(url)
    }

    public func handleDidaOAuthCallback(code: String, state: String?) {
        // Strict OAuth2 CSRF protection: require an active pending state that matches verbatim
        guard let expected = pendingDidaOAuthState, !expected.isEmpty,
              let state, !state.isEmpty, state == expected else {
            didaSyncStatus = "OAuth state 校验失败（已拦截未发起或不匹配的回调），请重试"
            return
        }
        pendingDidaOAuthState = nil
        let region = settings.didaSync.region
        let clientId = settings.didaSync.clientId
        let clientSecret = didaClientSecret
        isDidaSyncing = true
        didaSyncStatus = "正在换取滴答清单 Access Token…"

        Task { [weak self] in
            guard let self else { return }
            do {
                let token = try await self.didaService.exchangeOAuthCode(
                    region: region,
                    clientId: clientId,
                    clientSecret: clientSecret,
                    code: code
                )
                self.didaAccessToken = token
                self.settings.didaSync.enabled = true
                self.isDidaSyncing = false
                self.triggerLiveNotification(
                    LiveNotificationPayload(
                        category: .systemStatus,
                        title: "滴答清单 OAuth 授权成功",
                        subtitle: "Token 已加密写入 macOS 钥匙串，正在同步待办…",
                        sfSymbol: "checkmark.seal.fill",
                        accentHex: "#10B981"
                    )
                )
                await self.syncWithDida(manual: true)
            } catch {
                self.isDidaSyncing = false
                self.didaSyncStatus = error.localizedDescription
            }
        }
    }

    public func syncWithDida(manual: Bool = true) async {
        guard settings.didaSync.enabled || manual else { return }
        let token = didaAccessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            didaSyncStatus = "请先填入 Access Token 或完成 OAuth 授权"
            return
        }
        guard !isDidaSyncing else { return }

        isDidaSyncing = true
        didaSyncStatus = "正在同步滴答清单…"
        let config = settings.didaSync

        do {
            // 1. Flush any queued local Dida completions BEFORE pulling remote state so retried completions stick
            if config.autoSyncCompletion && !pendingDidaCompletions.isEmpty {
                let queued = pendingDidaCompletions
                for (taskId, projectId) in queued {
                    do {
                        try await didaService.completeTask(
                            region: config.region,
                            accessToken: token,
                            projectId: projectId,
                            taskId: taskId
                        )
                        pendingDidaCompletions.removeValue(forKey: taskId)
                    } catch {
                        // Keep in pendingDidaCompletions for next sync retry
                    }
                }
            }

            // 2. Pull remote Dida projects & active tasks
            let result = try await didaService.syncAll(config: config, accessToken: token)
            didaProjects = result.projects

            // Drop pending entries that Dida no longer reports as active (already archived on server)
            let activeRemoteIds = Set(result.remoteTodos.compactMap(\.externalTaskId))
            for (taskId, projectId) in pendingDidaCompletions {
                if !activeRemoteIds.contains(taskId) && !result.failedProjectIds.contains(projectId) {
                    pendingDidaCompletions.removeValue(forKey: taskId)
                }
            }

            todos = DidaTickTickSyncService.mergeRemoteTasks(
                result.remoteTodos,
                into: todos,
                failedProjectIds: result.failedProjectIds,
                pendingCompletionIds: Set(pendingDidaCompletions.keys)
            )
            saveStateToDisk()
            lastDidaSyncAt = Date()
            minutesSinceDidaSync = 0
            if result.failedProjectIds.isEmpty {
                didaSyncStatus = "已同步 \(result.remoteTodos.count) 条待办（\(result.projects.count) 个清单）"
            } else {
                didaSyncStatus = "部分同步 \(result.remoteTodos.count) 条（\(result.failedProjectIds.count) 个清单暂失败已保留本地）"
            }
            isDidaSyncing = false

            if manual {
                triggerLiveNotification(
                    LiveNotificationPayload(
                        category: .systemStatus,
                        title: "滴答清单同步完成",
                        subtitle: didaSyncStatus,
                        sfSymbol: "arrow.triangle.2.circlepath.circle.fill",
                        accentHex: "#38BDF8"
                    )
                )
            }
        } catch {
            isDidaSyncing = false
            didaSyncStatus = error.localizedDescription
            if manual {
                triggerLiveNotification(
                    LiveNotificationPayload(
                        category: .systemStatus,
                        title: "滴答清单同步失败",
                        subtitle: error.localizedDescription,
                        sfSymbol: "exclamationmark.triangle.fill",
                        accentHex: "#EF4444"
                    )
                )
            }
        }
    }

    public var currentCalendarCheckInCells: [CalendarDayCheckInCell] {
        CalendarGridGenerator.generateCells(
            for: calendarViewSpan,
            referenceDate: calendarReferenceDate,
            todos: todos,
            focusMinutesByDayKey: focusMinutesByDayKey
        )
    }

    public func shiftCalendarReference(by step: Int) {
        let cal = Calendar.current
        let comp: Calendar.Component
        switch calendarViewSpan {
        case .day: comp = .day
        case .week: comp = .weekOfYear
        case .month: comp = .month
        }
        if let nextDate = cal.date(byAdding: comp, value: step, to: calendarReferenceDate) {
            calendarReferenceDate = nextDate
        }
    }

    // MARK: - Pomodoro Engine

    public var formattedPomodoroTime: String {
        let mins = pomodoroRemainingSeconds / 60
        let secs = pomodoroRemainingSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    /// Total duration (seconds) of the current Pomodoro phase. Uses the active cycle's snapshot once started,
    /// so progress and completion stats never shift when `pomodoroConfig` is edited mid-cycle.
    public var pomodoroPhaseTotalSeconds: Int {
        activePhaseTotalSeconds ?? pomodoroConfig.durationSeconds(for: pomodoroPhase)
    }

    public var pomodoroProgressFraction: Double {
        let total = max(1, pomodoroPhaseTotalSeconds)
        let elapsed = total - pomodoroRemainingSeconds
        return min(max(Double(elapsed) / Double(total), 0.0), 1.0)
    }

    public var linkedTodoItem: TodoItem? {
        guard let id = linkedTodoId else { return nil }
        return todos.first(where: { $0.id == id })
    }

    public func bindAndStartPomodoro(for todoId: UUID) {
        linkedTodoId = todoId
        if let idx = todos.firstIndex(where: { $0.id == todoId }) {
            if todos[idx].status == .backlog {
                todos[idx].status = .inProgress
            }
            let taskTitle = todos[idx].title
            resetPomodoro(to: .focus)
            isPomodoroRunning = true

            triggerLiveNotification(
                LiveNotificationPayload(
                    category: .pomodoroFocus,
                    title: "已锁定专注待办 🎯",
                    subtitle: "正在专注：\(taskTitle) · \(pomodoroConfig.focusMinutes) 分钟倒计时已开启",
                    sfSymbol: "flame.fill",
                    accentHex: "#F97316"
                ),
                playSoundOverride: pomodoroConfig.playSoundOnCompletion
            )
        }
    }

    public func togglePomodoroForTodo(todoId: UUID) {
        if linkedTodoId == todoId {
            isPomodoroRunning.toggle()
        } else {
            bindAndStartPomodoro(for: todoId)
        }
    }

    public func unlinkPomodoro() {
        linkedTodoId = nil
    }

    public func startOrPausePomodoro() {
        isPomodoroRunning.toggle()
    }

    public func resetPomodoro(to phase: PomodoroPhase? = nil) {
        isPomodoroRunning = false
        if let newPhase = phase {
            pomodoroPhase = newPhase
        }
        activePhaseTotalSeconds = nil
        pomodoroRemainingSeconds = pomodoroConfig.durationSeconds(for: pomodoroPhase)
    }

    public func skipPomodoroPhase() {
        advancePomodoroUponCompletion(recordSession: false)
    }

    public func tickPomodoroOneSecond() {
        guard isPomodoroRunning else { return }
        if activePhaseTotalSeconds == nil {
            activePhaseTotalSeconds = pomodoroConfig.durationSeconds(for: pomodoroPhase)
        }
        if pomodoroRemainingSeconds > 1 {
            pomodoroRemainingSeconds -= 1
        } else {
            pomodoroRemainingSeconds = 0
            advancePomodoroUponCompletion(recordSession: true)
        }
    }

    private func advancePomodoroUponCompletion(recordSession: Bool) {
        let finishedPhase = pomodoroPhase
        // Record the duration of the cycle that actually ran (snapshotted when it started), not later config edits.
        let finishedTotalSeconds = activePhaseTotalSeconds ?? pomodoroConfig.durationSeconds(for: finishedPhase)
        let durationMins = max(1, finishedTotalSeconds / 60)

        if recordSession && finishedPhase == .focus {
            let activeTodo = linkedTodoItem
            let record = PomodoroSessionRecord(
                phase: .focus,
                durationMinutes: durationMins,
                linkedTodoId: activeTodo?.id,
                linkedTodoTitle: activeTodo?.title,
                completedAt: Date()
            )
            pomodoroSessions.insert(record, at: 0)

            let todayKey = CalendarGridGenerator.dayKey(for: Date())
            focusMinutesByDayKey[todayKey, default: 0] += durationMins

            if let todoId = activeTodo?.id, let idx = todos.firstIndex(where: { $0.id == todoId }) {
                todos[idx].completedPomodoros += 1
                if todos[idx].status == .backlog {
                    todos[idx].status = .inProgress
                }
            }

            completedFocusCyclesInStreak += 1
            triggerLiveNotification(
                LiveNotificationPayload(
                    category: .pomodoroDone,
                    title: "番茄专注已完成 🎉",
                    subtitle: "已专注 \(durationMins) 分钟，起身喝杯水休息一下吧",
                    sfSymbol: "flame.fill",
                    accentHex: "#F97316"
                ),
                playSoundOverride: pomodoroConfig.playSoundOnCompletion
            )
        }

        // Transition phase
        switch finishedPhase {
        case .focus:
            if completedFocusCyclesInStreak > 0 && completedFocusCyclesInStreak % pomodoroConfig.cyclesBeforeLongBreak == 0 {
                pomodoroPhase = .longBreak
            } else {
                pomodoroPhase = .shortBreak
            }
        case .shortBreak, .longBreak:
            pomodoroPhase = .focus
        }

        // Start a fresh phase; if auto-start is off its countdown stays editable until the user begins it.
        activePhaseTotalSeconds = nil
        pomodoroRemainingSeconds = pomodoroConfig.durationSeconds(for: pomodoroPhase)
        isPomodoroRunning = pomodoroConfig.autoStartNextPhase && recordSession
    }

    // MARK: - Music & Lyrics

    public var currentAndNextLyric: (current: LyricLine?, next: LyricLine?, index: Int) {
        LRCParser.activeAndNextLine(
            in: nowPlaying.lyrics,
            at: nowPlaying.elapsedSeconds,
            loopDuration: nowPlaying.durationSeconds
        )
    }

    public func togglePlayPauseMusic() {
        musicService.togglePlayPause(preferredSource: settings.preferredMusicSource)
        nowPlaying = musicService.track
    }

    public func nextMusicTrack() {
        musicService.nextTrack()
        currentSoundscapePreset = musicService.currentPreset
        nowPlaying = musicService.track
    }

    public func previousMusicTrack() {
        musicService.previousTrack()
        currentSoundscapePreset = musicService.currentPreset
        nowPlaying = musicService.track
    }

    public func selectSoundscapePreset(_ preset: AmbientSoundscapePreset, autoPlay: Bool = true) {
        currentSoundscapePreset = preset
        musicService.selectPreset(preset, autoPlay: autoPlay)
        settings.customLyricsLRC = ""
        nowPlaying = musicService.track
    }

    public func applyCustomLyrics(_ rawLRC: String) {
        let parsed = LRCParser.parse(rawLRC)
        guard !parsed.isEmpty else { return }
        musicService.updateCustomLyrics(rawLRC)
        settings.customLyricsLRC = rawLRC
        nowPlaying = musicService.track
    }

    // MARK: - File Shelf & Format Conversion

    public func addFilesToShelf(urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task { [weak self] in
            let created = await Task.detached(priority: .userInitiated) {
                urls.compactMap { FileShelfService.makeShelfItem(from: $0) }
            }.value
            guard let self else { return }
            var addedCount = 0
            for item in created {
                if !self.fileShelfItems.contains(where: { $0.filePath == item.filePath }) {
                    self.fileShelfItems.insert(item, at: 0)
                    addedCount += 1
                }
            }
            if addedCount > 0 {
                self.shelfStatusBanner = "已暂存 \(addedCount) 个文件到刘海岛"
            }
        }
    }

    public func removeShelfItem(_ id: UUID) {
        if let removed = fileShelfItems.first(where: { $0.id == id }) {
            cleanupTemporaryArtifactIfOwned(atPath: removed.filePath)
        }
        fileShelfItems.removeAll { $0.id == id }
    }

    public func clearFileShelf() {
        for item in fileShelfItems {
            cleanupTemporaryArtifactIfOwned(atPath: item.filePath)
        }
        fileShelfItems.removeAll()
        shelfStatusBanner = "暂存箱已清空"
    }

    private func cleanupTemporaryArtifactIfOwned(atPath path: String) {
        let tempRoot = FileManager.default.temporaryDirectory.path
        guard path.hasPrefix(tempRoot),
              path.contains("AuraNotchShelfConverted") || path.contains("AuraNotchShelfArchives") else {
            return
        }
        try? FileManager.default.removeItem(atPath: path)
    }

    public func convertShelfImage(_ item: FileShelfItem, to format: ImageConvertFormat) {
        shelfStatusBanner = "正在转换 \(item.fileName)..."
        Task { [weak self] in
            let converted = await Task.detached(priority: .userInitiated) {
                FileShelfService.convertImageItem(item, to: format)
            }.value
            guard let self else { return }
            if let converted {
                self.fileShelfItems.insert(converted, at: 0)
                self.shelfStatusBanner = "已转换为 \(converted.fileName) (\(converted.formattedSize))"
            } else {
                self.shelfStatusBanner = "转换失败：请确认源文件是有效图片"
            }
        }
    }

    public func archiveShelfToZip() {
        let snapshot = fileShelfItems
        guard !snapshot.isEmpty else {
            shelfStatusBanner = "归档失败：暂存箱中没有可打包文件"
            return
        }
        shelfStatusBanner = "正在打包 \(snapshot.count) 个文件..."
        Task { [weak self] in
            let zipItem = await Task.detached(priority: .userInitiated) {
                FileShelfService.compressItemsToZip(snapshot)
            }.value
            guard let self else { return }
            if let zipItem {
                self.fileShelfItems.insert(zipItem, at: 0)
                self.shelfStatusBanner = "已打包压缩：\(zipItem.fileName) (\(zipItem.formattedSize))"
            } else {
                self.shelfStatusBanner = "归档失败：暂存箱中没有可打包文件"
            }
        }
    }

    // MARK: - Clipboard History & AirDrop

    public func sendFilesViaAirDrop(urls: [URL]) {
        let validURLs = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !validURLs.isEmpty else {
            shelfStatusBanner = "请先选择或拖入要投送的文件"
            return
        }

        let shareItems: [Any] = validURLs.map { $0 as NSURL }
        NSApp.activate(ignoringOtherApps: true)

        if let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: shareItems) {
            let delegate = AirDropSharingDelegate { [weak self] message in
                self?.activeAirDropService = nil
                self?.airDropDelegate = nil
                if let message {
                    self?.shelfStatusBanner = message
                }
            }
            service.delegate = delegate
            self.activeAirDropService = service
            self.airDropDelegate = delegate
            service.perform(withItems: shareItems)
            shelfStatusBanner = "已唤起 AirDrop 投送 \(validURLs.count) 个文件"
            return
        }

        // Fallback when direct .sendViaAirDrop is unavailable (e.g. macOS 15 ShareKit / Discoverable Off):
        // present native macOS Sharing Picker anchored at current cursor position.
        if let anchorWindow = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
           let contentView = anchorWindow.contentView {
            let windowPoint = anchorWindow.convertPoint(fromScreen: NSEvent.mouseLocation)
            let rawPoint = contentView.convert(windowPoint, from: nil)
            let clampedX = min(max(rawPoint.x, 8), max(8, contentView.bounds.width - 8))
            let clampedY = min(max(rawPoint.y, 8), max(8, contentView.bounds.height - 8))
            let picker = NSSharingServicePicker(items: shareItems)
            self.activeSharingPicker = picker
            picker.show(
                relativeTo: NSRect(x: clampedX, y: clampedY, width: 1, height: 1),
                of: contentView,
                preferredEdge: .minY
            )
            shelfStatusBanner = "已打开系统分享菜单（可选择隔空投送）"
            return
        }

        NSWorkspace.shared.activateFileViewerSelecting(validURLs)
        let airDropAppURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app")
        if FileManager.default.fileExists(atPath: airDropAppURL.path) {
            NSWorkspace.shared.open(airDropAppURL)
        }
        shelfStatusBanner = "已在访达中选中文件，请通过隔空投送分享"
    }

    public func pollClipboardIfChanged() {
        guard settings.enableClipboardHistory else { return }
        let pb = NSPasteboard.general
        guard pb.changeCount != lastPasteboardChangeCount else { return }
        lastPasteboardChangeCount = pb.changeCount

        // Skip password managers & concealed/transient pasteboard entries
        let ignoredTypes: Set<NSPasteboard.PasteboardType> = [
            NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
            NSPasteboard.PasteboardType("org.nspasteboard.TransientType"),
            NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType"),
            NSPasteboard.PasteboardType("com.agilebits.onepassword")
        ]
        if let types = pb.types, types.contains(where: { ignoredTypes.contains($0) }) {
            return
        }

        guard let rawText = pb.string(forType: .string) else { return }
        recordClipboardText(rawText)
    }

    /// Detects common cloud credentials, API keys, and private key blocks so secrets are never persisted in clipboard history.
    public static func containsSensitiveSecret(_ text: String) -> Bool {
        let patterns = [
            #"(?<![A-Za-z0-9])LTAI[A-Za-z0-9]{12,}"#,
            #"(?<![A-Za-z0-9])AKIA[0-9A-Z]{16}(?![A-Za-z0-9])"#,
            #"(?<![A-Za-z0-9])(?:oc_sk_|sk-)[A-Za-z0-9_-]{16,}"#,
            #"(?<![A-Za-z0-9])(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}"#,
            #"(?<![A-Za-z0-9])xox[baprs]-[A-Za-z0-9-]{16,}"#,
            #"AccessKey\s*Secret\s*[:=]"#,
            #"Authorization\s*:\s*Bearer\s+\S{12,}"#,
            #"-----BEGIN\s+(?:RSA\s+|EC\s+|OPENSSH\s+)?PRIVATE\s+KEY-----"#
        ]
        for pattern in patterns {
            if text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
                return true
            }
        }
        return false
    }

    public func recordClipboardText(_ rawText: String) {
        // Slice before regex scanning & trimming so multi-MB clipboard copies never stall @MainActor
        let boundedRaw = rawText.count > 4096 ? String(rawText.prefix(4096)) : rawText
        let trimmed = boundedRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !Self.containsSensitiveSecret(trimmed) else { return }
        let capped = trimmed.count > Self.maxClipboardEntryLength
            ? String(trimmed.prefix(Self.maxClipboardEntryLength))
            : trimmed

        var updated = clipboardHistory
        if let existingIdx = updated.firstIndex(where: { $0.text == capped }) {
            var item = updated.remove(at: existingIdx)
            item.copiedAt = Date()
            updated.insert(item, at: 0)
        } else {
            updated.insert(ClipboardHistoryItem(text: capped), at: 0)
        }

        // Single @Published mutation: keep pinned items + trim unpinned history to maxClipboardHistoryCount
        let pinned = updated.filter(\.isPinned)
        let unpinned = updated.filter { !$0.isPinned }
        let allowedUnpinned = max(10, Self.maxClipboardHistoryCount - pinned.count)
        clipboardHistory = pinned + Array(unpinned.prefix(allowedUnpinned))
    }

    public func copyClipboardItem(_ item: ClipboardHistoryItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(item.text, forType: .string)
        lastPasteboardChangeCount = pb.changeCount
        shelfStatusBanner = "已复制纯文本 (\(item.text.count) 字)"
    }

    public func togglePinClipboardItem(_ id: UUID) {
        guard let idx = clipboardHistory.firstIndex(where: { $0.id == id }) else { return }
        clipboardHistory[idx].isPinned.toggle()
        let pinned = clipboardHistory.filter(\.isPinned)
        let unpinned = clipboardHistory.filter { !$0.isPinned }
        clipboardHistory = pinned + unpinned
    }

    public func deleteClipboardItem(_ id: UUID) {
        clipboardHistory.removeAll { $0.id == id }
    }

    public func clearClipboardHistory() {
        clipboardHistory.removeAll { !$0.isPinned }
        shelfStatusBanner = "已清空未置顶剪贴板历史"
    }

    public func sendClipboardItemToAI(_ item: ClipboardHistoryItem) {
        activeNotchTab = .aiChat
        expandIsland()
        sendAIMessage(item.text)
    }

    // MARK: - WeCom ICS & macOS Calendar Meetings

    public func refreshMeetings() async {
        guard !isRefreshingMeetings else { return }
        isRefreshingMeetings = true
        defer { isRefreshingMeetings = false }

        var merged: [UpcomingMeetingEvent] = []
        if settings.enableSystemCalendarSync {
            let sysEvents = await meetingService.fetchSystemCalendarEvents()
            merged.append(contentsOf: sysEvents)
        }
        let icsURL = settings.wecomICSURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !icsURL.isEmpty {
            let icsEvents = await meetingService.fetchWeComICSEvents(from: icsURL)
            merged.append(contentsOf: icsEvents)
        }

        var seen = Set<String>()
        upcomingMeetings = merged
            .sorted { $0.startDate < $1.startDate }
            .filter { seen.insert("\($0.title)_\(Int($0.startDate.timeIntervalSince1970 / 60))").inserted }
    }

    public func joinMeeting(_ event: UpcomingMeetingEvent) {
        if let raw = event.meetingURL, let url = URL(string: raw) {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Launchpad & Quick Actions

    public func refreshLaunchpadCatalog() {
        let pinnedSnapshot = pinnedAppPaths
        Task { [weak self] in
            let scanned = await Task.detached(priority: .utility) {
                AppLaunchpadService.scanApplications(pinnedPaths: pinnedSnapshot)
            }.value
            guard let self else { return }
            self.launchpadEntries = scanned
        }
    }

    public var visibleLaunchpadEntries: [LaunchpadEntry] {
        let query = launchpadSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let filtered = launchpadEntries.filter { entry in
            // If searching, search across all apps
            if !query.isEmpty {
                return !entry.isDirectoryFolder && entry.name.lowercased().contains(query)
            }
            // If inside a subfolder, show only items in that subfolder
            if let folder = currentLaunchpadFolderPath {
                return entry.parentFolderPath == folder
            }
            // Top-level view: exclude nested subfolder apps unless at root
            let isTopLevel = ["/Applications", "/System/Applications", "/System/Applications/Utilities", (NSHomeDirectory() as NSString).appendingPathComponent("Applications")].contains(entry.parentFolderPath)
            guard isTopLevel else { return false }

            if launchpadCategory != .all {
                return entry.sourceCategory == launchpadCategory
            }
            return true
        }

        return filtered.sorted { lhs, rhs in
            if lhs.isDirectoryFolder != rhs.isDirectoryFolder {
                return lhs.isDirectoryFolder
            }
            switch launchpadSortOrder {
            case .favoritesFirst:
                if lhs.isPinnedFavorite != rhs.isPinnedFavorite {
                    return lhs.isPinnedFavorite
                }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .nameAsc:
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .nameDesc:
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedDescending
            }
        }
    }

    public func togglePinApp(_ path: String) {
        if pinnedAppPaths.contains(path) {
            pinnedAppPaths.remove(path)
        } else {
            pinnedAppPaths.insert(path)
        }
        for idx in launchpadEntries.indices {
            launchpadEntries[idx].isPinnedFavorite = pinnedAppPaths.contains(launchpadEntries[idx].path)
        }
    }

    public func openLaunchpadEntry(_ entry: LaunchpadEntry) {
        if entry.isDirectoryFolder {
            currentLaunchpadFolderPath = entry.path
            launchpadCurrentPage = 0
        } else {
            let url = URL(fileURLWithPath: entry.path)
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    public func executeQuickAction(_ shortcut: QuickActionShortcut) {
        switch shortcut.actionKind {
        case .toggleDarkMode:
            Task { [weak self] in
                let succeeded = await Task.detached(priority: .userInitiated) { () -> Bool in
                    let src = "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"
                    var err: NSDictionary?
                    NSAppleScript(source: src)?.executeAndReturnError(&err)
                    return err == nil
                }.value
                guard let self else { return }
                self.triggerLiveNotification(
                    LiveNotificationPayload(
                        category: .systemStatus,
                        title: succeeded ? "系统外观已切换" : "外观切换需要自动化权限",
                        subtitle: succeeded ? "已执行快捷指令：深浅色外观切换" : "请在「系统设置 → 隐私与安全性 → 自动化」中允许控制 System Events",
                        sfSymbol: succeeded ? "moon.circle.fill" : "exclamationmark.triangle.fill",
                        accentHex: succeeded ? "#6366F1" : "#F59E0B"
                    )
                )
            }
        case .interactiveScreenshot:
            isPinnedExpanded = false
            collapseIslandIfNotPinned()
            if Self.isRunningInAppSandbox {
                let screenshotAppURL = URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app")
                NSWorkspace.shared.openApplication(at: screenshotAppURL, configuration: NSWorkspace.OpenConfiguration())
            } else {
                Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 220_000_000)
                    let captured = await Task.detached(priority: .userInitiated) { () -> Bool in
                        let proc = Process()
                        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                        proc.arguments = ["-i", "-c"]
                        do {
                            try proc.run()
                            proc.waitUntilExit()
                            return proc.terminationStatus == 0
                        } catch {
                            return false
                        }
                    }.value
                    guard let self, captured else { return }
                    self.triggerLiveNotification(
                        LiveNotificationPayload(
                            category: .systemStatus,
                            title: "区域截屏已复制",
                            subtitle: "截图已写入系统剪贴板，可直接 ⌘V 粘贴",
                            sfSymbol: "camera.viewfinder",
                            accentHex: "#38BDF8"
                        )
                    )
                }
            }
        case .scrollingScreenshot:
            startScrollingScreenshot()
        case .lockScreen:
            Task.detached(priority: .userInitiated) {
                let src = "tell application \"System Events\" to keystroke \"q\" using {command down, control down}"
                var err: NSDictionary?
                NSAppleScript(source: src)?.executeAndReturnError(&err)
            }
        case .cleanClipboard:
            let pb = NSPasteboard.general
            let concealedTypes: Set<NSPasteboard.PasteboardType> = [
                NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
                NSPasteboard.PasteboardType("org.nspasteboard.TransientType"),
                NSPasteboard.PasteboardType("com.agilebits.onepassword")
            ]
            if let types = pb.types, types.contains(where: { concealedTypes.contains($0) }) {
                triggerLiveNotification(
                    LiveNotificationPayload(
                        category: .systemStatus,
                        title: "已跳过敏感剪贴板内容",
                        subtitle: "检测到密码管理器隐私标记，未执行明文改写",
                        sfSymbol: "lock.shield.fill",
                        accentHex: "#F59E0B"
                    )
                )
                return
            }
            if let plain = pb.string(forType: .string) {
                pb.clearContents()
                pb.setString(plain, forType: .string)
                // Advance pasteboard changeCount so pollClipboardIfChanged() does not re-ingest cleaned text
                lastPasteboardChangeCount = pb.changeCount
                triggerLiveNotification(
                    LiveNotificationPayload(
                        category: .systemStatus,
                        title: "剪贴板格式已净化",
                        subtitle: "已剥离富文本样式，保留纯文本 (\(plain.count) 字符)",
                        sfSymbol: "doc.on.clipboard.fill",
                        accentHex: "#10B981"
                    )
                )
            }
        case .toggleDesktopIcons:
            if Self.isRunningInAppSandbox {
                triggerLiveNotification(
                    LiveNotificationPayload(
                        category: .systemStatus,
                        title: "沙盒环境暂不支持隐藏桌面图标",
                        subtitle: "请使用 GitHub 开源直装版或通过 macOS 快捷指令执行",
                        sfSymbol: "lock.shield.fill",
                        accentHex: "#F59E0B"
                    )
                )
                return
            }
            Task { [weak self] in
                let toggleSuccess = await Task.detached(priority: .userInitiated) { () -> Bool in
                    let readProc = Process()
                    readProc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
                    readProc.arguments = ["read", "com.apple.finder", "CreateDesktop"]
                    let pipe = Pipe()
                    readProc.standardOutput = pipe
                    guard (try? readProc.run()) != nil else { return false }
                    readProc.waitUntilExit()
                    let currentStr = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "true"
                    let nextVal = (currentStr == "false" || currentStr == "0") ? "true" : "false"

                    let writeProc = Process()
                    writeProc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
                    writeProc.arguments = ["write", "com.apple.finder", "CreateDesktop", "-bool", nextVal]
                    guard (try? writeProc.run()) != nil else { return false }
                    writeProc.waitUntilExit()
                    let killProc = Process()
                    killProc.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
                    killProc.arguments = ["Finder"]
                    try? killProc.run()
                    return true
                }.value
                guard let self else { return }
                self.triggerLiveNotification(
                    LiveNotificationPayload(
                        category: .systemStatus,
                        title: "桌面图标状态切换",
                        subtitle: toggleSuccess ? "演示纯净桌面模式已更新" : "如需深度隐藏桌面图标，可使用系统快捷指令或专注模式",
                        sfSymbol: "menubar.dock.rectangle",
                        accentHex: "#F59E0B"
                    )
                )
            }
        case .openActivityMonitor:
            let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        case .triggerHydrationAlert:
            triggerSampleNotification(category: .hydration)
        case .openFloatingAICapsule:
            isFloatingAICapsuleVisible.toggle()
        case .cleanMemoryAndDisk:
            performMemoryAndDiskCleanup(manual: true)
        }
    }

    public func startScrollingScreenshot() {
        isPinnedExpanded = false
        collapseIslandIfNotPinned()
        if let handler = onStartScrollingScreenshot {
            handler()
        } else {
            triggerLiveNotification(
                LiveNotificationPayload(
                    category: .systemStatus,
                    title: AuraL10n.t("滚动截屏未就绪", en: "Scrolling Screenshot Unavailable"),
                    subtitle: AuraL10n.t("请在桌面应用模式下使用滚动长截屏", en: "Scrolling screenshot requires the desktop UI controller"),
                    sfSymbol: "exclamationmark.triangle.fill",
                    accentHex: "#F59E0B"
                )
            )
        }
    }

    /// Persists a stitched scrolling screenshot PNG, copies it to the system clipboard,
    /// adds it to AuraNotch File Shelf for instant drag/AirDrop, and shows a confirmation toast.
    @discardableResult
    public func completeScrollingScreenshot(
        image: CGImage,
        saveToURL: URL? = nil,
        frameCount: Int = 1
    ) -> URL? {
        guard let pngData = ScrollingScreenshotStitcher.encodePNG(image) else { return nil }

        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(pngData, forType: .png)
        lastPasteboardChangeCount = pb.changeCount

        let targetURL: URL
        if let saveToURL {
            targetURL = saveToURL
        } else {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd_HHmmss"
            let fileName = "AuraNotch_ScrollShot_\(formatter.string(from: Date())).png"
            targetURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        }

        do {
            try pngData.write(to: targetURL, options: [.atomic])
            addFilesToShelf(urls: [targetURL])
        } catch {
            // Clipboard copy still succeeded even if disk write failed
        }

        let dims = "\(image.width)×\(image.height)px"
        let subtitle: String
        if saveToURL != nil {
            subtitle = AuraL10n.t(
                "\(dims)（\(frameCount) 屏）· 已保存为 \(targetURL.lastPathComponent) 并复制剪贴板",
                en: "\(dims) (\(frameCount) frames) · Saved to \(targetURL.lastPathComponent) & copied"
            )
        } else {
            subtitle = AuraL10n.t(
                "\(dims)（\(frameCount) 屏）· 已复制剪贴板并存入流光岛暂存区",
                en: "\(dims) (\(frameCount) frames) · Copied to clipboard & added to File Shelf"
            )
        }
        triggerLiveNotification(
            LiveNotificationPayload(
                category: .systemStatus,
                title: AuraL10n.t("滚动长截屏已拼接完成", en: "Scrolling Screenshot Ready"),
                subtitle: subtitle,
                sfSymbol: "rectangle.expand.vertical",
                accentHex: "#0EA5E9"
            )
        )
        return targetURL
    }

    /// Evaluates system memory/disk guard thresholds using edge-triggered hysteresis so users
    /// with persistently low disk or elevated RAM receive a single alert instead of periodic nags.
    internal func evaluateResourceGuardThresholds(
        memoryUsagePercent: Int,
        diskFreeGB: Double,
        now: Date = Date()
    ) {
        // Re-arm when usage recovers cleanly below hysteresis thresholds
        if memoryUsagePercent <= 80 {
            isMemoryGuardAlertArmed = true
        }
        if diskFreeGB >= 18.0 {
            isDiskGuardAlertArmed = true
        }
        guard settings.enableResourceGuardAlerts else { return }

        if memoryUsagePercent >= 88 && isMemoryGuardAlertArmed && now.timeIntervalSince(lastMemoryGuardAlertAt) >= 1800 {
            isMemoryGuardAlertArmed = false
            lastMemoryGuardAlertAt = now
            performMemoryAndDiskCleanup(manual: false)
            triggerLiveNotification(
                LiveNotificationPayload(
                    category: .systemStatus,
                    title: "⚠️ 系统内存占用偏高 (\(memoryUsagePercent)%)",
                    subtitle: "已自动释放 AuraNotch 自身缓存，建议检查后台高内存应用",
                    sfSymbol: "memorychip.fill",
                    accentHex: "#F59E0B"
                )
            )
        } else if diskFreeGB > 0 && diskFreeGB < 15.0 && isDiskGuardAlertArmed && now.timeIntervalSince(lastDiskGuardAlertAt) >= 1800 {
            isDiskGuardAlertArmed = false
            lastDiskGuardAlertAt = now
            performMemoryAndDiskCleanup(manual: false)
            triggerLiveNotification(
                LiveNotificationPayload(
                    category: .systemStatus,
                    title: "💾 磁盘剩余空间不足 (\(String(format: "%.1f", diskFreeGB)) GB)",
                    subtitle: "已自动清理 AuraNotch 过期临时归档，建议及时释放磁盘空间",
                    sfSymbol: "internaldrive.fill",
                    accentHex: "#EF4444"
                )
            )
        }
    }

    /// Trims AuraNotch's in-memory caches and cleans AuraNotch-owned temporary disk files on a background queue.
    /// When `manual == true`, clears all unreferenced AuraNotch temp artifacts immediately and displays a summary banner.
    public func performMemoryAndDiskCleanup(manual: Bool) {
        // 1. Trim AuraNotch in-memory caches
        musicService.trimMemoryCaches()
        onTrimUIImageCaches?()
        activeSharingPicker = nil
        if notificationHistory.count > 20 {
            notificationHistory = Array(notificationHistory.prefix(20))
        }
        let activeMeetingIds = Set(upcomingMeetings.map(\.id))
        alertedMeetingIds = alertedMeetingIds.intersection(activeMeetingIds)
        if pomodoroSessions.count > Self.maxStoredPomodoroSessions {
            pomodoroSessions = Array(pomodoroSessions.prefix(Self.maxStoredPomodoroSessions))
        }
        if focusMinutesByDayKey.count > Self.maxStoredFocusDays {
            let recentKeys = Set(focusMinutesByDayKey.keys.sorted().suffix(Self.maxStoredFocusDays))
            focusMinutesByDayKey = focusMinutesByDayKey.filter { recentKeys.contains($0.key) }
        }

        // 2. Clean strictly whitelisted AuraNotch temporary disk artifacts off the main thread
        let activePaths = Set(fileShelfItems.map(\.filePath))
        let supportDir = storageFileURL.deletingLastPathComponent()
        let olderThanDays = manual ? 0 : 7
        persistenceQueue.async { [weak self] in
            let report = FileShelfService.cleanupTemporaryArtifacts(
                olderThanDays: olderThanDays,
                activeShelfPaths: activePaths,
                appSupportDirectory: supportDir
            )
            guard manual else { return }
            Task { @MainActor in
                guard let self else { return }
                let snap = self.systemMonitor.sampleCurrentStatus()
                self.systemStatus = snap
                let diskText = snap.diskFreeGB > 0 ? String(format: "%.1f GB", snap.diskFreeGB) : "未知"
                let detail = report.removedFileCount > 0
                    ? "清理 \(report.removedFileCount) 个临时文件（释放 \(report.formattedFreedSize)）· 内存 \(snap.memoryUsagePercent)% · 磁盘余 \(diskText)"
                    : "已释放内存缓存 · 暂无多余临时文件 · 内存 \(snap.memoryUsagePercent)% · 磁盘余 \(diskText)"
                self.triggerLiveNotification(
                    LiveNotificationPayload(
                        category: .systemStatus,
                        title: "✨ 缓存与临时空间清理完成",
                        subtitle: detail,
                        sfSymbol: "sparkles.rectangle.stack",
                        accentHex: "#14B8A6"
                    )
                )
            }
        }
    }

    // MARK: - AI Assistant & Agent Actions

    public func attachImagesForAI(urls: [URL]) {
        for url in urls {
            let path = url.path
            if !pendingAIImageAttachments.contains(path) {
                pendingAIImageAttachments.append(path)
            }
        }
        activeNotchTab = .aiChat
        expandIsland()
    }

    public func sendAIMessage(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !pendingAIImageAttachments.isEmpty else { return }

        let attachments = pendingAIImageAttachments
        pendingAIImageAttachments.removeAll()

        let priorHistory = aiMessages
        let userMsg = AIChatMessage(
            role: .user,
            content: trimmed.isEmpty ? "请分析拖入刘海的图片内容" : trimmed,
            modelBadge: "You",
            attachedImagePaths: attachments
        )
        aiMessages.append(userMsg)
        isAIGenerating = true

        let selectedModel = settings.selectedAIModel
        let baseURL = settings.customAIBaseURL
        let customModel = settings.customAIModelName
        let apiKey = settings.aiAPIKey
        let openCodeConfig = settings.openCode
        let existingOpenCodeSession = openCodeSessionId
        let activeBadge: String
        if selectedModel == .customOpenAI {
            activeBadge = customModel.isEmpty ? "Custom-AI" : customModel
        } else if selectedModel == .openCodeCLI {
            let m = openCodeConfig.modelOverride.trimmingCharacters(in: .whitespacesAndNewlines)
            activeBadge = m.isEmpty ? "OpenCode" : "OpenCode · \(m)"
        } else {
            activeBadge = selectedModel.displayName
        }

        let streamingMsgId = UUID()
        let currentEpoch = aiSessionEpoch
        aiGenerationTask?.cancel()

        aiGenerationTask = Task { [weak self] in
            guard let self else { return }
            let onDeltaHandler: @MainActor @Sendable (String) -> Void = { [weak self] partialText in
                guard let self, self.aiSessionEpoch == currentEpoch, !Task.isCancelled else { return }
                let wasSuppressed = self.isSavingSuppressed
                self.isSavingSuppressed = true
                if let idx = self.aiMessages.firstIndex(where: { $0.id == streamingMsgId }) {
                    self.aiMessages[idx].content = partialText
                } else {
                    self.aiMessages.append(
                        AIChatMessage(
                            id: streamingMsgId,
                            role: .assistant,
                            content: partialText,
                            modelBadge: "\(activeBadge) · 生成中"
                        )
                    )
                }
                self.isSavingSuppressed = wasSuppressed
            }

            let reply: AIChatMessage
            if selectedModel == .openCodeCLI {
                reply = await self.aiService.streamOpenCodeReply(
                    prompt: userMsg.content,
                    attachedFilePaths: attachments,
                    config: openCodeConfig,
                    existingSessionId: existingOpenCodeSession,
                    onSessionId: { [weak self] sid in
                        guard let self, self.aiSessionEpoch == currentEpoch else { return }
                        self.openCodeSessionId = sid
                    },
                    onDelta: onDeltaHandler
                )
            } else {
                reply = await self.aiService.streamReply(
                    prompt: userMsg.content,
                    attachedImagePaths: attachments,
                    history: priorHistory,
                    model: selectedModel,
                    customBaseURL: baseURL,
                    customModelName: customModel,
                    apiKey: apiKey,
                    onDelta: onDeltaHandler
                )
            }

            guard self.aiSessionEpoch == currentEpoch, !Task.isCancelled else { return }

            if let idx = self.aiMessages.firstIndex(where: { $0.id == streamingMsgId }) {
                self.aiMessages[idx] = AIChatMessage(
                    id: streamingMsgId,
                    role: reply.role,
                    content: reply.content,
                    modelBadge: reply.modelBadge,
                    attachedImagePaths: reply.attachedImagePaths,
                    agentActionProposal: reply.agentActionProposal,
                    createdAt: reply.createdAt
                )
            } else {
                self.aiMessages.append(reply)
            }
            if self.aiMessages.count > Self.maxStoredAIMessages {
                self.aiMessages = Array(self.aiMessages.suffix(Self.maxStoredAIMessages))
            }
            self.isAIGenerating = false
            self.saveStateToDisk()
        }
    }

    public func cancelAIGeneration() {
        aiGenerationTask?.cancel()
        aiGenerationTask = nil
        isAIGenerating = false
        if let lastIdx = aiMessages.indices.last,
           aiMessages[lastIdx].role == .assistant,
           aiMessages[lastIdx].modelBadge.hasSuffix(" · 生成中") {
            aiMessages[lastIdx].modelBadge = aiMessages[lastIdx].modelBadge.replacingOccurrences(of: " · 生成中", with: " · 已取消")
            if aiMessages[lastIdx].content == "…" {
                aiMessages[lastIdx].content = "已取消本次生成。"
            }
            saveStateToDisk()
        }
    }

    public func approveAgentProposal(messageId: UUID) {
        guard let idx = aiMessages.firstIndex(where: { $0.id == messageId }),
              var proposal = aiMessages[idx].agentActionProposal,
              proposal.isApproved == nil else { return }

        proposal.isApproved = true
        aiMessages[idx].agentActionProposal = proposal

        switch proposal.actionType {
        case .createTodos:
            let lines = proposal.payloadText.components(separatedBy: .newlines)
            var addedCount = 0
            for line in lines {
                let cleaned = line.replacingOccurrences(of: #"^\s*(?:[-*•]|\d+[.)、])\s*"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
                if !cleaned.isEmpty {
                    addTodo(title: cleaned, categoryTag: "AI 规划", priority: .high)
                    addedCount += 1
                }
            }
            triggerLiveNotification(
                LiveNotificationPayload(
                    category: .systemStatus,
                    title: "AI Agent 已执行审批",
                    subtitle: "\(addedCount) 项规划任务已同步写入待办看板",
                    sfSymbol: "checkmark.seal.fill",
                    accentHex: "#10B981"
                )
            )
        case .appendQuickNote:
            settings.scratchpadText += "\n" + proposal.payloadText
            triggerLiveNotification(
                LiveNotificationPayload(
                    category: .systemStatus,
                    title: "AI Agent 已写入速记",
                    subtitle: "内容已追加至灵动方舱临时笔记",
                    sfSymbol: "note.text.badge.plus",
                    accentHex: "#F59E0B"
                )
            )
        case .startPomodoro:
            let requestedMinutes = Int(proposal.payloadText.trimmingCharacters(in: .whitespacesAndNewlines))
            if let mins = requestedMinutes, (5...120).contains(mins) {
                pomodoroConfig.focusMinutes = mins
            }
            resetPomodoro(to: .focus)
            isPomodoroRunning = true
            triggerLiveNotification(
                LiveNotificationPayload(
                    category: .pomodoroFocus,
                    title: "AI Agent 已开启番茄钟",
                    subtitle: "\(pomodoroConfig.focusMinutes) 分钟深度专注倒计时已启动",
                    sfSymbol: "flame.fill",
                    accentHex: "#F97316"
                )
            )
        }
    }

    public func rejectAgentProposal(messageId: UUID) {
        guard let idx = aiMessages.firstIndex(where: { $0.id == messageId }),
              var proposal = aiMessages[idx].agentActionProposal else { return }
        proposal.isApproved = false
        aiMessages[idx].agentActionProposal = proposal
    }

    public func clearAIHistory() {
        aiSessionEpoch += 1
        aiGenerationTask?.cancel()
        aiGenerationTask = nil
        isAIGenerating = false
        openCodeSessionId = nil
        aiMessages = Self.makeDefaultSampleAIMessages()
    }

    public func resetOpenCodeSession() {
        openCodeSessionId = nil
    }

    public func refreshOpenCodeModels() async {
        guard !isLoadingOpenCodeModels else { return }
        cachedDetectedOpenCodePath = nil
        isLoadingOpenCodeModels = true
        let customPath = settings.openCode.executablePath
        let models = await aiService.fetchOpenCodeModels(customPath: customPath)
        availableOpenCodeModels = models
        isLoadingOpenCodeModels = false
    }

    // MARK: - Weather & Notifications

    public func refreshWeather() async {
        let requestedCity = settings.weatherCity
        weatherRefreshTask?.cancel()
        let task = Task { [weatherService] in
            await weatherService.fetchWeather(for: requestedCity)
        }
        weatherRefreshTask = task
        let snap = await task.value
        guard !Task.isCancelled, settings.weatherCity == requestedCity else { return }
        self.weather = snap
    }

    public func triggerLiveNotification(_ payload: LiveNotificationPayload, playSoundOverride: Bool? = nil) {
        activeLiveNotification = payload
        notificationHistory.insert(payload, at: 0)
        if notificationHistory.count > 30 {
            notificationHistory = Array(notificationHistory.prefix(30))
        }

        let shouldPlaySound = playSoundOverride ?? settings.notificationSoundEnabled
        if shouldPlaySound && settings.notificationSoundEnabled {
            NSSound(named: NSSound.Name("Glass"))?.play()
        }

        notificationDismissWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.activeLiveNotification = nil
            }
        }
        notificationDismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.2, execute: work)
    }

    public func dismissLiveNotification() {
        notificationDismissWorkItem?.cancel()
        activeLiveNotification = nil
    }

    // MARK: - Developer Live Activity Bridge (`auranotch://`)

    public func updateLiveTask(_ task: LiveTaskActivity) {
        liveTaskDismissWorkItem?.cancel()
        hudDismissWorkItem?.cancel()
        suspendedDeveloperLiveTask = nil
        activeLiveTask = task

        if task.state != .running {
            if settings.notificationSoundEnabled {
                NSSound(named: NSSound.Name(task.state == .success ? "Glass" : "Basso"))?.play()
            }
            let work = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    guard let self, self.activeLiveTask?.id == task.id else { return }
                    self.activeLiveTask = nil
                }
            }
            liveTaskDismissWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 6.0, execute: work)
        }
    }

    public func dismissLiveTask(id: String? = nil) {
        // A hardware HUD may be temporarily covering a developer Live Activity: clearing the suspended
        // developer task by id must still work and must not let it reappear when the HUD auto-dismisses.
        if let id, let suspended = suspendedDeveloperLiveTask, suspended.id == id {
            suspendedDeveloperLiveTask = nil
            return
        }
        if let id, activeLiveTask?.id != id { return }
        liveTaskDismissWorkItem?.cancel()
        hudDismissWorkItem?.cancel()
        if let current = activeLiveTask, HardwareHUDMonitor.isHardwareHUDTaskID(current.id) {
            activeLiveTask = suspendedDeveloperLiveTask
            suspendedDeveloperLiveTask = nil
        } else {
            suspendedDeveloperLiveTask = nil
            activeLiveTask = nil
        }
    }

    /// Presents a transient hardware HUD (volume / brightness) without overwriting or mis-caching
    /// either itself or an active developer Live Activity task.
    public func presentHardwareHUD(_ hudTask: LiveTaskActivity, autoDismissAfter seconds: TimeInterval = 1.8) {
        if let current = activeLiveTask, !HardwareHUDMonitor.isHardwareHUDTaskID(current.id) {
            suspendedDeveloperLiveTask = current
        }
        activeLiveTask = hudTask
        hudDismissWorkItem?.cancel()
        let hudId = hudTask.id
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.activeLiveTask?.id == hudId else { return }
                let restore = self.suspendedDeveloperLiveTask
                self.suspendedDeveloperLiveTask = nil
                self.activeLiveTask = (restore.map { !HardwareHUDMonitor.isHardwareHUDTaskID($0.id) } == true) ? restore : nil
            }
        }
        hudDismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, seconds), execute: work)
    }

    private func isURLBridgeAuthorized(_ url: URL) -> Bool {
        guard let expectedToken = urlBridgeToken, !expectedToken.isEmpty else { return true }
        return NotchURLCommandParser.extractToken(url) == expectedToken
    }

    @discardableResult
    public func handleURLCommand(_ url: URL) -> Bool {
        guard let command = NotchURLCommandParser.parse(url) else { return false }

        switch command {
        case .notify(let title, let subtitle, let accentHex, let sfSymbol):
            guard isURLBridgeAuthorized(url) else { return false }
            triggerLiveNotification(
                LiveNotificationPayload(
                    category: .systemStatus,
                    title: title,
                    subtitle: subtitle,
                    sfSymbol: sfSymbol,
                    accentHex: accentHex
                )
            )
        case .progress(let task):
            guard isURLBridgeAuthorized(url) else { return false }
            updateLiveTask(task)
        case .clearProgress(let id):
            guard isURLBridgeAuthorized(url) else { return false }
            dismissLiveTask(id: id)
        case .pomodoro(let action, let minutes, let taskTitle):
            guard isURLBridgeAuthorized(url) else { return false }
            if let minutes {
                pomodoroConfig.focusMinutes = min(max(minutes, 5), 120)
            }
            if let taskTitle, !taskTitle.isEmpty {
                addTodo(title: taskTitle, categoryTag: "CLI", priority: .high)
                linkedTodoId = todos.first?.id
            }
            switch action {
            case .start:
                resetPomodoro(to: .focus)
                isPomodoroRunning = true
                triggerLiveNotification(
                    LiveNotificationPayload(
                        category: .pomodoroFocus,
                        title: "🍅 番茄专注已启动",
                        subtitle: "\(pomodoroConfig.focusMinutes) 分钟专注" + (taskTitle.map { " · \($0)" } ?? ""),
                        sfSymbol: "flame.fill",
                        accentHex: "#F97316"
                    )
                )
            case .pause:
                isPomodoroRunning = false
            case .reset:
                resetPomodoro(to: .focus)
            }
        case .ask(let prompt):
            activeNotchTab = .aiChat
            expandIsland()
            let suppliedToken = NotchURLCommandParser.extractToken(url)
            if let expectedToken = urlBridgeToken, !expectedToken.isEmpty, suppliedToken == expectedToken {
                sendAIMessage(prompt)
            } else {
                pendingAIDraftPrompt = prompt
                triggerLiveNotification(
                    LiveNotificationPayload(
                        category: .systemStatus,
                        title: "已填入外部 AI 提问草稿",
                        subtitle: "为防止外部链接自动消耗 API 额度，请确认后手动发送",
                        sfSymbol: "lock.shield.fill",
                        accentHex: "#F59E0B"
                    )
                )
            }
        case .didaOAuthCallback(let code, let state):
            handleDidaOAuthCallback(code: code, state: state)
        }
        return true
    }

    public func triggerSampleNotification(category: LiveNotificationPayload.NotificationCategory) {
        let payload: LiveNotificationPayload
        switch category {
        case .hydration:
            payload = LiveNotificationPayload(
                category: .hydration,
                title: "💧 喝水时间到啦",
                subtitle: "已连续工作 \(settings.hydrationIntervalMinutes) 分钟，补充 200ml 温水保持专注活力",
                sfSymbol: "drop.fill",
                accentHex: "#38BDF8"
            )
        case .sedentary:
            payload = LiveNotificationPayload(
                category: .sedentary,
                title: "🧘 久坐起立提醒",
                subtitle: "已久坐 \(settings.sedentaryIntervalMinutes) 分钟，转动肩颈远眺 30 秒吧",
                sfSymbol: "figure.walk",
                accentHex: "#10B981"
            )
        case .bedtime:
            payload = LiveNotificationPayload(
                category: .bedtime,
                title: "🌙 夜深助眠提醒",
                subtitle: "已到设定入睡时间 (\(settings.bedtimeHour):00)，调暗屏幕准备休息",
                sfSymbol: "moon.stars.fill",
                accentHex: "#8B5CF6"
            )
        case .weatherAlert:
            payload = LiveNotificationPayload(
                category: .weatherAlert,
                title: "🌤️ \(weather.city)实时天气提醒",
                subtitle: "当前 \(Int(weather.temperatureCelsius))°C \(weather.conditionText)，湿度 \(weather.humidityPercent)%",
                sfSymbol: weather.sfSymbol,
                accentHex: "#F59E0B"
            )
        case .charging:
            payload = LiveNotificationPayload(
                category: .charging,
                title: "⚡ 电源已连接 · 极速闪充中",
                subtitle: "当前电量 \(systemStatus.batteryPercent)% · 灵动能量守护中",
                sfSymbol: "bolt.batteryblock.fill",
                accentHex: "#22C55E"
            )
        case .systemStatus:
            payload = LiveNotificationPayload(
                category: .systemStatus,
                title: "🖥️ 系统性能状态正常",
                subtitle: "CPU 负载 \(systemStatus.cpuUsagePercent)% · 内存占用 \(systemStatus.memoryUsagePercent)% · ↓\(systemStatus.downloadSpeedText)",
                sfSymbol: "cpu.fill",
                accentHex: "#06B6D4"
            )
        case .activeApp:
            payload = LiveNotificationPayload(
                category: .activeApp,
                title: "🔄 前台联动：\(systemStatus.activeAppName)",
                subtitle: "已自动同步当前工作区上下文",
                sfSymbol: "app.connected.to.app.below.fill",
                accentHex: "#EC4899"
            )
        case .pomodoroDone:
            payload = LiveNotificationPayload(
                category: .pomodoroDone,
                title: "🍅 番茄专注目标达成",
                subtitle: "完成 1 个完整心流周期，今日累计专注再创新高",
                sfSymbol: "flame.fill",
                accentHex: "#F97316"
            )
        case .pomodoroFocus:
            payload = LiveNotificationPayload(
                category: .pomodoroFocus,
                title: "🎯 专注待办已就绪",
                subtitle: "已锁定心流任务，\(pomodoroConfig.focusMinutes) 分钟倒计时开启",
                sfSymbol: "flame.fill",
                accentHex: "#F97316"
            )
        }
        triggerLiveNotification(payload)
    }

    // MARK: - Runtime Timers & Observers

    private func setupRuntimeTimersAndObservers() {
        let ticker = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.handleOneSecondTick()
            }
        }
        ticker.tolerance = 0.25
        mainTickerTimer = ticker

        let visualizer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.handleVisualizerAndPetTick()
            }
        }
        visualizer.tolerance = 0.05
        subSecondVisualizerTimer = visualizer

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor in
                self?.handleActivatedApplication(app)
            }
        }

        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isSystemAsleep = true
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isSystemAsleep = false
                await self?.refreshWeather()
            }
        }

        // Automatically trim AuraNotch caches whenever macOS signals memory pressure
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        pressure.setEventHandler { [weak self] in
            Task { @MainActor in
                self?.performMemoryAndDiskCleanup(manual: false)
            }
        }
        pressure.resume()
        memoryPressureSource = pressure
    }

    private func handleOneSecondTick() {
        guard !isSystemAsleep else { return }
        tickCounter += 1
        pollClipboardIfChanged()
        tickPomodoroOneSecond()
        musicService.tick(deltaSeconds: 1.0, preferredSource: settings.preferredMusicSource) { [weak self] updatedTrack in
            guard let self else { return }
            if self.nowPlaying != updatedTrack {
                self.nowPlaying = updatedTrack
            }
        }
        // When collapsed, skip publishing elapsedSeconds-only ticks so NotchRootView does not redraw every second;
        // lyric line changes are published directly by advanceWallClockIfLyricLineChanged() at 0.18s precision.
        let latestTrack = musicService.track
        let metadataChanged = nowPlaying.title != latestTrack.title
            || nowPlaying.artist != latestTrack.artist
            || nowPlaying.isPlaying != latestTrack.isPlaying
            || nowPlaying.sourceName != latestTrack.sourceName
            || nowPlaying.lyrics != latestTrack.lyrics
        if isExpanded || metadataChanged {
            if nowPlaying != latestTrack {
                nowPlaying = latestTrack
            }
        } else if !latestTrack.lyrics.isEmpty {
            let oldIdx = LRCParser.activeAndNextLine(in: nowPlaying.lyrics, at: nowPlaying.elapsedSeconds, loopDuration: nowPlaying.durationSeconds).index
            let newIdx = LRCParser.activeAndNextLine(in: latestTrack.lyrics, at: latestTrack.elapsedSeconds, loopDuration: latestTrack.durationSeconds).index
            if oldIdx != newIdx {
                nowPlaying = latestTrack
            }
        }

        let sampleInterval = isExpanded ? 3 : 9
        if tickCounter % sampleInterval == 0 {
            let newSys = systemMonitor.sampleCurrentStatus()
            if settings.enableChargingAnimation && newSys.isCharging && !previousChargingState {
                triggerSampleNotification(category: .charging)
            }
            previousChargingState = newSys.isCharging
            if systemStatus != newSys {
                systemStatus = newSys
            }

            // System memory & disk threshold guard alerts (state-edge triggered with hysteresis so persistent low disk never nags repeatedly)
            evaluateResourceGuardThresholds(
                memoryUsagePercent: newSys.memoryUsagePercent,
                diskFreeGB: newSys.diskFreeGB,
                now: Date()
            )
        }

        // Periodic self memory & expired temp disk cleanup every 6 hours
        if tickCounter % 21600 == 0 {
            performMemoryAndDiskCleanup(manual: false)
        }

        // Refresh weather every 30 minutes automatically
        if tickCounter % 1800 == 0 {
            Task { [weak self] in
                await self?.refreshWeather()
            }
        }

        // Refresh WeCom/Calendar meetings every 5 minutes & trigger 5-minute pre-meeting alert
        if tickCounter % 300 == 0 && (settings.enableSystemCalendarSync || !settings.wecomICSURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
            Task { [weak self] in
                await self?.refreshMeetings()
            }
        }
        if tickCounter % 30 == 0, let next = nextMeeting {
            let mins = next.minutesUntilStart()
            if (1...5).contains(mins), !alertedMeetingIds.contains(next.id) {
                alertedMeetingIds.insert(next.id)
                triggerLiveNotification(
                    LiveNotificationPayload(
                        category: .systemStatus,
                        title: "📅 \(mins) 分钟后：\(next.title)",
                        subtitle: next.meetingURL != nil ? "来自 \(next.sourceName) · 展开刘海可一键入会" : "来自 \(next.sourceName)",
                        sfSymbol: "video.fill",
                        accentHex: "#38BDF8"
                    )
                )
            }
        }

        if tickCounter % 60 == 0 {
            if settings.enableHydrationReminder {
                minutesSinceHydrationAlert += 1
                if minutesSinceHydrationAlert >= max(5, settings.hydrationIntervalMinutes) {
                    minutesSinceHydrationAlert = 0
                    triggerSampleNotification(category: .hydration)
                }
            }
            if settings.enableSedentaryReminder {
                minutesSinceSedentaryAlert += 1
                if minutesSinceSedentaryAlert >= max(10, settings.sedentaryIntervalMinutes) {
                    minutesSinceSedentaryAlert = 0
                    triggerSampleNotification(category: .sedentary)
                }
            }
            if settings.enableBedtimeReminder {
                let now = Date()
                let cal = Calendar.current
                let currentHour = cal.component(.hour, from: now)
                let todayKey = CalendarGridGenerator.dayKey(for: now, calendar: cal)
                if currentHour == settings.bedtimeHour && lastBedtimeAlertDayKey != todayKey {
                    lastBedtimeAlertDayKey = todayKey
                    triggerSampleNotification(category: .bedtime)
                }
            }
            if settings.didaSync.enabled && settings.didaSync.syncIntervalMinutes > 0 && !didaAccessToken.isEmpty {
                minutesSinceDidaSync += 1
                if minutesSinceDidaSync >= settings.didaSync.syncIntervalMinutes {
                    minutesSinceDidaSync = 0
                    didaSyncTask?.cancel()
                    didaSyncTask = Task { [weak self] in
                        await self?.syncWithDida(manual: false)
                    }
                }
            }
        }
    }

    private func handleVisualizerAndPetTick() {
        guard !isSystemAsleep else { return }
        // Poll volume / brightness hardware HUD every ~0.36s when enabled
        if settings.enableHardwareHUD {
            hudTickDivisor += 1
            if hudTickDivisor % 2 == 0, let hudTask = hardwareMonitor.pollDeltaHUD() {
                presentHardwareHUD(hudTask)
            }
        }
        let petEnabled = settings.notchPetStyle != .none
        guard nowPlaying.isPlaying || petEnabled else { return }
        if nowPlaying.isPlaying, let updatedTrack = musicService.advanceWallClockIfLyricLineChanged() {
            nowPlaying = updatedTrack
        }
        // Throttle idle collapsed-mode spectrum & pet animation from 5.5fps to ~1.8fps to slash SwiftUI layout CPU
        if !isExpanded {
            collapsedMotionDivisor += 1
            guard collapsedMotionDivisor % 3 == 0 else { return }
        }
        motion.tickSpectrum(
            isPlaying: nowPlaying.isPlaying,
            realSynthBars: musicService.sampleLiveSpectrumBars()
        )
        motion.tickPet(enabled: petEnabled)
    }

    private func handleActivatedApplication(_ app: NSRunningApplication?) {
        guard let app = app,
              let name = app.localizedName,
              let bundleId = app.bundleIdentifier,
              !name.contains("AuraNotch") else { return }

        let changed = (systemStatus.activeAppBundleId != bundleId)
        systemStatus.activeAppName = name
        systemStatus.activeAppBundleId = bundleId

        if changed && settings.enableActiveAppLinkageNotification && settings.rightWingMode == .activeAppLinkage && !isExpanded {
            triggerSampleNotification(category: .activeApp)
        }
    }

    // MARK: - Software Update Checking

    public var currentAppVersionString: String {
        UpdateCheckService.currentAppVersion()
    }

    public func checkForUpdates(manual: Bool) async {
        guard !isCheckingForUpdates else { return }
        isCheckingForUpdates = true
        if manual {
            updateCheckStatusMessage = "正在检查 GitHub 最新版本…"
        }
        defer { isCheckingForUpdates = false }

        let currentVersion = UpdateCheckService.currentAppVersion()
        guard let latest = await updateService.fetchLatestRelease() else {
            if manual {
                updateCheckStatusMessage = AuraL10n.t(
                    "检查更新失败，请稍后重试或手动访问 GitHub Releases",
                    en: "Update check failed. Please retry or open GitHub Releases."
                )
            }
            return
        }

        if UpdateCheckService.isNewerVersion(latest.version, than: currentVersion) {
            availableUpdate = latest
            updateCheckStatusMessage = AuraL10n.t(
                "发现新版本 \(latest.tagName)（当前 v\(currentVersion)）",
                en: "Update available: \(latest.tagName) (current v\(currentVersion))"
            )
            triggerLiveNotification(
                LiveNotificationPayload(
                    category: .systemStatus,
                    title: AuraL10n.t("🚀 发现新版本 AuraNotch \(latest.tagName)", en: "🚀 AuraNotch \(latest.tagName) Available"),
                    subtitle: AuraL10n.t(
                        "当前 v\(currentVersion)，可在主控制台「快捷指令与关于」或菜单栏一键前往下载",
                        en: "Running v\(currentVersion). Open Studio → Shortcuts & About or Menu Bar to download."
                    ),
                    sfSymbol: "arrow.down.circle.fill",
                    accentHex: "#10B981"
                ),
                playSoundOverride: manual
            )
        } else {
            availableUpdate = nil
            if manual {
                updateCheckStatusMessage = AuraL10n.t(
                    "当前已是最新版本 v\(currentVersion)",
                    en: "You're up to date (v\(currentVersion))"
                )
                triggerLiveNotification(
                    LiveNotificationPayload(
                        category: .systemStatus,
                        title: AuraL10n.t("✅ 已是最新版本", en: "✅ Up to Date"),
                        subtitle: AuraL10n.t(
                            "当前 AuraNotch v\(currentVersion) 已与 GitHub 最新正式版同步",
                            en: "AuraNotch v\(currentVersion) is the latest stable release."
                        ),
                        sfSymbol: "checkmark.seal.fill",
                        accentHex: "#38BDF8"
                    ),
                    playSoundOverride: false
                )
            }
        }
    }

    public func openUpdateDownloadPage() {
        let target = availableUpdate?.htmlURL ?? UpdateCheckService.defaultReleasesPageURL
        NSWorkspace.shared.open(target)
    }

    // MARK: - Persistence

    private struct PersistedBundle: Codable, Sendable {
        var settings: AuraNotchSettings
        var todos: [TodoItem]
        var pomodoroConfig: PomodoroConfiguration
        var pomodoroSessions: [PomodoroSessionRecord]
        var focusMinutesByDayKey: [String: Int]
        var fileShelfItems: [FileShelfItem]
        var clipboardHistory: [ClipboardHistoryItem]
        var pinnedAppPaths: Set<String>
        var aiMessages: [AIChatMessage]
        var pendingDidaCompletions: [String: String]

        init(
            settings: AuraNotchSettings,
            todos: [TodoItem],
            pomodoroConfig: PomodoroConfiguration,
            pomodoroSessions: [PomodoroSessionRecord],
            focusMinutesByDayKey: [String: Int],
            fileShelfItems: [FileShelfItem],
            clipboardHistory: [ClipboardHistoryItem],
            pinnedAppPaths: Set<String>,
            aiMessages: [AIChatMessage],
            pendingDidaCompletions: [String: String] = [:]
        ) {
            self.settings = settings
            self.todos = todos
            self.pomodoroConfig = pomodoroConfig
            self.pomodoroSessions = pomodoroSessions
            self.focusMinutesByDayKey = focusMinutesByDayKey
            self.fileShelfItems = fileShelfItems
            self.clipboardHistory = clipboardHistory
            self.pinnedAppPaths = pinnedAppPaths
            self.aiMessages = aiMessages
            self.pendingDidaCompletions = pendingDidaCompletions
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.settings = (try? c.decodeIfPresent(AuraNotchSettings.self, forKey: .settings)) ?? AuraNotchSettings()
            self.todos = (try? c.decodeIfPresent([TodoItem].self, forKey: .todos)) ?? []
            self.pomodoroConfig = (try? c.decodeIfPresent(PomodoroConfiguration.self, forKey: .pomodoroConfig)) ?? PomodoroConfiguration()
            self.pomodoroSessions = (try? c.decodeIfPresent([PomodoroSessionRecord].self, forKey: .pomodoroSessions)) ?? []
            self.focusMinutesByDayKey = (try? c.decodeIfPresent([String: Int].self, forKey: .focusMinutesByDayKey)) ?? [:]
            self.fileShelfItems = (try? c.decodeIfPresent([FileShelfItem].self, forKey: .fileShelfItems)) ?? []
            self.clipboardHistory = (try? c.decodeIfPresent([ClipboardHistoryItem].self, forKey: .clipboardHistory)) ?? []
            self.pinnedAppPaths = (try? c.decodeIfPresent(Set<String>.self, forKey: .pinnedAppPaths)) ?? []
            self.aiMessages = (try? c.decodeIfPresent([AIChatMessage].self, forKey: .aiMessages)) ?? []
            self.pendingDidaCompletions = (try? c.decodeIfPresent([String: String].self, forKey: .pendingDidaCompletions)) ?? [:]
        }
    }

    public func saveStateToDisk(immediate: Bool = false) {
        guard !isSavingSuppressed else { return }
        if debounceDiskWrites && !immediate {
            debouncedSaveWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    self?.writeBundleImmediately(asynchronous: true)
                }
            }
            debouncedSaveWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        } else {
            writeBundleImmediately(asynchronous: false)
        }
    }

    public func flushStateToDisk() {
        debouncedSaveWorkItem?.cancel()
        debouncedSaveWorkItem = nil
        writeBundleImmediately(asynchronous: false)
    }

    private func writeBundleImmediately(asynchronous: Bool = false) {
        guard !isSavingSuppressed else { return }
        let trimmedSessions = pomodoroSessions.count > Self.maxStoredPomodoroSessions
            ? Array(pomodoroSessions.prefix(Self.maxStoredPomodoroSessions))
            : pomodoroSessions
        let trimmedMessages = aiMessages.count > Self.maxStoredAIMessages
            ? Array(aiMessages.suffix(Self.maxStoredAIMessages))
            : aiMessages
        let trimmedFocusMap: [String: Int]
        if focusMinutesByDayKey.count > Self.maxStoredFocusDays {
            let recentKeys = focusMinutesByDayKey.keys.sorted().suffix(Self.maxStoredFocusDays)
            trimmedFocusMap = Dictionary(uniqueKeysWithValues: recentKeys.compactMap { k in focusMinutesByDayKey[k].map { (k, $0) } })
        } else {
            trimmedFocusMap = focusMinutesByDayKey
        }

        let bundle = PersistedBundle(
            settings: settings,
            todos: todos,
            pomodoroConfig: pomodoroConfig,
            pomodoroSessions: trimmedSessions,
            focusMinutesByDayKey: trimmedFocusMap,
            fileShelfItems: fileShelfItems,
            clipboardHistory: clipboardHistory,
            pinnedAppPaths: pinnedAppPaths,
            aiMessages: trimmedMessages,
            pendingDidaCompletions: pendingDidaCompletions
        )
        let targetURL = storageFileURL
        if asynchronous {
            persistenceQueue.async {
                if let data = try? JSONEncoder().encode(bundle) {
                    try? data.write(to: targetURL, options: .atomic)
                    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: targetURL.path)
                }
            }
        } else {
            if let data = try? JSONEncoder().encode(bundle) {
                try? data.write(to: targetURL, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: targetURL.path)
            }
        }
    }

    private func loadStateFromDisk() {
        guard FileManager.default.fileExists(atPath: storageFileURL.path),
              let data = try? Data(contentsOf: storageFileURL) else {
            return
        }
        guard let bundle = try? JSONDecoder().decode(PersistedBundle.self, from: data) else {
            // Backup corrupted state file before falling back so user data is never silently overwritten
            let timestamp = Int(Date().timeIntervalSince1970)
            let backupURL = storageFileURL.deletingPathExtension()
                .appendingPathExtension("corrupted.\(timestamp).json")
            try? FileManager.default.copyItem(at: storageFileURL, to: backupURL)
            return
        }
        isSavingSuppressed = true
        defer { isSavingSuppressed = false }

        self.settings = bundle.settings
        self.todos = bundle.todos
        self.pomodoroConfig = bundle.pomodoroConfig
        self.pomodoroRemainingSeconds = bundle.pomodoroConfig.durationSeconds(for: pomodoroPhase)
        self.pomodoroSessions = bundle.pomodoroSessions
        self.focusMinutesByDayKey = bundle.focusMinutesByDayKey
        self.fileShelfItems = bundle.fileShelfItems
        let sanitizedClipboard = bundle.clipboardHistory.compactMap { item -> ClipboardHistoryItem? in
            guard !Self.containsSensitiveSecret(item.text) else { return nil }
            var clean = item
            if clean.text.count > Self.maxClipboardEntryLength {
                clean.text = String(clean.text.prefix(Self.maxClipboardEntryLength))
            }
            return clean
        }
        let hadClipboardRedaction = sanitizedClipboard.count != bundle.clipboardHistory.count
            || zip(sanitizedClipboard, bundle.clipboardHistory).contains { $0.text.count != $1.text.count }
        self.clipboardHistory = sanitizedClipboard
        self.pinnedAppPaths = bundle.pinnedAppPaths
        self.pendingDidaCompletions = bundle.pendingDidaCompletions
        if !bundle.aiMessages.isEmpty {
            self.aiMessages = bundle.aiMessages
        }
        if !bundle.settings.customLyricsLRC.isEmpty {
            musicService.updateCustomLyrics(bundle.settings.customLyricsLRC)
            self.nowPlaying = musicService.track
        }
        if hadClipboardRedaction {
            isSavingSuppressed = false
            saveStateToDisk(immediate: true)
        }
    }

    /// Migrates any legacy plaintext `aiAPIKey` from the JSON state file into macOS Keychain
    /// and rewrites the JSON immediately so plaintext secrets never remain on disk.
    private func hydrateAndMigrateAPIKey() {
        isSavingSuppressed = true
        if let token = secretStore.readSecret(account: AuraNotchSecretAccount.didaAccessToken), !token.isEmpty {
            didaAccessToken = token
        }
        if let secret = secretStore.readSecret(account: AuraNotchSecretAccount.didaClientSecret), !secret.isEmpty {
            didaClientSecret = secret
        }
        if settings.didaSync.enabled && !didaAccessToken.isEmpty {
            didaSyncStatus = "已连接（等待同步）"
        }
        isSavingSuppressed = false

        let legacyKey = settings.aiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !legacyKey.isEmpty {
            if secretStore.writeSecret(legacyKey, account: AuraNotchSecretAccount.aiAPIKey) {
                writeBundleImmediately()
            }
            return
        }

        if let storedKey = secretStore.readSecret(account: AuraNotchSecretAccount.aiAPIKey), !storedKey.isEmpty {
            isSavingSuppressed = true
            settings.aiAPIKey = storedKey
            isSavingSuppressed = false
        }
    }

    // MARK: - Default Seed Data

    private static func makeDefaultSampleTodos() -> [TodoItem] {
        let cal = Calendar.current
        let now = Date()
        return [
            TodoItem(
                title: "体验 AuraNotch 灵动方舱与流光声域歌词",
                notes: "将鼠标移至屏幕顶部刘海区域即可丝滑展开，支持固定展开态与双指滑动切换标签页。",
                categoryTag: "核心体验",
                priority: .urgent,
                status: .inProgress,
                dueDate: now,
                estimatedPomodoros: 2,
                completedPomodoros: 1
            ),
            TodoItem(
                title: "测试拖拽文件或图片到刘海暂存箱",
                notes: "支持图片一键压缩转换 PNG/JPEG 以及多文件打包 ZIP、隔空投送。",
                categoryTag: "效率工具",
                priority: .high,
                status: .backlog,
                dueDate: now,
                estimatedPomodoros: 1,
                completedPomodoros: 0
            ),
            TodoItem(
                title: "使用 Option+1 呼出 AI 悬浮胶囊协作",
                notes: "支持 DeepSeek V3/R1、Qwen、GLM-4.5 及 AI Agent 审批自动生成待办。",
                categoryTag: "AI 智脑",
                priority: .medium,
                status: .backlog,
                dueDate: cal.date(byAdding: .day, value: 1, to: now) ?? now,
                estimatedPomodoros: 2,
                completedPomodoros: 0
            ),
            TodoItem(
                title: "优化多屏幕刘海高度与非激活悬停交互",
                notes: "已默认开启非抢占式 NSPanel 与外接屏幕菜单栏等高对齐。",
                categoryTag: "架构升级",
                priority: .high,
                status: .completed,
                dueDate: cal.date(byAdding: .day, value: -1, to: now) ?? now,
                completedAt: now.addingTimeInterval(-7200),
                estimatedPomodoros: 2,
                completedPomodoros: 2
            )
        ]
    }

    private static func makeDefaultSampleFocusMap() -> [String: Int] {
        let cal = Calendar.current
        let today = Date()
        var map: [String: Int] = [:]
        let sampleMinutes = [50, 75, 25, 100, 50, 0, 75, 95, 45, 60]
        for (offset, mins) in sampleMinutes.enumerated() {
            if let d = cal.date(byAdding: .day, value: -offset, to: today), mins > 0 {
                map[CalendarGridGenerator.dayKey(for: d, calendar: cal)] = mins
            }
        }
        return map
    }

    private static func makeDefaultSampleAIMessages() -> [AIChatMessage] {
        [
            AIChatMessage(
                role: .assistant,
                content: "👋 您好！我是 **AuraNotch 流光智脑**。支持 **DeepSeek-V3/R1、Qwen、GLM-4.5、Doubao** 等多模型切换。\n\n您可以直接向我提问、拖拽图片到刘海分析，或让我帮您**拆解今日待办计划**（支持 AI Agent 一键审批上岛）！",
                modelBadge: "DeepSeek-V3 · 灵动智脑",
                agentActionProposal: AIAgentActionProposal(
                    actionType: .createTodos,
                    title: "AI Agent 提议：一键导入今日 3 项高效心流待办",
                    payloadText: "1. 梳理今日核心产出目标 (MIT)\n2. 开启 25 分钟番茄钟深度推进\n3. 整理今日灵感速记并归档"
                )
            )
        ]
    }
}

@MainActor
private final class AirDropSharingDelegate: NSObject, NSSharingServiceDelegate {
    private let onComplete: @MainActor (String?) -> Void

    init(onComplete: @escaping @MainActor (String?) -> Void) {
        self.onComplete = onComplete
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        onComplete("AirDrop 已发送 \(items.count) 项")
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: any Error) {
        let nsErr = error as NSError
        if nsErr.domain == NSCocoaErrorDomain && nsErr.code == NSUserCancelledError {
            onComplete(nil)
        } else {
            onComplete("AirDrop 未完成：\(error.localizedDescription)")
        }
    }
}
