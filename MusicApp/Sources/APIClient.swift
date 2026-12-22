import Foundation

struct ServerConfiguration: Equatable {
    let baseURL: URL
    let token: String
}

struct ServerInfo: Decodable {
    struct APIInfo: Decodable {
        let version: String
        let min_ios_app_version: String?
    }

    struct Capabilities: Decodable {
        let library: Bool?
        let range: Bool?
        let covers: Bool?
        let lyrics: Bool?
    }

    struct Limits: Decodable {
        let page_default: Int?
        let page_max: Int?
        let cover_sizes: [Int]?
    }

    let server_name: String?
    let app_name: String?
    let app_version: String?
    let api: APIInfo
    let capabilities: Capabilities?
    let limits: Limits?
}

struct Track: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let artist: String?
    let album: String?
    let genre: String?
    let track_number: Int?
    let disc_number: Int?
    let duration_seconds: Double?
    let size_bytes: Int?
    let added_at: String?
    let favorite: Bool?
    let has_cover: Bool?
    let has_lyrics: Bool?
    let etag: String?
    let revision: Int?

    var displayArtist: String {
        let value = artist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? "Artista desconocido" : value
    }

    var displayAlbum: String {
        let value = album?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? "Sin álbum" : value
    }
}

struct TracksPage: Decodable {
    struct Page: Decodable {
        let limit: Int
        let offset: Int
        let total: Int
        let next_offset: Int?
        let has_more: Bool
    }

    let items: [Track]
    let page: Page
    let library_revision: Int?
    let etag: String?
}

struct UserList: Codable, Identifiable, Equatable {
    let id: Int
    let name: String
    let track_count: Int
    let revision: Int?
    let etag: String?
    let created_at: String?
    let updated_at: String?
}

struct ListsResponse: Decodable {
    let items: [UserList]
    let total: Int?
    let library_revision: Int?
}

struct ListItem: Decodable, Equatable {
    let position: Int
    let added_at: String?
    let available: Bool?
    let track: Track
}

struct ListItemsPage: Decodable {
    struct Page: Decodable {
        let limit: Int
        let offset: Int
        let total: Int
        let next_offset: Int?
        let has_more: Bool
    }

    let list_id: Int
    let revision: Int?
    let etag: String?
    let items: [ListItem]
    let page: Page
}

struct ListChange: Decodable, Equatable {
    let id: Int
    let etag: String?
    let revision: Int?
}

struct ChangesPage: Decodable {
    let library_revision: Int?
    let since: Int?
    let next_since: Int?
    let has_more: Bool?
    let full_resync: Bool?
    let tracks: [Track]?
    let deleted_track_ids: [String]?
    let lists: [ListChange]?
    let deleted_list_ids: [Int]?
}

struct APIErrorEnvelope: Decodable {
    struct BackendError: Decodable {
        let code: String
        let message: String
        let request_id: String?
    }

    let error: BackendError
}

enum APIClientError: LocalizedError {
    case invalidAddress
    case emptyToken
    case keychainFailed
    case unauthorized
    case forbidden
    case cannotConnect
    case timeout
    case network
    case invalidResponse
    case decoding
    case incompatible
    case invalidLink
    case serverMessage(String)

    var errorDescription: String? {
        switch self {
        case .invalidAddress:
            return "La dirección no es válida. Usá el formato IP:puerto (solo http o https)."
        case .emptyToken:
            return "Ingresá el token del servidor."
        case .keychainFailed:
            return "No se pudo guardar el token de forma segura en el Keychain."
        case .unauthorized:
            return "Token inválido. Revisá el token configurado en la PC."
        case .forbidden:
            return "El servidor rechazó la conexión. La IP puede no estar permitida o el token es incorrecto."
        case .cannotConnect:
            return "No se pudo conectar al servidor. Verificá que la PC esté encendida, el servidor activo y Tailscale conectado."
        case .timeout:
            return "El servidor tardó demasiado en responder. Revisá la conexión por Tailscale."
        case .network:
            return "Hubo un problema de red al comunicarse con el servidor."
        case .invalidResponse:
            return "El servidor respondió algo inesperado."
        case .decoding:
            return "La respuesta del servidor no es válida. Verificá que la PC tenga la API v1 de Music-App."
        case .incompatible:
            return "El servidor no es compatible con esta versión de la app (se requiere API v1 con biblioteca)."
        case .invalidLink:
            return "El enlace no es válido. Pegá el enlace copiado desde la PC (musicapp://connect?...)."
        case .serverMessage(let message):
            return message
        }
    }
}

final class APIClient {
    let configuration: ServerConfiguration
    private let session: URLSession

    init(configuration: ServerConfiguration) {
        self.configuration = configuration
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
    }

    static func normalizeAddress(_ raw: String) throws -> URL {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw APIClientError.invalidAddress }

        let lower = text.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            if lower.contains("://") {
                throw APIClientError.invalidAddress
            }
            text = "http://" + text
        }

        guard var components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty,
              let port = components.port,
              (1...65535).contains(port) else {
            throw APIClientError.invalidAddress
        }

        components.scheme = scheme
        components.host = host
        components.path = ""
        components.query = nil
        components.fragment = nil
        components.user = nil
        components.password = nil
        guard let url = components.url else { throw APIClientError.invalidAddress }
        return url
    }

    static func makeURL(configuration: ServerConfiguration, path: String, queryItems: [URLQueryItem]? = nil) -> URL? {
        guard var components = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.path = path
        components.queryItems = queryItems
        return components.url
    }

    static func audioURL(for track: Track, configuration: ServerConfiguration) -> URL? {
        makeURL(
            configuration: configuration,
            path: "/api/v1/tracks/\(track.id)/audio",
            queryItems: [URLQueryItem(name: "token", value: configuration.token)]
        )
    }

    static func coverRequest(for track: Track, size: Int, configuration: ServerConfiguration) -> URLRequest? {
        coverRequest(trackID: track.id, size: size, configuration: configuration)
    }

    static func coverRequest(trackID: String, size: Int, configuration: ServerConfiguration) -> URLRequest? {
        guard let url = makeURL(
            configuration: configuration,
            path: "/api/v1/tracks/\(trackID)/cover",
            queryItems: [URLQueryItem(name: "size", value: String(size))]
        ) else {
            return nil
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        return request
    }

    func fetchServerInfo() async throws -> ServerInfo {
        guard let url = APIClient.makeURL(configuration: configuration, path: "/api/v1/info") else {
            throw APIClientError.invalidAddress
        }
        var request = authorizedRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let info: ServerInfo = try await send(request)
        guard info.api.version == "v1" else {
            throw APIClientError.incompatible
        }
        if info.capabilities?.library == false {
            throw APIClientError.incompatible
        }
        return info
    }

    func fetchTracks(limit: Int = 50, offset: Int = 0, query: String? = nil) async throws -> TracksPage {
        var items = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset))
        ]
        let trimmedQuery = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedQuery.isEmpty {
            items.append(URLQueryItem(name: "q", value: trimmedQuery))
        }
        guard let url = APIClient.makeURL(configuration: configuration, path: "/api/v1/tracks", queryItems: items) else {
            throw APIClientError.invalidAddress
        }
        var request = authorizedRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await send(request)
    }

    func fetchLists() async throws -> ListsResponse {
        guard let url = APIClient.makeURL(configuration: configuration, path: "/api/v1/lists") else {
            throw APIClientError.invalidAddress
        }
        var request = authorizedRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await send(request)
    }

    func fetchListItems(listID: Int, limit: Int = 100, offset: Int = 0) async throws -> ListItemsPage {
        let items = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset))
        ]
        guard let url = APIClient.makeURL(
            configuration: configuration,
            path: "/api/v1/lists/\(listID)/items",
            queryItems: items
        ) else {
            throw APIClientError.invalidAddress
        }
        var request = authorizedRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await send(request)
    }

    func fetchList(id: Int) async throws -> UserList? {
        guard let url = APIClient.makeURL(configuration: configuration, path: "/api/v1/lists/\(id)") else {
            throw APIClientError.invalidAddress
        }
        var request = authorizedRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await sendOptional(request)
    }

    func fetchChanges(since: Int, limit: Int = 200) async throws -> ChangesPage {
        let items = [
            URLQueryItem(name: "since", value: String(since)),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        guard let url = APIClient.makeURL(configuration: configuration, path: "/api/v1/changes", queryItems: items) else {
            throw APIClientError.invalidAddress
        }
        var request = authorizedRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await send(request)
    }

    func fetchLyrics(trackID: String) async throws -> String? {
        guard let url = APIClient.makeURL(
            configuration: configuration,
            path: "/api/v1/tracks/\(trackID)/lyrics"
        ) else {
            throw APIClientError.invalidAddress
        }
        var request = authorizedRequest(url: url)
        request.setValue("text/plain", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let urlError as URLError {
            switch urlError.code {
            case .timedOut:
                throw APIClientError.timeout
            case .cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .notConnectedToInternet, .dnsLookupFailed, .secureConnectionFailed, .cannotLoadFromNetwork:
                throw APIClientError.cannotConnect
            case .cancelled:
                throw CancellationError()
            default:
                throw APIClientError.network
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw APIClientError.network
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIClientError.invalidResponse
        }
        if http.statusCode == 404 {
            return nil
        }
        if (200...299).contains(http.statusCode) {
            let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
        }

        let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data)
        throw APIClient.mapHTTPError(
            status: http.statusCode,
            code: envelope?.error.code,
            message: envelope?.error.message
        )
    }

    private func authorizedRequest(url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let urlError as URLError {
            switch urlError.code {
            case .timedOut:
                throw APIClientError.timeout
            case .cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .notConnectedToInternet, .dnsLookupFailed, .secureConnectionFailed, .cannotLoadFromNetwork:
                throw APIClientError.cannotConnect
            case .cancelled:
                throw CancellationError()
            default:
                throw APIClientError.network
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw APIClientError.network
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIClientError.invalidResponse
        }

        if (200...299).contains(http.statusCode) {
            do {
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                throw APIClientError.decoding
            }
        }

        let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data)
        throw APIClient.mapHTTPError(
            status: http.statusCode,
            code: envelope?.error.code,
            message: envelope?.error.message
        )
    }

    private func sendOptional<T: Decodable>(_ request: URLRequest) async throws -> T? {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let urlError as URLError {
            switch urlError.code {
            case .timedOut:
                throw APIClientError.timeout
            case .cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .notConnectedToInternet, .dnsLookupFailed, .secureConnectionFailed, .cannotLoadFromNetwork:
                throw APIClientError.cannotConnect
            case .cancelled:
                throw CancellationError()
            default:
                throw APIClientError.network
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw APIClientError.network
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIClientError.invalidResponse
        }
        if http.statusCode == 404 {
            return nil
        }
        if (200...299).contains(http.statusCode) {
            do {
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                throw APIClientError.decoding
            }
        }
        let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data)
        throw APIClient.mapHTTPError(
            status: http.statusCode,
            code: envelope?.error.code,
            message: envelope?.error.message
        )
    }

    private static func mapHTTPError(status: Int, code: String?, message: String?) -> APIClientError {
        let trimmed = message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch status {
        case 401:
            return .unauthorized
        case 403:
            return .forbidden
        case 404:
            return .serverMessage(trimmed.isEmpty ? "El recurso no existe en el servidor." : trimmed)
        case 429:
            return .serverMessage(trimmed.isEmpty ? "El servidor recibió demasiados pedidos. Probá de nuevo en unos segundos." : trimmed)
        case 500...599:
            return .serverMessage(trimmed.isEmpty ? "El servidor tuvo un error interno." : trimmed)
        default:
            if !trimmed.isEmpty {
                return .serverMessage(trimmed)
            }
            if code != nil {
                return .serverMessage("El servidor rechazó la solicitud (código \(status)).")
            }
            return .serverMessage("El servidor respondió con un error (\(status)).")
        }
    }
}
