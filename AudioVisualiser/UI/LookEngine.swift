import AppKit
import Combine
import Metal
import QuartzCore

/// Hands sizes, visibility and sound to the engine, which draws away from the main thread.
final class LookSurface: NSView {
    private let engine: LookEngine
    private let metalLayer = CAMetalLayer()
    private var subscriptions: Set<AnyCancellable> = []
    private var occlusion: AnyCancellable?

    init(viewModel: VisualizerViewModel, makeEngine: (CAMetalLayer) -> LookEngine) {
        engine = makeEngine(metalLayer)
        super.init(frame: .zero)
        wantsLayer = true
        viewModel.results.combineLatest(viewModel.$colorTheme)
            .sink { [engine] state, theme in engine.update(state: state, theme: theme) }
            .store(in: &subscriptions)
        viewModel.$isAsleep
            .sink { [engine] asleep in engine.setAsleep(asleep) }
            .store(in: &subscriptions)
        PowerSource.shared.$isOnBattery
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.resize() }
            .store(in: &subscriptions)
    }

    required init?(coder: NSCoder) { nil }

    override func makeBackingLayer() -> CALayer { metalLayer }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return stop() }
        engine.start(link: displayLink(target: engine, selector: #selector(LookEngine.tick(_:))))
        occlusion = NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification, object: window)
            .sink { [engine] _ in engine.setVisible(window.occlusionState.contains(.visible)) }
        resize()
    }

    override func layout() {
        super.layout()
        resize()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        resize()
    }

    func stop() {
        occlusion = nil
        engine.stop()
    }

    private func resize() {
        guard let window, bounds.width > 1, bounds.height > 1 else { return }
        // Capped below Retina resolution: the glow hides the difference and large screens stay smooth.
        let scale = min(window.backingScaleFactor, 1920 / bounds.width)
        // Frames have to fall evenly on the screen's own, so a heavy look takes every second or third one.
        let screenRate = window.screen?.maximumFramesPerSecond ?? 60
        let refreshRate = screenRate / max(1, Int((Double(screenRate) / Double(engine.highestRate) / 1.3).rounded(.up)))
        engine.resize(to: CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded()),
                      refreshRate: PowerSource.shared.isOnBattery ? refreshRate / 2 : refreshRate)
    }
}

/// Draws a look on its own thread, in step with the screen. Each look adds its own `render`.
class LookEngine: NSObject, @unchecked Sendable {
    let device = MTLCreateSystemDefaultDevice()
    let layer: CAMetalLayer
    let inFlight = DispatchSemaphore(value: 2)

    // Written on the main thread, read on the drawing thread.
    private let lock = NSLock()
    private var state = AnalysisResult.empty
    private var theme = ColorTheme.spectrum
    private var size = CGSize.zero
    private var refreshRate = 60
    private var link: CADisplayLink?
    private var isVisible = true
    private var isAsleep = false

    /// Roughly the most frames a second the look is worth drawing.
    var highestRate: Int { 240 }

    init(layer: CAMetalLayer) {
        self.layer = layer
        super.init()
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.isOpaque = true
        layer.contentsGravity = .resize
    }

    func render(state: AnalysisResult, theme: ColorTheme, size: CGSize, rate: Float, now: CFTimeInterval) {}

    func update(state: AnalysisResult, theme: ColorTheme) {
        lock.withLock {
            self.state = state
            self.theme = theme
        }
    }

    func resize(to size: CGSize, refreshRate: Int) {
        lock.withLock {
            self.size = size
            self.refreshRate = refreshRate
            link?.isPaused = !isVisible
        }
    }

    func setVisible(_ visible: Bool) {
        lock.withLock {
            isVisible = visible
            link?.isPaused = !visible
        }
    }

    /// Asleep, each frame pauses the link behind it, so a new size still gets its one frame.
    func setAsleep(_ asleep: Bool) {
        lock.withLock {
            isAsleep = asleep
            if !asleep { link?.isPaused = !isVisible }
        }
    }

    func start(link: CADisplayLink) {
        stop()
        lock.withLock { self.link = link }
        let thread = Thread {
            link.add(to: .current, forMode: .default)
            while !Thread.current.isCancelled, self.lock.withLock({ self.link === link }) {
                autoreleasepool { _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.5)) }
            }
            link.invalidate()
        }
        thread.name = "Look"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Only lets go of the link; its own thread ends it. Ending it here would wait for a frame that may be waiting for us.
    func stop() {
        lock.withLock { link = nil }
    }

    @objc func tick(_ link: CADisplayLink) {
        autoreleasepool { prepare(link) }
        lock.withLock { if isAsleep { link.isPaused = true } }
    }

    private func prepare(_ link: CADisplayLink) {
        let (state, theme, size, rate) = lock.withLock { (self.state, self.theme, self.size, Float(refreshRate)) }
        guard size.width > 1, lock.withLock({ self.link === link }) else { return }
        if link.preferredFrameRateRange.preferred != rate {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        }
        if layer.drawableSize != size { layer.drawableSize = size }
        render(state: state, theme: theme, size: size, rate: rate, now: link.targetTimestamp)
    }
}
