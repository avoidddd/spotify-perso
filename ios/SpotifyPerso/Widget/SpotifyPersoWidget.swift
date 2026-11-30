import SwiftUI
import WidgetKit

// ---------- Lecteur (widget d'origine : petit et moyen) ----------

/// Fournit au système les tuiles à afficher et quand redemander.
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> TileEntry {
        TileLoader.sample(context.family)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (TileEntry) -> Void) {
        let family = context.family
        if context.isPreview {
            completion(TileLoader.sample(family))
            return
        }
        Task { completion(await TileLoader.load(family)) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<TileEntry>) -> Void) {
        let family = context.family
        Task {
            let entries = await TileLoader.timeline(family, barSteps: family == .systemMedium ? 5 : 0)
            completion(Timeline(entries: entries, policy: .after(TileLoader.nextReload(after: entries))))
        }
    }
}

struct SpotifyPersoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Config.widgetKind, provider: Provider()) { entry in
            WidgetRoot(entry: entry)
        }
        .configurationDisplayName("Lecteur")
        .description("Le titre en cours, en ASCII.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

private struct WidgetRoot: View {
    @Environment(\.widgetFamily) private var family
    let entry: TileEntry

    var body: some View {
        TileView(entry: entry, family: family)
            .padding(family == .systemMedium ? 14 : 11)
            .seasonBackdrop().containerBackground(.black, for: .widget)
    }
}

// ---------- Pochette et Commandes (petites tuiles, la taille de CarPlay) ----------

/// Même source que le lecteur, avec une taille de pochette fixe et éventuellement une barre ASCII.
struct SmallTileProvider: TimelineProvider {
    var cols: Int
    var rows: Int
    var barSteps = 0
    var label: String

    func placeholder(in context: Context) -> TileEntry { TileLoader.sample(cols: cols, rows: rows) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (TileEntry) -> Void) {
        let (cols, rows) = (cols, rows)
        if context.isPreview {
            completion(TileLoader.sample(cols: cols, rows: rows))
            return
        }
        Task { completion(await TileLoader.load(cols: cols, rows: rows)) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<TileEntry>) -> Void) {
        let (cols, rows, barSteps, label) = (cols, rows, barSteps, label)
        Task {
            let entries = await TileLoader.timeline(cols: cols, rows: rows, barSteps: barSteps, label: label)
            completion(Timeline(entries: entries, policy: .after(TileLoader.nextReload(after: entries))))
        }
    }
}

struct CoverWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SPPochette",
                            provider: SmallTileProvider(cols: TileLoader.coverSize.cols, rows: TileLoader.coverSize.rows,
                                                        barSteps: 4, label: "pochette")) { entry in
            CoverTileView(entry: entry).padding(11).seasonBackdrop().containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Pochette")
        .description("Comme l'écran du PC : pochette, barre de progression, ♥ |◄◄ ▌▌ ►►| et aléa.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

struct ControlsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SPCommandes",
                            provider: SmallTileProvider(cols: TileLoader.controlsSize.cols, rows: TileLoader.controlsSize.rows,
                                                        barSteps: 5, label: "commandes")) { entry in
            ControlsTileView(entry: entry).padding(11).seasonBackdrop().containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Commandes")
        .description("Lecture, suivant, précédent, aléatoire, boucle, ♥ et radio.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

// ---------- Bibliothèque ----------

struct LibraryProvider: TimelineProvider {
    func placeholder(in context: Context) -> LibraryEntry {
        LibraryEntry(rows: LibraryEntry.demoItems.enumerated().map { .init(index: $0, item: $1) }, page: 0, pages: 3)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (LibraryEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        Task { completion(await LibraryEntry.load()) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<LibraryEntry>) -> Void) {
        Task {
            let entry = await Journal.time("getTimeline bibliothèque") { await LibraryEntry.load() }
            // la liste change rarement : une fois par heure suffit (▲▼ et l'appli rechargent tout de suite)
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(3600))))
        }
    }
}

struct LibraryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SPBibliotheque", provider: LibraryProvider()) { entry in
            LibraryTileView(entry: entry).padding(11).seasonBackdrop().containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Bibliothèque")
        .description("Titres likés, récemment écoutés et playlists : touche pour lancer.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

@main
struct SpotifyPersoWidgetBundle: WidgetBundle {
    var body: some Widget {
        SpotifyPersoWidget()
        CoverWidget()
        ControlsWidget()
        LibraryWidget()
        CarActivityWidget()
    }
}
