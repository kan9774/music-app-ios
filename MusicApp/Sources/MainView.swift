import SwiftUI
import UIKit

struct MainView: View {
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
        appearance.backgroundColor = UIColor(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 14.0 / 255.0, alpha: 1.0)
        appearance.shadowColor = UIColor(white: 1.0, alpha: 0.14)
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
        .tint(Color.appAccent)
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
            if session.serverInfo == nil {
                await session.refreshServerInfo()
            }
            YouTubeDownloadsManager.shared.configure(configuration, youtubeEnabled: session.youTubeEnabled)
            await sync.sync()
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .active {
                Task {
                    if session.serverInfo == nil {
                        await session.refreshServerInfo()
                    }
                    YouTubeDownloadsManager.shared.configure(configuration, youtubeEnabled: session.youTubeEnabled)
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
                    YouTubeDownloadsManager.shared.configure(configuration, youtubeEnabled: session.youTubeEnabled)
                    await sync.sync()
                }
            }
        }
        .onChange(of: session.youTubeEnabled) { enabled in
            YouTubeDownloadsManager.shared.configure(configuration, youtubeEnabled: enabled)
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
    let searchText: Binding<String>?
    let searchPlaceholder: String
    @State private var isSearchFocused = false

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if player.currentTrack != nil && !isSearchFocused {
                    MiniPlayerBar(player: player, configuration: configuration, onOpen: onOpenPlayer)
                }
                if let searchText = searchText {
                    BottomSearchBar(text: searchText, placeholder: searchPlaceholder) { focused in
                        isSearchFocused = focused
                    }
                }
            }
        }
    }
}

extension View {
    func tabPlayerInset(
        player: AudioPlayerModel,
        configuration: ServerConfiguration,
        onOpenPlayer: @escaping () -> Void,
        searchText: Binding<String>? = nil,
        searchPlaceholder: String = "Buscar canciones"
    ) -> some View {
        modifier(
            TabPlayerInset(
                player: player,
                configuration: configuration,
                onOpenPlayer: onOpenPlayer,
                searchText: searchText,
                searchPlaceholder: searchPlaceholder
            )
        )
    }
}
