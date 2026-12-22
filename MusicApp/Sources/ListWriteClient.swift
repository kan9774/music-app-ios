import Foundation

struct AddTracksResult: Decodable {
    let list_id: Int
    let revision: Int
    let etag: String
    let added: [String]
    let skipped: [SkippedTrack]?
    let track_count: Int
    let library_revision: Int?

    struct SkippedTrack: Decodable {
        let id: String
        let reason: String?
    }
}

struct RemoveTrackResult: Decodable {
    let list_id: Int
    let revision: Int
    let etag: String
    let removed: Bool
    let track_count: Int
    let library_revision: Int?
}

struct ReorderResult: Decodable {
    let list_id: Int
    let revision: Int
    let etag: String
    let track_ids: [String]
    let track_count: Int
}

enum ListWriteError: LocalizedError {
    case unauthorized
    case forbidden
    case notFound(String)
    case itemNotFound
    case duplicateName(String)
    case conflict(String)
    case invalidTrackIDs([String])
    case orderMismatch(missing: [String], extra: [String])
    case preconditionRequired
    case preconditionFailed(String)
    case validation(String)
    case payloadTooLarge
    case cannotConnect
    case timeout
    case network
    case invalidResponse
    case decoding
    case server(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "Token inv?lido. Revis? la conexi?n en Ajustes."
        case .forbidden:
            return "El servidor rechaz? la solicitud. Revis? la conexi?n."
        case .notFound(let message):
            return message.isEmpty ? "La playlist no existe en el servidor." : message
        case .itemNotFound:
            return "Ese tema ya no está en la playlist."
        case .duplicateName(let message):
            return message.isEmpty ? "Ya existe una playlist con ese nombre." : message
        case .conflict(let message):
            return message.isEmpty ? "No se pudo completar la acci?n." : message
        case .invalidTrackIDs:
            return "Algunos temas ya no existen en la biblioteca y no se pudieron agregar."
        case .orderMismatch:
            return "La playlist cambió y no se pudo guardar el nuevo orden. Se recargó el estado actual."
        case .preconditionRequired:
            return "Falta información de versión para modificar la playlist. Intentá de nuevo."
        case .preconditionFailed(let message):
            return message.isEmpty ? "La playlist cambió en la PC. Se recargó el estado actual." : message
        case .validation(let message):
            return message.isEmpty ? "Los datos enviados no son v?lidos." : message
        case .payloadTooLarge:
            return "La solicitud es demasiado grande."
        case .cannotConnect:
            return "No se pudo conectar al servidor. Verific? que la PC est? encendida y Tailscale conectado."
        case .timeout:
            return "El servidor tard? demasiado en responder."
        case .network:
            return "Hubo un problema de red al comunicarse con el servidor."
        case .invalidResponse:
            return "El servidor respondi? algo inesperado."
        case .decoding:
            return "La respuesta del servidor no es v?lida."
        case .server(let message):
            return message.isEmpty ? "El servidor rechaz? la solicitud." : message
        }
    }
}

final class ListWriteClient {
    private let configuration: ServerConfiguration
    private let catalog: LocalCatalog
    private let session: URLSession

    init(configuration: ServerConfiguration, catalog: LocalCatalog = .shared) {
        self.configuration = configuration
        self.catalog = catalog
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
    }

    // MARK: - Operaciones

    func createList(name: String) async throws -> UserList {
        let body = try jsonBody(["name": name])
        let list: UserList = try await send(method: "POST", path: "/api/v1/lists", body: body, ifMatch: nil, listIDForRefresh: nil)
        await MainActor.run {
            catalog.upsertList(list)
            catalog.setListOrder(listID: list.id, trackIDs: [])
            catalog.persistCurrent()
        }
        await refreshLibraryRevision()
        return list
    }

    func renameList(id: Int, name: String) async throws -> UserList {
        let etag = try await ensureETag(listID: id)
        let body = try jsonBody(["name": name])
        let list: UserList = try await send(method: "PATCH", path: "/api/v1/lists/\(id)", body: body, ifMatch: etag, listIDForRefresh: id)
        await MainActor.run {
            catalog.upsertList(list)
            catalog.persistCurrent()
        }
        await refreshLibraryRevision()
        return list
    }

    func deleteList(id: Int) async throws {
        let etag = try await ensureETag(listID: id)
        try await sendNoContent(method: "DELETE", path: "/api/v1/lists/\(id)", body: nil, ifMatch: etag, listIDForRefresh: id)
        await MainActor.run {
            catalog.removeList(id: id)
            catalog.persistCurrent()
        }
        await refreshLibraryRevision()
    }

    func addTracks(listID: Int, trackIDs: [String]) async throws -> AddTracksResult {
        let etag = await MainActor.run { catalog.list(id: listID)?.etag }
        let body = try jsonBody(["track_ids": trackIDs])
        let result: AddTracksResult = try await send(method: "POST", path: "/api/v1/lists/\(listID)/items", body: body, ifMatch: etag, listIDForRefresh: listID)
        await MainActor.run {
            applyListMutation(listID: listID, revision: result.revision, etag: result.etag, trackCount: result.track_count, libraryRevision: result.library_revision)
            if !result.added.isEmpty {
                var order = catalog.trackIDs(inList: listID)
                let existing = Set(order)
                for id in result.added where !existing.contains(id) {
                    order.append(id)
                }
                catalog.setListOrder(listID: listID, trackIDs: order)
            }
            catalog.persistCurrent()
        }
        return result
    }

    func removeTrackFromList(listID: Int, trackID: String) async throws -> RemoveTrackResult {
        let etag = await MainActor.run { catalog.list(id: listID)?.etag }
        let result: RemoveTrackResult = try await send(method: "DELETE", path: "/api/v1/lists/\(listID)/items/\(trackID)", body: nil, ifMatch: etag, listIDForRefresh: listID)
        await MainActor.run {
            applyListMutation(listID: listID, revision: result.revision, etag: result.etag, trackCount: result.track_count, libraryRevision: result.library_revision)
            if result.removed {
                let order = catalog.trackIDs(inList: listID).filter { $0 != trackID }
                catalog.setListOrder(listID: listID, trackIDs: order)
            }
            catalog.persistCurrent()
        }
        return result
    }

    func reorderTracks(listID: Int, trackIDs: [String]) async throws -> ReorderResult {
        let etag = try await ensureETag(listID: listID)
        let body = try jsonBody(["track_ids": trackIDs])
        let result: ReorderResult = try await send(method: "PUT", path: "/api/v1/lists/\(listID)/order", body: body, ifMatch: etag, listIDForRefresh: listID)
        await MainActor.run {
            applyListMutation(listID: listID, revision: result.revision, etag: result.etag, trackCount: result.track_count, libraryRevision: nil)
            catalog.setListOrder(listID: listID, trackIDs: result.track_ids)
            catalog.persistCurrent()
        }
        await refreshLibraryRevision()
        return result
    }

    func refreshList(listID: Int) async throws -> UserList {
        guard let list = try await fetchList(id: listID) else {
            await MainActor.run {
                catalog.removeList(id: listID)
                catalog.persistCurrent()
            }
            throw ListWriteError.notFound("La playlist ya no existe en el servidor.")
        }
        let items = try await fetchAllListItems(listID: listID)
        await MainActor.run {
            catalog.upsertList(list)
            catalog.setListOrder(listID: listID, trackIDs: items.map { $0.track.id })
            catalog.persistCurrent()
        }
        return list
    }

    // MARK: - Cat?logo

    @MainActor
    private func applyListMutation(listID: Int, revision: Int, etag: String, trackCount: Int, libraryRevision: Int?) {
        if let existing = catalog.list(id: listID) {
            let updated = UserList(
                id: existing.id,
                name: existing.name,
                track_count: trackCount,
                revision: revision,
                etag: etag,
                created_at: existing.created_at,
                updated_at: existing.updated_at
            )
            catalog.upsertList(updated)
        }
        if let libraryRevision = libraryRevision {
            catalog.setLibraryRevision(libraryRevision)
        }
    }

    private func refreshLibraryRevision() async {
        // Mejor esfuerzo: tomar la revisi?n global desde /lists.
        guard let url = APIClient.makeURL(configuration: configuration, path: "/api/v1/lists") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return }
            let decoded = try JSONDecoder().decode(ListsResponse.self, from: data)
            if let revision = decoded.library_revision {
                await MainActor.run { catalog.setLibraryRevision(revision) }
            }
        } catch {
            // No bloquear la operaci?n principal por esto.
        }
    }

    private func ensureETag(listID: Int) async throws -> String {
        if let etag = await MainActor.run(body: { catalog.list(id: listID)?.etag }), !etag.isEmpty {
            return etag
        }
        // Sin etag local: refrescar para obtenerlo.
        let list = try await refreshList(listID: listID)
        if let etag = list.etag, !etag.isEmpty {
            return etag
        }
        throw ListWriteError.preconditionRequired
    }

    private func idOr(_ id: Int) -> Int { id }

    // MARK: - Transporte

    private func jsonBody(_ object: [String: Any]) throws -> Data {
        guard JSONSerialization.isValidJSONObject(object) else {
            throw ListWriteError.validation("No se pudo preparar la solicitud.")
        }
        return try JSONSerialization.data(withJSONObject: object, options: [])
    }

    private func send<T: Decodable>(method: String, path: String, body: Data?, ifMatch: String?, listIDForRefresh: Int?) async throws -> T {
        let (data, _) = try await perform(method: method, path: path, body: body, ifMatch: ifMatch, listIDForRefresh: listIDForRefresh)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw ListWriteError.decoding
        }
    }

    private func sendNoContent(method: String, path: String, body: Data?, ifMatch: String?, listIDForRefresh: Int?) async throws {
        _ = try await perform(method: method, path: path, body: body, ifMatch: ifMatch, listIDForRefresh: listIDForRefresh)
    }

    private func perform(method: String, path: String, body: Data?, ifMatch: String?, listIDForRefresh: Int?) async throws -> (Data, HTTPURLResponse) {
        guard let url = APIClient.makeURL(configuration: configuration, path: path) else {
            throw ListWriteError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body = body {
            request.httpBody = body
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        if let ifMatch = ifMatch, !ifMatch.isEmpty {
            request.setValue(ifMatch, forHTTPHeaderField: "If-Match")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let urlError as URLError {
            switch urlError.code {
            case .timedOut:
                throw ListWriteError.timeout
            case .cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .notConnectedToInternet, .dnsLookupFailed, .secureConnectionFailed, .cannotLoadFromNetwork:
                throw ListWriteError.cannotConnect
            case .cancelled:
                throw CancellationError()
            default:
                throw ListWriteError.network
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ListWriteError.network
        }

        guard let http = response as? HTTPURLResponse else {
            throw ListWriteError.invalidResponse
        }

        if (200...299).contains(http.statusCode) {
            return (data, http)
        }

        let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data)
        let code = envelope?.error.code ?? ""
        let message = (envelope?.error.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        if http.statusCode == 412 {
            if let listID = listIDForRefresh {
                _ = try? await refreshList(listID: listID)
            }
            let friendly = message.isEmpty ? "La playlist cambió en la PC. Se recargó el estado actual." : "La playlist cambió en la PC. Se recargó el estado actual."
            throw ListWriteError.preconditionFailed(friendly)
        }

        throw mapError(status: http.statusCode, code: code, message: message, data: data)
    }

    private func mapError(status: Int, code: String, message: String, data: Data) -> ListWriteError {
        switch status {
        case 400:
            return .validation(message)
        case 401:
            return .unauthorized
        case 403:
            return .forbidden
        case 404:
            if code == "item_not_found" {
                return .itemNotFound
            }
            return .notFound(message)
        case 409:
            return .duplicateName(message)
        case 412:
            return .preconditionFailed(message.isEmpty ? "La playlist cambió en la PC. Se recargó el estado actual." : message)
        case 413:
            return .payloadTooLarge
        case 422:
            if code == "invalid_track_ids" {
                let ids = parseStringArray(in: data, key: "invalid_ids")
                return .invalidTrackIDs(ids)
            }
            if code == "order_mismatch" {
                let missing = parseStringArray(in: data, key: "missing")
                let extra = parseStringArray(in: data, key: "extra")
                return .orderMismatch(missing: missing, extra: extra)
            }
            return .validation(message)
        case 428:
            return .preconditionRequired
        default:
            if !message.isEmpty {
                return .server(message)
            }
            return .server("El servidor respondi? con un error (\(status)).")
        }
    }

    private func parseStringArray(in data: Data, key: String) -> [String] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = root["error"] as? [String: Any],
              let details = error["details"] as? [String: Any],
              let array = details[key] as? [String] else {
            return []
        }
        return array
    }

    // MARK: - Lecturas auxiliares (refresco tras 412)

    private func fetchList(id: Int) async throws -> UserList? {
        guard let url = APIClient.makeURL(configuration: configuration, path: "/api/v1/lists/\(id)") else {
            throw ListWriteError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await rawData(for: request)
        guard let http = response as? HTTPURLResponse else { throw ListWriteError.invalidResponse }
        if http.statusCode == 404 { return nil }
        guard (200...299).contains(http.statusCode) else {
            let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data)
            throw mapError(status: http.statusCode, code: envelope?.error.code ?? "", message: envelope?.error.message ?? "", data: data)
        }
        do {
            return try JSONDecoder().decode(UserList.self, from: data)
        } catch {
            throw ListWriteError.decoding
        }
    }

    private func fetchAllListItems(listID: Int) async throws -> [ListItem] {
        var result: [ListItem] = []
        var seen = Set<String>()
        var offset = 0
        while true {
            var components = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false)
            components?.path = "/api/v1/lists/\(listID)/items"
            components?.queryItems = [
                URLQueryItem(name: "limit", value: "500"),
                URLQueryItem(name: "offset", value: String(offset))
            ]
            guard let url = components?.url else { throw ListWriteError.invalidResponse }
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await rawData(for: request)
            guard let http = response as? HTTPURLResponse else { throw ListWriteError.invalidResponse }
            guard (200...299).contains(http.statusCode) else {
                let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data)
                throw mapError(status: http.statusCode, code: envelope?.error.code ?? "", message: envelope?.error.message ?? "", data: data)
            }
            let page: ListItemsPage
            do {
                page = try JSONDecoder().decode(ListItemsPage.self, from: data)
            } catch {
                throw ListWriteError.decoding
            }
            for item in page.items where seen.insert(item.track.id).inserted {
                result.append(item)
            }
            guard page.page.has_more else { break }
            let next = page.page.next_offset ?? (offset + page.items.count)
            if next <= offset || page.items.isEmpty { break }
            offset = next
        }
        return result
    }

    private func rawData(for request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch let urlError as URLError {
            switch urlError.code {
            case .timedOut:
                throw ListWriteError.timeout
            case .cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .notConnectedToInternet, .dnsLookupFailed, .secureConnectionFailed, .cannotLoadFromNetwork:
                throw ListWriteError.cannotConnect
            case .cancelled:
                throw CancellationError()
            default:
                throw ListWriteError.network
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ListWriteError.network
        }
    }
}
