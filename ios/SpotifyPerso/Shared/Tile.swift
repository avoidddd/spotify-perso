import Foundation
import WidgetKit

/// Ce que la tuile affiche à un instant donné.
struct TileEntry: TimelineEntry, Sendable {
    enum Kind: Sendable { case playing, nothing, disconnected, offline }

    var date = Date()
    var kind: Kind
    var track: NowPlaying?
    var art: AsciiGrid?
    /// ► n'a pas pu relancer Spotify : toucher la tuile ouvre l'appli, qui rouvre Spotify
    var needsApp = false
}

/// Prépare une tuile à partir de l'état préparé (Player) et du cache de pochettes (ArtCache).
enum TileLoader {
    /// Taille de la grille ASCII selon la taille du widget.
    static func gridSize(for family: WidgetFamily) -> (cols: Int, rows: Int) {
        family == .systemMedium ? (22, 11) : (26, 9)
    }

    /// Toutes les tailles de pochette ASCII utilisées par les tuiles (pour les préparer d'avance).
    static let artSizes = [(26, 9), (22, 11), (18, 7), (6, 3)]
    /// Tuile « Pochette » : grande pochette ; tuile « Commandes » : mini-grille, juste pour la couleur d'accent
    static let coverSize = (cols: 18, rows: 7), controlsSize = (cols: 6, rows: 3)

    static func vinylArt(_ family: WidgetFamily) -> AsciiGrid? {
        let (cols, rows) = gridSize(for: family)
        return vinylArt(cols: cols, rows: rows)
    }

    static func vinylArt(cols: Int, rows: Int) -> AsciiGrid? {
        AsciiArt.vinyl().map { AsciiArt.grid(from: $0, cols: cols, rows: rows) }
    }

    /// Exemple affiché dans la galerie des widgets et en mode démo.
    static func sample(_ family: WidgetFamily, playing: Bool = true) -> TileEntry {
        let (cols, rows) = gridSize(for: family)
        return sample(cols: cols, rows: rows, playing: playing)
    }

    static func sample(cols: Int, rows: Int, playing: Bool = true) -> TileEntry {
        let track = NowPlaying(title: "Coucher de soleil", artist: "Spotify Perso", imageURL: nil,
                               isPlaying: playing, progressMs: 83_000, durationMs: 214_000,
                               shuffle: true, repeatMode: 1, liked: true, at: Date())
        let cover = AsciiArt.demoCover()
        let image = Look.current.style == .vinyle ? cover.flatMap { AsciiArt.vinyl(label: $0) } : cover
        var art = image.map { AsciiArt.grid(from: $0, cols: cols, rows: rows, message: Look.current.style == .vinyle ? "" : track.title) }
        if let cover { art?.hues = AsciiArt.palette(AsciiArt.pixels(of: cover, width: 48, height: 48, aspect: 1)) }
        return TileEntry(kind: .playing, track: track, art: art)
    }

    static func load(_ family: WidgetFamily) async -> TileEntry {
        let (cols, rows) = gridSize(for: family)
        return await load(cols: cols, rows: rows)
    }

    static func load(cols: Int, rows: Int) async -> TileEntry {
        if Store.demo { return sample(cols: cols, rows: rows) }
        guard Store.clientID != nil, Store.tokens != nil else {
            return TileEntry(kind: .disconnected, art: vinylArt(cols: cols, rows: rows))
        }
        do {
            let snapshot = try await Player.current()
            guard let track = snapshot.track else {
                return TileEntry(kind: .nothing, art: vinylArt(cols: cols, rows: rows), needsApp: snapshot.needsApp)
            }
            var art: AsciiGrid?
            if let url = track.imageURL {
                art = await ArtCache.grid(for: url, cols: cols, rows: rows, message: track.title, variant: Look.current.style.rawValue)
            }
            return TileEntry(kind: .playing, track: track, art: art ?? vinylArt(cols: cols, rows: rows))
        } catch SpotifyError.notConnected {
            return TileEntry(kind: .disconnected, art: vinylArt(cols: cols, rows: rows))
        } catch {
            return TileEntry(kind: .offline, art: vinylArt(cols: cols, rows: rows))
        }
    }

    /// Entrées de la timeline. iOS dessine TOUTES les entrées avant d'afficher la première : chaque entrée
    /// en plus retarde l'affichage après un appui (mesuré : 14 entrées = +1,4 s sur l'iPhone).
    /// Donc une seule entrée, sauf pour les tuiles avec une barre ASCII : `barSteps` crans en tout,
    /// (le temps, lui, avance tout seul avec Text(timerInterval:)).
    static func timeline(_ family: WidgetFamily, barSteps: Int = 0) async -> [TileEntry] {
        let (cols, rows) = gridSize(for: family)
        return await timeline(cols: cols, rows: rows, barSteps: barSteps, label: family == .systemMedium ? "lecteur moyen" : "lecteur petit")
    }

    static func timeline(cols: Int, rows: Int, barSteps: Int = 0, label: String) async -> [TileEntry] {
        let first = await Journal.time("getTimeline \(label)") { await load(cols: cols, rows: rows) }
        guard barSteps > 1, let track = first.track, track.isPlaying, let range = track.timeline else { return [first] }
        let step = range.upperBound.timeIntervalSince(range.lowerBound) / Double(barSteps)
        var entries = [first]
        for k in 1..<barSteps {
            let date = range.lowerBound.addingTimeInterval(step * Double(k))
            if date > first.date.addingTimeInterval(1) { entries.append(TileEntry(date: date, kind: first.kind, track: track, art: first.art)) }
        }
        return entries
    }

    static func nextReload(after entries: [TileEntry]) -> Date {
        let first = entries[0]
        if let track = first.track, track.isPlaying, let end = track.timeline?.upperBound, end > Date() {
            return end.addingTimeInterval(2)
        }
        return Date().addingTimeInterval(first.kind == .offline ? 5 * 60 : 15 * 60)
    }
}
