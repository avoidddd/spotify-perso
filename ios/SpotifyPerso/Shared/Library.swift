import Foundation
import WidgetKit

/// Tuile « Bibliothèque » : Titres likés, Récemment écoutés, puis les playlists (comme loadLibrary dans app.js).
enum Library {
    static let perPage = 4

    /// Liste en cache ; redemandée à Spotify si elle a plus d'une heure (ou si `force`).
    static func items(force: Bool = false) async -> [LibraryItem] {
        let fixed = [LibraryItem(kind: .liked, name: "Titres likés"), LibraryItem(kind: .recent, name: "Récemment écoutés")]
        let fresh = (Store.librarySaved ?? .distantPast) > Date().addingTimeInterval(-3600)
        if !force, fresh, !Store.library.isEmpty { return Store.library }
        guard let playlists = try? await Journal.time("GET /me/playlists", { try await Spotify.playlists() }) else {
            return Store.library.isEmpty ? fixed : Store.library
        }
        Store.library = fixed + playlists
        Store.librarySaved = Date()
        return Store.library
    }

    static func pages(_ count: Int) -> Int { max(1, (count + perPage - 1) / perPage) }

    /// Lance une entrée : likés et récents par leurs titres, une playlist par son adresse.
    static func play(_ item: LibraryItem) async {
        switch item.kind {
        case .playlist:
            await Player.play(context: item.uri)
        case .liked, .recent:
            guard let uris = try? await Spotify.tracks(of: item.kind), !uris.isEmpty else { Player.distrust(); return }
            await Player.play(uris: uris)
        }
    }
}

/// Une page de la tuile Bibliothèque.
struct LibraryEntry: TimelineEntry, Sendable {
    struct Row: Sendable {
        var index: Int
        var item: LibraryItem
        var art: AsciiGrid?
    }

    var date = Date()
    var rows: [Row]
    var page: Int
    var pages: Int
    var connected = true

    static func load() async -> LibraryEntry {
        guard Store.tokens != nil || Store.demo else { return LibraryEntry(rows: [], page: 0, pages: 1, connected: false) }
        let items = Store.demo ? demoItems : await Library.items()
        let pages = Library.pages(items.count)
        let page = min(max(0, Store.libraryPage), pages - 1)
        var rows: [Row] = []
        for (offset, item) in items.dropFirst(page * Library.perPage).prefix(Library.perPage).enumerated() {
            var art: AsciiGrid?
            if let url = item.imageURL { art = await ArtCache.grid(for: url, cols: 6, rows: 3, message: "") }
            if Store.demo, item.kind == .playlist { art = AsciiArt.demoCover().map { AsciiArt.grid(from: $0, cols: 6, rows: 3) } }
            rows.append(Row(index: page * Library.perPage + offset, item: item, art: art))
        }
        return LibraryEntry(rows: rows, page: page, pages: pages)
    }

    static let demoItems = [
        LibraryItem(kind: .liked, name: "Titres likés"), LibraryItem(kind: .recent, name: "Récemment écoutés"),
        LibraryItem(kind: .playlist, name: "Route de nuit"), LibraryItem(kind: .playlist, name: "Chill"),
    ]
}
