import SwiftUI

struct ListsTabView: View {
    let configuration: ServerConfiguration
    @ObservedObject var player: AudioPlayerModel
    let onOpenPlayer: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        NavigationView {
            ZStack {
                AppBackground()
                Text("Cargando listas…")
                    .foregroundStyle(.secondary)
            }
            .navigationTitle("Listas")
            .toolbarBackground(Color.appBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                TabSettingsButton(action: onOpenSettings)
            }
        }
        .navigationViewStyle(.stack)
        .tabPlayerInset(player: player, configuration: configuration, onOpenPlayer: onOpenPlayer)
    }
}
