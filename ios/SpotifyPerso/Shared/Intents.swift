import AppIntents
import WidgetKit

/// Envoie une commande à Spotify puis met le widget à jour. Si Spotify s'est mis en veille
/// (« aucun appareil »), on met juste le widget à jour : il affichera le bouton « ► SPOTIFY ».
private func command(_ action: () async throws -> Void) async throws {
    do {
        try await action()
        try? await Task.sleep(for: .milliseconds(600)) // Spotify met ~0,5 s à appliquer
    } catch SpotifyError.noDevice {
        // rien à relancer à distance : l'appli Spotify de l'iPhone s'est coupée
    }
    WidgetCenter.shared.reloadAllTimelines()
}

/// Bouton lecture / pause du widget.
struct PlayPauseIntent: AppIntent {
    static let title: LocalizedStringResource = "Lecture / pause"

    @Parameter(title: "En lecture")
    var playing: Bool

    init() {}
    init(playing: Bool) { self.playing = playing }

    func perform() async throws -> some IntentResult {
        Store.resumeRequested = nil
        try await command { try await Spotify.setPlaying(!playing) }
        return .result()
    }
}

/// Bouton titre suivant du widget.
struct NextTrackIntent: AppIntent {
    static let title: LocalizedStringResource = "Titre suivant"

    init() {}

    func perform() async throws -> some IntentResult {
        try await command { try await Spotify.next() }
        return .result()
    }
}
