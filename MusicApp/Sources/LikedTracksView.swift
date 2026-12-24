import SwiftUI

struct LikedTracksLibraryRow: View {
    @EnvironmentObject private var theme: ThemeStore
    let tracks: [Track]
    let subtitle: String
    let configuration: ServerConfiguration

    var body: some View {
        HStack(spacing: 12) {
            PlaylistCoverView(
                tracks: tracks,
                configuration: configuration,
                displaySize: 56,
                cornerRadius: 6
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: "heart.fill")
                        .font(.caption)
                        .foregroundStyle(theme.accent.color)
                    Text("Tus me gusta")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct LikedTracksView: View {
    @EnvironmentObject private var theme: ThemeStore
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var taste = TasteStore.shared
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var network = NetworkMonitor.shared

    @State private var showDownloadAllConfirmation = false
    @State private var showRemoveDownloadsConfirmation = false
    @State private var artworkColor: Color?

    private var tracks: [Track] {
        taste.likedEntries.map { entry in
            catalog.track(id: entry.id) ?? entry.asTrack()
        }
    }

    private var coverTrack: Track? {
        tracks.first { $0.has_cover != false }
    }

    private var coverKey: String {
        let ids = tracks.map { "\($0.id)-\($0.revision ?? 0)" }.joined(separator: "|")
        return "\(configuration.baseURL.absoluteString)|\(ids)"
    }

    private var downloadedCount: Int {
        tracks.filter { downloads.isDownloaded($0.id) }.count
    }

    private var allTracksDownloaded: Bool {
        !tracks.isEmpty && downloadedCount == tracks.count
    }

    private var subtitleText: String {
        tracks.count == 1 ? "1 tema" : "\(tracks.count) temas"
    }

    var body: some View {
        ZStack {
            SpotifyDetailBackground(color: artworkColor)

            List {
                heroSection

                if !network.isConnected {
                    offlineNotice
                }

                if tracks.isEmpty {
                    emptyState
                } else {
                    trackRows
                    footer
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task(id: coverKey) {
            await loadArtworkColor()
        }
        .alert("Descargar Tus me gusta", isPresented: $showDownloadAllConfirmation) {
            Button("Descargar") {
                downloads.downloadAll(tracks: tracks)
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se van a descargar \(tracks.count) \(tracks.count == 1 ? "tema" : "temas") de esta lista.")
        }
        .alert("Quitar descargas", isPresented: $showRemoveDownloadsConfirmation) {
            Button("Quitar descargas", role: .destructive) {
                downloads.deleteDownloads(for: tracks.map { $0.id })
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se van a quitar las descargas de los temas de esta lista del dispositivo. La biblioteca del servidor no se modifica.")
        }
    }

    private var heroSection: some View {
        DetailHeroHeader(title: "Tus me gusta", subtitle: subtitleText) {
            PlaylistCoverView(
                tracks: tracks,
                configuration: configuration,
                displaySize: 230,
                cornerRadius: 12
            )
        } actions: {
            actionsRow
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 12, trailing: 20))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var actionsRow: some View {
        HStack(spacing: 18) {
            Button {
                showDownloadAllConfirmation = true
            } label: {
                Image(systemName: allTracksDownloaded ? "checkmark.circle.fill" : "arrow.down.circle")
                    .font(.title3)
                    .foregroundStyle(allTracksDownloaded ? Color.appSuccess : Color.white.opacity(0.9))
                    .frame(width: 36, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(tracks.isEmpty || allTracksDownloaded || !network.isConnected)
            .accessibilityLabel("Descargar Tus me gusta")

            Menu {
                Button {
                    showDownloadAllConfirmation = true
                } label: {
                    Label("Descargar todo", systemImage: "arrow.down.circle")
                }
                .disabled(tracks.isEmpty || allTracksDownloaded || !network.isConnected)

                Button(role: .destructive) {
                    showRemoveDownloadsConfirmation = true
                } label: {
                    Label("Quitar descargas de esta lista", systemImage: "trash")
                }
                .disabled(downloadedCount == 0)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Opciones de Tus me gusta")

            Spacer(minLength: 8)

            DetailShufflePlayButtons(
                player: player,
                canPlay: !tracks.isEmpty,
                onShuffle: {
                    guard !tracks.isEmpty else { return }
                    player.playShuffled(
                        tracks: tracks,
                        configuration: configuration,
                        title: "Tus me gusta"
                    )
                },
                onPlay: {
                    guard !tracks.isEmpty else { return }
                    player.play(
                        tracks: tracks,
                        startAt: 0,
                        configuration: configuration,
                        title: "Tus me gusta"
                    )
                }
            )
        }
    }

    private var offlineNotice: some View {
        Text("Sin conexión con la PC. Solo se pueden reproducir los temas descargados.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowBackground(Color.clear)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Text("Todavía no marcaste temas con ♥.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("Tocá el corazón en el reproductor o en el menú ⋯ de un tema.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 24)
        .listRowBackground(Color.clear)
    }

    @ViewBuilder
    private var trackRows: some View {
        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
            TrackRow(
                track: track,
                configuration: configuration,
                player: player
            ) {
                player.play(
                    tracks: tracks,
                    startAt: index,
                    configuration: configuration,
                    title: "Tus me gusta"
                )
            }
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    private var footer: some View {
        if !tracks.isEmpty {
            Text(subtitleText)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
        }
    }

    @MainActor
    private func loadArtworkColor() async {
        guard let track = coverTrack else {
            artworkColor = nil
            return
        }
        let color = await CoverCache.shared.averageColor(
            for: track,
            size: 300,
            configuration: configuration
        )
        guard !Task.isCancelled else { return }
        artworkColor = color
    }
}
