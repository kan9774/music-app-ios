import SwiftUI

struct ConnectionView: View {
    @ObservedObject var session: AppSession

    var body: some View {
        ZStack {
            AppBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Music App")
                        .font(.largeTitle)
                        .bold()
                        .foregroundStyle(.white)

                    VStack(alignment: .leading, spacing: 8) {
                        Label("Escaneá el QR con la Cámara", systemImage: "qrcode.viewfinder")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Text("En la PC, en «Escuchar en el celular», tocá «Conectar app de iPhone» y escaneá el QR con la app Cámara del iPhone. Si ya lo copiaste, pegalo en el campo de abajo.")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.75))
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    ConnectionLinkForm(session: session)

                    Text("El servidor se valida con /api/v1/info y el token se guarda en el Keychain del dispositivo. La dirección y el token no se muestran en ningún lado.")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding()
            }
        }
    }
}

struct ConnectionLinkForm: View {
    @ObservedObject var session: AppSession
    @State private var linkText = ""
    @State private var isConnecting = false
    @State private var errorMessage: String?
    @State private var pendingReplacement: ValidatedConnection?
    @State private var showReplaceAlert = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Enlace de conexión")
                .font(.headline)
                .foregroundStyle(.white)

            TextField("musicapp://connect?...", text: $linkText)
                .textFieldStyle(.plain)
                .appTextFieldStyle()
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .disabled(isConnecting)
                .submitLabel(.go)
                .onSubmit { connect() }

            if let errorMessage {
                Text(errorMessage)
                    .foregroundStyle(Color.appError)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: connect) {
                HStack(spacing: 8) {
                    if isConnecting {
                        ProgressView()
                            .tint(Color.appBackgroundDark)
                    }
                    Text(isConnecting ? "Comprobando…" : "Conectar")
                        .bold()
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isConnecting || linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(isConnecting || linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.6 : 1.0)
        }
        .alert("Reemplazar conexión", isPresented: $showReplaceAlert) {
            Button("Reemplazar", role: .destructive) {
                if let validated = pendingReplacement {
                    pendingReplacement = nil
                    apply(validated)
                }
            }
            Button("Cancelar", role: .cancel) {
                pendingReplacement = nil
            }
        } message: {
            Text("Ya hay una conexión configurada. ¿Querés reemplazarla por la de este enlace?")
        }
    }

    private func connect() {
        guard !isConnecting else { return }
        let rawLink = linkText
        isConnecting = true
        errorMessage = nil

        Task {
            do {
                let validated = try await session.prepareConnection(from: rawLink)
                await MainActor.run {
                    isConnecting = false
                    if session.hasConnection {
                        pendingReplacement = validated
                        showReplaceAlert = true
                    } else {
                        apply(validated)
                    }
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    isConnecting = false
                    errorMessage = message
                }
            }
        }
    }

    private func apply(_ validated: ValidatedConnection) {
        Task {
            do {
                try await session.applyConnection(validated)
                await MainActor.run {
                    linkText = ""
                    errorMessage = nil
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    errorMessage = message
                }
            }
        }
    }
}
