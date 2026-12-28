import AppKit
import CoreImage
import SwiftUI

/// Karaoke style stage: the current line arrives word by word over the blurred cover,
/// while the line before it blows up into the background.
struct LyricsView: View {
    @ObservedObject var viewModel: VisualizerViewModel
    @ObservedObject var nowPlaying: NowPlayingManager
    @StateObject private var store = LyricsStore()
    @ObservedObject private var settings = AppSettings.shared
    @State private var backdrop: NSImage?

    var body: some View {
        GeometryReader { geometry in
            // Lyrics carry on through a silent stretch of a song.
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: viewModel.isAsleep && !nowPlaying.isPlaying)) { _ in
                // Flattened here, or the glow is left to the window server and holds up frames on every display.
                stage(size: geometry.size).drawingGroup(opaque: true)
            }
        }
        .background(Color.black)
        .clipped()
        // Clipping hides the oversized cover and ghost line but still lets them take clicks meant for the sidebar.
        .allowsHitTesting(false)
        // The cover art is decoration, and unclipped for accessibility too.
        .accessibilityHidden(true)
        .onAppear {
            store.load(nowPlaying.lyricsQuery)
            backdrop = Self.blurred(nowPlaying.artwork)
        }
        .onChange(of: nowPlaying.lyricsQuery) { _, query in store.load(query) }
        .onChange(of: nowPlaying.artwork) { _, artwork in backdrop = Self.blurred(artwork) }
    }

    private func stage(size: CGSize) -> some View {
        let time = nowPlaying.clock.time() + viewModel.lyricsOffset
        let audio = viewModel.smoothedResult
        let beat = CGFloat(audio.beatPulse)
        let fontSize = min(size.height * 0.13, size.width * 0.072)

        return ZStack {
            background(size: size, beat: beat, phase: audio.phase)

            switch store.state {
            case .synced(let lyrics):
                let lines = lyrics.lines(viewModel.lyricsScript)
                if let index = lines.lastIndex(where: { $0.time <= time }) {
                    let moment = LyricMoment(
                        lines: lines, index: index, time: time, size: size, fontSize: fontSize, beat: beat,
                        phase: audio.phase, accents: accents, cover: nowPlaying.artwork, title: nowPlaying.title ?? "")
                    if settings.lyricStyle == .burst || lines[index].text.isEmpty {
                        lyric(lines, index: index, time: time, size: size, fontSize: fontSize, beat: beat)
                    } else {
                        styled(moment)
                    }
                } else {
                    titleCard(fontSize: fontSize, note: nil)
                }
            case .loading:
                titleCard(fontSize: fontSize, note: "Finding lyrics…")
            case .missing:
                titleCard(fontSize: fontSize, note: "No synced lyrics for this song")
            case .offline:
                titleCard(fontSize: fontSize, note: "Couldn’t reach the lyrics service")
            case .idle:
                titleCard(fontSize: fontSize, note: nowPlaying.stalledPlayer.map { "\($0) isn’t responding. Quit it and open it again." }
                    ?? "Play a song in Music or Spotify")
            }

            badge(time: time, size: size, beat: beat)
        }
        .frame(width: size.width, height: size.height)
    }

    private var accents: [Color] {
        let cover = nowPlaying.artworkColors.map { Color(red: $0.x, green: $0.y, blue: $0.z) }
        return cover.isEmpty ? (0..<4).map { viewModel.colorTheme.color(forIndex: $0, count: 4) } : cover
    }

    @ViewBuilder
    private func styled(_ moment: LyricMoment) -> some View {
        switch settings.lyricStyle {
        case .burst: EmptyView()
        case .spotlight: SpotlightLyrics(moment: moment)
        case .marquee: MarqueeLyrics(moment: moment)
        case .splitFlap: SplitFlapLyrics(moment: moment)
        case .orbit: OrbitLyrics(moment: moment)
        case .typewriter: TypewriterLyrics(moment: moment)
        case .waveRider: WaveRiderLyrics(moment: moment)
        }
    }

    @ViewBuilder
    private func background(size: CGSize, beat: CGFloat, phase: Double) -> some View {
        let colors = nowPlaying.artworkColors.map { Color(red: $0.x, green: $0.y, blue: $0.z) }
        ZStack {
            if let backdrop {
                Image(nsImage: backdrop)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .scaleEffect(1.35 + 0.12 * sin(phase * 0.6) + beat * 0.1)
                    .rotationEffect(.degrees(sin(phase * 0.35) * 9))
                    .offset(x: cos(phase * 0.45) * size.width * 0.05, y: sin(phase * 0.5) * size.height * 0.05)
                    .saturation(1.5)
                    .brightness(Double(beat) * 0.12 - 0.12)
            } else {
                ForEach(0..<3, id: \.self) { i in
                    let color = colors.isEmpty ? viewModel.colorTheme.color(forIndex: i, count: 3) : colors[i % colors.count]
                    let angle = phase * 0.5 + Double(i) * 2.1
                    Circle()
                        .fill(RadialGradient(colors: [color.opacity(0.55), .clear], center: .center, startRadius: 0, endRadius: size.width * 0.35))
                        .frame(width: size.width * 0.7, height: size.width * 0.7)
                        .scaleEffect(1 + beat * 0.2)
                        .offset(x: cos(angle) * size.width * 0.25, y: sin(angle) * size.height * 0.25)
                }
            }
            RadialGradient(colors: [.clear, .black.opacity(0.85)], center: .center, startRadius: size.height * 0.15, endRadius: size.width * 0.65)
        }
        .frame(width: size.width, height: size.height)
    }

    @ViewBuilder
    private func lyric(_ lines: [LyricLine], index: Int, time: Double, size: CGSize, fontSize: CGFloat, beat: CGFloat) -> some View {
        let line = lines[index]
        let age = time - line.time
        let next = index + 1 < lines.count ? lines[index + 1].time : line.time + 6

        if let previous = lines[..<index].last(where: { !$0.text.isEmpty }) {
            let grow = 1 - exp(-age * 2.2)
            lineText(AttributedString(previous.text.uppercased()), fontSize: fontSize, width: size.width * 0.8)
                .foregroundStyle(.white)
                .scaleEffect(1.3 + grow * 2 + age * 0.06 + beat * 0.08)
                .offset(x: (index.isMultiple(of: 2) ? -1 : 1) * grow * size.width * 0.06)
                .opacity(0.62 - 0.4 * min(1, age / 2.5))
        }

        if line.text.isEmpty {
            Image(systemName: "music.note")
                .font(.system(size: fontSize * 1.6, weight: .heavy))
                .foregroundStyle(.white.opacity(0.85))
                .scaleEffect(1 + beat * 0.4)
        } else {
            lineText(Self.revealed(line.text, age: age, window: next - line.time), fontSize: fontSize, width: size.width * 0.76)
                .shadow(color: .white.opacity(0.35 + Double(beat) * 0.4), radius: 8 + beat * 14)
                .shadow(color: .black.opacity(0.6), radius: 4, y: 3)
                .scaleEffect(1 + beat * 0.07 + min(age, 8) * 0.008)
                .rotationEffect(.degrees(index.isMultiple(of: 2) ? -1.2 : 1.2))
        }
    }

    private func lineText(_ text: AttributedString, fontSize: CGFloat, width: CGFloat) -> some View {
        Text(text)
            .font(.system(size: fontSize, weight: .black))
            .tracking(-fontSize * 0.02)
            .multilineTextAlignment(.center)
            .lineLimit(5)
            .minimumScaleFactor(0.5)
            .frame(width: width)
    }

    /// The lyrics only carry a time per line, so words are spread over it by their length.
    /// Words still to come stay invisible rather than missing, which keeps the layout still.
    private static func revealed(_ text: String, age: Double, window: Double) -> AttributedString {
        let words = text.uppercased().split(separator: " ").map(String.init)
        let total = Double(max(1, words.reduce(0) { $0 + $1.count + 1 }))
        let sung = max(0.3, min(window * 0.85, total * 0.11))
        var result = AttributedString()
        var before = 0.0
        for (i, word) in words.enumerated() {
            var piece = AttributedString(i == 0 ? word : " " + word)
            piece.foregroundColor = Color.white.opacity(min(1, max(0, (age - sung * before / total) / 0.12)))
            result += piece
            before += Double(word.count + 1)
        }
        return result
    }

    private func titleCard(fontSize: CGFloat, note: String?) -> some View {
        VStack(spacing: fontSize * 0.25) {
            Text(nowPlaying.title?.uppercased() ?? "PULSEWAVE")
                .font(.system(size: fontSize * 0.8, weight: .black))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.5)
            if let artist = nowPlaying.artist {
                Text(artist)
                    .font(.system(size: fontSize * 0.32, weight: .semibold))
                    .opacity(0.75)
            }
            if let note {
                Text(note)
                    .font(.system(size: max(11, fontSize * 0.22)))
                    .opacity(0.55)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 40)
    }

    @ViewBuilder
    private func badge(time: Double, size: CGSize, beat: CGFloat) -> some View {
        if let title = nowPlaying.title {
            let diameter = max(34, size.height * 0.065)
            let duration = nowPlaying.lyricsQuery?.duration ?? 0
            let ring = nowPlaying.artworkColors.first.map { Color(red: $0.x, green: $0.y, blue: $0.z) } ?? .white
            HStack(spacing: 10) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(title)
                        .font(.system(size: diameter * 0.3, weight: .bold))
                    if let artist = nowPlaying.artist {
                        Text(artist)
                            .font(.system(size: diameter * 0.24))
                            .opacity(0.7)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: size.width * 0.35, alignment: .trailing)

                ZStack {
                    if let artwork = nowPlaying.artwork {
                        Image(nsImage: artwork)
                            .resizable()
                            .scaledToFill()
                            .clipShape(Circle())
                            .padding(4)
                    }
                    Circle().stroke(.white.opacity(0.2), lineWidth: 2)
                    Circle()
                        .trim(from: 0, to: duration > 0 ? min(1, max(0, time / duration)) : 0)
                        .stroke(ring, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: diameter, height: diameter)
                .scaleEffect(1 + beat * 0.12)
            }
            .foregroundStyle(.white)
            .padding(24)
            .frame(width: size.width, height: size.height, alignment: .bottomTrailing)
        }
    }

    /// Blurred once per cover at thumbnail size; blurring the full window every frame is far too slow.
    private static func blurred(_ artwork: NSImage?) -> NSImage? {
        guard let data = artwork?.tiffRepresentation, let input = CIImage(data: data) else { return nil }
        let scale = 160 / max(input.extent.width, 1)
        let small = input.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let output = small.clampedToExtent().applyingGaussianBlur(sigma: 7).cropped(to: small.extent)
        guard let image = CIContext().createCGImage(output, from: small.extent) else { return nil }
        return NSImage(cgImage: image, size: small.extent.size)
    }
}
