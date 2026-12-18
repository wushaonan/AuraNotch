import Foundation
import CoreAudio
import AudioToolbox
import CoreGraphics
@preconcurrency import IOBluetooth

public struct HardwareSnapshot: Equatable, Sendable {
    public let volume: Float?
    public let isMuted: Bool
    public let brightness: Float?

    public init(volume: Float?, isMuted: Bool, brightness: Float?) {
        self.volume = volume
        self.isMuted = isMuted
        self.brightness = brightness
    }
}

public struct BluetoothDeviceEvent: Equatable, Sendable {
    public let name: String
    public let connected: Bool
    public let sfSymbol: String

    public init(name: String, connected: Bool) {
        self.name = name
        self.connected = connected
        self.sfSymbol = Self.inferSymbol(for: name)
    }

    public static func inferSymbol(for name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("airpods pro") { return "airpodspro" }
        if lower.contains("airpods max") { return "airpodsmax" }
        if lower.contains("airpods") { return "airpods" }
        if lower.contains("headphone") || lower.contains("buds") || lower.contains("beats") || lower.contains("耳机") {
            return "headphones"
        }
        if lower.contains("keyboard") || lower.contains("键盘") { return "keyboard" }
        if lower.contains("mouse") || lower.contains("trackpad") || lower.contains("鼠标") { return "computermouse" }
        return "dot.radiowaves.left.and.right"
    }
}

/// Lightweight CoreAudio + DisplayServices + IOBluetooth hardware monitor for Notch HUD and device popups.
@MainActor
public final class HardwareHUDMonitor: NSObject {
    public nonisolated static let hudTaskIDPrefix = "hud."

    public nonisolated static func isHardwareHUDTaskID(_ id: String) -> Bool {
        id.hasPrefix(hudTaskIDPrefix)
    }

    private var lastVolume: Float?
    private var lastMuted: Bool?
    private var lastBrightness: Float?
    nonisolated(unsafe) private var btConnectNotification: IOBluetoothUserNotification?
    nonisolated(unsafe) private var btDisconnectNotifications: [String: IOBluetoothUserNotification] = [:]
    private var onBluetoothEvent: ((BluetoothDeviceEvent) -> Void)?

    public override init() {
        super.init()
        let initial = Self.sampleCurrentHardware()
        lastVolume = initial.volume
        lastMuted = initial.isMuted
        lastBrightness = initial.brightness
    }

    deinit {
        btConnectNotification?.unregister()
        for (_, note) in btDisconnectNotifications {
            note.unregister()
        }
        btDisconnectNotifications.removeAll()
    }

    public func startBluetoothMonitoring(onEvent: @escaping (BluetoothDeviceEvent) -> Void) {
        self.onBluetoothEvent = onEvent
        guard btConnectNotification == nil else { return }
        btConnectNotification = IOBluetoothDevice.register(
            forConnectNotifications: self,
            selector: #selector(handleBluetoothConnected(_:device:))
        )
    }

    @objc private func handleBluetoothConnected(_ notification: IOBluetoothUserNotification?, device: IOBluetoothDevice?) {
        guard let device else { return }
        let key = device.addressString ?? device.name ?? UUID().uuidString
        let name = device.name ?? device.addressString ?? "蓝牙设备"
        btDisconnectNotifications[key]?.unregister()
        if let disconnectNote = device.register(forDisconnectNotification: self, selector: #selector(handleBluetoothDisconnected(_:device:))) {
            btDisconnectNotifications[key] = disconnectNote
        }
        onBluetoothEvent?(BluetoothDeviceEvent(name: name, connected: true))
    }

    @objc private func handleBluetoothDisconnected(_ notification: IOBluetoothUserNotification?, device: IOBluetoothDevice?) {
        notification?.unregister()
        guard let device else { return }
        let key = device.addressString ?? device.name ?? ""
        btDisconnectNotifications.removeValue(forKey: key)?.unregister()
        let name = device.name ?? device.addressString ?? "蓝牙设备"
        onBluetoothEvent?(BluetoothDeviceEvent(name: name, connected: false))
    }

    /// Polls volume/mute/brightness and returns a `LiveTaskActivity` HUD payload only when a value actually changed.
    public func pollDeltaHUD() -> LiveTaskActivity? {
        let current = Self.sampleCurrentHardware()

        if let vol = current.volume {
            let muteChanged = (lastMuted != nil && lastMuted != current.isMuted)
            let volChanged = (lastVolume != nil && abs(vol - (lastVolume ?? vol)) >= 0.015)
            lastVolume = vol
            lastMuted = current.isMuted
            if muteChanged || volChanged {
                let pct = current.isMuted ? 0 : Int((vol * 100).rounded())
                let symbol = current.isMuted ? "speaker.slash.fill" : (pct < 35 ? "speaker.wave.1.fill" : (pct < 70 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"))
                return LiveTaskActivity(
                    id: "hud.volume",
                    title: current.isMuted ? "已静音" : "系统音量 \(pct)%",
                    subtitle: "系统音频输出",
                    progress: current.isMuted ? 0.0 : Double(vol),
                    state: .running,
                    accentHex: current.isMuted ? "#94A3B8" : "#38BDF8",
                    sfSymbol: symbol
                )
            }
        }

        if let bri = current.brightness {
            let briChanged = (lastBrightness != nil && abs(bri - (lastBrightness ?? bri)) >= 0.015)
            lastBrightness = bri
            if briChanged {
                let pct = Int((bri * 100).rounded())
                return LiveTaskActivity(
                    id: "hud.brightness",
                    title: "屏幕亮度 \(pct)%",
                    subtitle: "内建显示器",
                    progress: Double(bri),
                    state: .running,
                    accentHex: "#F59E0B",
                    sfSymbol: pct < 45 ? "sun.min.fill" : "sun.max.fill"
                )
            }
        }

        return nil
    }

    public static func sampleCurrentHardware() -> HardwareSnapshot {
        let (vol, muted) = readDefaultOutputVolume()
        let bri = readMainDisplayBrightness()
        return HardwareSnapshot(volume: vol, isMuted: muted, brightness: bri)
    }

    private static func readDefaultOutputVolume() -> (Float?, Bool) {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &deviceID) == noErr,
              deviceID != 0 else {
            return (nil, false)
        }

        var volume: Float32 = 0
        var volSize = UInt32(MemoryLayout<Float32>.size)
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let volOK = AudioObjectGetPropertyData(deviceID, &volAddr, 0, nil, &volSize, &volume) == noErr

        var mute: UInt32 = 0
        var muteSize = UInt32(MemoryLayout<UInt32>.size)
        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let muteOK = AudioObjectGetPropertyData(deviceID, &muteAddr, 0, nil, &muteSize, &mute) == noErr

        return (volOK ? min(max(volume, 0), 1) : nil, muteOK ? (mute != 0) : false)
    }

    // shortcut: uses private DisplayServicesGetBrightness via dlopen for Apple Silicon brightness; falls back to nil if Apple removes the symbol.
    private static func readMainDisplayBrightness() -> Float? {
        typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
        struct Loader {
            static let fn: GetBrightnessFn? = {
                guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
                      let sym = dlsym(handle, "DisplayServicesGetBrightness") else {
                    return nil
                }
                return unsafeBitCast(sym, to: GetBrightnessFn.self)
            }()
        }
        guard let fn = Loader.fn else { return nil }
        var value: Float = 0
        let status = fn(CGMainDisplayID(), &value)
        guard status == 0, value.isFinite else { return nil }
        return min(max(value, 0), 1)
    }
}
