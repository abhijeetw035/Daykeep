import DaykeepDomain
import DaykeepServices
import SwiftUI

/// The small line under a task: reminder, repeat, blocked, steps, issue, label. Only what is set.
struct TaskDetails: View {
    let task: TaskItem, day: LocalDate?
    /// The card's own label, which its tasks don't repeat.
    var lane: UUID?
    var steps: (done: Int, all: Int)?
    var issue: String?
    @Environment(DaykeepStore.self) private var store

    static func isEmpty(_ t: TaskItem, lane: UUID?, steps: Int, issue: String?) -> Bool { t.remindAt == nil && t.ruleID == nil && !t.blocker && steps == 0 && issue == nil && t.labelIDs.allSatisfy { $0 == lane } }

    var body: some View {
        FlowLayout(spacing: 12) {
            if let r = task.remindAt {
                let on = LocalDate(r, calendar: store.clock.calendar), late = !task.done && r < store.clock.now
                Detail(text: on == day ? TimeOfDay(r, calendar: store.clock.calendar).clock : DayFormat.scheduled(r, today: store.today, calendar: store.clock.calendar), icon: late ? "bell.badge" : "bell").foregroundStyle(late ? Palette.danger : Palette.soft).help(late ? "This reminder has passed" : "Reminder")
            }
            if let id = task.ruleID { Detail(text: store.rules.first { $0.id == id }.map { RuleEngine.title($0.frequency) } ?? "Repeats", icon: "repeat") }
            if task.blocker { Detail(text: "Blocked", icon: "nosign") }
            if let steps, steps.all > 0 { Detail(text: "\(steps.done) of \(steps.all) steps", icon: "checklist") }
            if let issue {
                if let url = URL(string: store.settings.issueBase + issue), store.settings.issueBase.hasPrefix("https://") { Link(destination: url) { Detail(text: "#\(issue)", icon: "link").underline() }.foregroundStyle(Palette.soft).pointerLink() }
                else { Detail(text: "#\(issue)", icon: "link") }
            }
            ForEach(task.labelIDs.filter { $0 != lane }.compactMap(store.label)) { LabelTag(label: $0) }
        }.note()
    }
}

extension View {
    @ViewBuilder func pointerLink() -> some View { if #available(macOS 15, *) { pointerStyle(.link) } else { self } }
}

/// One task as it looks on every card.
struct TaskLine: View {
    enum Style { case card, week, leftOver }

    let task: TaskItem, day: LocalDate?
    var lane: UUID?
    var steps: (done: Int, all: Int)?
    var style = Style.card
    let open: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var hovering = false
    @State private var popover: TaskPopover?
    @FocusState private var focused: Bool

    var body: some View {
        let split = IssueNumber.split(task.text), active = hovering || focused || popover != nil
        HStack(alignment: .top, spacing: 12) {
            Checkbox(task: task, light: style == .card) { store.toggle(task.id) }.padding(.top, 1)
            VStack(alignment: .leading, spacing: 1) {
                TaskText(text: split.text, issueBase: store.settings.issueBase).font(.system(size: task.parentID == nil ? 16 : 15)).strikethrough(task.done).foregroundStyle(task.done ? Palette.soft : Palette.ink).fixedSize(horizontal: false, vertical: true)
                if !task.done, !TaskDetails.isEmpty(task, lane: lane, steps: steps?.all ?? 0, issue: split.number) { TaskDetails(task: task, day: day, lane: lane, steps: steps, issue: split.number) }
            }.frame(maxWidth: .infinity, alignment: .leading).onTapGesture(perform: open)
            if active, let done = task.doneAt { Text(DayFormat.scheduled(done, today: store.today, calendar: store.clock.calendar)).note().lineLimit(1).fixedSize().accessibilityLabel(DayFormat.completed(done, today: store.today, calendar: store.clock.calendar)) }
            if active, !task.done { actions } // made only when needed: each control costs memory
            if style == .leftOver, !active { Text(DayFormat.age(days: task.originDay.days(until: store.today))).note().padding(.top, 1) }
            if task.priority != .mid, !(style == .leftOver && active) { PriorityDot(priority: task.priority).padding(.top, 6) }
        }
        .padding(.vertical, 8).frame(minHeight: style == .week ? 0 : 40, alignment: .top)
        .background { if active { RoundedRectangle(cornerRadius: 8).fill(Palette.hover).padding(.horizontal, -8) } }
        .contentShape(.rect).onHover { hovering = $0 }.focused($focused)
        .contextMenu { menu }
        .accessibilityElement(children: .contain).accessibilityActions { menu }
        .draggable(task.id.uuidString)
    }

    private var menu: some View { TaskMenu(task: task, day: day, lane: lane, edit: open) { popover = $0 } }

    private var actions: some View {
        HStack(spacing: 0) {
            if style == .leftOver { IconButton(title: "Move to today", icon: "arrow.right", size: 28) { store.move([task.id], to: store.today) } }
            if style == .card {
                IconButton(title: "Move to tomorrow", icon: "arrow.right", size: 28) { store.move([task.id], to: store.today.adding(days: 1)) }
                IconButton(title: task.remindAt == nil ? "Add a reminder" : "Change reminder", icon: "bell", size: 28) { popover = .reminder }
            }
            MoreMenu { menu }
        }.padding(.vertical, -4).popover(item: $popover) { TaskPopoverView(kind: $0, task: task, day: day) { popover = nil } }
    }
}

/// The three dots.
struct MoreMenu<Items: View>: View {
    var size: CGFloat = 28
    @ViewBuilder let items: Items
    var body: some View {
        Menu("More", systemImage: "ellipsis") { items }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).labelStyle(.iconOnly).foregroundStyle(Palette.ink).modifier(IconSpot(size: size)).help("More")
    }
}

/// A line you can open to see finished tasks.
struct DoneToggle: View {
    let count: Int
    @Binding var shown: Bool
    var body: some View { WordButton(shown ? "Hide done" : "\(count) done") { shown.toggle() }.accessibilityLabel(shown ? "Hide finished tasks" : "Show \(count) finished tasks") }
}
