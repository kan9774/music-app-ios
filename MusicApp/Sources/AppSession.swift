import Foundation

final class AppSession: ObservableObject {
    @Published private(set) var configuration: ServerConfiguration?
    @Published private(set) var serverInfo: ServerInfo?

    private let addressKey = "server.baseAddress"

    init() {
        if let address = UserDefaults.standard.string(forKey: addressKey),
           let token = KeychainStore.loadToken(),
           let url = try? APIClient.normalizeAddress(address) {
            configuration = ServerConfiguration(baseURL: url, token: token)
        }
    }

    var savedAddress: String {
        UserDefaults.standard.string(forKey: addressKey) ?? ""
    }

    func connect(address: String, token: String) async throws -> ServerInfo {
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAddress.isEmpty else { throw APIClientError.invalidAddress }
        guard !trimmedToken.isEmpty else { throw APIClientError.emptyToken }

        let baseURL = try APIClient.normalizeAddress(trimmedAddress)
        let candidate = ServerConfiguration(baseURL: baseURL, token: trimmedToken)
        let client = APIClient(configuration: candidate)
        let info = try await client.fetchServerInfo()

        guard KeychainStore.saveToken(trimmedToken) else {
            throw APIClientError.keychainFailed
        }
        UserDefaults.standard.set(trimmedAddress, forKey: addressKey)

        await MainActor.run {
            self.configuration = candidate
            self.serverInfo = info
        }
        return info
    }

    func disconnect() {
        KeychainStore.deleteToken()
        Task { @MainActor in
            self.configuration = nil
            self.serverInfo = nil
        }
    }
}
