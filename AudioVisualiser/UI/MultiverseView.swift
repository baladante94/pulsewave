import Combine
import MetalKit
import SwiftUI

struct MultiverseView: NSViewRepresentable {
    let viewModel: VisualizerViewModel
    let renderer: MultiverseRenderer

    func makeCoordinator() -> Coordinator {
        Coordinator(viewModel: viewModel, renderer: renderer)
    }

    func makeNSView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: context.coordinator.device)
        view.autoResizeDrawable = false
        view.delegate = context.coordinator
        context.coordinator.follow(view)
        return view
    }

    func updateNSView(_ nsView: MTKView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        let device = MTLCreateSystemDefaultDevice()
        private let viewModel: VisualizerViewModel
        private let renderer: MultiverseRenderer
        private var queue: MTLCommandQueue?
        private var pipeline: MTLRenderPipelineState?
        private var subscriptions: Set<AnyCancellable> = []

        init(viewModel: VisualizerViewModel, renderer: MultiverseRenderer) {
            self.viewModel = viewModel
            self.renderer = renderer
            super.init()
            guard let device else { return }
            queue = device.makeCommandQueue()
            do {
                let library = try device.makeLibrary(source: multiverseShaderSource, options: nil)
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: "multiverseVertex")
                descriptor.fragmentFunction = library.makeFunction(name: "multiverseFragment")
                descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
                pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
            } catch {
                NSLog("Multiverse shader failed: %@", "\(error)")
            }
        }

        func follow(_ view: MTKView) {
            PowerSource.shared.$isOnBattery
                .sink { [weak view] in view?.preferredFramesPerSecond = $0 ? 30 : 60 }
                .store(in: &subscriptions)
            // While asleep the last frame stays up, drawn again only when the window changes size.
            viewModel.$isAsleep
                .sink { [weak view] asleep in
                    view?.enableSetNeedsDisplay = asleep
                    view?.isPaused = asleep
                }
                .store(in: &subscriptions)
        }

        nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        nonisolated func draw(in view: MTKView) {
            MainActor.assumeIsolated { render(in: view) }
        }

        private func render(in view: MTKView) {
            guard let window = view.window, window.occlusionState.contains(.visible),
                  view.bounds.width > 1, view.bounds.height > 1 else { return }

            // Capped below Retina resolution: the shader is per-pixel and the glow hides the difference.
            let scale = min(1, 1920 / view.bounds.width)
            let size = CGSize(width: (view.bounds.width * scale).rounded(), height: (view.bounds.height * scale).rounded())
            if view.drawableSize != size { view.drawableSize = size }

            guard let pipeline, let queue,
                  let pass = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable,
                  let buffer = queue.makeCommandBuffer(),
                  let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }

            let uniforms = renderer.uniforms(size: size, state: viewModel.smoothedResult, theme: viewModel.colorTheme, now: CACurrentMediaTime())
            encoder.setRenderPipelineState(pipeline)
            uniforms.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!, length: ($0.count + 15) / 16 * 16, index: 0) }
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            buffer.present(drawable)
            buffer.commit()
        }
    }
}
