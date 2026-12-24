import SwiftUI

struct VisualizerView: View {
    @ObservedObject var viewModel: VisualizerViewModel

    var renderer: VisualizerRenderer?

    var body: some View {
        let active = renderer ?? viewModel.activeRenderer
        if let multiverse = active as? MultiverseRenderer {
            MultiverseView(viewModel: viewModel, renderer: multiverse)
        } else if let halo = active as? HaloPassRenderer {
            HaloPassView(viewModel: viewModel, renderer: halo).id(halo.id)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { _ in
                Canvas { context, size in
                    active.draw(
                        context: &context,
                        size: size,
                        state: viewModel.smoothedResult,
                        theme: viewModel.colorTheme
                    )
                }
                .background(Color.black)
            }
        }
    }
}
