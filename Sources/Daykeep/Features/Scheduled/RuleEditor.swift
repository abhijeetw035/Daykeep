import DaykeepDomain
import DaykeepServices
import SwiftUI

extension Rule.Frequency {
    /// The usual choices for something that happens on `day`.
    static func common(for day: LocalDate) -> [Rule.Frequency] { [.daily, .weekdays, .weekly([day.weekday]), .everyWeeks(2, [day.weekday]), .monthly(day: day.day), .afterDone(days: 3)] }
    var title: String { RuleEngine.title(self) }
}

/// Changes a repeat. One that exists saves as you go; a new one waits for its button.
struct RuleEditor: View {
    enum Kind: String, CaseIterable, Identifiable { case daily = "Every day", weekdays = "Every weekday", weekly = "Every week", monthly = "Every month", everyDays = "Every few days", everyWeeks = "Every few weeks", weekday = "A weekday each month", afterDone = "Some days after it’s done"; var id: Self { self } }

    @State var rule: Rule
    let isNew: Bool
    let save: (Rule) -> Void
    var delete: (() -> Void)?
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RowGroup {
                if !isNew { NameRow(text: $text) { rename() } }
                GroupRow("Repeat") { PopUp(title: "Repeat", selection: kind, options: Kind.allCases.map { ($0, $0.rawValue) }) }
                details
                GroupSwitch("Remind me", isOn: Binding { rule.time != nil } set: { rule.time = $0 ? TimeOfDay(9) : nil })
                if let time = rule.time { GroupRow("Time") { TimeField(title: "Time", time: Binding { time } set: { rule.time = $0 }) } }
            }
            HStack(spacing: 8) {
                if let delete { Button("Stop repeating") { delete(); close() }.buttonStyle(PanelButton(kind: .danger)) }
                Spacer()
                if isNew {
                    Button("Cancel", action: close).keyboardShortcut(.cancelAction).buttonStyle(PanelButton())
                    Button("Repeat") { save(rule); close() }.keyboardShortcut(.defaultAction).buttonStyle(PanelButton(kind: .main))
                } else { Button("Done") { rename(); close() }.keyboardShortcut(.defaultAction).buttonStyle(PanelButton(kind: .main)) }
            }
        }.popoverSurface(width: 340)
            .onAppear { text = rule.text }.onChange(of: rule) { if !isNew { save(rule) } }.onDisappear(perform: rename)
    }

    private func rename() { let t = text.trimmingCharacters(in: .whitespacesAndNewlines); if !isNew, !t.isEmpty, t != rule.text { rule.text = t; save(rule) } }

    /// What the chosen kind of repeat needs to know.
    @ViewBuilder private var details: some View {
        switch rule.frequency {
        case .daily, .weekdays: EmptyView()
        case .weekly(let days): GroupRow("On") { WeekdayMenu(days: days) { rule.frequency = .weekly($0) } }
        case .monthly(let d): GroupRow("On") { PopUp(title: "Day", selection: Binding { d } set: { rule.frequency = .monthly(day: $0) }, options: (1...31).map { ($0, $0 == 31 ? "The last day" : "Day \($0)") }) }
        case .everyDays(let n): GroupRow("Every") { Stepper("\(n) days", value: Binding { n } set: { rule.frequency = .everyDays($0) }, in: 2...365).fixedSize() }
        case .everyWeeks(let n, let days):
            GroupRow("Every") { Stepper("\(n) weeks", value: Binding { n } set: { rule.frequency = .everyWeeks($0, days) }, in: 2...52).fixedSize() }
            GroupRow("On") { WeekdayMenu(days: days) { rule.frequency = .everyWeeks(n, $0) } }
        case .monthlyWeekday(let n, let w):
            GroupRow("On the") {
                PopUp(title: "Which", selection: Binding { n } set: { rule.frequency = .monthlyWeekday($0, w) }, options: [1, 2, 3, 4, -1].map { ($0, RuleEngine.ordinal($0)) })
                PopUp(title: "Weekday", selection: Binding { w } set: { rule.frequency = .monthlyWeekday(n, $0) }, options: Weekday.fromMonday.map { ($0, $0.long) })
            }
        case .afterDone(let n): GroupRow("After", "The next one is made when you tick this one") { Stepper(n == 1 ? "1 day" : "\(n) days", value: Binding { n } set: { rule.frequency = .afterDone(days: $0) }, in: 1...365).fixedSize() }
        }
    }

    private var kind: Binding<Kind> {
        Binding {
            switch rule.frequency { case .daily: .daily; case .weekdays: .weekdays; case .weekly: .weekly; case .monthly: .monthly; case .everyDays: .everyDays; case .everyWeeks: .everyWeeks; case .monthlyWeekday: .weekday; case .afterDone: .afterDone }
        } set: {
            let t = store.today
            rule.frequency = switch $0 { case .daily: .daily; case .weekdays: .weekdays; case .weekly: .weekly([t.weekday]); case .monthly: .monthly(day: t.day); case .everyDays: .everyDays(3); case .everyWeeks: .everyWeeks(2, [t.weekday]); case .weekday: .monthlyWeekday(t.day > 28 ? -1 : (t.day - 1) / 7 + 1, t.weekday); case .afterDone: .afterDone(days: 3) }
        }
    }
}

/// A task's name as a row. It looks like plain text until it is clicked, and wraps when it is long.
struct NameRow: View {
    @Binding var text: String
    let commit: () -> Void
    @FocusState private var focused: Bool
    var body: some View {
        TextField("Task", text: $text, axis: .vertical).textFieldStyle(.plain).fontWeight(.semibold).focused($focused).padding(.vertical, 9).modifier(RowLine())
            .onKeyPress(.return) { commit(); focused = false; return .handled }.onChange(of: focused) { if !focused { commit() } }
    }
}

/// One or more weekdays, as a pop-up.
struct WeekdayMenu: View {
    let days: [Weekday]
    let change: ([Weekday]) -> Void
    var body: some View {
        Menu {
            ForEach(Weekday.fromMonday, id: \.self) { d in
                Toggle(d.long, isOn: Binding { days.contains(d) } set: { on in let new = on ? days + [d] : days.filter { $0 != d }; if !new.isEmpty { change(new.sorted()) } })
            }
        } label: {
            let name = days.count == 1 ? days[0].long : Weekday.fromMonday.filter(days.contains).map(\.short).joined(separator: ", ")
            Text("\(name) \(Text(Image(systemName: "chevron.up.chevron.down")).font(.system(size: 10)).foregroundStyle(Palette.soft))").lineLimit(1)
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("On")
    }
}

extension Weekday { static let fromMonday: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday] }
