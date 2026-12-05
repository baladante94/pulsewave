import SwiftUI

struct ContentView: View {
    @ObservedObject var viewModel: VisualizerViewModel
    let audioSourceManager: AudioSourceManager
    let menuBarController: MenuBarController
    let nowPlayingManager: NowPlayingManager

    var body: some View {
        HStack(spacing: 0) {
            if viewModel.isSidebarOpen {
                SidebarView(
                    viewModel: viewModel,
                    audioSourceManager: audioSourceManager,
                    menuBarController: menuBarController,
                    nowPlayingManager: nowPlayingManager
                )
                .transition(.move(edge: .leading))
            }

            StageView(viewModel: viewModel, nowPlaying: nowPlayingManager)
                .overlay(alignment: .topLeading) {
                    // Full screen stays clean; S still brings the sidebar back there.
                    if !viewModel.isSidebarOpen && !viewModel.isMainWindowFullScreen {
                        SidebarToggle(isOpen: false, action: viewModel.toggleSidebar)
                            .foregroundStyle(.white)
                            .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 7))
                            .padding(12)
                    }
                }
        }
        .animation(.easeInOut(duration: 0.22), value: viewModel.isSidebarOpen)
    }
}
