import SwiftUI
import WidgetKit
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Largeur d'un caractère et hauteur d'une ligne de la police monospace grasse, en fraction de sa taille.
private enum Mono {
    static let metrics: (advance: Double, line: Double) = {
        #if canImport(UIKit)
        let font = UIFont.monospacedSystemFont(ofSize: 100, weight: .bold)
        let line = font.lineHeight
        #else
        let font = NSFont.monospacedSystemFont(ofSize: 100, weight: .bold)
        let line = font.ascender - font.descender + font.leading
        #endif
        let advance = ("M" as NSString).size(withAttributes: [.font: font]).width
        return (advance / 100, line / 100)
    }()
}

/// La pochette en caractères colorés, à la plus grande taille qui rentre.
struct AsciiArtView: View {
    let grid: AsciiGrid?

    var body: some View {
        GeometryReader { geo in
            if let grid {
                let size = min(geo.size.width / (Double(grid.cols) * Mono.metrics.advance),
                               geo.size.height / (Double(grid.rows) * Mono.metrics.line))
                VStack(spacing: 0) {
                    ForEach(0..<grid.rows, id: \.self) { row in
                        Text(Self.line(grid.line(row)))
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .font(.system(size: max(1, size), weight: .bold, design: .monospaced))
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
    }

    private static func line(_ cells: ArraySlice<AsciiCell>) -> AttributedString {
        var out = AttributedString()
        for cell in cells {
            var piece = AttributedString(cell.char)
            piece.foregroundColor = Color(red: Double(cell.r) / 255, green: Double(cell.g) / 255, blue: Double(cell.b) / 255)
            out += piece
        }
        return out
    }
}

/// La tuile Spotify Perso (utilisée par le widget et par l'aperçu dans l'appli).
struct TileView: View {
    let entry: TileEntry
    let family: WidgetFamily

    private var accent: Color {
        guard let hue = entry.art?.hues?.first, entry.kind == .playing else { return Color(red: 1, green: 0.23, blue: 0.18) }
        return Color(hue: hue / 360, saturation: 0.7, brightness: 1)
    }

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
        case .nothing: "Spotify en veille"
        case .disconnected: "Ouvre l'appli Spotify Perso"
        case .offline: "Nouvel essai dans 1 min"
        }
    }

    private var playing: Bool { entry.track?.isPlaying ?? false }

    var body: some View {
        Group {
            if family == .systemMedium { medium } else { small }
        }
        .foregroundStyle(.white)
        .widgetURL(entry.kind == .nothing || (entry.kind == .playing && !playing) ? Config.resumeURL : nil)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            AsciiArtView(grid: entry.art)
            HStack(alignment: .bottom, spacing: 6) {
                info(titleSize: 11)
                Spacer(minLength: 0)
                if entry.kind == .playing { controls(size: 13) }
                if entry.kind == .nothing { openSpotify(size: 11) }
            }
        }
    }

    private var medium: some View {
        HStack(spacing: 12) {
            AsciiArtView(grid: entry.art)
                .aspectRatio(1, contentMode: .fit)
            VStack(alignment: .leading, spacing: 6) {
                Text("SPOTIFY PERSO")
                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                    .foregroundStyle(accent.opacity(0.8))
                Spacer(minLength: 0)
                info(titleSize: 14, lines: 2)
                if let t = entry.track, entry.kind == .playing, t.durationMs > 0 {
                    progress(t)
                }
                if entry.kind == .playing { controls(size: 16) }
                if entry.kind == .nothing { openSpotify(size: 14) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func info(titleSize: Double, lines: Int = 1) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: titleSize, weight: .bold, design: .monospaced))
                .foregroundStyle(accent)
                .lineLimit(lines)
            Text(subtitle)
                .font(.system(size: titleSize - 2, design: .monospaced))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
        }
    }

    /// Barre ASCII [=====>-----] et temps (au moment du dernier rafraîchissement).
    private func progress(_ t: NowPlaying) -> some View {
        let inner = 14, frac = min(1, max(0, Double(t.progressMs) / Double(t.durationMs)))
        let filled = Int((frac * Double(inner)).rounded())
        let head = filled < inner ? ">" : ""
        let rest = String(repeating: "-", count: inner - filled - head.count)
        let done = Text(String(repeating: "=", count: filled) + head).foregroundStyle(accent)
        return Text("[\(done)\(rest)] \(Self.time(t.progressMs))/\(Self.time(t.durationMs))")
            .font(.system(size: 9, design: .monospaced))
            .foregroundStyle(.white.opacity(0.6))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private func controls(size: Double) -> some View {
        HStack(spacing: size * 0.8) {
            if playing {
                Button(intent: PlayPauseIntent(playing: true)) {
                    Text("▌▌").frame(minWidth: size * 1.4)
                }
            } else {
                // En pause, Spotify se coupe vite sur l'iPhone : ► passe par l'appli (voir Resume),
                // qui relance la musique, quitte à rouvrir Spotify. Le toucher = toucher la tuile.
                Text("►").frame(minWidth: size * 1.4)
            }
            Button(intent: NextTrackIntent()) {
                Text("►►")
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: size, weight: .bold, design: .monospaced))
        .foregroundStyle(accent)
    }

    /// Spotify en veille : personne ne peut le relancer à distance, alors on ouvre l'appli Spotify.
    /// (Un widget ne peut pas ouvrir une autre appli : toucher la tuile ouvre Spotify Perso, qui ouvre Spotify.)
    private func openSpotify(size: Double) -> some View {
        Text("► SPOTIFY")
        .font(.system(size: size, weight: .bold, design: .monospaced))
        .foregroundStyle(accent)
    }

    static func time(_ ms: Int) -> String {
        let s = max(0, ms) / 1000
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }
}
