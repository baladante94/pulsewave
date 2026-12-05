import AppKit
import SwiftUI

struct PopoverContentView: View {
    @ObservedObject var viewModel: VisualizerViewModel
    @ObservedObject var audioSourceManager: AudioSourceManager
    @ObservedObject var menuBarController: MenuBarController
    @ObservedObject var nowPlayingManager: NowPlayingManager

    var body: some View {
        VStack(spacing: 10) {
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
                showsHeadings: false,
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

            HStack {
                Button("Open Main Window") {
                    menuBarController.showMainWindow()
                }
                Button("Open Full Screen") {
                    menuBarController.openFullScreenAndClosePopover()
                }
            }
            .frame(maxWidth: .infinity)

            Button("Quit Pulsewave") {
                NSApp.terminate(nil)
            }
            .foregroundStyle(.red)
        }
        .padding(12)
        .frame(width: 280)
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
