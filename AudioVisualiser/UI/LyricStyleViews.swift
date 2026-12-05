import SwiftUI

/// Everything a lyric style needs for one frame.
struct LyricMoment {
    let lines: [LyricLine]
    let index: Int
    let time: Double
    let size: CGSize
    let fontSize: CGFloat
    let beat: CGFloat
    let phase: Double
    let accents: [Color]
    let cover: NSImage?
    let title: String

    var line: LyricLine { lines[index] }
    var age: Double { time - line.time }
    var window: Double { (index + 1 < lines.count ? lines[index + 1].time : line.time + 6) - line.time }
    var words: [String] { line.text.split(separator: " ").map(String.init) }
    var nextText: String { lines[(index + 1)...].first(where: { !$0.text.isEmpty })?.text ?? "" }
    func earlier(_ count: Int) -> [String] { Array(lines[..<index].map(\.text).filter { !$0.isEmpty }.suffix(count)) }
    func accent(_ i: Int) -> Color { accents[i % accents.count] }

    /// How long the line takes to be sung; the lyrics only time whole lines, so this is an estimate.
    var sung: Double {
        let letters = Double(words.reduce(0) { $0 + $1.count + 1 })
        return max(0.3, min(window * 0.85, letters * 0.11))
    }

    /// When each word starts, spread over the line by length.
    var wordStarts: [Double] {
        let total = Double(max(1, words.reduce(0) { $0 + $1.count + 1 }))
        var before = 0.0
        return words.map { word in
            defer { before += Double(word.count + 1) }
            return sung * before / total
        }
    }

    func arrival(_ start: Double, over length: Double = 0.18) -> Double {
        min(1, max(0, (age - start) / length))
    }

    /// Groups the words into rows of roughly `columns` characters.
    func rows(columns: Int) -> [[(index: Int, text: String)]] {
        var rows: [[(index: Int, text: String)]] = [[]]
        var used = 0
        for (i, word) in words.enumerated() {
            if used > 0, used + word.count + 1 > columns {
                rows.append([])
                used = 0
            }
            rows[rows.count - 1].append((i, word))
            used += word.count + (used > 0 ? 1 : 0)
        }
        return rows
    }
}

/// One word at a time under a single stage light, with the whole line waiting quietly beneath it.
struct SpotlightLyrics: View {
    let moment: LyricMoment

    var body: some View {
        let words = moment.words, starts = moment.wordStarts
        let current = starts.lastIndex(where: { $0 <= moment.age }) ?? 0
        let since = moment.age - (starts.indices.contains(current) ? starts[current] : 0)
        let arrived = min(1, max(0, since / 0.16))
        let font = moment.fontSize

        ZStack {
            Color.black.opacity(0.72)
            Canvas { context, size in
                var beam = Path()
                beam.move(to: CGPoint(x: size.width * 0.47, y: 0))
                beam.addLine(to: CGPoint(x: size.width * 0.53, y: 0))
                beam.addLine(to: CGPoint(x: size.width * 0.8, y: size.height * 0.68))
                beam.addLine(to: CGPoint(x: size.width * 0.2, y: size.height * 0.68))
                beam.closeSubpath()
                context.fill(beam, with: .linearGradient(
                    Gradient(colors: [.white.opacity(0.2 + Double(moment.beat) * 0.12), .white.opacity(0)]),
                    startPoint: CGPoint(x: size.width / 2, y: 0), endPoint: CGPoint(x: size.width / 2, y: size.height * 0.68)))
                let pool = CGRect(x: size.width * 0.2, y: size.height * 0.62, width: size.width * 0.6, height: size.height * 0.12)
                context.fill(Path(ellipseIn: pool), with: .radialGradient(
                    Gradient(colors: [moment.accent(0).opacity(0.35 + Double(moment.beat) * 0.3), .clear]),
                    center: CGPoint(x: pool.midX, y: pool.midY), startRadius: 0, endRadius: pool.width / 2))
            }

            Text(words.indices.contains(current) ? words[current] : "")
                .font(.system(size: font * 1.9, weight: .bold, design: .serif))
                .lineLimit(1)
                .minimumScaleFactor(0.3)
                .frame(width: moment.size.width * 0.8)
                .scaleEffect(0.9 + 0.1 * arrived + moment.beat * 0.03)
                .blur(radius: (1 - arrived) * 8)
                .opacity(0.25 + 0.75 * arrived)
                .shadow(color: moment.accent(0).opacity(0.7), radius: 12 + moment.beat * 16)
                .offset(y: -moment.size.height * 0.04)

            VStack(spacing: font * 0.28) {
                Text(line(current: current))
                    .font(.system(size: font * 0.38, weight: .medium, design: .serif))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.6)
                    .frame(width: moment.size.width * 0.66)
                Capsule()
                    .fill(.white.opacity(0.15))
                    .frame(width: moment.size.width * 0.24, height: 2)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(moment.accent(0))
                            .frame(width: moment.size.width * 0.24 * min(1, moment.age / moment.sung))
                    }
            }
            .offset(y: moment.size.height * 0.3)
        }
        .foregroundStyle(.white)
        .frame(width: moment.size.width, height: moment.size.height)
    }

    private func line(current: Int) -> AttributedString {
        var result = AttributedString()
        for (i, word) in moment.words.enumerated() {
            var piece = AttributedString((i == 0 ? "" : " ") + word)
            piece.foregroundColor = Color.white.opacity(i == current ? 1 : i < current ? 0.55 : 0.25)
            result += piece
        }
        return result
    }
}

/// A theatre signboard with bulbs chasing around the line.
struct MarqueeLyrics: View {
    let moment: LyricMoment

    var body: some View {
        let font = moment.fontSize * 0.68
        VStack(spacing: font * 0.5) {
            Text("★  \(moment.title.uppercased())  ★")
                .font(.system(size: font * 0.28, weight: .heavy, design: .serif))
                .tracking(font * 0.06)
                .lineLimit(1)
                .foregroundStyle(moment.accent(0))

            VStack(spacing: font * 0.35) {
                Text(highlighted)
                    .font(.system(size: font, weight: .black, design: .serif))
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .minimumScaleFactor(0.5)
                    .frame(width: moment.size.width * 0.66)
                    .frame(minHeight: font * 2.6)
                Text(moment.nextText)
                    .font(.system(size: font * 0.34, design: .serif))
                    .italic()
                    .lineLimit(1)
                    .opacity(0.45)
                    .frame(width: moment.size.width * 0.6)
            }
            .padding(font * 0.8)
            .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))
            .overlay(bulbs)
        }
        .foregroundStyle(.white)
        .scaleEffect(1 + moment.beat * 0.025)
    }

    private var highlighted: AttributedString {
        var result = AttributedString()
        for (i, (word, start)) in zip(moment.words, moment.wordStarts).enumerated() {
            var piece = AttributedString((i == 0 ? "" : " ") + word.uppercased())
            let lit = moment.arrival(start)
            piece.foregroundColor = lit > 0.5 ? Color(red: 1, green: 0.93, blue: 0.7) : Color.white.opacity(0.22)
            result += piece
        }
        return result
    }

    private var bulbs: some View {
        Canvas { context, canvas in
            // The canvas hangs 12 points past the board, so the bulbs on its edge aren't cut in half.
            let size = CGSize(width: canvas.width - 24, height: canvas.height - 24)
            context.translateBy(x: 12, y: 12)
            let gap: CGFloat = 26
            let across = Int(size.width / gap), down = Int(size.height / gap)
            var places: [CGPoint] = []
            for i in 0..<across { places.append(CGPoint(x: CGFloat(i) * size.width / CGFloat(across), y: 0)) }
            for i in 0..<down { places.append(CGPoint(x: size.width, y: CGFloat(i) * size.height / CGFloat(down))) }
            for i in 0..<across { places.append(CGPoint(x: size.width - CGFloat(i) * size.width / CGFloat(across), y: size.height)) }
            for i in 0..<down { places.append(CGPoint(x: 0, y: size.height - CGFloat(i) * size.height / CGFloat(down))) }
            let step = Int(moment.phase * 6)
            for (i, place) in places.enumerated() {
                let on = (i - step) % 3 == 0 || moment.beat > 0.75
                let color = moment.accent(i / 4)
                if on {
                    context.fill(Path(ellipseIn: CGRect(x: place.x - 10, y: place.y - 10, width: 20, height: 20)),
                                 with: .radialGradient(Gradient(colors: [color.opacity(0.8), .clear]), center: place, startRadius: 0, endRadius: 10))
                }
                context.fill(Path(ellipseIn: CGRect(x: place.x - 3.5, y: place.y - 3.5, width: 7, height: 7)),
                             with: .color(on ? .white : color.opacity(0.35)))
            }
        }
        .padding(-12)
    }
}

/// The line clatters into place like an old station departure board.
struct SplitFlapLyrics: View {
    let moment: LyricMoment

    private struct Tile {
        var letter: Character
        var order: Int
    }

    var body: some View {
        let columns = 18
        let tile = min(moment.size.width * 0.9 / CGFloat(columns), moment.size.height * 0.13)
        let rows = board(columns: columns)
        let spare = Array(moment.line.text.uppercased().filter { !$0.isWhitespace })
        let total = max(1, rows.joined().count)

        VStack(spacing: tile * 0.14) {
            ForEach(rows.indices, id: \.self) { r in
                HStack(spacing: tile * 0.08) {
                    ForEach(rows[r].indices, id: \.self) { c in
                        let item = rows[r][c]
                        let settle = moment.sung * 0.8 * Double(item.order) / Double(total) + 0.12
                        let flipping = moment.age < settle && item.letter != " " && !spare.isEmpty
                        let shown = flipping ? spare[(item.order * 7 + Int(moment.age * 22)) % spare.count] : item.letter
                        flap(String(shown), size: tile, flipping: flipping, blank: item.letter == " ")
                    }
                }
            }
            Text("NEXT  ·  \(moment.nextText.uppercased())")
                .font(.system(size: tile * 0.28, weight: .semibold, design: .monospaced))
                .lineLimit(1)
                .foregroundStyle(moment.accent(1))
                .frame(width: moment.size.width * 0.75)
                .padding(.top, tile * 0.4)
        }
    }

    private func flap(_ letter: String, size: CGFloat, flipping: Bool, blank: Bool) -> some View {
        Text(letter)
            .font(.system(size: size * 0.7, weight: .bold, design: .monospaced))
            .minimumScaleFactor(0.4)
            .lineLimit(1)
            .foregroundStyle(flipping ? Color.white.opacity(0.5) : Color(red: 0.98, green: 0.95, blue: 0.85))
            .frame(width: size * 0.9, height: size * 1.2)
            .background(
                LinearGradient(colors: [Color(white: 0.17), Color(white: 0.07)], startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: size * 0.1))
            .overlay(Rectangle().fill(.black.opacity(0.75)).frame(height: 1.5))
            .scaleEffect(y: flipping ? 0.86 : 1)
            .opacity(blank ? 0.35 : 1)
    }

    private func board(columns: Int) -> [[Tile]] {
        var order = 0
        // Always at least three rows, so the board keeps its shape from line to line.
        var rows = moment.rows(columns: columns).map { row -> [Tile] in
            var letters = Array(row.map(\.text).joined(separator: " ").uppercased().prefix(columns))
            let left = (columns - letters.count) / 2
            letters = Array(repeating: " ", count: left) + letters
            letters += Array(repeating: " ", count: columns - letters.count)
            return letters.map { letter in
                defer { if letter != " " { order += 1 } }
                return Tile(letter: letter, order: order)
            }
        }
        while rows.count < 3 { rows.append(Array(repeating: Tile(letter: " ", order: 0), count: columns)) }
        return Array(rows.prefix(5))
    }
}

/// The words fly out into orbit around the cover as they are sung.
struct OrbitLyrics: View {
    let moment: LyricMoment

    var body: some View {
        let chunks = grouped(limit: 8)
        let disc = moment.size.height * 0.34
        let radiusX = moment.size.width * 0.34
        let radiusY = moment.size.height * 0.34
        ZStack {
            if let cover = moment.cover {
                Image(nsImage: cover)
                    .resizable()
                    .scaledToFill()
                    .frame(width: disc, height: disc)
                    .clipShape(Circle())
                    .shadow(color: moment.accent(0).opacity(0.8), radius: 20 + moment.beat * 40)
                    .scaleEffect(1 + moment.beat * 0.08)
            } else {
                Circle()
                    .fill(AngularGradient(colors: [moment.accent(0), moment.accent(1), moment.accent(2), moment.accent(0)], center: .center))
                    .frame(width: disc, height: disc)
                    .scaleEffect(1 + moment.beat * 0.08)
            }
            Ellipse()
                .stroke(.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [3, 7]))
                .frame(width: radiusX * 2, height: radiusY * 2)
            ForEach(chunks.indices, id: \.self) { i in
                let arrived = moment.arrival(chunks[i].start, over: 0.3)
                let angle = -Double.pi / 2 + Double(i) / Double(chunks.count) * 2 * .pi + min(moment.age, 12) * 0.07
                let reach = 0.35 + 0.65 * arrived
                Text(chunks[i].text.uppercased())
                    .font(.system(size: moment.fontSize * (chunks.count > 5 ? 0.46 : 0.62), weight: .heavy, design: .rounded))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.5)
                    .frame(width: moment.size.width * 0.24)
                    .shadow(color: .black, radius: 5)
                    .shadow(color: moment.accent(i).opacity(0.9), radius: 6 + moment.beat * 10)
                    .opacity(arrived)
                    .offset(x: cos(angle) * radiusX * reach, y: sin(angle) * radiusY * reach)
            }
        }
        .foregroundStyle(.white)
    }

    private func grouped(limit: Int) -> [(text: String, start: Double)] {
        let words = moment.words, starts = moment.wordStarts
        let per = max(1, Int((Double(words.count) / Double(limit)).rounded(.up)))
        return stride(from: 0, to: words.count, by: per).map { i in
            (words[i..<min(words.count, i + per)].joined(separator: " "), starts[i])
        }
    }
}

/// Typed out on a sheet of paper, with the lines already sung fading up the page.
struct TypewriterLyrics: View {
    let moment: LyricMoment

    var body: some View {
        let font = moment.fontSize * 0.46
        let letters = Array(moment.line.text)
        let count = Int(Double(letters.count) * min(1, moment.age / moment.sung))
        let caret = count < letters.count || Int(moment.time * 2) % 2 == 0
        let ink = Color(red: 0.13, green: 0.11, blue: 0.1)

        VStack(alignment: .leading, spacing: font * 0.55) {
            ForEach(Array(moment.earlier(3).enumerated()), id: \.offset) { offset, text in
                Text(text)
                    .font(.system(size: font * 0.72, design: .monospaced))
                    .lineLimit(1)
                    .opacity(0.2 + 0.14 * Double(offset))
            }
            // The untyped rest is laid out invisibly so the words never jump as the line grows.
            Text("\(Text(String(letters.prefix(count))))\(Text(caret ? "▌" : " ").foregroundStyle(moment.accent(0)))\(Text(String(letters.dropFirst(count))).foregroundStyle(.clear))")
                .font(.system(size: font, weight: .bold, design: .monospaced))
                .lineLimit(5)
                .minimumScaleFactor(0.6)
                .frame(minHeight: font * 3.2, alignment: .topLeading)
        }
        .foregroundStyle(ink)
        .frame(width: moment.size.width * 0.62, alignment: .leading)
        .padding(font * 1.3)
        .background(Color(red: 0.95, green: 0.92, blue: 0.84), in: RoundedRectangle(cornerRadius: 4))
        .shadow(color: .black.opacity(0.6), radius: 24, y: 12)
        .rotationEffect(.degrees(moment.index.isMultiple(of: 2) ? -0.8 : 0.7))
        .offset(y: moment.beat * 3)
    }
}

/// Words surface from below and ride a swell that grows with the beat.
struct WaveRiderLyrics: View {
    let moment: LyricMoment

    var body: some View {
        let font = moment.fontSize * 0.86
        let rows = moment.rows(columns: 20)
        let starts = moment.wordStarts
        ZStack {
            Canvas { context, size in
                for layer in 0..<3 {
                    var path = Path()
                    for step in 0...120 {
                        let u = Double(step) / 120
                        let height = size.height * (0.02 + 0.05 * Double(moment.beat))
                        let y = size.height * (0.78 + Double(layer) * 0.05) + sin(u * 11 + moment.phase * (2 + Double(layer)) + Double(layer)) * height
                        let point = CGPoint(x: u * size.width, y: y)
                        if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    context.stroke(path, with: .color(moment.accent(layer).opacity(0.75 - Double(layer) * 0.18)), lineWidth: 3)
                }
            }
            VStack(spacing: font * 0.12) {
                ForEach(rows.indices, id: \.self) { r in
                    HStack(spacing: font * 0.28) {
                        ForEach(rows[r], id: \.index) { word in
                            let arrived = moment.arrival(starts[word.index], over: 0.35)
                            let swell = sin(moment.phase * 3 - Double(word.index) * 0.8)
                            Text(word.text)
                                .font(.system(size: font, weight: .heavy, design: .rounded))
                                .lineLimit(1)
                                .minimumScaleFactor(0.4)
                                .shadow(color: moment.accent(word.index), radius: 4 + moment.beat * 14)
                                .rotationEffect(.degrees(swell * 4))
                                .offset(y: CGFloat(swell) * font * (0.06 + moment.beat * 0.14) + CGFloat(1 - arrived) * font * 0.8)
                                .opacity(arrived)
                        }
                    }
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: moment.size.width * 0.88)
        }
        .frame(width: moment.size.width, height: moment.size.height)
    }
}
