import SwiftUI

struct VisualizerView: View {
    @ObservedObject var viewModel: VisualizerViewModel
    @ObservedObject private var power = PowerSource.shared

    var renderer: VisualizerRenderer?

    var body: some View {
        let active = renderer ?? viewModel.activeRenderer
        if let multiverse = active as? MultiverseRenderer {
            MultiverseView(viewModel: viewModel, renderer: multiverse)
        } else if let halo = active as? HaloPassRenderer {
            HaloPassView(viewModel: viewModel, renderer: halo).id(halo.id)
        } else if let heavy = active as? HeavyLightRenderer {
            HeavyLightView(viewModel: viewModel, renderer: heavy)
        } else {
            let theme = viewModel.colorTheme
            TimelineView(.animation(minimumInterval: power.isOnBattery ? 1.0 / 20.0 : 1.0 / 30.0, paused: viewModel.isAsleep)) { timeline in
                Canvas { context, size in
                    // Without the date in it, the drawing counts as unchanged and is skipped.
                    _ = timeline.date
                    active.draw(
                        context: &context,
                        size: size,
                        state: viewModel.smoothedResult,
                        theme: theme
                    )
                }
                .background(Color.black)
            }
        }
    }
}
