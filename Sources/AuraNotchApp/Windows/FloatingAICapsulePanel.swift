import AppKit
import SwiftUI
import Combine
import Carbon.HIToolbox
import AuraNotchCore

@MainActor
public final class FloatingAICapsulePanel: NSPanel {
    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }
}

@MainActor
public final class FloatingAICapsuleController {
    private static let hotKeySignature: OSType = 0x41555241 // 'AURA'
    private static let option1HotKeyID: UInt32 = 1
    private static let optionTildeHotKeyID: UInt32 = 2

    private let store: AuraNotchStore
    private var panel: FloatingAICapsulePanel?
    private var cancellables = Set<AnyCancellable>()
    nonisolated(unsafe) private var localKeyMonitor: Any?
    nonisolated(unsafe) private var eventHandlerRef: EventHandlerRef?
    nonisolated(unsafe) private var option1HotKeyRef: EventHotKeyRef?
    nonisolated(unsafe) private var optionTildeHotKeyRef: EventHotKeyRef?

    public init(store: AuraNotchStore) {
        self.store = store
        setupCapsulePanel()
        setupCarbonHotKeys()
        setupLocalKeyMonitor()
        bindState()
    }

    deinit {
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let ref = option1HotKeyRef {
            UnregisterEventHotKey(ref)
        }
        if let ref = optionTildeHotKeyRef {
            UnregisterEventHotKey(ref)
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }

    private func targetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return NSScreen.main }
        let idx = min(max(0, store.settings.selectedScreenIndex), screens.count - 1)
        return screens[idx]
    }

    private func capsuleRect() -> NSRect {
        let screenFrame = targetScreen()?.frame ?? NSRect(x: 0, y: 0, width: 1512, height: 982)
        let width: CGFloat = 608
        let height: CGFloat = 196
        return NSRect(
            x: screenFrame.midX - width / 2,
            y: screenFrame.maxY - 270,
            width: width,
            height: height
        )
    }

    private func setupCapsulePanel() {
        let p = FloatingAICapsulePanel(
            contentRect: capsuleRect(),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        // Sit above NotchIslandPanel (statusWindow + 2) so opening AI Capsule while Notch is expanded is never occluded
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 3)
        p.collectionBehavior = store.settings.hideInFullscreenApps
            ? [.canJoinAllSpaces]
            : [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isMovableByWindowBackground = true
        p.appearance = NSAppearance(named: .darkAqua)
        self.panel = p
    }

    private func bindState() {
        store.$isFloatingAICapsuleVisible
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] visible in
                guard let self, let panel = self.panel else { return }
                if visible {
                    // Collapse expanded Notch when opening Floating AI Capsule to avoid overlapping panels
                    if self.store.isExpanded {
                        self.store.isPinnedExpanded = false
                        self.store.collapseIslandIfNotPinned()
                    }
                    panel.setFrame(self.capsuleRect(), display: false)
                    if panel.contentView == nil {
                        panel.contentView = NSHostingView(rootView: FloatingAICapsuleView(store: self.store))
                    }
                    panel.makeKeyAndOrderFront(nil)
                    NSApp.activate(ignoringOtherApps: true)
                } else {
                    panel.orderOut(nil)
                    panel.contentView = nil
                }
            }
            .store(in: &cancellables)

        store.$settings
            .map { ($0.enableOption1FloatingCapsule, $0.enableOptionTildeNotchToggle, $0.selectedScreenIndex, $0.hideInFullscreenApps) }
            .removeDuplicates { $0 == $1 }
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _, hideFullscreen in
                guard let self else { return }
                self.syncCarbonHotKeyRegistrations()
                if let panel = self.panel {
                    panel.collectionBehavior = hideFullscreen
                        ? [.canJoinAllSpaces]
                        : [.canJoinAllSpaces, .fullScreenAuxiliary]
                    if self.store.isFloatingAICapsuleVisible {
                        panel.setFrame(self.capsuleRect(), display: true)
                    }
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, let panel = self.panel, self.store.isFloatingAICapsuleVisible else { return }
                panel.setFrame(self.capsuleRect(), display: true)
            }
            .store(in: &cancellables)
    }

    /// Registers system-wide global hotkeys via Carbon `RegisterEventHotKey`:
    /// works without Accessibility permissions, consumes key events cleanly, and is App Sandbox compatible.
    private func setupCarbonHotKeys() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, eventRef, userData in
            guard let eventRef, let userData else { return noErr }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr, hotKeyID.signature == FloatingAICapsuleController.hotKeySignature else {
                return noErr
            }
            let controller = Unmanaged<FloatingAICapsuleController>.fromOpaque(userData).takeUnretainedValue()
            let id = hotKeyID.id
            Task { @MainActor in
                controller.handleCarbonHotKey(id: id)
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            userData,
            &eventHandlerRef
        )
        syncCarbonHotKeyRegistrations()
    }

    private func syncCarbonHotKeyRegistrations() {
        if store.settings.enableOption1FloatingCapsule {
            if option1HotKeyRef == nil {
                let id = EventHotKeyID(signature: Self.hotKeySignature, id: Self.option1HotKeyID)
                RegisterEventHotKey(
                    UInt32(HotkeyMatcher.kVK_ANSI_1),
                    UInt32(optionKey),
                    id,
                    GetApplicationEventTarget(),
                    0,
                    &option1HotKeyRef
                )
            }
        } else if let ref = option1HotKeyRef {
            UnregisterEventHotKey(ref)
            option1HotKeyRef = nil
        }

        if store.settings.enableOptionTildeNotchToggle {
            if optionTildeHotKeyRef == nil {
                let id = EventHotKeyID(signature: Self.hotKeySignature, id: Self.optionTildeHotKeyID)
                RegisterEventHotKey(
                    UInt32(HotkeyMatcher.kVK_ANSI_Grave),
                    UInt32(optionKey),
                    id,
                    GetApplicationEventTarget(),
                    0,
                    &optionTildeHotKeyRef
                )
            }
        } else if let ref = optionTildeHotKeyRef {
            UnregisterEventHotKey(ref)
            optionTildeHotKeyRef = nil
        }
    }

    private func handleCarbonHotKey(id: UInt32) {
        switch id {
        case Self.option1HotKeyID:
            guard store.settings.enableOption1FloatingCapsule else { return }
            store.isFloatingAICapsuleVisible.toggle()
        case Self.optionTildeHotKeyID:
            guard store.settings.enableOptionTildeNotchToggle else { return }
            toggleNotchExpansion()
        default:
            break
        }
    }

    private func setupLocalKeyMonitor() {
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if self.handleLocalKeyEvent(event) {
                return nil
            }
            return event
        }
    }

    @discardableResult
    private func handleLocalKeyEvent(_ event: NSEvent) -> Bool {
        // Esc dismisses Floating AI Capsule or collapses the Notch island (never hijack IME composition, sheets, or Studio)
        if event.keyCode == 53 {
            if let keyWin = NSApp.keyWindow {
                if keyWin.isSheet || keyWin.attachedSheet != nil {
                    return false
                }
                if let textView = keyWin.firstResponder as? NSTextView, textView.hasMarkedText() {
                    return false
                }
                if !(keyWin is FloatingAICapsulePanel) && !(keyWin is NotchIslandPanel) {
                    return false
                }
            }
            if store.isFloatingAICapsuleVisible {
                store.isFloatingAICapsuleVisible = false
                return true
            }
            if store.isExpanded {
                store.isPinnedExpanded = false
                store.collapseIslandIfNotPinned()
                return true
            }
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let hasOption = flags.contains(.option)
        let hasCommand = flags.contains(.command)
        let hasControl = flags.contains(.control)
        let hasShift = flags.contains(.shift)

        if store.settings.enableOption1FloatingCapsule,
           HotkeyMatcher.matchesOption1(
               keyCode: event.keyCode,
               hasOption: hasOption,
               hasCommand: hasCommand,
               hasControl: hasControl,
               hasShift: hasShift,
               charactersIgnoringModifiers: event.charactersIgnoringModifiers
           ) {
            store.isFloatingAICapsuleVisible.toggle()
            return true
        }

        if store.settings.enableOptionTildeNotchToggle,
           HotkeyMatcher.matchesOptionTilde(
               keyCode: event.keyCode,
               hasOption: hasOption,
               hasCommand: hasCommand,
               hasControl: hasControl,
               hasShift: hasShift,
               charactersIgnoringModifiers: event.charactersIgnoringModifiers
           ) {
            toggleNotchExpansion()
            return true
        }

        return false
    }

    private func toggleNotchExpansion() {
        if store.isExpanded {
            store.isPinnedExpanded = false
            store.collapseIslandIfNotPinned()
        } else {
            store.expandIsland()
        }
    }
}
