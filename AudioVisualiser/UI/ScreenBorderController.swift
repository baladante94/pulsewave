import AppKit
import Combine
import SwiftUI

/// A click-through visualizer running clockwise around every screen, built from four thin
/// panels per screen so macOS never has to composite a transparent full-screen window.
@MainActor
final class ScreenBorderController {
    private let viewModel: VisualizerViewModel
    private let nowPlaying: NowPlayingManager
    private let motion = BorderMotion()
    private var panels: [(panel: NSPanel, screen: NSScreen)] = []
    private var coverTimer: Timer?
    private var subscriptions: Set<AnyCancellable> = []

    init(viewModel: VisualizerViewModel, nowPlaying: NowPlayingManager) {
        self.viewModel = viewModel
        self.nowPlaying = nowPlaying

        viewModel.$isBorderEnabled
            .combineLatest(viewModel.$borderThickness)
            .removeDuplicates { $0 == $1 }
            .sink { [weak self] enabled, thickness in self?.rebuild(enabled: enabled, thickness: thickness) }
            .store(in: &subscriptions)

        AppSettings.shared.$borderOnAllScreens
            .dropFirst()
            .sink { [weak self] allScreens in
                guard let self else { return }
                rebuild(enabled: viewModel.isBorderEnabled, thickness: viewModel.borderThickness, allScreens: allScreens)
            }
            .store(in: &subscriptions)

        coverTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.stepAsideIfCovered() }
        }

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                rebuild(enabled: viewModel.isBorderEnabled, thickness: viewModel.borderThickness)
            }
            .store(in: &subscriptions)
    }

    private func stepAsideIfCovered() {
        guard !panels.isEmpty else { return }
        let covered = AppSettings.shared.stepsAsideForFullScreen ? FullScreenApps.coveredScreens() : []
        for item in panels {
            let hide = covered.contains(item.screen)
            if hide == item.panel.isVisible {
                if hide { item.panel.orderOut(nil) } else { item.panel.orderFrontRegardless() }
            }
        }
    }

    private func rebuild(enabled: Bool, thickness: Double, allScreens: Bool? = nil) {
        panels.forEach { $0.panel.orderOut(nil) }
        panels = []
        guard enabled else { return }

        let all = allScreens ?? AppSettings.shared.borderOnAllScreens
        for screen in all ? NSScreen.screens : Array(NSScreen.screens.prefix(1)) {
            let base = CGFloat(thickness) * pointsPerMillimetre(screen)
            let depth = (base * BorderEdgeView.maxGrowth).rounded(.up)
            let outline = BorderOutline(screen: screen)
            let frame = screen.frame
            let top = depth + outline.notchHeight
            let sides = frame.height - top - depth
            for edge in BorderEdge.allCases {
                let area: CGRect
                switch edge {
                case .top: area = CGRect(x: 0, y: 0, width: frame.width, height: top)
                case .bottom: area = CGRect(x: 0, y: frame.height - depth, width: frame.width, height: depth)
                case .left: area = CGRect(x: 0, y: top, width: depth, height: sides)
                case .right: area = CGRect(x: frame.width - depth, y: top, width: depth, height: sides)
                }
                let view = BorderEdgeView(viewModel: viewModel, nowPlaying: nowPlaying, motion: motion, outline: outline, edge: edge, area: area, base: base)
                let rect = NSRect(x: frame.minX + area.minX, y: frame.maxY - area.maxY, width: area.width, height: area.height)
                panels.append((makePanel(frame: rect, content: view), screen))
            }
        }
    }

    private func makePanel(frame: NSRect, content: BorderEdgeView) -> NSPanel {
        let panel = EdgePanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: content)
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        return panel
    }

    private func pointsPerMillimetre(_ screen: NSScreen) -> CGFloat {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let id = screen.deviceDescription[key] as? CGDirectDisplayID else { return 4.5 }
        let width = CGDisplayScreenSize(id).width
        return width > 0 ? screen.frame.width / width : 4.5
    }
}

private final class EdgePanel: NSPanel {
    // AppKit would otherwise push the top edge down below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
