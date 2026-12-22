import Foundation

enum LRCParser {
    /// Convierte un .lrc crudo en líneas de letra sin timestamps ni etiquetas de metadatos.
    static func plainLines(from raw: String) -> [String] {
        var result: [String] = []
        for rawLine in raw.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }

            while line.hasPrefix("["), let close = line.firstIndex(of: "]") {
                let inside = String(line[line.index(after: line.startIndex)..<close])
                if isTimestamp(inside) {
                    line = String(line[line.index(after: close)...])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    if inside.contains(":") {
                        line = ""
                    }
                    break
                }
            }

            if !line.isEmpty {
                result.append(line)
            }
        }
        return result
    }

    private static func isTimestamp(_ value: String) -> Bool {
        value.range(of: #"^\d{1,3}:\d{2}([.:]\d{1,3})?$"#, options: .regularExpression) != nil
    }
}

final class LyricsLoader: ObservableObject {
    @Published private(set) var lines: [String] = []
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
            lines = LRCParser.plainLines(from: local)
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
                lines = LRCParser.plainLines(from: raw)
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
