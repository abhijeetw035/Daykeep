import AppKit
import CoreText
import SwiftUI

/// Headings use Bricolage Grotesque, which comes with the app. Everything else is the system font.
enum Heading {
    /// In the app, or in the source folder when run with `swift run` or from tests.
    static var folder: URL? {
        if let inApp = Bundle.main.url(forResource: "Fonts", withExtension: nil) { return inApp }
        #if DEBUG
        return URL(filePath: #filePath).appending(path: "../../../../Resources/Fonts").standardizedFileURL // running without an app bundle
        #else
        return nil
        #endif
    }
    nonisolated(unsafe) private static let descriptor: CTFontDescriptor? = folder.flatMap { CTFontManagerCreateFontDescriptorsFromURL($0.appending(path: "BricolageGrotesque.ttf") as CFURL) as? [CTFontDescriptor] }?.first

    /// Falls back to the system font if the file is missing.
    static func font(_ size: CGFloat, bold: Bool = false) -> Font {
        guard let descriptor else { return .system(size: size, weight: bold ? .bold : .semibold) }
        let axes: [Int: CGFloat] = [0x77676874: bold ? 700 : 600, 0x6F70737A: min(max(size, 12), 96), 0x77647468: 100] // wght, opsz, wdth
        return Font(CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes(descriptor, [kCTFontVariationAttribute: axes] as CFDictionary), size, nil))
    }

    static let page = font(30), card = font(21), day = font(20), window = font(22), panel = font(17), openCard = font(26), settings = font(24), app = font(21, bold: true)
}

extension View {
    /// The size and colour everything starts from.
    /// Popovers start from here too, so they never take the colours of the card they open from.
    func daykeepText() -> some View { font(.system(size: 15)).foregroundStyle(Palette.ink).tint(Palette.accent).environment(\.cardColor, .white).modifier(FollowsDarkTheme()) }
    func note() -> some View { font(.system(size: 14)).foregroundStyle(Palette.soft) }
}
