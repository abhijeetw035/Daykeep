import DaykeepDomain
import DaykeepServices
import SwiftUI

extension Rule.Frequency {
    /// The usual choices for something that happens on `day`.
    static func common(for day: LocalDate) -> [Rule.Frequency] { [.daily, .weekdays, .weekly([day.weekday]), .monthly(day: day.day)] }
    var title: String { RuleEngine.title(self) }
}

struct RuleEditor: View {
    enum Kind: String, CaseIterable, Identifiable { case daily = "Every day", weekdays = "Every weekday", weekly = "Every week", monthly = "Every month"; var id: Self { self } }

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
            switch rule.frequency { case .daily: .daily; case .weekdays: .weekdays; case .weekly: .weekly; case .monthly: .monthly }
        } set: {
            rule.frequency = switch $0 { case .daily: .daily; case .weekdays: .weekdays; case .weekly: .weekly([store.today.weekday]); case .monthly: .monthly(day: store.today.day) }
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
