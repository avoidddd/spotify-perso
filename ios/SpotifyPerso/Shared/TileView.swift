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

/// La tuile « Lecteur » (widget d'origine ; aussi l'aperçu dans l'appli).
struct TileView: View {
    let entry: TileEntry
    let family: WidgetFamily

    private var accent: Color { Tone.accent(entry) }

    var body: some View {
        Group {
            if family == .systemMedium { medium } else { small }
        }
        .foregroundStyle(.white)
        .widgetURL(entry.needsApp ? Config.resumeURL : nil)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            RefreshArea(active: entry.kind == .playing) { AsciiArtView(grid: entry.art) }
            HStack(alignment: .bottom, spacing: 6) {
                TrackInfo(entry: entry, titleSize: 11)
                Spacer(minLength: 0)
                Controls(entry: entry, size: 13, next: entry.kind == .playing)
            }
        }
    }

    private var medium: some View {
        HStack(spacing: 12) {
            RefreshArea(active: entry.kind == .playing) {
                AsciiArtView(grid: entry.art).aspectRatio(1, contentMode: .fit)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("SPOTIFY PERSO")
                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                    .foregroundStyle(accent.opacity(0.8))
                Spacer(minLength: 0)
                TrackInfo(entry: entry, titleSize: 14, lines: 2)
                if let track = entry.track, entry.kind == .playing, track.durationMs > 0 {
                    AsciiProgress(track: track, at: entry.date, width: 14, accent: accent, size: 9)
                }
                Controls(entry: entry, size: 16, next: entry.kind == .playing)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    static func time(_ ms: Int) -> String {
        let s = max(0, ms) / 1000
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }
}
