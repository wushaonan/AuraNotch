import SwiftUI
import AppKit
import AuraNotchCore

public struct StudioMainWindowView: View {
    @ObservedObject public var store: AuraNotchStore
    @State private var customLRCDraft: String = ""
    @State private var newKanbanTodoTitle: String = ""
    @State private var newKanbanTodoCategory: String = "工作"
    @State private var newKanbanTodoPriority: TodoPriority = .high
    @State private var showDidaOAuthConfig: Bool = false
    @State private var isAccessibilityTrusted: Bool = MusicNowPlayingService.isAccessibilityTrusted

    public init(store: AuraNotchStore) {
        self.store = store
    }

    public var body: some View {
        NavigationSplitView {
            sidebarView
                .navigationSplitViewColumnWidth(min: 225, ideal: 245, max: 270)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    sectionHeaderBanner
                    detailContent
                }
                .padding(24)
            }
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 0.06, green: 0.07, blue: 0.11),
                        Color(red: 0.09, green: 0.10, blue: 0.16)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
        .frame(minWidth: 960, minHeight: 640)
        .preferredColorScheme(.dark)
    }

    // MARK: - Sidebar
    private var sidebarView: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Brand Header
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: "#38BDF8"), Color(hex: "#6366F1"), Color(hex: "#A855F7")],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 38, height: 38)
                    Image(systemName: "sparkles.rectangle.stack.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(AuraL10n.t("AuraNotch · 流光岛", en: "AuraNotch"))
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    Text(AuraL10n.t("macOS 灵动刘海生产力中心", en: "macOS Notch Productivity Studio"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)

            // Quick Expand Notch Action Bar
            HStack(spacing: 8) {
                Button {
                    if store.isExpanded {
                        store.isPinnedExpanded = false
                        store.collapseIslandIfNotPinned()
                    } else {
                        store.expandIsland()
                    }
                } label: {
                    Label(
                        store.isExpanded
                            ? AuraL10n.t("收起顶部刘海岛", en: "Collapse Notch")
                            : AuraL10n.t("展开顶部刘海岛", en: "Expand Notch"),
                        systemImage: "menubar.dock.rectangle.badge.record"
                    )
                        .font(.system(size: 11.5, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(hex: "#38BDF8").opacity(0.25))
                        )
                }
                .buttonStyle(.plain)

                Button {
                    store.togglePinExpanded()
                } label: {
                    Image(systemName: store.isPinnedExpanded ? "pin.fill" : "pin")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(store.isPinnedExpanded ? Color(hex: "#F59E0B") : .white.opacity(0.75))
                        .padding(7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help("锁定/解锁顶部灵动岛展开状态")
            }
            .padding(.horizontal, 14)

            Divider().opacity(0.2)

            // Section List
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(StudioSection.allCases) { sec in
                        Button {
                            store.activeStudioSection = sec
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: sec.sfSymbol)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(store.activeStudioSection == sec ? Color(hex: "#38BDF8") : .white.opacity(0.65))
                                    .frame(width: 22)
                                Text(sec.title)
                                    .font(.system(size: 13, weight: store.activeStudioSection == sec ? .bold : .medium))
                                    .foregroundStyle(store.activeStudioSection == sec ? .white : .white.opacity(0.78))
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(store.activeStudioSection == sec ? Color.white.opacity(0.11) : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
            }

            Spacer()

            // Live System Status Footer
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Circle().fill(Color(hex: "#10B981")).frame(width: 7, height: 7)
                    Text("CPU \(store.systemStatus.cpuUsagePercent)% · 内存 \(store.systemStatus.memoryUsagePercent)% · 磁盘 \(String(format: "%.0fG", store.systemStatus.diskFreeGB))")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.75))
                    Spacer()
                    Text("↓\(store.systemStatus.downloadSpeedText)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color(hex: "#38BDF8"))
                }
                Text("快捷键 ⌥ + 1 呼出桌面 AI 悬浮胶囊")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .padding(12)
            .background(Color.black.opacity(0.25))
        }
        .background(Color(red: 0.05, green: 0.06, blue: 0.09))
    }

    // MARK: - Header Banner
    private var sectionHeaderBanner: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: store.activeStudioSection.sfSymbol)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Color(hex: "#38BDF8"))
                    Text(store.activeStudioSection.title)
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                }
                Text(store.activeStudioSection.subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.65))
            }

            Spacer()

            // Quick switcher for active Notch Tab
            HStack(spacing: 6) {
                Text("灵动岛当前页:")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                Picker("", selection: $store.activeNotchTab) {
                    ForEach(NotchTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .labelsHidden()
                .frame(width: 120)
            }
        }
        .padding(16)
        .background(studioCardSurface)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch store.activeStudioSection {
        case .dashboard:
            dashboardSectionView
        case .appearance:
            appearanceSectionView
        case .todoCalendar:
            todoCalendarSectionView
        case .pomodoro:
            pomodoroSectionView
        case .musicLyrics:
            musicLyricsSectionView
        case .aiAssistant:
            aiAssistantSectionView
        case .notifications:
            notificationsSectionView
        case .shortcutsAbout:
            shortcutsAboutSectionView
        }
    }

    // MARK: - Section 1: Dashboard & Cockpit Widgets
    private var dashboardSectionView: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("灵动方舱小组件开关（自适应等宽撑满布局）", systemImage: "square.grid.2x2.fill")
                        .font(.system(size: 14, weight: .bold))
                    Spacer()
                    Toggle("已启用组件自动撑满剩余宽度", isOn: $store.settings.adaptiveStretchWidgets)
                        .toggleStyle(.switch)
                        .font(.system(size: 12))
                }

                Text("无论开启 1 个、2 个还是 4 个小组件，灵动方舱都会自动计算弹性网格宽度，彻底消除右侧留白。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.6))

                HStack(spacing: 12) {
                    ForEach(CockpitWidgetKind.allCases) { kind in
                        let isEnabled = store.settings.enabledCockpitWidgets.contains(kind)
                        Button {
                            if isEnabled {
                                if store.settings.enabledCockpitWidgets.count > 1 {
                                    store.settings.enabledCockpitWidgets.removeAll { $0 == kind }
                                }
                            } else {
                                store.settings.enabledCockpitWidgets.append(kind)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: isEnabled ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isEnabled ? Color(hex: "#10B981") : .white.opacity(0.4))
                                Image(systemName: kind.sfSymbol)
                                    .foregroundStyle(Color(hex: "#38BDF8"))
                                Text(kind.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isEnabled ? Color(hex: "#38BDF8").opacity(0.16) : Color.white.opacity(0.05))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(isEnabled ? Color(hex: "#38BDF8").opacity(0.5) : Color.clear, lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
            .background(studioCardSurface)

            // Live Interactive Preview of Cockpit
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("灵动方舱实时交互预览", systemImage: "eye.fill")
                        .font(.system(size: 14, weight: .bold))
                    Spacer()
                    Text("以下改动与顶部刘海岛实时同步")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: "#38BDF8"))
                }
                NotchCockpitTabView(store: store)
                    .frame(height: 235)
            }
            .padding(16)
            .background(studioCardSurface)
        }
    }

    // MARK: - Section 2: Appearance & Multi-Screen Geometry
    private var appearanceSectionView: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                // Morphology & Liquid Glass Material
                VStack(alignment: .leading, spacing: 12) {
                    Label("灵动岛形态与液态玻璃材质", systemImage: "wand.and.rays")
                        .font(.system(size: 14, weight: .bold))

                    Picker("灵动岛形态", selection: $store.settings.morphology) {
                        ForEach(NotchMorphology.allCases) { morph in
                            Text(morph.title).tag(morph)
                        }
                    }

                    Picker("背景视觉材质", selection: $store.settings.materialStyle) {
                        ForEach(NotchMaterialStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }

                    Picker("紧凑态左侧常驻徽标", selection: $store.settings.leftBadgeStyle) {
                        ForEach(CompactLeftBadgeStyle.allCases) { badge in
                            Text(badge.title).tag(badge)
                        }
                    }

                    Picker("紧凑态右侧联动内容", selection: $store.settings.rightWingMode) {
                        ForEach(CompactRightWingMode.allCases) { wing in
                            Text(wing.title).tag(wing)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(studioCardSurface)

                // Pet, Pull-cord & Multi-Screen Dimensions
                VStack(alignment: .leading, spacing: 12) {
                    Label("萌宠散步、吊绳与多屏幕尺寸精调", systemImage: "pawprint.fill")
                        .font(.system(size: 14, weight: .bold))

                    Picker("灵动岛散步宠物", selection: $store.settings.notchPetStyle) {
                        ForEach(NotchPetStyle.allCases) { pet in
                            Text("\(pet.emojiAvatar) \(pet.title)").tag(pet)
                        }
                    }

                    Toggle("鼠标悬停刘海时自动展开 (关闭后仅点击或 ⌥~ 展开)", isOn: $store.settings.expandOnHover)
                    Toggle("收起态显示歌曲标题 (与歌词均关闭时收起态更窄)", isOn: $store.settings.showSongTitleInCompact)
                    Toggle("收起态显示滚动歌词", isOn: $store.settings.showLyricsInCompact)
                    Toggle("显示刘海底部灵动吊绳动画 (点击可拉动展开)", isOn: $store.settings.showPullCordAnimation)
                    Toggle("显示灵动岛顶部锁定展开 (Pin) 按钮", isOn: $store.settings.showPinButtonInNotch)
                    Toggle("非抢占式悬停模式 (鼠标滑过灵动岛不改变当前前台应用)", isOn: $store.settings.nonActivatingHoverMode)
                    Toggle("全屏应用或全屏视频时自动隐藏刘海岛", isOn: $store.settings.hideInFullscreenApps)

                    if NSScreen.screens.count > 1 {
                        Picker("灵动岛驻留显示器", selection: $store.settings.selectedScreenIndex) {
                            ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { idx, scr in
                                Text("\(scr.localizedName) (#\(idx + 1))").tag(idx)
                            }
                        }
                    }

                    Divider().opacity(0.2)

                    Text(AuraL10n.t("收起态尺寸（顶部常驻条）", en: "Collapsed Bar Size"))
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.secondary)

                    HStack {
                        Text(AuraL10n.t("收起态宽度补偿 (\(Int(store.settings.compactWidthOffset)) pt)", en: "Collapsed Width (\(Int(store.settings.compactWidthOffset)) pt)"))
                            .font(.system(size: 12))
                            .frame(width: 170, alignment: .leading)
                        Slider(value: $store.settings.compactWidthOffset, in: -120...160, step: 4)
                    }

                    HStack {
                        Text(AuraL10n.t("收起态高度补偿 (\(Int(store.settings.compactHeightOffset)) pt)", en: "Collapsed Height (\(Int(store.settings.compactHeightOffset)) pt)"))
                            .font(.system(size: 12))
                            .frame(width: 170, alignment: .leading)
                        Slider(value: $store.settings.compactHeightOffset, in: -14...28, step: 2)
                    }

                    Text(AuraL10n.t("展开态尺寸（悬停 / 点击展开面板）", en: "Expanded Panel Size"))
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)

                    HStack {
                        Text(AuraL10n.t("展开态宽度补偿 (\(Int(store.settings.widthOffset)) pt)", en: "Expanded Width (\(Int(store.settings.widthOffset)) pt)"))
                            .font(.system(size: 12))
                            .frame(width: 170, alignment: .leading)
                        Slider(value: $store.settings.widthOffset, in: -140...220, step: 4)
                    }

                    HStack {
                        Text(AuraL10n.t("展开态高度补偿 (\(Int(store.settings.heightOffset)) pt)", en: "Expanded Height (\(Int(store.settings.heightOffset)) pt)"))
                            .font(.system(size: 12))
                            .frame(width: 170, alignment: .leading)
                        Slider(value: $store.settings.heightOffset, in: -90...140, step: 4)
                    }

                    if store.settings.compactWidthOffset != 0
                        || store.settings.compactHeightOffset != 0
                        || store.settings.widthOffset != 0
                        || store.settings.heightOffset != 0 {
                        HStack {
                            Spacer()
                            Button(AuraL10n.t("一键重置全部尺寸", en: "Reset All Sizes")) {
                                store.settings.compactWidthOffset = 0
                                store.settings.compactHeightOffset = 0
                                store.settings.widthOffset = 0
                                store.settings.heightOffset = 0
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }

                    HStack {
                        Text("鼠标移出回缩响应延迟 (\(store.settings.collapseDebounceMs) ms)")
                            .font(.system(size: 12))
                        Slider(
                            value: Binding(
                                get: { Double(store.settings.collapseDebounceMs) },
                                set: { store.settings.collapseDebounceMs = Int($0) }
                            ),
                            in: 80...450,
                            step: 10
                        )
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(studioCardSurface)
            }
        }
    }

    // MARK: - Section 3: Todo Kanban & Numbered Calendar
    private var todoCalendarSectionView: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Quick Add Todo Bar
            HStack(spacing: 10) {
                TextField("添加新的待办事项到看板与刘海岛…", text: $newKanbanTodoTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        addKanbanTodoIfNonEmpty()
                    }
                TextField("分类标签", text: $newKanbanTodoCategory)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                Picker("优先级", selection: $newKanbanTodoPriority) {
                    ForEach(TodoPriority.allCases) { prio in
                        Text(prio.title).tag(prio)
                    }
                }
                .frame(width: 140)
                Button("添加任务") {
                    addKanbanTodoIfNonEmpty()
                }
                .buttonStyle(.borderedProminent)
                .disabled(newKanbanTodoTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(16)
            .background(studioCardSurface)

            // Third-Party Todo Sync: Dida365 / TickTick Configurable Card
            didaSyncConfigCard

            // WeCom ICS & macOS Calendar Meetings Sync Card
            wecomMeetingsConfigCard

            // 3-Column Kanban Board ("以看板管理")
            HStack(alignment: .top, spacing: 14) {
                ForEach(TodoStatus.allCases) { status in
                    kanbanColumn(for: status)
                }
            }

            // Calendar Check-In View with Explicit Day Numbers (Day / Week / Month)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("数字标注打卡日历（按日 / 按周 / 按月）", systemImage: "calendar.badge.checkmark")
                        .font(.system(size: 14, weight: .bold))
                    Spacer()
                    Picker("视图跨度", selection: $store.calendarViewSpan) {
                        ForEach(CalendarViewSpan.allCases) { span in
                            Text(span.title).tag(span)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 260)

                    HStack(spacing: 6) {
                        Button {
                            store.shiftCalendarReference(by: -1)
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        Button("今天") {
                            store.calendarReferenceDate = Date()
                        }
                        Button {
                            store.shiftCalendarReference(by: 1)
                        } label: {
                            Image(systemName: "chevron.right")
                        }
                    }
                }

                let cells = store.currentCalendarCheckInCells
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: store.calendarViewSpan == .day ? 1 : 7), spacing: 8) {
                    ForEach(cells) { cell in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 4) {
                                    Text("\(cell.dayNumber)日")
                                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                                        .foregroundStyle(cell.isToday ? Color(hex: "#38BDF8") : .white)
                                    Text("周\(cell.weekdayShortName)")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.white.opacity(0.5))
                                }
                                Text("专注 \(cell.focusMinutes)m · 完成 \(cell.completedTasksCount) 项")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.72))
                            }
                            Spacer()
                        }
                        .padding(8)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color(hex: "#10B981").opacity(Double(cell.checkInIntensity) * 0.16 + 0.05))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(cell.isToday ? Color(hex: "#38BDF8") : Color.white.opacity(0.08), lineWidth: cell.isToday ? 1.5 : 0.8)
                                )
                        )
                    }
                }
            }
            .padding(16)
            .background(studioCardSurface)
        }
    }

    private func addKanbanTodoIfNonEmpty() {
        let trimmed = newKanbanTodoTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.addTodo(
            title: trimmed,
            categoryTag: newKanbanTodoCategory,
            priority: newKanbanTodoPriority
        )
        newKanbanTodoTitle = ""
    }

    private var didaSyncConfigCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("滴答清单 (Dida365 / TickTick) 双向同步", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color(hex: "#38BDF8"))
                Spacer()
                Text(store.didaSyncStatus)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                Toggle("启用同步", isOn: $store.settings.didaSync.enabled)
                    .toggleStyle(.switch)
                    .labelsHidden()
                Button {
                    Task { await store.syncWithDida(manual: true) }
                } label: {
                    Label(store.isDidaSyncing ? "同步中…" : "立即同步", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isDidaSyncing || store.didaAccessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if store.settings.didaSync.enabled {
                Divider().background(Color.white.opacity(0.1))

                HStack(spacing: 14) {
                    Picker("服务区域", selection: $store.settings.didaSync.region) {
                        ForEach(DidaRegion.allCases) { region in
                            Text(region.displayName).tag(region)
                        }
                    }
                    .frame(width: 260)

                    Picker("自动同步间隔", selection: $store.settings.didaSync.syncIntervalMinutes) {
                        Text("仅手动同步").tag(0)
                        Text("每 2 分钟").tag(2)
                        Text("每 5 分钟").tag(5)
                        Text("每 10 分钟").tag(10)
                        Text("每 15 分钟").tag(15)
                        Text("每 30 分钟").tag(30)
                    }
                    .frame(width: 210)

                    Spacer()
                }

                // Direct Bearer Access Token (Stored exclusively in macOS Keychain)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Access Token（仅加密存于 macOS Keychain）")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Button(showDidaOAuthConfig ? "收起 OAuth2 授权配置" : "使用 OAuth2 一键授权 ▸") {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showDidaOAuthConfig.toggle()
                            }
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11.5))
                    }

                    HStack(spacing: 8) {
                        SecureField("粘贴滴答清单 Open API Access Token…", text: $store.didaAccessToken)
                            .textFieldStyle(.roundedBorder)
                        if !store.didaAccessToken.isEmpty {
                            Button("清除 Token") {
                                store.didaAccessToken = ""
                                store.didaSyncStatus = "Token 已清除"
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }

                if showDidaOAuthConfig {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            TextField("Client ID", text: $store.settings.didaSync.clientId)
                                .textFieldStyle(.roundedBorder)
                            SecureField("Client Secret（存 Keychain）", text: $store.didaClientSecret)
                                .textFieldStyle(.roundedBorder)
                        }

                        HStack(spacing: 10) {
                            Text("回调地址：\(DidaSyncConfig.oauthRedirectURI)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.7))
                            Button("复制回调地址") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(DidaSyncConfig.oauthRedirectURI, forType: .string)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            if let devURL = URL(string: store.settings.didaSync.region.developerPortalURL) {
                                Link("打开开发者中心", destination: devURL)
                                    .font(.system(size: 11.5))
                            }

                            Spacer()

                            Button("打开浏览器一键授权") {
                                store.beginDidaOAuthInBrowser()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(store.settings.didaSync.clientId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.white.opacity(0.04))
                    )
                }

                // Bidirectional Sync Behavior Toggles
                HStack(spacing: 18) {
                    Toggle("包含收集箱 (Inbox)", isOn: $store.settings.didaSync.includeInbox)
                    Toggle("新建待办自动推送", isOn: $store.settings.didaSync.autoPushNewTodos)
                    Toggle("勾选完成自动回写", isOn: $store.settings.didaSync.autoSyncCompletion)
                    Toggle("删除时同步删除远端", isOn: $store.settings.didaSync.autoSyncDeletion)
                }
                .font(.system(size: 12))

                // Project Filter & Default Target Project (shown once projects are fetched)
                if !store.didaProjects.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("同步清单范围（不选则默认同步全部清单）：")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.75))
                            Spacer()
                            Picker("新建默认写入清单", selection: $store.settings.didaSync.defaultProjectId) {
                                Text("收集箱 (Inbox)").tag("")
                                ForEach(store.didaProjects) { project in
                                    Text(project.name).tag(project.id)
                                }
                            }
                            .frame(width: 240)
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(store.didaProjects) { project in
                                    let selected = store.settings.didaSync.selectedProjectIds.contains(project.id)
                                    Button {
                                        store.toggleDidaSelectedProject(project.id)
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 10))
                                            Text(project.name)
                                                .font(.system(size: 11, weight: .medium))
                                        }
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(
                                            Capsule().fill(selected ? Color(hex: "#38BDF8").opacity(0.28) : Color.white.opacity(0.08))
                                        )
                                        .foregroundStyle(selected ? .white : .white.opacity(0.72))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(studioCardSurface)
    }

    private var wecomMeetingsConfigCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("企业微信日程与会议接入（ICS 订阅 / macOS 系统日历）", systemImage: "video.badge.checkmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color(hex: "#38BDF8"))
                Spacer()
                Text("已加载 \(store.upcomingMeetings.count) 场日程")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.65))
                Button {
                    Task { await store.refreshMeetings() }
                } label: {
                    Label(store.isRefreshingMeetings ? "刷新中…" : "立即同步日程", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(store.isRefreshingMeetings)
            }

            HStack(spacing: 12) {
                Toggle("读取 macOS 系统日历（含已同步的企业微信日历）", isOn: $store.settings.enableSystemCalendarSync)
                    .onChange(of: store.settings.enableSystemCalendarSync) { _, enabled in
                        if enabled {
                            Task { await store.refreshMeetings() }
                        }
                    }
                Spacer()
            }

            HStack(spacing: 8) {
                TextField("粘贴企业微信日历 ICS 订阅链接（https:// 或 webcal://，留空则仅读系统日历）", text: $store.settings.wecomICSURL)
                    .textFieldStyle(.roundedBorder)
            }

            if !store.upcomingMeetings.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(store.upcomingMeetings.prefix(4)) { ev in
                        HStack(spacing: 8) {
                            Text(ev.isOngoing() ? "进行中" : "\(max(0, ev.minutesUntilStart())) 分钟后")
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(ev.isOngoing() ? Color(hex: "#10B981") : Color(hex: "#F59E0B"))
                            Text(ev.title)
                                .font(.system(size: 12, weight: .semibold))
                            Text("(\(ev.sourceName))")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.55))
                            Spacer()
                            if ev.meetingURL != nil {
                                Button("一键入会") {
                                    store.joinMeeting(ev)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(studioCardSurface)
    }

    private func kanbanColumn(for status: TodoStatus) -> some View {
        let items = store.todos.filter { $0.status == status }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(status.title)
                    .font(.system(size: 13, weight: .bold))
                Spacer()
                Text("\(items.count)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
            }

            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(item.title)
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Menu {
                            ForEach(TodoStatus.allCases) { targetStatus in
                                Button("移至：\(targetStatus.title)") {
                                    store.updateTodoStatus(item.id, status: targetStatus)
                                }
                            }
                            Divider()
                            Button("删除", role: .destructive) {
                                store.deleteTodo(item.id)
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    HStack(spacing: 6) {
                        Text(item.categoryTag)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Color(hex: "#38BDF8"))
                        Text("🍅 \(item.completedPomodoros)/\(item.estimatedPomodoros)")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.06)))
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 200, alignment: .topLeading)
        .background(studioCardSurface)
    }

    // MARK: - Section 4: Pomodoro Focus & Stats
    private var pomodoroSectionView: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Label("番茄钟周期参数配置", systemImage: "timer")
                        .font(.system(size: 14, weight: .bold))

                    Stepper("专注时长：\(store.pomodoroConfig.focusMinutes) 分钟", value: $store.pomodoroConfig.focusMinutes, in: 5...90, step: 5)
                    Stepper("短休时长：\(store.pomodoroConfig.shortBreakMinutes) 分钟", value: $store.pomodoroConfig.shortBreakMinutes, in: 1...30, step: 1)
                    Stepper("长休时长：\(store.pomodoroConfig.longBreakMinutes) 分钟", value: $store.pomodoroConfig.longBreakMinutes, in: 5...60, step: 5)
                    Stepper("长休间隔轮数：\(store.pomodoroConfig.cyclesBeforeLongBreak) 轮", value: $store.pomodoroConfig.cyclesBeforeLongBreak, in: 2...8)
                    Toggle("阶段结束后自动开启下一阶段", isOn: $store.pomodoroConfig.autoStartNextPhase)
                    Toggle("专注/休息完成时播放提示音效", isOn: $store.pomodoroConfig.playSoundOnCompletion)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(studioCardSurface)

                VStack(alignment: .leading, spacing: 10) {
                    Label("历史专注记录 (\(store.pomodoroSessions.count))", systemImage: "chart.bar.fill")
                        .font(.system(size: 14, weight: .bold))

                    ForEach(store.pomodoroSessions.prefix(5)) { rec in
                        HStack {
                            Image(systemName: "flame.fill")
                                .foregroundStyle(Color(hex: "#F97316"))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rec.linkedTodoTitle ?? "自由深度专注")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("\(rec.durationMinutes) 分钟 · \(rec.completedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                            Spacer()
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
                    }
                    Spacer(minLength: 0)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(studioCardSurface)
            }
        }
    }

    // MARK: - Section 5: Music & Lyrics
    private var musicLyricsSectionView: some View {
        VStack(alignment: .leading, spacing: 16) {
            NotchMusicLyricsTabView(store: store)
                .frame(height: 210)
                .padding(16)
                .background(studioCardSurface)

            HStack(spacing: 10) {
                Circle()
                    .fill(isAccessibilityTrusted ? Color(hex: "#10B981") : Color(hex: "#F59E0B"))
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(isAccessibilityTrusted ? "汽水音乐辅助功能精准同步已启用" : "汽水音乐实时进度对齐（需辅助功能权限）")
                        .font(.system(size: 12.5, weight: .bold))
                    Text(isAccessibilityTrusted
                         ? "保持汽水音乐窗口开启（可在后台其他窗口之后），暂停、拖动进度条与隔夜续播将自动对齐。"
                         : "授权 macOS 辅助功能后，可直接读取汽水音乐底栏真实进度，解决暂停/拖动/隔夜续播歌词错位。")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.62))
                }
                Spacer()
                Button("刷新状态") {
                    isAccessibilityTrusted = MusicNowPlayingService.isAccessibilityTrusted
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                if !isAccessibilityTrusted {
                    Button("前往授权") {
                        MusicNowPlayingService.requestAccessibilityPermission()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding(14)
            .background(studioCardSurface)
            .onAppear {
                isAccessibilityTrusted = MusicNowPlayingService.isAccessibilityTrusted
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                isAccessibilityTrusted = MusicNowPlayingService.isAccessibilityTrusted
            }

            VStack(alignment: .leading, spacing: 10) {
                Label("自定义 LRC 流光歌词导入", systemImage: "music.note.list")
                    .font(.system(size: 14, weight: .bold))
                Text("支持标准 `[mm:ss.xx]歌词` 格式，导入后将立即在顶部刘海岛与左下角歌词弹幕中实时滚动显示。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.6))

                TextEditor(text: $customLRCDraft)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(height: 110)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.45)))

                HStack {
                    Button("载入当前音景默认歌词") {
                        customLRCDraft = store.currentSoundscapePreset.defaultLyricsLRC
                    }
                    Button("应用自定义 LRC 歌词上岛") {
                        store.applyCustomLyrics(customLRCDraft)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(16)
            .background(studioCardSurface)
            .onAppear {
                if customLRCDraft.isEmpty {
                    customLRCDraft = store.currentSoundscapePreset.defaultLyricsLRC
                }
            }
        }
    }

    // MARK: - Section 6: AI Assistant Settings
    private var aiAssistantSectionView: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Label("多模型接入与自定义 API 配置", systemImage: "network")
                    .font(.system(size: 14, weight: .bold))

                Picker("当前激活大模型", selection: $store.settings.selectedAIModel) {
                    ForEach(AIModelPreset.allCases) { model in
                        Text(model.displayName).tag(model)
                    }
                }

                if store.settings.selectedAIModel == .openCodeCLI {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("OpenCode 本机代理配置（免 API Key，直接复用本机 OpenCode）", systemImage: "terminal.fill")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(Color(hex: "#22C55E"))
                            Spacer()
                            if let detected = store.detectedOpenCodePath {
                                Text("已检测到：\(detected)")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(Color(hex: "#22C55E"))
                                    .lineLimit(1)
                            } else {
                                Text("未检测到 opencode，请手动填写路径")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Color(hex: "#F59E0B"))
                            }
                        }

                        HStack(spacing: 10) {
                            TextField("opencode 路径（留空自动探测）", text: $store.settings.openCode.executablePath)
                                .textFieldStyle(.roundedBorder)
                            TextField("工作目录（留空默认用户主目录）", text: $store.settings.openCode.workingDirectory)
                                .textFieldStyle(.roundedBorder)
                        }

                        HStack(spacing: 10) {
                            Menu {
                                Button {
                                    store.settings.openCode.modelOverride = ""
                                } label: {
                                    HStack {
                                        Text("跟随 OpenCode 默认模型")
                                        if store.settings.openCode.modelOverride.isEmpty {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                                if !store.groupedOpenCodeModels.isEmpty {
                                    Divider()
                                    ForEach(store.groupedOpenCodeModels, id: \.provider) { group in
                                        Menu(group.provider) {
                                            ForEach(group.models, id: \.self) { modelId in
                                                Button {
                                                    store.settings.openCode.modelOverride = modelId
                                                } label: {
                                                    HStack {
                                                        Text(modelId)
                                                        if store.settings.openCode.modelOverride == modelId {
                                                            Image(systemName: "checkmark")
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "cpu")
                                    Text(store.settings.openCode.modelOverride.isEmpty ? "跟随 OpenCode 默认模型" : store.settings.openCode.modelOverride)
                                        .lineLimit(1)
                                }
                                .frame(minWidth: 210, alignment: .leading)
                            }
                            .onAppear {
                                if store.availableOpenCodeModels.isEmpty {
                                    Task { await store.refreshOpenCodeModels() }
                                }
                            }

                            Button {
                                Task { await store.refreshOpenCodeModels() }
                            } label: {
                                Label(
                                    store.isLoadingOpenCodeModels
                                        ? "加载中…"
                                        : "刷新模型 (\(store.availableOpenCodeModels.count))",
                                    systemImage: "arrow.clockwise"
                                )
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(store.isLoadingOpenCodeModels)

                            TextField("指定 Agent（可选）", text: $store.settings.openCode.agentName)
                                .textFieldStyle(.roundedBorder)
                        }

                        HStack(spacing: 16) {
                            Toggle("多轮对话复用同一 Session", isOn: $store.settings.openCode.persistSession)
                            Toggle("自动批准非拒绝权限 (--auto)", isOn: $store.settings.openCode.autoApprove)
                            Spacer()
                            if let sid = store.openCodeSessionId {
                                Text("Session: \(sid.prefix(12))…")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.6))
                                Button("重置会话") {
                                    store.resetOpenCodeSession()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        .font(.system(size: 12))
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(hex: "#22C55E").opacity(0.08))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color(hex: "#22C55E").opacity(0.25), lineWidth: 1)
                            )
                    )
                } else {
                    HStack(spacing: 12) {
                        if store.settings.selectedAIModel == .customOpenAI {
                            TextField("API Base URL (如 https://api.deepseek.com/v1)", text: $store.settings.customAIBaseURL)
                                .textFieldStyle(.roundedBorder)
                            TextField("模型名称 (如 deepseek-chat)", text: $store.settings.customAIModelName)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 190)
                        }
                        SecureField("API Key（安全存储于 macOS 钥匙串 Keychain）", text: $store.settings.aiAPIKey)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                Toggle("启用 Option + 1 热键随时唤起桌面 AI 悬浮胶囊", isOn: $store.settings.enableOption1FloatingCapsule)
                Toggle("启用 Option + ~ 热键一键展开/收起顶部灵动岛", isOn: $store.settings.enableOptionTildeNotchToggle)
            }
            .padding(16)
            .background(studioCardSurface)

            NotchAIChatTabView(store: store)
                .frame(height: 290)
                .padding(16)
                .background(studioCardSurface)
        }
    }

    // MARK: - Section 7: Live Island Notifications & Health Reminders
    private var notificationsSectionView: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Label("一键测试灵动岛实时通知展开动画", systemImage: "bell.badge.waveform.fill")
                    .font(.system(size: 14, weight: .bold))
                Text("点击任一场景按钮，立即观察屏幕顶部刘海岛的弹性通知展开动画与音效。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.6))

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(LiveNotificationPayload.NotificationCategory.allCases, id: \.rawValue) { cat in
                        Button {
                            store.triggerSampleNotification(category: cat)
                        } label: {
                            HStack {
                                Image(systemName: "sparkles")
                                    .foregroundStyle(Color(hex: "#38BDF8"))
                                Text("测试：\(cat.rawValue)")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
            .background(studioCardSurface)

            VStack(alignment: .leading, spacing: 12) {
                Label("自动化健康与系统提醒计划", systemImage: "heart.text.square.fill")
                    .font(.system(size: 14, weight: .bold))

                Toggle("开启定时喝水提醒 (间隔 \(store.settings.hydrationIntervalMinutes) 分钟)", isOn: $store.settings.enableHydrationReminder)
                Toggle("开启久坐起立提醒 (间隔 \(store.settings.sedentaryIntervalMinutes) 分钟)", isOn: $store.settings.enableSedentaryReminder)
                Toggle("开启入睡提醒 (每日 \(store.settings.bedtimeHour):00)", isOn: $store.settings.enableBedtimeReminder)
                Toggle("连接电源充电时触发灵动岛闪充动画", isOn: $store.settings.enableChargingAnimation)
                Toggle("调节音量 / 屏幕亮度时展示刘海动态进度条 HUD", isOn: $store.settings.enableHardwareHUD)
                Toggle("蓝牙 / AirPods 连接或断开时展示灵动岛弹窗", isOn: $store.settings.enableBluetoothPopup)
                Toggle("自动记录剪贴板历史（自动跳过密码管理器敏感内容）", isOn: $store.settings.enableClipboardHistory)
                Toggle("内存 (≥88%) / 磁盘 (<15 GB) 阈值预警与自动释放自身缓存", isOn: $store.settings.enableResourceGuardAlerts)
                Toggle("通知触发时播放清脆提示音效", isOn: $store.settings.notificationSoundEnabled)

                Divider().opacity(0.2)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("缓存与临时空间维护")
                            .font(.system(size: 12.5, weight: .bold))
                        Text("自动监听系统内存压力并定期清理 AuraNotch 过期临时归档（不删第三方软件数据）。当前内存 \(store.systemStatus.memoryUsagePercent)% · 磁盘可用 \(String(format: "%.1f GB", store.systemStatus.diskFreeGB))")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer()
                    Button("立即清理缓存与临时文件") {
                        store.performMemoryAndDiskCleanup(manual: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding(16)
            .background(studioCardSurface)
        }
    }

    // MARK: - Section 8: Shortcuts & Core Design Philosophy
    private var shortcutsAboutSectionView: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Label("系统快捷指令一键上岛", systemImage: "bolt.horizontal.circle.fill")
                    .font(.system(size: 14, weight: .bold))

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                    ForEach(store.quickActionShortcuts) { sc in
                        Button {
                            store.executeQuickAction(sc)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: sc.sfSymbol)
                                    .font(.system(size: 18))
                                    .foregroundStyle(Color(hex: sc.accentHex))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(sc.title)
                                        .font(.system(size: 12.5, weight: .bold))
                                    Text(sc.subtitle)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.white.opacity(0.55))
                                }
                                Spacer()
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
            .background(studioCardSurface)

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(
                        AuraL10n.t("软件版本、语言与自动更新", en: "Version, Language & Updates"),
                        systemImage: "arrow.triangle.2.circlepath.circle.fill"
                    )
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color(hex: "#10B981"))
                    Spacer()
                    Text("v\(store.currentAppVersionString)")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                }

                Picker(AuraL10n.t("界面语言 / Interface Language", en: "Interface Language / 界面语言"), selection: $store.settings.appLanguage) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.title).tag(lang)
                    }
                }
                .pickerStyle(.segmented)

                Toggle(
                    AuraL10n.t(
                        "启动时自动检查 GitHub Releases 新版本并在刘海提醒",
                        en: "Automatically check GitHub Releases for updates on launch"
                    ),
                    isOn: $store.settings.enableAutomaticUpdateCheck
                )

                HStack(spacing: 10) {
                    Button {
                        Task { await store.checkForUpdates(manual: true) }
                    } label: {
                        HStack(spacing: 6) {
                            if store.isCheckingForUpdates {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text(
                                store.isCheckingForUpdates
                                    ? AuraL10n.t("正在检查…", en: "Checking…")
                                    : AuraL10n.t("立即检查更新", en: "Check for Updates")
                            )
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: "#38BDF8").opacity(0.22)))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isCheckingForUpdates)

                    if let update = store.availableUpdate {
                        Button {
                            store.openUpdateDownloadPage()
                        } label: {
                            Label(
                                AuraL10n.t("发现新版本 \(update.tagName) · 前往下载", en: "Download \(update.tagName)"),
                                systemImage: "arrow.down.circle.fill"
                            )
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: "#10B981").opacity(0.35)))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button(AuraL10n.t("查看 GitHub Releases", en: "View GitHub Releases")) {
                            store.openUpdateDownloadPage()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                    }

                    Spacer()
                }

                if let status = store.updateCheckStatusMessage {
                    Text(status)
                        .font(.system(size: 11.5))
                        .foregroundStyle(store.availableUpdate != nil ? Color(hex: "#10B981") : .white.opacity(0.65))
                }
            }
            .padding(16)
            .background(studioCardSurface)

            VStack(alignment: .leading, spacing: 10) {
                Label("AuraNotch 核心设计理念与体验重构亮点", systemImage: "sparkles")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color(hex: "#38BDF8"))

                VStack(alignment: .leading, spacing: 8) {
                    Text("1. 零焦点打断 (Non-Activating Notch Panel)：鼠标滑过刘海展开动画时绝不抢占当前全屏或前台软件的焦点，仅在点击文本框输入时智能激活。")
                    Text("2. 120Hz 瞬时回缩引擎：消除传统窗口频繁 Resize 引起的回缩卡顿与数秒延迟，支持 80ms~450ms 自由阻尼调节与一键固定 (Pin)。")
                    Text("3. 自适应弹性方舱与高对比速记：开启任意数量小组件均自动撑满剩余空间；临时速记配备高对比彩色描边输入框，彻底告别盲打。")
                    Text("4. 带明确日期数字的热力打卡日历：每一个打卡色块均清晰标注日期数字与专注时长，兼顾视觉美感与实用可读性。")
                    Text("5. 多屏菜单栏自适应对齐：自动识别内置刘海屏 (safeAreaInsets) 与外接显示器菜单栏高度，杜绝副屏控件刺穿菜单栏。")
                }
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.82))
            }
            .padding(16)
            .background(studioCardSurface)
        }
    }

    private var studioCardSurface: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color.white.opacity(0.055))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.8)
            )
    }
}
