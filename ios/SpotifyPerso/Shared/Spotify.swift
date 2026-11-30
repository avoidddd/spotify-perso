import Foundation

enum SpotifyError: LocalizedError {
    case notConnected, noClientID, refused(String), http(Int), noDevice

    var errorDescription: String? {
        switch self {
        case .notConnected: "Pas connecté"
        case .noClientID: "Client ID manquant"
        case .refused(let why): "Connexion refusée : \(why)"
        case .http(let code): "Spotify a répondu \(code)"
        case .noDevice: "Ouvre Spotify sur un appareil"
        }
    }
}

/// Un titre (bibliothèque, radio).
struct SimpleTrack: Hashable, Sendable {
    var uri: String
    var name: String
    var artist: String
}

/// Une entrée de la tuile Bibliothèque.
struct LibraryItem: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case liked, recent, playlist }
    var kind: Kind
    var name: String
    var imageURL: URL?
    var uri: String?
}

/// Un seul renouvellement de jeton à la fois : Spotify invalide l'ancien jeton de renouvellement.
actor TokenRefresher {
    static let shared = TokenRefresher()
    private var running: Task<String, Error>?

    func refresh(_ refreshToken: String) async throws -> String {
        if let running { return try await running.value }
        let task = Task { try await Spotify.requestToken(["grant_type": "refresh_token", "refresh_token": refreshToken]) }
        running = task
        defer { running = nil }
        return try await task.value
    }
}

enum Spotify {
    /// Délais courts : un réseau lent ne doit pas bloquer le widget.
    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 15
        return URLSession(configuration: config)
    }()

    // ---------- Connexion (PKCE, sans secret) ----------

    /// Demande un jeton à Spotify et l'enregistre. Spotify renvoie souvent un NOUVEAU jeton de
    /// renouvellement : on le garde toujours, sinon on serait déconnecté.
    @discardableResult
    static func requestToken(_ params: [String: String]) async throws -> String {
        guard let clientID = Store.clientID else { throw SpotifyError.noClientID }
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formEncode(params.merging(["client_id": clientID]) { a, _ in a }).data(using: .utf8)
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0

        struct Answer: Decodable {
            var access_token: String?
            var refresh_token: String?
            var expires_in: Double?
            var scope: String?
            var error: String?
            var error_description: String?
        }
        let answer = try? JSONDecoder().decode(Answer.self, from: data)
        guard (200..<300).contains(status), let access = answer?.access_token else {
            throw SpotifyError.refused(answer?.error_description ?? answer?.error ?? "code \(status)")
        }
        let old = Store.tokens
        guard let refresh = answer?.refresh_token ?? old?.refresh else {
            throw SpotifyError.refused("pas de jeton de renouvellement")
        }
        Store.tokens = Tokens(access: access, refresh: refresh,
                              expires: Date().addingTimeInterval((answer?.expires_in ?? 3600) - 60),
                              scope: answer?.scope ?? old?.scope)
        return access
    }

    /// Jeton valide, renouvelé tout seul s'il a expiré.
    static func accessToken() async throws -> String {
        guard let tokens = Store.tokens else { throw SpotifyError.notConnected }
        if Date() < tokens.expires { return tokens.access }
        do {
            return try await TokenRefresher.shared.refresh(tokens.refresh)
        } catch SpotifyError.refused {
            // L'appli et le widget sont deux programmes : l'autre a peut-être déjà renouvelé
            if let newer = Store.tokens, newer.refresh != tokens.refresh {
                if Date() < newer.expires { return newer.access }
                if let access = try? await TokenRefresher.shared.refresh(newer.refresh) { return access }
            }
            Store.tokens = nil
            throw SpotifyError.notConnected
        }
    }

    // ---------- API ----------

    private static func call(_ method: String, _ path: String, json: [String: Any]? = nil, retry: Bool = true) async throws -> (Data, Int) {
        let token = try await accessToken()
        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1" + path)!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if method != "GET" {
            request.httpBody = try json.map { try JSONSerialization.data(withJSONObject: $0) } ?? Data()
            if json != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where retry && [.networkConnectionLost, .notConnectedToInternet, .timedOut,
                                                           .cannotConnectToHost, .secureConnectionFailed, .cancelled].contains(error.code) {
            // Entre deux appuis, iOS endort le widget et coupe sa connexion : le premier appel échoue aussitôt
            // (mesuré : 10-20 ms, un appui sur deux). On réessaie une fois, avec une connexion neuve.
            Journal.note("réseau : \(error.code.rawValue) sur \(method) \(path.prefix(30)), nouvel essai")
            return try await call(method, path, json: json, retry: false)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 && retry, var tokens = Store.tokens {
            tokens.expires = .distantPast // jeton refusé : on le renouvelle une fois
            Store.tokens = tokens
            return try await call(method, path, json: json, retry: false)
        }
        if status == 404 && method != "GET" { throw SpotifyError.noDevice }
        if status >= 400 { throw SpotifyError.http(status) }
        return (data, status)
    }

    private static func get<T: Decodable>(_ path: String, as type: T.Type) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await call("GET", path).0)
    }

    private struct Image: Decodable { var url: URL; var width: Int? }
    private struct Named: Decodable { var id: String?; var name: String }

    /// Image d'environ 300 px (assez pour l'ASCII, rapide à télécharger).
    private static func pick(_ images: [Image]?) -> URL? {
        let sorted = (images ?? []).sorted { ($0.width ?? 0) < ($1.width ?? 0) }
        return (sorted.first { ($0.width ?? 0) >= 250 } ?? sorted.last)?.url
    }

    /// État du lecteur (titre, lecture, aléatoire, boucle). nil = rien en cours.
    static func player() async throws -> NowPlaying? {
        let (data, status) = try await call("GET", "/me/player?additional_types=episode")
        if status == 204 || data.isEmpty { return nil }

        struct Album: Decodable { var images: [Image]? }
        struct Item: Decodable {
            var name: String
            var uri: String?
            var duration_ms: Int?
            var artists: [Named]?
            var album: Album?
            var images: [Image]? // épisode de podcast
            var show: Named?
        }
        struct Answer: Decodable {
            var is_playing: Bool?
            var progress_ms: Int?
            var item: Item?
            var shuffle_state: Bool?
            var repeat_state: String?
        }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        guard let item = answer.item else { return nil }
        let artists = item.artists?.map { Artist(id: $0.id, name: $0.name) }
        return NowPlaying(
            title: item.name,
            artist: artists?.map(\.name).joined(separator: ", ") ?? item.show?.name ?? "",
            imageURL: pick(item.album?.images ?? item.images),
            isPlaying: answer.is_playing ?? false,
            progressMs: answer.progress_ms ?? 0, durationMs: item.duration_ms ?? 0,
            uri: item.uri, artists: artists, shuffle: answer.shuffle_state,
            repeatMode: ["off", "context", "track"].firstIndex(of: answer.repeat_state ?? "off"),
            at: Date())
    }

    /// Le prochain titre de la file d'attente (pour l'afficher dès l'appui sur ►►).
    static func upNext() async throws -> NowPlaying? {
        struct Album: Decodable { var images: [Image]? }
        struct Item: Decodable { var name: String; var uri: String?; var duration_ms: Int?; var artists: [Named]?; var album: Album? }
        struct Answer: Decodable { var queue: [Item]? }
        guard let item = try await get("/me/player/queue", as: Answer.self).queue?.first else { return nil }
        let artists = item.artists?.map { Artist(id: $0.id, name: $0.name) }
        return NowPlaying(title: item.name, artist: artists?.map(\.name).joined(separator: ", ") ?? "",
                          imageURL: pick(item.album?.images), isPlaying: true, progressMs: 0,
                          durationMs: item.duration_ms ?? 0, uri: item.uri, artists: artists)
    }

    // ---------- Commandes ----------

    static func setPlaying(_ play: Bool) async throws {
        _ = try await call("PUT", play ? "/me/player/play" : "/me/player/pause")
    }

    static func next() async throws { _ = try await call("POST", "/me/player/next") }
    static func previous() async throws { _ = try await call("POST", "/me/player/previous") }

    static func setShuffle(_ on: Bool) async throws {
        _ = try await call("PUT", "/me/player/shuffle?state=\(on)")
    }

    static func setRepeat(_ mode: Int) async throws {
        _ = try await call("PUT", "/me/player/repeat?state=\(["off", "context", "track"][mode % 3])")
    }

    /// L'identifiant de l'appli Spotify de CET iPhone, si elle est éveillée.
    static func phoneID() async throws -> String? {
        struct Device: Decodable { var id: String?; var type: String }
        struct Answer: Decodable { var devices: [Device] }
        return try await get("/me/player/devices", as: Answer.self).devices.first { $0.type == "Smartphone" }?.id
    }

    /// Relance la lecture sur l'appli Spotify de CET iPhone (même si elle n'est pas « active »).
    /// false si Spotify n'est pas éveillé sur l'iPhone.
    static func playOnPhone() async throws -> Bool {
        guard let id = try await phoneID() else { return false }
        _ = try await call("PUT", "/me/player", json: ["device_ids": [id], "play": true])
        return true
    }

    /// Lance des titres ou une playlist ; si aucun appareil n'est actif, sur l'iPhone.
    static func play(uris: [String]? = nil, context: String? = nil) async throws {
        var body: [String: Any] = [:]
        if let uris { body["uris"] = Array(uris.prefix(100)) }
        if let context { body["context_uri"] = context }
        do {
            _ = try await call("PUT", "/me/player/play", json: body)
        } catch SpotifyError.noDevice {
            guard let id = try await phoneID() else { throw SpotifyError.noDevice }
            _ = try await call("PUT", "/me/player/play?device_id=\(id)", json: body)
        }
    }

    // ---------- ♥ ----------

    private static func encoded(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s
    }

    static func isLiked(_ uri: String) async throws -> Bool {
        try await get("/me/library/contains?uris=\(encoded(uri))", as: [Bool].self).first ?? false
    }

    static func setLiked(_ uri: String, _ liked: Bool) async throws {
        _ = try await call(liked ? "PUT" : "DELETE", "/me/library?uris=\(encoded(uri))")
    }

    // ---------- Bibliothèque (comme loadLibrary dans app.js) ----------

    static func playlists() async throws -> [LibraryItem] {
        struct Playlist: Decodable { var name: String; var uri: String; var images: [Image]? }
        struct Page: Decodable { var items: [Playlist?] }
        return try await get("/me/playlists?limit=50", as: Page.self).items.compactMap { $0 }
            .map { LibraryItem(kind: .playlist, name: $0.name, imageURL: pick($0.images), uri: $0.uri) }
    }

    private struct TrackJSON: Decodable { var uri: String?; var name: String; var artists: [Named]?; var is_local: Bool? }

    /// Titres likés ou récemment écoutés (50 premiers), à lancer avec play(uris:).
    static func tracks(of kind: LibraryItem.Kind) async throws -> [String] {
        struct Entry: Decodable { var track: TrackJSON? }
        struct Page: Decodable { var items: [Entry] }
        let path = kind == .liked ? "/me/tracks?limit=50" : "/me/player/recently-played?limit=50"
        return try await get(path, as: Page.self).items
            .compactMap { $0.track }.filter { $0.is_local != true }.compactMap(\.uri)
    }

    // ---------- Radio (comme playRadio dans app.js) ----------

    static func genres(ofArtist id: String) async throws -> [String] {
        struct Answer: Decodable { var genres: [String]? }
        return try await get("/artists/\(id)", as: Answer.self).genres ?? []
    }

    /// Recherche de titres (10 au maximum : règle Spotify 2026).
    static func searchTracks(_ query: String, offset: Int = 0) async -> [SimpleTrack] {
        struct Answer: Decodable { struct Tracks: Decodable { var items: [TrackJSON?] }; var tracks: Tracks }
        var url = URLComponents()
        url.queryItems = [.init(name: "q", value: query), .init(name: "type", value: "track"),
                          .init(name: "limit", value: "10"), .init(name: "offset", value: String(offset))]
        guard let answer = try? await get("/search?" + (url.percentEncodedQuery ?? ""), as: Answer.self) else { return [] }
        return answer.tracks.items.compactMap { $0 }.compactMap { t in
            t.uri.map { SimpleTrack(uri: $0, name: t.name, artist: t.artists?.first?.name ?? "") }
        }
    }

    private static func formEncode(_ params: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return params
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&")
    }
}
