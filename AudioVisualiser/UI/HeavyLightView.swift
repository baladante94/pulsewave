import Metal
import SwiftUI

struct HeavyLightView: NSViewRepresentable {
    let viewModel: VisualizerViewModel
    let renderer: HeavyLightRenderer

    func makeNSView(context: Context) -> LookSurface {
        LookSurface(viewModel: viewModel) { HeavyLightEngine(renderer: renderer, layer: $0) }
    }

    func updateNSView(_ nsView: LookSurface, context: Context) {}

    static func dismantleNSView(_ nsView: LookSurface, coordinator: ()) {
        nsView.stop()
    }
}

final class HeavyLightEngine: LookEngine, @unchecked Sendable {
    private let renderer: HeavyLightRenderer
    private var queue: MTLCommandQueue?
    private var pipelines: [String: MTLRenderPipelineState] = [:]
    private var settle: MTLComputePipelineState?
    private var shape: MTLComputePipelineState?
    private var solidDepth: MTLDepthStencilState?
    private var glowDepth: MTLDepthStencilState?
    private var targets: Targets?

    private var silk: MTLTexture?
    private var shine: MTLTexture?
    private var silkIndex: MTLBuffer?
    private var grains: MTLBuffer?
    private var settled: [(shape: SIMD4<Float>, buffer: MTLBuffer)] = []

    private static let sampleCount = 4
    /// Must match `RINGS` and `SPOKES` in the shader.
    private static let rings = 440, spokes = 720
    /// The silk is drawn with every second ring and spoke; finer triangles only cost time.
    private static let coarse = 2
    private static let grainCount = 300_000
    private static let bloomLevels = 7

    private struct Targets {
        let samples, depth, scene: MTLTexture
        /// Each half the size of the one before.
        let bloom: [MTLTexture]
    }

    override var highestRate: Int { 60 }

    init(renderer: HeavyLightRenderer, layer: CAMetalLayer) {
        self.renderer = renderer
        super.init(layer: layer)
        guard let device else { return }
        queue = device.makeCommandQueue()
        do {
            let library = try device.makeLibrary(source: heavyLightShaderSource, options: nil)
            func pipeline(_ vertex: String, _ fragment: String, additive: Bool = false,
                          format: MTLPixelFormat = .rgba16Float, inScene: Bool = true) throws -> MTLRenderPipelineState {
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: vertex)
                descriptor.fragmentFunction = library.makeFunction(name: fragment)
                let color = descriptor.colorAttachments[0]!
                color.pixelFormat = format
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
                "dark": try pipeline("screenVertex", "darkFragment"),
                "silk": try pipeline("silkVertex", "silkFragment"),
                "pearls": try pipeline("pearlVertex", "pearlFragment"),
                "dust": try pipeline("dustVertex", "dustFragment", additive: true),
                "trails": try pipeline("trailVertex", "trailFragment", additive: true),
                "glow": try pipeline("glowVertex", "glowFragment", additive: true),
                "bright": try pipeline("screenVertex", "brightFragment", inScene: false),
                "half": try pipeline("screenVertex", "halfFragment", inScene: false),
                "double": try pipeline("screenVertex", "doubleFragment", additive: true, inScene: false),
                "film": try pipeline("screenVertex", "filmFragment", format: .bgra8Unorm, inScene: false)
            ]
            settle = try library.makeFunction(name: "settleDust").map(device.makeComputePipelineState)
            shape = try library.makeFunction(name: "shapeSilk").map(device.makeComputePipelineState)
        } catch {
            NSLog("Heavy Light shader failed: %@", "\(error)")
        }

        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .lessEqual
        depth.isDepthWriteEnabled = true
        solidDepth = device.makeDepthStencilState(descriptor: depth)
        depth.isDepthWriteEnabled = false
        glowDepth = device.makeDepthStencilState(descriptor: depth)
        makeSilk(on: device)
        makeDust(on: device)
    }

    private func makeSilk(on device: MTLDevice) {
        let rings = Self.rings, spokes = Self.spokes
        var index: [UInt32] = []
        for ring in stride(from: 0, to: rings, by: Self.coarse) {
            for spoke in stride(from: 0, to: spokes, by: Self.coarse) {
                let a = UInt32(ring * spokes + spoke), b = UInt32(ring * spokes + (spoke + Self.coarse) % spokes), row = UInt32(Self.coarse * spokes)
                index += [a, a + row, b, b, a + row, b + row]
            }
        }
        silkIndex = device.makeBuffer(bytes: index, length: index.count * 4)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: spokes, height: rings + 1, mipmapped: false)
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .private
        silk = device.makeTexture(descriptor: descriptor)
        descriptor.pixelFormat = .rgba16Float
        shine = device.makeTexture(descriptor: descriptor)
    }

    private func makeDust(on device: MTLDevice) {
        var seed: UInt64 = 11
        func next() -> Float {
            seed = seed * 16807 % 2147483647
            return Float(seed) / 2147483647
        }
        let dust = (0..<Self.grainCount).map { _ in SIMD4(next(), next(), next(), next()) }
        grains = device.makeBuffer(bytes: dust, length: dust.count * MemoryLayout<SIMD4<Float>>.stride)
        settled = (0..<2).compactMap { _ in
            device.makeBuffer(length: Self.grainCount * MemoryLayout<SIMD2<Float>>.stride, options: .storageModePrivate).map { (.zero, $0) }
        }
    }

    override func render(state: AnalysisResult, theme: ColorTheme, size: CGSize, rate: Float, now: CFTimeInterval) {
        guard !pipelines.isEmpty, let queue, let buffer = queue.makeCommandBuffer() else { return }
        inFlight.wait()
        buffer.addCompletedHandler { [self] _ in inFlight.signal() }
        let drawable = encode(state: state, theme: theme, size: size, now: now, into: buffer) { self.layer.nextDrawable() }
        if let drawable { buffer.present(drawable, afterMinimumDuration: 0.9 / Double(rate)) }
        buffer.commit()
    }

    /// The screen is only asked for once everything else is under way, so it is held for as short as possible.
    func encode(state: AnalysisResult, theme: ColorTheme, size: CGSize, now: CFTimeInterval, into buffer: MTLCommandBuffer,
                screen: () -> CAMetalDrawable?) -> CAMetalDrawable? {
        guard let scene = encodeScene(state: state, theme: theme, size: size, now: now, into: buffer), let drawable = screen() else { return nil }
        finish(scene, to: drawable.texture, buffer: buffer)
        return drawable
    }

    func encodeScene(state: AnalysisResult, theme: ColorTheme, size: CGSize, now: CFTimeInterval, into buffer: MTLCommandBuffer) -> HeavyLightUniforms? {
        if targets?.scene.width != Int(size.width) || targets?.scene.height != Int(size.height) {
            targets = makeTargets(width: Int(size.width), height: Int(size.height))
        }
        guard let targets, settled.count == 2 else { return nil }
        var frame = renderer.frame(size: size, state: state, theme: theme, now: now)
        if frame.uniforms.burst.x >= 0 { settleDust(frame.uniforms, buffer: buffer) }
        shapeSilk(&frame, buffer: buffer)
        drawScene(&frame, into: targets, buffer: buffer)

        fullScreen("bright", from: targets.scene, to: targets.bloom[0], buffer: buffer)
        for level in 1..<targets.bloom.count {
            fullScreen("half", from: targets.bloom[level - 1], to: targets.bloom[level], buffer: buffer)
        }
        for level in stride(from: targets.bloom.count - 1, to: 0, by: -1) {
            fullScreen("double", from: targets.bloom[level], to: targets.bloom[level - 1], adds: true, buffer: buffer)
        }
        return frame.uniforms
    }

    func finish(_ uniforms: HeavyLightUniforms, to texture: MTLTexture, buffer: MTLCommandBuffer) {
        guard let targets else { return }
        var uniforms = uniforms
        fullScreen("film", from: targets.scene, to: texture, buffer: buffer) { encoder in
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<HeavyLightUniforms>.stride, index: 0)
            encoder.setFragmentTexture(targets.bloom[0], index: 1)
        }
    }

    /// Works out where every grain lands, only when a new flower comes up.
    private func settleDust(_ uniforms: HeavyLightUniforms, buffer: MTLCommandBuffer) {
        if settled[0].shape != uniforms.flowerA, settled[1].shape == uniforms.flowerA { settled.swapAt(0, 1) }
        for (index, shape) in [uniforms.flowerA, uniforms.flowerB].enumerated() where settled[index].shape != shape {
            guard let settle, let encoder = buffer.makeComputeCommandEncoder() else { return }
            settled[index].shape = shape
            var shape = shape
            encoder.setComputePipelineState(settle)
            encoder.setBuffer(grains, offset: 0, index: 0)
            encoder.setBuffer(settled[index].buffer, offset: 0, index: 1)
            encoder.setBytes(&shape, length: MemoryLayout<SIMD4<Float>>.stride, index: 2)
            encoder.dispatchThreadgroups(MTLSize(width: (Self.grainCount + 255) / 256, height: 1, depth: 1),
                                         threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
            encoder.endEncoding()
        }
    }

    private func shapeSilk(_ frame: inout HeavyLightFrame, buffer: MTLCommandBuffer) {
        guard let shape, let encoder = buffer.makeComputeCommandEncoder() else { return }
        let vector = MemoryLayout<SIMD4<Float>>.stride
        encoder.setComputePipelineState(shape)
        encoder.setTexture(silk, index: 0)
        encoder.setTexture(shine, index: 1)
        encoder.setBytes(&frame.uniforms, length: MemoryLayout<HeavyLightUniforms>.stride, index: 0)
        encoder.setBytes(frame.hits, length: frame.hits.count * vector, index: 1)
        encoder.setBytes(frame.lights, length: frame.lights.count * vector, index: 2)
        encoder.dispatchThreadgroups(MTLSize(width: (Self.spokes + 15) / 16, height: Self.rings / 16 + 1, depth: 1),
                                     threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        encoder.endEncoding()
    }

    private func drawScene(_ frame: inout HeavyLightFrame, into targets: Targets, buffer: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = targets.samples
        pass.colorAttachments[0].resolveTexture = targets.scene
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = targets.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        guard let silkIndex, let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }

        let length = MemoryLayout<HeavyLightUniforms>.stride, vector = MemoryLayout<SIMD4<Float>>.stride
        encoder.setVertexBytes(&frame.uniforms, length: length, index: 0)
        encoder.setFragmentBytes(&frame.uniforms, length: length, index: 0)
        encoder.setVertexBytes(frame.hits, length: frame.hits.count * vector, index: 1)
        encoder.setVertexBytes(frame.lights, length: frame.lights.count * vector, index: 2)
        encoder.setFragmentBytes(frame.lights, length: frame.lights.count * vector, index: 2)

        func use(_ name: String, glows: Bool) {
            encoder.setRenderPipelineState(pipelines[name]!)
            encoder.setDepthStencilState(glows ? glowDepth : solidDepth)
        }
        use("dark", glows: true)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        use("silk", glows: false)
        encoder.setVertexTexture(silk, index: 0)
        encoder.setVertexTexture(shine, index: 1)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: silkIndex.length / 4, indexType: .uint32, indexBuffer: silkIndex, indexBufferOffset: 0)
        use("pearls", glows: false)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 7)
        use("dust", glows: true)
        encoder.setVertexBuffer(grains, offset: 0, index: 3)
        encoder.setVertexBuffer(settled[0].buffer, offset: 0, index: 4)
        encoder.setVertexBuffer(settled[1].buffer, offset: 0, index: 5)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Self.grainCount)
        if !frame.trail.isEmpty, let trail = device?.makeBuffer(bytes: frame.trail, length: frame.trail.count * vector) {
            use("trails", glows: true)
            encoder.setVertexBuffer(trail, offset: 0, index: 3)
            for strip in frame.trailStarts { encoder.drawPrimitives(type: .triangleStrip, vertexStart: strip.first, vertexCount: strip.count) }
        }
        use("glow", glows: true)
        encoder.setDepthStencilState(nil)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 7)
        encoder.endEncoding()
    }

    private func fullScreen(_ name: String, from source: MTLTexture, to target: MTLTexture, adds: Bool = false, buffer: MTLCommandBuffer,
                            setUp: (MTLRenderCommandEncoder) -> Void = { _ in }) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = adds ? .load : .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let pipeline = pipelines[name], let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(source, index: 0)
        setUp(encoder)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private func makeTargets(width: Int, height: Int) -> Targets? {
        guard let device else { return nil }
        func texture(_ format: MTLPixelFormat, divisor: Int = 1, samples: Int = 1) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: max(2, width / divisor), height: max(2, height / divisor), mipmapped: false)
            descriptor.storageMode = .private
            descriptor.usage = samples > 1 ? .renderTarget : [.renderTarget, .shaderRead]
            if samples > 1 {
                descriptor.textureType = .type2DMultisample
                descriptor.sampleCount = samples
                if device.supportsFamily(.apple1) { descriptor.storageMode = .memoryless }
            }
            return device.makeTexture(descriptor: descriptor)
        }
        let bloom = (1...Self.bloomLevels).compactMap { texture(.rgba16Float, divisor: 1 << $0) }
        guard bloom.count == Self.bloomLevels,
              let samples = texture(.rgba16Float, samples: Self.sampleCount),
              let depth = texture(.depth32Float, samples: Self.sampleCount),
              let scene = texture(.rgba16Float) else { return nil }
        return Targets(samples: samples, depth: depth, scene: scene, bloom: bloom)
    }
}
