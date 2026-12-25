import DaykeepDomain
import DaykeepServices
import SwiftUI

extension Rule.Frequency {
    /// The usual choices for something that happens on `day`.
    static func common(for day: LocalDate) -> [Rule.Frequency] { [.daily, .weekdays, .weekly([day.weekday]), .everyWeeks(2, [day.weekday]), .monthly(day: day.day), .afterDone(days: 3)] }
    var title: String { RuleEngine.title(self) }
}

struct RuleEditor: View {
    enum Kind: String, CaseIterable, Identifiable { case daily = "Every day", weekdays = "Every weekday", weekly = "Every week", monthly = "Every month", everyDays = "Every few days", everyWeeks = "Every few weeks", weekday = "On a weekday each month", afterDone = "Some days after it’s done"; var id: Self { self } }

    @State var rule: Rule
    let isNew: Bool
    let save: (Rule) -> Void
    var delete: (() -> Void)?
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 14) {
            if !isNew { FormRow(title: "Task") { TextField("Task", text: $rule.text).focused($focused).modifier(FieldBox(focused: focused, height: 34, radius: 7)) } }
            FormRow(title: "Repeat") { Picker("Repeat", selection: kind) { ForEach(Kind.allCases) { Text($0.rawValue).tag($0) } }.labelsHidden().padding(.top, 5) }
            if case .weekly(let days) = rule.frequency {
                FormRow(title: "On") { WeekdayPicker(days: Set(days)) { new in if !new.isEmpty { rule.frequency = .weekly(new.sorted()) } }.padding(.top, 5) }
            }
            if case .everyDays(let n) = rule.frequency { FormRow(title: "Every") { Stepper("\(n) days", value: Binding { n } set: { rule.frequency = .everyDays($0) }, in: 2...365).padding(.top, 6) } }
            if case .everyWeeks(let n, let days) = rule.frequency {
                FormRow(title: "Every") { Stepper("\(n) weeks", value: Binding { n } set: { rule.frequency = .everyWeeks($0, days) }, in: 2...52).padding(.top, 6) }
                FormRow(title: "On") { WeekdayPicker(days: Set(days)) { new in if !new.isEmpty { rule.frequency = .everyWeeks(n, new.sorted()) } }.padding(.top, 5) }
            }
            if case .monthlyWeekday(let n, let w) = rule.frequency {
                FormRow(title: "On the") {
                    HStack {
                        Picker("Which", selection: Binding { n } set: { rule.frequency = .monthlyWeekday($0, w) }) { ForEach([1, 2, 3, 4, -1], id: \.self) { Text(RuleEngine.ordinal($0)).tag($0) } }
                        Picker("Weekday", selection: Binding { w } set: { rule.frequency = .monthlyWeekday(n, $0) }) { ForEach([1, 2, 3, 4, 5, 6, 0].compactMap(Weekday.init(rawValue:)), id: \.self) { Text($0.long).tag($0) } }
                    }.labelsHidden().fixedSize().padding(.top, 5)
                }
            }
            if case .afterDone(let n) = rule.frequency {
                FormRow(title: "After") { Stepper(n == 1 ? "1 day" : "\(n) days", value: Binding { n } set: { rule.frequency = .afterDone(days: $0) }, in: 1...365).padding(.top, 6); Text("The next one is made when you tick this one.").note() }
            }
            if case .monthly(let d) = rule.frequency {
                FormRow(title: "On") {
                    Stepper("Day \(d)", value: Binding { d } set: { rule.frequency = .monthly(day: $0) }, in: 1...31).padding(.top, 6)
                    if d > 28 { Text("Shorter months use their last day.").note() }
                }
            }
            FormRow(title: "At") {
                HStack {
                    Toggle("Remind me", isOn: Binding { rule.time != nil } set: { rule.time = $0 ? TimeOfDay(9) : nil }).toggleStyle(.checkbox)
                    if let time = rule.time { TimePicker(title: "At", time: Binding { time } set: { rule.time = $0 }).labelsHidden() }
                }.padding(.top, 6)
            }
            HStack {
                if let delete { WordButton("Stop repeating", danger: true) { delete(); close() } }
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction).buttonStyle(BoxButton())
                Button("Save") { save(rule); close() }.keyboardShortcut(.defaultAction).buttonStyle(BoxButton(kind: .main)).disabled(rule.text.trimmingCharacters(in: .whitespaces).isEmpty)
            }.padding(.top, 4)
        }.padding(20).frame(width: 460).daykeepText()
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

/// Seven small buttons, Monday first.
struct WeekdayPicker: View {
    let days: Set<Weekday>
    let change: (Set<Weekday>) -> Void
    var body: some View {
        HStack(spacing: 4) {
            ForEach([1, 2, 3, 4, 5, 6, 0].compactMap(Weekday.init(rawValue:)), id: \.self) { d in
                Toggle(d.short, isOn: Binding { days.contains(d) } set: { change($0 ? days.union([d]) : days.subtracting([d])) }).toggleStyle(.button).controlSize(.small).fixedSize()
            }
        }
    }
}

/// A clock field for a time without a date.
struct TimePicker: View {
    let title: String
    @Binding var time: TimeOfDay
    private static let day = LocalDate(year: 2026, month: 1, day: 1)!

    var body: some View {
        DatePicker(title, selection: Binding { Self.day.at(time) } set: { time = TimeOfDay($0) }, displayedComponents: .hourAndMinute)
    }
}
