import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var theme: ThemeStore
    @ObservedObject var session: AppSession
    @ObservedObject private var catalog = LocalCatalog.shared
    @ObservedObject private var downloads = DownloadsManager.shared
    @ObservedObject private var youTubeDownloads = YouTubeDownloadsManager.shared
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
                Section {
                    AppearanceThemePicker(selection: $theme.accent)
                } header: {
                    Text("Apariencia")
                } footer: {
                    Text("El color se aplica al instante y se recuerda en este iPhone.")
                }

                Section("Descargas") {
                    LabeledContent("Espacio usado", value: usedSpaceText)
                        .listRowBackground(Color.appSurface)
                    Toggle("Solo Wi-Fi", isOn: $downloads.wifiOnly)
                        .tint(theme.accent.color)
                        .listRowBackground(Color.appSurface)
                    Toggle("Pasar al iPhone automáticamente", isOn: $youTubeDownloads.autoPassToIPhone)
                        .tint(theme.accent.color)
                        .listRowBackground(Color.appSurface)
                    Button("Borrar descargas", role: .destructive) {
                        showDeleteConfirmation = true
                    }
                    .disabled(downloads.records.isEmpty && downloads.usedSpaceBytes == 0)
                    .listRowBackground(Color.appSurface)
                } header: {
                    Text("Descargas")
                } footer: {
                    Text("Si «Pasar al iPhone automáticamente» está activado, las descargas pedidas desde el iPhone se pasan solas cuando terminan en la PC. Si está apagado, quedan en la PC hasta que toques el ícono de sincronizar.")
                }

                Section("Gustos") {
                    NavigationLink {
                        ActivityView()
                    } label: {
                        Label("Mi actividad", systemImage: "heart")
                    }
                    .listRowBackground(Color.appSurface)
                }

                Section("Sincronización") {
                    LabeledContent("Última sincronización", value: lastSyncText)
                        .listRowBackground(Color.appSurface)
                }

                Section("Conexión actual") {
                    if let info = session.serverInfo {
                        if let name = info.server_name, !name.isEmpty {
                            LabeledContent("Servidor", value: name)
                                .listRowBackground(Color.appSurface)
                        }
                        if let version = info.app_version, !version.isEmpty {
                            LabeledContent("Versión", value: version)
                                .listRowBackground(Color.appSurface)
                        }
                    }
                    LabeledContent("Dirección", value: session.savedAddress.isEmpty ? "—" : session.savedAddress)
                        .listRowBackground(Color.appSurface)
                    Button("Desconectar", role: .destructive) {
                        session.disconnect()
                        dismiss()
                    }
                    .listRowBackground(Color.appSurface)
                }

                Section("Cambiar conexión") {
                    Text("Escaneá el QR con la Cámara del iPhone o pegá el enlace nuevo.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.appSurface)
                    ConnectionLinkForm(session: session)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(AppBackground())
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

/// Selector de acento en grilla 2×2 con una mini vista previa por tarjeta.
private struct AppearanceThemePicker: View {
    @Binding var selection: AccentOption

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(AccentOption.allCases) { option in
                Button {
                    selection = option
                } label: {
                    AppearanceThemeCard(option: option, isSelected: option == selection)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Color \(option.title)")
                .accessibilityValue(option == selection ? "Seleccionado" : "No seleccionado")
                .accessibilityHint("Toca para aplicar este color de acento")
                .accessibilityAddTraits(option == selection ? [.isButton, .isSelected] : [.isButton])
            }
        }
        .padding(.vertical, 4)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

private struct AppearanceThemeCard: View {
    let option: AccentOption
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(option.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 4)
                ZStack {
                    Circle()
                        .fill(isSelected ? option.color : Color.clear)
                        .overlay(
                            Circle()
                                .stroke(isSelected ? Color.clear : Color.appLine, lineWidth: 1)
                        )
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.appOnAccent)
                    }
                }
                .frame(width: 20, height: 20)
            }

            VStack(alignment: .leading, spacing: 9) {
                Circle()
                    .fill(option.color)
                    .frame(width: 24, height: 24)
                    .overlay(
                        Image(systemName: "play.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.appOnAccent)
                    )

                Capsule()
                    .fill(Color.appTrack)
                    .frame(height: 4)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(option.color)
                            .frame(width: 46, height: 4)
                    }

                Capsule()
                    .fill(option.color)
                    .frame(width: 52, height: 20)
                    .overlay(
                        Text("Chip")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.appOnAccent)
                    )
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.appSurfaceElevated)
            )
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.appSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(isSelected ? option.color : Color.appLine, lineWidth: isSelected ? 2 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
