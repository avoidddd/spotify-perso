import Foundation
import WidgetKit

/// Ce que la tuile affiche à un instant donné.
struct TileEntry: TimelineEntry, Sendable {
    enum Kind: Sendable { case playing, nothing, disconnected, offline }

    var date = Date()
    var kind: Kind
    var track: NowPlaying?
    var art: AsciiGrid?
}

/// Prépare une tuile : demande le titre en cours à Spotify et convertit la pochette en ASCII.
enum TileLoader {
    /// Taille de la grille ASCII selon la taille du widget.
    static func gridSize(for family: WidgetFamily) -> (cols: Int, rows: Int) {
        family == .systemMedium ? (22, 11) : (26, 9)
    }

    static func vinylArt(_ family: WidgetFamily) -> AsciiGrid? {
        let (cols, rows) = gridSize(for: family)
        return AsciiArt.vinyl().map { AsciiArt.grid(from: $0, cols: cols, rows: rows) }
    }

    /// Exemple affiché dans la galerie des widgets et en mode démo.
    static func sample(_ family: WidgetFamily, playing: Bool = true) -> TileEntry {
        let (cols, rows) = gridSize(for: family)
        let track = NowPlaying(title: "Coucher de soleil", artist: "Spotify Perso", imageURL: nil,
                               isPlaying: playing, progressMs: 83_000, durationMs: 214_000)
        let art = AsciiArt.demoCover().map { AsciiArt.grid(from: $0, cols: cols, rows: rows, message: track.title) }
        return TileEntry(kind: .playing, track: track, art: art)
    }

    static func load(_ family: WidgetFamily) async -> TileEntry {
        if Store.demo { return sample(family) }
        guard Store.clientID != nil, Store.tokens != nil else {
            return TileEntry(kind: .disconnected, art: vinylArt(family))
        }
        do {
            var found = try await Spotify.nowPlaying()
            if let track = found { Store.lastTrack = track }
            // ► vient d'être touché : Spotify est en train de repartir, on l'affiche déjà en lecture
            if let asked = Store.resumeRequested, Date().timeIntervalSince(asked) < 30,
               var shown = found ?? Store.lastTrack, !shown.isPlaying {
                shown.isPlaying = true
                found = shown
            }
            guard let track = found else {
                return TileEntry(kind: .nothing, art: vinylArt(family))
            }
            var art: AsciiGrid?
            if let url = track.imageURL, let (data, _) = try? await URLSession.shared.data(from: url) {
                let (cols, rows) = gridSize(for: family)
                art = AsciiArt.grid(from: data, cols: cols, rows: rows, message: track.title)
            }
            return TileEntry(kind: .playing, track: track, art: art ?? vinylArt(family))
        } catch SpotifyError.notConnected {
            return TileEntry(kind: .disconnected, art: vinylArt(family))
        } catch {
            return TileEntry(kind: .offline, art: vinylArt(family))
        }
    }

    /// Prochaine mise à jour : dans 60 s, ou juste après la fin du titre s'il finit avant.
    static func nextReload(after entry: TileEntry) -> Date {
        var wait = 60.0
        if let t = entry.track, t.isPlaying, t.durationMs > 0 {
            wait = min(wait, max(5, Double(t.durationMs - t.progressMs) / 1000 + 2))
        }
        return entry.date.addingTimeInterval(wait)
    }
}
