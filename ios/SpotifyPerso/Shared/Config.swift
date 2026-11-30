import Foundation

/// Réglages communs à l'appli et au widget.
enum Config {
    /// Boîte partagée entre l'appli et le widget (doit être la même que dans les fichiers .entitlements).
    static let appGroup = "group.com.avoidddd.spotifyperso"
    /// On réutilise l'adresse du site en ligne, déjà enregistrée chez Spotify : la page renvoie à l'appli.
    static let redirectURI = "https://avoidddd.github.io/spotify-perso/"
    static let callbackScheme = "spotifyperso"
    static let scopes = "user-read-currently-playing user-read-playback-state user-modify-playback-state"
    static let widgetKind = "SpotifyPersoWidget"
    /// Adresse ouverte en touchant le widget quand Spotify est en veille.
    static let resumeURL = URL(string: "spotifyperso://reprendre")!
}

/// Jetons de connexion Spotify.
struct Tokens: Codable, Sendable {
    var access: String
    var refresh: String
    var expires: Date
}

/// Ce que l'appli et le widget se partagent (Client ID, jetons), rangé dans l'App Group.
enum Store {
    static var defaults: UserDefaults { UserDefaults(suiteName: Config.appGroup) ?? .standard }

    static var clientID: String? {
        get { defaults.string(forKey: "clientId").flatMap { $0.isEmpty ? nil : $0 } }
        set { defaults.set(newValue, forKey: "clientId") }
    }

    static var tokens: Tokens? {
        get { defaults.data(forKey: "tokens").flatMap { try? JSONDecoder().decode(Tokens.self, from: $0) } }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: "tokens")
            } else {
                defaults.removeObject(forKey: "tokens")
            }
        }
    }

    /// Dernier titre vu (pour afficher tout de suite « en lecture » quand on touche ►).
    static var lastTrack: NowPlaying? {
        get { defaults.data(forKey: "lastTrack").flatMap { try? JSONDecoder().decode(NowPlaying.self, from: $0) } }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "lastTrack") }
    }

    /// Moment où ► a été touché : Spotify met quelques secondes à repartir.
    static var resumeRequested: Date? {
        get { defaults.object(forKey: "resumeRequested") as? Date }
        set { defaults.set(newValue, forKey: "resumeRequested") }
    }

    /// Mode démo (pour les tests sans compte) : l'appli lancée avec « -demo ».
    static var demo: Bool {
        get { defaults.bool(forKey: "demo") }
        set { defaults.set(newValue, forKey: "demo") }
    }
}
