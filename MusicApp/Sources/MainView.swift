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

    var body: some View {
        TabView(selection: $selectedTab) {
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

            CreateTabView(
                configuration: configuration,
                player: player,
                onOpenPlayer: { showPlayer = true },
                onOpenSettings: { showSettings = true }
            )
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
        .task {
            DownloadsManager.shared.configure(configuration)
            await sync.sync()
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .active {
                Task { await sync.sync() }
            }
        }
        .onChange(of: network.isConnected) { connected in
            if connected {
                Task { await sync.sync() }
            }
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
