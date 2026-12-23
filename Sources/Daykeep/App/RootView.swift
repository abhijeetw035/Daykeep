import DaykeepDomain
import DaykeepServices
import SwiftUI


struct RootView: View {
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav
    private struct Editing: Identifiable { let id: UUID }

    var body: some View {
        @Bindable var nav = nav
        NavigationSplitView {
            List(selection: $nav.page) {
                Label("Board", systemImage: "lightbulb").tag(Page.board)
                Label("Week", systemImage: "calendar").tag(Page.week)
                Label("Reminders", systemImage: "bell").tag(Page.reminders)
                Label("Repeating", systemImage: "repeat").tag(Page.repeating)
                Label("Summaries", systemImage: "chart.bar.doc.horizontal").tag(Page.summaries)
                LabelsSection()
                Section { Label("Archive", systemImage: "archivebox").tag(Page.archive); Label("Trash", systemImage: "trash").tag(Page.trash) }
            }.navigationSplitViewColumnWidth(min: 170, ideal: 200, max: 300)
        } detail: {
            ZStack { detail.transition(.opacity) }.motion(nav.page).frame(maxWidth: .infinity, maxHeight: .infinity).background(Palette.background).overlay(alignment: .bottomLeading) { NoticeView().padding(16) }
        }
        .searchable(text: $nav.query, isPresented: $nav.searching, placement: .toolbar, prompt: "Search")
        .toolbar { ToolbarItemGroup { BrainDumpButton(); FocusButton(open: open); StandupButton() } }
        .sheet(item: Binding { nav.editing.map(Editing.init) } set: { nav.editing = $0?.id }) { e in CardEditor(id: e.id) { nav.editing = nil } }
        .onChange(of: store.labels) { if case .label(let id)? = nav.page, store.label(id) == nil { nav.page = .board } }
        .frame(minWidth: 620, minHeight: 440)
    }

    private func open(_ id: UUID) { nav.editing = id }

    @ViewBuilder private var detail: some View {
        if !nav.query.trimmingCharacters(in: .whitespaces).isEmpty { CardListView(source: .search(nav.query), open: open) }
        else {
            switch nav.page ?? .board {
            case .board: BoardView(composerFocus: nav.composerFocus, open: open)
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
        }.motion(store.notice)
    }
}
