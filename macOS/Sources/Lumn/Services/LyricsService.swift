import Foundation

struct LyricLine: Identifiable, Equatable {
    let id = UUID()
    let time: TimeInterval // seconds
    let text: String
}

enum LyricsState: Equatable {
    case idle
    case loading
    case synced([LyricLine])
    case plain([String])
    case notFound
}

/// Fetches time-synced LRC lyrics from LRCLIB (same open database used by Lumn).
actor LyricsService {
    static let shared = LyricsService()

    private struct LRCLibRecord: Decodable {
        let trackName: String?
        let artistName: String?
        let syncedLyrics: String?
        let plainLyrics: String?
    }

    private var cache: [String: LyricsState] = [:]

    func fetchLyrics(title: String, artist: String, album: String, duration: TimeInterval) async -> LyricsState {
        let key = "\(artist.lowercased())|\(title.lowercased())"
        if let cached = cache[key] {
            return cached
        }

        // 1. Try exact match endpoint /api/get
        var getComps = URLComponents(string: "https://lrclib.net/api/get")!
        var items = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist)
        ]
        if !album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: album))
        }
        if duration > 1 {
            items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
        }
        getComps.queryItems = items

        if let url = getComps.url, let state = await fetchRecord(url: url) {
            cache[key] = state
            return state
        }

        // 2. Fallback to /api/search
        var searchComps = URLComponents(string: "https://lrclib.net/api/search")!
        searchComps.queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist)
        ]

        if let url = searchComps.url {
            var req = URLRequest(url: url)
            req.setValue("Lumn-Personal/1.2 (macOS)", forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 8
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, http.statusCode == 200,
               let records = try? JSONDecoder().decode([LRCLibRecord].self, from: data) {
                if let bestSynced = records.first(where: { ($0.syncedLyrics ?? "").isEmpty == false }),
                   let parsed = parseLRC(bestSynced.syncedLyrics!) {
                    let state = LyricsState.synced(parsed)
                    cache[key] = state
                    return state
                }
                if let bestPlain = records.first(where: { ($0.plainLyrics ?? "").isEmpty == false }) {
                    let lines = bestPlain.plainLyrics!
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                    let state = LyricsState.plain(lines)
                    cache[key] = state
                    return state
                }
            }
        }

        cache[key] = .notFound
        return .notFound
    }

    private func fetchRecord(url: URL) async -> LyricsState? {
        var req = URLRequest(url: url)
        req.setValue("Lumn-Personal/1.2 (macOS)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 8
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let record = try? JSONDecoder().decode(LRCLibRecord.self, from: data) else {
            return nil
        }

        if let synced = record.syncedLyrics, let parsed = parseLRC(synced), !parsed.isEmpty {
            return .synced(parsed)
        }
        if let plain = record.plainLyrics, !plain.isEmpty {
            let lines = plain
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if !lines.isEmpty {
                return .plain(lines)
            }
        }
        return nil
    }

    private func parseLRC(_ lrc: String) -> [LyricLine]? {
        let pattern = #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }

        var result: [LyricLine] = []
        for rawLine in lrc.components(separatedBy: .newlines) {
            let ns = rawLine as NSString
            let range = NSRange(location: 0, length: ns.length)
            guard let match = regex.firstMatch(in: rawLine, range: range) else { continue }

            let minStr = ns.substring(with: match.range(at: 1))
            let secStr = ns.substring(with: match.range(at: 2))
            let fracRange = match.range(at: 3)
            let text = ns.substring(with: match.range(at: 4)).trimmingCharacters(in: .whitespaces)

            let minutes = Double(minStr) ?? 0
            let seconds = Double(secStr) ?? 0
            var fraction: Double = 0
            if fracRange.location != NSNotFound {
                let fracStr = ns.substring(with: fracRange)
                let denom = pow(10.0, Double(fracStr.count))
                fraction = (Double(fracStr) ?? 0) / denom
            }

            let time = minutes * 60.0 + seconds + fraction
            result.append(LyricLine(time: time, text: text.isEmpty ? "•••" : text))
        }

        let sorted = result.sorted { $0.time < $1.time }
        return sorted.isEmpty ? nil : sorted
    }
}
