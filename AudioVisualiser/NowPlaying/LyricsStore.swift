import Foundation

struct LyricLine: Equatable, Sendable {
    var time: Double
    var text: String
}

enum LyricsScript: String, CaseIterable, Identifiable {
    case native
    case english

    var id: String { rawValue }
    var displayName: String { self == .native ? "Native" : "English" }
}

/// One song in both writings. For a song that only exists in English letters the two are the same.
struct Lyrics: Equatable, Sendable {
    var native: [LyricLine]
    var english: [LyricLine]

    func lines(_ script: LyricsScript) -> [LyricLine] {
        script == .native ? native : english
    }
}

struct LyricsQuery: Equatable, Sendable {
    var title: String
    var artist: String
    var duration: Double

    var key: String { "\(title)|\(artist)|\(Int(duration))" }
}

/// Line-synced lyrics from lrclib.net, asked for only while lyrics mode is on screen.
@MainActor
final class LyricsStore: ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case synced(Lyrics)
        case missing
        case offline
    }

    @Published private(set) var state: State = .idle
    private static var cache: [String: Lyrics] = [:]
    private var currentKey = ""
    private var task: Task<Void, Never>?

    func load(_ query: LyricsQuery?) {
        guard let query else {
            task?.cancel()
            currentKey = ""
            state = .idle
            return
        }
        guard query.key != currentKey || state == .offline else { return }
        currentKey = query.key
        task?.cancel()
        if let lyrics = Self.cache[query.key] {
            state = Self.state(for: lyrics)
            return
        }
        state = .loading
        task = Task {
            do {
                let lyrics = try await Self.fetch(query)
                guard !Task.isCancelled else { return }
                Self.cache[query.key] = lyrics
                state = Self.state(for: lyrics)
            } catch {
                guard !Task.isCancelled else { return }
                state = .offline
            }
        }
    }

    private static func state(for lyrics: Lyrics) -> State {
        lyrics.native.isEmpty ? .missing : .synced(lyrics)
    }

    private struct Record: Decodable {
        var duration: Double?
        var syncedLyrics: String?
    }

    private nonisolated static func fetch(_ query: LyricsQuery) async throws -> Lyrics {
        let title = cleaned(query.title)
        let artist = query.artist.components(separatedBy: CharacterSet(charactersIn: ",&")).first?
            .trimmingCharacters(in: .whitespaces) ?? query.artist
        let searches = [
            ["track_name": query.title, "artist_name": query.artist],
            ["track_name": title, "artist_name": artist],
            ["q": "\(title) \(artist)"],
            ["track_name": title]
        ]
        var natives: [[LyricLine]] = []
        var latins: [[LyricLine]] = []
        for (attempt, parameters) in searches.enumerated() {
            // The title-only search is a last resort: it can land on another song of the same name.
            if attempt == searches.count - 1, !(natives.isEmpty && latins.isEmpty) { break }
            let records: [Record]
            do {
                records = try await search(parameters)
            } catch {
                if natives.isEmpty && latins.isEmpty { throw error }
                break
            }
            // A different cut of the song would drift out of sync, so the length has to match.
            let matches = records
                .filter { !($0.syncedLyrics ?? "").isEmpty }
                .map { (record: $0, gap: query.duration > 0 ? abs(($0.duration ?? 0) - query.duration) : 0) }
                .filter { $0.gap <= 4 }
                .sorted { $0.gap < $1.gap }
            for match in matches {
                let lines = parse(match.record.syncedLyrics ?? "")
                guard !lines.isEmpty else { continue }
                // Repeat uploads of one timing are kept: each is a vote for it.
                if isLatin(lines) {
                    latins.append(lines)
                } else {
                    natives.append(lines)
                }
            }
            if !natives.isEmpty && !latins.isEmpty { break }
        }
        return choose(natives: natives, latins: latins)
    }

    /// Anyone can upload timings, and some are far off. The version the others agree with wins, and a
    /// typed English one is only used if it keeps time with it; otherwise the native lines are spelled out.
    private nonisolated static func choose(natives: [[LyricLine]], latins: [[LyricLine]]) -> Lyrics {
        func consensus(_ candidates: [[LyricLine]]) -> [LyricLine]? {
            let scores = candidates.indices.map { i in
                candidates.indices.filter { $0 != i }.reduce(0) { $0 + agreement(candidates[i], candidates[$1]) }
            }
            // On a tie the earlier one stays, which is the closest in length to the song.
            guard let best = scores.indices.max(by: { scores[$0] < scores[$1] }) else { return nil }
            return candidates[scores.firstIndex(of: scores[best]) ?? best]
        }
        guard let native = consensus(natives) else {
            let latin = consensus(latins) ?? []
            return Lyrics(native: latin, english: latin)
        }
        let typed = latins.map { (lines: $0, score: agreement($0, native)) }.max { $0.score < $1.score }
        let english: [LyricLine]
        if let typed, typed.score >= 0.65 {
            english = typed.lines
        } else {
            english = native.map { LyricLine(time: $0.time, text: romanized($0.text)) }
        }
        return Lyrics(native: native, english: english)
    }

    /// The share of lines that start together in two versions, counted from both sides.
    private nonisolated static func agreement(_ a: [LyricLine], _ b: [LyricLine]) -> Double {
        let first = a.filter { !$0.text.isEmpty }.map(\.time)
        let second = b.filter { !$0.text.isEmpty }.map(\.time)
        guard !first.isEmpty, !second.isEmpty else { return 0 }
        func share(_ these: [Double], _ those: [Double]) -> Double {
            Double(these.filter { time in those.contains { abs($0 - time) <= 0.8 } }.count) / Double(these.count)
        }
        return (share(first, second) + share(second, first)) / 2
    }

    private nonisolated static func search(_ parameters: [String: String]) async throws -> [Record] {
        var components = URLComponents(string: "https://lrclib.net/api/search")!
        components.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: components.url!, timeoutInterval: 12)
        request.setValue("Pulsewave", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode([Record].self, from: data)
    }

    private nonisolated static func isLatin(_ lines: [LyricLine]) -> Bool {
        let letters = lines.flatMap { $0.text.unicodeScalars }.filter { $0.properties.isAlphabetic }
        return letters.filter { $0.value < 0x250 }.count * 10 >= letters.count * 7
    }

    /// Spells a line out in English letters on the Mac, for songs nobody has typed up that way.
    nonisolated static func romanized(_ text: String) -> String {
        guard var latin = text.applyingTransform(.toLatin, reverse: false) else { return text }
        if text.unicodeScalars.contains(where: { (0x0B80...0x0BFF).contains($0.value) }) {
            // The strict transliteration reads oddly for Tamil, so use the everyday spellings.
            for (strict, everyday) in [("ḻ", "zh"), ("ñc", "nj"), ("cc", "ch"), ("c", "s"), ("ṟṟ", "tr"), ("ṉṟ", "ndr")] {
                latin = latin.replacingOccurrences(of: strict, with: everyday)
            }
        }
        return latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin
    }

    /// Drops the "(From ...)", "[Remastered]" and " - Single" style suffixes players add.
    private nonisolated static func cleaned(_ title: String) -> String {
        let bare = title
            .replacingOccurrences(of: #"\s*[\(\[].*?[\)\]]"#, with: "", options: .regularExpression)
            .components(separatedBy: " - ").first?
            .trimmingCharacters(in: .whitespaces) ?? ""
        return bare.isEmpty ? title : bare
    }

    private nonisolated static func parse(_ lrc: String) -> [LyricLine] {
        lrc.split(whereSeparator: \.isNewline).compactMap { row -> LyricLine? in
            guard row.first == "[", let close = row.firstIndex(of: "]") else { return nil }
            let stamp = row[row.index(after: row.startIndex)..<close].split(separator: ":")
            guard stamp.count == 2, let minutes = Double(stamp[0]), let seconds = Double(stamp[1]) else { return nil }
            let text = row[row.index(after: close)...].trimmingCharacters(in: .whitespaces)
            return LyricLine(time: minutes * 60 + seconds, text: text)
        }
        .sorted { $0.time < $1.time }
    }
}
