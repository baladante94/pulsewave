import Combine
import CoreGraphics
import Foundation

@MainActor
final class VisualizerViewModel: ObservableObject {
    /// Not published: every view reads it as it draws, and publishing would rebuild the whole window with each sound.
    let results = CurrentValueSubject<AnalysisResult, Never>(.empty)
    var smoothedResult: AnalysisResult { results.value }
    /// True once it has been quiet long enough for everything to stop drawing.
    @Published private(set) var isAsleep = false
    @Published var activeRenderer: VisualizerRenderer {
        didSet { UserDefaults.standard.set(activeRenderer.id, forKey: "activeVisualizer") }
    }
    @Published var colorTheme: ColorTheme {
        didSet {
            UserDefaults.standard.set(colorTheme.rawValue, forKey: "appColorTheme")
        }
    }

    @Published var isBorderEnabled = UserDefaults.standard.bool(forKey: "screenBorderEnabled") {
        didSet { UserDefaults.standard.set(isBorderEnabled, forKey: "screenBorderEnabled") }
    }
    @Published var borderThickness = (UserDefaults.standard.object(forKey: "screenBorderThickness") as? Double) ?? 2 {
        didSet { UserDefaults.standard.set(borderThickness, forKey: "screenBorderThickness") }
    }

    @Published var isLyricsEnabled = UserDefaults.standard.bool(forKey: "lyricsModeEnabled") {
        didSet { UserDefaults.standard.set(isLyricsEnabled, forKey: "lyricsModeEnabled") }
    }
    @Published var lyricsScript = LyricsScript(rawValue: UserDefaults.standard.string(forKey: "lyricsScript") ?? "") ?? .native {
        didSet { UserDefaults.standard.set(lyricsScript.rawValue, forKey: "lyricsScript") }
    }
    /// Seconds the lyrics run ahead of the player, to make up for slow headphones or odd timings.
    @Published var lyricsOffset = UserDefaults.standard.double(forKey: "lyricsOffset") {
        didSet { UserDefaults.standard.set(lyricsOffset, forKey: "lyricsOffset") }
    }

    static var savedSidebarOpen: Bool { (UserDefaults.standard.object(forKey: "sidebarOpen") as? Bool) ?? true }
    @Published var isSidebarOpen = VisualizerViewModel.savedSidebarOpen
    @Published var isMainWindowFullScreen = false

    /// Opening the sidebar over full screen is a passing peek, so only the windowed choice is saved.
    func toggleSidebar() {
        isSidebarOpen.toggle()
        if !isMainWindowFullScreen { UserDefaults.standard.set(isSidebarOpen, forKey: "sidebarOpen") }
    }

    static let albumColors = "album"
    /// Either `albumColors` or a `ColorTheme` raw value.
    @Published var borderColors = UserDefaults.standard.string(forKey: "screenBorderColors") ?? VisualizerViewModel.albumColors {
        didSet { UserDefaults.standard.set(borderColors, forKey: "screenBorderColors") }
    }
    @Published var borderStyle = BorderStyle(rawValue: UserDefaults.standard.string(forKey: "screenBorderStyle") ?? "") ?? .ribbon {
        didSet { UserDefaults.standard.set(borderStyle.rawValue, forKey: "screenBorderStyle") }
    }

    let audioSourceManager: AudioSourceManager
    let availableRenderers = VisualizerViewModel.makeRenderers()

    /// Renderers keep animation state, so every display that draws needs a set of its own.
    static func makeRenderers() -> [VisualizerRenderer] {
        [
            MultiverseRenderer(),
            HaloPassRenderer(),
            HaloPassRenderer(scene: .tunnel),
            HaloPassRenderer(scene: .palace),
            HeavyLightRenderer(),
            TrippyRenderer(),
            SpectrumBarsRenderer(),
            SpectrumBarsRenderer(showsPeaks: true),
            MirrorBarsRenderer(),
            RadialPulseRenderer(),
            WaveformRibbonRenderer(),
            DotGridRenderer(),
            VinylDeckRenderer(),
            KolamRenderer(),
            RidgelineRenderer(),
            LanternRenderer()
        ]
    }

    private let analyzer = AudioAnalyzer()
    private let beatDetector = BeatDetector()
    private let snareDetector = BeatDetector(k: 1.8, refractoryPeriod: 0.18, minimumFlux: 0.55)
    private var snarePulse: Float = 0
    private var melody: Float = 0
    private var slowMid: Float = 0
    private var displayedBands: [Float] = []
    private var bufferSubscription: AnyCancellable?
    private var wasSilent = false
    private var isResting = false
    private var lastSound = ProcessInfo.processInfo.systemUptime
    private var restTimer: Timer?
    private var wakeUps: Set<AnyCancellable> = []
    private var previousRaw: [Float] = []
    private var beatPulse: Float = 0
    private var phase: Double = 0
    private var delayed = FrameDelay<AnalysisResult>()
    private var sinceLatency = 0

    init(audioSourceManager: AudioSourceManager) {
        self.audioSourceManager = audioSourceManager
        let storedRenderer = UserDefaults.standard.string(forKey: "activeVisualizer")
        self.activeRenderer = availableRenderers.first { $0.id == storedRenderer } ?? availableRenderers[0]
        let storedTheme = UserDefaults.standard.string(forKey: "appColorTheme")
        self.colorTheme = ColorTheme(rawValue: storedTheme ?? "") ?? .spectrum

        analyzer.onResult = { [weak self] result in
            self?.handle(result)
        }
        bufferSubscription = audioSourceManager.bufferPublisher.sink { [weak self] buffer, time in
            self?.analyzer.process(buffer: buffer, time: time)
        }

        restTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.restIfQuiet() }
        }
        // A new look or setting should be seen moving, even with nothing playing.
        let changes: [AnyPublisher<Void, Never>] = [
            $activeRenderer.map { _ in () }.eraseToAnyPublisher(),
            $colorTheme.map { _ in () }.eraseToAnyPublisher(),
            $borderStyle.map { _ in () }.eraseToAnyPublisher(),
            $borderColors.map { _ in () }.eraseToAnyPublisher(),
            $isBorderEnabled.map { _ in () }.eraseToAnyPublisher(),
            $isLyricsEnabled.map { _ in () }.eraseToAnyPublisher(),
            $isMainWindowFullScreen.map { _ in () }.eraseToAnyPublisher(),
            AppSettings.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher()
        ]
        Publishers.MergeMany(changes)
            .sink { [weak self] in self?.wake() }
            .store(in: &wakeUps)
    }

    private func wake() {
        lastSound = ProcessInfo.processInfo.systemUptime
        if isResting {
            isResting = false
            results.value.isResting = false
        }
        if isAsleep { isAsleep = false }
    }

    /// The looks glide to a stop first, then drawing stops altogether.
    private func restIfQuiet() {
        let quietFor = ProcessInfo.processInfo.systemUptime - lastSound
        if quietFor > 4, !isResting {
            isResting = true
            results.value.isResting = true
        }
        if quietFor > 8, !isAsleep { isAsleep = true }
    }

    func selectRenderer(id: String) {
        guard let renderer = availableRenderers.first(where: { $0.id == id }) else { return }
        activeRenderer = renderer
    }

    /// A fresh look and lyric style, never the one just shown.
    func shuffleLook() {
        activeRenderer = availableRenderers.filter { $0.id != activeRenderer.id }.randomElement() ?? activeRenderer
        let settings = AppSettings.shared
        settings.lyricStyle = LyricStyle.allCases.filter { $0 != settings.lyricStyle }.randomElement() ?? settings.lyricStyle
    }

    private func handle(_ result: AnalysisResult) {
        let raw = result.spectrumBands
        if displayedBands.count != raw.count {
            displayedBands = raw
            previousRaw = raw
        }

        for i in displayedBands.indices {
            let target = raw[i]
            if target > displayedBands[i] {
                displayedBands[i] += (target - displayedBands[i]) * 0.8
            } else {
                displayedBands[i] = max(target, displayedBands[i] * 0.88)
            }
        }

        let bassEnd = min(10, raw.count)
        var flux: Float = 0
        for i in 0..<bassEnd {
            flux += max(0, raw[i] - previousRaw[i])
        }
        // Claps, snares and slaps show up as sudden jumps from roughly 1 kHz to 12 kHz.
        var highFlux: Float = 0
        for i in min(16, raw.count)..<min(26, raw.count) {
            highFlux += max(0, raw[i] - previousRaw[i])
        }
        previousRaw = raw

        let (isBeat, intensity) = beatDetector.detect(flux: flux, at: ProcessInfo.processInfo.systemUptime)
        beatPulse *= 0.87
        if isBeat { beatPulse = max(beatPulse, 0.55 + 0.45 * intensity) }

        let n = displayedBands.count
        let bassAvg = displayedBands[0..<min(10, n)].reduce(0, +) / Float(max(1, min(10, n)))
        let midAvg = n > 10 ? displayedBands[10..<min(20, n)].reduce(0, +) / Float(min(20, n) - 10) : 0
        let trebleAvg = n > 20 ? displayedBands[20..<n].reduce(0, +) / Float(n - 20) : 0
        let level = (bassAvg + midAvg + trebleAvg) / 3
        let (isSnare, snareIntensity) = snareDetector.detect(flux: highFlux, at: ProcessInfo.processInfo.systemUptime)
        snarePulse *= 0.85
        if isSnare { snarePulse = max(snarePulse, 0.55 + 0.45 * snareIntensity) }

        // Vocals and lead lines: how far the 300 Hz to 2 kHz range swells above its own recent level.
        let voiceBands = displayedBands[min(11, n)..<min(20, n)]
        let voice = voiceBands.reduce(0, +) / Float(max(1, voiceBands.count))
        slowMid += (voice - slowMid) * 0.02
        let swell = min(1, max(0, (voice - slowMid) * 4 + voice * 0.35))
        melody += (swell - melody) * (swell > melody ? 0.35 : 0.08)

        phase += 0.004 + Double(level) * 0.03 + Double(beatPulse) * 0.025

        var smoothed = result
        smoothed.spectrumBands = displayedBands
        smoothed.isBeat = isBeat
        smoothed.beatIntensity = intensity
        smoothed.bass = bassAvg
        smoothed.mid = midAvg
        smoothed.treble = trebleAvg
        smoothed.beatPulse = beatPulse
        smoothed.phase = phase
        smoothed.snarePulse = snarePulse
        smoothed.melody = melody
        let output = OutputDelay.shared
        if sinceLatency == 0 { output.refresh() }
        sinceLatency = (sinceLatency + 1) % 200
        smoothed.beatClock?.anchor += output.beatShift

        let isQuiet = !isBeat && beatPulse < 0.03 && snarePulse < 0.03 && (displayedBands.max() ?? 0) < 0.03
        if !isQuiet { wake() }
        smoothed.isResting = isResting

        // Nothing changes any more once audio has fully decayed to silence and stayed there.
        let isSilent = !isBeat && beatPulse < 0.01 && snarePulse < 0.01 && melody < 0.01 && displayedBands.allSatisfy { $0 < 0.01 }
        if isSilent && wasSilent {
            return
        }
        wasSilent = isSilent

        // The microphone hears the room, so its sound is never ahead of the listener.
        let hold = audioSourceManager.currentKind == .systemAudio ? output.seconds : 0
        delayed.add(smoothed, due: ProcessInfo.processInfo.systemUptime + hold)
        showDueFrames()
        if hold > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + hold) { [weak self] in self?.showDueFrames() }
        }
    }

    private func showDueFrames() {
        for frame in delayed.take(at: ProcessInfo.processInfo.systemUptime) { results.value = frame }
    }
}
