import AppKit
import Combine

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
    private var discController: MiniDiscController?
    private var showController: DisplayShowController?
    private var hotKeys: HotKeys?
    private var subscriptions: Set<AnyCancellable> = []
    private lazy var mainWindowController = MainWindowController(
        viewModel: viewModel,
        audioSourceManager: audioSourceManager,
        menuBarController: menuBarController,
        nowPlayingManager: nowPlayingManager,
        onVisibilityChange: { [weak self] visible in
            NSApp.setActivationPolicy(visible ? .regular : .accessory)
            self?.menuBarController.isMainWindowOpen = visible
        }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        _ = Updater.shared
        _ = menuBarController
        mainWindowController.show()
        borderController = ScreenBorderController(viewModel: viewModel, nowPlaying: nowPlayingManager)

        showController = DisplayShowController(viewModel: viewModel, nowPlaying: nowPlayingManager)

        discController = MiniDiscController(viewModel: viewModel, nowPlaying: nowPlayingManager) { [weak self] in
            self?.showFullScreen()
        }
        let keys = HotKeys { [weak self] action in self?.perform(action) }
        hotKeys = keys
        AppSettings.shared.$usesGlobalShortcuts
            .sink { keys.setEnabled($0) }
            .store(in: &subscriptions)
        nowPlayingManager.$title
            .compactMap { $0 }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                if AppSettings.shared.shufflesPerSong { self?.viewModel.shuffleLook() }
            }
            .store(in: &subscriptions)

        Task { await audioSourceManager.start() }

        cursorTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { Self.hideIdleCursorInFullScreen() }
        }
    }

    private static func hideIdleCursorInFullScreen() {
        guard NSApp.isActive, let window = NSApp.keyWindow,
              window.styleMask.contains(.fullScreen) || window is DisplayStageWindow,
              window.frame.contains(NSEvent.mouseLocation),
              CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .mouseMoved) > 2
        else { return }
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    // Returning false stops SwiftUI opening its empty Settings window, as it does after an update relaunch
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func perform(_ action: HotKeys.Action) {
        switch action {
        case .fullScreen:
            let settings = AppSettings.shared
            if settings.isShowRunning || (fullScreenController?.isFullScreen != true && settings.hasAssignedDisplay) {
                settings.isShowRunning.toggle()
            } else if let controller = fullScreenController, controller.isFullScreen { controller.leave() } else { showFullScreen() }
        case .lyrics: viewModel.isLyricsEnabled.toggle()
        case .border: viewModel.isBorderEnabled.toggle()
        case .disc: AppSettings.shared.isDiscEnabled.toggle()
        case .shuffle: viewModel.shuffleLook()
        case .displays:
            if AppSettings.shared.hasAssignedDisplay { AppSettings.shared.isShowRunning.toggle() } else { showMainWindow() }
        }
    }

    func showFullScreen() {
        if fullScreenController == nil {
            fullScreenController = FullScreenWindowController(viewModel: viewModel, nowPlaying: nowPlayingManager)
        }
        NSApp.activate(ignoringOtherApps: true)
        fullScreenController?.show()
    }

    func showMainWindow() {
        mainWindowController.show()
    }
}
