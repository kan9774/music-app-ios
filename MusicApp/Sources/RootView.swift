import SwiftUI

struct RootView: View {
    @StateObject private var session = AppSession()

    var body: some View {
        Group {
            if session.configuration != nil {
                connectedPlaceholder
            } else {
                ConnectionView(session: session)
            }
        }
    }

    private var connectedPlaceholder: some View {
        VStack(spacing: 16) {
            Text("Conectado")
                .font(.title)
                .bold()
            if let info = session.serverInfo {
                Text(info.server_name ?? "Servidor")
                    .foregroundStyle(.secondary)
                if let version = info.app_version {
                    Text("Music-App \(version)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Button("Cambiar conexión") {
                session.disconnect()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}
