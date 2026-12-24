import SwiftUI
import UIKit

struct MainView: View {
    @EnvironmentObject private var theme: ThemeStore
    let configuration: ServerConfiguration
    @ObservedObject var session: AppSession
    @StateObject private var player = AudioPlayerModel()
    @StateObject private var sync: SyncManager
    @ObservedObject private var network = NetworkMonitor.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab = 0
    @State private var showPlayer = false
    @State private var showSettings = false
    @State private var showCreateFlow = false
    @State private var pendingCreatedList: UserList?
    @State private var createdList: UserList?
    @State private var searchQuery = ""
    @ObservedObject private var youTubeDownloads = YouTubeDownloadsManager.shared

    init(configuration: ServerConfiguration, session: AppSession) {
        self.configuration = configuration
        _session = ObservedObject(wrappedValue: session)
        _sync = StateObject(wrappedValue: SyncManager(configuration: configuration))
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(Color.appBackground)
        appearance.shadowColor = UIColor(Color.appLine)
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
        UITabBar.appearance().isTranslucent = false
    }

    private var tabSelection: Binding<Int> {
        Binding(
            get: { selectedTab },
            set: { newValue in
                if newValue == 3 {
                    showCreateFlow = true
                } else {
                    selectedTab = newValue
                }
            }
        )
    }

    var body: some View {
        TabView(selection: tabSelection) {
            HomeTabView(
                configuration: configuration,
                player: player,
                sync: sync,
                onOpenPlayer: { showPlayer = true },
                onOpenSettings: { showSettings = true }
            )
            .tabItem {
                Label("Inicio", systemImage: "house")
            }
            .tag(0)

            SearchTabView(
                configuration: configuration,
                player: player,
                query: $searchQuery,
                youTubeEnabled: session.youTubeEnabled,
                albumsEnabled: session.albumsEnabled,
                exploreEnabled: session.exploreEnabled,
                mixesEnabled: session.mixesEnabled,
                onOpenPlayer: { showPlayer = true },
                onOpenSettings: { showSettings = true }
            )
            .tabItem {
                Label("Buscar", systemImage: "magnifyingglass")
            }
            .tag(1)

            LibraryTabView(
                configuration: configuration,
                player: player,
                sync: sync,
                onOpenPlayer: { showPlayer = true },
                onOpenSettings: { showSettings = true }
            )
            .tabItem {
                Label("Tu biblioteca", systemImage: "books.vertical")
            }
            .tag(2)

            Color.appBackground
                .ignoresSafeArea()
                .tabItem {
                    Label("Crear", systemImage: "plus.circle")
                }
                .tag(3)
        }
        .tint(theme.accent.color)
        .toolbarBackground(Color.appBackground, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .sheet(isPresented: $showPlayer) {
            PlayerView(player: player, configuration: configuration)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(session: session)
        }
        .sheet(isPresented: $showCreateFlow, onDismiss: {
            guard let created = pendingCreatedList else { return }
            pendingCreatedList = nil
            DispatchQueue.main.async {
                createdList = created
            }
        }) {
            CreatePlaylistFlow(configuration: configuration) { list in
                pendingCreatedList = list
                showCreateFlow = false
            }
        }
        .sheet(item: $createdList) { list in
            CreatedPlaylistView(
                initialList: list,
                configuration: configuration,
                player: player
            )
        }
        .task {
            DownloadsManager.shared.configure(configuration)
            player.restorePersistedQueue(configuration: configuration)
            if session.serverInfo == nil {
                await session.refreshServerInfo()
            }
            YouTubeDownloadsManager.shared.configure(
                configuration,
                youtubeEnabled: session.youTubeEnabled,
                albumsEnabled: session.albumsEnabled
            )
            await sync.sync()
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .background || newPhase == .inactive {
                player.persistPlaybackState()
            }
            if newPhase == .active {
                Task {
                    if session.serverInfo == nil {
                        await session.refreshServerInfo()
                    }
                    YouTubeDownloadsManager.shared.configure(
                        configuration,
                        youtubeEnabled: session.youTubeEnabled,
                        albumsEnabled: session.albumsEnabled
                    )
                    await sync.sync()
                }
            }
        }
        .onChange(of: network.isConnected) { connected in
            if connected {
                Task {
                    if session.serverInfo == nil {
                        await session.refreshServerInfo()
                    }
                    YouTubeDownloadsManager.shared.configure(
                        configuration,
                        youtubeEnabled: session.youTubeEnabled,
                        albumsEnabled: session.albumsEnabled
                    )
                    await sync.sync()
                }
            }
        }
        .onChange(of: session.youTubeEnabled) { enabled in
            YouTubeDownloadsManager.shared.configure(
                configuration,
                youtubeEnabled: enabled,
                albumsEnabled: session.albumsEnabled
            )
        }
        .onChange(of: session.albumsEnabled) { enabled in
            YouTubeDownloadsManager.shared.configure(
                configuration,
                youtubeEnabled: session.youTubeEnabled,
                albumsEnabled: enabled
            )
        }
        .onChange(of: youTubeDownloads.syncRequestToken) { _ in
            Task { await sync.sync(force: true) }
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
        modifier(
            TabPlayerInset(
                player: player,
                configuration: configuration,
                onOpenPlayer: onOpenPlayer
            )
        )
    }
}
