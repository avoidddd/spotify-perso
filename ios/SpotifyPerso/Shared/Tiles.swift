import AppIntents
import SwiftUI
import WidgetKit

private func mono(_ size: Double, _ weight: Font.Weight = .regular) -> Font {
    .system(size: size, weight: weight, design: .monospaced)
}

/// Tuile « Pochette » : grande pochette ASCII, titre en gros, // artiste.
struct CoverTileView: View {
    let entry: TileEntry

    private var title: String {
        entry.kind == .playing ? entry.track?.title ?? "" : (entry.kind == .nothing ? "EN PAUSE" : "SPOTIFY PERSO")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            RefreshArea(active: entry.kind == .playing) { AsciiArtView(grid: entry.art) }
            Text(title)
                .font(mono(14, .heavy))
                .foregroundStyle(Tone.accent(entry))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .invalidatableContent()
            Text("// " + (entry.track?.artist ?? (entry.needsApp ? "touche pour relancer" : "rien en cours")))
                .font(mono(10))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .invalidatableContent()
        }
        .foregroundStyle(.white)
        .widgetURL(entry.needsApp ? Config.resumeURL : nil)
    }
}

/// Tuile « Commandes » : barre ASCII, |◄◄ ► ►►|, [aléa] [boucle], ♥ et radio.
struct ControlsTileView: View {
    let entry: TileEntry

    private var accent: Color { Tone.accent(entry) }
    private var track: NowPlaying? { entry.track }
    private var active: Bool { entry.kind == .playing && !entry.needsApp }

    /// [mot] allumé (couleur d'accent) ou éteint (gris)
    private func pill(_ text: String, on: Bool) -> some View {
        Text("[\(text)]").foregroundStyle(on ? accent : .white.opacity(0.45))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            RefreshArea(active: entry.kind == .playing) { TrackInfo(entry: entry, titleSize: 11) }
            if let track, active, track.durationMs > 0 {
                AsciiProgress(track: track, at: entry.date, width: 9, accent: accent, size: 10)
            }
            if active, let track {
                HStack(spacing: 0) {
                    Button(intent: PreviousTrackIntent()) { Text("|◄◄") }
                    Spacer(minLength: 4)
                    Button(intent: PlayPauseIntent(playing: track.isPlaying)) { Text(track.isPlaying ? "▌▌" : " ► ") }
                    Spacer(minLength: 4)
                    Button(intent: NextTrackIntent()) { Text("►►|") }
                }
                .font(mono(17, .bold))
                .foregroundStyle(accent)
                .invalidatableContent()
                HStack(spacing: 6) {
                    Button(intent: ShuffleIntent()) { pill("aléa", on: track.shuffle ?? false) }
                    Button(intent: RepeatIntent()) {
                        pill((track.repeatMode ?? 0) == 2 ? "boucle 1" : "boucle", on: (track.repeatMode ?? 0) > 0)
                    }
                }
                .font(mono(10))
                .invalidatableContent()
                HStack(spacing: 10) {
                    Button(intent: LikeIntent()) {
                        Text(track.liked == true ? "♥" : "♡").font(mono(15, .bold))
                            .foregroundStyle(track.liked == true ? accent : .white.opacity(0.6))
                    }
                    Button(intent: RadioIntent()) { pill("radio", on: false).font(mono(10)) }
                }
                .invalidatableContent()
            } else {
                Spacer(minLength: 0)
                Controls(entry: entry, size: 17, next: false)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(entry.needsApp ? Config.resumeURL : nil)
    }
}

/// Tuile « Bibliothèque » : 4 entrées par page avec mini-pochette ASCII, ▲▼ pour changer de page.
struct LibraryTileView: View {
    let entry: LibraryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("BIBLIOTHÈQUE").font(mono(9, .heavy)).foregroundStyle(Look.current.moodAccent ?? Tone.plume)
                Spacer(minLength: 0)
                Text("\(entry.page + 1)/\(entry.pages)").font(mono(9)).foregroundStyle(.white.opacity(0.5))
                Button(intent: LibraryPageIntent(delta: -1)) { Text("▲") }
                Button(intent: LibraryPageIntent(delta: 1)) { Text("▼") }
            }
            .font(mono(13, .bold))
            .foregroundStyle(Look.current.moodAccent ?? Tone.plume)
            if !entry.connected {
                Text("Ouvre l'appli Spotify Perso").font(mono(10)).foregroundStyle(.white.opacity(0.6))
            }
            ForEach(entry.rows, id: \.index) { row in
                Button(intent: PlayLibraryIntent(index: row.index)) {
                    HStack(spacing: 6) {
                        Group {
                            if let art = row.art {
                                AsciiArtView(grid: art)
                            } else {
                                Text(row.item.kind == .liked ? "♥" : row.item.kind == .recent ? "↺" : "♪")
                                    .font(mono(14, .bold)).foregroundStyle(Look.current.moodAccent ?? Tone.plume)
                            }
                        }
                        .frame(width: 26, height: 20)
                        Text(row.item.name).font(mono(11)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(maxHeight: .infinity)
                }
                .invalidatableContent()
            }
            Spacer(minLength: 0)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }
}
