import Foundation

/// Enlace `musicapp://connect?host=IP:PUERTO&token=TOKEN` generado por la PC.
struct ConnectLink: Equatable {
    let address: String
    let token: String

    init?(url: URL) {
        self.init(raw: url.absoluteString)
    }

    init?(raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              let components = URLComponents(string: text),
              components.scheme?.lowercased() == "musicapp",
              components.host?.lowercased() == "connect",
              let items = components.queryItems,
              let rawHost = items.first(where: { $0.name == "host" })?.value,
              let rawToken = items.first(where: { $0.name == "token" })?.value else {
            return nil
        }
        let host = rawHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanToken = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, !cleanToken.isEmpty else {
            return nil
        }
        address = host
        token = cleanToken
    }
}
