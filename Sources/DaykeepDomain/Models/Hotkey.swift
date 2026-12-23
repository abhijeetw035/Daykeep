import Foundation

/// A keyboard shortcut that works in every app. The numbers are macOS key and modifier codes.
public struct Hotkey: Equatable, Codable, Sendable {
    public static let command = 0x0100, shift = 0x0200, option = 0x0800, control = 0x1000

    public var keyCode: Int, modifiers: Int, key: String
    public init(keyCode: Int, modifiers: Int, key: String) { self.keyCode = keyCode; self.modifiers = modifiers; self.key = key }

    public static let quickAdd = Hotkey(keyCode: 49, modifiers: option | shift, key: "Space")

    /// "⌥⇧Space"
    public var name: String {
        [(Self.control, "⌃"), (Self.option, "⌥"), (Self.shift, "⇧"), (Self.command, "⌘")].filter { modifiers & $0.0 != 0 }.map(\.1).joined() + key
    }

    /// Shift alone would block typing capitals.
    public var isUsable: Bool { modifiers & (Self.command | Self.option | Self.control) != 0 && !key.isEmpty }
}
