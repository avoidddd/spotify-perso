import UIKit
import WidgetKit

/// ► du widget (Spotify en pause ou en veille). Si Spotify est encore éveillé, on relance directement.
/// Sinon on ouvre l'appli Spotify puis, pendant les quelques secondes où iOS nous laisse tourner en
/// arrière-plan, on attend qu'elle se réveille et on relance la musique dessus.
@MainActor
enum Resume {
    private static var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    static func openSpotifyAndPlay() {
        // On est encore au premier plan : iOS accepte de mettre le widget à jour maintenant
        Store.resumeRequested = Date()
        WidgetCenter.shared.reloadAllTimelines()
        Task {
            if (try? await Spotify.setPlaying(true)) != nil {
                try? await Task.sleep(for: .milliseconds(800))
                WidgetCenter.shared.reloadAllTimelines()
            } else {
                openSpotify()
            }
        }
    }

    private static func openSpotify() {
        let app = UIApplication.shared
        backgroundTask = app.beginBackgroundTask { finish() }
        // lien officiel de Spotify : iOS ouvre l'appli directement, sans demander de confirmation
        app.open(URL(string: "https://open.spotify.com/")!, options: [.universalLinksOnly: true]) { opened in
            if !opened { app.open(URL(string: "spotify:")!) }
        }
        Task {
            for _ in 0..<15 {
                try? await Task.sleep(for: .seconds(1))
                if (try? await Spotify.playOnPhone()) == true { break }
            }
            try? await Task.sleep(for: .seconds(1))
            WidgetCenter.shared.reloadAllTimelines()
            finish()
        }
    }

    private static func finish() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
