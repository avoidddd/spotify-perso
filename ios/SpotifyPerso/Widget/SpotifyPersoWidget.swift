import SwiftUI
import WidgetKit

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
            let entry = await TileLoader.load(family)
            completion(Timeline(entries: [entry], policy: .after(TileLoader.nextReload(after: entry))))
        }
    }
}

struct SpotifyPersoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Config.widgetKind, provider: Provider()) { entry in
            WidgetRoot(entry: entry)
        }
        .configurationDisplayName("Spotify Perso")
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
            .containerBackground(.black, for: .widget)
    }
}

@main
struct SpotifyPersoWidgetBundle: WidgetBundle {
    var body: some Widget {
        SpotifyPersoWidget()
    }
}
