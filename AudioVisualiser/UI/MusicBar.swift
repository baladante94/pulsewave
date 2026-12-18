import SwiftUI

/// Floating playback controls that appear while the pointer moves over a stage.
private struct MusicBarModifier: ViewModifier {
    let nowPlaying: NowPlayingManager
    let exitTitle: String
    let exitSymbol: String
    let exit: () -> Void

    @State private var pointerMoves = 0
    @State private var isShown = false
    @State private var isOverBar = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if isShown {
                    MusicBar(nowPlaying: nowPlaying, exitTitle: exitTitle, exitSymbol: exitSymbol, exit: exit)
                        .onHover { isOverBar = $0 }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 24)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .animation(.easeOut(duration: 0.2), value: isShown)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active = phase {
                    pointerMoves += 1
                    isShown = true
                } else {
                    isShown = false
                    isOverBar = false
                }
            }
            .task(id: "\(pointerMoves) \(isOverBar)") {
                try? await Task.sleep(for: .seconds(2.5))
                if !Task.isCancelled && !isOverBar { isShown = false }
            }
    }
}

extension View {
    func musicBar(_ nowPlaying: NowPlayingManager, exitTitle: String, exitSymbol: String, exit: @escaping () -> Void) -> some View {
        modifier(MusicBarModifier(nowPlaying: nowPlaying, exitTitle: exitTitle, exitSymbol: exitSymbol, exit: exit))
    }
}

private struct MusicBar: View {
    @ObservedObject var nowPlaying: NowPlayingManager
    let exitTitle: String
    let exitSymbol: String
    let exit: () -> Void

    @State private var scrub: Double?
    @State private var volume: Double?

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                track
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 6) {
                    button("backward.fill", "Previous track (←)", size: 18, action: nowPlaying.previousTrack)
                    button(nowPlaying.isPlaying ? "pause.fill" : "play.fill", "Play or pause (Space)", size: 26, action: nowPlaying.togglePlayPause)
                    button("forward.fill", "Next track (→)", size: 18, action: nowPlaying.nextTrack)
                }

                HStack(spacing: 6) {
                    if volume != nil {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 11))
                        Slider(value: Binding(get: { volume ?? 0 }, set: { volume = $0 }), in: 0...100) { editing in
                            if !editing, let volume { nowPlaying.setVolume(volume) }
                        }
                        .frame(maxWidth: 90)
                        .controlSize(.small)
                        .accessibilityLabel("Volume")
                    }
                    button(exitSymbol, exitTitle, size: 14, action: exit)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }

            if let duration = nowPlaying.lyricsQuery?.duration, duration > 0 {
                progress(duration)
            }
        }
        .padding(14)
        .frame(maxWidth: 620)
        .background(.black.opacity(0.92), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.14)))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .onAppear { nowPlaying.readVolume { volume = $0 } }
    }

    private var track: some View {
        HStack(spacing: 10) {
            Group {
                if let artwork = nowPlaying.artwork {
                    Image(nsImage: artwork).resizable().scaledToFill()
                } else {
                    Image(systemName: "music.note").frame(maxWidth: .infinity, maxHeight: .infinity).background(.white.opacity(0.1))
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(nowPlaying.title ?? "Nothing playing")
                    .font(.system(size: 13, weight: .semibold))
                if let artist = nowPlaying.artist {
                    Text(artist)
                        .font(.system(size: 11))
                        .opacity(0.7)
                }
            }
            .lineLimit(1)
        }
    }

    private func progress(_ duration: Double) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let time = min(duration, max(0, scrub ?? nowPlaying.clock.time()))
            HStack(spacing: 8) {
                Text(Self.format(time))
                Slider(value: Binding(get: { time }, set: { scrub = $0 }), in: 0...duration) { editing in
                    if !editing, let target = scrub {
                        nowPlaying.seek(to: target)
                        scrub = nil
                    }
                }
                .controlSize(.small)
                .accessibilityLabel("Position")
                Text(Self.format(duration))
            }
            .font(.system(size: 11))
            .monospacedDigit()
        }
    }

    private func button(_ symbol: String, _ title: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 40, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }

    private static func format(_ seconds: Double) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Space and the arrow keys drive the player from any Pulsewave stage.
enum PlayerKeys {
    @MainActor
    static func handle(_ event: NSEvent, _ nowPlaying: NowPlayingManager) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        let action: (() -> Void)?
        switch event.keyCode {
        case 49: action = nowPlaying.togglePlayPause
        case 123: action = nowPlaying.previousTrack
        case 124: action = nowPlaying.nextTrack
        default: action = nil
        }
        guard let action else { return false }
        if !event.isARepeat { action() }
        return true
    }
}
