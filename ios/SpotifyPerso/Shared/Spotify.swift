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

/// Le titre en cours.
struct NowPlaying: Codable, Hashable, Sendable {
    var title: String
    var artist: String
    var imageURL: URL?
    var isPlaying: Bool
    var progressMs: Int
    var durationMs: Int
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
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0

        struct Answer: Decodable {
            var access_token: String?
            var refresh_token: String?
            var expires_in: Double?
            var error: String?
            var error_description: String?
        }
        let answer = try? JSONDecoder().decode(Answer.self, from: data)
        guard (200..<300).contains(status), let access = answer?.access_token else {
            throw SpotifyError.refused(answer?.error_description ?? answer?.error ?? "code \(status)")
        }
        guard let refresh = answer?.refresh_token ?? Store.tokens?.refresh else {
            throw SpotifyError.refused("pas de jeton de renouvellement")
        }
        Store.tokens = Tokens(access: access, refresh: refresh,
                              expires: Date().addingTimeInterval((answer?.expires_in ?? 3600) - 60))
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

    private static func call(_ method: String, _ path: String, body: Data? = nil, retry: Bool = true) async throws -> (Data, Int) {
        let token = try await accessToken()
        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1" + path)!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if method != "GET" {
            request.httpBody = body ?? Data()
            if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 && retry, var tokens = Store.tokens {
            tokens.expires = .distantPast // jeton refusé : on le renouvelle une fois
            Store.tokens = tokens
            return try await call(method, path, body: body, retry: false)
        }
        if status == 404 && method != "GET" { throw SpotifyError.noDevice }
        if status >= 400 { throw SpotifyError.http(status) }
        return (data, status)
    }

    /// nil = rien en cours.
    static func nowPlaying() async throws -> NowPlaying? {
        let (data, status) = try await call("GET", "/me/player/currently-playing?additional_types=episode")
        if status == 204 || data.isEmpty { return nil }

        struct Image: Decodable { var url: URL; var width: Int? }
        struct Named: Decodable { var name: String }
        struct Album: Decodable { var images: [Image] }
        struct Item: Decodable {
            var name: String
            var duration_ms: Int?
            var artists: [Named]?
            var album: Album?
            var images: [Image]? // épisode de podcast
            var show: Named?
        }
        struct Answer: Decodable { var is_playing: Bool?; var progress_ms: Int?; var item: Item? }

        let answer = try JSONDecoder().decode(Answer.self, from: data)
        guard let item = answer.item else { return nil }
        let images = (item.album?.images ?? item.images ?? []).sorted { ($0.width ?? 0) < ($1.width ?? 0) }
        let image = images.first { ($0.width ?? 0) >= 250 } ?? images.last // ~300 px suffit
        let artist = item.artists.map { $0.map(\.name).joined(separator: ", ") } ?? item.show?.name ?? ""
        return NowPlaying(title: item.name, artist: artist, imageURL: image?.url,
                          isPlaying: answer.is_playing ?? false,
                          progressMs: answer.progress_ms ?? 0, durationMs: item.duration_ms ?? 0)
    }

    static func setPlaying(_ play: Bool) async throws {
        _ = try await call("PUT", play ? "/me/player/play" : "/me/player/pause")
    }

    /// Relance la lecture sur l'appli Spotify de CET iPhone (même si elle n'est pas « active »).
    /// false si Spotify n'est pas encore réveillé sur l'iPhone.
    static func playOnPhone() async throws -> Bool {
        struct Device: Decodable { var id: String?; var type: String }
        struct Answer: Decodable { var devices: [Device] }
        let (data, _) = try await call("GET", "/me/player/devices")
        let devices = try JSONDecoder().decode(Answer.self, from: data).devices
        guard let id = devices.first(where: { $0.type == "Smartphone" })?.id else { return false }
        let body = try JSONSerialization.data(withJSONObject: ["device_ids": [id], "play": true])
        _ = try await call("PUT", "/me/player", body: body)
        return true
    }

    static func next() async throws {
        _ = try await call("POST", "/me/player/next")
    }

    private static func formEncode(_ params: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return params
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&")
    }
}
