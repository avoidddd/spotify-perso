import AppIntents
import WidgetKit

/// Bouton lecture / pause du widget.
struct PlayPauseIntent: AppIntent {
    static let title: LocalizedStringResource = "Lecture / pause"

    @Parameter(title: "En lecture")
    var playing: Bool

    init() {}
    init(playing: Bool) { self.playing = playing }

    func perform() async throws -> some IntentResult {
        try await Spotify.setPlaying(!playing)
        try? await Task.sleep(for: .milliseconds(600)) // Spotify met ~0,5 s à appliquer
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// Bouton titre suivant du widget.
struct NextTrackIntent: AppIntent {
    static let title: LocalizedStringResource = "Titre suivant"

    init() {}

    func perform() async throws -> some IntentResult {
        try await Spotify.next()
        try? await Task.sleep(for: .milliseconds(600))
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
