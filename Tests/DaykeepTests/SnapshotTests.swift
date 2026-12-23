import AppKit
import DaykeepDomain
import SwiftUI
import Testing
@testable import Daykeep
@testable import DaykeepServices

/// Draws real screens in a window that is never shown. Set DAYKEEP_SNAPSHOTS to a folder to keep the pictures.
@MainActor func render(_ name: String, dark: Bool = false, size: CGSize = CGSize(width: 1100, height: 760), _ view: some View) async throws {
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).background(Palette.background))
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
        let store = try await sampleStore()
        try await render("board", BoardView { _ in }.environment(store))
        try await render("board-dark", dark: true, BoardView { _ in }.environment(store))
    }

    @Test func editor() async throws {
        let store = try await sampleStore(), id = try #require(store.board.first { $0.card.day == store.today }).id
        try await render("editor", size: CGSize(width: 560, height: 520), CardEditor(id: id) {}.environment(store))
    }

    @Test func reminders() async throws {
        let store = try await sampleStore(); store.add("Standup every weekday at 10:25am @work"); store.add("Rent every month on 31"); await store.settled(); store.notice = nil
        try await render("reminders", size: CGSize(width: 800, height: 420), RemindersView { _ in }.environment(store))
        try await render("repeating", size: CGSize(width: 800, height: 420), RepeatingView().environment(store))
        try await render("rule", size: CGSize(width: 460, height: 380), RuleEditor(rule: store.rules[0]) {}.environment(store))
    }

    @Test func week() async throws {
        let store = try await sampleStore(); store.add("Standup every weekday at 10:25am @work"); await store.settled(); store.notice = nil
        try await render("week", WeekView { _ in }.environment(store))
        try await render("focus", size: CGSize(width: 380, height: 260), FocusPanel { _ in }.environment(store))
        try await render("standup", size: CGSize(width: 400, height: 380), StandupPanel().environment(store))
    }

    @Test func window() async throws {
        let store = try await sampleStore()
        try await render("window", RootView().environment(store).environment(Navigator()))
        try await render("quickadd", size: CGSize(width: 560, height: 120), QuickAddView {}.environment(store))
        let c = AppContainer()
        for (name, view) in [("general", AnyView(GeneralSettings())), ("notifications", AnyView(NotificationSettings())), ("shortcuts", AnyView(ShortcutSettings())), ("data", AnyView(DataSettings()))] {
            try await render("settings-\(name)", size: CGSize(width: 520, height: 380), view.environment(store).environment(c))
        }
    }

    @Test func aiScreens() async throws {
        struct Fake: AIProvider { func models() async throws -> [String] { ["example-model"] }; func answer(system: String, user: String) async throws -> Data { Data() } }
        final class Secrets: SecretStoring, @unchecked Sendable { func read() -> String? { nil }; func save(_: String?) throws {} }
        let store = try await sampleStore(), ai = AIController(store: store, secrets: Secrets()) { _, _ in Fake() }; store.ai = ai
        try await render("settings-ai-off", size: CGSize(width: 520, height: 400), AISettings().environment(store))
        try await ai.connect("k"); await store.settled()
        try await render("settings-ai-on", size: CGSize(width: 520, height: 400), AISettings().environment(store))
        try await render("braindump", size: CGSize(width: 520, height: 400), BrainDumpView {}.environment(store))
    }

    @Test func design() async throws {
        let store = try await sampleStore(); store.add("Demo for the client @work"); store.add("Standup every weekday at 10:25am @work"); store.add("Gym at 9pm @home"); await store.settled(); store.notice = nil
        try await render("week2", WeekView { _ in }.environment(store)); try await render("week2-dark", dark: true, WeekView { _ in }.environment(store))
        try await render("board2-dark", dark: true, BoardView { _ in }.environment(store))
        try await render("help", size: CGSize(width: 640, height: 560), HelpPage(topic: HelpTopic.load()[1]))
        try await render("about", size: CGSize(width: 520, height: 300), AboutSettings())
    }

    @Test func words() { #expect(WordsField.split("Prod, urgent,, prod\n p0 ") == ["prod", "urgent", "p0"]) }

    @Test func lanes() async throws {
        let store = try await sampleStore(); store.add("Demo for the client @work"); store.add("Gym at 9pm @home"); store.add("Groceries @home tomorrow"); await store.settled(); store.notice = nil
        try await render("lanes", BoardView { _ in }.environment(store))
        try await render("week-lanes", WeekView { _ in }.environment(store))
        try await render("label", size: CGSize(width: 420, height: 400), LabelEditor(label: store.labels[0], isNew: false) {}.environment(store))
        try await render("settings-labels", size: CGSize(width: 520, height: 380), LabelSettings().environment(store))
        try await render("settings-automation", size: CGSize(width: 520, height: 460), AutomationSettings().environment(store))
    }

    @Test func issueLinks() {
        #expect(TaskText.linked("See #42, don't", base: "https://x.test/").runs.compactMap(\.link) == [URL(string: "https://x.test/42")!])
        #expect(TaskText.linked("See #42", base: "").runs.allSatisfy { $0.link == nil })
    }
}
