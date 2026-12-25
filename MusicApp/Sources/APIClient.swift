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
        let lists_read: Bool?
        let lists_write: Bool?
        let sync: Bool?
        let downloads: Bool?
        let youtube: Bool?
        let albums: Bool?
        let explore: Bool?
        let mixes: Bool?
        let ranking: Bool?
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

struct SearchItem: Codable, Identifiable, Equatable {
    let video_id: String
    let title: String
    let channel: String?
    let duration_seconds: Double?
    let thumbnail_url: String?
    let in_library: Bool?
    let queued: Bool?
    let track_id: String?

    var id: String { video_id }

    var displayChannel: String {
        let value = channel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? "YouTube" : value
    }

    var displayTitle: String {
        let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? video_id : value
    }

    func makeTrack(trackID: String? = nil) -> Track {
        Track(
            id: trackID ?? video_id,
            title: displayTitle,
            artist: displayChannel,
            album: nil,
            genre: nil,
            track_number: nil,
            disc_number: nil,
            duration_seconds: duration_seconds,
            size_bytes: nil,
            added_at: nil,
            favorite: nil,
            has_cover: nil,
            has_lyrics: nil,
            etag: nil,
            revision: nil
        )
    }
}

struct SearchResponse: Decodable {
    struct Page: Decodable {
        let limit: Int?
        let offset: Int?
        let total: Int?
        let next_offset: Int?
        let has_more: Bool?
    }

    let query: String?
    let mode: String?
    let offset: Int?
    let limit: Int?
    let items: [SearchItem]
    let page: Page?
}

/// Ítem del ranking musical de YouTube (`GET /api/v1/ranking`).
struct RankingItem: Decodable, Equatable, Identifiable {
    let video_id: String
    let title: String
    let channel: String?
    let duration: Double?
    let thumbnail: String?
    let views: Int?
    let in_library: Bool?

    var id: String { video_id }

    var displayChannel: String {
        let value = channel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? "YouTube" : value
    }

    var displayTitle: String {
        let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? video_id : value
    }

    var asSearchItem: SearchItem {
        SearchItem(
            video_id: video_id,
            title: title,
            channel: channel,
            duration_seconds: duration,
            thumbnail_url: thumbnail,
            in_library: in_library,
            queued: nil,
            track_id: nil
        )
    }
}

struct RankingResponse: Decodable {
    let updated_at: String?
    let stale: Bool?
    let songs: [RankingItem]?
    let mixes: [RankingItem]?

    var songItems: [RankingItem] { songs ?? [] }
    var mixItems: [RankingItem] { mixes ?? [] }
}

struct MixArtistInput: Codable, Equatable {
    let name: String
    let favorite: Bool
    let plays: Int
}

struct MixGenreInput: Codable, Equatable {
    let name: String
    let plays: Int
}

struct MixSkippedInput: Codable, Equatable {
    let video_id: String?
    let title: String?
    let artist: String?

    init(videoID: String? = nil, title: String? = nil, artist: String? = nil) {
        self.video_id = videoID
        self.title = title
        self.artist = artist
    }
}

struct MixesRequest: Codable, Equatable {
    let artists: [MixArtistInput]
    let genres: [MixGenreInput]
    let skipped: [MixSkippedInput]
}

struct MixesResponse: Codable, Equatable {
    let status: String
    let date: String?
    let generated_at: String?
    let novedades: [SearchItem]
    let descubrir: [SearchItem]

    enum CodingKeys: String, CodingKey {
        case status, date, generated_at, novedades, descubrir
    }

    init(
        status: String,
        date: String? = nil,
        generated_at: String? = nil,
        novedades: [SearchItem] = [],
        descubrir: [SearchItem] = []
    ) {
        self.status = status
        self.date = date
        self.generated_at = generated_at
        self.novedades = novedades
        self.descubrir = descubrir
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try container.decode(String.self, forKey: .status)
        date = try container.decodeIfPresent(String.self, forKey: .date)
        generated_at = try container.decodeIfPresent(String.self, forKey: .generated_at)
        novedades = try container.decodeIfPresent([SearchItem].self, forKey: .novedades) ?? []
        descubrir = try container.decodeIfPresent([SearchItem].self, forKey: .descubrir) ?? []
    }

    var isGenerating: Bool {
        status == "generando"
    }
}

struct GenreMixTrackInput: Codable, Equatable {
    let video_id: String
    let title: String
    let artist: String
    let genre: String
    let favorite: Bool
    let plays: Int
    let skips: Int
}

struct GenreMixRequest: Codable, Equatable {
    let genre: String
    let tracks: [GenreMixTrackInput]
}

struct GenreMixResponse: Codable, Equatable {
    let status: String
    let date: String?
    let generated_at: String?
    let genre: String?
    let items: [SearchItem]

    enum CodingKeys: String, CodingKey {
        case status, date, generated_at, genre, items
    }

    init(
        status: String,
        date: String? = nil,
        generated_at: String? = nil,
        genre: String? = nil,
        items: [SearchItem] = []
    ) {
        self.status = status
        self.date = date
        self.generated_at = generated_at
        self.genre = genre
        self.items = items
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try container.decode(String.self, forKey: .status)
        date = try container.decodeIfPresent(String.self, forKey: .date)
        generated_at = try container.decodeIfPresent(String.self, forKey: .generated_at)
        genre = try container.decodeIfPresent(String.self, forKey: .genre)
        items = try container.decodeIfPresent([SearchItem].self, forKey: .items) ?? []
    }

    var isGenerating: Bool {
        status == "generando"
    }
}

struct AlbumSummary: Decodable, Equatable, Identifiable {
    let collection_id: Int
    let name: String
    let artist: String?
    let year: String?
    let track_count: Int?
    let artwork_url: String?
    let genre: String?
    let country: String?

    var id: Int { collection_id }
}

struct AlbumsResponse: Decodable {
    let query: String?
    let offset: Int?
    let limit: Int?
    let items: [AlbumSummary]
}

struct AlbumCandidate: Decodable, Equatable, Identifiable {
    let video_id: String
    let title: String
    let channel: String?
    let duration_seconds: Int?
    let thumbnail_url: String?
    let score: Double?
    let reason_flags: [String]?

    var id: String { video_id }
}

struct AlbumTrack: Decodable, Equatable, Identifiable {
    let track_id: Int
    let track_number: Int?
    let disc_number: Int?
    let disc_total: Int?
    let disc_count: Int?
    let title: String
    let artist: String?
    let duration_ms: Int?
    let state: String
    let in_library: Bool?
    let library_track_id: String?
    let chosen: String?
    let candidates: [AlbumCandidate]?

    var id: Int { track_id }

    var displayArtist: String {
        let value = artist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? "Artista desconocido" : value
    }

    var durationSeconds: Double? {
        guard let duration_ms = duration_ms, duration_ms > 0 else { return nil }
        return Double(duration_ms) / 1000.0
    }
}

struct AlbumMatching: Decodable, Equatable {
    let done: Bool?
    let ready: Int?
    let total: Int?
}

struct AlbumDetailResponse: Decodable, Equatable {
    let album: AlbumSummary
    let tracks: [AlbumTrack]
    let matching: AlbumMatching
}

struct AlbumDownloadResult: Decodable, Equatable {
    let track_id: Int
    let video_id: String?
    let status: String
}

struct AlbumDownloadResponse: Decodable {
    let collection_id: Int?
    let mode: String?
    let results: [AlbumDownloadResult]
}

struct DownloadJob: Decodable, Equatable {
    let id: String?
    let video_id: String
    let title: String?
    let channel: String?
    let state: String
    let progress: Double?
    let speed: Double?
    let eta_seconds: Double?
    let track_id: String?
    let error: String?

    var jobID: String {
        let trimmed = id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? video_id : trimmed
    }
}

struct DownloadsPage: Decodable {
    let count: Int?
    let offset: Int?
    let limit: Int?
    let items: [DownloadJob]
}

struct EnqueueDownloadsResponse: Decodable {
    struct Result: Decodable {
        let video_id: String
        let status: String
    }

    let results: [Result]
}

struct DeleteDownloadResponse: Decodable {
    let id: String?
    let state: String?
    let removed: Bool?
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
    case rateLimited(retryAfter: Int?)
    case searchUnavailable
    case albumsUnavailable
    case rankingUnavailable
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
        case .rateLimited:
            return "El servidor recibió demasiados pedidos. Probá de nuevo en unos segundos."
        case .searchUnavailable:
            return "La búsqueda en YouTube no está disponible en la PC en este momento."
        case .albumsUnavailable:
            return "La búsqueda de álbumes no está disponible en la PC en este momento."
        case .rankingUnavailable:
            return "El ranking musical no está disponible en la PC en este momento. Revisá que la clave de YouTube API esté configurada en el servidor."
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
            message: envelope?.error.message,
            retryAfter: APIClient.retryAfterSeconds(from: http)
        )
    }

    func fetchTrack(id: String) async throws -> Track? {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        guard let url = APIClient.makeURL(configuration: configuration, path: "/api/v1/tracks/\(encoded)") else {
            throw APIClientError.invalidAddress
        }
        var request = authorizedRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await sendOptional(request)
    }

    func searchYouTube(query: String, limit: Int = 20, offset: Int = 0) async throws -> SearchResponse {
        let items = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset))
        ]
        guard let url = APIClient.makeURL(configuration: configuration, path: "/api/v1/search", queryItems: items) else {
            throw APIClientError.invalidAddress
        }
        var request = authorizedRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await send(request)
    }

    func searchExplore(query: String, limit: Int = 30, offset: Int = 0) async throws -> SearchResponse {
        let items = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "mode", value: "explore"),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset))
        ]
        guard let url = APIClient.makeURL(configuration: configuration, path: "/api/v1/search", queryItems: items) else {
            throw APIClientError.invalidAddress
        }
        var request = authorizedRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await send(request)
    }

    func fetchRanking(country: String) async throws -> RankingResponse {
        let items = [
            URLQueryItem(name: "country", value: country.uppercased())
        ]
        guard let url = APIClient.makeURL(
            configuration: configuration,
            path: "/api/v1/ranking",
            queryItems: items
        ) else {
            throw APIClientError.invalidAddress
        }
        var request = authorizedRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await send(request)
    }

    func fetchMixes(_ summary: MixesRequest) async throws -> MixesResponse {
        guard let url = APIClient.makeURL(configuration: configuration, path: "/api/v1/mixes") else {
            throw APIClientError.invalidAddress
        }
        let body = try JSONEncoder().encode(summary)
        var request = authorizedRequest(url: url, method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try await send(request)
    }

    func fetchGenreMix(_ payload: GenreMixRequest) async throws -> GenreMixResponse {
        guard let url = APIClient.makeURL(
            configuration: configuration,
            path: "/api/v1/mixes/para-vos"
        ) else {
            throw APIClientError.invalidAddress
        }
        let body = try JSONEncoder().encode(payload)
        var request = authorizedRequest(url: url, method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try await send(request)
    }

    static func explorePreviewURL(videoID: String, configuration: ServerConfiguration) -> URL? {
        let encoded = videoID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? videoID
        return makeURL(
            configuration: configuration,
            path: "/api/v1/explore/preview/\(encoded)",
            queryItems: [URLQueryItem(name: "token", value: configuration.token)]
        )
    }

    func searchAlbums(query: String, limit: Int = 20, offset: Int = 0) async throws -> AlbumsResponse {
        let items = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset))
        ]
        guard let url = APIClient.makeURL(configuration: configuration, path: "/api/v1/albums", queryItems: items) else {
            throw APIClientError.invalidAddress
        }
        var request = authorizedRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await send(request)
    }

    func fetchAlbum(collectionID: Int) async throws -> AlbumDetailResponse {
        guard let url = APIClient.makeURL(
            configuration: configuration,
            path: "/api/v1/albums/\(collectionID)"
        ) else {
            throw APIClientError.invalidAddress
        }
        var request = authorizedRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await send(request)
    }

    func downloadAlbumMissing(collectionID: Int, targetListID: Int? = nil) async throws -> AlbumDownloadResponse {
        var payload: [String: Any] = ["mode": "missing"]
        if let targetListID = targetListID {
            payload["target_list_id"] = targetListID
        }
        return try await sendAlbumDownload(collectionID: collectionID, payload: payload)
    }

    func downloadAlbumSelection(
        collectionID: Int,
        tracks: [(trackID: Int, videoID: String?)],
        targetListID: Int? = nil
    ) async throws -> AlbumDownloadResponse {
        let encodedTracks: [[String: Any]] = tracks.map { entry in
            var item: [String: Any] = ["track_id": entry.trackID]
            if let videoID = entry.videoID, !videoID.isEmpty {
                item["video_id"] = videoID
            }
            return item
        }
        var payload: [String: Any] = [
            "mode": "selection",
            "tracks": encodedTracks
        ]
        if let targetListID = targetListID {
            payload["target_list_id"] = targetListID
        }
        return try await sendAlbumDownload(collectionID: collectionID, payload: payload)
    }

    private func sendAlbumDownload(collectionID: Int, payload: [String: Any]) async throws -> AlbumDownloadResponse {
        guard let url = APIClient.makeURL(
            configuration: configuration,
            path: "/api/v1/albums/\(collectionID)/downloads"
        ) else {
            throw APIClientError.invalidAddress
        }
        let body = try JSONSerialization.data(withJSONObject: payload)
        var request = authorizedRequest(url: url, method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try await send(request)
    }

    func enqueueDownloads(videoIDs: [String], targetListID: Int? = nil) async throws -> EnqueueDownloadsResponse {
        guard let url = APIClient.makeURL(configuration: configuration, path: "/api/v1/downloads") else {
            throw APIClientError.invalidAddress
        }
        var payload: [String: Any] = ["video_ids": videoIDs]
        if let targetListID = targetListID {
            payload["target_list_id"] = targetListID
        }
        let body = try JSONSerialization.data(withJSONObject: payload)
        var request = authorizedRequest(url: url, method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try await send(request)
    }

    func fetchDownloads(limit: Int = 100, offset: Int = 0) async throws -> DownloadsPage {
        let items = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset))
        ]
        guard let url = APIClient.makeURL(configuration: configuration, path: "/api/v1/downloads", queryItems: items) else {
            throw APIClientError.invalidAddress
        }
        var request = authorizedRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await send(request)
    }

    func deleteDownloadJob(videoID: String) async throws -> DeleteDownloadResponse {
        let encoded = videoID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? videoID
        guard let url = APIClient.makeURL(configuration: configuration, path: "/api/v1/downloads/\(encoded)") else {
            throw APIClientError.invalidAddress
        }
        var request = authorizedRequest(url: url, method: "DELETE")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await send(request)
    }

    private func authorizedRequest(url: URL, method: String = "GET") -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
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
            message: envelope?.error.message,
            retryAfter: APIClient.retryAfterSeconds(from: http)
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
            message: envelope?.error.message,
            retryAfter: APIClient.retryAfterSeconds(from: http)
        )
    }

    private static func retryAfterSeconds(from response: HTTPURLResponse) -> Int? {
        guard let raw = response.value(forHTTPHeaderField: "Retry-After")?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        if let seconds = Int(raw) {
            return max(0, seconds)
        }
        if let value = Double(raw) {
            return max(0, Int(ceil(value)))
        }
        return nil
    }

    private static func mapHTTPError(status: Int, code: String?, message: String?, retryAfter: Int? = nil) -> APIClientError {
        let trimmed = message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch status {
        case 401:
            return .unauthorized
        case 403:
            return .forbidden
        case 404:
            return .serverMessage(trimmed.isEmpty ? "El recurso no existe en el servidor." : trimmed)
        case 429:
            return .rateLimited(retryAfter: retryAfter)
        case 503 where code == "search_unavailable":
            return .searchUnavailable
        case 503 where code == "albums_unavailable":
            return .albumsUnavailable
        case 503 where code == "ranking_unavailable":
            return .rankingUnavailable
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
