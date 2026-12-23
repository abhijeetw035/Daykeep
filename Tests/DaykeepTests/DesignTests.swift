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
    static func over(_ back: [Double], _ ink: Double, _ alpha: Double) -> [Double] { back.map { ink * alpha + $0 * (1 - alpha) } }

    @Test func softTextMeetsAAEverywhere() { // normal text is stronger, so it passes wherever soft text does
        for p in CardColor.allCases.map(Palette.pair) + [Palette.backgroundPair, Palette.surfacePair, Palette.raisedPair] {
            let l = Self.parts(p.light), d = Self.parts(p.dark)
            #expect(Self.contrast(Self.over(l, 0, Palette.softLight), l) >= 4.5, "light \(String(p.light, radix: 16))")
            #expect(Self.contrast(Self.over(d, 1, Palette.softDark), d) >= 4.5, "dark \(String(p.dark, radix: 16))")
        }
    }

    @Test func prioritiesAreReadableAsTextAndVisibleAsDots() {
        for p in [Palette.highPair, Palette.midPair, Palette.lowPair] {
            for (back, least) in [(Palette.backgroundPair, 4.5), (Palette.surfacePair, 4.5), (Palette.raisedPair, 3.0)] {
                #expect(Self.contrast(Self.parts(p.light), Self.parts(back.light)) >= least); #expect(Self.contrast(Self.parts(p.dark), Self.parts(back.dark)) >= least)
            }
        }
    }
}

@Suite struct HelpTests {
    @Test func everyPageLoads() {
        let t = HelpTopic.load()
        #expect(t.count == 11 && t.allSatisfy { !$0.blocks.isEmpty } && Set(t.map(\.title)).count == 11 && t.first?.title == "Getting started")
    }

    @Test func search() {
        let t = HelpTopic.load()
        #expect(t.filter { $0.matches("half past") }.map(\.title) == ["Typing shortcuts"] && t.contains { $0.matches("restore BACKUP") } && t.filter { $0.matches("zebra") }.isEmpty)
    }

    /// The typing page promises these, so the parser has to deliver them.
    @Test func examplesOnTheTypingPageWork() throws {
        let page = try #require(HelpTopic.load().first { $0.id == "02-typing" }), p = QuickParser()
        for case .row(let cells) in page.blocks where cells[0] != "Type" {
            for example in cells[0].split(separator: "`").map(String.init) where example.contains(where: \.isLetter) {
                let r = p.parse("thing \(example)", now: Date())
                #expect(r.priority != nil || r.due != nil || r.time != nil || r.delay != nil || r.frequency != nil || !r.labels.isEmpty || r.blocker, "\(example)")
            }
        }
    }
}
