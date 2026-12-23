import AppKit
import DaykeepDomain
import SwiftUI

/// Every colour in the app. Views never write a colour value themselves.
/// `PaletteTests` checks that text on all of them meets WCAG AA in light and dark.
enum Palette {
    struct Pair { let light: Int, dark: Int }

    static let backgroundPair = Pair(light: 0xFFFFFF, dark: 0x16171A), surfacePair = Pair(light: 0xFFFFFF, dark: 0x1F2125), raisedPair = Pair(light: 0xF1F3F4, dark: 0x272A30)
    static let highPair = Pair(light: 0xC5221F, dark: 0xE5676A), midPair = Pair(light: 0xB06000, dark: 0xE8B64C), lowPair = Pair(light: 0x1967D2, dark: 0x5B9BD5)
    /// How strong soft text is over whatever is behind it.
    static let softLight = 0.66, softDark = 0.74

    static let background = color(backgroundPair), surface = color(surfacePair), raised = color(raisedPair)
    static let line = color(Pair(light: 0xDADCE0, dark: 0x3A3E46)), accent = color(Pair(light: 0xFBBC04, dark: 0xE8B64C))
    static let high = color(highPair), mid = color(midPair), low = color(lowPair)
    /// For less important text. The system's secondary colour is too faint on coloured cards.
    static let soft = Color(nsColor: NSColor(name: nil) { isDark($0) ? NSColor(white: 1, alpha: softDark) : NSColor(white: 0, alpha: softLight) })

    static func dot(_ p: Priority) -> Color { p == .high ? high : p == .mid ? mid : low }

    static func fill(_ card: CardWithTasks) -> Color {
        if let c = card.card.color { return fill(c) }
        return switch card.tone {
        case .open(.high): fill(.coral)
        case .open(.mid): fill(.sand)
        case .open(.low): fill(.fog)
        case .plain, .done: surface
        }
    }

    static func fill(_ c: CardColor) -> Color { color(pair(c)) }

    static func pair(_ c: CardColor) -> Pair {
        switch c {
        case .coral: Pair(light: 0xFAAFA8, dark: 0x7E2A33)
        case .peach: Pair(light: 0xF39F76, dark: 0x80401F)
        case .sand: Pair(light: 0xFFF8B8, dark: 0x6E5312)
        case .mint: Pair(light: 0xE2F6D3, dark: 0x2A5E42)
        case .sage: Pair(light: 0xB4DDD3, dark: 0x12615A)
        case .fog: Pair(light: 0xD4E4ED, dark: 0x24566F)
        case .storm: Pair(light: 0xAECCDC, dark: 0x2F4A66)
        case .dusk: Pair(light: 0xD3BFDB, dark: 0x573873)
        case .blossom: Pair(light: 0xF6E2DD, dark: 0x763A57)
        case .clay: Pair(light: 0xE9E3D4, dark: 0x55493A)
        case .chalk: Pair(light: 0xEFEFF1, dark: 0x33363D)
        case .white: surfacePair
        }
    }

    /// Follows the window's appearance by itself.
    private static func color(_ p: Pair) -> Color { Color(nsColor: NSColor(name: nil) { rgb(isDark($0) ? p.dark : p.light) }) }
    private static func isDark(_ a: NSAppearance) -> Bool { a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    private static func rgb(_ v: Int) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
}
