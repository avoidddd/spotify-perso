import ActivityKit
import Foundation

/// « Mode voiture » (étape 3) : une Live Activity au style ASCII, mise à jour en direct par l'appli
/// restée éveillée. Elle s'affiche sur l'écran verrouillé, dans la Dynamic Island et dans CarPlay.
struct CarActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        var isPlaying: Bool
        /// Début et fin du titre (le temps avance tout seul, sans mise à jour)
        var start: Date
        var end: Date
        /// Mini-pochette ASCII : quelques lignes de caractères (taille limitée à 4 Ko)
        var art: [String]
        /// Teinte de la pochette (0..360), nil = rouge de la plume
        var hue: Double?
    }
}

extension CarActivityAttributes.ContentState {
    /// État de la Live Activity à partir du titre en cours et de sa pochette ASCII.
    init(track: NowPlaying, grid: AsciiGrid?) {
        let range = track.timeline ?? Date()...Date()
        let art = grid.map { g in (0..<g.rows).map { row in g.line(row).map(\.char).joined() } } ?? []
        self.init(title: track.title, artist: track.artist, isPlaying: track.isPlaying,
                  start: range.lowerBound, end: range.upperBound, art: art, hue: grid?.hues?.first)
    }
}
