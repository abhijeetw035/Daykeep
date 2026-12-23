import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Shows what the parser understood, before Return is pressed.
struct HintChips: View {
    let input: ParsedInput
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        FlowLayout {
            let p = input.priority ?? store.settings.priorityEngine.priority(for: input.text)
            Chip(text: p.name + (input.priority == nil ? " (auto)" : ""), icon: "circle.fill", tint: Palette.dot(p))
            if let d = input.due { Chip(text: d < store.today ? "\(DayFormat.day(d, today: store.today)) has passed" : DayFormat.relative(d, today: store.today), icon: d < store.today ? "exclamationmark.triangle" : "calendar") }
            if let t = input.time { Chip(text: t.short, icon: "bell") }
            if let s = input.delay { Chip(text: s < 3600 ? "in \(Int(s / 60)) min" : "in \((s / 3600).formatted()) h", icon: "bell") }
            if let f = input.frequency { Chip(text: RuleEngine.describe(f, time: nil), icon: "repeat") }
            if input.blocker { Chip(text: "Blocker", icon: "flag") }
            if input.labels.isEmpty, let l = store.label(KeywordStep().lane(for: input.text, labelIDs: [], labels: store.labels)) { Chip(text: "\(l.name) (auto)", icon: "tag", fill: Palette.fill(l.color)) }
            ForEach(input.labels, id: \.self) { name in
                let known = store.labels.first { $0.name == name }
                Chip(text: known == nil ? "\(name) (new)" : name, icon: "tag", fill: Palette.fill(known?.color ?? .chalk))
            }
        }
    }
}

/// The "add a task" field, used on the board, in the editor and in the week.
struct AddField: View {
    let prompt: String
    var showsHints = true
    /// The cursor jumps here whenever this changes.
    var focusTrigger = 0
    let add: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(prompt, text: $text).textFieldStyle(.plain).focused($focused).onChange(of: focusTrigger) { focused = true }.onSubmit {
                guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                add(text); text = ""
            }
            if showsHints, !text.trimmingCharacters(in: .whitespaces).isEmpty { HintChips(input: store.parse(text)) }
        }
    }
}
