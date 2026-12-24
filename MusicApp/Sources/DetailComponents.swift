import SwiftUI

/// Fondo degradado que parte del color promedio de la portada y termina en el
/// fondo de la app. Se usa en los detalles estilo Spotify.
struct SpotifyDetailBackground: View {
    let color: Color?

    var body: some View {
        LinearGradient(
            colors: [
                (color ?? Color.appSurface).opacity(0.9),
                Color.appBackground,
                Color.appBackground
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.35), value: color)
    }
}

/// Portada grande, título y subtítulo centrados en la parte superior de un
/// detalle. Las acciones se ubican debajo del título.
struct DetailHeroHeader<Cover: View, Actions: View>: View {
    let title: String
    let subtitle: String?
    let cover: Cover
    let actions: Actions

    init(
        title: String,
        subtitle: String?,
        @ViewBuilder cover: () -> Cover,
        @ViewBuilder actions: () -> Actions
    ) {
        self.title = title
        self.subtitle = subtitle
        self.cover = cover()
        self.actions = actions()
    }

    var body: some View {
        VStack(spacing: 18) {
            cover

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                if let subtitle = subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            actions
        }
        .padding(.top, 8)
    }
}

struct DetailShufflePlayButtons: View {
    @EnvironmentObject private var theme: ThemeStore
    @ObservedObject var player: AudioPlayerModel
    let canPlay: Bool
    let onShuffle: () -> Void
    let onPlay: () -> Void

    var body: some View {
        HStack(spacing: 22) {
            Button(action: onShuffle) {
                Image(systemName: "shuffle")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(player.shuffleEnabled ? theme.accent.color : Color.white.opacity(0.85))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(!canPlay)
            .opacity(canPlay ? 1 : 0.4)
            .accessibilityLabel("Reproducir aleatorio")

            Button(action: onPlay) {
                Image(systemName: "play.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Color.appOnAccent)
                    .frame(width: 56, height: 56)
                    .background(
                        Circle().fill(theme.accent.color)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canPlay)
            .opacity(canPlay ? 1 : 0.4)
            .accessibilityLabel("Reproducir")
        }
    }
}

struct RemoteArtworkImage: View {
    let urlString: String?
    let displaySize: CGFloat
    var cornerRadius: CGFloat = 8

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.appSurface
                    Image(systemName: "music.note")
                        .font(.system(size: max(16, displaySize * 0.3), weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: displaySize, height: displaySize)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: urlString ?? "") {
            image = nil
            guard let raw = urlString, let url = URL(string: raw) else { return }
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard let http = response as? HTTPURLResponse,
                      (200...299).contains(http.statusCode),
                      let loaded = UIImage(data: data) else { return }
                guard !Task.isCancelled else { return }
                image = loaded
            } catch {
                // Se mantiene el placeholder.
            }
        }
    }
}

/// Carga la portada remota en grande y expone el color promedio para el fondo.
struct RemoteArtworkHero: View {
    let urlString: String?
    let size: CGFloat
    let onColor: (Color?) -> Void

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.appSurface
                    Image(systemName: "music.note")
                        .font(.system(size: max(24, size * 0.28), weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: Color.appShadow, radius: 18, y: 10)
        .task(id: urlString ?? "") {
            image = nil
            onColor(nil)
            guard let raw = urlString, let url = URL(string: raw) else { return }
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard let http = response as? HTTPURLResponse,
                      (200...299).contains(http.statusCode),
                      let loaded = UIImage(data: data) else { return }
                guard !Task.isCancelled else { return }
                image = loaded
                if let average = ArtworkColor.averageColor(of: loaded) {
                    onColor(Color(uiColor: average))
                }
            } catch {
                // Se mantiene el placeholder.
            }
        }
    }
}
