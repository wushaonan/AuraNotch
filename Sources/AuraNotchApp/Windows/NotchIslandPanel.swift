import AppKit
import SwiftUI
import Combine
import AuraNotchCore

@MainActor
public final class NotchIslandPanel: NSPanel {
    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    public init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 2)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
        self.isMovableByWindowBackground = false
        self.acceptsMouseMovedEvents = true
        self.becomesKeyOnlyIfNeeded = true
        self.appearance = NSAppearance(named: .darkAqua)
    }
}

@MainActor
public final class NotchPassThroughHostingView<Content: View>: NSHostingView<Content> {
    public var visibleContentSize: CGSize = CGSize(width: 360, height: 32)
    public var showPullCord: Bool = true

    public override func hitTest(_ point: NSPoint) -> NSView? {
        // AppKit passes `point` in the superview's coordinate space (NSThemeFrame, non-flipped).
        // Convert into our own bounds before checking flipped Y so top buttons work and bottom shadow passes through.
        let local = convert(point, from: superview)
        let distFromTop = isFlipped ? local.y : (bounds.height - local.y)
        let distFromMidX = abs(local.x - bounds.midX)

        // Only intercept events inside the visible island shape (pass transparent shadow margins through to underlying apps)
        if distFromMidX <= (visibleContentSize.width / 2.0) + 2 && distFromTop >= -2 && distFromTop <= visibleContentSize.height + 2 {
            return super.hitTest(point)
        }
        if showPullCord && distFromMidX <= 18 && distFromTop >= -2 && distFromTop <= visibleContentSize.height + 28 {
            return super.hitTest(point)
        }
        return nil
    }
}

@MainActor
public final class NotchWindowController {
    private struct PanelPlacementState: Equatable {
        let isExpanded: Bool
        let hasAlert: Bool
        let selectedScreenIndex: Int
        let compactWidthOffset: Double
        let compactHeightOffset: Double
        let widthOffset: Double
        let heightOffset: Double
        let showSongTitleInCompact: Bool
        let showLyricsInCompact: Bool
        let rightWingMode: CompactRightWingMode
        let showPullCordAnimation: Bool
        let hideInFullscreenApps: Bool
        let nonActivatingHoverMode: Bool
    }

    private let store: AuraNotchStore
    private let onOpenStudio: () -> Void
    private var panel: NotchIslandPanel?
    private var hostingView: NotchPassThroughHostingView<NotchRootView>?
    private var lastAppliedGeometry: ScreenNotchGeometry?
    private var lastWasExpandedOrAlert: Bool = false
    private var cancellables = Set<AnyCancellable>()
    nonisolated(unsafe) private var collapseResizeWorkItem: DispatchWorkItem?

    public init(store: AuraNotchStore, onOpenStudio: @escaping () -> Void) {
        self.store = store
        self.onOpenStudio = onOpenStudio
        setupPanel()
        bindStoreChanges()
    }

    deinit {
        collapseResizeWorkItem?.cancel()
    }

    public func targetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return NSScreen.main }
        let idx = min(max(0, store.settings.selectedScreenIndex), screens.count - 1)
        return screens[idx]
    }

    public func currentScreenGeometry() -> ScreenNotchGeometry {
        let screen = targetScreen()
        let frame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1512, height: 982)
        let safeTop = Double(screen?.safeAreaInsets.top ?? 0)
        let leftAux = screen?.auxiliaryTopLeftArea.map { Double($0.width) }
        let rightAux = screen?.auxiliaryTopRightArea.map { Double($0.width) }
        let statusThickness = Double(NSStatusBar.system.thickness)
        let hideSong = !store.settings.showSongTitleInCompact && !store.settings.showLyricsInCompact
        let showCenteredLyrics = store.settings.rightWingMode == .lyricsTicker && !hideSong

        return ScreenNotchGeometry(
            screenWidth: Double(frame.width),
            screenHeight: Double(frame.height),
            safeAreaTop: safeTop,
            leftAuxiliaryWidth: leftAux,
            rightAuxiliaryWidth: rightAux,
            systemStatusBarThickness: statusThickness,
            compactWidthOffset: store.settings.compactWidthOffset,
            compactHeightOffset: store.settings.compactHeightOffset,
            userWidthOffset: store.settings.widthOffset,
            userHeightOffset: store.settings.heightOffset,
            hideSongTextInCompact: hideSong,
            showCenteredLyricsStrip: showCenteredLyrics
        )
    }

    private func setupPanel() {
        let geom = currentScreenGeometry()
        let hasLiveOverlay = store.activeLiveNotification != nil || store.activeLiveTask != nil
        let initialRect = panelFrame(for: geom, expanded: store.isExpanded, hasAlert: hasLiveOverlay)
        let notchPanel = NotchIslandPanel(contentRect: initialRect)
        applyPanelBehaviorSettings(to: notchPanel)

        let rootView = NotchRootView(
            store: store,
            geometry: geom,
            onOpenStudioWindow: onOpenStudio
        )
        let host = NotchPassThroughHostingView(rootView: rootView)
        host.frame = NSRect(origin: .zero, size: initialRect.size)
        host.visibleContentSize = visibleIslandSize(for: geom, expanded: store.isExpanded, hasAlert: hasLiveOverlay)
        host.showPullCord = store.settings.showPullCordAnimation
        notchPanel.contentView = host
        notchPanel.orderFrontRegardless()

        self.panel = notchPanel
        self.hostingView = host
        self.lastAppliedGeometry = geom
        self.lastWasExpandedOrAlert = store.isExpanded || hasLiveOverlay
    }

    private func applyPanelBehaviorSettings(to panel: NotchIslandPanel) {
        panel.becomesKeyOnlyIfNeeded = store.settings.nonActivatingHoverMode
        if store.settings.hideInFullscreenApps {
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        } else {
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        }
    }

    private func bindStoreChanges() {
        Publishers.CombineLatest4(
            store.$isExpanded,
            store.$activeLiveNotification,
            store.$activeLiveTask,
            store.$settings
        )
        .map { isExpanded, liveAlert, liveTask, settings in
            PanelPlacementState(
                isExpanded: isExpanded,
                hasAlert: liveAlert != nil || liveTask != nil,
                selectedScreenIndex: settings.selectedScreenIndex,
                compactWidthOffset: settings.compactWidthOffset,
                compactHeightOffset: settings.compactHeightOffset,
                widthOffset: settings.widthOffset,
                heightOffset: settings.heightOffset,
                showSongTitleInCompact: settings.showSongTitleInCompact,
                showLyricsInCompact: settings.showLyricsInCompact,
                rightWingMode: settings.rightWingMode,
                showPullCordAnimation: settings.showPullCordAnimation,
                hideInFullscreenApps: settings.hideInFullscreenApps,
                nonActivatingHoverMode: settings.nonActivatingHoverMode
            )
        }
        .removeDuplicates()
        .receive(on: RunLoop.main)
        .sink { [weak self] state in
            self?.updatePanelPlacement(isExpanded: state.isExpanded, hasAlert: state.hasAlert)
        }
        .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let hasOverlay = self.store.activeLiveNotification != nil || self.store.activeLiveTask != nil
                self.updatePanelPlacement(isExpanded: self.store.isExpanded, hasAlert: hasOverlay)
            }
            .store(in: &cancellables)
    }

    private func updatePanelPlacement(isExpanded: Bool, hasAlert: Bool) {
        guard let panel = panel, let hostingView = hostingView else { return }
        collapseResizeWorkItem?.cancel()
        applyPanelBehaviorSettings(to: panel)

        let geom = currentScreenGeometry()
        let isExpandedOrAlert = isExpanded || hasAlert
        let wasExpandedOrAlert = lastWasExpandedOrAlert
        lastWasExpandedOrAlert = isExpandedOrAlert

        hostingView.visibleContentSize = visibleIslandSize(for: geom, expanded: isExpanded, hasAlert: hasAlert)
        hostingView.showPullCord = store.settings.showPullCordAnimation
        if lastAppliedGeometry != geom {
            lastAppliedGeometry = geom
            hostingView.rootView = NotchRootView(
                store: store,
                geometry: geom,
                onOpenStudioWindow: onOpenStudio
            )
        }

        if isExpandedOrAlert {
            // Immediately expand panel bounding box so SwiftUI spring animation has full room
            let expandedRect = panelFrame(for: geom, expanded: isExpanded, hasAlert: hasAlert)
            if panel.frame != expandedRect {
                panel.setFrame(expandedRect, display: true)
            }
        } else if !wasExpandedOrAlert {
            // Already collapsed (e.g. user dragging size slider in Studio): update panel frame immediately
            let compactRect = panelFrame(for: geom, expanded: false, hasAlert: false)
            if panel.frame != compactRect {
                panel.setFrame(compactRect, display: true)
            }
        } else {
            // Wait until SwiftUI spring collapse finishes (0.28s) before shrinking NSPanel hitbox
            let work = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    guard let self, let panel = self.panel, !self.store.isExpanded, self.store.activeLiveNotification == nil, self.store.activeLiveTask == nil else { return }
                    let compactGeom = self.currentScreenGeometry()
                    let compactRect = self.panelFrame(for: compactGeom, expanded: false, hasAlert: false)
                    self.hostingView?.visibleContentSize = self.visibleIslandSize(for: compactGeom, expanded: false, hasAlert: false)
                    panel.setFrame(compactRect, display: true)
                }
            }
            collapseResizeWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: work)
        }
    }

    private func visibleIslandSize(for geom: ScreenNotchGeometry, expanded: Bool, hasAlert: Bool) -> CGSize {
        if expanded {
            return CGSize(width: geom.expandedWidth, height: geom.expandedHeight)
        }
        if hasAlert {
            let w = min(geom.expandedWidth, max(geom.compactWidth + 140, 460))
            let h = max(geom.compactHeight + 52, 84)
            return CGSize(width: w, height: h)
        }
        return CGSize(width: geom.compactWidth, height: geom.compactHeight)
    }

    private func panelFrame(for geom: ScreenNotchGeometry, expanded: Bool, hasAlert: Bool) -> NSRect {
        let screenFrame = targetScreen()?.frame ?? NSRect(x: 0, y: 0, width: 1512, height: 982)
        let cordExtra: Double = store.settings.showPullCordAnimation ? 28.0 : 8.0

        let targetWidth: Double
        let targetHeight: Double

        if expanded {
            targetWidth = geom.expandedWidth + 40
            targetHeight = geom.expandedHeight + cordExtra + 24
        } else if hasAlert {
            targetWidth = min(geom.expandedWidth, max(geom.compactWidth + 160, 480)) + 24
            targetHeight = max(geom.compactHeight + 56, 92) + cordExtra
        } else {
            targetWidth = geom.compactWidth + 16
            targetHeight = geom.compactHeight + cordExtra
        }

        let originX = Double(screenFrame.origin.x) + (Double(screenFrame.width) - targetWidth) / 2.0
        let originY = Double(screenFrame.maxY) - targetHeight

        return NSRect(x: originX, y: originY, width: targetWidth, height: targetHeight)
    }
}
