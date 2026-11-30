import AppIntents
import SwiftUI
import WidgetKit

/// Couleur d'accent : teinte dominante de la pochette (paletteFromPixels), sinon le rouge de la plume.
enum Tone {
    static let plume = Color(red: 1, green: 0.23, blue: 0.18)

    static func accent(_ entry: TileEntry) -> Color {
        if let mood = Look.current.moodAccent { return mood }
        guard entry.kind == .playing, let hue = entry.art?.hues?.first else { return plume }
        return Color(hue: hue / 360, saturation: 0.7, brightness: 1)
    }
}

/// Toucher la pochette ou le titre pendant la lecture = « Rafraîchir » (intent, gratuit pour le budget).
struct RefreshArea<Content: View>: View {
    var active: Bool
    @ViewBuilder var content: Content

    var body: some View {
        if active {
            Button(intent: RefreshIntent()) { content }.buttonStyle(.plain)
        } else {
            content
        }
    }
}

/// Titre (couleur d'accent) et sous-titre.
struct TrackInfo: View {
    let entry: TileEntry
    var titleSize: Double
    var lines = 1

    private var title: String {
        switch entry.kind {
        case .playing: entry.track?.title ?? ""
        case .nothing: "EN PAUSE"
        case .disconnected: "NON CONNECTÉ"
        case .offline: "HORS LIGNE"
        }
    }

    private var subtitle: String {
        switch entry.kind {
        case .playing: entry.track?.artist ?? ""
        case .nothing: entry.needsApp ? "Spotify en veille" : "Rien en cours"
        case .disconnected: "Ouvre l'appli Spotify Perso"
        case .offline: "Nouvel essai bientôt"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: titleSize, weight: .bold, design: .monospaced))
                .foregroundStyle(Tone.accent(entry))
                .lineLimit(lines)
                .invalidatableContent()
            Text(subtitle)
                .font(.system(size: titleSize - 2, design: .monospaced))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .invalidatableContent()
        }
    }
}

/// ► / ▌▌ et ►► (ou « ► SPOTIFY » quand seule l'appli peut relancer Spotify).
struct Controls: View {
    let entry: TileEntry
    var size: Double
    var next = true

    var body: some View {
        let accent = Tone.accent(entry)
        HStack(spacing: size * 0.8) {
            if entry.needsApp {
                // Spotify s'est endormi sur l'iPhone : toucher la tuile ouvre l'appli, qui le rouvre
                Text("► SPOTIFY").font(.system(size: size * 0.85, weight: .bold, design: .monospaced))
            } else if entry.kind == .playing || entry.kind == .nothing {
                let playing = entry.track?.isPlaying ?? false
                Button(intent: PlayPauseIntent(playing: playing)) {
                    Text(playing ? "▌▌" : "►").frame(minWidth: size * 1.4)
                }
                .invalidatableContent()
                if next {
                    Button(intent: NextTrackIntent()) { Text("►►") }
                        .invalidatableContent()
                }
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: size, weight: .bold, design: .monospaced))
        .foregroundStyle(accent)
    }
}

/// Barre ASCII [=====>-----] à la date de l'entrée (une entrée de timeline par cran) et temps
/// qui avance tout seul pendant la lecture (Text(timerInterval:), sans rechargement).
struct AsciiProgress: View {
    let track: NowPlaying
    let at: Date
    var width: Int
    var accent: Color
    var size: Double
    var showTime = true

    var body: some View {
        let frac = min(1, max(0, Double(track.position(at: at)) / Double(max(1, track.durationMs))))
        let filled = Int((frac * Double(width)).rounded())
        let head = filled < width ? ">" : ""
        let done = Text(String(repeating: "=", count: filled) + head).foregroundStyle(accent)
        let rest = String(repeating: "-", count: width - filled - head.count)
        HStack(spacing: 4) {
            Text("[\(done)\(rest)]")
            if showTime {
                if track.isPlaying, let range = track.timeline, range.upperBound > Date() {
                    Text(timerInterval: range, countsDown: false)
                        .monospacedDigit()
                        .frame(maxWidth: size * 3.2, alignment: .leading)
                } else {
                    Text(TileView.time(track.progressMs))
                }
            }
        }
        .font(.system(size: size, design: .monospaced))
        .foregroundStyle(.white.opacity(0.6))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}
