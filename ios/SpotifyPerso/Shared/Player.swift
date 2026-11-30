import CryptoKit
import Foundation
import WidgetKit

/// Le « moteur » partagé par l'appli, le widget et ses boutons.
/// Un appui met d'abord à jour l'état préparé (affiché tout de suite), puis appelle Spotify.
enum Player {
    /// Durée pendant laquelle un état décidé par un appui est affiché sans redemander à Spotify
    static let trustWindow: TimeInterval = 5

    /// Demande l'état à Spotify, ajoute le ♥ (en cache par titre) et l'enregistre.
    @discardableResult
    static func refresh() async throws -> PlayerSnapshot {
        // état et file d'attente en même temps (pas plus lent qu'un seul appel)
        async let queued = try? Spotify.upNext()
        let track = try await Journal.time("GET /me/player") { try await Spotify.player() }
        var snapshot = PlayerSnapshot(track: await withLike(track))
        snapshot.upNext = track == nil ? nil : await queued
        // pochette du titre suivant préparée d'avance : rien à télécharger au moment de ►►
        if let next = snapshot.upNext, let url = next.imageURL {
            for (cols, rows) in TileLoader.artSizes {
                _ = await ArtCache.grid(for: url, cols: cols, rows: rows, message: next.title, variant: Look.current.style.rawValue)
            }
        }
        // ► n'a pas pu relancer Spotify : on continue de proposer « ► SPOTIFY » tant que rien ne joue
        if track == nil, Store.player?.needsApp == true { snapshot.needsApp = true }
        Store.player = snapshot
        return snapshot
    }

    /// État à afficher : celui d'un appui récent s'il est encore « sûr », sinon celui de Spotify.
    static func current() async throws -> PlayerSnapshot {
        if let snapshot = Store.player, snapshot.trusted {
            Journal.note("état préparé utilisé (aucun appel réseau)")
            return snapshot
        }
        return try await refresh()
    }

    /// ♥ du titre : en cache par titre, demandé à Spotify seulement pour un nouveau titre.
    static func withLike(_ track: NowPlaying?) async -> NowPlaying? {
        guard var track, let uri = track.uri else { return track }
        if let known = Store.likes[uri] {
            track.liked = known
        } else if let liked = try? await Spotify.isLiked(uri) {
            track.liked = liked
            Store.likes[uri] = liked
        }
        return track
    }

    /// Enregistre un état sûr pendant quelques secondes.
    static func trust(_ track: NowPlaying?, needsApp: Bool = false, upNext: NowPlaying?? = nil) {
        Store.player = PlayerSnapshot(track: track, trustUntil: Date().addingTimeInterval(trustWindow), needsApp: needsApp,
                                      upNext: upNext ?? (track?.uri == Store.player?.track?.uri ? Store.player?.upNext : nil))
    }

    /// Change tout de suite l'état affiché (optimiste).
    static func assume(_ change: (inout NowPlaying) -> Void) {
        guard var track = Store.player?.track else { return }
        track.progressMs = track.position(at: Date())
        track.at = Date()
        change(&track)
        trust(track)
    }

    /// L'appel a échoué : le prochain affichage redemandera à Spotify.
    static func distrust() {
        guard var snapshot = Store.player else { return }
        snapshot.trustUntil = nil
        Store.player = snapshot
    }

    /// Attend que Spotify ait appliqué un changement de titre (toutes les 150 ms, 2,4 s au plus),
    /// puis enregistre le nouveau titre : le widget l'affiche sans redemander.
    static func waitForTrack(after old: NowPlaying?, accept: @Sendable (NowPlaying) -> Bool) async {
        for _ in 0..<16 {
            try? await Task.sleep(for: .milliseconds(150))
            if let track = try? await Spotify.player(), track.uri != old?.uri || accept(track) {
                async let queued = try? Spotify.upNext() // pour le ►► suivant
                trust(await withLike(track), upNext: .some(await queued))
                return
            }
        }
        distrust()
    }

    static func reloadWidgets() { WidgetCenter.shared.reloadAllTimelines() }

    // ---------- Commandes ----------

    /// ► / ▌▌ : bascule d'après l'état réel de Spotify (la tuile peut afficher un état périmé :
    /// envoyer « pause » à une musique déjà en pause ne ferait rien et obligerait à appuyer deux fois).
    static func togglePlay(shown: Bool) async {
        var playing = shown
        if let snapshot = Store.player, snapshot.trusted {
            playing = snapshot.track?.isPlaying ?? false
        } else if let actual = try? await Spotify.player() {
            playing = actual.isPlaying
        } else if Store.player?.track == nil {
            playing = false
        }
        await setPlaying(!playing)
    }

    static func setPlaying(_ play: Bool) async {
        let before = Store.player?.track
        assume { $0.isPlaying = play }
        do {
            try await Spotify.setPlaying(play)
            if before == nil { await waitForTrack(after: nil) { _ in true } } // rien n'était affiché
        } catch SpotifyError.noDevice where play {
            Journal.note("lecture : aucun appareil, essai sur l'iPhone")
            // Spotify s'est mis en veille : on essaie de relancer l'iPhone directement
            if (try? await Spotify.playOnPhone()) == true {
                await waitForTrack(after: nil) { _ in true }
            } else {
                trust(nil, needsApp: true) // seule l'appli peut rouvrir Spotify
            }
        } catch {
            distrust()
        }
    }

    static func skip(forward: Bool) async {
        let before = Store.player?.track
        do {
            try await forward ? Spotify.next() : Spotify.previous()
            Journal.note(forward ? "suivant envoyé" : "précédent envoyé")
            // « précédent » au milieu d'un titre le reprend au début (même titre)
            await waitForTrack(after: before) { !forward && $0.progressMs < 3000 }
        } catch {
            Journal.note("\(forward ? "suivant" : "précédent") refusé : \(error.localizedDescription)")
            distrust()
        }
    }

    static func toggleShuffle() async {
        let on = !(Store.player?.track?.shuffle ?? false)
        assume { $0.shuffle = on }
        do { try await Spotify.setShuffle(on) } catch { distrust() }
    }

    static func nextRepeat() async {
        let mode = ((Store.player?.track?.repeatMode ?? 0) + 1) % 3
        assume { $0.repeatMode = mode }
        do { try await Spotify.setRepeat(mode) } catch { distrust() }
    }

    static func toggleLike() async {
        guard let track = Store.player?.track, let uri = track.uri else { return }
        let liked = !(track.liked ?? false)
        assume { $0.liked = liked }
        do {
            try await Spotify.setLiked(uri, liked)
            Store.likes[uri] = liked
        } catch {
            distrust()
        }
    }

    /// Lance des titres / une playlist, puis attend le nouveau titre.
    static func play(uris: [String]? = nil, context: String? = nil) async {
        let before = Store.player?.track
        do {
            try await Spotify.play(uris: uris, context: context)
            // la liste peut commencer par le titre déjà en cours : il repart alors du début
            await waitForTrack(after: before) { $0.progressMs < 3000 }
        } catch SpotifyError.noDevice {
            trust(nil, needsApp: true)
        } catch {
            distrust()
        }
    }
}

/// Pochettes déjà converties en ASCII, gardées dans l'App Group : même image = ni téléchargement ni conversion.
enum ArtCache {
    /// À augmenter quand le dessin ASCII change : les anciennes pochettes en cache sont alors ignorées
    static let version = 2

    private static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Config.appGroup)?
            .appendingPathComponent("Library/Caches/art", isDirectory: true)
    }

    static func grid(for url: URL, cols: Int, rows: Int, message: String, variant: String = "") async -> AsciiGrid? {
        let key = SHA256.hash(data: Data("v\(version)|\(url)|\(cols)x\(rows)|\(message)|\(variant)".utf8))
            .map { String(format: "%02x", $0) }.joined()
        let file = folder?.appendingPathComponent(key + ".json")
        if let file, let data = try? Data(contentsOf: file), let grid = try? JSONDecoder().decode(AsciiGrid.self, from: data) {
            Journal.note("pochette en cache")
            return grid
        }
        guard let image = try? await Journal.time("téléchargement pochette", { try await Spotify.session.data(from: url).0 }),
              let grid = AsciiArt.grid(from: image, cols: cols, rows: rows, message: message, variant: variant)
        else { return nil }
        if let file, let folder {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? JSONEncoder().encode(grid).write(to: file)
            prune(folder)
        }
        return grid
    }

    /// Garde les 60 pochettes les plus récentes.
    private static func prune(_ folder: URL) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        guard files.count > 60 else { return }
        let dated = files.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
        for (file, _) in dated.sorted(by: { $0.1 < $1.1 }).prefix(files.count - 60) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
