import DaykeepDomain
import DaykeepServices
import SwiftUI

struct RootView: View {
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav

    var body: some View {
        @Bindable var nav = nav
        ZStack {
            HStack(spacing: 0) {
                if !nav.hidesSidebar { Sidebar(narrow: nav.compact).transition(.move(edge: .leading)) }
                ZStack { detail.transition(.opacity) }.motion(nav.page).frame(maxWidth: .infinity, maxHeight: .infinity).padding(.top, nav.hidesSidebar ? 28 : 0).background(Palette.background)
                    .overlay(alignment: .bottomLeading) { if !covered { NoticeView().padding(16) } }
            }.allowsHitTesting(!covered).accessibilityHidden(covered)
            if let id = nav.editing { CardEditor(id: id) { nav.editing = nil }.id(id).transition(.identity) }
            else if case .leftOver? = nav.sheet { LeftOverSheet { nav.sheet = nil }.transition(.identity) }
            if nav.showsPalette { CommandPalette().transition(.opacity) }
            if covered { NoticeView().padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading) }
        }
        .motion(covered).motion(nav.showsPalette).motion(nav.hidesSidebar).ignoresSafeArea()
        .overlay(alignment: .topLeading) { if !covered, nav.hidesSidebar { SidebarToggle().padding(.leading, 78).padding(.top, 2).ignoresSafeArea() } }
        .onGeometryChange(for: Bool.self) { $0.size.width < 900 } action: { nav.compact = $0 }
        .sheet(item: Binding { if case .leftOver? = nav.sheet { nil } else { nav.sheet } } set: { nav.sheet = $0 }) { s in
            switch s {
            case .brainDump: BrainDumpView { nav.sheet = nil }
            case .ask(let request): AskView(request: request) { nav.sheet = nil }
            case .label(let l): LabelEditor(label: l, isNew: store.label(l.id) == nil) { nav.sheet = nil }
            case .template(let t): TemplateEditor(template: t) { nav.sheet = nil }
            case .weekly: WeeklyReview { nav.sheet = nil }
            case .leftOver: EmptyView()
            }
        }
        .alert(store.timerGap?.closed == true ? "The timer was still running" : "Count the time your Mac was asleep?", isPresented: Binding { store.timerGap != nil } set: { _ in }, presenting: store.timerGap) { gap in
            Button("Don’t Count It") { store.answerGap(count: false) }
            Button("Count It") { store.answerGap(count: true) }
        } message: { gap in
            Text(gap.closed ? "Daykeep closed unexpectedly. The timer started \(DayFormat.scheduled(gap.from, today: store.today, calendar: store.clock.calendar))." : "The timer ran for \(TimeSpent.exact(store.clock.now.timeIntervalSince(gap.from))) while nobody was here.")
        }
        .onChange(of: store.labels) { if case .label(let id) = nav.page, store.label(id) == nil { nav.page = .board } }
        .frame(minWidth: 700, minHeight: 500).daykeepText()
    }

    private var covered: Bool { if case .leftOver? = nav.sheet { true } else { nav.editing != nil } }
    private func open(_ id: UUID) { nav.editing = id }

    @ViewBuilder private var detail: some View {
        if nav.searching { SearchPage(open: open) }
        else {
            switch nav.page {
            case .board: BoardView(open: open)
            case .week: WeekView(open: open)
            case .scheduled: ScheduledView(open: open)
            case .review: ReviewView(open: open)
            case .label(let id): LabelPage(id: id, open: open).id(id)
            case .archive: ArchivePage(open: open)
            case .trash: TrashPage()
            }
        }
    }
}

struct SidebarToggle: View {
    @Environment(Navigator.self) private var nav
    var body: some View { IconButton(title: nav.hidesSidebar ? "Show sidebar" : "Hide sidebar", icon: "sidebar.left", size: 26) { nav.hidesSidebar.toggle() } }
}

struct NoticeView: View {
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        ZStack {
            if let n = store.notice {
                HStack(spacing: 14) {
                    Text(n.text)
                    if n.canUndo { Button("Undo") { store.undo(); store.notice = nil }.buttonStyle(.plain).bold().foregroundStyle(Color(red: 1, green: 0.87, blue: 0.5)) }
                }
                .padding(.horizontal, 16).padding(.vertical, 10).foregroundStyle(.white).background(Color(nsColor: NSColor(srgbRed: 0.165, green: 0.12, blue: 0.24, alpha: 1)), in: .rect(cornerRadius: 8)).shadow(radius: 4)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: n.id) { try? await Task.sleep(for: .seconds(n.canUndo ? 7 : 4)); if !Task.isCancelled, store.notice == n { store.notice = nil } }
            }
        }.motion(store.notice)
    }
}
