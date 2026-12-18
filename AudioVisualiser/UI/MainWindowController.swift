import AppKit
import SwiftUI

@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate {
    private let onVisibilityChange: (Bool) -> Void
    private var keyMonitor: Any?
    private let viewModel: VisualizerViewModel
    private let nowPlaying: NowPlayingManager

    init(
        viewModel: VisualizerViewModel,
        audioSourceManager: AudioSourceManager,
        menuBarController: MenuBarController,
        nowPlayingManager: NowPlayingManager,
        onVisibilityChange: @escaping (Bool) -> Void
    ) {
        self.onVisibilityChange = onVisibilityChange
        self.viewModel = viewModel
        self.nowPlaying = nowPlayingManager
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Pulsewave"
        window.center()
        window.minSize = NSSize(width: 640, height: 420)
        window.contentView = NSHostingView(
            rootView: ContentView(
                viewModel: viewModel,
                audioSourceManager: audioSourceManager,
                menuBarController: menuBarController,
                nowPlayingManager: nowPlayingManager
            )
        )
        window.isReleasedWhenClosed = false

        super.init(window: window)
        window.delegate = self
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.handleShortcut(event) ?? false } ? nil : event
        }
    }

    /// F goes full screen, or onto the displays when some are set up, and Esc comes back. L toggles lyrics, S the
    /// sidebar, Space and the arrows drive the player. All only while the main window has the keyboard.
    private func handleShortcut(_ event: NSEvent) -> Bool {
        guard let window, event.window === window,
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        if PlayerKeys.handle(event, nowPlaying) { return true }
        let settings = AppSettings.shared
        let isFullScreen = window.styleMask.contains(.fullScreen)
        let isEscape = event.keyCode == 53 && (isFullScreen || settings.isShowRunning)
        let key = event.charactersIgnoringModifiers?.lowercased()
        guard isEscape || key == "f" || key == "l" || key == "s" else { return false }
        guard !event.isARepeat else { return true }
        if key == "l" {
            viewModel.isLyricsEnabled.toggle()
        } else if key == "s" {
            viewModel.toggleSidebar()
        } else if settings.isShowRunning {
            settings.isShowRunning = false
        } else if !isFullScreen && settings.hasAssignedDisplay {
            settings.isShowRunning = true
        } else {
            window.toggleFullScreen(nil)
        }
        return true
    }

    /// Full screen always starts without the sidebar and puts it back as it was afterwards.
    func windowWillEnterFullScreen(_ notification: Notification) {
        viewModel.isMainWindowFullScreen = true
        viewModel.isSidebarOpen = false
    }

    func windowWillExitFullScreen(_ notification: Notification) {
        viewModel.isMainWindowFullScreen = false
        viewModel.isSidebarOpen = VisualizerViewModel.savedSidebarOpen
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        onVisibilityChange(true)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Keep the app alive as a menu-bar utility when the main window is closed -- just hide it
    /// instead of destroying it, so it can be reopened instantly from the menu bar.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        onVisibilityChange(false)
        return false
    }
}
