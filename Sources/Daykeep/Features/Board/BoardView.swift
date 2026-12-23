import DaykeepDomain
import DaykeepServices
import SwiftUI

struct CardGrid: View {
    let cards: [CardWithTasks]
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        MasonryLayout {
            ForEach(cards) { item in
                CardView(item: item) { open(item.id) }
                    .draggable(item.id.uuidString)
                    .dropDestination(for: String.self) { ids, _ in
                        guard let id = ids.first.flatMap(UUID.init(uuidString:)), cards.contains(where: { $0.id == id }) else { return false }
                        store.reorderCard(id, before: item.id)
                        return true
                    }
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
            }
        }.animation(.snappy(duration: 0.2), value: cards.map(\.id))
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View { Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8) }
}

struct BoardView: View {
    var composerFocus = 0
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        let s = BoardSections(store.board, today: store.today)
        ScrollView {
            VStack(spacing: 14) {
                composer
                if let s = store.suggestion { SuggestionBanner(suggestion: s) }
                if !store.stale.isEmpty { StaleBanner(tasks: store.stale) }
                if !s.pinned.isEmpty { SectionTitle(text: "Pinned"); CardGrid(cards: s.pinned, open: open) }
                if !s.today.isEmpty { CardGrid(cards: s.today, open: open) }
                else if store.isReady { ContentUnavailableView("Nothing planned for today", systemImage: "sun.max", description: Text("Add your first task above.")).frame(height: 170) }
                if !store.backlog.isEmpty { BacklogView(groups: store.backlog, open: open) }
                if !s.others.isEmpty { SectionTitle(text: "Others"); CardGrid(cards: s.others, open: open) }
                if !s.upcoming.isEmpty { SectionTitle(text: "Upcoming"); CardGrid(cards: s.upcoming, open: open) }
            }.padding(20).frame(maxWidth: 1240).frame(maxWidth: .infinity)
        }
    }

    private var composer: some View {
        HStack(alignment: .firstTextBaseline) {
            AddField(prompt: "Add a task for today…  try “Review PR #1771 !h at 4pm”", focusTrigger: composerFocus) { store.add($0) }.font(.title3)
            IconButton(title: "New card", icon: "square.and.pencil") { open(store.newNote()) }
        }
        .padding(14).background(Palette.background, in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.line) }.shadow(color: .black.opacity(0.08), radius: 4, y: 1).frame(maxWidth: 640)
    }
}

/// Archive, Trash and search results: anything that loads its own cards.
struct CardListView: View {
    enum Source: Equatable { case archive, trash, search(String), label(UUID) }
    let source: Source
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var cards: [CardWithTasks] = []
    @State private var loaded = false
    private struct Key: Equatable { let source: Source, revision: Int }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if source == .trash {
                    HStack {
                        Text("Cards in Trash are deleted after 7 days.").foregroundStyle(.secondary)
                        if !cards.isEmpty { Button("Empty Trash") { store.purge(cards.map(\.id)) } }
                    }
                }
                if case .label(let id) = source, let l = store.label(id) { AddField(prompt: "Add a task to \(l.name)") { store.add($0, labelIDs: [id]) }.padding(12).background(Palette.raised, in: .rect(cornerRadius: 10)).frame(maxWidth: 640) }
                if loaded, cards.isEmpty { empty.padding(.top, 60) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(cards) { item in
                        CardView(item: item) { if source != .trash { open(item.id) } }.onAppear { if item.id == cards.last?.id { more() } }
                    }
                }
            }.padding(20).frame(maxWidth: 1240).frame(maxWidth: .infinity)
        }
        .task(id: Key(source: source, revision: store.revision)) {
            // Wait for a pause in typing before searching.
            if case .search = source, loaded { try? await Task.sleep(for: .milliseconds(120)); if Task.isCancelled { return } }
            let result = switch source {
            case .archive: await store.archive(offset: 0)
            case .trash: await store.trashed()
            case .search(let q): await store.search(q)
            case .label(let id): await store.cards(label: id)
            }
            if !Task.isCancelled { cards = result; loaded = true }
        }
    }

    private func more() {
        guard source == .archive, cards.count % 60 == 0 else { return }
        Task { let next = await store.archive(offset: cards.count); cards += next.filter { n in !cards.contains { $0.id == n.id } } }
    }

    @ViewBuilder private var empty: some View {
        switch source {
        case .archive: ContentUnavailableView("No archived cards", systemImage: "archivebox", description: Text("Finished cards move here on their own."))
        case .trash: ContentUnavailableView("Trash is empty", systemImage: "trash")
        case .search(let q): ContentUnavailableView.search(text: q)
        case .label: ContentUnavailableView("Nothing with this label", systemImage: "tag")
        }
    }
}
