import AppKit
import DaykeepDomain
import SwiftUI
import Testing
@testable import Daykeep
@testable import DaykeepServices

/// Draws real screens in a window that is never shown. Set DAYKEEP_SNAPSHOTS to a folder to keep the pictures.
@MainActor func render(_ name: String, dark: Bool = false, size: CGSize = CGSize(width: 1100, height: 760), nav: Navigator = Navigator(), _ view: some View) async throws {
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let host = NSHostingView(rootView: view.environment(nav).daykeepText().frame(width: size.width, height: size.height).background(Palette.background))
    window.contentView = host; host.layoutSubtreeIfNeeded()
    for _ in 0..<12 { try await Task.sleep(for: .milliseconds(25)); host.layoutSubtreeIfNeeded() }
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds)); host.cacheDisplay(in: host.bounds, to: bitmap)
    // A blank picture means the view drew nothing.
    let colors = Set(stride(from: 5, to: bitmap.pixelsWide - 5, by: 9).flatMap { x in stride(from: 5, to: bitmap.pixelsHigh - 5, by: 9).map { y in bitmap.colorAt(x: x, y: y)?.description ?? "" } })
    #expect(colors.count > 3, "\(name) looks blank")
    if let dir = ProcessInfo.processInfo.environment["DAYKEEP_SNAPSHOTS"] { try bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: dir).appending(path: "\(name).png")) }
}

/// Real time, so "today" on screen is today.
@MainActor func sampleStore() async throws -> DaykeepStore {
    let store = DaykeepStore(repository: try SQLiteRepository(url: nil)); store.start(); await store.settled()
    let t = store.today
    for s in ["Fix the RFQ rounding bug #1771 !h at 11:55pm", "Waiting on Priya for API keys", "Don't forget Sam's gift @home", "Update docs for the setup guide", "Standup notes"] { store.add(s) }
    for (s, d) in [("Send invoice to vendor", -1), ("Review PR #1802 !h", -3), ("Clean up old branches", -3)] { store.add(s, on: t.adding(days: d)) }
    store.add("Plan the sprint", on: t.adding(days: 1)); store.add("Dentist at 4pm", on: t.adding(days: 3))
    let n = store.newNote(); store.setText(n, title: "Ideas", body: "Keyboard shortcuts page\nShare a card as an image"); store.setColor(n, .mint); store.setPinned(n, true)
    await store.settled()
    if let done = store.board.flatMap(\.tasks).first(where: { $0.text == "Standup notes" }) { store.toggle(done.id) }
    await store.settled(); store.notice = nil
    return store
}

@MainActor @Suite struct SnapshotTests {
    @Test func board() async throws {
        let store = try await sampleStore(); store.add("Demo for the client @work"); store.add("Gym at 9pm @home"); store.add("Groceries @home tomorrow"); await store.settled(); store.notice = nil
        for dark in [false, true] { try await render("board" + (dark ? "-dark" : ""), dark: dark, size: CGSize(width: 1280, height: 900), RootView().environment(store)) }
        try await render("board-small", size: CGSize(width: 760, height: 900), RootView().environment(store))
        try await render("focus", size: CGSize(width: 380, height: 300), FocusPanel { _ in }.environment(store))
        try await render("left-over", size: CGSize(width: 900, height: 600), LeftOverSheet {}.environment(store))
    }

    @Test func emptyPages() async throws {
        let store = DaykeepStore(repository: try SQLiteRepository(url: nil)); store.start(); await store.settled()
        for (name, page) in [("board", Page.board), ("week", .week), ("scheduled", .scheduled), ("review", .review), ("archive", .archive), ("trash", .trash)] {
            let nav = Navigator(); nav.show(page); try await render("empty-\(name)", nav: nav, RootView().environment(store))
        }
    }

    @Test func openCard() async throws {
        let store = try await sampleStore(), today = try #require(store.board.first { $0.card.day == store.today && $0.card.laneLabelID == nil }), nav = Navigator()
        store.insert("Ask about the totals", after: today.tasks[0].id, asStep: true); await store.settled()
        nav.editing = today.id
        for dark in [false, true] { try await render("open-card" + (dark ? "-dark" : ""), dark: dark, nav: nav, RootView().environment(store)) }
        let new = Navigator(); new.editing = store.newNote(); await store.settled(); try await render("open-card-new", nav: new, RootView().environment(store))
    }

    @Test func pages() async throws {
        let store = try await sampleStore(); store.add("Standup every weekday at 10:25am @work"); store.add("Rent every month on 31"); store.add("Gym at 9pm @home"); await store.settled()
        let old = store.newNote(); store.setText(old, title: "Old plan", body: "Kept for later"); store.setArchived(old, true); let gone = store.newNote(); store.setText(gone, title: "Not needed", body: ""); store.trash(gone); await store.settled(); store.notice = nil
        for (name, page) in [("week", Page.week), ("scheduled", .scheduled), ("review", .review), ("archive", .archive), ("trash", .trash), ("label", .label(store.labels[0].id))] {
            for dark in [false, true] { let nav = Navigator(); nav.show(page); try await render(name + (dark ? "-dark" : ""), dark: dark, size: CGSize(width: 1280, height: 900), nav: nav, RootView().environment(store)) }
        }
        let nav = Navigator(); nav.find(); nav.query = "plan"; try await render("search", nav: nav, RootView().environment(store))
        try await render("rule", size: CGSize(width: 460, height: 330), RuleEditor(rule: store.rules[0], isNew: false, save: { _ in }) {}.environment(store))
    }

    @Test func smallWindows() async throws {
        let store = try await sampleStore(); store.addLabel("home"); store.saveTemplate(Template(name: "Release day", text: "Test the build !h\n  Run it once\nWrite notes tomorrow at 10am")); store.updateSettings { $0.reviewDay = .friday }; await store.settled(); store.notice = nil
        let c = AppContainer()
        try await render("quickadd", size: CGSize(width: 620, height: 110), QuickAddView {}.environment(store))
        try await render("new-label", size: CGSize(width: 560, height: 480), LabelEditor(label: .new, isNew: true) {}.environment(store))
        for (name, view) in [("general", AnyView(GeneralSettings())), ("notifications", AnyView(NotificationSettings())), ("labels", AnyView(LabelSettings())), ("templates", AnyView(TemplateSettings())), ("automation", AnyView(AutomationSettings())), ("shortcuts", AnyView(ShortcutSettings())), ("data", AnyView(DataSettings())), ("about", AnyView(AboutSettings()))] {
            try await render("settings-\(name)", size: CGSize(width: 660, height: 600), view.environment(store).environment(c))
        }
        try await render("help", size: CGSize(width: 640, height: 560), HelpPage(topic: HelpTopic.load()[1]))
    }

    @Test func version3() async throws {
        let store = try await sampleStore(); store.saveTemplate(Template(name: "Release day", text: "Test the build !h\n  Run it once\nWrite notes tomorrow at 10am"))
        store.startTimer(store.board.flatMap(\.open)[0].id); store.add("Water the plants 3 days after done"); store.add("Report last friday of the month at 9am"); await store.settled(); store.notice = nil
        let palette = Navigator(); palette.showsPalette = true
        try await render("palette", nav: palette, RootView().environment(store))
        try await render("weekly", size: CGSize(width: 560, height: 320), WeeklyReview {}.environment(store))
        try await render("template", size: CGSize(width: 560, height: 470), TemplateEditor(template: store.templates[0]) {}.environment(store))
        try await render("time", size: CGSize(width: 360, height: 200), TimeEditor(task: store.board.flatMap(\.open)[0]) {}.environment(store))
        try await render("rule-after", size: CGSize(width: 460, height: 380), RuleEditor(rule: Rule(text: "Water", frequency: .afterDone(days: 3), start: store.today), isNew: false, save: { _ in }) {}.environment(store))
        try await render("rule-weekday", size: CGSize(width: 460, height: 380), RuleEditor(rule: Rule(text: "Report", frequency: .monthlyWeekday(-1, .friday), start: store.today), isNew: false, save: { _ in }) {}.environment(store))
        let insights = try #require(Insights(completed: (0..<30).map { TaskItem(cardID: UUID(), text: "t", doneAt: store.today.adding(days: -$0 * 2).at(TimeOfDay(9)!), originDay: store.today.adding(days: -$0 * 2 - $0 % 3), createdAt: Date()) }, spent: [([], 9000)], labels: [], today: store.today, calendar: .current))
        try await render("insights", size: CGSize(width: 1000, height: 380), InsightCards(insights: insights).padding(20))
    }

    @Test func aiScreens() async throws {
        struct Fake: AIProvider { func models() async throws -> [String] { ["example-model"] }; func answer(system: String, user: String) async throws -> Data { Data() } }
        final class Secrets: SecretStoring, @unchecked Sendable { func read() -> String? { nil }; func save(_: String?) throws {} }
        let store = try await sampleStore(), ai = AIController(store: store, secrets: Secrets()) { _, _ in Fake() }; store.ai = ai
        try await render("settings-ai-off", size: CGSize(width: 660, height: 500), AISettings().environment(store))
        try await ai.connect("k"); await store.settled()
        try await render("settings-ai-on", size: CGSize(width: 660, height: 500), AISettings().environment(store))
        try await render("braindump", size: CGSize(width: 600, height: 400), BrainDumpView {}.environment(store))
    }

    @Test func words() { #expect(WordsField.split("Prod, urgent,, prod\n p0 ") == ["prod", "urgent", "p0"]) }

    @Test func searchMarksEveryWord() {
        let a = SearchMatch.mark("Plan the sprint plan", "plan spr")
        #expect(a.runs.filter { $0.backgroundColor != nil }.count == 3 && String(a.characters) == "Plan the sprint plan")
    }

    @Test func issueLinks() {
        #expect(TaskText.linked("See #42, don't", base: "https://x.test/").runs.compactMap(\.link) == [URL(string: "https://x.test/42")!])
        #expect(TaskText.linked("See #42", base: "").runs.allSatisfy { $0.link == nil })
    }
}
