import SwiftUI

struct SettingsView: View {
    @ObservedObject var session: AppSession
    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var downloads = DownloadsManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirmation = false

    private var usedSpaceText: String {
        ByteCountFormatter.string(fromByteCount: downloads.usedSpaceBytes, countStyle: .file)
    }

    private var lastSyncText: String {
        if let date = catalog.lastSyncAt {
            return date.formattedLastSync
        }
        return "Nunca"
    }

    var body: some View {
        NavigationView {
            List {
                Section("Descargas") {
                    LabeledContent("Espacio usado", value: usedSpaceText)
                    Toggle("Solo Wi-Fi", isOn: $downloads.wifiOnly)
                        .tint(Color.appAccent)
                    Button("Borrar descargas", role: .destructive) {
                        showDeleteConfirmation = true
                    }
                    .disabled(downloads.records.isEmpty && downloads.usedSpaceBytes == 0)
                }

                Section("Gustos") {
                    NavigationLink {
                        ActivityView()
                    } label: {
                        Label("Mi actividad", systemImage: "heart")
                    }
                }

                Section("Sincronización") {
                    LabeledContent("Última sincronización", value: lastSyncText)
                }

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
            .alert("Borrar descargas", isPresented: $showDeleteConfirmation) {
                Button("Borrar", role: .destructive) {
                    downloads.deleteAll()
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se eliminarán todos los temas descargados del dispositivo. La biblioteca del servidor no se modifica.")
            }
        }
        .navigationViewStyle(.stack)
    }
}
