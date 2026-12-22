import SwiftUI

struct ListDetailView: View {
    let userList: UserList
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var downloads = DownloadsManager.shared

    init(
        userList: UserList,
        configuration: ServerConfiguration,
        player: AudioPlayerModel
    ) {
        self.userList = userList
        self.configuration = configuration
        self.player = player
    }

    private var currentList: UserList {
        catalog.list(id: userList.id) ?? userList
    }

    private var tracks: [Track] {
        catalog.tracks(inList: userList.id)
    }

    private var isOfflineEnabled: Bool {
        downloads.isOfflineList(userList.id)
    }

    private var offlineSummary: String {
        if isOfflineEnabled {
            let downloaded = tracks.filter { downloads.isDownloaded($0.id) }.count
            return "Disponible sin conexión · \(downloaded) de \(tracks.count) descargados"
        }
        return "Descargá los temas de esta lista para escucharla sin red."
    }

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 0) {
                offlineToggle
                content
            }
        }
        .navigationTitle(currentList.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var offlineToggle: some View {
        Toggle(isOn: Binding(
            get: { isOfflineEnabled },
            set: { enabled in
                downloads.setOfflineList(listID: userList.id, enabled: enabled, catalog: catalog)
            }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Disponible sin conexión")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(offlineSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Color.appAccent)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.05))
    }

    @ViewBuilder
    private var content: some View {
        if tracks.isEmpty {
            Text("Esta lista está vacía.")
                .foregroundStyle(.secondary)
        } else {
            List {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                    TrackRow(track: track, configuration: configuration) {
                        player.play(
                            tracks: tracks,
                            startAt: index,
                            configuration: configuration,
                            title: currentList.name
                        )
                    }
                    .listRowBackground(Color.clear)
                }
                footer
                    .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    @ViewBuilder
    private var footer: some View {
        if !tracks.isEmpty {
            Text("\(tracks.count) temas")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }
}
