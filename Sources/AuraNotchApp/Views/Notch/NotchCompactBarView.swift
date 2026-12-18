import SwiftUI
import AuraNotchCore

public struct NotchCompactBarView: View {
    @ObservedObject public var store: AuraNotchStore
    public let geometry: ScreenNotchGeometry
    public let allowBottomLyricsStrip: Bool

    public init(store: AuraNotchStore, geometry: ScreenNotchGeometry, allowBottomLyricsStrip: Bool = true) {
        self.store = store
        self.geometry = geometry
        self.allowBottomLyricsStrip = allowBottomLyricsStrip
    }

    private var centeredLyricText: String? {
        guard store.settings.rightWingMode == .lyricsTicker else { return nil }
        if store.settings.showLyricsInCompact, let line = store.currentAndNextLyric.current, !line.text.isEmpty {
            return line.text
        }
        if store.settings.showSongTitleInCompact, !store.nowPlaying.title.isEmpty {
            return store.nowPlaying.title
        }
        return nil
    }

    public var body: some View {
        if geometry.hasPhysicalNotch {
            // Built-in MacBook notch: Row 1 flanks the hardware camera, Row 2 shows centered lyrics right below the notch
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    // Left Wing (Completely to the left of the physical camera housing)
                    HStack(spacing: 6) {
                        leftWingView
                        if store.settings.notchPetStyle != .none {
                            NotchCompactWalkingPet(motion: store.motion, petStyle: store.settings.notchPetStyle)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 14)
                    .padding(.trailing, 6)

                    // Center Physical Camera Notch Safe Cutout (Strictly empty so nothing is hidden behind the hardware camera)
                    Color.clear
                        .frame(width: max(80, geometry.hardwareNotchWidth + 8))

                    // Right Wing (Completely to the right of the physical camera housing)
                    Group {
                        if allowBottomLyricsStrip && centeredLyricText != nil {
                            HStack(spacing: 5) {
                                NotchCompactSpectrumBars(motion: store.motion, accentHex: store.nowPlaying.accentHex)
                                Image(systemName: store.nowPlaying.isPlaying ? "music.note" : "pause.fill")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(Color(hex: store.nowPlaying.accentHex))
                            }
                        } else {
                            rightWingView
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.leading, 6)
                    .padding(.trailing, 14)
                }
                .frame(height: min(CGFloat(geometry.menuBarHeight), CGFloat(geometry.compactHeight)))

                if allowBottomLyricsStrip, let lyric = centeredLyricText {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Color(hex: store.nowPlaying.accentHex))
                            .frame(width: 5, height: 5)
                        Text(lyric)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 2)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        } else {
            // External monitor without physical notch: render lyrics directly in the center of the top bar
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    leftWingView
                    if store.settings.notchPetStyle != .none {
                        NotchCompactWalkingPet(motion: store.motion, petStyle: store.settings.notchPetStyle)
                    }
                }
                .padding(.leading, 12)

                if let lyric = centeredLyricText {
                    HStack(spacing: 6) {
                        NotchCompactSpectrumBars(motion: store.motion, accentHex: store.nowPlaying.accentHex)
                        Text(lyric)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.trailing, 12)
                } else {
                    Spacer(minLength: 8)
                    rightWingView
                        .padding(.trailing, 12)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var leftWingView: some View {
        HStack(spacing: 6) {
            switch store.settings.leftBadgeStyle {
            case .timeProgressDay, .timeProgressWeek, .timeProgressYear:
                let info = TimeProgressCalculator.progress(for: store.settings.leftBadgeStyle)
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.18), lineWidth: 2.2)
                        .frame(width: 15, height: 15)
                    Circle()
                        .trim(from: 0, to: info.fraction)
                        .stroke(Color(hex: "#38BDF8"), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 15, height: 15)
                }
                Text(info.label)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)

            case .weatherBadge:
                Image(systemName: store.weather.sfSymbol)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: "#F59E0B"))
                Text("\(Int(store.weather.temperatureCelsius))°C")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

            case .systemLoad:
                Image(systemName: "cpu")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: "#10B981"))
                Text("\(store.systemStatus.cpuUsagePercent)%")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

            case .pomodoroStatus:
                Image(systemName: "flame.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: "#F97316"))
                Text(store.formattedPomodoroTime)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

            case .customSymbol:
                Image(systemName: store.settings.customSymbolName)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: "#A855F7"))
                Text("AuraNotch")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.90))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            if store.isPomodoroRunning && store.settings.leftBadgeStyle != .pomodoroStatus {
                HStack(spacing: 3) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(Color(hex: "#F97316"))
                    Text(store.formattedPomodoroTime)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(hex: "#F97316"))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color(hex: "#F97316").opacity(0.18)))
            }
        }
    }

    @ViewBuilder
    private var rightWingView: some View {
        switch store.settings.rightWingMode {
        case .lyricsTicker:
            HStack(spacing: 6) {
                // Mini spectrum bars (isolated high-frequency observer)
                NotchCompactSpectrumBars(motion: store.motion, accentHex: store.nowPlaying.accentHex)

                if store.settings.showLyricsInCompact, let line = store.currentAndNextLyric.current {
                    Text(line.text)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else if store.settings.showSongTitleInCompact {
                    Text(store.nowPlaying.title)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

        case .activeAppLinkage:
            HStack(spacing: 5) {
                Circle()
                    .fill(Color(hex: "#22C55E"))
                    .frame(width: 6, height: 6)
                Text(store.systemStatus.activeAppName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(1)
            }

        case .networkBattery:
            HStack(spacing: 6) {
                Text("↓\(store.systemStatus.downloadSpeedText)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color(hex: "#38BDF8"))
                HStack(spacing: 2) {
                    Image(systemName: store.systemStatus.isCharging ? "bolt.fill" : "battery.100")
                        .font(.system(size: 9))
                        .foregroundStyle(Color(hex: "#22C55E"))
                    Text("\(store.systemStatus.batteryPercent)%")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.88))
                }
            }

        case .nextTodo:
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(hex: "#A855F7"))
                Text(store.todos.first(where: { !$0.isCompleted })?.title ?? "今日全部完成")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(1)
            }
        }
    }
}

private struct NotchCompactWalkingPet: View {
    @ObservedObject var motion: NotchMotionState
    let petStyle: NotchPetStyle

    var body: some View {
        Text(petStyle.emojiAvatar)
            .font(.system(size: 11.5))
            .scaleEffect(x: motion.petMovingRight ? 1 : -1, y: 1)
            .offset(x: min(max(motion.petHorizontalOffset * 0.12, -5), 5), y: 0)
            .animation(.linear(duration: 0.18), value: motion.petHorizontalOffset)
    }
}

private struct NotchCompactSpectrumBars: View {
    @ObservedObject var motion: NotchMotionState
    let accentHex: String

    var body: some View {
        HStack(alignment: .center, spacing: 1.8) {
            ForEach(0..<4, id: \.self) { idx in
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color(hex: accentHex))
                    .frame(width: 2.2, height: max(3, motion.audioSpectrumBars[idx] * 13))
                    .animation(.easeInOut(duration: 0.16), value: motion.audioSpectrumBars[idx])
            }
        }
        .frame(height: 14)
    }
}
