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
        #expect(contrast(parts(p.light), parts(back.light)) >= least, "light \(note) \(String(back.light, radix: 16))"); for t in AppSettings.DarkTheme.allCases { #expect(contrast(parts(p.dark(in: t)), parts(back.dark(in: t))) >= least, "\(t) \(note) \(String(back.dark(in: t), radix: 16))") }
    }
    /// Everything text sits on, apart from the two solid cards in dark.
    static let backs = CardColor.allCases.filter { !Palette.isFilled($0) }.map(Palette.pair) + [Palette.backgroundPair, Palette.sidebarPair, Palette.popoverPair, Palette.windowPair, Palette.groupPair]
    static let solid = CardColor.allCases.filter(Palette.isFilled)

    @Test func textMeetsAAEverywhere() {
        Self.check(Palette.onSelectedPair, on: Palette.selectedPair, 7, "selected"); Self.check(Palette.onMainPair, on: Palette.mainPair, 4.5, "main button")
        for b in Self.backs {
            Self.check(Palette.inkPair, on: b, 7, "ink"); Self.check(Palette.softPair, on: b, 4.5, "soft"); Self.check(Palette.dangerPair, on: b, 4.5, "danger")
            #expect(Self.contrast(Self.parts(Palette.softPair.light), Self.over(b.light, 0x2A1F3D, Palette.hoverLight)) >= 4.5, "hovered \(String(b.light, radix: 16))")
            for t in AppSettings.DarkTheme.allCases { #expect(Self.contrast(Self.parts(Palette.softPair.dark(in: t)), Self.over(b.dark(in: t), 0xFFFFFF, Palette.hoverDark)) >= 4.5, "\(t) hovered \(String(b.dark(in: t), radix: 16))") }
        }
    }

    @Test func solidCardsInDark() throws {
        #expect(Self.solid == [.mint, .dusk])
        for c in Self.solid {
            let back = Palette.pair(c).dark, light = Palette.pair(c).light
            for (name, p, least) in [("ink", Palette.inkPair, 7.0), ("soft", Palette.softPair, 4.5), ("danger", Palette.dangerPair, 4.5), ("high", Palette.highPair, 3), ("mid", Palette.midPair, 3), ("low", Palette.lowPair, 3)] {
                let ink = try #require(p.filled)
                #expect(Self.contrast(Self.parts(ink), Self.parts(back)) >= least, "\(name) on \(c)")
                #expect(Self.contrast(Self.parts(p.light), Self.parts(light)) >= min(least, name == "ink" ? 7 : least), "\(name) on light \(c)")
                if name == "soft" { #expect(Self.contrast(Self.parts(ink), Self.over(back, 0x000000, 0.16)) >= 4.5, "hovered \(c)") }
            }
        }
    }

    @Test func dotsAreVisible() {
        for b in Self.backs { for p in [Palette.highPair, Palette.midPair, Palette.lowPair] { Self.check(p, on: b, 3, "priority") } }
        for c in CardColor.allCases { Self.check(Palette.labelPair(c), on: Palette.sidebarPair, 3, "\(c)"); Self.check(Palette.labelPair(c), on: Palette.backgroundPair, 3, "\(c)") }
        // Titles take these in dark.
        for c in CardColor.choices where c != .white && !Palette.isFilled(c) { for t in AppSettings.DarkTheme.allCases { #expect(Self.contrast(Self.parts(Palette.bright(c)), Self.parts(Palette.pair(c).dark(in: t))) >= 4.5, "\(t) title \(c)") } }
    }

    @Test func themesDifferOnlyWhereTheyShould() {
        #expect(Palette.backgroundPair.dark == 0x0E1116 && Palette.pair(.sand).dark == 0x1A1F28 && Palette.selectedPair.dark == 0xFFDC5E && Palette.softPair.dark == 0xB9C2CF) // night stays as it was
        #expect(Set(AppSettings.DarkTheme.allCases.map { Palette.backgroundPair.dark(in: $0) }).count == 6 && Palette.selectedPair.dark(in: .ocean) == 0x74CBFF && Palette.pair(.white).dark(in: .plum) == 0x2C1A49)
        for t in AppSettings.DarkTheme.allCases { #expect(Palette.inkPair.dark(in: t) == 0xF4F7FB && Palette.pair(.dusk).dark(in: t) == 0x46359F && Palette.pair(.mint).dark(in: t) == 0x0B6149 && Palette.accentPair.dark(in: t) == 0x8FB8FF) }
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
