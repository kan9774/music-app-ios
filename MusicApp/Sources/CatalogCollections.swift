import SwiftUI

enum LibraryCollectionKind: Equatable {
    case album
    case genre
}

struct CatalogCollection: Identifiable {
    let id: String
    let title: String
    let tracks: [Track]

    var coverTrack: Track? {
        tracks.first
    }
}

enum CatalogGrouping {
    static func albums(from tracks: [Track]) -> [CatalogCollection] {
        grouped(tracks) { track in
            track.displayAlbum
        }
    }

    static func artists(from tracks: [Track]) -> [CatalogCollection] {
        grouped(tracks) { track in
            track.displayArtist
        }
    }

    static func genres(from tracks: [Track]) -> [CatalogCollection] {
        let withGenre = tracks.filter { track in
            !(track.genre ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return grouped(withGenre) { track in
            track.genre ?? ""
        }
    }

    private static func grouped(_ tracks: [Track], key: (Track) -> String) -> [CatalogCollection] {
        var order: [String] = []
        var buckets: [String: [Track]] = [:]
        for track in tracks {
            let name = key(track).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            if buckets[name] == nil {
                order.append(name)
                buckets[name] = []
            }
            buckets[name]?.append(track)
        }
        return order
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { CatalogCollection(id: $0, title: $0, tracks: buckets[$0] ?? []) }
    }
}

struct CatalogCollectionView: View {
    let collection: CatalogCollection
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel

    private var tracks: [Track] {
        collection.tracks
    }

    var body: some View {
        ZStack {
            AppBackground()
            if tracks.isEmpty {
                Text("No hay temas para mostrar.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, 32)
            } else {
                List {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track, configuration: configuration, player: player) {
                            player.play(
                                tracks: tracks,
                                startAt: index,
                                configuration: configuration,
                                title: collection.title
                            )
                        }
                        .listRowBackground(Color.clear)
                    }

                    Text(tracks.count == 1 ? "1 tema" : "\(tracks.count) temas")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .navigationTitle(collection.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.appBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }
}
