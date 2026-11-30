import SwiftUI
import WidgetKit

@main
struct SpotifyPersoApp: App {
    init() {
        // « -demo » (tests dans le simulateur, sans compte Spotify) : le widget montre une fausse pochette
        Store.demo = ProcessInfo.processInfo.arguments.contains("-demo")
        #if DEBUG
        // Tests dans le simulateur : « -inject <client id> <jeton d'accès> » (sans jeton de renouvellement,
        // pour ne jamais gêner la connexion de l'iPhone : le simulateur est déconnecté au bout d'une heure)
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-inject"), i + 2 < args.count {
            Store.clientID = args[i + 1]
            Store.tokens = Tokens(access: args[i + 2], refresh: "simulateur", expires: Date().addingTimeInterval(1800),
                                  scope: args.count > i + 3 ? args[i + 3] : nil)
            Store.player = nil
        }
        #endif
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
