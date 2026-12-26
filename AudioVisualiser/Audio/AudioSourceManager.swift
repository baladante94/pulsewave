import AVFoundation
import Combine

@MainActor
final class AudioSourceManager: ObservableObject {
    @Published private(set) var currentKind: AudioSourceKind
    @Published private(set) var isRunning = false
    @Published private(set) var lastError: String?
    @Published private(set) var needsMicrophoneAccess = false

    let bufferPublisher = PassthroughSubject<(AVAudioPCMBuffer, AVAudioTime), Never>()

    private var currentSource: AudioSource?
    private var latestRequest = 0

    init() {
        let stored = UserDefaults.standard.string(forKey: "lastAudioSourceKind")
        currentKind = AudioSourceKind(rawValue: stored ?? "") ?? .systemAudio
    }

    func start() async {
        await switchTo(currentKind)
    }

    func switchTo(_ kind: AudioSourceKind) async {
        latestRequest += 1
        let request = latestRequest
        let source = makeSource(for: kind)
        source.onAudioBuffer = { [bufferPublisher] buffer, time in
            bufferPublisher.send((buffer, time))
        }

        do {
            // The old source plays on until the new one is ready, so a refusal never leaves the visuals dead.
            try await source.start()
            guard request == latestRequest else { return source.stop() }
            currentSource?.stop()
            currentSource = source
            currentKind = kind
            isRunning = true
            lastError = nil
            needsMicrophoneAccess = false
            UserDefaults.standard.set(kind.rawValue, forKey: "lastAudioSourceKind")
        } catch {
            print("[AudioSourceManager] switchTo(\(kind)) failed: \(error)")
            guard request == latestRequest else { return }
            if currentSource == nil, kind == .microphone { await switchTo(.systemAudio) }
            lastError = error.localizedDescription
            if case AudioSourceError.permissionDenied = error { needsMicrophoneAccess = true } else { needsMicrophoneAccess = false }
        }
    }

    func stop() {
        currentSource?.stop()
        currentSource = nil
        isRunning = false
    }

    private func makeSource(for kind: AudioSourceKind) -> AudioSource {
        switch kind {
        case .microphone:
            return MicrophoneSource()
        case .systemAudio:
            return SystemAudioTapSource()
        }
    }
}
