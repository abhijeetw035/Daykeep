import DaykeepDomain
import DaykeepServices
import SwiftUI

enum Page: Hashable { case board, week, summaries, label(UUID), reminders, repeating, archive, trash }

struct RootView: View {
    @Environment(DaykeepStore.self) private var store
    @State private var page: Page? = .board
    @State private var query = ""
    @State private var editing: Editing?
    private struct Editing: Identifiable { let id: UUID }

    var body: some View {
        NavigationSplitView {
            List(selection: $page) {
                Label("Board", systemImage: "lightbulb").tag(Page.board)
                Label("Week", systemImage: "calendar").tag(Page.week)
                Label("Reminders", systemImage: "bell").tag(Page.reminders)
                Label("Repeating", systemImage: "repeat").tag(Page.repeating)
                Label("Summaries", systemImage: "chart.bar.doc.horizontal").tag(Page.summaries)
                LabelsSection()
                Section { Label("Archive", systemImage: "archivebox").tag(Page.archive); Label("Trash", systemImage: "trash").tag(Page.trash) }
            }.navigationSplitViewColumnWidth(min: 170, ideal: 200, max: 300)
        } detail: {
            detail.background(Palette.background).overlay(alignment: .bottomLeading) { NoticeView().padding(16) }
        }
        .searchable(text: $query, placement: .toolbar, prompt: "Search")
        .toolbar { ToolbarItemGroup { FocusButton(open: open); StandupButton() } }
        .sheet(item: $editing) { e in CardEditor(id: e.id) { editing = nil } }
        .onChange(of: page) { query = "" }
        .onChange(of: store.labels) { if case .label(let id)? = page, store.label(id) == nil { page = .board } }
        .frame(minWidth: 620, minHeight: 440)
    }

    private func open(_ id: UUID) { editing = Editing(id: id) }

    @ViewBuilder private var detail: some View {
        if !query.trimmingCharacters(in: .whitespaces).isEmpty { CardListView(source: .search(query), open: open) }
        else {
            switch page ?? .board {
            case .board: BoardView(open: open)
            case .week: WeekView(open: open)
            case .summaries: SummariesView()
            case .label(let id): CardListView(source: .label(id), open: open).id(id)
            case .reminders: RemindersView(open: open)
            case .repeating: RepeatingView()
            case .archive: CardListView(source: .archive, open: open)
            case .trash: CardListView(source: .trash, open: open)
            }
        }
    }
}

struct NoticeView: View {
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        ZStack {
            if let n = store.notice {
                HStack(spacing: 14) {
                    Text(n.text)
                    if n.canUndo { Button("Undo") { store.undo(); store.notice = nil }.buttonStyle(.plain).bold().foregroundStyle(Palette.accent) }
                }
                .padding(.horizontal, 16).padding(.vertical, 10).foregroundStyle(.white).background(Color(white: 0.18), in: .rect(cornerRadius: 8)).shadow(radius: 4)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: n.id) { try? await Task.sleep(for: .seconds(n.canUndo ? 7 : 4)); if !Task.isCancelled, store.notice == n { store.notice = nil } }
            }
        }.animation(.snappy(duration: 0.2), value: store.notice)
    }
}
