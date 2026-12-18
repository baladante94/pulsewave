import SwiftUI

struct StageView: View {
    @ObservedObject var viewModel: VisualizerViewModel
    let nowPlaying: NowPlayingManager

    var body: some View {
        Group {
            if viewModel.isLyricsEnabled {
                LyricsView(viewModel: viewModel, nowPlaying: nowPlaying)
            } else {
                VisualizerView(viewModel: viewModel)
            }
        }
        .musicBar(nowPlaying, exitTitle: "Full screen (F)", exitSymbol: "arrow.up.left.and.arrow.down.right") {
            NSApp.keyWindow?.toggleFullScreen(nil)
        }
    }
}
