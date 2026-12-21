import SwiftUI

struct ConnectionView: View {
    @ObservedObject var session: AppSession
    @State private var address: String
    @State private var token: String = ""
    @State private var isConnecting = false
    @State private var errorMessage: String?

    init(session: AppSession) {
        _session = ObservedObject(wrappedValue: session)
        _address = State(initialValue: session.savedAddress)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Music App")
                    .font(.largeTitle)
                    .bold()

                Text("Conectate al servidor de música de tu PC por Tailscale.")
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Dirección del servidor")
                        .font(.headline)
                    TextField("IP:puerto", text: $address)
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(isConnecting)
                        .onSubmit { connect() }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Token")
                        .font(.headline)
                    SecureField("Token del servidor", text: $token)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(isConnecting)
                        .onSubmit { connect() }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button(action: connect) {
                    HStack(spacing: 8) {
                        if isConnecting {
                            ProgressView()
                                .tint(.white)
                        }
                        Text(isConnecting ? "Comprobando…" : "Conectar")
                            .bold()
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isConnecting)

                Text("La dirección se escribe como IP:puerto. El token se guarda en el Keychain del dispositivo y no se muestra en ningún lado.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding()
        }
    }

    private func connect() {
        guard !isConnecting else { return }
        isConnecting = true
        errorMessage = nil
        let addressValue = address
        let tokenValue = token

        Task {
            do {
                _ = try await session.connect(address: addressValue, token: tokenValue)
                await MainActor.run {
                    isConnecting = false
                    token = ""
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
}
