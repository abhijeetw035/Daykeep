import AppKit
import DaykeepDomain
import SwiftUI

/// Every colour in the app. Views never write a colour value themselves.
/// `PaletteTests` checks that text on all of them meets WCAG AA in light and dark.
enum Palette {
    /// `filled` is for the two cards that are solid in dark, violet and green, where everything on them is lighter.
    struct Pair { let light: Int, dark: Int; var filled: Int? }

    static let backgroundPair = Pair(light: 0xFFFFFF, dark: 0x0E1116), sidebarPair = Pair(light: 0xF7F5FA, dark: 0x14181F), popoverPair = Pair(light: 0xFBFAFC, dark: 0x1F2530), windowPair = Pair(light: 0xF7F6F9, dark: 0x252B36), groupPair = Pair(light: 0xFFFFFF, dark: 0x2F3642)
    static let inkPair = Pair(light: 0x2A1F3D, dark: 0xF4F7FB, filled: 0xFFFFFF), softPair = Pair(light: 0x5F5A6B, dark: 0xB9C2CF, filled: 0xF1F3F8)
    static let selectedPair = Pair(light: 0xFFDF80, dark: 0xFFDC5E), onSelectedPair = Pair(light: 0x2A1F3D, dark: 0x1C2230)
    static let accentPair = Pair(light: 0x5B3F8C, dark: 0x8FB8FF), dangerPair = Pair(light: 0xA3241B, dark: 0xFF9E95, filled: 0xFFF0EE)
    static let highPair = Pair(light: 0xC2362B, dark: 0xFF7F74, filled: 0xFFBDB6), midPair = Pair(light: 0x8F5200, dark: 0xFFB84D, filled: 0xFFE08A), lowPair = Pair(light: 0x2459A9, dark: 0x6DB6FF, filled: 0xC9E2FF)
    static let mainPair = Pair(light: 0x5B3F8C, dark: 0xFFDC5E), onMainPair = Pair(light: 0xFFFFFF, dark: 0x1C2230)
    static let hoverLight = 0.07, hoverDark = 0.07

    static let background = color(backgroundPair), sidebar = color(sidebarPair), popover = color(popoverPair), window = color(windowPair), group = color(groupPair)
    static let settings = color(Pair(light: 0xF7F6F9, dark: 0x0E1116)), settingsGroup = color(Pair(light: 0xFFFFFF, dark: 0x1A1F28))
    /// Between rows and around groups, and behind small buttons and fields.
    static let hairline = Tone(light: rgb(0x2A1F3D, 0.1), dark: rgb(0xFFFFFF, 0.1)), control = Tone(light: rgb(0x2A1F3D, 0.07), dark: rgb(0xFFFFFF, 0.11)), edge = Tone(light: rgb(0x2A1F3D, 0.2), dark: rgb(0xFFFFFF, 0.2))
    static let ink = Tone(inkPair), soft = Tone(softPair), danger = Tone(dangerPair), high = Tone(highPair), mid = Tone(midPair), low = Tone(lowPair)
    static let selected = Tone(selectedPair), onSelected = Tone(onSelectedPair)
    /// For text that is drawn as one piece, where a colour can't follow the card.
    static let match = color(selectedPair), onMatch = color(onSelectedPair)
    static let accent = color(accentPair), softColor = color(softPair)
    /// Around fields, buttons and swatches.
    static let outline = color(Pair(light: 0x8D869B, dark: 0x6F7B8C))
    /// Between rows, and around the plain cards on the week page.
    static let line = color(Pair(light: 0xDAD6E0, dark: 0x272E38))
    static let cardLine = Tone(light: rgb(0x2A1F3D, 0.16), dark: rgb(0xFFFFFF, 0.09), filled: rgb(0xFFFFFF, 0.14))
    static let hover = Tone(light: rgb(0x2A1F3D, hoverLight), dark: rgb(0xFFFFFF, hoverDark), filled: rgb(0x000000, 0.16))
    static let veil = Color(nsColor: NSColor(name: nil) { isDark($0) ? NSColor(white: 0, alpha: 0.55) : rgb(0x2A1F3D, 0.32) })
    /// The filled button in a window, and the text on it.
    static let main = Tone(mainPair), onMain = Tone(onMainPair)
    static let box = Tone(light: rgb(0xFFFFFF), dark: .clear), boxLine = Tone(light: rgb(0x8D869B), dark: rgb(0x8592A6), filled: rgb(0xFFFFFF, 0.85), colored: rgb(0xFFFFFF, 0.85))
    static let ticked = Tone(light: rgb(0x2A1F3D), dark: rgb(0xFFDC5E), filled: rgb(0xFFFFFF)), tick = Tone(light: rgb(0xFFFFFF), dark: rgb(0x1C2230))
    static let deleteButton = Tone(light: rgb(0xB3261E), dark: rgb(0xB3261E)), white = Tone(light: rgb(0xFFFFFF), dark: rgb(0xFFFFFF))

    /// For menus, which can only show pictures. It is drawn again when the theme changes.
    static func dotImage(_ p: Priority) -> NSImage {
        let pair = p == .high ? highPair : p == .mid ? midPair : lowPair
        return NSImage(size: NSSize(width: 9, height: 9), flipped: false) { r in
            let c = isDark(NSAppearance.currentDrawing()) ? rgb(pair.dark) : rgb(pair.light)
            if p == .low { c.setStroke(); let ring = NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)); ring.lineWidth = 2; ring.stroke() } else { c.setFill(); NSBezierPath(ovalIn: r).fill() }
            return true
        }
    }

    static func dot(_ p: Priority) -> Tone { p == .high ? high : p == .mid ? mid : low }

    // MARK: Cards

    static func fill(_ c: CardColor) -> Color { color(pair(c)) }
    static func labelDot(_ c: CardColor) -> Tone { Tone(labelPair(c)) }
    /// On the yellow selected row, which is the same in dark, so the dot is too.
    static func labelDotSelected(_ c: CardColor) -> Tone { let l = rgb(labelPair(c).light); return Tone(light: l, dark: l) }
    /// Solid in dark. The other colours are a border and a title there.
    static func isFilled(_ c: CardColor) -> Bool { c == .dusk || c == .mint }

    static func cardColor(_ item: CardWithTasks, today: LocalDate, byPriority: Bool) -> CardColor {
        if let c = item.card.color { return c }
        if byPriority { switch item.tone { case .open(.high): return .coral; case .open(.mid): return .sand; case .open(.low): return .fog; case .plain, .done: return .white } }
        return item.card.day == today ? .sand : .white
    }

    static func pair(_ c: CardColor) -> Pair {
        let plain = 0x1A1F28
        return switch c {
        case .white: Pair(light: 0xFFFFFF, dark: plain)
        case .sand: Pair(light: 0xFFEBA6, dark: plain)
        case .coral: Pair(light: 0xFBDDD7, dark: plain)
        case .dusk: Pair(light: 0xE8E2F4, dark: 0x46359F)
        case .mint: Pair(light: 0xD9EEE3, dark: 0x0B6149)
        case .fog, .storm: Pair(light: 0xD8E8F6, dark: plain)
        case .peach: Pair(light: 0xFFE3CB, dark: plain)
        case .lime: Pair(light: 0xE8F0BE, dark: plain)
        case .sage: Pair(light: 0xCDEDED, dark: plain)
        case .blossom: Pair(light: 0xFADCEA, dark: plain)
        case .clay: Pair(light: 0xEDE3D3, dark: plain)
        case .chalk: Pair(light: 0xE7E6EB, dark: plain)
        }
    }

    /// The colour as it is seen in dark: on borders, titles and in the colour picker.
    static func bright(_ c: CardColor) -> Int {
        switch c {
        case .white: 0x1A1F28
        case .sand: 0xFFDC5E
        case .coral: 0xFF8FA3
        case .dusk: 0xB69CFF
        case .mint: 0x4FE3A8
        case .fog, .storm: 0x6DB6FF
        case .peach: 0xFFB070
        case .lime: 0xC6F04F
        case .sage: 0x45E0E6
        case .blossom: 0xFF8AD0
        case .clay: 0xF0D9A8
        case .chalk: 0xC3CEDC
        }
    }
    static func swatch(_ c: CardColor) -> Color { color(Pair(light: pair(c).light, dark: bright(c))) }

    /// Stronger versions for labels, because pale dots can't be seen on white.
    static func labelPair(_ c: CardColor) -> Pair {
        switch c {
        case .white: Pair(light: 0x5F5A6B, dark: 0xCDC6D9)
        case .sand: Pair(light: 0xA87900, dark: 0xE3B83F)
        case .coral: Pair(light: 0xD9705F, dark: 0xF09A8B, filled: 0xFFC9C0)
        case .dusk: Pair(light: 0x8A6FCB, dark: 0xB9A2F0)
        case .mint: Pair(light: 0x3E9A74, dark: 0x7CCBA8, filled: 0xA6F0CF)
        case .fog, .storm: Pair(light: 0x4C7FD0, dark: 0x8FB4F2, filled: 0xBBD8FF)
        case .peach: Pair(light: 0xC9741E, dark: 0xF0A863)
        case .lime: Pair(light: 0x7E8F1C, dark: 0xBFCE5C)
        case .sage: Pair(light: 0x23949A, dark: 0x6CC9CE)
        case .blossom: Pair(light: 0xC9588F, dark: 0xEE9AC4)
        case .clay: Pair(light: 0x94794B, dark: 0xCDB487)
        case .chalk: Pair(light: 0x7D7989, dark: 0xACA8B8)
        }
    }

    /// Follows the window's appearance by itself.
    private static func color(_ p: Pair) -> Color { Color(nsColor: NSColor(name: nil) { isDark($0) ? rgb(p.dark) : rgb(p.light) }) }
    private static func isDark(_ a: NSAppearance) -> Bool { a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    static func rgb(_ v: Int, _ alpha: Double = 1) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: alpha) }
}

/// A colour that follows the theme and the card it is on.
struct Tone: ShapeStyle {
    private let light: Color, dark: Color, filled: Color, colored: Color
    static let clear = Tone(light: .clear, dark: .clear)

    /// `colored` is for cards that have a colour but aren't solid in dark.
    init(light: NSColor, dark: NSColor, filled: NSColor? = nil, colored: NSColor? = nil) {
        self.light = Color(nsColor: light); self.dark = Color(nsColor: dark); self.filled = Color(nsColor: filled ?? dark); self.colored = Color(nsColor: colored ?? dark)
    }
    init(_ p: Palette.Pair) { self.init(light: Palette.rgb(p.light), dark: Palette.rgb(p.dark), filled: p.filled.map { Palette.rgb($0) }) }

    func resolve(in e: EnvironmentValues) -> Color { e.colorScheme == .light ? light : Palette.isFilled(e.cardColor) ? filled : e.cardColor == .white ? dark : colored }
}

/// A card's title. In dark it takes the card's colour, except on solid and plain cards.
struct TitleTone: ShapeStyle {
    func resolve(in e: EnvironmentValues) -> Color {
        let c = e.cardColor
        return e.colorScheme == .light || c == .white || Palette.isFilled(c) ? Palette.ink.resolve(in: e) : Color(nsColor: Palette.rgb(Palette.bright(c)))
    }
}

private struct CardColorKey: EnvironmentKey { static let defaultValue = CardColor.white }
extension EnvironmentValues {
    /// The card a view is on, so its text and dots can suit it. White is also "not on a card".
    var cardColor: CardColor { get { self[CardColorKey.self] } set { self[CardColorKey.self] = newValue } }
}

/// The background and border of anything that looks like a card.
struct CardSurface: ViewModifier {
    let color: CardColor
    var radius: CGFloat = 12
    /// Never solid in dark, for pages full of one colour.
    var outlined = false
    /// Plain cards on the week page have a slightly stronger line.
    var plainLine = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let dark = scheme == .dark, solid = dark && Palette.isFilled(color) && !outlined, bright = dark && !solid && color != .white
        content.environment(\.cardColor, outlined ? .white : color)
            .background(dark && outlined ? Palette.fill(.white) : Palette.fill(color), in: .rect(cornerRadius: radius))
            .overlay {
                let shape = RoundedRectangle(cornerRadius: radius)
                if bright { shape.strokeBorder(Color(nsColor: Palette.rgb(Palette.bright(color))), lineWidth: 1.5) }
                else if plainLine, !solid { shape.strokeBorder(Palette.line) }
                else { shape.strokeBorder(Palette.cardLine).environment(\.cardColor, color) }
            }
    }
}

extension View {
    func cardSurface(_ color: CardColor, radius: CGFloat = 12, outlined: Bool = false, plainLine: Bool = false) -> some View { modifier(CardSurface(color: color, radius: radius, outlined: outlined, plainLine: plainLine)) }
}
