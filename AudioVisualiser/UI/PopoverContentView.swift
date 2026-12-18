import AppKit
import SwiftUI

struct PopoverContentView: View {
    @ObservedObject var menuBarController: MenuBarController
    @ObservedObject var nowPlayingManager: NowPlayingManager
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        VStack(spacing: 10) {
            NowPlayingView(manager: nowPlayingManager)

            Button(settings.isShowRunning ? "Stop showing on displays" : "Start on displays") {
                menuBarController.toggleDisplayShowAndClosePopover()
            }
            .disabled(!settings.isShowRunning && !settings.hasAssignedDisplay)
            .frame(maxWidth: .infinity)

            HStack {
                Button("Main Window") {
                    menuBarController.showMainWindow()
                }
                Button("Full Screen") {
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
}
