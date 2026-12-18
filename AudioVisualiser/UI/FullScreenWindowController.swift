import AppKit
import SwiftUI

@MainActor
final class FullScreenWindowController: NSWindowController, NSWindowDelegate {
    private var escapeMonitor: Any?

    private let nowPlaying: NowPlayingManager

    init(viewModel: VisualizerViewModel, nowPlaying: NowPlayingManager) {
        self.nowPlaying = nowPlaying
        let screen = NSScreen.main
        let window = NSWindow(
            contentRect: screen?.frame ?? NSRect(x: 0, y: 0, width: 1280, height: 800),
            styleMask: [.titled, .resizable, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = .black
        window.isOpaque = true
        window.hasShadow = false
        window.level = .normal
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentView = NSHostingView(rootView: StageView(viewModel: viewModel, nowPlaying: nowPlaying))

        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        guard let window else { return }
        window.makeKeyAndOrderFront(nil)
        if !window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
        NSCursor.hide()
        installEscapeMonitor()
    }

    var isFullScreen: Bool { window?.styleMask.contains(.fullScreen) == true && window?.isOnActiveSpace == true }

    func leave() {
        window?.toggleFullScreen(nil)
    }

    private func installEscapeMonitor() {
        guard escapeMonitor == nil else { return }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        guard event.keyCode == 53 || event.charactersIgnoringModifiers?.lowercased() == "f" else { return PlayerKeys.handle(event, nowPlaying) }
        if !event.isARepeat { window.toggleFullScreen(nil) }
        return true
    }

    private func removeEscapeMonitor() {
        if let escapeMonitor {
            NSEvent.removeMonitor(escapeMonitor)
        }
        escapeMonitor = nil
    }

    func windowWillExitFullScreen(_ notification: Notification) {
        NSCursor.unhide()
        removeEscapeMonitor()
    }

    func windowWillClose(_ notification: Notification) {
        NSCursor.unhide()
        removeEscapeMonitor()
    }
}
