import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let audioSourceManager = AudioSourceManager()
    lazy var viewModel = VisualizerViewModel(audioSourceManager: audioSourceManager)
    let nowPlayingManager = NowPlayingManager()
    lazy var menuBarController = MenuBarController(
        viewModel: viewModel,
        audioSourceManager: audioSourceManager,
        nowPlayingManager: nowPlayingManager,
        onOpenFullScreen: { [weak self] in self?.showFullScreen() },
        onOpenMainWindow: { [weak self] in self?.showMainWindow() }
    )

    private var fullScreenController: FullScreenWindowController?
    private var cursorTimer: Timer?
    private var borderController: ScreenBorderController?
    private lazy var mainWindowController = MainWindowController(
        viewModel: viewModel,
        audioSourceManager: audioSourceManager,
        menuBarController: menuBarController,
        nowPlayingManager: nowPlayingManager,
        onVisibilityChange: { [weak self] visible in
            NSApp.setActivationPolicy(visible ? .regular : .accessory)
        }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        _ = menuBarController
        mainWindowController.show()
        borderController = ScreenBorderController(viewModel: viewModel, nowPlaying: nowPlayingManager)

        Task { await audioSourceManager.start() }

        cursorTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { Self.hideIdleCursorInFullScreen() }
        }
    }

    private static func hideIdleCursorInFullScreen() {
        guard NSApp.isActive, let window = NSApp.keyWindow, window.styleMask.contains(.fullScreen),
              window.frame.contains(NSEvent.mouseLocation),
              CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .mouseMoved) > 2
        else { return }
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func showFullScreen() {
        if fullScreenController == nil {
            fullScreenController = FullScreenWindowController(viewModel: viewModel, nowPlaying: nowPlayingManager)
        }
        fullScreenController?.show()
    }

    func showMainWindow() {
        mainWindowController.show()
    }
}
