import Foundation
import os

struct Artist: Codable, Hashable, Sendable {
    var id: String?
    var name: String
}

/// Le titre en cours et l'état du lecteur (GET /me/player).
struct NowPlaying: Codable, Hashable, Sendable {
    var title: String
    var artist: String
    var imageURL: URL?
    var isPlaying: Bool
    var progressMs: Int
    var durationMs: Int
    var uri: String?
    var artists: [Artist]?
    var shuffle: Bool?
    /// 0 = pas de boucle, 1 = toute la liste, 2 = ce titre (comme REPEAT dans app.js)
    var repeatMode: Int?
    var liked: Bool?
    /// Moment où progressMs a été mesuré
    var at: Date?

    /// Position estimée à une date donnée (le titre avance tout seul pendant la lecture).
    func position(at date: Date) -> Int {
        guard isPlaying, let at else { return progressMs }
        return min(durationMs, progressMs + Int(date.timeIntervalSince(at) * 1000))
    }

    /// Début et fin du titre en heures réelles (pour Text(timerInterval:), qui avance sans rechargement).
    var timeline: ClosedRange<Date>? {
        guard let at, durationMs > 0 else { return nil }
        let start = at.addingTimeInterval(-Double(progressMs) / 1000)
        return start...start.addingTimeInterval(Double(durationMs) / 1000)
    }
}

/// État préparé, partagé entre l'appli, le widget et ses boutons (App Group).
/// Le widget le lit sans appeler Spotify tant qu'il est « sûr » (juste après un appui).
struct PlayerSnapshot: Codable, Sendable {
    /// nil = rien en cours (Spotify en veille)
    var track: NowPlaying?
    var saved = Date()
    /// Jusqu'à quand on affiche cet état sans redemander à Spotify
    var trustUntil: Date?
    /// ► n'a pas pu relancer Spotify à distance : il faut passer par l'appli
    var needsApp = false
    /// Titre suivant dans la file de Spotify : affiché tout de suite quand on touche ►►
    var upNext: NowPlaying?

    var trusted: Bool { (trustUntil ?? .distantPast) > Date() }
}

/// Journal des durées (mesures V2) : console + fichier dans l'App Group, lisible depuis le Mac.
enum Journal {
    private static let logger = Logger(subsystem: "com.avoidddd.spotifyperso", category: "mesures")

    static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Config.appGroup)?
            .appendingPathComponent("Library/Caches/journal.txt")
    }

    static func note(_ text: String) {
        logger.log("\(text, privacy: .public)")
        guard let url = fileURL else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        let line = "\(formatter.string(from: Date())) \(text)\n"
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            if let size = try? handle.seekToEnd(), size > 300_000 { // garde le journal petit
                try? handle.truncate(atOffset: 0)
            }
            try? handle.write(contentsOf: Data(line.utf8))
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }

    /// Exécute `work` et note sa durée en millisecondes.
    static func time<T>(_ label: String, _ work: () async throws -> T) async rethrows -> T {
        let start = Date()
        defer { note("\(label) \(Int(Date().timeIntervalSince(start) * 1000)) ms") }
        return try await work()
    }
}
