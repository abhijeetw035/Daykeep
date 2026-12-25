import DaykeepDomain
import Foundation
import Testing
@testable import Daykeep

@Suite struct PaletteTests {
    static func parts(_ v: Int) -> [Double] { [16, 8, 0].map { Double(v >> $0 & 255) / 255 } }
    static func contrast(_ a: [Double], _ b: [Double]) -> Double {
        func light(_ c: [Double]) -> Double { let l = c.map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }; return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2] }
        let x = light(a), y = light(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
    static func over(_ back: Int, _ ink: Int, _ alpha: Double) -> [Double] { zip(parts(back), parts(ink)).map { $1 * alpha + $0 * (1 - alpha) } }
    static func check(_ p: Palette.Pair, on back: Palette.Pair, _ least: Double, _ note: String = "") {
        #expect(contrast(parts(p.light), parts(back.light)) >= least, "light \(note) \(String(back.light, radix: 16))"); #expect(contrast(parts(p.dark), parts(back.dark)) >= least, "dark \(note) \(String(back.dark, radix: 16))")
    }
    static let backs = CardColor.allCases.map(Palette.pair) + [Palette.backgroundPair, Palette.sidebarPair, Palette.popoverPair]

    @Test func textMeetsAAEverywhere() {
        Self.check(Palette.inkPair, on: Palette.selectedPair, 7, "selected"); Self.check(Palette.softPair, on: Palette.selectedPair, 4.5, "found word")
        for b in Self.backs {
            Self.check(Palette.inkPair, on: b, 7, "ink"); Self.check(Palette.softPair, on: b, 4.5, "soft"); Self.check(Palette.dangerPair, on: b, 4.5, "danger")
            #expect(Self.contrast(Self.parts(Palette.softPair.light), Self.over(b.light, Palette.inkPair.light, Palette.hoverLight)) >= 4.5, "hovered \(String(b.light, radix: 16))")
            #expect(Self.contrast(Self.parts(Palette.softPair.dark), Self.over(b.dark, Palette.inkPair.dark, Palette.hoverDark)) >= 4.5, "hovered \(String(b.dark, radix: 16))")
        }
    }

    @Test func dotsAreVisible() {
        for b in Self.backs { for p in [Palette.highPair, Palette.midPair, Palette.lowPair] { Self.check(p, on: b, 3, "priority") } }
        for c in CardColor.allCases { Self.check(Palette.labelPair(c), on: Palette.sidebarPair, 3, "\(c)"); Self.check(Palette.labelPair(c), on: Palette.backgroundPair, 3, "\(c)") }
    }

    @Test func headingFontLoads() { #expect(Heading.folder.map { FileManager.default.fileExists(atPath: $0.appending(path: "BricolageGrotesque.ttf").path) } == true) }
}

@Suite struct HelpTests {
    @Test func everyPageLoads() {
        let t = HelpTopic.load()
        #expect(t.count == 12 && t.allSatisfy { !$0.blocks.isEmpty } && Set(t.map(\.title)).count == 12 && t.first?.title == "Getting started")
    }

    @Test func search() {
        let t = HelpTopic.load()
        #expect(t.filter { $0.matches("half past") }.map(\.title) == ["Typing shortcuts"] && t.contains { $0.matches("restore BACKUP") } && t.filter { $0.matches("zebra") }.isEmpty)
    }

    /// The typing page promises these, so the parser has to deliver them.
    @Test func examplesOnTheTypingPageWork() throws {
        let page = try #require(HelpTopic.load().first { $0.id == "02-typing" }), p = QuickParser(), labels = ["work", "home"]
        for case .row(let cells) in page.blocks where cells[0] != "Type" {
            for example in cells[0].split(separator: "`").map(String.init) where example.contains(where: \.isLetter) {
                let r = p.parse("thing \(example)", now: Date(), labels: labels)
                #expect(r.priority != nil || r.due != nil || r.time != nil || r.delay != nil || r.frequency != nil || !r.labels.isEmpty || r.blocker, "\(example)")
            }
        }
    }
}

@Suite struct AppActionTests {
    @Test func usualShortcutsDontClash() {
        let s = AppSettings(), names = AppAction.allCases.compactMap { $0.hotkey(s)?.name }
        #expect(Set(names).count == names.count && AppAction.allCases.allSatisfy { a in a.standard.map { a.problem(with: $0, s) == nil } ?? true })
        #expect(AppAction.focus.hotkey(s)?.name == "⇧⌘F" && AppAction.focus.shortcut(s)?.key == "f" && AppAction.previousWeek.shortcut(s)?.key == .leftArrow)
    }

    @Test func changedShortcuts() {
        var s = AppSettings(); let j = Hotkey(keyCode: 38, modifiers: Hotkey.command, key: "J")
        #expect(AppAction.focus.problem(with: j, s) == nil); s.shortcuts["focus"] = j
        #expect(AppAction.focus.hotkey(s) == j && AppAction.find.problem(with: j, s) == "⌘J is already “Focus”." && AppAction.find.problem(with: Hotkey(keyCode: 6, modifiers: Hotkey.command, key: "Z"), s) != nil && AppAction.find.problem(with: .quickAdd, s) == "⌥⇧Space is quick add.")
        s.shortcuts["focus"] = Hotkey(keyCode: 0, modifiers: 0, key: ""); #expect(AppAction.focus.hotkey(s) == nil && AppAction.focus.shortcut(s) == nil)
    }

    @Test func soundsAreThere() {
        let folder = URL(filePath: #filePath).appending(path: "../../../Resources/Sounds").standardizedFileURL
        for f in ReminderSound.allCases.compactMap(\.file) { #expect(FileManager.default.fileExists(atPath: folder.appending(path: f).path), "\(f)") }
    }
}
