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
    // Twice as sharp, for the README.
    if ProcessInfo.processInfo.environment["DAYKEEP_SHARP"] != nil, let sharp = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(host.bounds.width) * 2, pixelsHigh: Int(host.bounds.height) * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0), let dir = ProcessInfo.processInfo.environment["DAYKEEP_SNAPSHOTS"] {
        sharp.size = host.bounds.size; host.cacheDisplay(in: host.bounds, to: sharp); try sharp.representation(using: .png, properties: [:])?.write(to: URL(filePath: dir).appending(path: "\(name).png")); return
    }
    if let dir = ProcessInfo.processInfo.environment["DAYKEEP_SNAPSHOTS"] { try bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: dir).appending(path: "\(name).png")) }
}

/// Waits for the stand-in's answer, however busy the Mac is.
@MainActor func answered(_ chat: AIChat) async throws { for _ in 0..<400 where chat.waiting { try await Task.sleep(for: .milliseconds(10)) } }

/// Real time, so "today" on screen is today.
@MainActor func sampleStore() async throws -> DaykeepStore {
    let store = DaykeepStore(repository: try SQLiteRepository(url: nil)); store.start(); await store.settled()
    let t = store.today
    for s in ["Fix the invoice rounding bug #204 !h at 11:55pm", "Waiting on Priya for API keys", "Don't forget Sam's gift @home", "Update docs for the setup guide", "Standup notes"] { store.add(s) }
    for (s, d) in [("Send invoice to vendor", -1), ("Review PR #205 !h", -3), ("Clean up old branches", -3)] { store.add(s, on: t.adding(days: d)) }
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

    @Test func lateAndEarlier() async throws {
        let store = try await sampleStore(), t = store.today
        for (s, d) in [("Set up the new laptop @work", -1), ("Pay the gas bill !h @home", -1), ("Update the help page @work", -2)] { store.add(s, on: t.adding(days: d)) }; await store.settled()
        for x in store.backlog.flatMap(\.tasks) where !x.labelIDs.isEmpty { store.toggle(x.id) }
        store.add("Send the standup notes every day at 11:58pm @work"); store.add("Call the bank"); await store.settled()
        for x in store.board.flatMap(\.open) where ["Send the standup notes", "Call the bank"].contains(x.text) { store.setReminder(x.id, at: t.at(TimeOfDay(0, 1)!)) }; await store.settled(); store.notice = nil
        #expect(store.board.flatMap(\.open).filter { store.isLate($0, on: t) }.count == 2)
        for dark in [false, true] { let nav = Navigator(); nav.showsEarlier = true; try await render("late" + (dark ? "-dark" : ""), dark: dark, size: CGSize(width: 1280, height: 1000), nav: nav, RootView().environment(store)) }
        try await render("late-small", size: CGSize(width: 700, height: 900), RootView().environment(store))
    }

    @Test func emptyPages() async throws {
        let store = DaykeepStore(repository: try SQLiteRepository(url: nil)); store.start(); await store.settled()
        for (name, page) in [("board", Page.board), ("week", .week), ("scheduled", .scheduled), ("review", .review), ("archive", .archive), ("trash", .trash)] {
            let nav = Navigator(); nav.show(page); try await render("empty-\(name)", nav: nav, RootView().environment(store))
        }
    }

    @Test func unreadable() async throws {
        let file = URL(filePath: "/tmp/daykeep.sqlite"), backup = BackupFile(url: file, day: LocalDate("2026-12-28")!, isWeekly: false, saved: Date(timeIntervalSinceNow: -86400))
        for (name, b) in [("", backup), ("-no-backup", nil)] { for dark in [false, true] { try await render("unreadable" + name + (dark ? "-dark" : ""), dark: dark, size: CGSize(width: 700, height: 500), UnreadableData(problem: .init(file: file, reason: "The file is damaged.", backup: b)).environment(AppContainer())) } }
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
        for dark in [false, true] {
            let end = dark ? "-dark" : ""
            try await render("new-label" + end, dark: dark, size: CGSize(width: 440, height: 460), LabelEditor(label: TaskLabel(name: "Garden", color: .mint, countsAsWork: false, keywords: ["plants", "seeds", "lawn"]), isNew: true) {}.environment(store))
            try await render("template" + end, dark: dark, size: CGSize(width: 520, height: 470), TemplateEditor(template: store.templates[0]) {}.environment(store))
        }
        for (name, view) in [("general", AnyView(GeneralSettings())), ("notifications", AnyView(NotificationSettings())), ("labels", AnyView(LabelSettings())), ("templates", AnyView(TemplateSettings())), ("automation", AnyView(AutomationSettings())), ("shortcuts", AnyView(ShortcutSettings())), ("data", AnyView(DataSettings())), ("about", AnyView(AboutSettings()))] {
            for dark in [false, true] { try await render("settings-\(name)" + (dark ? "-dark" : ""), dark: dark, size: CGSize(width: 660, height: 600), view.background(Palette.settings).environment(\.rowHeight, 44).environment(\.inSettings, true).environment(store).environment(c)) }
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
        let once = try #require(store.board.flatMap(\.open).first { $0.remindAt != nil })
        for dark in [false, true] {
            func rule(_ t: String, _ f: Rule.Frequency) -> some View { RuleEditor(rule: Rule(text: t, frequency: f, time: TimeOfDay(10), start: store.today), isNew: false, save: { _ in }, delete: {}) {} }
            let all = HStack(alignment: .top, spacing: 50) { VStack(spacing: 50) { rule("Send the weekly numbers", .weekly([.friday])); ReminderEditor(task: once) {} }; VStack(spacing: 50) { rule("Water the plants on the balcony and the ones by the kitchen window", .afterDone(days: 3)); rule("Report", .monthlyWeekday(-1, .friday)) } }
            try await render("edit" + (dark ? "-dark" : ""), dark: dark, size: CGSize(width: 860, height: 700), all.environment(store))
        }
        let insights = try #require(Insights(completed: (0..<30).map { TaskItem(cardID: UUID(), text: "t", doneAt: store.today.adding(days: -$0 * 2).at(TimeOfDay(9)!), originDay: store.today.adding(days: -$0 * 2 - $0 % 3), createdAt: Date()) }, spent: [([], 9000)], labels: [], today: store.today, calendar: .current))
        try await render("insights", size: CGSize(width: 1000, height: 380), InsightCards(insights: insights).padding(20))
    }

    @Test func narrow() async throws {
        let store = try await sampleStore(); store.add("Standup every weekday at 10:25am @work"); store.add("A task with quite a long name that has to wrap at least once !h at 11pm @home"); await store.settled(); let gone = store.newNote(); store.setText(gone, title: "Not needed", body: ""); store.trash(gone); await store.settled(); store.notice = nil
        for (name, page) in [("board", Page.board), ("week", .week), ("scheduled", .scheduled), ("review", .review), ("trash", .trash), ("label", .label(store.labels[0].id))] { let nav = Navigator(); nav.show(page); try await render("narrow-" + name, size: CGSize(width: 700, height: 900), nav: nav, RootView().environment(store)) }
        let card = Navigator(); card.editing = store.board.first { $0.tasks.count > 1 }?.id; try await render("narrow-card", size: CGSize(width: 700, height: 700), nav: card, RootView().environment(store))
        let find = Navigator(); find.find(); find.query = "name"; try await render("narrow-search", size: CGSize(width: 700, height: 700), nav: find, RootView().environment(store))
    }

    struct FakeChat: AIProvider { func models() async throws -> [String] { ["example-model"] }; func answer(system: String, user: String, shape: AIShape) async throws -> Data {
        if user.hasSuffix("fail") { throw AIError.offline }; if user.hasSuffix("wait") { try await Task.sleep(for: .seconds(60)) }
        if system.contains("standup") && user.contains("Not done yet") { return Data(#"{"done":"Yesterday I sent the test build and got back to Leo about the budget.","next":"Today I’m fixing the rounding bug, then updating the setup guide.","blocked":"I’m blocked on the API keys. They’re waiting for Priya."}"#.utf8) }
        if user.hasSuffix("what are my tasks?") { return Data(#"{"actions":[],"needs":"today","reply":"I can’t see any of your tasks. Show me today’s and I’ll list them."}"#.utf8) }
        return Data((user.hasPrefix("call about") ? #"{"tasks":[{"text":"Call about Sunday"},{"text":"Fix the export button","priority":"high","label":"work"},{"text":"Ask for the slides","date":"2099-01-01","label":"work","time":"14:00","repeat":"every friday"}]}"# : #"{"reply":"I’d move two tasks to Friday and drop the third.","actions":[{"action":"priority","tasks":[1,2],"priority":"high"},{"action":"delete","tasks":[3]}]}"#).utf8)
    } }
    final class NoSecrets: SecretStoring, @unchecked Sendable { func read() -> String? { nil }; func save(_: String?) throws {} }

    @Test func chatMoments() async throws {
        let store = try await sampleStore(), ai = AIController(store: store, secrets: NoSecrets()) { _ in FakeChat() }; store.ai = ai
        try await ai.connect("sk-ant-k"); await store.settled(); store.updateLabel(TaskLabel(name: "work", color: .fog)); await store.settled()
        // The four moments of chat/CHAT.md, in light and in every dark theme.
        for theme in [nil] + AppSettings.DarkTheme.allCases.map(Optional.some) {
            if let theme { DarkChoice.shared.theme = theme; store.updateSettings { $0.darkTheme = theme }; await store.settled() }
            for (name, text, kind) in [("1start", "", AIChat.Kind.ask), ("2working", "wait", .ask), ("3answer", "how do I say this in standup?", .ask), ("4changes", "call about sunday\nexport button is broken again, ask for the slides by friday 3pm", .brainDump)] {
                let n = Navigator(); n.openAI(); if kind == .brainDump { n.chat.dumping = true }; if !text.isEmpty { n.chat.draft = text; n.chat.send(store); if name != "2working" { try await answered(n.chat) } }
                try await render("chat-\(theme?.rawValue ?? "light")-\(name)", dark: theme != nil, size: CGSize(width: 1360, height: 860), nav: n, RootView().environment(store)); n.chat.stop()
            }
        }
        DarkChoice.shared.theme = .night
        // A long pasted message folds, and an error is one sentence with Try again.
        for dark in [false, true] {
            let n = Navigator(); n.openAI(); n.chat.draft = (1...12).map { "line \($0) of my pasted notes" }.joined(separator: "\n") + "\nfail"; n.chat.send(store); try await answered(n.chat)
            try await render("chat-long" + (dark ? "-dark" : ""), dark: dark, size: CGSize(width: 1360, height: 860), nav: n, RootView().environment(store))
        }
    }

    @Test func aiScreens() async throws {
        let store = try await sampleStore(), ai = AIController(store: store, secrets: NoSecrets()) { _ in FakeChat() }; store.ai = ai
        try await render("settings-ai-off", size: CGSize(width: 660, height: 500), AISettings().environment(store))
        try await ai.connect("sk-ant-k"); await store.settled()
        try await render("settings-ai-on", size: CGSize(width: 660, height: 500), AISettings().environment(store))
        store.updateSettings { $0.theme = .light }; await store.settled()
        try await render("settings-general-light", size: CGSize(width: 660, height: 500), GeneralSettings().environment(store).environment(\.inSettings, true))
        store.updateLabel(TaskLabel(name: "work", color: .fog)); await store.settled()
        // The panel: empty, with answers, waiting, failed, and in every width.
        for dark in [false, true] {
            let end = dark ? "-dark" : "", nav = Navigator(); nav.openAI(); try await render("ai-empty" + end, dark: dark, size: CGSize(width: 1360, height: 860), nav: nav, RootView().environment(store))
            nav.chat.ask("call about sunday\nexport button is broken again, urgent\nask for the slides by friday 3pm", .brainDump, in: store); try await answered(nav.chat)
            #expect(nav.chat.messages.last?.rows.count == 3)
            nav.chat.ask("Move the first two to Friday and drop the docs task", in: store); try await answered(nav.chat); #expect(nav.chat.messages.last?.rows.count == 3)
            try await render("ai-chat" + end, dark: dark, size: CGSize(width: 1360, height: 860), nav: nav, RootView().environment(store))
            for (name, words) in [("standup", "how do I say this in standup?"), ("task", "move the dentist to monday, and the sprint too")] { let n = Navigator(); n.openAI(); n.chat.draft = words; try await render("ai-tags-" + name + end, dark: dark, size: CGSize(width: 1360, height: 860), nav: n, RootView().environment(store)) }
            let none = Navigator(); none.openAI(); none.chat.remove(.today); none.chat.ask("what are my tasks?", in: store); try await answered(none.chat); #expect(none.chat.messages.last?.needs == .today)
            try await render("ai-tags-none" + end, dark: dark, size: CGSize(width: 1360, height: 860), nav: none, RootView().environment(store))
            try await render("ai-tags-window" + end, dark: dark, size: CGSize(width: 300, height: 290), TagDetails(tag: .today).environment(store))
            nav.chat.ask("fail", in: store); try await answered(nav.chat); #expect(nav.chat.messages.last?.from == .problem)
            if !dark { try await render("ai-failed", size: CGSize(width: 1000, height: 700), nav: nav, RootView().environment(store)) }
        }
        let nav = Navigator(); nav.openAI(); nav.chat.ask("wait", in: store); try await render("ai-waiting", size: CGSize(width: 700, height: 700), nav: nav, RootView().environment(store)); #expect(nav.chat.waiting); nav.chat.stop(); #expect(nav.chat.draft == "wait")
    }

    @Test func cardColours() async throws {
        let store = try await sampleStore(); store.addLabel("home"); await store.settled()
        func t(_ s: String, _ p: Priority, done: Bool = false) -> TaskItem { TaskItem(cardID: UUID(), text: s, doneAt: done ? Date() : nil, priority: p, priorityIsManual: true, labelIDs: [store.labels[0].id], remindAt: Date().addingTimeInterval(9000), originDay: store.today, createdAt: Date()) }
        let all = VStack(spacing: 12) {
            ForEach(0..<4) { r in HStack(alignment: .top, spacing: 12) { ForEach(CardColor.choices[(r * 3)..<(r * 3 + 3)], id: \.self) { c in
                CardView(item: CardWithTasks(Card(kind: .note, title: c.name, color: c, createdAt: Date()), [t("High", .high), t("Low", .low), t("Finished", .mid, done: true)])) {}
            } } }
        }.padding(20)
        for dark in [false, true] { try await render("colours" + (dark ? "-dark" : ""), dark: dark, size: CGSize(width: 1000, height: 880), all.environment(store)) }
    }

    @Test func taskMenu() async throws {
        let store = try await sampleStore(), t = try #require(store.board.flatMap(\.open).first { $0.remindAt != nil })
        for dark in [false, true] { try await render("task-menu" + (dark ? "-dark" : ""), dark: dark, size: CGSize(width: 300, height: 620), VStack(alignment: .leading) { TaskMenu(task: t, day: store.today, edit: {}) { _ in } }.padding(20).environment(store)) }
    }

    @Test func todayPanel() async throws {
        let store = try await sampleStore(), c = AppContainer()
        for dark in [false, true] { try await render("today-panel" + (dark ? "-dark" : ""), dark: dark, size: CGSize(width: 380, height: 460), TodayPanelView(room: 400, container: c) {}.padding(20).environment(store)) }
    }

    @Test func popovers() async throws {
        let store = try await sampleStore(), t = try #require(store.board.flatMap(\.open).first { $0.remindAt != nil })
        store.startTimer(t.id); await store.settled(); store.stopTimer(); await store.settled()
        for dark in [false, true] {
            let all = HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 16) { ForEach([TaskPopover.reminder, .step]) { TaskPopoverView(kind: $0, task: t, day: store.today) {} } }
                VStack(spacing: 16) { TaskPopoverView(kind: .time, task: t, day: store.today) {}; ColorSwatches(selected: .mint, dots: false) { _ in }.popoverSurface(padding: 18); FocusPanel { _ in } }
            }
            try await render("popovers" + (dark ? "-dark" : ""), dark: dark, size: CGSize(width: 760, height: 620), all.environment(store))
        }
    }

    @Test func words() { #expect(WordsField.split("Prod, urgent,, prod\n p0 ") == ["prod", "urgent", "p0"]) }

    @Test func searchMarksEveryWord() {
        let a = SearchMatch.mark("Plan the sprint plan", "plan spr", in: EnvironmentValues())
        #expect(a.runs.filter { $0.backgroundColor != nil }.count == 3 && String(a.characters) == "Plan the sprint plan")
    }

}
