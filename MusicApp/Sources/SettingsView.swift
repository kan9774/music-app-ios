import SwiftUI

struct SettingsView: View {
    @ObservedObject var session: AppSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                Section("Conexión actual") {
                    if let info = session.serverInfo {
                        if let name = info.server_name, !name.isEmpty {
                            LabeledContent("Servidor", value: name)
                        }
                        if let version = info.app_version, !version.isEmpty {
                            LabeledContent("Versión", value: version)
                        }
                    }
                    LabeledContent("Dirección", value: session.savedAddress.isEmpty ? "—" : session.savedAddress)
                    Button("Desconectar", role: .destructive) {
                        session.disconnect()
                        dismiss()
                    }
                }

                Section("Cambiar conexión") {
                    Text("Escaneá el QR con la Cámara del iPhone o pegá el enlace nuevo.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    ConnectionLinkForm(session: session)
                }
            }
            .navigationTitle("Ajustes")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Listo") {
                        dismiss()
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
