import DaykeepDomain
import DaykeepServices
import SwiftUI

struct RootView: View {
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav
    /// The page on show. It follows the chosen one as soon as that has something to show.
    @State private var shown: Page?

    var body: some View {
        @Bindable var nav = nav
        let room = asking && !nav.overlaysAI ? AIPanel.width : 0, side = nav.hidesSidebar ? 0 : Sidebar.width(narrow: nav.compact)
        GeometryReader { g in let window = g.size.width
        ZStack {
            HStack(spacing: 0) {
                if !nav.hidesSidebar { Sidebar(narrow: nav.compact).enters().transition(.move(edge: .leading)) }
                ZStack { detail.transition(.opacity) }.motion(shown).frame(maxWidth: .infinity, maxHeight: .infinity).padding(.top, nav.hidesSidebar ? 28 : 0).environment(\.pageWidth, window - side - room).padding(.trailing, room).background(Palette.background)
                    .overlay(alignment: .bottomLeading) { if !covered { NoticeView().padding(16) } }
            }.allowsHitTesting(!covered).accessibilityHidden(covered)
                .overlay(alignment: .trailing) { if asking { AIPanel().enters().allowsHitTesting(!covered).accessibilityHidden(covered).transition(.move(edge: .trailing)) } }
                .animation(.glide(0.38), value: asking).animation(.glide(0.38), value: nav.overlaysAI)
            if let id = nav.editing { CardEditor(id: id) { nav.editing = nil }.id(id).transition(.identity) }
            else if case .leftOver? = nav.sheet { LeftOverSheet { nav.sheet = nil }.transition(.identity) }
            if nav.showsPalette { CommandPalette().transition(.menu) }
            if Opening.shared.showsLogo { SunriseLogo().frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(false).transition(.identity) }
            if covered { NoticeView().padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading) }
        } }
        .motion(covered).motion(nav.showsPalette).motion(nav.hidesSidebar).ignoresSafeArea()
        .overlay(alignment: .topLeading) { if !covered, nav.hidesSidebar { SidebarToggle().enters().padding(.leading, 78).padding(.top, 2).ignoresSafeArea() } }
        .onGeometryChange(for: CGFloat.self) { g in [900, 1000, 1200].first { g.size.width < $0 }.map { $0 - 1 } ?? 1400 } action: { nav.width = $0 }
        .sheet(item: Binding { if case .leftOver? = nav.sheet { nil } else { nav.sheet } } set: { nav.sheet = $0 }) { s in
            switch s {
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
        .task(id: nav.page) {
            let page = nav.page
            guard shown != page else { return }
            guard shown != nil else { shown = page; return }
            // A few milliseconds. If it ever takes longer, the page opens and fills in.
            let late = Task { try? await Task.sleep(for: .milliseconds(150)); if !Task.isCancelled, nav.page == page { shown = page } }
            await PageData.shared.prepare(page, store, nav); late.cancel()
            if !Task.isCancelled { shown = page }
        }
        .onChange(of: store.labels) { if case .label(let id) = nav.page, store.label(id) == nil { nav.page = .board } }
        .frame(minWidth: 700, minHeight: 500).background { Palette.background.ignoresSafeArea() }.daykeepText()
        .onAppear { Opening.shared.begin(nav) }
    }

    private var asking: Bool { nav.showsAI && store.ai?.isOn == true }
    private var covered: Bool { if case .leftOver? = nav.sheet { true } else { nav.editing != nil } }
    private func open(_ id: UUID) { nav.editing = id }

    @ViewBuilder private var detail: some View {
        if nav.searching { SearchPage(open: open) }
        else {
            switch shown ?? nav.page {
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
