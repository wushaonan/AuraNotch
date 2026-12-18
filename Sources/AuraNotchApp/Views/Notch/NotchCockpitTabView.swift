import SwiftUI
import AppKit
import AuraNotchCore

public struct NotchCockpitTabView: View {
    @ObservedObject public var store: AuraNotchStore
    @State private var isExpandedNoteSheetPresented: Bool = false

    public init(store: AuraNotchStore) {
        self.store = store
    }

    public var body: some View {
        let activeWidgets = store.settings.enabledCockpitWidgets.isEmpty
            ? CockpitWidgetKind.allCases
            : store.settings.enabledCockpitWidgets

        return VStack(spacing: 7) {
            if let meeting = store.nextMeeting {
                HStack(spacing: 8) {
                    Image(systemName: "video.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color(hex: "#38BDF8"))
                    Text(meeting.isOngoing() ? "进行中" : "\(max(0, meeting.minutesUntilStart())) 分钟后")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(meeting.isOngoing() ? Color(hex: "#10B981") : Color(hex: "#F59E0B"))
                    Text(meeting.title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                        .lineLimit(1)
                    Text("· \(meeting.sourceName)")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.white.opacity(0.55))
                    Spacer()
                    if meeting.meetingURL != nil {
                        Button("一键入会") {
                            store.joinMeeting(meeting)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(Color(hex: "#38BDF8").opacity(0.75)))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(hex: "#38BDF8").opacity(0.14))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color(hex: "#38BDF8").opacity(0.3), lineWidth: 0.8))
                )
            }

            HStack(spacing: 10) {
                ForEach(activeWidgets) { widget in
                    cockpitCard(for: widget)
                        .frame(
                            minWidth: store.settings.adaptiveStretchWidgets ? 120 : 168,
                            maxWidth: store.settings.adaptiveStretchWidgets ? .infinity : 168,
                            maxHeight: .infinity
                        )
                }
                if !store.settings.adaptiveStretchWidgets {
                    Spacer(minLength: 0)
                }
            }
        }
        .sheet(isPresented: $isExpandedNoteSheetPresented) {
            expandedScratchpadModal
        }
    }

    @ViewBuilder
    private func cockpitCard(for kind: CockpitWidgetKind) -> some View {
        switch kind {
        case .calendarCheckIn:
            calendarCheckInCard
        case .weatherForecast:
            weatherForecastCard
        case .pomodoroPod:
            pomodoroMiniCard
        case .quickScratchpad:
            quickScratchpadCard
        }
    }

    // MARK: - 1. Numbered Calendar & Habit Check-in Card (Full Month 1...31 with Explicit Day Numbers)
    private var calendarCheckInCard: some View {
        let weekCells = CalendarGridGenerator.generateCells(
            for: .week,
            referenceDate: Date(),
            todos: store.todos,
            focusMinutesByDayKey: store.focusMinutesByDayKey
        )
        let monthCells = CalendarGridGenerator.generateCells(
            for: .month,
            referenceDate: Date(),
            todos: store.todos,
            focusMinutesByDayKey: store.focusMinutesByDayKey
        )
        let rowHeight: CGFloat = monthCells.count > 35 ? 14.5 : 17.0

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Label(Self.formattedMonthHeader(Date()), systemImage: "calendar")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 2)
                Button {
                    store.activeNotchTab = .todoPomodoro
                } label: {
                    Text("月历打卡")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color(hex: "#10B981"))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color(hex: "#10B981").opacity(0.16)))
                }
                .buttonStyle(.plain)
            }

            // Weekday Header Row + Complete 5/6-week Month Grid (Days 1...31)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2.5), count: 7), spacing: 2) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { w in
                    Text(w)
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.48))
                }
                ForEach(monthCells) { cell in
                    ZStack {
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(checkInColor(intensity: cell.checkInIntensity, isToday: cell.isToday))
                        if cell.isToday {
                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                .strokeBorder(Color(hex: "#38BDF8"), lineWidth: 1.2)
                        }
                        // Explicit date number in every single grid cell!
                        Text("\(cell.dayNumber)")
                            .font(.system(size: 9, weight: cell.isToday ? .heavy : .semibold, design: .rounded))
                            .foregroundStyle(
                                cell.isCurrentMonth
                                ? .white.opacity(0.95)
                                : .white.opacity(0.28)
                            )
                    }
                    .frame(height: rowHeight)
                    .help("\(cell.id)：完成 \(cell.completedTasksCount) 项待办 · 专注 \(cell.focusMinutes) 分钟")
                }
            }

            Spacer(minLength: 0)

            let todayFocus = weekCells.first(where: { $0.isToday })?.focusMinutes ?? 0
            HStack(spacing: 4) {
                Circle()
                    .fill(Color(hex: "#10B981"))
                    .frame(width: 6, height: 6)
                Text("今日专注 \(todayFocus)m · 待办剩余 \(store.todos.filter { !$0.isCompleted }.count) 项")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
            }
        }
        .padding(10)
        .background(cockpitCardSurface)
    }

    private func checkInColor(intensity: Int, isToday: Bool) -> Color {
        switch intensity {
        case 0: return isToday ? Color(hex: "#38BDF8").opacity(0.22) : Color.white.opacity(0.06)
        case 1: return Color(hex: "#10B981").opacity(0.26)
        case 2: return Color(hex: "#10B981").opacity(0.44)
        case 3: return Color(hex: "#10B981").opacity(0.64)
        default: return Color(hex: "#10B981").opacity(0.86)
        }
    }

    // MARK: - 2. Weather & Forecast Card
    private var weatherForecastCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Menu {
                    ForEach(WeatherService.presetCities, id: \.name) { city in
                        Button(city.name) {
                            store.settings.weatherCity = city.name
                            Task { await store.refreshWeather() }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "location.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color(hex: "#38BDF8"))
                        Text(store.weather.city)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Spacer()

                Button {
                    Task { await store.refreshWeather() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .buttonStyle(.plain)
                .help("刷新实时天气")
            }

            HStack(alignment: .center, spacing: 8) {
                Image(systemName: store.weather.sfSymbol)
                    .font(.system(size: 26))
                    .symbolRenderingMode(.multicolor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Int(store.weather.temperatureCelsius))°C")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("\(store.weather.conditionText) · H:\(Int(store.weather.highCelsius))° L:\(Int(store.weather.lowCelsius))°")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                ForEach(store.weather.hourlyForecast.prefix(4)) { pt in
                    VStack(spacing: 3) {
                        Text(pt.hourLabel)
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                        Image(systemName: pt.sfSymbol)
                            .font(.system(size: 11))
                            .foregroundStyle(Color(hex: "#F59E0B"))
                        Text("\(Int(pt.tempCelsius))°")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.05)))
                }
            }
        }
        .padding(10)
        .background(cockpitCardSurface)
    }

    // MARK: - 3. Pomodoro Focus Mini-Pod
    private var pomodoroMiniCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(store.pomodoroPhase.title, systemImage: store.pomodoroPhase.badgeSymbol)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(Color(hex: "#F97316"))
                Spacer()
                HStack(spacing: 4) {
                    ForEach(PomodoroPhase.allCases) { phase in
                        Button {
                            store.resetPomodoro(to: phase)
                        } label: {
                            Circle()
                                .fill(store.pomodoroPhase == phase ? Color(hex: "#F97316") : Color.white.opacity(0.22))
                                .frame(width: 6, height: 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.12), lineWidth: 5)
                        .frame(width: 54, height: 54)
                    Circle()
                        .trim(from: 0, to: store.pomodoroProgressFraction)
                        .stroke(
                            LinearGradient(
                                colors: [Color(hex: "#F97316"), Color(hex: "#EC4899")],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            style: StrokeStyle(lineWidth: 5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: 54, height: 54)
                    Text(store.formattedPomodoroTime)
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(store.linkedTodoItem?.title ?? "自由心流专注")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(2)

                    HStack(spacing: 6) {
                        Button {
                            store.startOrPausePomodoro()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: store.isPomodoroRunning ? "pause.fill" : "play.fill")
                                Text(store.isPomodoroRunning ? "暂停" : "专注")
                            }
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color(hex: "#F97316")))
                        }
                        .buttonStyle(.plain)

                        Button {
                            store.resetPomodoro()
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(.white.opacity(0.75))
                                .padding(5)
                                .background(Circle().fill(Color.white.opacity(0.10)))
                        }
                        .buttonStyle(.plain)
                        .help("重置当前计时")
                    }
                }
            }

            Spacer(minLength: 0)

            HStack {
                let todayCount = store.pomodoroSessions.filter { Calendar.current.isDateInToday($0.completedAt) }.count
                Text("今日已完成 \(todayCount) 个番茄周期")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
                Button("详情 →") {
                    store.activeNotchTab = .todoPomodoro
                }
                .buttonStyle(.plain)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(Color(hex: "#F97316"))
            }
        }
        .padding(10)
        .background(cockpitCardSurface)
    }

    // MARK: - 4. High-Contrast Quick Scratchpad Card (Solves invisible input box complaint)
    private var quickScratchpadCard: some View {
        let noteColor = colorForTheme(store.settings.scratchpadColorTheme)

        return VStack(alignment: .leading, spacing: 6) {
            // Header: Title and Tools
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: "highlighter")
                        .font(.system(size: 11, weight: .bold))
                    Text("灵感速记")
                        .font(.system(size: 11.5, weight: .bold))
                        .lineLimit(1)
                }
                .foregroundStyle(noteColor)
                .fixedSize()

                Spacer(minLength: 4)

                // Single compact theme picker menu to save horizontal space
                Menu {
                    ForEach(NoteColorTheme.allCases) { theme in
                        Button {
                            store.settings.scratchpadColorTheme = theme
                        } label: {
                            HStack {
                                Circle().fill(colorForTheme(theme)).frame(width: 8, height: 8)
                                Text(theme.title)
                                if store.settings.scratchpadColorTheme == theme {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Circle()
                        .fill(noteColor)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.2))
                        .padding(2)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("更改速记字体颜色")

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(store.settings.scratchpadText, forType: .string)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.72))
                        .padding(3)
                }
                .buttonStyle(.plain)
                .help("一键复制速记内容")

                Button {
                    isExpandedNoteSheetPresented = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(3)
                }
                .buttonStyle(.plain)
                .help("展开大窗口编辑更多内容")
            }

            // High-contrast clearly outlined input box!
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.black.opacity(0.48))
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(noteColor.opacity(0.55), lineWidth: 1.1)

                TextEditor(text: $store.settings.scratchpadText)
                    .font(.system(size: CGFloat(store.settings.scratchpadFontSize), weight: .medium))
                    .foregroundStyle(noteColor)
                    .scrollContentBackground(.hidden)
                    .padding(6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(10)
        .background(cockpitCardSurface)
    }

    private var expandedScratchpadModal: some View {
        let noteColor = colorForTheme(store.settings.scratchpadColorTheme)
        return VStack(alignment: .leading, spacing: 14) {
            // Clean Top Bar: Title on Left, Controls on Right
            HStack(alignment: .center, spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "note.text")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color(hex: "#38BDF8"))
                    Text("灵感速记 · 专注编辑")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                }
                .fixedSize()

                Spacer()

                // Compact Color Theme Dots
                HStack(spacing: 6) {
                    ForEach(NoteColorTheme.allCases) { theme in
                        Button {
                            store.settings.scratchpadColorTheme = theme
                        } label: {
                            Circle()
                                .fill(colorForTheme(theme))
                                .frame(width: 14, height: 14)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.white, lineWidth: store.settings.scratchpadColorTheme == theme ? 2 : 0)
                                )
                        }
                        .buttonStyle(.plain)
                        .help("切换主题：\(theme.title)")
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.white.opacity(0.08)))

                Button("完成") {
                    isExpandedNoteSheetPresented = false
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.black.opacity(0.85))
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(noteColor.opacity(0.45), lineWidth: 1.2)

                TextEditor(text: $store.settings.scratchpadText)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(noteColor)
                    .scrollContentBackground(.hidden)
                    .padding(10)
            }
            .frame(minWidth: 540, minHeight: 320)
        }
        .padding(18)
        .frame(minWidth: 580, minHeight: 380)
        .background(Color(red: 0.10, green: 0.11, blue: 0.14))
        .preferredColorScheme(.dark)
    }

    private var cockpitCardSurface: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.white.opacity(0.065))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8)
            )
    }

    private func colorForTheme(_ theme: NoteColorTheme) -> Color {
        switch theme {
        case .pureWhite: return .white
        case .amber: return Color(hex: "#FBBF24")
        case .emerald: return Color(hex: "#34D399")
        case .sky: return Color(hex: "#38BDF8")
        case .rose: return Color(hex: "#FB7185")
        case .violet: return Color(hex: "#C084FC")
        }
    }

    private static let monthHeaderFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "yyyy年M月"
        return df
    }()

    private static func formattedMonthHeader(_ date: Date) -> String {
        monthHeaderFormatter.string(from: date)
    }
}
