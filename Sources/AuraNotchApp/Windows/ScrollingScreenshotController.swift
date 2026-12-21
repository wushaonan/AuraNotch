import AppKit
import SwiftUI
import CoreGraphics
@preconcurrency import ScreenCaptureKit
import ApplicationServices
import UniformTypeIdentifiers
import AuraNotchCore

@MainActor
final class ScrollingCaptureHUDModel: ObservableObject {
    @Published var frameCount: Int = 1
    @Published var pixelWidth: Int = 0
    @Published var totalPixelHeight: Int = 0
    @Published var isAutoScrolling: Bool = false
    @Published var statusHint: String? = nil
    @Published var isWarningHint: Bool = false
    @Published var stitchFlashCounter: Int = 0
}

@MainActor
public final class ScrollingScreenshotController {
    private unowned let store: AuraNotchStore
    private let stitcher = ScrollingScreenshotStitcher()
    private let hudModel = ScrollingCaptureHUDModel()

    private var isActive: Bool = false
    private var crosshairPushed: Bool = false

    // Selection phase
    private var selectionWindows: [SelectionOverlayWindow] = []
    private var previousFrontmostApp: NSRunningApplication?

    private final class CaptureSessionBox: @unchecked Sendable {
        let filter: SCContentFilter
        let config: SCStreamConfiguration
        init(filter: SCContentFilter, config: SCStreamConfiguration) {
            self.filter = filter
            self.config = config
        }
    }

    // Capture phase
    private var borderWindow: BorderOverlayWindow?
    private var hudPanel: NSPanel?
    private var captureRectAppKit: CGRect = .zero
    private var captureScreen: NSScreen?
    private var captureSession: CaptureSessionBox?
    private var captureTimer: Timer?
    private var autoScrollTimer: Timer?
    private var isCaptureInFlight: Bool = false
    private var consecutiveUnchangedInAutoScroll: Int = 0
    private var isFinishing: Bool = false

    // Event monitors
    private var localKeyMonitor: Any?
    private var globalKeyMonitor: Any?

    public init(store: AuraNotchStore) {
        self.store = store
    }

    public func start() {
        if isActive {
            cancel()
            return
        }

        // Check macOS Screen Recording permission cleanly before presenting overlay
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
            store.triggerLiveNotification(
                LiveNotificationPayload(
                    category: .systemStatus,
                    title: AuraL10n.t("需要「屏幕录制」权限", en: "Screen Recording Permission Required"),
                    subtitle: AuraL10n.t(
                        "请在「系统设置 → 隐私与安全性 → 屏幕录制」中允许 AuraNotch 后重试",
                        en: "Enable AuraNotch in System Settings → Privacy & Security → Screen Recording"
                    ),
                    sfSymbol: "rectangle.dashed.badge.record",
                    accentHex: "#F59E0B"
                )
            )
            return
        }

        isActive = true
        isFinishing = false
        stitcher.reset()

        // Allow Notch collapse animation to settle so the notch isn't in the way
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
            guard let self, self.isActive else { return }
            self.presentSelectionOverlays()
        }
    }

    public func cancel() {
        teardown()
    }

    // MARK: - Phase 1: Fullscreen Region Selection

    private func presentSelectionOverlays() {
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousFrontmostApp = front
        }
        NSCursor.crosshair.push()
        crosshairPushed = true

        NSApp.activate(ignoringOtherApps: true)

        for screen in NSScreen.screens {
            let win = SelectionOverlayWindow(
                screen: screen,
                onComplete: { [weak self] globalRect, targetScreen in
                    self?.beginCaptureSession(rect: globalRect, on: targetScreen)
                },
                onCancel: { [weak self] in
                    self?.cancel()
                }
            )
            win.orderFrontRegardless()
            if screen == NSScreen.main || selectionWindows.isEmpty {
                win.makeKeyAndOrderFront(nil)
            }
            selectionWindows.append(win)
        }

        installKeyMonitors(allowReturnToFinish: false)
    }

    private func dismissSelectionOverlays() {
        for win in selectionWindows {
            win.orderOut(nil)
            win.close()
        }
        selectionWindows.removeAll()
        if crosshairPushed {
            NSCursor.pop()
            crosshairPushed = false
        }
    }

    // MARK: - Phase 2: Live Scrolling Capture & Stitching

    private func beginCaptureSession(rect: CGRect, on screen: NSScreen) {
        dismissSelectionOverlays()
        removeKeyMonitors()

        // Clamp selection inside the chosen screen
        let clamped = rect.intersection(screen.frame).integral
        guard clamped.width >= 80, clamped.height >= 100 else {
            teardown()
            return
        }

        captureRectAppKit = clamped
        captureScreen = screen

        hudModel.frameCount = 1
        hudModel.pixelWidth = Int(clamped.width * screen.backingScaleFactor)
        hudModel.totalPixelHeight = Int(clamped.height * screen.backingScaleFactor)
        hudModel.isAutoScrolling = false
        hudModel.statusHint = AuraL10n.t("请在框内向下滚动，或点「自动滚动」", en: "Scroll inside frame or click Auto-Scroll")
        hudModel.isWarningHint = false

        // 1. Click-through visual border outside the capture rect
        let borderWin = BorderOverlayWindow(captureRect: clamped)
        borderWin.orderFrontRegardless()
        self.borderWindow = borderWin

        // 2. Compact floating Control HUD
        let hud = makeControlHUDPanel(near: clamped, on: screen)
        hud.orderFrontRegardless()
        self.hudPanel = hud

        // Return focus to the app being captured so trackpad, mouse wheel & keyboard scrolling target it immediately
        previousFrontmostApp?.activate()

        installKeyMonitors(allowReturnToFinish: true)

        // 3. Resolve ScreenCaptureKit display & filter excluding our own border + HUD windows
        let borderNum = CGWindowID(borderWin.windowNumber)
        let hudNum = CGWindowID(hud.windowNumber)
        let targetDisplayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? CGMainDisplayID()
        let scale = screen.backingScaleFactor
        let localSourceRect = CGRect(
            x: clamped.minX - screen.frame.minX,
            y: screen.frame.maxY - clamped.maxY,
            width: clamped.width,
            height: clamped.height
        )

        Task { [weak self] in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let self, self.isActive else { return }

                guard let scDisplay = content.displays.first(where: { $0.displayID == targetDisplayID }) ?? content.displays.first else {
                    self.failCapture(message: AuraL10n.t("未找到目标显示器", en: "Display not found"))
                    return
                }

                let excluded = content.windows.filter { win in
                    win.windowID == borderNum || win.windowID == hudNum
                }
                let filter = SCContentFilter(display: scDisplay, excludingWindows: excluded)

                let cfg = SCStreamConfiguration()
                cfg.sourceRect = localSourceRect
                cfg.width = max(32, Int((localSourceRect.width * scale).rounded()))
                cfg.height = max(48, Int((localSourceRect.height * scale).rounded()))
                cfg.scalesToFit = false
                cfg.showsCursor = false
                cfg.capturesAudio = false

                self.captureSession = CaptureSessionBox(filter: filter, config: cfg)

                // Capture initial Frame 0 immediately, then start periodic stitch polling
                await self.captureAndStitchOnce()
                self.startCapturePolling()
            } catch {
                guard let self, self.isActive else { return }
                self.failCapture(message: AuraL10n.t("屏幕捕获初始化失败，请确认屏幕录制权限", en: "Screen capture initialization failed"))
            }
        }
    }

    private func startCapturePolling() {
        captureTimer?.invalidate()
        let timer = Timer(timeInterval: 0.16, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.captureAndStitchOnce()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        captureTimer = timer
    }

    private func captureAndStitchOnce() async {
        guard isActive, !isFinishing, !isCaptureInFlight,
              let session = captureSession else {
            return
        }
        isCaptureInFlight = true
        defer { isCaptureInFlight = false }

        do {
            let cgImage = try await SCScreenshotManager.captureImage(contentFilter: session.filter, configuration: session.config)
            guard isActive, !isFinishing else { return }

            let stitcherRef = self.stitcher
            let result = await Task.detached(priority: .userInitiated) {
                stitcherRef.append(frame: cgImage)
            }.value

            guard isActive, !isFinishing else { return }

            switch result {
            case .initialized(let w, let h):
                hudModel.frameCount = 1
                hudModel.pixelWidth = w
                hudModel.totalPixelHeight = h

            case .stitched(_, let count, let totalH):
                consecutiveUnchangedInAutoScroll = 0
                hudModel.frameCount = count
                hudModel.totalPixelHeight = totalH
                hudModel.isWarningHint = false
                hudModel.statusHint = hudModel.isAutoScrolling
                    ? AuraL10n.t("正在自动滚动并拼接…", en: "Auto-scrolling & stitching…")
                    : nil
                hudModel.stitchFlashCounter += 1
                borderWindow?.setBorderState(.stitched)

            case .unchanged:
                if hudModel.isAutoScrolling {
                    consecutiveUnchangedInAutoScroll += 1
                    if consecutiveUnchangedInAutoScroll >= 5 {
                        stopAutoScroll(hint: AuraL10n.t("已滚动到底部，点击「完成并复制」保存", en: "Reached bottom — click Done to copy"))
                    }
                }

            case .noOverlap:
                hudModel.isWarningHint = true
                hudModel.statusHint = AuraL10n.t("滚动过快无重叠，请回滚一点继续", en: "Scrolled too fast — scroll back slightly")
                borderWindow?.setBorderState(.warning)

            case .maxHeightReached(let totalH):
                hudModel.totalPixelHeight = totalH
                stopAutoScroll(hint: AuraL10n.t("已达最大安全高度上限，请点击完成", en: "Reached maximum safe height"))

            case .dimensionMismatch:
                break
            }
        } catch {
            // Transient frame capture error; retry on next tick
        }
    }

    // MARK: - Optional 1-Click Auto-Scroll

    private func toggleAutoScroll() {
        if hudModel.isAutoScrolling {
            stopAutoScroll(hint: AuraL10n.t("已暂停自动滚动，可继续手动滚动", en: "Auto-scroll paused"))
            return
        }

        guard AXIsProcessTrusted() else {
            hudModel.isWarningHint = true
            hudModel.statusHint = AuraL10n.t("自动滚动需辅助功能权限；可直接手动滚动", en: "Auto-scroll needs Accessibility; manual scroll works now")
            return
        }

        // Gently place cursor inside the capture region so wheel events target the right scroll view
        if let primaryHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height ?? NSScreen.main?.frame.height {
            let quartzCenter = CGPoint(x: captureRectAppKit.midX, y: primaryHeight - captureRectAppKit.midY)
            CGWarpMouseCursorPosition(quartzCenter)
        }

        hudModel.isAutoScrolling = true
        hudModel.isWarningHint = false
        hudModel.statusHint = AuraL10n.t("自动滚动中… 移出选区或点停止可暂停", en: "Auto-scrolling… move mouse out to stop")
        consecutiveUnchangedInAutoScroll = 0

        let stepPixels = Int32(min(max(85.0, captureRectAppKit.height * 0.22), 180.0))
        autoScrollTimer?.invalidate()
        let scrollTimer = Timer(timeInterval: 0.22, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isActive, self.hudModel.isAutoScrolling else { return }
                // Safety: if user deliberately moves pointer outside the selection (plus small tolerance), pause auto-scroll
                let mousePt = NSEvent.mouseLocation
                if !self.captureRectAppKit.insetBy(dx: -36, dy: -36).contains(mousePt) {
                    self.stopAutoScroll(hint: AuraL10n.t("鼠标移出选区，已暂停自动滚动", en: "Paused: pointer left region"))
                    return
                }
                if let event = CGEvent(
                    scrollWheelEvent2Source: nil,
                    units: .pixel,
                    wheelCount: 1,
                    wheel1: -stepPixels,
                    wheel2: 0,
                    wheel3: 0
                ) {
                    event.post(tap: .cghidEventTap)
                }
            }
        }
        RunLoop.main.add(scrollTimer, forMode: .common)
        autoScrollTimer = scrollTimer
    }

    private func stopAutoScroll(hint: String? = nil) {
        autoScrollTimer?.invalidate()
        autoScrollTimer = nil
        hudModel.isAutoScrolling = false
        hudModel.isWarningHint = false
        if let hint {
            hudModel.statusHint = hint
        }
    }

    // MARK: - Finish & Output

    private func finishAndCopy(chooseSaveLocation: Bool) {
        guard isActive, !isFinishing else { return }
        isFinishing = true
        stopAutoScroll()
        captureTimer?.invalidate()
        captureTimer = nil

        let stitcherRef = self.stitcher
        let frameCount = hudModel.frameCount

        Task { [weak self] in
            // Wait for any in-flight append before composing; even if the bounded wait elapses,
            // the stitcher's internal lock guarantees compose cannot race with append.
            var waits = 0
            while self?.isCaptureInFlight == true && waits < 200 {
                try? await Task.sleep(nanoseconds: 25_000_000)
                waits += 1
            }

            let finalImage = await Task.detached(priority: .userInitiated) {
                stitcherRef.composeFinalImage()
            }.value

            guard let self else { return }
            self.teardown()

            guard let image = finalImage else {
                self.store.triggerLiveNotification(
                    LiveNotificationPayload(
                        category: .systemStatus,
                        title: AuraL10n.t("滚动截屏拼接失败", en: "Stitch Failed"),
                        subtitle: AuraL10n.t("未捕获到有效图像帧", en: "No valid frames captured"),
                        sfSymbol: "exclamationmark.triangle.fill",
                        accentHex: "#F59E0B"
                    )
                )
                return
            }

            if chooseSaveLocation {
                NSApp.activate(ignoringOtherApps: true)
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.png]
                let fmt = DateFormatter()
                fmt.dateFormat = "yyyyMMdd_HHmmss"
                panel.nameFieldStringValue = "AuraNotch_ScrollShot_\(fmt.string(from: Date())).png"
                panel.canCreateDirectories = true
                if panel.runModal() == .OK, let dest = panel.url {
                    self.store.completeScrollingScreenshot(image: image, saveToURL: dest, frameCount: frameCount)
                } else {
                    // User cancelled save dialog — still copy to clipboard so work isn't lost
                    self.store.completeScrollingScreenshot(image: image, saveToURL: nil, frameCount: frameCount)
                }
            } else {
                self.store.completeScrollingScreenshot(image: image, saveToURL: nil, frameCount: frameCount)
            }
        }
    }

    private func failCapture(message: String) {
        teardown()
        store.triggerLiveNotification(
            LiveNotificationPayload(
                category: .systemStatus,
                title: AuraL10n.t("滚动截屏已中止", en: "Scrolling Screenshot Stopped"),
                subtitle: message,
                sfSymbol: "exclamationmark.triangle.fill",
                accentHex: "#F59E0B"
            )
        )
    }

    private func teardown() {
        isActive = false
        isFinishing = false
        isCaptureInFlight = false
        consecutiveUnchangedInAutoScroll = 0

        captureTimer?.invalidate()
        captureTimer = nil
        autoScrollTimer?.invalidate()
        autoScrollTimer = nil
        hudModel.isAutoScrolling = false

        removeKeyMonitors()
        dismissSelectionOverlays()

        borderWindow?.orderOut(nil)
        borderWindow?.close()
        borderWindow = nil

        hudPanel?.orderOut(nil)
        hudPanel?.close()
        hudPanel = nil

        captureSession = nil
        captureScreen = nil
        previousFrontmostApp = nil
        stitcher.reset()
    }

    // MARK: - HUD Panel & Keyboard Monitors

    private func makeControlHUDPanel(near rect: CGRect, on screen: NSScreen) -> NSPanel {
        let hudWidth: CGFloat = 468
        let hudHeight: CGFloat = 62
        let visible = screen.visibleFrame

        let x = min(max(visible.minX + 12, rect.midX - hudWidth / 2), visible.maxX - hudWidth - 12)
        let y: CGFloat
        if rect.minY - hudHeight - 12 >= visible.minY + 8 {
            y = rect.minY - hudHeight - 12
        } else if rect.maxY + hudHeight + 12 <= visible.maxY - 8 {
            y = rect.maxY + 12
        } else {
            y = visible.minY + 18
        }

        let panel = NSPanel(
            contentRect: NSRect(x: x, y: y, width: hudWidth, height: hudHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 2)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let rootView = ScrollingCaptureHUDView(
            model: hudModel,
            onToggleAutoScroll: { [weak self] in self?.toggleAutoScroll() },
            onFinishCopy: { [weak self] in self?.finishAndCopy(chooseSaveLocation: false) },
            onSaveAs: { [weak self] in self?.finishAndCopy(chooseSaveLocation: true) },
            onCancel: { [weak self] in self?.cancel() }
        )
        panel.contentView = NSHostingView(rootView: rootView)
        return panel
    }

    private func installKeyMonitors(allowReturnToFinish: Bool) {
        removeKeyMonitors()
        let handler: @MainActor (NSEvent) -> Bool = { [weak self] event in
            guard let self, self.isActive else { return false }
            if event.keyCode == 53 { // Esc
                self.cancel()
                return true
            }
            if allowReturnToFinish && (event.keyCode == 36 || event.keyCode == 76) { // Return / Enter
                self.finishAndCopy(chooseSaveLocation: false)
                return true
            }
            return false
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if MainActor.assumeIsolated({ handler(event) }) {
                return nil
            }
            return event
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
            Task { @MainActor in
                _ = handler(event)
            }
        }
    }

    private func removeKeyMonitors() {
        if let m = localKeyMonitor {
            NSEvent.removeMonitor(m)
            localKeyMonitor = nil
        }
        if let m = globalKeyMonitor {
            NSEvent.removeMonitor(m)
            globalKeyMonitor = nil
        }
    }
}

// MARK: - Selection Overlay Window & View

@MainActor
private final class SelectionOverlayWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(
        screen: NSScreen,
        onComplete: @escaping @MainActor (CGRect, NSScreen) -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        acceptsMouseMovedEvents = true
        contentView = SelectionOverlayView(screen: screen, onComplete: onComplete, onCancel: onCancel)
    }
}

@MainActor
private final class SelectionOverlayView: NSView {
    private let screen: NSScreen
    private let onComplete: @MainActor (CGRect, NSScreen) -> Void
    private let onCancel: @MainActor () -> Void

    private var dragStart: CGPoint?
    private var dragCurrent: CGPoint?

    init(
        screen: NSScreen,
        onComplete: @escaping @MainActor (CGRect, NSScreen) -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        self.screen = screen
        self.onComplete = onComplete
        self.onCancel = onCancel
        super.init(frame: CGRect(origin: .zero, size: screen.frame.size))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { true }

    private var currentLocalRect: CGRect? {
        guard let s = dragStart, let c = dragCurrent else { return nil }
        return CGRect(x: min(s.x, c.x), y: min(s.y, c.y), width: abs(c.x - s.x), height: abs(c.y - s.y))
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        dragStart = pt
        dragCurrent = pt
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        dragCurrent = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        dragCurrent = convert(event.locationInWindow, from: nil)
        guard let localRect = currentLocalRect, localRect.width >= 80, localRect.height >= 100 else {
            onCancel()
            return
        }
        let globalRect = CGRect(
            x: screen.frame.minX + localRect.minX,
            y: screen.frame.minY + localRect.minY,
            width: localRect.width,
            height: localRect.height
        )
        onComplete(globalRect, screen)
    }

    override func rightMouseDown(with event: NSEvent) {
        onCancel()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onCancel()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // Dim scrim with clear cutout for the active selection
        let scrimPath = CGMutablePath()
        scrimPath.addRect(bounds)
        if let sel = currentLocalRect, sel.width > 1, sel.height > 1 {
            scrimPath.addRect(sel)
        }
        ctx.addPath(scrimPath)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.30).cgColor)
        ctx.fillPath(using: .evenOdd)

        if let sel = currentLocalRect, sel.width > 1, sel.height > 1 {
            ctx.setStrokeColor(NSColor(srgbRed: 0.22, green: 0.74, blue: 0.97, alpha: 0.95).cgColor)
            ctx.setLineWidth(2.0)
            ctx.stroke(sel.insetBy(dx: -1, dy: -1))

            let scale = screen.backingScaleFactor
            let label = "\(Int(sel.width * scale)) × \(Int(sel.height * scale)) px"
            drawBadge(text: label, at: CGPoint(x: sel.minX, y: min(bounds.maxY - 32, sel.maxY + 8)))
        } else {
            let hint = AuraL10n.t("拖拽框选要滚动截屏的区域 · Esc 或右键取消", en: "Drag to select scrolling capture area · Esc to cancel")
            let badgePoint = CGPoint(x: bounds.midX - 150, y: bounds.maxY - 84)
            drawBadge(text: hint, at: badgePoint)
        }
    }

    private func drawBadge(text: String, at origin: CGPoint) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let nsText = text as NSString
        let size = nsText.size(withAttributes: attrs)
        let pillRect = CGRect(x: origin.x, y: origin.y, width: size.width + 20, height: size.height + 10)
        let path = NSBezierPath(roundedRect: pillRect, xRadius: 8, yRadius: 8)
        NSColor(calibratedWhite: 0.08, alpha: 0.85).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.18).setStroke()
        path.lineWidth = 1
        path.stroke()
        nsText.draw(at: CGPoint(x: pillRect.minX + 10, y: pillRect.minY + 5), withAttributes: attrs)
    }
}

// MARK: - Click-Through Capture Border Window

@MainActor
private final class BorderOverlayWindow: NSPanel {
    enum VisualState { case idle, stitched, warning }
    private let borderView: BorderOverlayView

    init(captureRect: CGRect) {
        let padding: CGFloat = 4
        let frame = captureRect.insetBy(dx: -padding, dy: -padding)
        let view = BorderOverlayView(frame: CGRect(origin: .zero, size: frame.size), inset: padding)
        self.borderView = view
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = view
    }

    func setBorderState(_ state: VisualState) {
        borderView.visualState = state
        borderView.needsDisplay = true
        if state != .idle {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                guard let self, self.borderView.visualState == state else { return }
                self.borderView.visualState = .idle
                self.borderView.needsDisplay = true
            }
        }
    }
}

@MainActor
private final class BorderOverlayView: NSView {
    var visualState: BorderOverlayWindow.VisualState = .idle
    private let inset: CGFloat

    init(frame: CGRect, inset: CGFloat) {
        self.inset = inset
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        let color: NSColor
        switch visualState {
        case .idle:
            color = NSColor(srgbRed: 0.22, green: 0.74, blue: 0.97, alpha: 0.92)
        case .stitched:
            color = NSColor(srgbRed: 0.06, green: 0.72, blue: 0.50, alpha: 0.98)
        case .warning:
            color = NSColor(srgbRed: 0.96, green: 0.62, blue: 0.04, alpha: 0.98)
        }
        let rect = bounds.insetBy(dx: 1.5, dy: 1.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)
        color.setStroke()
        path.lineWidth = 2.5
        path.stroke()
    }
}

// MARK: - Floating Control HUD SwiftUI View

private struct ScrollingCaptureHUDView: View {
    @ObservedObject var model: ScrollingCaptureHUDModel
    let onToggleAutoScroll: () -> Void
    let onFinishCopy: () -> Void
    let onSaveAs: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                // Live indicator & height counter
                HStack(spacing: 5) {
                    Circle()
                        .fill(model.isWarningHint ? Color(hex: "#F59E0B") : Color(hex: "#10B981"))
                        .frame(width: 7, height: 7)
                    Text("\(model.frameCount) 屏 · \(model.totalPixelHeight)px")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                }

                Spacer(minLength: 4)

                // Auto-scroll toggle
                Button(action: onToggleAutoScroll) {
                    Label(
                        model.isAutoScrolling
                            ? AuraL10n.t("停止滚动", en: "Stop")
                            : AuraL10n.t("自动滚动", en: "Auto"),
                        systemImage: model.isAutoScrolling ? "pause.circle.fill" : "arrow.down.circle.fill"
                    )
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill(
                            model.isAutoScrolling
                                ? Color(hex: "#F59E0B").opacity(0.85)
                                : Color.white.opacity(0.14)
                        )
                    )
                }
                .buttonStyle(.plain)

                // Save As PNG
                Button(action: onSaveAs) {
                    Text(AuraL10n.t("另存为", en: "Save"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)

                // Finish & Copy (Enter)
                Button(action: onFinishCopy) {
                    Text(AuraL10n.t("完成 ↵", en: "Done ↵"))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color(hex: "#0EA5E9")))
                }
                .buttonStyle(.plain)

                // Cancel (Esc)
                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .help(AuraL10n.t("取消 (Esc)", en: "Cancel (Esc)"))
            }

            if let hint = model.statusHint {
                Text(hint)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(model.isWarningHint ? Color(hex: "#FBBF24") : .white.opacity(0.68))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(hex: "#0F172A").opacity(0.92))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                )
        )
    }
}
