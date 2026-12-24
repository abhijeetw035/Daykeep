import AppKit
import DaykeepDomain
import SwiftUI

/// Every colour in the app. Views never write a colour value themselves.
/// `PaletteTests` checks that text on all of them meets WCAG AA in light and dark.
enum Palette {
    struct Pair { let light: Int, dark: Int }

    static let backgroundPair = Pair(light: 0xFFFFFF, dark: 0x1B1722), sidebarPair = Pair(light: 0xF7F5FA, dark: 0x231E2C), popoverPair = Pair(light: 0xFBFAFC, dark: 0x2E2838)
    static let inkPair = Pair(light: 0x2A1F3D, dark: 0xF2EEF7), softPair = Pair(light: 0x5F5A6B, dark: 0xCDC6D9), selectedPair = Pair(light: 0xFFDF80, dark: 0x5E4A12)
    static let accentPair = Pair(light: 0x5B3F8C, dark: 0xC3AEEB), dangerPair = Pair(light: 0xA3241B, dark: 0xFFA398)
    static let highPair = Pair(light: 0xC2362B, dark: 0xFF8F82), midPair = Pair(light: 0x8F5200, dark: 0xF2B65C), lowPair = Pair(light: 0x2459A9, dark: 0x8FBBFF)

    static let background = color(backgroundPair), sidebar = color(sidebarPair), popover = color(popoverPair)
    static let ink = color(inkPair), soft = color(softPair), selected = color(selectedPair), accent = color(accentPair), danger = color(dangerPair)
    /// Around fields, buttons and swatches.
    static let outline = color(Pair(light: 0x8D869B, dark: 0x857C96))
    /// Between rows, and around the cards on the week page.
    static let line = color(Pair(light: 0xDAD6E0, dark: 0x3F384B))
    static let cardLine = color(inkPair, light: 0.16, dark: 0.16), hover = color(inkPair, light: hoverLight, dark: hoverDark)
    static let hoverLight = 0.07, hoverDark = 0.08
    static let veil = Color(nsColor: NSColor(name: nil) { isDark($0) ? NSColor(white: 0, alpha: 0.55) : rgb(0x2A1F3D).withAlphaComponent(0.32) })
    /// Text on a filled main button, and the tick in a checkbox.
    static let onInk = color(Pair(light: 0xFFFFFF, dark: 0x2A1F3D)), tick = color(Pair(light: 0x2A1F3D, dark: 0xD8C8F5)), box = color(Pair(light: 0xFFFFFF, dark: 0x2E2838))
    static let deleteButton = Color(nsColor: rgb(0xB3261E))
    static let high = color(highPair), mid = color(midPair), low = color(lowPair)

    static func dot(_ p: Priority) -> Color { p == .high ? high : p == .mid ? mid : low }

    static func fill(_ c: CardColor) -> Color { color(pair(c)) }
    static func labelDot(_ c: CardColor) -> Color { color(labelPair(c)) }

    /// The card's own colour, or the one its kind starts with.
    static func fill(_ item: CardWithTasks, today: LocalDate, byPriority: Bool) -> Color { fill(cardColor(item, today: today, byPriority: byPriority)) }

    static func cardColor(_ item: CardWithTasks, today: LocalDate, byPriority: Bool) -> CardColor {
        if let c = item.card.color { return c }
        if byPriority { switch item.tone { case .open(.high): return .coral; case .open(.mid): return .sand; case .open(.low): return .fog; case .plain, .done: return .white } }
        return item.card.day == today ? .sand : .white
    }

    static func pair(_ c: CardColor) -> Pair {
        switch c {
        case .white: Pair(light: 0xFFFFFF, dark: 0x26212F)
        case .sand: Pair(light: 0xFFEBA6, dark: 0x4B3C10)
        case .coral: Pair(light: 0xFBDDD7, dark: 0x55302B)
        case .dusk: Pair(light: 0xE8E2F4, dark: 0x3B3353)
        case .mint: Pair(light: 0xD9EEE3, dark: 0x23463A)
        case .fog, .storm: Pair(light: 0xD8E8F6, dark: 0x243F59)
        case .peach: Pair(light: 0xFFE3CB, dark: 0x573A1B)
        case .lime: Pair(light: 0xE8F0BE, dark: 0x40461B)
        case .sage: Pair(light: 0xCDEDED, dark: 0x1D4749)
        case .blossom: Pair(light: 0xFADCEA, dark: 0x532C43)
        case .clay: Pair(light: 0xEDE3D3, dark: 0x453B2D)
        case .chalk: Pair(light: 0xE7E6EB, dark: 0x3B3842)
        }
    }

    /// Stronger versions for labels, because pale dots can't be seen on white.
    static func labelPair(_ c: CardColor) -> Pair {
        switch c {
        case .white: softPair
        case .sand: Pair(light: 0xA87900, dark: 0xE3B83F)
        case .coral: Pair(light: 0xD9705F, dark: 0xF09A8B)
        case .dusk: Pair(light: 0x8A6FCB, dark: 0xB9A2F0)
        case .mint: Pair(light: 0x3E9A74, dark: 0x7CCBA8)
        case .fog, .storm: Pair(light: 0x4C7FD0, dark: 0x8FB4F2)
        case .peach: Pair(light: 0xC9741E, dark: 0xF0A863)
        case .lime: Pair(light: 0x7E8F1C, dark: 0xBFCE5C)
        case .sage: Pair(light: 0x23949A, dark: 0x6CC9CE)
        case .blossom: Pair(light: 0xC9588F, dark: 0xEE9AC4)
        case .clay: Pair(light: 0x94794B, dark: 0xCDB487)
        case .chalk: Pair(light: 0x7D7989, dark: 0xACA8B8)
        }
    }

    /// Follows the window's appearance by itself.
    private static func color(_ p: Pair, light: Double = 1, dark: Double = 1) -> Color { Color(nsColor: NSColor(name: nil) { isDark($0) ? rgb(p.dark).withAlphaComponent(dark) : rgb(p.light).withAlphaComponent(light) }) }
    private static func isDark(_ a: NSAppearance) -> Bool { a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    private static func rgb(_ v: Int) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
}
