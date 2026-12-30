import AppKit
import DaykeepDomain
import DaykeepServices
import SwiftUI

/// ⌘K: go anywhere, run any command, or change many tasks at once.
struct CommandPalette: View {
    struct Item: Identifiable { let id: String, title: String, icon: String; var note = "", enabled = true; let run: () -> Void }

    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav
    @State private var query = ""
    @State private var found: [CardWithTasks] = []
    @State private var selected = 0
    /// Where the pointer was when a key was last pressed. Rows that appear under a resting pointer aren't chosen.
    @State private var pointer = NSPoint.zero
    @FocusState private var focused: Bool
    private static let limit = 9

    var body: some View {
        let items = items, chosen = min(selected, max(0, items.count - 1))
        ZStack(alignment: .top) {
            Button(action: close) { Palette.veil.contentShape(.rect) }.buttonStyle(Still()).focusable(false).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    Image(systemName: "command").foregroundStyle(Palette.soft).accessibilityHidden(true)
                    TextField("Command", text: $query, prompt: Text("")).placeholder("Go to, run, or “move left over to tomorrow”", when: query.isEmpty).font(.system(size: 17)).textFieldStyle(.plain).focused($focused)
                        .onSubmit(submit)
                        .onKeyPress(.downArrow) { step(1) }.onKeyPress(.upArrow) { step(-1) }
                        .onExitCommand { close() }
                }.padding(.horizontal, 12).frame(height: 48)
                Palette.line.frame(height: 1)
                if items.isEmpty { Text("Nothing found.").foregroundStyle(Palette.soft).padding(12) }
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    Button { if item.enabled { close(); item.run() } } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.icon).frame(width: 20)
                            Text(item.title).lineLimit(1)
                            Spacer(minLength: 12)
                            Text(item.note).font(.system(size: 14)).foregroundStyle(i == chosen ? Palette.onSelected : Palette.soft).lineLimit(1)
                        }.foregroundStyle(i == chosen ? Palette.onSelected : Palette.ink).padding(.horizontal, 12).frame(minHeight: 38).background(i == chosen ? Palette.selected : .clear, in: .rect(cornerRadius: 8)).contentShape(.rect)
                    }.buttonStyle(.plain).disabled(!item.enabled).onHover { if $0, NSEvent.mouseLocation != pointer { selected = i } }.accessibilityAddTraits(i == chosen ? .isSelected : [])
                }
            }.padding(10).frame(maxWidth: 620).background(Palette.popover, in: .rect(cornerRadius: 14)).overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.line) }
                .shadow(color: .black.opacity(0.25), radius: 30, y: 14).padding(.top, 90).padding(.horizontal, 24).accessibilityAddTraits(.isModal)
        }
        .background { Button("Close", action: close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        .onAppear { focused = true; pointer = NSEvent.mouseLocation }.onChange(of: query) { selected = 0; pointer = NSEvent.mouseLocation }
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(100)); if Task.isCancelled { return }
            let result = words.isEmpty ? [] : await store.search(query)
            if !Task.isCancelled { found = result }
        }
    }

    private var words: [String] { SearchMatch.words(query) }
    private func matches(_ s: String) -> Bool { words.allSatisfy { s.localizedCaseInsensitiveContains($0) } }
    private func close() { nav.showsPalette = false }

    // These read the list again, so they never act on one from before the last letter.
    private func submit() {
        let list = items, i = min(selected, list.count - 1)
        if i >= 0, list[i].enabled { close(); list[i].run() }
    }
    private func step(_ by: Int) -> KeyPress.Result {
        let last = max(0, items.count - 1)
        selected = min(max(min(selected, last) + by, 0), last); pointer = NSEvent.mouseLocation
        return .handled
    }

    private var items: [Item] {
        var out: [Item] = []
        if let c = BulkCommand.parse(query, now: store.clock.now, calendar: store.clock.calendar, labels: store.labels.map(\.name)) {
            let (text, count) = store.describe(c)
            out.append(Item(id: "bulk", title: count == 0 ? "Nothing to change" : text, icon: "bolt", note: count == 0 ? "" : "⌘Z undoes it", enabled: count > 0) { store.run(c) })
        }
        for t in Template.matching(query, in: store.templates).prefix(4) { out.append(Item(id: "t\(t.id)", title: "/\(t.command)", icon: "list.bullet.rectangle", note: "Adds \(t.lines.count) task\(t.lines.count == 1 ? "" : "s") to today") { store.use(t) }) }
        out += AppAction.allCases.filter { $0 != .palette && $0.isAvailable(store) && matches($0.title) }.map { a in Item(id: a.rawValue, title: a == .timer ? store.running == nil ? "Start timer on “\(store.focus.first?.text.prefix(40) ?? "")”" : "Stop the timer" : a.title, icon: a.icon, note: a.hotkey(store.settings)?.name ?? "") { a.run(store, nav) } }
        guard !words.isEmpty else { return Array(out.prefix(Self.limit)) }
        if matches("Trash") { out.append(Item(id: "trash", title: "Trash", icon: "trash") { nav.show(.trash) }) }
        out += store.labels.filter { matches($0.title) }.map { l in Item(id: "l\(l.id)", title: l.title, icon: "tag", note: "Label") { nav.show(.label(l.id)) } }
        for c in found {
            let title = CardTitle.text(c.card, today: store.today)
            if c.card.kind != .day, matches(c.card.title + " " + c.card.body) { out.append(Item(id: "c\(c.id)", title: title.isEmpty ? "Untitled" : title, icon: "rectangle", note: c.card.archived ? "Archive" : "Card") { nav.editing = c.id }) }
            out += (c.open + c.done).filter { matches($0.text) }.prefix(4).map { t in Item(id: "k\(t.id)", title: t.text, icon: t.done ? "checkmark.square" : "square", note: title) { nav.editing = c.id } }
        }
        let asks = store.ai?.isOn == true, typed = query.trimmingCharacters(in: .whitespaces), shown = Array(out.prefix(Self.limit - (asks ? 2 : 1)))
        let ask = asks ? [Item(id: "ask", title: "Ask AI: \(typed)", icon: "wand.and.stars") { nav.openAI(); nav.chat.typed(typed, in: store) }] : []
        return query.hasPrefix("/") ? shown : shown + ask + [Item(id: "add", title: "Add “\(query.trimmingCharacters(in: .whitespaces))” as a task", icon: "plus") { store.add(query) }]
    }
}
