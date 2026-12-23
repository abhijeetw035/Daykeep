import AppKit
import DaykeepDomain
import SwiftUI

/// Every colour in the app. Views never write a colour value themselves.
enum Palette {
    static let background = color(0xFFFFFF, 0x202124)
    static let raised = color(0xF1F3F4, 0x303134)
    static let line = color(0xDADCE0, 0x4A4D51)
    static let accent = color(0xFBBC04, 0xFBBC04)
    static let high = color(0xD93025, 0xF28B82), mid = color(0xB06000, 0xFDD663), low = color(0x1967D2, 0x8AB4F8)

    static func dot(_ p: Priority) -> Color { p == .high ? high : p == .mid ? mid : low }

    static func fill(_ card: CardWithTasks) -> Color {
        if let c = card.card.color { return fill(c) }
        return switch card.tone {
        case .open(.high): color(0xF6AEA9, 0x77172E)
        case .open(.mid): color(0xFFF8B8, 0x7C4A03)
        case .open(.low): color(0xD4E4ED, 0x256377)
        case .plain, .done: background
        }
    }

    static func fill(_ c: CardColor) -> Color {
        switch c {
        case .coral: color(0xFAAFA8, 0x77172E)
        case .peach: color(0xF39F76, 0x692B17)
        case .sand: color(0xFFF8B8, 0x7C4A03)
        case .mint: color(0xE2F6D3, 0x264D3B)
        case .sage: color(0xB4DDD3, 0x0C625D)
        case .fog: color(0xD4E4ED, 0x256377)
        case .storm: color(0xAECCDC, 0x284255)
        case .dusk: color(0xD3BFDB, 0x472E5B)
        case .blossom: color(0xF6E2DD, 0x6C394F)
        case .clay: color(0xE9E3D4, 0x4B443A)
        case .chalk: color(0xEFEFF1, 0x2D2E30)
        case .white: background
        }
    }

    /// One colour for light, one for dark. It follows the window by itself.
    static func color(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? rgb(dark) : rgb(light) })
    }

    private static func rgb(_ v: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}
