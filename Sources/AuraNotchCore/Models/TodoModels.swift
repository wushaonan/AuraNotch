import Foundation

public enum TodoPriority: String, CaseIterable, Codable, Identifiable, Comparable, Sendable {
    case low = "low"
    case medium = "medium"
    case high = "high"
    case urgent = "urgent"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .low: return AuraL10n.t("普通", en: "Low")
        case .medium: return AuraL10n.t("重要", en: "Medium")
        case .high: return AuraL10n.t("高优", en: "High")
        case .urgent: return AuraL10n.t("紧急", en: "Urgent")
        }
    }

    public var rank: Int {
        switch self {
        case .low: return 0
        case .medium: return 1
        case .high: return 2
        case .urgent: return 3
        }
    }

    public static func < (lhs: TodoPriority, rhs: TodoPriority) -> Bool {
        lhs.rank < rhs.rank
    }
}

public enum TodoStatus: String, CaseIterable, Codable, Identifiable, Sendable {
    case backlog = "backlog"
    case inProgress = "inProgress"
    case completed = "completed"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .backlog: return AuraL10n.t("待办计划", en: "Backlog")
        case .inProgress: return AuraL10n.t("进行中", en: "In Progress")
        case .completed: return AuraL10n.t("已完成", en: "Completed")
        }
    }
}

public enum TodoFilterMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case all = "all"
    case pending = "pending"
    case inProgress = "inProgress"
    case completed = "completed"
    case highPriority = "highPriority"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return AuraL10n.t("全部", en: "All")
        case .pending: return AuraL10n.t("未完成", en: "Pending")
        case .inProgress: return AuraL10n.t("进行中", en: "Active")
        case .completed: return AuraL10n.t("已完成", en: "Done")
        case .highPriority: return AuraL10n.t("高优/紧急", en: "Priority")
        }
    }
}

public enum TodoSortOrder: String, CaseIterable, Codable, Identifiable, Sendable {
    case priorityDesc = "priorityDesc"
    case priorityAsc = "priorityAsc"
    case dueDateAsc = "dueDateAsc"
    case dueDateDesc = "dueDateDesc"
    case createdDesc = "createdDesc"
    case createdAsc = "createdAsc"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .priorityDesc: return AuraL10n.t("优先级最高在前", en: "Priority: High → Low")
        case .priorityAsc: return AuraL10n.t("优先级最低在前", en: "Priority: Low → High")
        case .dueDateAsc: return AuraL10n.t("截止时间由近到远", en: "Due Date: Soonest")
        case .dueDateDesc: return AuraL10n.t("截止时间由远到近", en: "Due Date: Latest")
        case .createdDesc: return AuraL10n.t("最新创建在前", en: "Newest First")
        case .createdAsc: return AuraL10n.t("最早创建在前", en: "Oldest First")
        }
    }
}

public enum CalendarViewSpan: String, CaseIterable, Codable, Identifiable, Sendable {
    case day = "day"
    case week = "week"
    case month = "month"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .day: return "按日时间线"
        case .week: return "按周视图"
        case .month: return "按月打卡日历"
        }
    }
}

public enum TodoSyncSource: String, CaseIterable, Codable, Identifiable, Sendable {
    case local = "local"
    case dida365 = "dida365"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .local: return "本地"
        case .dida365: return "滴答清单"
        }
    }
}

public enum DidaRegion: String, CaseIterable, Codable, Identifiable, Sendable {
    case china = "china"
    case international = "international"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .china: return "国内版 (dida365.com)"
        case .international: return "国际版 (ticktick.com)"
        }
    }

    public var apiBaseURL: String {
        switch self {
        case .china: return "https://api.dida365.com/open/v1"
        case .international: return "https://api.ticktick.com/open/v1"
        }
    }

    public var oauthAuthorizeURL: String {
        switch self {
        case .china: return "https://dida365.com/oauth/authorize"
        case .international: return "https://ticktick.com/oauth/authorize"
        }
    }

    public var oauthTokenURL: String {
        switch self {
        case .china: return "https://dida365.com/oauth/token"
        case .international: return "https://ticktick.com/oauth/token"
        }
    }

    public var developerPortalURL: String {
        switch self {
        case .china: return "https://developer.dida365.com/manage"
        case .international: return "https://developer.ticktick.com/manage"
        }
    }
}

public struct DidaProject: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var color: String?
    public var closed: Bool

    public init(id: String, name: String, color: String? = nil, closed: Bool = false) {
        self.id = id
        self.name = name
        self.color = color
        self.closed = closed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "未命名清单"
        self.color = try c.decodeIfPresent(String.self, forKey: .color)
        self.closed = try c.decodeIfPresent(Bool.self, forKey: .closed) ?? false
    }
}

public struct DidaSyncConfig: Codable, Equatable, Sendable {
    public static let oauthLoopbackPort: UInt16 = 18765
    public static let oauthRedirectURI = "http://127.0.0.1:18765/callback"

    public var enabled: Bool
    public var region: DidaRegion
    public var clientId: String
    /// Auto sync interval in minutes (`0` = manual only, `1...60` = periodic).
    public var syncIntervalMinutes: Int
    public var includeInbox: Bool
    /// Empty means sync all active projects; non-empty restricts sync to the selected project IDs.
    public var selectedProjectIds: [String]
    /// Target project ID when creating new todos in AuraNotch (empty = Inbox).
    public var defaultProjectId: String
    public var autoPushNewTodos: Bool
    public var autoSyncCompletion: Bool
    public var autoSyncDeletion: Bool

    public init(
        enabled: Bool = false,
        region: DidaRegion = .china,
        clientId: String = "",
        syncIntervalMinutes: Int = 5,
        includeInbox: Bool = true,
        selectedProjectIds: [String] = [],
        defaultProjectId: String = "",
        autoPushNewTodos: Bool = true,
        autoSyncCompletion: Bool = true,
        autoSyncDeletion: Bool = false
    ) {
        self.enabled = enabled
        self.region = region
        self.clientId = clientId
        self.syncIntervalMinutes = min(max(syncIntervalMinutes, 0), 60)
        self.includeInbox = includeInbox
        self.selectedProjectIds = selectedProjectIds
        self.defaultProjectId = defaultProjectId
        self.autoPushNewTodos = autoPushNewTodos
        self.autoSyncCompletion = autoSyncCompletion
        self.autoSyncDeletion = autoSyncDeletion
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DidaSyncConfig()
        self.enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? d.enabled
        self.region = (try? c.decodeIfPresent(DidaRegion.self, forKey: .region)) ?? d.region
        self.clientId = (try? c.decodeIfPresent(String.self, forKey: .clientId)) ?? d.clientId
        self.syncIntervalMinutes = min(max((try? c.decodeIfPresent(Int.self, forKey: .syncIntervalMinutes)) ?? d.syncIntervalMinutes, 0), 60)
        self.includeInbox = (try? c.decodeIfPresent(Bool.self, forKey: .includeInbox)) ?? d.includeInbox
        self.selectedProjectIds = (try? c.decodeIfPresent([String].self, forKey: .selectedProjectIds)) ?? d.selectedProjectIds
        self.defaultProjectId = (try? c.decodeIfPresent(String.self, forKey: .defaultProjectId)) ?? d.defaultProjectId
        self.autoPushNewTodos = (try? c.decodeIfPresent(Bool.self, forKey: .autoPushNewTodos)) ?? d.autoPushNewTodos
        self.autoSyncCompletion = (try? c.decodeIfPresent(Bool.self, forKey: .autoSyncCompletion)) ?? d.autoSyncCompletion
        self.autoSyncDeletion = (try? c.decodeIfPresent(Bool.self, forKey: .autoSyncDeletion)) ?? d.autoSyncDeletion
    }
}

public struct TodoItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var notes: String
    public var categoryTag: String
    public var priority: TodoPriority
    public var status: TodoStatus
    public var dueDate: Date
    public var createdAt: Date
    public var completedAt: Date?
    public var estimatedPomodoros: Int
    public var completedPomodoros: Int
    public var isExpandedInIsland: Bool
    public var externalSource: TodoSyncSource?
    public var externalTaskId: String?
    public var externalProjectId: String?
    public var externalRepeatFlag: String?
    public var completedForDueDate: Date?
    public var hasExplicitDueDate: Bool

    public var isCompleted: Bool {
        status == .completed
    }

    public var isFromDida: Bool {
        externalSource == .dida365 && externalTaskId != nil
    }

    public init(
        id: UUID = UUID(),
        title: String,
        notes: String = "",
        categoryTag: String = "工作",
        priority: TodoPriority = .medium,
        status: TodoStatus = .backlog,
        dueDate: Date = Date(),
        createdAt: Date = Date(),
        completedAt: Date? = nil,
        estimatedPomodoros: Int = 2,
        completedPomodoros: Int = 0,
        isExpandedInIsland: Bool = false,
        externalSource: TodoSyncSource? = nil,
        externalTaskId: String? = nil,
        externalProjectId: String? = nil,
        externalRepeatFlag: String? = nil,
        completedForDueDate: Date? = nil,
        hasExplicitDueDate: Bool = true
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.categoryTag = categoryTag
        self.priority = priority
        self.status = status
        self.dueDate = dueDate
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.estimatedPomodoros = estimatedPomodoros
        self.completedPomodoros = completedPomodoros
        self.isExpandedInIsland = isExpandedInIsland
        self.externalSource = externalSource
        self.externalTaskId = externalTaskId
        self.externalProjectId = externalProjectId
        self.externalRepeatFlag = externalRepeatFlag
        self.completedForDueDate = completedForDueDate
        self.hasExplicitDueDate = hasExplicitDueDate
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        self.categoryTag = try c.decodeIfPresent(String.self, forKey: .categoryTag) ?? "工作"
        self.priority = (try? c.decode(TodoPriority.self, forKey: .priority)) ?? .medium
        self.status = (try? c.decode(TodoStatus.self, forKey: .status)) ?? .backlog
        self.dueDate = try c.decodeIfPresent(Date.self, forKey: .dueDate) ?? Date()
        self.createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        self.completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
        self.estimatedPomodoros = max(1, try c.decodeIfPresent(Int.self, forKey: .estimatedPomodoros) ?? 2)
        self.completedPomodoros = max(0, try c.decodeIfPresent(Int.self, forKey: .completedPomodoros) ?? 0)
        self.isExpandedInIsland = try c.decodeIfPresent(Bool.self, forKey: .isExpandedInIsland) ?? false
        self.externalSource = try? c.decodeIfPresent(TodoSyncSource.self, forKey: .externalSource)
        self.externalTaskId = try c.decodeIfPresent(String.self, forKey: .externalTaskId)
        self.externalProjectId = try c.decodeIfPresent(String.self, forKey: .externalProjectId)
        self.externalRepeatFlag = try c.decodeIfPresent(String.self, forKey: .externalRepeatFlag)
        self.completedForDueDate = try c.decodeIfPresent(Date.self, forKey: .completedForDueDate)
        self.hasExplicitDueDate = try c.decodeIfPresent(Bool.self, forKey: .hasExplicitDueDate) ?? true
    }
}

/// Represents a single day cell in the Calendar & Habit/Focus Check-In Grid.
/// Always includes explicit `dayNumber` so users never see unnumbered green blocks.
public struct CalendarDayCheckInCell: Identifiable, Equatable, Sendable {
    public var id: String
    public var date: Date
    public var dayNumber: Int
    public var weekdayShortName: String
    public var isCurrentMonth: Bool
    public var isToday: Bool
    public var completedTasksCount: Int
    public var totalTasksCount: Int
    public var focusMinutes: Int

    /// Intensity 0...4 for visual check-in badge alongside the explicit date number
    public var checkInIntensity: Int {
        let score = completedTasksCount * 20 + focusMinutes
        if score == 0 { return 0 }
        if score < 25 { return 1 }
        if score < 50 { return 2 }
        if score < 90 { return 3 }
        return 4
    }

    public init(
        id: String,
        date: Date,
        dayNumber: Int,
        weekdayShortName: String,
        isCurrentMonth: Bool,
        isToday: Bool,
        completedTasksCount: Int,
        totalTasksCount: Int,
        focusMinutes: Int
    ) {
        self.id = id
        self.date = date
        self.dayNumber = dayNumber
        self.weekdayShortName = weekdayShortName
        self.isCurrentMonth = isCurrentMonth
        self.isToday = isToday
        self.completedTasksCount = completedTasksCount
        self.totalTasksCount = totalTasksCount
        self.focusMinutes = focusMinutes
    }
}

public struct CalendarGridGenerator: Sendable {
    private static let weekdayLabels = ["日", "一", "二", "三", "四", "五", "六"]

    public static func generateCells(
        for span: CalendarViewSpan,
        referenceDate: Date,
        todos: [TodoItem],
        focusMinutesByDayKey: [String: Int],
        calendar: Calendar = .current
    ) -> [CalendarDayCheckInCell] {
        switch span {
        case .day:
            return [makeCell(for: referenceDate, isCurrentMonth: true, referenceDate: referenceDate, todos: todos, focusMinutesByDayKey: focusMinutesByDayKey, calendar: calendar)]
        case .week:
            let startOfDay = calendar.startOfDay(for: referenceDate)
            let weekday = calendar.component(.weekday, from: startOfDay) // 1 = Sun ... 7 = Sat
            let offsetToMonday = (weekday + 5) % 7
            guard let monday = calendar.date(byAdding: .day, value: -offsetToMonday, to: startOfDay) else {
                return []
            }
            return (0..<7).compactMap { offset in
                guard let day = calendar.date(byAdding: .day, value: offset, to: monday) else { return nil }
                return makeCell(for: day, isCurrentMonth: true, referenceDate: referenceDate, todos: todos, focusMinutesByDayKey: focusMinutesByDayKey, calendar: calendar)
            }
        case .month:
            let comps = calendar.dateComponents([.year, .month], from: referenceDate)
            guard let firstOfMonth = calendar.date(from: comps),
                  let range = calendar.range(of: .day, in: .month, for: firstOfMonth) else {
                return []
            }
            let firstWeekday = calendar.component(.weekday, from: firstOfMonth) // 1=Sun..7=Sat
            let leadingDays = (firstWeekday + 5) % 7 // Monday-first alignment
            let totalCells = ((leadingDays + range.count + 6) / 7) * 7
            guard let gridStart = calendar.date(byAdding: .day, value: -leadingDays, to: firstOfMonth) else {
                return []
            }
            return (0..<totalCells).compactMap { idx in
                guard let date = calendar.date(byAdding: .day, value: idx, to: gridStart) else { return nil }
                let isSameMonth = calendar.isDate(date, equalTo: firstOfMonth, toGranularity: .month)
                return makeCell(for: date, isCurrentMonth: isSameMonth, referenceDate: referenceDate, todos: todos, focusMinutesByDayKey: focusMinutesByDayKey, calendar: calendar)
            }
        }
    }

    public static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
    }

    private static func makeCell(
        for date: Date,
        isCurrentMonth: Bool,
        referenceDate: Date,
        todos: [TodoItem],
        focusMinutesByDayKey: [String: Int],
        calendar: Calendar
    ) -> CalendarDayCheckInCell {
        let dayNum = calendar.component(.day, from: date)
        let weekdayIdx = max(0, min(6, calendar.component(.weekday, from: date) - 1))
        let key = dayKey(for: date, calendar: calendar)
        let matchingTodos = todos.filter { calendar.isDate($0.dueDate, inSameDayAs: date) }
        let completedCount = matchingTodos.filter { $0.isCompleted }.count
        let focusMins = focusMinutesByDayKey[key] ?? 0

        return CalendarDayCheckInCell(
            id: key,
            date: date,
            dayNumber: dayNum,
            weekdayShortName: weekdayLabels[weekdayIdx],
            isCurrentMonth: isCurrentMonth,
            isToday: calendar.isDateInToday(date),
            completedTasksCount: completedCount,
            totalTasksCount: matchingTodos.count,
            focusMinutes: focusMins
        )
    }
}
