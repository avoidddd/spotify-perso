import UIKit
import WidgetKit

/// « ► SPOTIFY » du widget : Spotify s'est endormi sur l'iPhone et seul un passage par l'appli peut le
/// rouvrir. On essaie d'abord de relancer directement ; sinon on ouvre l'appli Spotify puis, pendant les
/// quelques secondes où iOS nous laisse tourner en arrière-plan, on attend qu'elle se réveille et on relance.
@MainActor
enum Resume {
    private static var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    static func openSpotifyAndPlay() {
        Journal.note("► SPOTIFY : ouverture de l'appli")
        Task {
            await Player.setPlaying(true)
            if Store.player?.needsApp == true { openSpotify() } else { Player.reloadWidgets() }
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
                if (try? await Spotify.playOnPhone()) == true {
                    await Player.waitForTrack(after: nil) { _ in true }
                    break
                }
            }
            Player.reloadWidgets()
            finish()
        }
    }

    private static func finish() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
