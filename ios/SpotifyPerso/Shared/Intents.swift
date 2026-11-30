import AppIntents
import WidgetKit

/// Exécute une commande en notant sa durée, puis met à jour toutes les tuiles.
/// (Les rechargements qui suivent un appui sur un bouton ne comptent pas dans le budget d'iOS.)
private func run(_ label: String, _ action: () async -> Void) async {
    await Journal.time("appui \(label)") { await action() }
    Player.reloadWidgets()
}

/// ► / ▌▌
struct PlayPauseIntent: AppIntent {
    static let title: LocalizedStringResource = "Lecture / pause"

    @Parameter(title: "En lecture")
    var playing: Bool

    init() {}
    init(playing: Bool) { self.playing = playing }

    func perform() async throws -> some IntentResult {
        await run(playing ? "pause" : "lecture") { await Player.setPlaying(!playing) }
        return .result()
    }
}

/// ►►|
struct NextTrackIntent: AppIntent {
    static let title: LocalizedStringResource = "Titre suivant"
    init() {}

    func perform() async throws -> some IntentResult {
        await run("suivant") { await Player.skip(forward: true) }
        return .result()
    }
}

/// |◄◄
struct PreviousTrackIntent: AppIntent {
    static let title: LocalizedStringResource = "Titre précédent"
    init() {}

    func perform() async throws -> some IntentResult {
        await run("précédent") { await Player.skip(forward: false) }
        return .result()
    }
}

/// Toucher la pochette ou le titre : redemande l'état à Spotify (gratuit pour le budget d'iOS).
struct RefreshIntent: AppIntent {
    static let title: LocalizedStringResource = "Rafraîchir"
    init() {}

    func perform() async throws -> some IntentResult {
        await run("rafraîchir") { _ = try? await Player.refresh() }
        return .result()
    }
}

/// [aléa]
struct ShuffleIntent: AppIntent {
    static let title: LocalizedStringResource = "Aléatoire"
    init() {}

    func perform() async throws -> some IntentResult {
        await run("aléatoire") { await Player.toggleShuffle() }
        return .result()
    }
}

/// [boucle] : off -> toute la liste -> ce titre
struct RepeatIntent: AppIntent {
    static let title: LocalizedStringResource = "Boucle"
    init() {}

    func perform() async throws -> some IntentResult {
        await run("boucle") { await Player.nextRepeat() }
        return .result()
    }
}

/// ♥
struct LikeIntent: AppIntent {
    static let title: LocalizedStringResource = "J'aime"
    init() {}

    func perform() async throws -> some IntentResult {
        await run("like") { await Player.toggleLike() }
        return .result()
    }
}

/// 📻 radio à partir du titre en cours
struct RadioIntent: AppIntent {
    static let title: LocalizedStringResource = "Radio"
    init() {}

    func perform() async throws -> some IntentResult {
        await run("radio") {
            guard let track = Store.player?.track else { return }
            let before = track
            do {
                try await Radio.start(from: track)
                // la radio commence par le titre en cours, repris au début
                await Player.waitForTrack(after: before) { $0.progressMs < 3000 }
            } catch {
                Player.distrust()
            }
        }
        return .result()
    }
}

/// ▲▼ de la tuile Bibliothèque
struct LibraryPageIntent: AppIntent {
    static let title: LocalizedStringResource = "Page de la bibliothèque"

    @Parameter(title: "Décalage")
    var delta: Int

    init() {}
    init(delta: Int) { self.delta = delta }

    func perform() async throws -> some IntentResult {
        let pages = Library.pages(Store.library.count)
        Store.libraryPage = (Store.libraryPage + delta + pages) % pages
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// Toucher une ligne de la bibliothèque : la lancer
struct PlayLibraryIntent: AppIntent {
    static let title: LocalizedStringResource = "Lancer"

    @Parameter(title: "Rang")
    var index: Int

    init() {}
    init(index: Int) { self.index = index }

    func perform() async throws -> some IntentResult {
        let items = Store.demo ? LibraryEntry.demoItems : Store.library
        guard items.indices.contains(index) else { return .result() }
        await run("bibliothèque") { await Library.play(items[index]) }
        return .result()
    }
}
