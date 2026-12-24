import DaykeepDomain
import DaykeepServices
import SwiftUI

extension Rule.Frequency {
    /// The usual choices for something that happens on `day`.
    static func common(for day: LocalDate) -> [Rule.Frequency] { [.daily, .weekdays, .weekly([day.weekday]), .monthly(day: day.day)] }
    var title: String { let s = RuleEngine.describe(self, time: nil); return s.prefix(1).uppercased() + s.dropFirst() }
}

struct RepeatMenu: View {
    let task: TaskItem, day: LocalDate
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        Menu("Repeat") {
            ForEach(Rule.Frequency.common(for: day), id: \.title) { f in Button(f.title) { store.repeatTask(task.id, f) } }
            if let r = task.ruleID { Divider(); Button("Stop Repeating") { store.deleteRule(r) } }
        }
    }
}

struct SuggestionBanner: View {
    let suggestion: RepeatSuggestion
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        HStack {
            Label("You add “\(suggestion.text)” often. Repeat it \(RuleEngine.describe(suggestion.frequency, time: nil))?", systemImage: "repeat").lineLimit(2)
            Spacer()
            Button("Repeat") { store.acceptSuggestion() }
            Button("No thanks") { store.dismissSuggestion() }.buttonStyle(.borderless)
        }.padding(12).background(Palette.raised, in: .rect(cornerRadius: 10)).frame(maxWidth: 640)
    }
}

struct RepeatingView: View {
    @Environment(DaykeepStore.self) private var store
    @State private var editing: Rule?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Repeating").font(.title2.weight(.semibold))
                AddField(prompt: "Add a repeating task…  try “Standup every weekday at 10:25am”") { store.add(store.parse($0).frequency == nil ? "\($0) every day" : $0) }
                    .padding(12).background(Palette.raised, in: .rect(cornerRadius: 10))
                if store.rules.isEmpty { ContentUnavailableView("Nothing repeats yet", systemImage: "repeat").frame(maxWidth: .infinity).padding(.top, 50) }
                ForEach(store.rules) { rule in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(rule.text)
                            FlowLayout {
                                Chip(text: RuleEngine.describe(rule.frequency, time: rule.time), icon: "repeat")
                                ForEach(rule.labelIDs.compactMap(store.label)) { Chip(text: $0.name, fill: Palette.fill($0.color)) }
                            }
                        }
                        Spacer()
                        IconButton(title: "Edit", icon: "pencil") { editing = rule }
                        IconButton(title: "Stop repeating", icon: "trash") { store.deleteRule(rule.id) }
                    }.padding(12).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.line) }
                }
            }.padding(24).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
        }
        .sheet(item: $editing) { RuleEditor(rule: $0) { editing = nil } }
    }
}

struct RuleEditor: View {
    enum Kind: String, CaseIterable, Identifiable { case daily = "Every day", weekdays = "Every weekday", weekly = "On chosen days", monthly = "Every month"; var id: Self { self } }

    @State var rule: Rule
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        Form {
            TextField("Task", text: $rule.text)
            Picker("Repeats", selection: kind) { ForEach(Kind.allCases) { Text($0.rawValue).tag($0) } }
            if case .weekly(let days) = rule.frequency {
                LabeledContent("Days") {
                    HStack(spacing: 4) {
                        ForEach([1, 2, 3, 4, 5, 6, 0].compactMap(Weekday.init(rawValue:)), id: \.self) { d in
                            Toggle(d.short, isOn: Binding { days.contains(d) } set: { on in
                                let new = on ? (days + [d]).sorted() : days.filter { $0 != d }
                                if !new.isEmpty { rule.frequency = .weekly(new) }
                            }).toggleStyle(.button)
                        }
                    }
                }
            }
            if case .monthly(let d) = rule.frequency {
                Stepper("On day \(d)", value: Binding { d } set: { rule.frequency = .monthly(day: $0) }, in: 1...31)
                if d > 28 { Text("Shorter months use their last day.").font(.caption).foregroundStyle(Palette.soft) }
            }
            Toggle("Remind me", isOn: Binding { rule.time != nil } set: { rule.time = $0 ? TimeOfDay(9) : nil })
            if let time = rule.time { TimePicker(title: "At", time: Binding { time } set: { rule.time = $0 }) }
        }
        .formStyle(.grouped).frame(width: 460)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close) }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { store.saveRule(rule); close() }.disabled(rule.text.trimmingCharacters(in: .whitespaces).isEmpty) }
        }
    }

    private var kind: Binding<Kind> {
        Binding {
            switch rule.frequency { case .daily: .daily; case .weekdays: .weekdays; case .weekly: .weekly; case .monthly: .monthly }
        } set: {
            rule.frequency = switch $0 { case .daily: .daily; case .weekdays: .weekdays; case .weekly: .weekly([store.today.weekday]); case .monthly: .monthly(day: store.today.day) }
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
