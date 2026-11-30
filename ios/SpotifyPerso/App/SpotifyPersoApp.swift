import SwiftUI
import WidgetKit

@main
struct SpotifyPersoApp: App {
    init() {
        // « -demo » (tests dans le simulateur, sans compte Spotify) : le widget montre une fausse pochette
        Store.demo = ProcessInfo.processInfo.arguments.contains("-demo")
        WidgetCenter.shared.reloadAllTimelines()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    if url == Config.resumeURL { Resume.openSpotifyAndPlay() }
                }
        }
    }
}
