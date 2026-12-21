import Foundation

struct ValidatedConnection {
    let baseURL: URL
    let token: String
    let info: ServerInfo

    var configuration: ServerConfiguration {
        ServerConfiguration(baseURL: baseURL, token: token)
    }

    var addressText: String {
        if let host = baseURL.host, let port = baseURL.port {
            return "\(host):\(port)"
        }
        return baseURL.absoluteString
    }
}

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

    var hasConnection: Bool {
        configuration != nil
    }

    var savedAddress: String {
        UserDefaults.standard.string(forKey: addressKey) ?? ""
    }

    func validateConnection(address: String, token: String) async throws -> ValidatedConnection {
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAddress.isEmpty else { throw APIClientError.invalidAddress }
        guard !trimmedToken.isEmpty else { throw APIClientError.emptyToken }

        let baseURL = try APIClient.normalizeAddress(trimmedAddress)
        let candidate = ServerConfiguration(baseURL: baseURL, token: trimmedToken)
        let client = APIClient(configuration: candidate)
        let info = try await client.fetchServerInfo()
        return ValidatedConnection(baseURL: baseURL, token: trimmedToken, info: info)
    }

    func applyConnection(_ validated: ValidatedConnection) async throws {
        guard KeychainStore.saveToken(validated.token) else {
            throw APIClientError.keychainFailed
        }
        UserDefaults.standard.set(validated.addressText, forKey: addressKey)

        await MainActor.run {
            self.configuration = validated.configuration
            self.serverInfo = validated.info
        }
    }

    func prepareConnection(from url: URL) async throws -> ValidatedConnection {
        guard let link = ConnectLink(url: url) else {
            throw APIClientError.invalidLink
        }
        return try await validateConnection(address: link.address, token: link.token)
    }

    func prepareConnection(from rawLink: String) async throws -> ValidatedConnection {
        guard let link = ConnectLink(raw: rawLink) else {
            throw APIClientError.invalidLink
        }
        return try await validateConnection(address: link.address, token: link.token)
    }

    func connect(address: String, token: String) async throws -> ServerInfo {
        let validated = try await validateConnection(address: address, token: token)
        try await applyConnection(validated)
        return validated.info
    }

    func disconnect() {
        KeychainStore.deleteToken()
        Task { @MainActor in
            self.configuration = nil
            self.serverInfo = nil
        }
    }
}
