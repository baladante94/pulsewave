import CoreAudio
import Foundation

/// How long to hold the visuals back so they land with the sound, remembered for each output device.
@MainActor
final class OutputDelay: ObservableObject {
    static let shared = OutputDelay()
    static let longest = 0.5

    @Published private(set) var deviceName = ""
    @Published private(set) var isBluetooth = false
    @Published private var chosen = UserDefaults.standard.dictionary(forKey: "outputDelays") as? [String: Double] ?? [:] {
        didSet { UserDefaults.standard.set(chosen, forKey: "outputDelays") }
    }
    private var deviceID = ""
    /// How long after it is captured the sound is heard, as the speakers or headphones report it.
    private var reported = 0.0

    var isAutomatic: Bool { chosen[deviceID] == nil }

    /// Wired outputs are quick enough to be left alone until someone asks for a delay.
    var seconds: Double {
        get { chosen[deviceID] ?? (isBluetooth ? reported : 0) }
        set { chosen[deviceID] = newValue }
    }

    var beatShift: Double { isAutomatic ? reported : seconds }

    private init() {
        refresh()
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func useAutomatic() { chosen[deviceID] = nil }

    func refresh() {
        var device = AudioDeviceID(0)
        guard Self.read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, &device) else { return }
        var transport: UInt32 = 0
        _ = Self.read(device, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, &transport)
        let bluetooth = transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
        let name = Self.text(device, kAudioObjectPropertyName)

        reported = Self.latency(of: device)
        deviceID = Self.text(device, kAudioDevicePropertyDeviceUID)
        if name != deviceName { deviceName = name }
        if bluetooth != isBluetooth { isBluetooth = bluetooth }
    }

    private static func latency(of device: AudioDeviceID) -> Double {
        var rate = 0.0
        guard read(device, kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, &rate), rate > 0 else { return 0 }
        var frames: UInt32 = 0
        for property in [kAudioDevicePropertyLatency, kAudioDevicePropertySafetyOffset, kAudioDevicePropertyBufferFrameSize] {
            var value: UInt32 = 0
            if read(device, property, kAudioObjectPropertyScopeOutput, &value) { frames += value }
        }
        return min(longest, Double(frames) / rate)
    }

    private static func address(_ property: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: property, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<Value: BitwiseCopyable>(_ object: AudioObjectID, _ property: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ value: inout Value) -> Bool {
        var address = address(property, scope)
        var size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr
    }

    private static func text(_ object: AudioObjectID, _ property: AudioObjectPropertySelector) -> String {
        var address = address(property, kAudioObjectPropertyScopeGlobal)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return "" }
        return value?.takeRetainedValue() as String? ?? ""
    }
}
