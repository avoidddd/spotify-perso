import CoreGraphics
import Foundation
import ImageIO

/// Une case : un caractère et sa couleur finale (déjà assombrie, sur fond noir).
struct AsciiCell: Codable, Hashable, Sendable {
    var char: String
    var r: UInt8
    var g: UInt8
    var b: UInt8
}

/// Une image convertie en caractères, ligne par ligne.
struct AsciiGrid: Codable, Hashable, Sendable {
    var cols: Int
    var rows: Int
    var cells: [AsciiCell]
    /// Les 3 teintes principales (0..360), nil si l'image est sans couleur.
    var hues: [Double]?

    func line(_ row: Int) -> ArraySlice<AsciiCell> { cells[row * cols ..< (row + 1) * cols] }
}

/// Port de lib.js (RAMP, charFor, levels, paletteFromPixels) et ascii.js (sample, paint).
enum AsciiArt {
    static let ramp = Array(" .:;=+*xo%#&@") // du plus sombre au plus clair, comme l'intro
    static let cellRatio = 2.0 // une case de texte est environ 2 fois plus haute que large

    /// Caractère d'une case selon sa luminosité 0..1. Les cases les plus claires prennent
    /// les lettres d'un message (le titre en cours), lues de gauche à droite.
    static func charFor(_ lum: Double, message: [Character] = [], index: Int = 0) -> Character {
        if !message.isEmpty && lum > 0.82 { return message[index % message.count] }
        let i = Int((lum * Double(ramp.count)).rounded(.down))
        return ramp[min(ramp.count - 1, max(0, i))]
    }

    /// Contraste auto : 4 % les plus sombres -> 0, 4 % les plus claires -> 1.
    static func levels(_ lums: [Double]) -> [Double] {
        guard !lums.isEmpty else { return [] }
        let sorted = lums.sorted()
        let lo = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.04))]
        let hi = sorted[max(0, min(sorted.count - 1, Int((Double(sorted.count) * 0.96).rounded(.up)) - 1))]
        let span = max(hi - lo, 0.2) // image presque unie : on n'exagère pas le bruit
        return lums.map { min(1, max(0, ($0 - lo) / span)) }
    }

    /// Image -> pixels RGBA (width × height), recadrée au centre pour remplir (comme object-fit: cover).
    static func pixels(of image: CGImage, width: Int, height: Int, aspect: Double) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let iw = Double(image.width), ih = Double(image.height)
        var sw = iw, sh = ih
        if iw / ih > aspect { sw = ih * aspect } else { sh = iw / aspect }
        let crop = CGRect(x: (iw - sw) / 2, y: (ih - sh) / 2, width: sw, height: sh).integral
        let source = image.cropping(to: crop) ?? image
        data.withUnsafeMutableBytes { buffer in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return }
            ctx.interpolationQuality = .high
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return data
    }

    /// Image -> grille de caractères colorés.
    static func grid(from image: CGImage, cols: Int, rows: Int, message: String = "") -> AsciiGrid {
        let px = pixels(of: image, width: cols, height: rows, aspect: Double(cols) / (Double(rows) * cellRatio))
        let count = cols * rows
        var lums = [Double]()
        lums.reserveCapacity(count)
        for k in 0..<count {
            lums.append((0.2126 * Double(px[k * 4]) + 0.7152 * Double(px[k * 4 + 1]) + 0.0722 * Double(px[k * 4 + 2])) / 255)
        }
        let msg = Array(message)
        let cells = levels(lums).enumerated().map { k, lum -> AsciiCell in
            let c = lum < 0.06 ? " " : charFor(lum, message: msg, index: k)
            if c == " " { return AsciiCell(char: " ", r: 0, g: 0, b: 0) }
            // une pointe de blanc fait briller, et les cases sombres sont plus transparentes (comme paint)
            let lift = 0.25 * lum, alpha = 0.35 + 0.65 * lum
            func channel(_ v: UInt8) -> UInt8 {
                let lifted = Double(v) + (255 - Double(v)) * lift
                return UInt8(max(0, min(255, lifted * alpha)))
            }
            return AsciiCell(char: String(c), r: channel(px[k * 4]), g: channel(px[k * 4 + 1]), b: channel(px[k * 4 + 2]))
        }
        return AsciiGrid(cols: cols, rows: rows, cells: cells, hues: palette(pixels(of: image, width: 48, height: 48, aspect: 1)))
    }

    static func grid(from data: Data, cols: Int, rows: Int, message: String = "", variant: String = "") -> AsciiGrid? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceThumbnailMaxPixelSize: 320] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        if variant == "vinyle", let disc = vinyl(label: image) {
            // style vinyle : la pochette devient l'étiquette ; les couleurs (palette) restent celles de la pochette
            // sans les lettres du titre : à cette taille elles cacheraient la forme du disque
            var out = grid(from: disc, cols: cols, rows: rows)
            out.hues = palette(pixels(of: image, width: 48, height: 48, aspect: 1))
            return out
        }
        return grid(from: image, cols: cols, rows: rows, message: message)
    }

    // ---------- Palette (paletteFromPixels) ----------

    private static func hueDistance(_ a: Double, _ b: Double) -> Double {
        abs((a - b + 540).truncatingRemainder(dividingBy: 360) - 180)
    }

    /// Les 3 teintes principales d'une image, de la plus présente à la moins présente.
    /// Pixels vifs prioritaires ; gris/noir/blanc ignorés. nil si l'image est sans couleur.
    static func palette(_ data: [UInt8]) -> [Double]? {
        var bins = [Double](repeating: 0, count: 36) // 36 tranches de 10°
        for i in stride(from: 0, to: data.count, by: 4) {
            let r = Double(data[i]) / 255, g = Double(data[i + 1]) / 255, b = Double(data[i + 2]) / 255
            let mx = max(r, g, b), chroma = mx - min(r, g, b)
            if chroma < 0.08 { continue }
            let sector = mx == r ? (g - b) / chroma : mx == g ? (b - r) / chroma + 2 : (r - g) / chroma + 4
            var hue = (sector * 60).truncatingRemainder(dividingBy: 360)
            if hue < 0 { hue += 360 }
            bins[min(35, Int(hue / 10))] += chroma * mx
        }
        guard let top = bins.max(), top > 0 else { return nil }
        var hues = [Double]()
        let ranked = bins.enumerated().sorted { $0.element != $1.element ? $0.element > $1.element : $0.offset < $1.offset }
        for (i, weight) in ranked {
            if weight < top * 0.05 || hues.count == 3 { break }
            let hue = Double(i * 10 + 5)
            if hues.allSatisfy({ hueDistance($0, hue) >= 40 }) { hues.append(hue) }
        }
        while hues.count < 3 { hues.append((hues[0] + 40 * Double(hues.count)).truncatingRemainder(dividingBy: 360)) }
        return hues
    }

    // ---------- Images dessinées (pas de pochette) ----------

    private static func drawing(size: Int, _ draw: (CGContext, Double) -> Void) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        draw(ctx, Double(size))
        return ctx.makeImage()
    }

    private static func rgb(_ hex: UInt32) -> CGColor {
        CGColor(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
    }

    private static func disc(_ ctx: CGContext, _ m: Double, _ r: Double, _ color: UInt32) {
        ctx.setFillColor(rgb(color))
        ctx.fillEllipse(in: CGRect(x: m - r, y: m - r, width: 2 * r, height: 2 * r))
    }

    /// Le vinyle d'attente du site (étiquette rouge comme la plume du chevalier).
    static func vinyl(size: Int = 160) -> CGImage? {
        drawing(size: size) { ctx, s in
            let m = s / 2
            ctx.setFillColor(rgb(0x000000))
            ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
            var r = m * 0.96, k = 0
            while r > m * 0.36 {
                disc(ctx, m, r, k % 2 == 0 ? 0x2b2e36 : 0x3a3e49)
                r -= s / 90
                k += 1
            }
            // reflets de lampe sur les sillons
            ctx.saveGState()
            ctx.addEllipse(in: CGRect(x: m - m * 0.96, y: m - m * 0.96, width: s * 0.96, height: s * 0.96))
            ctx.clip()
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.35))
            for start in [0.5, 3.6] {
                ctx.move(to: CGPoint(x: m, y: m))
                ctx.addArc(center: CGPoint(x: m, y: m), radius: m, startAngle: start, endAngle: start + 0.45, clockwise: false)
                ctx.closePath()
                ctx.fillPath()
            }
            ctx.restoreGState()
            disc(ctx, m, m * 0.34, 0xff3b2f)
            disc(ctx, m, m * 0.2, 0xff8a6a)
            disc(ctx, m, m * 0.05, 0x000000)
        }
    }

    /// Vinyle avec la pochette en étiquette ronde (vinylImage(size, label) dans ascii.js). Sillons plus clairs :
    /// en ASCII le contraste est calé sur le plus clair de l'image, des sillons sombres seraient invisibles.
    static func vinyl(label: CGImage, size: Int = 240) -> CGImage? {
        drawing(size: size) { ctx, s in
            let m = s / 2
            ctx.setFillColor(rgb(0x000000))
            ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
            var r = m * 0.96, k = 0
            while r > m * 0.36 {
                disc(ctx, m, r, k % 2 == 0 ? 0x5b6170 : 0x7d8496)
                r -= s / 90
                k += 1
            }
            let lr = m * 0.4, side = Double(min(label.width, label.height))
            let square = label.cropping(to: CGRect(x: (Double(label.width) - side) / 2, y: (Double(label.height) - side) / 2,
                                                   width: side, height: side)) ?? label
            ctx.saveGState()
            ctx.addEllipse(in: CGRect(x: m - lr, y: m - lr, width: 2 * lr, height: 2 * lr))
            ctx.clip()
            ctx.draw(square, in: CGRect(x: m - lr, y: m - lr, width: 2 * lr, height: 2 * lr))
            ctx.restoreGState()
            disc(ctx, m, m * 0.05, 0x000000)
        }
    }

    /// Fausse pochette (coucher de soleil) pour le mode démo et l'aperçu du widget.
    static func demoCover(size: Int = 240) -> CGImage? {
        drawing(size: size) { ctx, s in
            let colors = [rgb(0x2a0a4a), rgb(0xc2185b), rgb(0xff9800)] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 0.55, 1]) {
                ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: s), end: CGPoint(x: 0, y: s * 0.3), options: [.drawsAfterEndLocation])
            }
            disc(ctx, s / 2, s * 0.22, 0xffe082) // soleil (le repère CoreGraphics a y vers le haut)
            ctx.setFillColor(rgb(0x5a2a6e)) // collines (assez claires pour donner des caractères)
            ctx.move(to: CGPoint(x: 0, y: 0))
            ctx.addLine(to: CGPoint(x: 0, y: s * 0.38))
            ctx.addLine(to: CGPoint(x: s * 0.3, y: s * 0.5))
            ctx.addLine(to: CGPoint(x: s * 0.55, y: s * 0.36))
            ctx.addLine(to: CGPoint(x: s * 0.8, y: s * 0.46))
            ctx.addLine(to: CGPoint(x: s, y: s * 0.34))
            ctx.addLine(to: CGPoint(x: s, y: 0))
            ctx.closePath()
            ctx.fillPath()
        }
    }
}
