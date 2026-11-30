import Foundation

/// Réglages communs à l'appli et au widget.
enum Config {
    /// Boîte partagée entre l'appli et le widget (doit être la même que dans les fichiers .entitlements).
    static let appGroup = "group.com.avoidddd.spotifyperso"
    /// On réutilise l'adresse du site en ligne, déjà enregistrée chez Spotify : la page renvoie à l'appli.
    static let redirectURI = "https://avoidddd.github.io/spotify-perso/"
    static let callbackScheme = "spotifyperso"
    /// Lecteur + ♥ + bibliothèque (titres likés, récemment écoutés, playlists).
    static let scopes = "user-read-currently-playing user-read-playback-state user-modify-playback-state "
        + "user-library-read user-library-modify user-read-recently-played playlist-read-private playlist-read-collaborative"
    static let widgetKind = "SpotifyPersoWidget"
    /// Adresse ouverte en touchant le widget quand Spotify est en veille.
    static let resumeURL = URL(string: "spotifyperso://reprendre")!
}

/// Jetons de connexion Spotify.
struct Tokens: Codable, Sendable {
    var access: String
    var refresh: String
    var expires: Date
    /// Autorisations accordées (une connexion d'avant une nouvelle fonction ne les a pas toutes)
    var scope: String?

    var hasAllScopes: Bool {
        let granted = Set((scope ?? "").split(separator: " ").map(String.init))
        return Config.scopes.split(separator: " ").allSatisfy { granted.contains(String($0)) }
    }
}

/// Ce que l'appli et le widget se partagent, rangé dans l'App Group.
enum Store {
    static var defaults: UserDefaults { UserDefaults(suiteName: Config.appGroup) ?? .standard }

    private static func load<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func save<T: Encodable>(_ value: T?, _ key: String) {
        if let value, let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    static var clientID: String? {
        get { defaults.string(forKey: "clientId").flatMap { $0.isEmpty ? nil : $0 } }
        set { defaults.set(newValue, forKey: "clientId") }
    }

    static var tokens: Tokens? {
        get { load("tokens") }
        set { save(newValue, "tokens") }
    }

    /// État préparé du lecteur (lu par le widget sans appeler Spotify).
    static var player: PlayerSnapshot? {
        get { load("player") }
        set { save(newValue, "player") }
    }

    /// ♥ déjà vérifiés, par titre (on ne redemande que quand le titre change).
    static var likes: [String: Bool] {
        get { load("likes") ?? [:] }
        set { save(newValue.count > 200 ? [:] : newValue, "likes") }
    }

    /// Bibliothèque en cache (rechargée par l'appli ou au plus une fois par heure).
    static var library: [LibraryItem] {
        get { load("library") ?? [] }
        set { save(newValue, "library") }
    }

    static var librarySaved: Date? {
        get { defaults.object(forKey: "librarySaved") as? Date }
        set { defaults.set(newValue, forKey: "librarySaved") }
    }

    /// Page affichée dans la tuile Bibliothèque (▲▼).
    static var libraryPage: Int {
        get { defaults.integer(forKey: "libraryPage") }
        set { defaults.set(newValue, forKey: "libraryPage") }
    }

    /// Mode démo (pour les tests sans compte) : l'appli lancée avec « -demo ».
    static var demo: Bool {
        get { defaults.bool(forKey: "demo") }
        set { defaults.set(newValue, forKey: "demo") }
    }
}
