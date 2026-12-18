import AppKit
import SwiftUI
import Combine
import AuraNotchCore

public struct BottomLeftLyricDanmakuView: View {
    @ObservedObject public var store: AuraNotchStore

    public init(store: AuraNotchStore) {
        self.store = store
    }

    public var body: some View {
        let accent = Color(hex: store.nowPlaying.accentHex)
        let lyricState = store.currentAndNextLyric

        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(accent.opacity(0.28))
                    .frame(width: 32, height: 32)
                Image(systemName: "music.note")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(accent)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(lyricState.current?.text ?? store.nowPlaying.title)
                    .font(.system(size: 13.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.white, accent],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .lineLimit(1)

                if let nextLine = lyricState.next {
                    Text("下一句：\(nextLine.text)")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            Capsule()
                .fill(Color.black.opacity(0.76))
                .overlay(
                    Capsule()
                        .strokeBorder(accent.opacity(0.45), lineWidth: 1)
                )
        )
        .shadow(color: .black.opacity(0.4), radius: 10, x: 0, y: 4)
    }
}

@MainActor
public final class LyricDanmakuController {
    private let store: AuraNotchStore
    private var panel: NSPanel?
    private var cancellables = Set<AnyCancellable>()

    public init(store: AuraNotchStore) {
        self.store = store
        setupDanmakuPanel()
        bindState()
    }

    private func targetVisibleFrame() -> NSRect {
        let screens = NSScreen.screens
        let screen: NSScreen?
        if !screens.isEmpty {
            let idx = min(max(0, store.settings.selectedScreenIndex), screens.count - 1)
            screen = screens[idx]
        } else {
            screen = NSScreen.main
        }
        return screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1512, height: 900)
    }

    private func setupDanmakuPanel() {
        let screenFrame = targetVisibleFrame()
        let rect = NSRect(x: screenFrame.minX + 24, y: screenFrame.minY + 24, width: 420, height: 58)

        let p = NSPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        applyFullscreenBehavior(to: p)

        self.panel = p
    }

    private func applyFullscreenBehavior(to panel: NSPanel) {
        if store.settings.hideInFullscreenApps {
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
        } else {
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        }
    }

    private func repositionPanel() {
        guard let panel else { return }
        let screenFrame = targetVisibleFrame()
        let rect = NSRect(x: screenFrame.minX + 24, y: screenFrame.minY + 24, width: 420, height: 58)
        panel.setFrame(rect, display: true)
    }

    private func bindState() {
        Publishers.CombineLatest(
            store.$settings.map { ($0.enableBottomLeftLyricDanmaku, $0.hideInFullscreenApps, $0.selectedScreenIndex) },
            store.$nowPlaying.map(\.isPlaying)
        )
        .map { settingTuple, isPlaying in
            (settingTuple.0 && isPlaying, settingTuple.1, settingTuple.2)
        }
        .removeDuplicates { $0 == $1 }
        .receive(on: RunLoop.main)
        .sink { [weak self] shouldShow, _, _ in
            guard let self, let panel = self.panel else { return }
            self.applyFullscreenBehavior(to: panel)
            self.repositionPanel()
            if shouldShow {
                if panel.contentView == nil {
                    panel.contentView = NSHostingView(rootView: BottomLeftLyricDanmakuView(store: self.store))
                }
                panel.orderFrontRegardless()
            } else {
                panel.orderOut(nil)
                panel.contentView = nil
            }
        }
        .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.repositionPanel()
            }
            .store(in: &cancellables)
    }
}
