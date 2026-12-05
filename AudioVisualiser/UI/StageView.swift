import SwiftUI

struct StageView: View {
    @ObservedObject var viewModel: VisualizerViewModel
    let nowPlaying: NowPlayingManager

    var body: some View {
        if viewModel.isLyricsEnabled {
            LyricsView(viewModel: viewModel, nowPlaying: nowPlaying)
        } else {
            VisualizerView(viewModel: viewModel)
        }
    }
}
