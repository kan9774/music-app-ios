import Foundation

struct LyricLine: Identifiable, Equatable {
    let id: Int
    let time: Double?
    let text: String
}

enum LyricsTiming {
    static func isTimed(_ lines: [LyricLine]) -> Bool {
        lines.contains { $0.time != nil }
    }

    static func currentIndex(in lines: [LyricLine], at time: Double) -> Int? {
        var result: Int?
        for (index, line) in lines.enumerated() {
            guard let lineTime = line.time else { continue }
            if lineTime <= time {
                result = index
            } else {
                break
            }
        }
        return result
    }
}

enum LRCParser {
    /// Convierte un .lrc crudo en líneas de letra con o sin tiempos.
    /// Si el archivo no trae timestamps, devuelve texto plano sin resaltado.
    static func parse(_ raw: String) -> [LyricLine] {
        var timed: [(time: Double, text: String)] = []
        var plain: [String] = []

        for rawLine in raw.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }

            var timestamps: [Double] = []
            while line.hasPrefix("["), let close = line.firstIndex(of: "]") {
                let inside = String(line[line.index(after: line.startIndex)..<close])
                if let time = parseTimestamp(inside) {
                    timestamps.append(time)
                    line = String(line[line.index(after: close)...])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                } else if inside.contains(":") {
                    // Etiqueta de metadatos como [ar:...], [ti:...] o [offset:...].
                    line = String(line[line.index(after: close)...])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    break
                }
            }

            if !line.isEmpty {
                if timestamps.isEmpty {
                    plain.append(line)
                } else {
                    for time in timestamps {
                        timed.append((time: time, text: line))
                    }
                }
            }
        }

        if !timed.isEmpty {
            let sorted = timed.sorted { $0.time < $1.time }
            return sorted.enumerated().map { index, item in
                LyricLine(id: index, time: item.time, text: item.text)
            }
        }

        return plain.enumerated().map { index, text in
            LyricLine(id: index, time: nil, text: text)
        }
    }

    private static func parseTimestamp(_ value: String) -> Double? {
        guard value.range(of: #"^\d{1,3}:\d{2}([.:]\d{1,3})?$"#, options: .regularExpression) != nil,
              let colon = value.firstIndex(of: ":") else {
            return nil
        }
        let minutesText = String(value[..<colon])
        let rest = String(value[value.index(after: colon)...]).replacingOccurrences(of: ":", with: ".")
        guard let minutes = Double(minutesText), let seconds = Double(rest) else { return nil }
        return minutes * 60 + seconds
    }
}

final class LyricsLoader: ObservableObject {
    @Published private(set) var lines: [LyricLine] = []
    @Published private(set) var isLoading = false

    private let client: APIClient
    private var loadedKey: String?

    init(configuration: ServerConfiguration) {
        self.client = APIClient(configuration: configuration)
    }

    @MainActor
    func load(for track: Track) async {
        let key = "\(track.id)-\(track.revision ?? 0)"
        guard loadedKey != key else { return }
        loadedKey = key
        lines = []
        isLoading = true

        if let local = DownloadsManager.shared.localLyricsText(for: track.id),
           !local.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines = LRCParser.parse(local)
            isLoading = false
            return
        }

        if track.has_lyrics == false {
            isLoading = false
            return
        }

        guard NetworkMonitor.shared.isConnected else {
            isLoading = false
            return
        }

        do {
            let raw = try await client.fetchLyrics(trackID: track.id)
            guard loadedKey == key else { return }
            if let raw = raw {
                lines = LRCParser.parse(raw)
            } else {
                lines = []
            }
        } catch is CancellationError {
            if loadedKey == key {
                isLoading = false
            }
            return
        } catch {
            guard loadedKey == key else { return }
            lines = []
        }
        isLoading = false
    }
}
