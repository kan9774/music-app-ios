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
        ZStack {
            AppBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Music App")
                        .font(.largeTitle)
                        .bold()
                        .foregroundStyle(.white)

                    Text("Conectate al servidor de música de tu PC por Tailscale.")
                        .foregroundStyle(.white.opacity(0.75))

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Dirección del servidor")
                            .font(.headline)
                            .foregroundStyle(.white)
                        TextField("IP:puerto", text: $address)
                            .textFieldStyle(.plain)
                            .appTextFieldStyle()
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .disabled(isConnecting)
                            .onSubmit { connect() }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Token")
                            .font(.headline)
                            .foregroundStyle(.white)
                        SecureField("Token del servidor", text: $token)
                            .textFieldStyle(.plain)
                            .appTextFieldStyle()
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .disabled(isConnecting)
                            .onSubmit { connect() }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(Color.appLine)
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
                    .disabled(isConnecting)
                    .opacity(isConnecting ? 0.8 : 1.0)

                    Text("La dirección se escribe como IP:puerto. El token se guarda en el Keychain del dispositivo y no se muestra en ningún lado.")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding()
            }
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
