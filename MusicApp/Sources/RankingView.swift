import SwiftUI

/// Pantalla inicial de Buscar cuando no hay texto: solo la tarjeta de acceso
/// al ranking musical por país, con collage de portadas.
struct RankingHomeView: View {
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @ObservedObject var preview: ExplorePreviewPlayer
    let rankingEnabled: Bool

    @AppStorage("ranking.country") private var storedCountry = "UY"
    @State private var items: [RankingItem] = []
    @State private var activeToken = 0

    private static let countries: [(code: String, name: String)] = [
        ("UY", "Uruguay"),
        ("AR", "Argentina"),
        ("US", "EE.UU."),
        ("GB", "Inglaterra")
    ]

    private var selectedCountry: String {
        let code = storedCountry.uppercased()
        return Self.countries.contains(where: { $0.code == code }) ? code : "UY"
    }

    private var countryName: String {
        Self.countries.first(where: { $0.code == selectedCountry })?.name ?? "Uruguay"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                NavigationLink {
                    RankingView(
                        configuration: configuration,
                        player: player,
                        preview: preview,
                        rankingEnabled: rankingEnabled
                    )
                } label: {
                    RankingCardView(
                        title: "Ranking musical",
                        subtitle: "Lo más popular de YouTube en \(countryName).",
                        items: items,
                        size: 160
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Abrir ranking musical")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.immediately)
        .task(id: "\(rankingEnabled)|\(selectedCountry)") {
            await load()
        }
    }

    @MainActor
    private func load() async {
        activeToken += 1
        let token = activeToken
        guard rankingEnabled else {
            items = []
            return
        }
        do {
            let fetched = try await APIClient(configuration: configuration)
                .fetchRanking(country: selectedCountry)
            guard token == activeToken, !Task.isCancelled else { return }
            items = Array((fetched.songItems + fetched.mixItems).prefix(4))
        } catch {
            guard token == activeToken, !Task.isCancelled else { return }
            items = []
        }
    }
}

private struct RankingCardView: View {
    let title: String
    let subtitle: String
    let items: [RankingItem]
    let size: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                RankingCollageView(items: items, size: size)

                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.72)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text("Por país")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white.opacity(0.8))
                }
                .padding(12)
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.appLine, lineWidth: 1)
            )

            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: size, alignment: .leading)
        }
        .frame(width: size, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private struct RankingCollageView: View {
    let items: [RankingItem]
    let size: CGFloat

    private let gap: CGFloat = 2

    var body: some View {
        let tileSize = (size - gap) / 2
        VStack(spacing: gap) {
            HStack(spacing: gap) {
                tile(0, size: tileSize)
                tile(1, size: tileSize)
            }
            HStack(spacing: gap) {
                tile(2, size: tileSize)
                tile(3, size: tileSize)
            }
        }
        .frame(width: size, height: size)
        .background(Color.appSurface)
        .clipShape(RoundedRectangle(cornerRadius: 0, style: .continuous))
    }

    @ViewBuilder
    private func tile(_ index: Int, size: CGFloat) -> some View {
        if index < items.count,
           let raw = items[index].thumbnail,
           !raw.isEmpty {
            RemoteArtworkImage(urlString: raw, displaySize: size, cornerRadius: 0)
        } else {
            ZStack {
                Color.appSurface
                Image(systemName: "music.note")
                    .font(.system(size: max(14, size * 0.3), weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(width: size, height: size)
        }
    }
}

/// Pantalla principal de Buscar cuando no hay texto: ranking musical de
/// YouTube por país (`GET /api/v1/ranking`), con canciones y mixes aparte.
struct RankingView: View {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.dismiss) private var dismiss
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    @ObservedObject var preview: ExplorePreviewPlayer
    let rankingEnabled: Bool

    @AppStorage("ranking.country") private var storedCountry = "UY"

    @State private var response: RankingResponse?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var activeToken = 0

    private struct CountryOption: Identifiable {
        let code: String
        let name: String

        var id: String { code }
    }

    private static let countries: [CountryOption] = [
        CountryOption(code: "UY", name: "Uruguay"),
        CountryOption(code: "AR", name: "Argentina"),
        CountryOption(code: "US", name: "EE.UU."),
        CountryOption(code: "GB", name: "Inglaterra")
    ]

    private var selectedCountry: String {
        let code = storedCountry.uppercased()
        return Self.countries.contains(where: { $0.code == code }) ? code : "UY"
    }

    private var countryName: String {
        Self.countries.first(where: { $0.code == selectedCountry })?.name ?? "Uruguay"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                countryPicker

                if let message = preview.errorMessage {
                    previewErrorBanner(message)
                }

                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.immediately)
        .task(id: "\(rankingEnabled)|\(selectedCountry)") {
            await load(country: selectedCountry)
        }
        .onAppear {
            if storedCountry != selectedCountry {
                storedCountry = selectedCountry
            }
        }
        .onDisappear {
            preview.stop()
        }
        .navigationTitle("Ranking musical")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbarBackground(Color.appBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button {
                    preview.stop()
                    dismiss()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.semibold))
                        Text("Volver")
                            .font(.body.weight(.medium))
                    }
                    .foregroundStyle(theme.accent.color)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Volver")
            }
        }
    }

    private var header: some View {
        Text("Lo más popular de YouTube en \(countryName).")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private var countryPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Self.countries, id: \.code) { option in
                    Button {
                        selectCountry(option.code)
                    } label: {
                        Text(option.name)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(
                                option.code == selectedCountry ? Color.appOnAccent : Color.white
                            )
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                Capsule().fill(
                                    option.code == selectedCountry
                                        ? theme.accent.color
                                        : Color.appSurfaceElevated
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ranking de \(option.name)")
                    .accessibilityAddTraits(
                        option.code == selectedCountry ? .isSelected : []
                    )
                }
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private var content: some View {
        if !rankingEnabled {
            unavailableCard
        } else if isLoading && response == nil {
            VStack(spacing: 10) {
                ProgressView()
                    .tint(theme.accent.color)
                Text("Cargando ranking…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
        } else if let error = errorMessage, response == nil {
            errorCard(error)
        } else if let response = response {
            VStack(alignment: .leading, spacing: 16) {
                if response.stale == true {
                    staleBanner
                }
                if let updated = formattedUpdated(response.updated_at) {
                    Text("Actualizado: \(updated)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                rankingSection(
                    title: "Canciones",
                    items: response.songItems,
                    emptyMessage: "No hay canciones en el ranking de \(countryName) en este momento."
                )

                if !response.mixItems.isEmpty {
                    rankingSection(
                        title: "Mixes",
                        items: response.mixItems,
                        emptyMessage: "No hay mixes en el ranking de \(countryName) en este momento."
                    )
                }

                if isLoading {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(theme.accent.color)
                        Text("Actualizando…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } else {
            EmptyView()
        }
    }

    private var unavailableCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.bar.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.secondary)
            Text("El ranking no está disponible en este servidor.")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text("Actualizá la PC a una versión de Music-App que tenga la capacidad de ranking habilitada.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.appSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.appLine, lineWidth: 1)
        )
    }

    private func errorCard(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundStyle(Color.appWarning)
            Text("No se pudo cargar el ranking")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.footnote)
                .foregroundStyle(Color.appError)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("Reintentar") {
                Task { await load(country: selectedCountry) }
            }
            .buttonStyle(CompactButtonStyle())
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.appSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.appLine, lineWidth: 1)
        )
    }

    private var staleBanner: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.appWarning)
            Text("Caché vieja: no se pudo actualizar el ranking; se muestra la última copia guardada.")
                .font(.footnote)
                .foregroundStyle(Color.appError)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.appError.opacity(0.08))
        )
    }

    private func previewErrorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.appWarning)
            Text(message)
                .font(.footnote)
                .foregroundStyle(Color.appError)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.appError.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private func rankingSection(
        title: String,
        items: [RankingItem],
        emptyMessage: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                if !items.isEmpty {
                    Text("· \(items.count)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }

            if items.isEmpty {
                Text(emptyMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.appSurface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.appLine, lineWidth: 1)
                    )
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        if index > 0 {
                            Divider()
                                .overlay(Color.appLine)
                                .padding(.leading, 12)
                        }
                        RankingRow(
                            item: item.asSearchItem,
                            configuration: configuration,
                            preview: preview
                        ) {
                            preview.toggle(
                                videoID: item.video_id,
                                duration: item.duration,
                                configuration: configuration
                            ) {
                                player.pause()
                            }
                        }
                        .padding(.horizontal, 12)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.appSurface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.appLine, lineWidth: 1)
                )
            }
        }
        .padding(.bottom, title == "Canciones" ? 4 : 0)
    }

    @MainActor
    private func load(country: String) async {
        activeToken += 1
        let token = activeToken
        errorMessage = nil

        guard rankingEnabled else {
            isLoading = false
            response = nil
            return
        }

        isLoading = true
        do {
            let fetched = try await APIClient(configuration: configuration)
                .fetchRanking(country: country)
            guard token == activeToken, !Task.isCancelled else { return }
            response = fetched
            isLoading = false
        } catch is CancellationError {
            guard token == activeToken else { return }
            isLoading = false
        } catch {
            guard token == activeToken, !Task.isCancelled else { return }
            errorMessage = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
            response = nil
            isLoading = false
        }
    }

    private func selectCountry(_ code: String) {
        guard code != selectedCountry else { return }
        preview.stop()
        response = nil
        errorMessage = nil
        storedCountry = code
    }

    private func formattedUpdated(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var date = iso.date(from: raw)
        if date == nil {
            iso.formatOptions = [.withInternetDateTime]
            date = iso.date(from: raw)
        }
        guard let date = date else { return raw }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es_UY")
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

private struct RankingRow: View {
    @EnvironmentObject private var theme: ThemeStore
    let item: SearchItem
    let configuration: ServerConfiguration
    @ObservedObject var preview: ExplorePreviewPlayer
    let onPreview: () -> Void

    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var youTubeDownloads = YouTubeDownloadsManager.shared

    private var status: TrackDownloadStatus {
        DownloadStatusResolver.status(for: item, libraryTrack: libraryTrack)
    }

    private var isPreviewing: Bool {
        preview.isActive(item.video_id)
    }

    private var isPreviewLoading: Bool {
        isPreviewing && preview.isLoading
    }

    private var previewAccessibilityLabel: String {
        if isPreviewLoading {
            return "Cargando preescucha de \(item.displayTitle). Tocar para detener"
        }
        if isPreviewing {
            return "Detener preescucha de \(item.displayTitle)"
        }
        return "Escuchar 30 segundos de \(item.displayTitle)"
    }

    private var libraryTrack: Track? {
        rankingLibraryTrack(for: item)
    }

    var body: some View {
        HStack(spacing: 6) {
            info

            if let track = libraryTrack {
                LikeButton(track: track, iconSize: 18, width: 32, height: 44)
            }

            Button(action: onPreview) {
                Group {
                    if isPreviewLoading {
                        ProgressView()
                            .tint(theme.accent.color)
                    } else if isPreviewing {
                        Image(systemName: "stop.circle.fill")
                            .font(.title3)
                            .foregroundStyle(theme.accent.color)
                    } else {
                        Image(systemName: "play.circle")
                            .font(.title3)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .frame(minWidth: 34, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(previewAccessibilityLabel)

            DownloadStatusControl(status: status, showLabel: true) {
                DownloadStatusAction.perform(
                    for: item,
                    libraryTrack: libraryTrack,
                    status: status
                )
            }
        }
        .padding(.vertical, 2)
    }

    private var info: some View {
        HStack(spacing: 12) {
            thumbnail
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayTitle)
                    .font(.body)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(item.displayChannel)
                    if let duration = item.duration_seconds {
                        Text("·")
                        Text(duration.formattedDuration)
                            .monospacedDigit()
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 4)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let raw = item.thumbnail_url,
           !raw.isEmpty,
           let url = URL(string: raw) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                default:
                    thumbnailPlaceholder
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        } else {
            thumbnailPlaceholder
        }
    }

    private var thumbnailPlaceholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.appSurfaceElevated)
            Image(systemName: "music.note")
                .font(.body.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(width: 48, height: 48)
    }
}

private func rankingLibraryTrack(for item: SearchItem) -> Track? {
    let catalog = LocalCatalog.shared
    if let trackID = item.track_id, let track = catalog.track(id: trackID) {
        return track
    }
    if let track = catalog.track(id: item.video_id) {
        return track
    }
    guard item.in_library == true else { return nil }
    let wantedTitle = rankingNormalize(item.displayTitle)
    let wantedChannel = rankingNormalize(item.displayChannel)
    return catalog.tracks.first { track in
        guard rankingNormalize(track.title) == wantedTitle else { return false }
        if wantedChannel.isEmpty { return true }
        return rankingNormalize(track.displayArtist) == wantedChannel
    } ?? catalog.tracks.first { rankingNormalize($0.title) == wantedTitle }
}

private func rankingNormalize(_ text: String) -> String {
    text
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
}
