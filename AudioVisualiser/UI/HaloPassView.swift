import AppKit
import Combine
import MetalPerformanceShaders
import SwiftUI

struct HaloPassView: NSViewRepresentable {
    let viewModel: VisualizerViewModel
    let renderer: HaloPassRenderer

    func makeNSView(context: Context) -> HaloPassSurface {
        HaloPassSurface(viewModel: viewModel, renderer: renderer)
    }

    func updateNSView(_ nsView: HaloPassSurface, context: Context) {}

    static func dismantleNSView(_ nsView: HaloPassSurface, coordinator: ()) {
        nsView.stop()
    }
}

/// Hands sizes, visibility and sound to the engine, which draws away from the main thread.
final class HaloPassSurface: NSView {
    private let engine: HaloPassEngine
    private let metalLayer = CAMetalLayer()
    private var subscriptions: Set<AnyCancellable> = []
    private var occlusion: AnyCancellable?

    init(viewModel: VisualizerViewModel, renderer: HaloPassRenderer) {
        engine = HaloPassEngine(renderer: renderer, layer: metalLayer)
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
        engine.start(link: displayLink(target: engine, selector: #selector(HaloPassEngine.tick(_:))))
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
        let refreshRate = window.screen?.maximumFramesPerSecond ?? 60
        engine.resize(to: CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded()),
                      refreshRate: PowerSource.shared.isOnBattery ? refreshRate / 2 : refreshRate)
    }
}

final class HaloPassEngine: NSObject, @unchecked Sendable {
    private let device = MTLCreateSystemDefaultDevice()
    private let layer: CAMetalLayer
    private let renderer: HaloPassRenderer
    private var queue: MTLCommandQueue?
    private var pipelines: [String: MTLRenderPipelineState] = [:]
    private var solidDepth: MTLDepthStencilState?
    private var glowDepth: MTLDepthStencilState?
    private var history: MTLTexture?
    private var targets: Targets?
    private static let portraitSize = 860
    private lazy var portrait: MTLTexture? = {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: Self.portraitSize, height: Self.portraitSize, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        return device?.makeTexture(descriptor: descriptor)
    }()
    private let inFlight = DispatchSemaphore(value: 2)

    // Written on the main thread, read on the drawing thread.
    private let lock = NSLock()
    private var state = AnalysisResult.empty
    private var theme = ColorTheme.spectrum
    private var size = CGSize.zero
    private var refreshRate = 60
    private var link: CADisplayLink?
    private var isVisible = true
    private var isAsleep = false

    private struct Targets {
        let samples, depth, scene, half, nearGlow, eighth, farGlow: MTLTexture
    }

    private static let sampleCount = 4

    init(renderer: HaloPassRenderer, layer: CAMetalLayer) {
        self.renderer = renderer
        self.layer = layer
        super.init()
        guard let device else { return }
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.isOpaque = true
        layer.contentsGravity = .resize
        queue = device.makeCommandQueue()
        do {
            let library = try device.makeLibrary(source: haloPassShaderSource + palaceShaderSource, options: nil)
            func pipeline(_ vertex: String, _ fragment: String, additive: Bool = false, layered: Bool = false,
                          format: MTLPixelFormat = .rgba16Float, inScene: Bool = true) throws -> MTLRenderPipelineState {
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: vertex)
                descriptor.fragmentFunction = library.makeFunction(name: fragment)
                let color = descriptor.colorAttachments[0]!
                color.pixelFormat = format
                if layered {
                    color.isBlendingEnabled = true
                    color.sourceRGBBlendFactor = .one
                    color.destinationRGBBlendFactor = .oneMinusSourceAlpha
                }
                if additive {
                    color.isBlendingEnabled = true
                    color.sourceRGBBlendFactor = .one
                    color.destinationRGBBlendFactor = .one
                }
                if inScene {
                    descriptor.rasterSampleCount = Self.sampleCount
                    descriptor.depthAttachmentPixelFormat = .depth32Float
                }
                return try device.makeRenderPipelineState(descriptor: descriptor)
            }
            pipelines = [
                "land": try pipeline("landVertex", "landFragment"),
                "ring": try pipeline("ringVertex", "ringFragment"),
                "bars": try pipeline("barVertex", "solidFragment", additive: true),
                "sun": try pipeline("sunVertex", "sunFragment", additive: true),
                "stars": try pipeline("starVertex", "pointFragment", additive: true),
                "burst": try pipeline("burstVertex", "pointFragment", additive: true),
                "tunnel": try pipeline("tunnelVertex", "tunnelFragment"),
                "rooms": try pipeline("roomVertex", "roomFragment"),
                "bridges": try pipeline("bridgeVertex", "roomFragment"),
                "abyss": try pipeline("abyssVertex", "abyssFragment", additive: true),
                "ravens": try pipeline("ravenVertex", "ravenFragment"),
                "lights": try pipeline("lightVertex", "lightFragment", additive: true),
                "wind": try pipeline("windVertex", "windFragment", additive: true),
                "runner": try pipeline("figureVertex", "figureFragment", layered: true),
                "portrait": try pipeline("portraitVertex", "figureFragment", inScene: false),
                "runnerClose": try pipeline("figureVertex", "portraitFragment", layered: true),
                "sparks": try pipeline("sparkVertex", "pointFragment", additive: true),
                "bright": try pipeline("screenVertex", "brightFragment", inScene: false),
                "composite": try pipeline("screenVertex", "compositeFragment", format: .bgra8Unorm, inScene: false)
            ]
        } catch {
            NSLog("Halo Pass shader failed: %@", "\(error)")
        }

        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .less
        depth.isDepthWriteEnabled = true
        solidDepth = device.makeDepthStencilState(descriptor: depth)
        depth.isDepthWriteEnabled = false
        glowDepth = device.makeDepthStencilState(descriptor: depth)

        let texture = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: HaloPassRenderer.bandCount, height: HaloPassRenderer.historyRows, mipmapped: false)
        history = device.makeTexture(descriptor: texture)
    }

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
        thread.name = "Halo Pass"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Only lets go of the link; its own thread ends it. Ending it here would wait for a frame that may be waiting for us.
    func stop() {
        lock.withLock { link = nil }
    }

    @objc func tick(_ link: CADisplayLink) {
        autoreleasepool { render(link) }
        lock.withLock { if isAsleep { link.isPaused = true } }
    }

    private func render(_ link: CADisplayLink) {
        let (state, theme, size, rate) = lock.withLock { (self.state, self.theme, self.size, Float(refreshRate)) }
        guard size.width > 1, lock.withLock({ self.link === link }) else { return }
        if link.preferredFrameRateRange.preferred != rate {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        }
        if layer.drawableSize != size { layer.drawableSize = size }
        if targets?.scene.width != Int(size.width) || targets?.scene.height != Int(size.height) {
            targets = makeTargets(width: Int(size.width), height: Int(size.height))
        }

        guard !pipelines.isEmpty, let device, let queue, let targets, let history,
              let buffer = queue.makeCommandBuffer() else { return }
        inFlight.wait()
        buffer.addCompletedHandler { [self] _ in inFlight.signal() }

        var frame = renderer.frame(size: size, state: state, theme: theme, now: link.targetTimestamp)
        history.replace(region: MTLRegionMake2D(0, 0, HaloPassRenderer.bandCount, HaloPassRenderer.historyRows),
                        mipmapLevel: 0, withBytes: frame.history, bytesPerRow: HaloPassRenderer.bandCount)

        drawScene(&frame, into: targets, history: history, buffer: buffer)

        fullScreen("bright", to: targets.half, textures: [targets.scene], buffer: buffer)
        MPSImageGaussianBlur(device: device, sigma: Float(targets.half.width) / 200)
            .encode(commandBuffer: buffer, sourceTexture: targets.half, destinationTexture: targets.nearGlow)
        MPSImageBilinearScale(device: device)
            .encode(commandBuffer: buffer, sourceTexture: targets.nearGlow, destinationTexture: targets.eighth)
        let wide = MPSImageGaussianBlur(device: device, sigma: Float(targets.eighth.width) / 18)
        wide.edgeMode = .clamp
        wide.encode(commandBuffer: buffer, sourceTexture: targets.eighth, destinationTexture: targets.farGlow)

        guard let drawable = layer.nextDrawable() else { return buffer.commit() }
        let screen = MTLRenderPassDescriptor()
        screen.colorAttachments[0].texture = drawable.texture
        screen.colorAttachments[0].loadAction = .dontCare
        screen.colorAttachments[0].storeAction = .store
        if let encoder = buffer.makeRenderCommandEncoder(descriptor: screen), let composite = pipelines["composite"] {
            encoder.setRenderPipelineState(composite)
            encoder.setFragmentBytes(&frame.post, length: MemoryLayout<HaloPassPost>.stride, index: 0)
            encoder.setFragmentTextures([targets.scene, targets.nearGlow, targets.farGlow], range: 0..<3)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
        }
        // Holding each frame for its full turn stops early and late ones alternating.
        buffer.present(drawable, afterMinimumDuration: 0.9 / Double(rate))
        buffer.commit()
    }

    /// Returns false when the runner is far enough away to be drawn straight into the scene.
    private func drawPortrait(_ frame: inout HaloPassFrame, buffer: MTLCommandBuffer) -> Bool {
        guard var palace = frame.palace?.shafts.first?.uniforms,
              frame.uniforms.pixelScale * 1.55 / palace.distance > Float(Self.portraitSize) / 4.7,
              let portrait, let pipeline = pipelines["portrait"] else { return false }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = portrait
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return false }
        encoder.setRenderPipelineState(pipeline)
        let length = MemoryLayout<HaloPassUniforms>.stride, palaceLength = MemoryLayout<PalaceUniforms>.stride
        encoder.setVertexBytes(&frame.uniforms, length: length, index: 0)
        encoder.setFragmentBytes(&frame.uniforms, length: length, index: 0)
        encoder.setVertexBytes(&palace, length: palaceLength, index: 2)
        encoder.setFragmentBytes(&palace, length: palaceLength, index: 2)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        encoder.endEncoding()
        return true
    }

    private func drawScene(_ frame: inout HaloPassFrame, into targets: Targets, history: MTLTexture, buffer: MTLCommandBuffer) {
        let isClose = drawPortrait(&frame, buffer: buffer)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = targets.samples
        pass.colorAttachments[0].resolveTexture = targets.scene
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        // The tunnel's far end opens onto light, the palace fades into its own haze, the ring stands in a dark sky.
        let haze = frame.uniforms.colorB * (0.05 + 0.08 * frame.uniforms.level + 0.07 * frame.uniforms.kick)
        let glow = frame.scene == .palace ? haze : frame.scene == .tunnel ? simd_mix(frame.uniforms.colorC, SIMD4(repeating: 1), SIMD4(repeating: 0.3)) * 1.6 : SIMD4(0.001, 0.0003, 0.003, 1)
        pass.colorAttachments[0].clearColor = MTLClearColor(red: Double(glow.x), green: Double(glow.y), blue: Double(glow.z), alpha: 1)
        pass.depthAttachment.texture = targets.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }

        let length = MemoryLayout<HaloPassUniforms>.stride
        encoder.setVertexBytes(&frame.uniforms, length: length, index: 0)
        encoder.setFragmentBytes(&frame.uniforms, length: length, index: 0)
        encoder.setVertexBytes(frame.bands, length: frame.bands.count * MemoryLayout<Float>.stride, index: 1)
        encoder.setVertexTexture(history, index: 0)

        // Nothing behind the cinema bars needs drawing.
        let hidden = Int((0.115 * Double(frame.post.bars) * Double(targets.scene.height)).rounded(.down))
        if hidden > 2 {
            encoder.setScissorRect(MTLScissorRect(x: 0, y: hidden - 2, width: targets.scene.width, height: targets.scene.height - 2 * (hidden - 2)))
        }

        func draw(_ name: String, _ vertices: Int, instances: Int = 1, type: MTLPrimitiveType = .triangle, glows: Bool = false) {
            guard let pipeline = pipelines[name], let depth = glows ? glowDepth : solidDepth else { return }
            encoder.setRenderPipelineState(pipeline)
            encoder.setDepthStencilState(depth)
            encoder.drawPrimitives(type: type, vertexStart: 0, vertexCount: vertices, instanceCount: instances)
        }

        switch frame.scene {
        case .tunnel:
            draw("tunnel", 361 * 2, instances: 420, type: .triangleStrip)
        case .ring:
            draw("land", 301 * 2, instances: 300, type: .triangleStrip)
            draw("ring", 221 * 2, instances: 20, type: .triangleStrip)
            draw("sun", 6, instances: 9, glows: true)
            draw("bars", 6, instances: 180, glows: true)
            draw("stars", 1600, type: .point, glows: true)
            if frame.uniforms.burst > 0 { draw("burst", 4000, type: .point, glows: true) }
        case .palace:
            guard let palace = frame.palace else { break }
            func use(_ shaft: PalaceFrame.Shaft) {
                var uniforms = shaft.uniforms
                encoder.setVertexBytes(&uniforms, length: MemoryLayout<PalaceUniforms>.stride, index: 2)
                encoder.setFragmentBytes(&uniforms, length: MemoryLayout<PalaceUniforms>.stride, index: 2)
                encoder.setVertexBytes(shaft.rooms, length: shaft.rooms.count * MemoryLayout<SIMD4<Float>>.stride, index: 3)
            }
            for shaft in palace.shafts {
                use(shaft)
                draw("rooms", 36, instances: shaft.rooms.count * PalaceMotion.parts)
                draw("bridges", 36, instances: PalaceMotion.levels * 24)
            }
            draw("ravens", 60, instances: 16)
            for shaft in palace.shafts {
                use(shaft)
                draw("abyss", 6, glows: true)
                draw("lights", 6, instances: 36 * 40, glows: true)
            }
            draw("wind", 6, instances: 700, glows: true)
            if isClose { encoder.setFragmentTexture(portrait, index: 0) }
            draw(isClose ? "runnerClose" : "runner", 6, glows: true)
            draw("sparks", 140, type: .point, glows: true)
        }
        encoder.endEncoding()
    }

    private func fullScreen(_ name: String, to target: MTLTexture, textures: [MTLTexture], buffer: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let pipeline = pipelines[name], let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTextures(textures, range: 0..<textures.count)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private func makeTargets(width: Int, height: Int) -> Targets? {
        guard let device else { return nil }
        func texture(_ format: MTLPixelFormat, _ divisor: Int, samples: Int = 1) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: max(1, width / divisor), height: max(1, height / divisor), mipmapped: false)
            descriptor.storageMode = .private
            if samples > 1 {
                descriptor.textureType = .type2DMultisample
                descriptor.sampleCount = samples
                descriptor.usage = .renderTarget
            } else {
                descriptor.usage = [.renderTarget, .shaderRead, .shaderWrite]
            }
            return device.makeTexture(descriptor: descriptor)
        }
        guard let samples = texture(.rgba16Float, 1, samples: Self.sampleCount),
              let depth = texture(.depth32Float, 1, samples: Self.sampleCount),
              let scene = texture(.rgba16Float, 1),
              let half = texture(.rgba16Float, 2),
              let nearGlow = texture(.rgba16Float, 2),
              let eighth = texture(.rgba16Float, 8),
              let farGlow = texture(.rgba16Float, 8) else { return nil }
        return Targets(samples: samples, depth: depth, scene: scene, half: half, nearGlow: nearGlow, eighth: eighth, farGlow: farGlow)
    }
}
