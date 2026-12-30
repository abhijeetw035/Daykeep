import AppKit
import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Reminders on the left, repeating tasks on the right, whatever comes next first.
struct ScheduledView: View {
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @Environment(AppContainer.self) private var container: AppContainer?
    @Environment(Navigator.self) private var nav
    @State private var tasks: [TaskItem]
    @State private var loaded: Bool

    init(open: @escaping (UUID) -> Void) { self.open = open; let first: [TaskItem]? = PageData.shared.first(.scheduled); _tasks = State(initialValue: first ?? []); _loaded = State(initialValue: first != nil) }

    var body: some View {
        let once = tasks.filter { $0.ruleID == nil }, rules = sorted
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Scheduled").font(Heading.page).accessibilityAddTraits(.isHeader)
                if container?.reminders?.access == .denied { NotificationsOff() }
                AddField(prompt: "Try “Call Sam at 4pm” or “Pay rent every month”", add: add)
                if loaded, once.isEmpty, rules.isEmpty { EmptyPage(title: "Nothing scheduled", text: "Add a time to any task and it shows up here.") }
                else if loaded {
                    let columns = nav.compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 24)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                    columns {
                        column("One time", empty: "No reminders waiting.", once.isEmpty) { ForEach(once) { ScheduledCard(task: $0, rule: nil, open: open) } }
                        column("Repeating", empty: "Nothing repeats yet.", rules.isEmpty) { ForEach(rules) { r in ScheduledCard(task: tasks.first { $0.ruleID == r.id }, rule: r, open: open) } }
                    }
                }
            }.page()
        }.task(id: store.revision) { tasks = await store.reminders(); loaded = true }
    }

    private var sorted: [Rule] {
        let c = store.clock.calendar
        func next(_ r: Rule) -> Date {
            if let t = tasks.first(where: { $0.ruleID == r.id })?.remindAt { return t }
            if r.waitsForDone { return r.lastMade?.at(r.time ?? TimeOfDay(0)!, calendar: c) ?? .distantFuture }
            return RuleEngine.next(r, from: store.today)?.at(r.time ?? TimeOfDay(0)!, calendar: c) ?? .distantFuture
        }
        return store.rules.map { ($0, next($0)) }.sorted { ($0.1, $0.0.text) < ($1.1, $1.0.text) }.map(\.0)
    }

    private func add(_ text: String) {
        let p = store.parse(text)
        store.add(text)
        if p.time == nil, p.delay == nil, p.frequency == nil, !p.text.isEmpty { store.notice = Notice(text: "Added to the Board. Type a time to see it here, such as “at 4pm”.", canUndo: true) }
    }

    private func column(_ title: String, empty: String, _ isEmpty: Bool, @ViewBuilder _ rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(Heading.day).accessibilityAddTraits(.isHeader)
            if isEmpty { Text(empty).foregroundStyle(Palette.soft) }
            rows()
        }.frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

struct ScheduledCard: View {
    /// The task waiting to ring. A repeat has one only on its day.
    let task: TaskItem?, rule: Rule?
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var hovering = false
    @State private var editing = false
    @State private var picking = false
    @FocusState private var focused: Bool

    var body: some View {
        let active = hovering || focused || editing || picking
        VStack(alignment: .leading, spacing: 4) {
            Text(rule?.text ?? task?.text ?? "").font(.system(size: 16, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                if let rule { Detail(text: RuleEngine.title(rule.frequency, time: rule.time), icon: "repeat") }
                else if let r = task?.remindAt { let late = r < store.clock.now; Detail(text: DayFormat.scheduled(r, today: store.today, calendar: store.clock.calendar) + (late ? ", passed" : ""), icon: late ? "bell.badge" : "bell").foregroundStyle(late ? Palette.danger : Palette.soft) }
                Spacer(minLength: 0)
                if active {
                    if let task, rule == nil || (task.remindAt ?? .distantFuture) <= store.clock.now {
                        Menu("Snooze") { snooze(task) }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).foregroundStyle(Palette.soft).fixedSize()
                    }
                    WordButton("Edit") { editing = true }
                    MoreMenu { menu }
                }
            }.note().frame(minHeight: 28)
        }
        .padding(EdgeInsets(top: 16, leading: 20, bottom: 12, trailing: 14)).frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(.dusk, outlined: true)
        .contentShape(.rect).onHover { hovering = $0 }.keyboardFocus($focused).contextMenu { menu }
        .popover(isPresented: $editing, arrowEdge: .bottom) {
            if let rule { RuleEditor(rule: rule, isNew: false, save: { store.saveRule($0) }, delete: { store.deleteRule(rule.id) }) { editing = false } }
            else if let task { ReminderEditor(task: task) { editing = false } }
        }
        .popover(isPresented: $picking) { if let task { TaskPopoverView(kind: .reminder, task: task, day: nil) { picking = false } } }
        .accessibilityElement(children: .contain).accessibilityActions { menu }
    }

    @ViewBuilder private func snooze(_ t: TaskItem) -> some View {
        ForEach(ReminderChoice.all(store, short: true)) { c in Button(c.label) { store.setReminder(t.id, at: c.date) } }
        Button("Pick a time…") { picking = true }
    }

    @ViewBuilder private var menu: some View {
        if let task { Button("Open card") { open(task.cardID) }; if rule == nil || (task.remindAt ?? .distantFuture) <= store.clock.now { Menu("Snooze") { snooze(task) } } }
        Button("Edit…") { editing = true }
        if let task, rule == nil { Button("Remove reminder") { store.setReminder(task.id, at: nil) }; Divider(); Button("Delete task", role: .destructive) { store.deleteTask(task.id) } }
        if let rule { Divider(); Button("Stop repeating", role: .destructive) { store.deleteRule(rule.id) } }
    }
}

/// Changes a reminder that rings once. Everything saves as you go.
struct ReminderEditor: View {
    let task: TaskItem
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var text = ""
    @State private var date = Date()
    @State private var ready = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RowGroup {
                NameRow(text: $text, commit: rename)
                GroupRow("Repeat") { PopUp(title: "Repeat", selection: Binding { "" } set: { name in if let f = choices.first(where: { $0.title == name }) { rename(); store.repeatTask(task.id, f); close() } }, options: [("", "Never")] + choices.map { ($0.title, $0.title) }) }
                GroupRow("Remind me") { DateField(title: "Remind me", date: $date) }
            }
            HStack {
                Button("Remove reminder") { ready = false; store.setReminder(task.id, at: nil); close() }.buttonStyle(PanelButton(kind: .danger))
                Spacer()
                Button("Done", action: close).keyboardShortcut(.defaultAction).buttonStyle(PanelButton(kind: .main))
            }
        }.popoverSurface(width: 340)
            .onAppear { text = task.text; date = task.remindAt ?? store.clock.now; ready = true }
            // A moment after the last change, so stepping through the hours is one change.
            .task(id: date) { try? await Task.sleep(for: .milliseconds(500)); if !Task.isCancelled { remind() } }
            .onDisappear { rename(); remind() }
    }

    private var choices: [Rule.Frequency] { Rule.Frequency.common(for: LocalDate(date, calendar: store.clock.calendar)) }
    private func remind() { if ready, date != task.remindAt, date != store.reminder(task.id) { store.setReminder(task.id, at: date) } }
    private func rename() { let t = text.trimmingCharacters(in: .whitespacesAndNewlines); if ready, !t.isEmpty, t != task.text { store.rename(task.id, t) } }
}

struct NotificationsOff: View {
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "bell.slash").accessibilityHidden(true)
            Text("\(Text("Notifications are off for Daykeep.").fontWeight(.semibold)) Reminders are saved, but you won’t be told about them.").fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Open System Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=com.daykeep.app")!) }.buttonStyle(BoxButton()).fixedSize()
        }.padding(.horizontal, 20).padding(.vertical, 14).cardSurface(.coral)
    }
}
