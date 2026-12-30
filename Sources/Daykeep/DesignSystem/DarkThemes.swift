import DaykeepDomain
import Observation
import SwiftUI

/// The ten colours that differ between dark themes. Everything else is the same in all of them.
/// To add a theme, add a case to `AppSettings.DarkTheme` and a set of values here.
struct DarkValues {
    let window: Int, sidebar: Int, card: Int, menu: Int, popover: Int, group: Int, soft: Int, outline: Int, line: Int, accent: Int

    static func of(_ t: AppSettings.DarkTheme) -> DarkValues {
        switch t {
        case .night: DarkValues(window: 0x0E1116, sidebar: 0x14181F, card: 0x1A1F28, menu: 0x1F2530, popover: 0x252B36, group: 0x2F3642, soft: 0xB9C2CF, outline: 0x6F7B8C, line: 0x272E38, accent: 0xFFDC5E)
        case .pitch: DarkValues(window: 0x000000, sidebar: 0x0B0B0D, card: 0x131316, menu: 0x1C1C20, popover: 0x202024, group: 0x2B2B30, soft: 0xBDBDC7, outline: 0x74747F, line: 0x26262B, accent: 0xFFDC5E)
        case .graphite: DarkValues(window: 0x1C1C1E, sidebar: 0x252528, card: 0x2D2D31, menu: 0x333338, popover: 0x38383D, group: 0x404046, soft: 0xC9C9D1, outline: 0x85858F, line: 0x3A3A40, accent: 0xFFDC5E)
        case .ocean: DarkValues(window: 0x06142B, sidebar: 0x0A1D3B, card: 0x0F2749, menu: 0x15315A, popover: 0x19365F, group: 0x1F3E6B, soft: 0xB7CBE8, outline: 0x6A86B0, line: 0x1D3A66, accent: 0x74CBFF)
        case .plum: DarkValues(window: 0x190D2B, sidebar: 0x22133A, card: 0x2C1A49, menu: 0x38235A, popover: 0x3D2861, group: 0x4C3476, soft: 0xD3C3EA, outline: 0x8E78B0, line: 0x402A63, accent: 0xFF9FD6)
        case .forest: DarkValues(window: 0x05170F, sidebar: 0x092218, card: 0x0F2E21, menu: 0x153B2B, popover: 0x1A4231, group: 0x1F4938, soft: 0xB5D6C6, outline: 0x64917D, line: 0x1B4434, accent: 0x7DF0B0)
        }
    }

    enum Part: Sendable { case window, sidebar, card, menu, popover, group, soft, outline, line, accent }
    subscript(p: Part) -> Int {
        switch p { case .window: window; case .sidebar: sidebar; case .card: card; case .menu: menu; case .popover: popover; case .group: group; case .soft: soft; case .outline: outline; case .line: line; case .accent: accent }
    }
}

/// The dark theme in use. Every window, panel and popover starts from `daykeepText`, which hands it on.
@MainActor @Observable final class DarkChoice {
    static let shared = DarkChoice()
    var theme = AppSettings.DarkTheme.night
}

private struct DarkThemeKey: EnvironmentKey { static let defaultValue = AppSettings.DarkTheme.night }
extension EnvironmentValues { var darkTheme: AppSettings.DarkTheme { get { self[DarkThemeKey.self] } set { self[DarkThemeKey.self] = newValue } } }

struct FollowsDarkTheme: ViewModifier { func body(content: Content) -> some View { content.environment(\.darkTheme, DarkChoice.shared.theme) } }

extension AppSettings.DarkTheme { var title: String { self == .pitch ? "Pitch black" : rawValue.capitalized } }

/// Six small Boards to choose from.
struct DarkThemePicker: View {
    @Binding var selection: AppSettings.DarkTheme

    var body: some View {
        HStack(spacing: 10) {
            ForEach(AppSettings.DarkTheme.allCases, id: \.self) { t in
                let on = t == selection
                Button { selection = t } label: {
                    VStack(spacing: 7) {
                        Preview(theme: t).overlay { if on { RoundedRectangle(cornerRadius: 11).strokeBorder(Palette.accent, lineWidth: 2.5).padding(-4.5) } }
                        Text(t.title).font(.system(size: 12, weight: on ? .semibold : .regular)).foregroundStyle(on ? Palette.ink : Palette.soft).lineLimit(1)
                    }.frame(maxWidth: .infinity).contentShape(.rect)
                }.buttonStyle(Still()).accessibilityLabel(t.title).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.accessibilityElement(children: .contain).accessibilityLabel("Dark theme")
    }

    /// Drawn with shapes, not a Canvas: macOS mixed up the pictures of several canvases when the theme changed.
    private struct Preview: View {
        let theme: AppSettings.DarkTheme
        var body: some View {
            let v = DarkValues.of(theme)
            ZStack {
                box(0, 0, 88, 60, 0, v.window); box(0, 0, 20, 60, 0, v.sidebar); box(4, 7.5, 13.5, 5.5, 2.75, v.accent)
                card(25.5, 8, 16.5, 23, .sand, v); card(25.5, 36.5, 16.5, 15, .peach, v); card(47, 28.5, 16.5, 23, .coral, v)
                box(46.5, 7.5, 17.5, 16, 2, Palette.pair(.mint).dark); box(68, 7.5, 15.5, 29, 2, Palette.pair(.dusk).dark)
            }.aspectRatio(88 / 60, contentMode: .fit).clipShape(.rect(cornerRadius: 7)).overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Palette.edge, lineWidth: 0.5) }
        }
        private func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ c: Int) -> some View { Box(at: CGRect(x: x, y: y, width: w, height: h), radius: r).fill(Color(nsColor: Palette.rgb(c))) }
        private func card(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: CardColor, _ v: DarkValues) -> some View {
            box(x, y, w, h, 2, v.card).overlay { Box(at: CGRect(x: x, y: y, width: w, height: h), radius: 2).stroke(Color(nsColor: Palette.rgb(Palette.bright(c))), lineWidth: 1) }
        }
    }

    /// A rounded box somewhere in a picture 88 wide.
    private struct Box: Shape {
        let at: CGRect, radius: CGFloat
        func path(in rect: CGRect) -> Path {
            let k = rect.width / 88
            return Path(roundedRect: CGRect(x: at.minX * k, y: at.minY * k, width: at.width * k, height: at.height * k), cornerRadius: radius * k)
        }
    }
}
