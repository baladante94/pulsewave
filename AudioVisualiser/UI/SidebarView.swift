import SwiftUI

struct SidebarView: View {
    static let width: CGFloat = 300

    @ObservedObject var viewModel: VisualizerViewModel
    @ObservedObject var audioSourceManager: AudioSourceManager
    @ObservedObject var menuBarController: MenuBarController
    @ObservedObject var nowPlayingManager: NowPlayingManager

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Controls")
                    .font(.headline)
                Spacer()
                SidebarToggle(isOpen: true, action: viewModel.toggleSidebar)
            }
            .padding([.horizontal, .top], 14)
            .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    NowPlayingView(manager: nowPlayingManager)

                    ControlsPanel(
                        sourceKind: audioSourceManager.currentKind,
                        activeRendererID: viewModel.activeRenderer.id,
                        colorTheme: viewModel.colorTheme,
                        lastError: audioSourceManager.lastError,
                        isMenuBarEnabled: menuBarController.isEnabled,
                        menuBarSize: menuBarController.size,
                        menuBarColorTheme: menuBarController.colorTheme,
                        isBorderEnabled: viewModel.isBorderEnabled,
                        borderThickness: viewModel.borderThickness,
                        borderStyle: viewModel.borderStyle,
                        borderColors: viewModel.borderColors,
                        isLyricsEnabled: viewModel.isLyricsEnabled,
                        lyricsOffset: viewModel.lyricsOffset,
                        lyricsScript: viewModel.lyricsScript,
                        showsHeadings: true,
                        renderers: viewModel.availableRenderers,
                        sourceBinding: sourceBinding,
                        rendererBinding: rendererBinding,
                        colorThemeBinding: $viewModel.colorTheme,
                        menuBarEnabledBinding: $menuBarController.isEnabled,
                        menuBarSizeBinding: $menuBarController.size,
                        menuBarColorThemeBinding: $menuBarController.colorTheme,
                        borderEnabledBinding: $viewModel.isBorderEnabled,
                        borderThicknessBinding: $viewModel.borderThickness,
                        borderStyleBinding: $viewModel.borderStyle,
                        borderColorsBinding: $viewModel.borderColors,
                        lyricsEnabledBinding: $viewModel.isLyricsEnabled,
                        lyricsOffsetBinding: $viewModel.lyricsOffset,
                        lyricsScriptBinding: $viewModel.lyricsScript
                    )
                    .equatable()

                    MacControls(viewModel: viewModel)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }

            Divider()
            Text("S sidebar  ·  L lyrics  ·  F full screen  ·  Esc exit")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
        .frame(width: Self.width)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var sourceBinding: Binding<AudioSourceKind> {
        Binding(
            get: { audioSourceManager.currentKind },
            set: { newValue in
                Task { await audioSourceManager.switchTo(newValue) }
            }
        )
    }

    private var rendererBinding: Binding<String> {
        Binding(
            get: { viewModel.activeRenderer.id },
            set: { newValue in viewModel.selectRenderer(id: newValue) }
        )
    }
}

struct SidebarToggle: View {
    let isOpen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "sidebar.left")
                .font(.system(size: 14, weight: .medium))
                .frame(width: 30, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isOpen ? "Hide controls (S)" : "Show controls (S)")
        .accessibilityLabel(isOpen ? "Hide controls" : "Show controls")
    }
}
