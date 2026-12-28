import AppKit
import Combine
import SwiftUI

/// A small spinning record in a screen corner: click to play or pause, hover for the other controls.
@MainActor
final class MiniDiscController {
    private static let size = NSSize(width: 210, height: 84)

    private let viewModel: VisualizerViewModel
    private let nowPlaying: NowPlayingManager
    private let onFullScreen: () -> Void
    private var panel: NSPanel?
    private var coverTimer: Timer?
    private var subscriptions: Set<AnyCancellable> = []

    init(viewModel: VisualizerViewModel, nowPlaying: NowPlayingManager, onFullScreen: @escaping () -> Void) {
        self.viewModel = viewModel
        self.nowPlaying = nowPlaying
        self.onFullScreen = onFullScreen

        AppSettings.shared.$isDiscEnabled
            .combineLatest(AppSettings.shared.$discCorner)
            .sink { [weak self] enabled, corner in self?.rebuild(enabled: enabled, corner: corner) }
            .store(in: &subscriptions)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.rebuild(enabled: AppSettings.shared.isDiscEnabled, corner: AppSettings.shared.discCorner) }
            .store(in: &subscriptions)

        coverTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.stepAsideIfCovered() }
        }
    }

    private func rebuild(enabled: Bool, corner: DiscCorner) {
        panel?.orderOut(nil)
        panel = nil
        guard enabled, let screen = NSScreen.screens.first else { return }

        let area = screen.visibleFrame.insetBy(dx: 14, dy: 14)
        let isLeft = corner == .topLeft || corner == .bottomLeft
        let isTop = corner == .topLeft || corner == .topRight
        let origin = NSPoint(x: isLeft ? area.minX : area.maxX - Self.size.width,
                             y: isTop ? area.maxY - Self.size.height : area.minY)
        let panel = NSPanel(contentRect: NSRect(origin: origin, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = FirstClickHostingView(rootView: MiniDiscView(
            viewModel: viewModel, nowPlaying: nowPlaying, isLeft: isLeft, onFullScreen: onFullScreen))
        panel.orderFrontRegardless()
        self.panel = panel
    }

    private func stepAsideIfCovered() {
        guard let panel, let screen = NSScreen.screens.first else { return }
        let hide = AppSettings.shared.discStepsAsideForFullScreen && FullScreenApps.coveredScreens().contains(screen)
        if hide == panel.isVisible {
            if hide { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
        }
    }
}

/// The panel never becomes key, so buttons have to act on the very first click.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Keeps the disc where it stopped, while its ring goes on settling.
private final class DiscSpin {
    private var angle = 0.0
    private var last: TimeInterval?

    func advance(to now: TimeInterval, isTurning: Bool) -> Double {
        if isTurning, let last { angle = (angle + min(0.1, max(0, now - last)) * 72).truncatingRemainder(dividingBy: 360) }
        last = now
        return angle
    }
}

struct MiniDiscView: View {
    @ObservedObject var viewModel: VisualizerViewModel
    @ObservedObject var nowPlaying: NowPlayingManager
    let isLeft: Bool
    let onFullScreen: () -> Void
    @State private var isHovering = false
    @State private var spin = DiscSpin()

    var body: some View {
        HStack(spacing: 8) {
            if isLeft { disc }
            if isHovering { controls } else { Spacer(minLength: 0) }
            if !isLeft { disc }
        }
        .padding(8)
        .frame(width: 210, height: 84, alignment: isLeft ? .leading : .trailing)
        .onHover { isHovering = $0 }
    }

    private var disc: some View {
        Button(action: nowPlaying.togglePlayPause) {
            TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: viewModel.isAsleep)) { timeline in
                let beat = CGFloat(viewModel.smoothedResult.beatPulse)
                let turn = spin.advance(to: timeline.date.timeIntervalSinceReferenceDate, isTurning: nowPlaying.isPlaying)
                ZStack {
                    Circle().fill(Color(white: 0.06))
                    Circle().stroke(.white.opacity(0.12), lineWidth: 1).padding(5)
                    Group {
                        if let artwork = nowPlaying.artwork {
                            Image(nsImage: artwork).resizable().scaledToFill()
                        } else {
                            AngularGradient(colors: [.pink, .orange, .teal, .pink], center: .center)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .clipShape(Circle())
                    Circle().fill(.white).frame(width: 5, height: 5)
                }
                .rotationEffect(.degrees(turn))
                .overlay(Circle().stroke(ring.opacity(0.35 + Double(beat) * 0.65), lineWidth: 2 + beat * 2))
                .frame(width: 60, height: 60)
                .scaleEffect(1 + beat * 0.07)
            }
        }
        .buttonStyle(.plain)
        .help(nowPlaying.title.map { "\($0)\nClick to play or pause" } ?? "Nothing playing")
        .accessibilityLabel("Play or pause")
    }

    private var controls: some View {
        HStack(spacing: 14) {
            button("backward.fill", "Previous song", nowPlaying.previousTrack)
            button("forward.fill", "Next song", nowPlaying.nextTrack)
            button("arrow.up.left.and.arrow.down.right", "Full screen", onFullScreen)
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .frame(height: 36)
        .background(.black.opacity(0.75), in: Capsule())
        .frame(maxWidth: .infinity, alignment: isLeft ? .leading : .trailing)
    }

    private func button(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .help(label)
            .accessibilityLabel(label)
    }

    private var ring: Color {
        nowPlaying.artworkColors.first.map { Color(red: $0.x, green: $0.y, blue: $0.z) } ?? .white
    }
}
