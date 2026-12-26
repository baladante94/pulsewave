import AVFoundation

final class MicrophoneSource: AudioSource {
    private let engine = AVAudioEngine()
    private var sink: AVAudioSinkNode?
    private(set) var isRunning = false
    var onAudioBuffer: ((AVAudioPCMBuffer, AVAudioTime) -> Void)?

    func start() async throws {
        guard !isRunning else { return }
        try await requestMicPermission()

        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw AudioSourceError.setupFailed("No microphone found.")
        }
        // A tap on the input delivers a tenth of a second at a time, which makes the visuals jump. A sink gets every small buffer.
        let sink = AVAudioSinkNode { [weak self] timestamp, frameCount, audio in
            guard let self, let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: audio, deallocator: nil) else { return noErr }
            buffer.frameLength = frameCount
            onAudioBuffer?(buffer, AVAudioTime(audioTimeStamp: timestamp, sampleRate: format.sampleRate))
            return noErr
        }
        engine.attach(sink)
        engine.connect(inputNode, to: sink, format: format)
        self.sink = sink

        engine.prepare()
        try engine.start()
        isRunning = true
    }

    func stop() {
        guard isRunning else { return }
        engine.stop()
        if let sink { engine.detach(sink) }
        sink = nil
        isRunning = false
    }

    private func requestMicPermission() async throws {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        switch status {
        case .authorized:
            return
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .audio)
            if !granted {
                throw AudioSourceError.permissionDenied
            }
        default:
            throw AudioSourceError.permissionDenied
        }
    }
}

enum AudioSourceError: LocalizedError {
    case permissionDenied
    case setupFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied: return "Pulsewave isn't allowed to use the microphone, so it's listening to System Audio. Allow it in System Settings, then choose Microphone again."
        case .setupFailed(let reason): return reason
        }
    }
}
