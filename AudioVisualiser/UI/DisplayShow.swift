import AppKit
import Combine
import SwiftUI

/// Gives each display the user picked its own borderless stage: a visualizer or the lyrics.
@MainActor
final class DisplayShowController {
    private let viewModel: VisualizerViewModel
    private let nowPlaying: NowPlayingManager
    private var windows: [String: DisplayStageWindow] = [:]
    private var keyMonitor: Any?
    private var subscriptions: Set<AnyCancellable> = []

    init(viewModel: VisualizerViewModel, nowPlaying: NowPlayingManager) {
        self.viewModel = viewModel
        self.nowPlaying = nowPlaying
        let settings = AppSettings.shared

        settings.$isShowRunning.map { _ in () }
            .merge(with: settings.$displayRoles.map { _ in () },
                   NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).map { _ in () })
            // Published values arrive before they are stored.
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.sync() }
            .store(in: &subscriptions)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window is DisplayStageWindow else { return event }
            return MainActor.assumeIsolated { Self.handle(event, nowPlaying) } ? nil : event
        }
    }

    private static func handle(_ event: NSEvent, _ nowPlaying: NowPlayingManager) -> Bool {
        let isPlainF = event.charactersIgnoringModifiers?.lowercased() == "f"
            && event.modifierFlags.intersection([.command, .control, .option]).isEmpty
        guard event.keyCode == 53 || isPlainF else { return PlayerKeys.handle(event, nowPlaying) }
        if !event.isARepeat { AppSettings.shared.isShowRunning = false }
        return true
    }

    private func sync() {
        let settings = AppSettings.shared
        let wanted = settings.isShowRunning ? NSScreen.screens.filter { settings.role(of: $0.displayKey) != .free } : []
        let keys = Set(wanted.map(\.displayKey))
        let isStarting = windows.isEmpty && !wanted.isEmpty

        for (key, window) in windows where !keys.contains(key) {
            window.orderOut(nil)
            window.contentView = nil
            windows[key] = nil
        }
        for screen in wanted {
            let key = screen.displayKey
            if let window = windows[key] {
                window.setFrame(screen.frame, display: true)
            } else {
                windows[key] = makeWindow(screen: screen, key: key)
            }
        }

        if isStarting {
            NSApp.activate(ignoringOtherApps: true)
            let underPointer = windows.values.first { $0.frame.contains(NSEvent.mouseLocation) }
            (underPointer ?? windows.values.first)?.makeKeyAndOrderFront(nil)
        }
        if settings.isShowRunning && wanted.isEmpty { settings.isShowRunning = false }
    }

    private func makeWindow(screen: NSScreen, key: String) -> DisplayStageWindow {
        let window = DisplayStageWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        // Above the menu bar and Dock, below the screen border.
        window.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.backgroundColor = .black
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.acceptsMouseMovedEvents = true
        window.contentView = FirstClickHostingView(rootView: DisplayStageView(viewModel: viewModel, nowPlaying: nowPlaying, display: key))
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()
        return window
    }
}

final class DisplayStageWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private struct DisplayStageView: View {
    @ObservedObject var viewModel: VisualizerViewModel
    let nowPlaying: NowPlayingManager
    let display: String
    @ObservedObject private var settings = AppSettings.shared
    @State private var renderers = VisualizerViewModel.makeRenderers()

    var body: some View {
        Group {
            if settings.role(of: display) == .lyrics {
                LyricsView(viewModel: viewModel, nowPlaying: nowPlaying)
            } else {
                VisualizerView(viewModel: viewModel, renderer: look)
            }
        }
        .ignoresSafeArea()
        .musicBar(nowPlaying, exitTitle: "Stop showing on displays (F or Esc)", exitSymbol: "xmark") {
            settings.isShowRunning = false
        }
    }

    private var look: VisualizerRenderer? {
        let id = settings.displayLooks[display] ?? viewModel.activeRenderer.id
        return renderers.first { $0.id == id } ?? renderers.first
    }
}
