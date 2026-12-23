import SwiftUI

/// Portada de una playlist calculada a partir de sus temas en orden.
///
/// - Vacía o sin temas con portada: nota musical.
/// - 1 a 3 portadas distintas: la del primer tema con portada.
/// - 4 o más portadas distintas: mosaico 2x2 con las primeras 4.
struct PlaylistCoverView: View {
    let tracks: [Track]
    let configuration: ServerConfiguration
    let displaySize: CGFloat
    var cornerRadius: CGFloat = 8

    @State private var resolvedKey = ""
    @State private var resolvedTracks: [Track] = []

    private var candidates: [Track] {
        tracks.filter { $0.has_cover != false }
    }

    private var coverKey: String {
        let items = candidates
            .map { "\($0.id)-\($0.revision ?? 0)" }
            .joined(separator: "|")
        return "\(configuration.baseURL.absoluteString)|\(displaySize)|\(items)"
    }

    private var pixelSize: Int {
        if displaySize > 120 { return 600 }
        if displaySize > 60 { return 300 }
        return 96
    }

    private var shownTracks: [Track] {
        if !candidates.isEmpty && resolvedKey == coverKey {
            return resolvedTracks
        }
        return Array(candidates.prefix(1))
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.white.opacity(0.08))

            let shown = shownTracks
            if shown.isEmpty {
                Image(systemName: "music.note")
                    .font(.system(size: max(14, displaySize * 0.32), weight: .semibold))
                    .foregroundStyle(.secondary)
            } else if shown.count >= 4 {
                mosaic(Array(shown.prefix(4)))
            } else {
                coverTile(shown[0], size: displaySize)
            }
        }
        .frame(width: displaySize, height: displaySize)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: coverKey) {
            let key = coverKey
            let candidates = self.candidates
            guard !candidates.isEmpty else {
                resolvedTracks = []
                resolvedKey = key
                return
            }
            let resolved = await resolveCovers(candidates)
            guard !Task.isCancelled else { return }
            resolvedTracks = resolved
            resolvedKey = key
        }
    }

    private func mosaic(_ items: [Track]) -> some View {
        let gap: CGFloat = max(1, displaySize * 0.02)
        let tileSize = (displaySize - gap) / 2
        return VStack(spacing: gap) {
            HStack(spacing: gap) {
                coverTile(items[0], size: tileSize)
                coverTile(items[1], size: tileSize)
            }
            HStack(spacing: gap) {
                coverTile(items[2], size: tileSize)
                coverTile(items[3], size: tileSize)
            }
        }
    }

    private func coverTile(_ track: Track, size: CGFloat) -> some View {
        CoverImage(
            track: track,
            pixelSize: pixelSize,
            displaySize: size,
            configuration: configuration
        )
    }

    private func resolveCovers(_ candidates: [Track]) async -> [Track] {
        var seen = Set<String>()
        var result: [Track] = []
        for track in candidates {
            if Task.isCancelled { return result }
            let identity: String
            if let loaded = await CoverCache.shared.imageAndIdentity(
                for: track,
                size: pixelSize,
                configuration: configuration
            ) {
                identity = loaded.identity
            } else if track.has_cover == true {
                // Sin red o sin caché local: se conserva el lugar de la portada
                // conocida y se agrupan los temas de un mismo álbum.
                identity = fallbackIdentity(for: track)
            } else {
                continue
            }
            if seen.insert(identity).inserted {
                result.append(track)
                if result.count == 4 { break }
            }
        }
        return result
    }

    private func fallbackIdentity(for track: Track) -> String {
        let album = (track.album ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = (track.artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !album.isEmpty {
            let key = "\(artist)|\(album)".folding(
                options: [.diacriticInsensitive, .caseInsensitive],
                locale: .current
            )
            return "album|\(key)"
        }
        return "track|\(track.id)"
    }
}
