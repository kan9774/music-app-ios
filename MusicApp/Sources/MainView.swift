import SwiftUI

struct MainView: View {
    let configuration: ServerConfiguration
    @ObservedObject var session: AppSession
    @StateObject private var player = AudioPlayerModel()
    @State private var selectedTab = 0
    @State private var showPlayer = false
    @State private var showSettings = false

    var body: some View {
        TabView(selection: $selectedTab) {
            LibraryTabView(
                configuration: configuration,
                player: player,
                onOpenPlayer: { showPlayer = true },
                onOpenSettings: { showSettings = true }
            )
            .tabItem {
                Label("Biblioteca", systemImage: "music.note.list")
            }
            .tag(0)

            ListsTabView(
                configuration: configuration,
                player: player,
                onOpenPlayer: { showPlayer = true },
                onOpenSettings: { showSettings = true }
            )
            .tabItem {
                Label("Listas", systemImage: "text.badge.plus")
            }
            .tag(1)

            SearchTabView(
                configuration: configuration,
                player: player,
                onOpenPlayer: { showPlayer = true },
                onOpenSettings: { showSettings = true }
            )
            .tabItem {
                Label("Buscar", systemImage: "magnifyingglass")
            }
            .tag(2)
        }
        .tint(Color.appAccent)
        .toolbarBackground(Color.appBackground, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .sheet(isPresented: $showPlayer) {
            PlayerView(player: player, configuration: configuration)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(session: session)
        }
    }
}

struct TabSettingsButton: ToolbarContent {
    let action: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Button(action: action) {
                Image(systemName: "gearshape")
            }
        }
    }
}

struct TabPlayerInset: ViewModifier {
    @ObservedObject var player: AudioPlayerModel
    let configuration: ServerConfiguration
    let onOpenPlayer: () -> Void

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if player.currentTrack != nil {
                MiniPlayerBar(player: player, configuration: configuration, onOpen: onOpenPlayer)
            }
        }
    }
}

extension View {
    func tabPlayerInset(
        player: AudioPlayerModel,
        configuration: ServerConfiguration,
        onOpenPlayer: @escaping () -> Void
    ) -> some View {
        modifier(TabPlayerInset(player: player, configuration: configuration, onOpenPlayer: onOpenPlayer))
    }
}
