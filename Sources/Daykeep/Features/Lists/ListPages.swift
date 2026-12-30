import DaykeepDomain
import DaykeepServices
import SwiftUI

private struct PageTitle<Trailing: View>: View {
    let title: String
    var note = "", dot: Tone?
    @ViewBuilder let trailing: Trailing
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            if let dot { Dot(color: dot, size: 14).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 } }
            Text(title).font(Heading.page).accessibilityAddTraits(.isHeader)
            Text(note).foregroundStyle(Palette.soft)
            Spacer()
            trailing
        }.frame(minHeight: 40)
    }
}

struct LabelPage: View {
    let id: UUID
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav
    @State private var cards: [CardWithTasks]?

    init(id: UUID, open: @escaping (UUID) -> Void) { self.id = id; self.open = open; _cards = State(initialValue: PageData.shared.first(.label(id))) }

    var body: some View {
        if let l = store.label(id) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    PageTitle(title: l.title, dot: Palette.labelDot(l.color)) { Button("Edit label") { nav.sheet = .label(l) }.buttonStyle(BoxButton()) }
                    AddField(prompt: "Add a task to \(l.title)…") { store.add($0, labelIDs: [id]) }
                    if let cards = cards.map(sorted) {
                        if cards.isEmpty { EmptyPage(title: "No tasks here yet", text: "Add one above, or type @\(l.name) in any task.") }
                        MasonryLayout { ForEach(cards) { c in CardView(item: c) { open(c.id) }.firstColumn(c.card.day == store.today) } }
                    }
                }.page()
            }.task(id: store.revision) { cards = await store.cards(label: id) }
        }
    }

    /// Today, pinned, coming days, notes, then past days. From a day's card only this label's tasks are shown.
    private func sorted(_ all: [CardWithTasks]) -> [CardWithTasks] {
        let mine = all.map { c -> CardWithTasks in
            guard c.card.kind == .day, c.card.laneLabelID != id, !c.card.labelIDs.contains(id) else { return c }
            let own = Set(c.tasks.filter { $0.labelIDs.contains(id) }.map(\.id)), above = Set(c.tasks.filter { own.contains($0.id) }.compactMap(\.parentID))
            var c = c; c.tasks = c.tasks.filter { own.contains($0.id) || above.contains($0.id) || $0.parentID.map(own.contains) ?? false }; c.card.body = ""; return c
        }
        let s = BoardSections(mine, today: store.today, waiting: store.waiting), known = Set((s.today + s.pinned + s.upcoming + s.others + s.earlier).map(\.id)), rest = s.others + mine.filter { !known.contains($0.id) }
        return s.today + s.pinned + s.upcoming + rest.filter { $0.card.day == nil } + (s.earlier + rest.filter { $0.card.day != nil }).sorted { $0.card.day! > $1.card.day! }
    }
}

private let grid = [GridItem(.adaptive(minimum: 250, maximum: 400), spacing: 16, alignment: .top)]

struct ArchivePage: View {
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var cards: [CardWithTasks]?

    init(open: @escaping (UUID) -> Void) { self.open = open; _cards = State(initialValue: PageData.shared.first(.archive)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageTitle(title: "Archive", note: cards?.isEmpty == false ? "Finished days move here by themselves." : "") { KeepMenu(archive: true) }
                if cards?.isEmpty == true { EmptyPage(title: "Nothing archived", text: store.settings.archiveAfterDays == 0 ? "Archive a card and it moves here." : "Finished days move here by themselves after \(DayFormat.age(days: store.settings.archiveAfterDays)).") }
                LazyVGrid(columns: grid, alignment: .leading, spacing: 16) { ForEach(cards ?? []) { c in ArchivedCard(item: c) { open(c.id) }.onAppear { if c.id == cards?.last?.id { more() } } } }
            }.page()
        }.task(id: store.revision) { cards = await store.archive(offset: 0) }
    }

    private func more() {
        guard let now = cards, now.count % 60 == 0 else { return }
        Task { let next = await store.archive(offset: now.count); cards = now + next.filter { n in !now.contains { $0.id == n.id } } }
    }
}

private struct ArchivedCard: View {
    let item: CardWithTasks
    let open: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        CardPreview(item: item, note: item.done.isEmpty ? "" : "\(item.done.count) done") {
            if hovering || focused { WordButton("Put back on Board") { store.setArchived(item.id, false) }; Spacer(minLength: 0); WordButton("Delete") { store.trash(item.id) } }
        }.onHover { hovering = $0 }.keyboardFocus($focused).onTapGesture(perform: open).contextMenu { CardActions(item: item, open: open) }.accessibilityAction(named: "Open", open).accessibilityActions { CardActions(item: item, open: open) }
    }
}

/// How long cards stay in Archive or Trash.
struct KeepMenu: View {
    let archive: Bool
    var worded = true
    @Environment(DaykeepStore.self) private var store

    private static func name(_ d: Int) -> String { d == 0 ? "Never" : d % 365 == 0 ? d == 365 ? "After a year" : "After \(d / 365) years" : "After \(DayFormat.age(days: d))" }

    var body: some View {
        let key: WritableKeyPath<AppSettings, Int> & Sendable = archive ? \.archiveDays : \.trashDays, now = store.settings[keyPath: key], usual = archive ? [30, 90, 365, 730] : [1, 7, 30, 90]
        HStack(spacing: 6) {
            if worded { Text("Delete").foregroundStyle(Palette.soft) }
            PopUp(title: archive ? "Delete old finished days" : "Delete cards in Trash", selection: store.setting(key), options: ((usual + (now == 0 || usual.contains(now) ? [] : [now])).sorted() + [0]).map { ($0, worded ? Self.name($0).lowercased() : Self.name($0)) })
        }.help(archive ? "Older finished days move to Trash" : "Cards that have been in Trash this long are deleted for good")
    }
}

struct TrashPage: View {
    @Environment(DaykeepStore.self) private var store
    @State private var cards: [CardWithTasks]?
    /// The cards waiting for "Are you sure?".
    @State private var deleting: [CardWithTasks] = []

    init() { _cards = State(initialValue: PageData.shared.first(.trash)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageTitle(title: "Trash") { KeepMenu(archive: false); if let cards, !cards.isEmpty { Button("Empty Trash") { deleting = cards }.buttonStyle(BoxButton()) } }
                if cards?.isEmpty == true { EmptyPage(title: "Trash is empty", text: store.settings.trashDays == 0 ? "Cards you delete stay here until you empty it." : "Cards you delete stay here for \(DayFormat.age(days: store.settings.trashDays)).") }
                LazyVGrid(columns: grid, alignment: .leading, spacing: 16) {
                    ForEach(cards ?? []) { c in
                        CardPreview(item: c, note: left(c)) { WordButton("Restore", strong: true) { store.restore(c.id) }; WordButton("Delete forever", danger: true) { deleting = [c] } }
                    }
                }
            }.page()
        }
        .task(id: store.revision) { cards = await store.trashed() }
        .alert(deleting.count == 1 ? "Delete “\(CardTitle.text(deleting[0].card, today: store.today).isEmpty ? "this card" : CardTitle.text(deleting[0].card, today: store.today))” forever?" : "Delete all \(deleting.count) cards forever?", isPresented: Binding { !deleting.isEmpty } set: { if !$0 { deleting = [] } }) {
            Button("Delete Forever", role: .destructive) { store.purge(deleting.map(\.id)) }
            Button("Cancel", role: .cancel) {}
        } message: { Text(deleting.count == 1 ? "It won’t be in Trash any more." : "They won’t be in Trash any more.") }
    }

    private func left(_ c: CardWithTasks) -> String {
        guard store.settings.trashDays > 0 else { return c.card.trashedAt.map { "Deleted \(DayFormat.relative(LocalDate($0, calendar: store.clock.calendar), today: store.today))" } ?? "" }
        let days = max(0, store.settings.trashDays - Int(store.clock.now.timeIntervalSince(c.card.trashedAt ?? store.clock.now) / 86_400))
        return days == 0 ? "Last day" : "\(DayFormat.age(days: days)) left"
    }
}

/// A card that can't be changed: in Archive, Trash and search results.
struct CardPreview<Footer: View>: View {
    let item: CardWithTasks, note: String
    var match = "", hasFooter = true
    @ViewBuilder let footer: Footer
    @Environment(DaykeepStore.self) private var store
    private static var limit: Int { 8 }

    var body: some View {
        let tasks = item.open + item.done, title = CardTitle.text(item.card, today: store.today)
        KeepCard(fill: item.card.color ?? .white, hasFooter: hasFooter) {
            VStack(alignment: .leading, spacing: 0) {
                CardHead(title: title.isEmpty ? "Untitled" : title, label: store.label(item.card.laneLabelID)) { Text(note) }
                if !item.card.body.isEmpty { MarkedText(item.card.body, match).lineLimit(10).lineSpacing(3).padding(.bottom, 8) }
                ForEach(tasks.prefix(Self.limit)) { t in
                    HStack(alignment: .top, spacing: 12) {
                        CheckMark(on: t.done).accessibilityLabel(t.done ? "Done" : "Not done")
                        MarkedText(t.text, match).strikethrough(t.done).foregroundStyle(t.done ? Palette.soft : Palette.ink).font(.system(size: 16)).fixedSize(horizontal: false, vertical: true)
                    }.padding(.vertical, 7).padding(.leading, t.parentID == nil ? 0 : 30).accessibilityElement(children: .combine)
                }
                if tasks.count > Self.limit { Text("\(tasks.count - Self.limit) more").note().padding(.vertical, 5) }
            }
        } footer: { footer }.accessibilityElement(children: .contain)
    }
}

enum SearchMatch {
    static func words(_ q: String) -> [String] { q.split(whereSeparator: \.isWhitespace).map(String.init) }
    static func hits(_ text: String, _ q: String) -> Bool { words(q).contains { text.localizedCaseInsensitiveContains($0) } }

    /// The text with every searched word marked.
    static func mark(_ text: String, _ q: String, in e: EnvironmentValues) -> AttributedString {
        var out = AttributedString(text)
        let back = Palette.selected.resolve(in: e), ink = Palette.onSelected.resolve(in: e)
        for w in words(q) {
            var from = out.startIndex
            while let r = out[from...].range(of: w, options: [.caseInsensitive, .diacriticInsensitive]) { out[r].backgroundColor = back; out[r].foregroundColor = ink; from = r.upperBound }
        }
        return out
    }
}

/// Text with the searched words marked, in the colours of the theme.
struct MarkedText: View {
    let text: String, query: String
    @Environment(\.self) private var environment
    init(_ text: String, _ query: String) { self.text = text; self.query = query }
    var body: some View { Text(SearchMatch.mark(text, query, in: environment)) }
}

/// Replaces the page while searching. Archive is included.
struct SearchPage: View {
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav
    @State private var found: [CardWithTasks] = []
    @State private var searched = ""
    @FocusState private var focused: Bool
    private struct Key: Equatable { let query: String, revision: Int }
    private struct Hit: Identifiable { let task: TaskItem, card: Card; var id: UUID { task.id } }

    var body: some View {
        @Bindable var nav = nav
        let live = found.filter { !$0.card.archived }, old = found.filter(\.card.archived)
        let tasks = hits(live), cards = live.filter { c in c.card.kind != .day || SearchMatch.hits(c.card.title + " " + c.card.body, searched) }, archived = hits(old), archivedCards = old.filter { c in !archived.contains { $0.card.id == c.id } }
        let count = tasks.count + cards.count + archived.count + archivedCards.count
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        Image(systemName: "magnifyingglass").accessibilityHidden(true)
                        TextField("Search", text: $nav.query, prompt: Text("")).placeholder("Search tasks and cards", when: nav.query.isEmpty).font(.system(size: 16)).focused($focused).onExitCommand { nav.stopSearching() }
                    }.modifier(FieldBox(focused: focused))
                    Text(searched.isEmpty || count == 0 ? " " : "\(count) result\(count == 1 ? "" : "s"), archive included").note().padding(.horizontal, 18)
                }.frame(maxWidth: 600)
                Spacer()
                Button("Close search") { nav.stopSearching() }.buttonStyle(RoomStyle(height: 48)).keyboardShortcut(.cancelAction).fixedSize()
            }.padding(EdgeInsets(top: 24, leading: 28, bottom: 0, trailing: 40))
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if !searched.isEmpty, count == 0 { EmptyPage(title: "Nothing found for “\(searched)”", text: "Check the spelling, or try one word.") }
                    if !tasks.isEmpty { section("Tasks") { ForEach(tasks) { row($0) } } }
                    if !cards.isEmpty {
                        section("Cards") {
                            LazyVGrid(columns: grid, alignment: .leading, spacing: 16) { ForEach(cards) { c in CardPreview(item: c, note: c.tasks.isEmpty ? "" : "\(c.tasks.count) task\(c.tasks.count == 1 ? "" : "s")", match: searched, hasFooter: false) {}.onTapGesture { open(c.id) }.accessibilityAddTraits(.isButton).accessibilityAction { open(c.id) } } }.padding(.top, 8)
                        }
                    }
                    if !archived.isEmpty || !archivedCards.isEmpty {
                        section("Archive") {
                            ForEach(archived) { row($0) }
                            ForEach(archivedCards) { c in Button { open(c.id) } label: { HStack { MarkedText(CardTitle.text(c.card, today: store.today), searched); Spacer() }.frame(minHeight: 40).contentShape(.rect) }.buttonStyle(.plain) }
                        }
                    }
                }.padding(EdgeInsets(top: 12, leading: 28, bottom: 48, trailing: 40)).frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .onAppear { focused = true }.onChange(of: nav.searchFocus) { focused = true }
        .task(id: Key(query: nav.query, revision: store.revision)) {
            // Wait for a pause in typing before searching.
            try? await Task.sleep(for: .milliseconds(120)); if Task.isCancelled { return }
            let q = nav.query.trimmingCharacters(in: .whitespaces), result = q.isEmpty ? [] : await store.search(q)
            if !Task.isCancelled { found = result; searched = q }
        }
    }

    private func hits(_ cards: [CardWithTasks]) -> [Hit] { cards.flatMap { c in (c.open + c.done).filter { SearchMatch.hits($0.text, searched) }.map { Hit(task: $0, card: c.card) } } }

    private func section(_ title: String, @ViewBuilder _ rows: () -> some View) -> some View { VStack(alignment: .leading, spacing: 0) { Text(title).font(Heading.day).padding(.bottom, 4).accessibilityAddTraits(.isHeader); rows() }.frame(maxWidth: 760, alignment: .leading) }

    private func row(_ h: Hit) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Checkbox(task: h.task).padding(.top, 1)
            Button { open(h.card.id) } label: {
                HStack(alignment: .firstTextBaseline) {
                    MarkedText(h.task.text, searched).font(.system(size: 16)).strikethrough(h.task.done).foregroundStyle(h.task.done ? Palette.soft : Palette.ink).multilineTextAlignment(.leading)
                    Spacer(minLength: 12)
                    Text([CardTitle.text(h.card, today: store.today), store.label(h.card.laneLabelID ?? h.task.labelIDs.first)?.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")).note().lineLimit(1)
                }.contentShape(.rect)
            }.buttonStyle(.plain)
        }.padding(.vertical, 8)
    }
}
