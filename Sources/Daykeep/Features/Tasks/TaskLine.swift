import DaykeepDomain
import DaykeepServices
import SwiftUI

/// The small line under a task: reminder, repeat, blocked, steps, label. Only what is set.
struct TaskDetails: View {
    let task: TaskItem, day: LocalDate?
    /// The card's own label, which its tasks don't repeat.
    var lane: UUID?
    var steps: (done: Int, all: Int)?
    /// Its time today has passed.
    var late = false
    @Environment(DaykeepStore.self) private var store

    static func isEmpty(_ t: TaskItem, lane: UUID?, steps: Int) -> Bool { t.remindAt == nil && t.ruleID == nil && !t.blocker && steps == 0 && t.labelIDs.allSatisfy { $0 == lane } }

    var body: some View {
        FlowLayout(spacing: 12) {
            if late, let r = task.remindAt {
                LateTag(); Detail(text: TimeOfDay(r, calendar: store.clock.calendar).clock, icon: "bell")
            } else if let r = task.remindAt {
                let on = LocalDate(r, calendar: store.clock.calendar), late = !task.done && r < store.clock.now
                Detail(text: on == day ? TimeOfDay(r, calendar: store.clock.calendar).clock : DayFormat.scheduled(r, today: store.today, calendar: store.clock.calendar), icon: late ? "bell.badge" : "bell").foregroundStyle(late ? Palette.danger : Palette.soft).help(late ? "This reminder has passed" : "Reminder")
            }
            if let id = task.ruleID { Detail(text: store.rules.first { $0.id == id }.map { RuleEngine.title($0.frequency) } ?? "Repeats", icon: "repeat") }
            if store.running?.taskID == task.id { Detail(text: "Timer on", icon: "timer") }
            if task.blocker { Detail(text: "Blocked", icon: "nosign") }
            if let steps, steps.all > 0 { Detail(text: "\(steps.done) of \(steps.all) steps", icon: "checklist") }
            ForEach(task.labelIDs.filter { $0 != lane }.compactMap(store.label)) { LabelTag(label: $0) }
        }.note()
    }
}

extension View {
    @ViewBuilder func pointerLink() -> some View { if #available(macOS 15, *) { pointerStyle(.link) } else { self } }
}

/// One task as it looks on every card.
struct TaskLine: View {
    enum Style { case card, week, leftOver, earlier }

    let task: TaskItem, day: LocalDate?
    var lane: UUID?
    var steps: (done: Int, all: Int)?
    var style = Style.card
    /// The arrow keys are on it, so it shows what a pointer would.
    var marked = false
    let open: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var hovering = false
    @State private var popover: TaskPopover?
    @FocusState private var focused: Bool

    var body: some View {
        let active = hovering || focused || marked || popover != nil, fresh = Ticking.shared.held[task.id] != nil, late = style == .card && !fresh && store.isLate(task, on: day)
        HStack(alignment: .top, spacing: 12) {
            Checkbox(task: task, light: style == .card || style == .earlier).padding(.top, 1)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .top, spacing: 12) {
                    StruckText(text: AttributedString(task.text), done: task.done, fresh: fresh).font(.system(size: task.parentID == nil ? 16 : 15)).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if active, !task.done, !fresh { actions } // made only when needed: each control costs memory
                    if style == .leftOver, !active || fresh { Text(DayFormat.age(days: task.originDay.days(until: store.today))).note().padding(.top, 1) }
                    if task.priority != .mid, !(style == .leftOver && active) { PriorityDot(priority: task.priority).padding(.top, 6) }
                }
                // Below the buttons, so pointing at a task never pushes these onto a second line.
                if !task.done || fresh || style == .earlier, store.running?.taskID == task.id || !TaskDetails.isEmpty(task, lane: lane, steps: steps?.all ?? 0) { TaskDetails(task: task, day: day, lane: lane, steps: steps, late: late) }
                if late { LateButtons(task: task).transition(.row) }
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect).onTapGesture(perform: open)
        }
        .padding(.vertical, 8).frame(minHeight: style == .week ? 0 : 40, alignment: .top)
        .background { ZStack { if active { RoundedRectangle(cornerRadius: 8).fill(Palette.hover).padding(.horizontal, -8) } }.animation(.easeOut(duration: 0.16), value: active) }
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
        }.padding(.vertical, -5).popover(item: $popover) { TaskPopoverView(kind: $0, task: task, day: day) { popover = nil } }
    }
}

/// Small, filled, and in words, so it doesn't depend on seeing red.
struct LateTag: View {
    var body: some View { Text("Late").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.onDanger).padding(.horizontal, 6).padding(.vertical, 1).background(Palette.danger, in: .rect(cornerRadius: 4)) }
}

/// What you can do about a late task, always in sight.
struct LateButtons: View {
    let task: TaskItem
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        FlowLayout(spacing: 6, lineSpacing: 6) { // wraps in a narrow column
            Button("Done") { Ticking.shared.tick(task, store) }.buttonStyle(SmallButton())
            Menu("Snooze") { ForEach(choices, id: \.name) { c in Button("\(c.name), \(TimeOfDay(c.at, calendar: store.clock.calendar).clock)") { store.snooze(task.id, until: c.at) } } }
                .menuStyle(.button).buttonStyle(SmallButton()).menuIndicator(.hidden).fixedSize()
            // A repeat has its next date already. Anything else would be gone for good, so it moves instead.
            if task.ruleID != nil { Button("Skip today") { store.skipToday(task.id) }.buttonStyle(SmallButton()) }
            else { Button("Move to tomorrow") { store.move([task.id], to: store.today.adding(days: 1)) }.buttonStyle(SmallButton()) }
        }.padding(.top, 5).padding(.bottom, 1)
    }

    private var choices: [(name: String, at: Date)] {
        let now = store.clock.now, c = store.clock.calendar, evening = store.today.at(TimeOfDay(18)!, calendar: c)
        return [("In 1 hour", now.addingTimeInterval(3600))] + (evening > now ? [("This evening", evening)] : []) + [("Tomorrow", store.today.adding(days: 1).at(store.settings.morningAt, calendar: c))]
    }
}

/// The three dots.
struct MoreMenu<Items: View>: View {
    var size: CGFloat = 28
    @ViewBuilder let items: Items
    var body: some View {
        Menu("More", systemImage: "ellipsis") { items }.menuStyle(.button).buttonStyle(SpotStyle(size: size)).menuIndicator(.hidden).labelStyle(.iconOnly).foregroundStyle(Palette.ink).help("More")
    }
}

/// A line you can open to see finished tasks.
struct DoneToggle: View {
    let count: Int
    @Binding var shown: Bool
    var body: some View { WordButton("\(count) done") { withAnimation(.glide(0.26)) { shown.toggle() } }.help(shown ? "Hide them" : "Show them").accessibilityLabel(shown ? "Hide finished tasks" : "Show \(count) finished tasks") }
}
