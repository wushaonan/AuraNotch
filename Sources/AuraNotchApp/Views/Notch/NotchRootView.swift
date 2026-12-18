import SwiftUI
import AppKit
import UniformTypeIdentifiers
import AuraNotchCore

public struct NotchRootView: View {
    @ObservedObject public var store: AuraNotchStore
    public let geometry: ScreenNotchGeometry
    public let onOpenStudioWindow: () -> Void

    @State private var collapseWorkItem: DispatchWorkItem? = nil
    @State private var cordPullOffset: CGFloat = 0

    public init(
        store: AuraNotchStore,
        geometry: ScreenNotchGeometry,
        onOpenStudioWindow: @escaping () -> Void
    ) {
        self.store = store
        self.geometry = geometry
        self.onOpenStudioWindow = onOpenStudioWindow
    }

    private var hasLiveOverlay: Bool {
        store.activeLiveNotification != nil || store.activeLiveTask != nil
    }

    private var effectiveWidth: CGFloat {
        if store.isExpanded {
            return CGFloat(geometry.expandedWidth)
        }
        if hasLiveOverlay {
            return CGFloat(min(geometry.expandedWidth, max(geometry.compactWidth + 140, 460)))
        }
        return CGFloat(geometry.compactWidth)
    }

    private var effectiveHeight: CGFloat {
        if store.isExpanded {
            return CGFloat(geometry.expandedHeight)
        }
        if hasLiveOverlay {
            return CGFloat(max(geometry.compactHeight + 52, 84))
        }
        return CGFloat(geometry.compactHeight)
    }

    public var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                // Background & Shape
                notchBackgroundShape
                    .frame(width: effectiveWidth, height: effectiveHeight)

                // Content Layer
                VStack(spacing: 0) {
                    if store.isExpanded {
                        // Row 1: Top Notch Wing Row (always use menuBarHeight, never compactHeight+lyricsStrip, to preserve stage height)
                        expandedTopNotchWingBar
                            .frame(height: max(32, CGFloat(geometry.menuBarHeight)))
                            .padding(.horizontal, 16)

                        // Row 2: Full-width Navigation Tab Dock (Positioned completely BELOW the physical camera housing so zero buttons are occluded)
                        expandedTabNavigationBar
                            .padding(.horizontal, 14)
                            .padding(.top, 2)
                            .padding(.bottom, 4)

                        if let liveTask = store.activeLiveTask {
                            liveTaskActivityStrip(liveTask)
                                .padding(.horizontal, 16)
                                .padding(.bottom, 6)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        } else if let liveAlert = store.activeLiveNotification {
                            liveNotificationStrip(liveAlert)
                                .padding(.horizontal, 16)
                                .padding(.bottom, 6)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }

                        expandedTabStage
                            .padding(.horizontal, 16)
                            .padding(.bottom, 14)
                            .padding(.top, 4)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let liveTask = store.activeLiveTask {
                        VStack(spacing: 4) {
                            NotchCompactBarView(store: store, geometry: geometry, allowBottomLyricsStrip: false)
                                .frame(height: CGFloat(geometry.menuBarHeight))
                            liveTaskActivityStrip(liveTask)
                                .padding(.horizontal, 14)
                                .padding(.bottom, 8)
                        }
                    } else if let liveAlert = store.activeLiveNotification {
                        VStack(spacing: 4) {
                            NotchCompactBarView(store: store, geometry: geometry, allowBottomLyricsStrip: false)
                                .frame(height: CGFloat(geometry.menuBarHeight))
                            liveNotificationStrip(liveAlert)
                                .padding(.horizontal, 14)
                                .padding(.bottom, 8)
                        }
                    } else {
                        NotchCompactBarView(store: store, geometry: geometry)
                            .frame(width: CGFloat(geometry.compactWidth), height: CGFloat(geometry.compactHeight))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                                    store.expandIsland()
                                }
                            }
                    }
                }
                .frame(width: effectiveWidth, height: effectiveHeight, alignment: .top)
                .clipShape(currentClipShape)
            }
            .onHover { hovering in
                handleHoverChange(hovering)
            }
            .onDrop(of: [.fileURL], isTargeted: Binding(
                get: { false },
                set: { targeted in
                    if targeted && !store.isExpanded {
                        store.activeNotchTab = .shelfTools
                        store.expandIsland()
                    }
                }
            )) { providers in
                for provider in providers {
                    provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                        var resolvedURL: URL?
                        if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                            resolvedURL = url
                        } else if let url = item as? URL {
                            resolvedURL = url
                        }
                        if let validURL = resolvedURL {
                            Task { @MainActor in
                                store.activeNotchTab = .shelfTools
                                store.expandIsland()
                                store.addFilesToShelf(urls: [validURL])
                            }
                        }
                    }
                }
                return true
            }

            // Optional Pull-Cord Pendulum Animation ("新增吊绳动画设置")
            if store.settings.showPullCordAnimation {
                pullCordHandle
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .animation(.spring(response: 0.30, dampingFraction: 0.83), value: store.isExpanded)
        .animation(.spring(response: 0.30, dampingFraction: 0.83), value: store.activeLiveNotification)
        .animation(.spring(response: 0.30, dampingFraction: 0.83), value: store.activeLiveTask)
        .animation(.easeInOut(duration: 0.18), value: store.activeNotchTab)
        .onChange(of: store.activeNotchTab) { _, newTab in
            if newTab != .shelfTools && store.isCameraMirrorActive {
                store.isCameraMirrorActive = false
            }
        }
        .onDisappear {
            collapseWorkItem?.cancel()
            collapseWorkItem = nil
        }
    }

    // MARK: - Row 1: Top Notch Wing Bar (Strictly avoids the center physical camera housing)
    private var expandedTopNotchWingBar: some View {
        HStack(spacing: 0) {
            // Left of Physical Camera Notch: Brand & Live Status Indicators
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(Color(hex: "#38BDF8"))
                    Text("AuraNotch")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                }

                // Live Pomodoro Pill
                Button {
                    store.activeNotchTab = .todoPomodoro
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: store.isPomodoroRunning ? "flame.fill" : "timer")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color(hex: "#F97316"))
                        Text(store.formattedPomodoroTime)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)

                // Live Weather Pill
                HStack(spacing: 3) {
                    Image(systemName: store.weather.sfSymbol)
                        .font(.system(size: 10))
                        .foregroundStyle(Color(hex: "#F59E0B"))
                    Text("\(Int(store.weather.temperatureCelsius))°C")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Center Hardware Camera Safe Cutout (Never place buttons here!)
            Color.clear
                .frame(width: geometry.hasPhysicalNotch ? CGFloat(geometry.hardwareNotchWidth + 12) : 16)

            // Right of Physical Camera Notch: Utility Controls
            HStack(spacing: 6) {
                if store.settings.notchPetStyle != .none {
                    NotchMotionPetIcon(motion: store.motion, petStyle: store.settings.notchPetStyle)
                }

                Button {
                    store.activeNotchTab = .shelfTools
                    store.isCameraMirrorActive.toggle()
                } label: {
                    Image(systemName: store.isCameraMirrorActive ? "camera.fill" : "camera.aperture")
                        .font(.system(size: 11.5))
                        .foregroundStyle(store.isCameraMirrorActive ? Color(hex: "#EC4899") : .white.opacity(0.78))
                        .padding(5)
                        .background(Circle().fill(Color.white.opacity(0.09)))
                }
                .buttonStyle(.plain)
                .help("前置摄像头美妆镜")

                if store.settings.showPinButtonInNotch {
                    Button {
                        store.togglePinExpanded()
                    } label: {
                        Image(systemName: store.isPinnedExpanded ? "pin.fill" : "pin")
                            .font(.system(size: 11))
                            .foregroundStyle(store.isPinnedExpanded ? Color(hex: "#F59E0B") : .white.opacity(0.78))
                            .padding(5)
                            .background(Circle().fill(store.isPinnedExpanded ? Color(hex: "#F59E0B").opacity(0.24) : Color.white.opacity(0.09)))
                    }
                    .buttonStyle(.plain)
                    .help(store.isPinnedExpanded ? "已锁定展开态（点击解除）" : "锁定灵动岛展开状态")
                }

                Button {
                    onOpenStudioWindow()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.82))
                        .padding(5)
                        .background(Circle().fill(Color.white.opacity(0.09)))
                }
                .buttonStyle(.plain)
                .help("打开 AuraNotch · 流光岛主控制台")

                Button {
                    store.isPinnedExpanded = false
                    store.collapseIslandIfNotPinned()
                } label: {
                    Image(systemName: "chevron.compact.up")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(5)
                        .background(Circle().fill(Color.white.opacity(0.09)))
                }
                .buttonStyle(.plain)
                .help("立即收起灵动岛")
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    // MARK: - Row 2: Unobstructed Full-Width Tab Navigation Bar (Below Physical Notch)
    private var expandedTabNavigationBar: some View {
        HStack(spacing: 6) {
            ForEach(NotchTab.allCases) { tab in
                Button {
                    store.activeNotchTab = tab
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: tab.sfSymbol)
                            .font(.system(size: 10.5, weight: .bold))
                        Text(tab.title)
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(store.activeNotchTab == tab ? .white : .white.opacity(0.68))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5.5)
                    .background(
                        Capsule()
                            .fill(
                                store.activeNotchTab == tab
                                ? LinearGradient(
                                    colors: [Color(hex: "#38BDF8").opacity(0.50), Color(hex: "#6366F1").opacity(0.50)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                : LinearGradient(colors: [Color.white.opacity(0.06)], startPoint: .top, endPoint: .bottom)
                            )
                    )
                }
                .buttonStyle(.plain)
                .help("切换到「\(tab.title)」")
            }
        }
        .padding(3)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.04))
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
                )
        )
    }

    // MARK: - Expanded Tab Content Stage (With Horizontal Drag Gesture Switching)
    private var expandedTabStage: some View {
        Group {
            switch store.activeNotchTab {
            case .cockpit:
                NotchCockpitTabView(store: store)
            case .todoPomodoro:
                NotchTodoPomodoroTabView(store: store)
            case .music:
                NotchMusicLyricsTabView(store: store)
            case .shelfTools:
                NotchFileShelfToolsTabView(store: store)
            case .launchpad:
                NotchLaunchpadTabView(store: store)
            case .aiChat:
                NotchAIChatTabView(store: store)
            }
        }
        .gesture(
            DragGesture(minimumDistance: 36)
                .onEnded { value in
                    // Require clearly horizontal swipe so vertical scroll / slider drags do not accidentally switch tabs
                    guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                    if value.translation.width < -55 {
                        store.selectNextNotchTab()
                    } else if value.translation.width > 55 {
                        store.selectPreviousNotchTab()
                    }
                }
        )
    }

    // MARK: - Live Activity Progress Strip (`auranotch://progress`)
    private func liveTaskActivityStrip(_ task: LiveTaskActivity) -> some View {
        let accent = Color(hex: task.accentHex)
        return HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(accent.opacity(0.24))
                    .frame(width: 28, height: 28)
                Image(systemName: task.sfSymbol)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(accent)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(task.title)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if !task.subtitle.isEmpty {
                        Text(task.subtitle)
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(task.progress.map { "\(Int(($0 * 100).rounded()))%" } ?? (task.state == .running ? "LIVE" : task.state.rawValue.uppercased()))
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.12))
                        let ratio = task.progress ?? (task.state == .running ? 0.62 : 1.0)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [accent, accent.opacity(0.65)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(12, geo.size.width * CGFloat(ratio)))
                            .animation(.easeInOut(duration: 0.25), value: ratio)
                    }
                }
                .frame(height: 4)
            }

            Button {
                store.dismissLiveTask()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(accent.opacity(0.16))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(accent.opacity(0.48), lineWidth: 1)
                )
        )
    }

    // MARK: - Live Notification Banner Strip
    private func liveNotificationStrip(_ alert: LiveNotificationPayload) -> some View {
        let accent = Color(hex: alert.accentHex)
        return HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(accent.opacity(0.24))
                    .frame(width: 28, height: 28)
                Image(systemName: alert.sfSymbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(accent)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(alert.title)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(alert.subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
            }

            Spacer()

            Button {
                store.dismissLiveNotification()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(accent.opacity(0.16))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(accent.opacity(0.45), lineWidth: 1)
                )
        )
    }

    // MARK: - Pull-Cord Handle ("新增吊绳动画设置")
    private var pullCordHandle: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.45), Color(hex: "#38BDF8").opacity(0.8)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 1.5, height: max(8, 12 + cordPullOffset))

            Circle()
                .fill(Color(hex: "#38BDF8"))
                .frame(width: 7, height: 7)
                .shadow(color: Color(hex: "#38BDF8").opacity(0.8), radius: 4)
        }
        .contentShape(Rectangle().inset(by: -8))
        .onTapGesture {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.65)) {
                cordPullOffset = 10
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.65)) {
                    cordPullOffset = 0
                }
            }
            if store.isExpanded {
                store.isPinnedExpanded = false
                store.collapseIslandIfNotPinned()
            } else {
                store.expandIsland()
            }
        }
        .help("灵动吊绳：点击拉动快速展开/收起刘海岛")
    }

    // MARK: - Shape & Background
    private var currentClipShape: AnyShape {
        switch store.settings.morphology {
        case .classicNotch:
            return AnyShape(
                MacBookNotchShape(
                    topEarRadius: store.isExpanded ? 14 : 10,
                    bottomCornerRadius: store.isExpanded ? 24 : 14
                )
            )
        case .floatingCapsule:
            return AnyShape(
                RoundedRectangle(cornerRadius: store.isExpanded ? 24 : 18, style: .continuous)
            )
        case .minimalStrip:
            return AnyShape(
                RoundedRectangle(cornerRadius: store.isExpanded ? 20 : 10, style: .continuous)
            )
        }
    }

    private var notchBackgroundShape: some View {
        NotchSurfaceBackground(
            morphology: store.settings.morphology,
            materialStyle: store.settings.materialStyle,
            isExpanded: store.isExpanded
        )
        .clipShape(currentClipShape)
        .overlay(
            currentClipShape
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.clear,
                            Color.white.opacity(store.isExpanded ? 0.16 : 0.0),
                            Color(hex: "#38BDF8").opacity(store.isExpanded && store.settings.materialStyle == .auroraGlow ? 0.45 : 0.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: store.isExpanded ? 0.9 : 0.0
                )
        )
        .shadow(color: Color.black.opacity(store.isExpanded ? 0.52 : 0.18), radius: store.isExpanded ? 20 : 4, x: 0, y: store.isExpanded ? 6 : 2)
    }

    // MARK: - Responsive Hover Expand & Fast Debounced Collapse
    private func handleHoverChange(_ hovering: Bool) {
        collapseWorkItem?.cancel()
        if hovering {
            if store.settings.expandOnHover && !store.isExpanded {
                store.expandIsland()
            }
        } else {
            guard !store.isPinnedExpanded else { return }
            let delaySeconds = Double(max(60, min(600, store.settings.collapseDebounceMs))) / 1000.0
            scheduleCollapseCheck(after: delaySeconds)
        }
    }

    private func scheduleCollapseCheck(after delaySeconds: Double) {
        collapseWorkItem?.cancel()
        let work = DispatchWorkItem {
            Task { @MainActor in
                guard !store.isPinnedExpanded, store.isExpanded else { return }
                // Wait while a modal sheet, file panel, or popup NSMenu is presented, then re-check instead of getting stuck
                let hasPopupOrSheet = NSApp.windows.contains { win in
                    guard win.isVisible else { return false }
                    if win.isSheet { return true }
                    let className = NSStringFromClass(type(of: win))
                    return className.contains("NSMenuWindow") || className.contains("NSPopupMenuWindow")
                }
                if NSApp.modalWindow != nil || hasPopupOrSheet {
                    scheduleCollapseCheck(after: 0.35)
                    return
                }
                // If cursor moved back over the visible Notch panel while menu was open, keep it expanded
                if let notchWin = NSApp.windows.first(where: { $0 is NotchIslandPanel && $0.isVisible }),
                   notchWin.frame.contains(NSEvent.mouseLocation) {
                    return
                }
                store.collapseIslandIfNotPinned()
            }
        }
        collapseWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delaySeconds, execute: work)
    }
}

private struct NotchMotionPetIcon: View {
    @ObservedObject var motion: NotchMotionState
    let petStyle: NotchPetStyle

    var body: some View {
        Text(petStyle.emojiAvatar)
            .font(.system(size: 13))
            .scaleEffect(x: motion.petMovingRight ? 1 : -1, y: 1)
            .help("灵动岛陪伴宠物：\(petStyle.title)")
    }
}
