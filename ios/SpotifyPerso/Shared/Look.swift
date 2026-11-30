import SwiftUI

/// Réglages d'apparence (étape 2), choisis dans l'appli et appliqués à toutes les tuiles :
/// style (pochette ou vinyle), ambiance (couleurs de style.css) et thème de saison (saisons.js).
struct Look: Codable, Hashable, Sendable {
    enum Style: String, Codable, CaseIterable, Sendable { case pochette, vinyle }
    enum Mood: String, Codable, CaseIterable, Sendable { case pochette, chill, focus, nuit }

    var style = Style.pochette
    var mood = Mood.pochette
    /// « auto » (selon la date), « aucun », ou le nom d'un thème de Season.themes
    var season = "auto"

    static var current: Look {
        get { Store.defaults.data(forKey: "look").flatMap { try? JSONDecoder().decode(Look.self, from: $0) } ?? Look() }
        set { Store.defaults.set(try? JSONEncoder().encode(newValue), forKey: "look") }
    }

    /// Thème de saison à afficher aujourd'hui (nil = aucun).
    var seasonTheme: Season.Theme? {
        let name = season == "auto" ? Season.name(for: Date()) : season
        return Season.themes[name]
    }

    /// Couleur d'accent de l'ambiance (comme --accent dans style.css) ; nil = celle de la pochette.
    var moodAccent: Color? {
        switch mood {
        case .pochette: nil
        case .chill: Color(hex: 0x8be3d0)
        case .focus: Color(hex: 0xe6e6e6)
        case .nuit: Color(hex: 0xff9966)
        }
    }

    /// Couleur d'une case ASCII selon l'ambiance (comme les filtres de style.css, appliqués aux caractères).
    func tint(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Color {
        var (r, g, b) = (Double(r) / 255, Double(g) / 255, Double(b) / 255)
        let gray = 0.2126 * r + 0.7152 * g + 0.0722 * b
        switch mood {
        case .pochette:
            break
        case .chill: // désaturé (0,6) et un peu sépia, vers le vert d'eau
            (r, g, b) = (gray + (r - gray) * 0.6, gray + (g - gray) * 0.6, gray + (b - gray) * 0.6)
            (r, g, b) = (r * 0.85 + 0.545 * gray * 0.15, g * 0.85 + 0.89 * gray * 0.15, b * 0.85 + 0.816 * gray * 0.15)
        case .focus: // noir et blanc
            (r, g, b) = (gray, gray, gray)
        case .nuit: // sépia chaud, un peu assombri
            let sepia = (min(1, gray * 1.07 + 0.1), gray * 0.82 + 0.03, gray * 0.6)
            (r, g, b) = ((r * 0.2 + sepia.0 * 0.8) * 0.85, (g * 0.2 + sepia.1 * 0.8) * 0.85, (b * 0.2 + sepia.2 * 0.8) * 0.85)
        }
        return Color(red: r, green: g, blue: b)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// Thèmes de saison et d'événement (port de saisons.js), dessinés sans animation.
enum Season {
    struct Theme: Sendable {
        var label: String
        var glyphs: [String]
        var colors: [UInt32]
    }

    static let themes: [String: Theme] = [
        "nouvel-an": Theme(label: "nouvel an", glyphs: ["*", "+", "x", ".", "o"], colors: [0xffd700, 0xff4d6d, 0x4dd2ff, 0xb388ff, 0x7dff9a]),
        "noel": Theme(label: "noël", glyphs: ["*", "+", ".", "x"], colors: [0xffffff, 0xe8f4ff]),
        "hiver": Theme(label: "hiver", glyphs: ["*", "+", ".", "x"], colors: [0xffffff, 0xdff1ff]),
        "saint-valentin": Theme(label: "saint-valentin", glyphs: ["<3", "♥"], colors: [0xff4d8d, 0xff8fb8, 0xff2a5f]),
        "printemps": Theme(label: "printemps", glyphs: ["@", "*", "o", "."], colors: [0xffc1dc, 0xffe0ef]),
        "fete-musique": Theme(label: "fête de la musique", glyphs: ["♪", "♫", "♪", "#"], colors: [0xb388ff, 0xff7ab6, 0x7ad7ff, 0xffd36b]),
        "ete": Theme(label: "été (lucioles)", glyphs: [".", "*", "o"], colors: [0xfff27a, 0xffd36b]),
        "automne": Theme(label: "automne", glyphs: ["%", "&", "@", "*"], colors: [0xff9a3c, 0xd9622b, 0xffc15e]),
        "halloween": Theme(label: "halloween", glyphs: ["^v^", "/^v^\\"], colors: [0xff8c1a]),
    ]

    /// Ordre d'affichage dans l'appli
    static let order = ["nouvel-an", "noel", "hiver", "saint-valentin", "printemps", "fete-musique", "ete", "automne", "halloween"]

    /// Thème du jour : les événements passent avant les saisons (seasonFor dans saisons.js).
    static func name(for date: Date) -> String {
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        let month = c.month ?? 1, monthDay = month * 100 + (c.day ?? 1)
        if monthDay >= 1231 || monthDay <= 102 { return "nouvel-an" }
        if month == 12 { return "noel" }
        if monthDay >= 210 && monthDay <= 214 { return "saint-valentin" }
        if monthDay >= 1025 && monthDay <= 1031 { return "halloween" }
        if monthDay == 621 { return "fete-musique" }
        if month <= 2 { return "hiver" }
        if month <= 5 { return "printemps" }
        if month <= 8 { return "ete" }
        return "automne"
    }
}

/// Glyphes de saison semés en fond d'une tuile (positions fixes, tirées d'une graine).
struct SeasonLayer: View {
    let theme: Season.Theme
    var count = 10

    private struct Glyph: Hashable { var x, y, size: Double; var text: String; var color: UInt32 }

    /// Positions calculées une fois (graine fixe : les glyphes ne bougent pas d'un affichage à l'autre)
    private func glyphs(in size: CGSize) -> [Glyph] {
        var rng = Seeded(seed: UInt64(theme.label.unicodeScalars.reduce(7) { $0 &* 31 &+ UInt64($1.value) }))
        return (0..<count).map { _ in
            Glyph(x: rng.next() * size.width, y: rng.next() * size.height, size: 7 + rng.next() * 6,
                  text: theme.glyphs[Int(rng.next() * Double(theme.glyphs.count)) % theme.glyphs.count],
                  color: theme.colors[Int(rng.next() * Double(theme.colors.count)) % theme.colors.count])
        }
    }

    var body: some View {
        GeometryReader { geo in
            ForEach(Array(glyphs(in: geo.size).enumerated()), id: \.offset) { _, g in
                Text(g.text)
                    .font(.system(size: g.size, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(hex: g.color).opacity(0.22))
                    .position(x: g.x, y: g.y)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Fond des tuiles : noir + glyphes de saison.
struct SeasonBackdrop: ViewModifier {
    func body(content: Content) -> some View {
        ZStack {
            if let theme = Look.current.seasonTheme { SeasonLayer(theme: theme) }
            content
        }
    }
}

extension View {
    func seasonBackdrop() -> some View { modifier(SeasonBackdrop()) }
}

/// Petit générateur pseudo-aléatoire à graine (les glyphes ne bougent pas d'un affichage à l'autre).
struct Seeded {
    var state: UInt64
    init(seed: UInt64) { state = seed | 1 }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}
