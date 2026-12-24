import CoreAudio

enum OutputLatency {
    /// How long after it is captured the sound is heard, as the speakers or headphones report it.
    static func seconds() -> Double {
        var device = AudioDeviceID(0)
        guard read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, &device) else { return 0 }
        var rate = 0.0
        guard read(device, kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, &rate), rate > 0 else { return 0 }
        var frames: UInt32 = 0
        for property in [kAudioDevicePropertyLatency, kAudioDevicePropertySafetyOffset, kAudioDevicePropertyBufferFrameSize] {
            var value: UInt32 = 0
            if read(device, property, kAudioObjectPropertyScopeOutput, &value) { frames += value }
        }
        return min(0.4, Double(frames) / rate)
    }

    private static func read<Value>(_ object: AudioObjectID, _ property: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ value: inout Value) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: property, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr
    }
}
