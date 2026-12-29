import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Shows what was understood, before Return is pressed.
struct HintLine: View {
    let input: ParsedInput
    /// A priority nobody typed is only worth saying when it isn't the usual one.
    var guesses = true
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        FlowLayout(spacing: 16, lineSpacing: 4) {
            let p = input.priority ?? store.settings.priorityEngine.priority(for: input.text)
            if input.priority != nil || (guesses && p != .mid) { HStack(spacing: 6) { PriorityDot(priority: p); Text("\(p.name.capitalized) priority") } }
            if let when { Detail(text: when.text, icon: when.icon) }
            if let f = input.frequency { Detail(text: RuleEngine.title(f), icon: "repeat") }
            if input.blocker { Detail(text: "Blocked", icon: "nosign") }
            if input.labels.isEmpty, let l = store.label(KeywordStep().lane(for: input.text, labelIDs: [], labels: store.labels)) { LabelTag(label: l) }
            ForEach(input.labels, id: \.self) { name in
                if let known = store.labels.first(where: { $0.name == name }) { LabelTag(label: known) } else { Detail(text: "New label “\(name)”", icon: "plus") }
            }
            if let n = IssueNumber.split(input.text).number { Detail(text: "Issue #\(n)", icon: "link") }
        }.note()
    }

    private var when: (text: String, icon: String)? {
        if let s = input.delay { return ("Reminder in \(s < 3600 ? "\(Int(s / 60)) min" : "\((s / 3600).formatted()) h")", "bell") }
        let day = input.due.map { $0 < store.today ? "\(DayFormat.day($0, today: store.today)) has passed" : DayFormat.relative($0, today: store.today) }
        if let t = input.time { return ("\(day ?? "Reminder") at \(t.clock)", "bell") }
        return day.map { ($0, "calendar") }
    }
}

/// The "add a task" field on the board and other pages, with the line of hints under it.
struct AddField: View {
    let prompt: String
    /// The cursor jumps here whenever this changes.
    var focusTrigger = 0
    /// Before typing, a page can show what is possible.
    var teaches = false
    let add: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(prompt, text: $text, prompt: Text("")).placeholder(prompt, when: text.isEmpty).font(.system(size: 16)).focused($focused).modifier(FieldBox(focused: focused)).onSubmit(submit)
                .onExitCommand { if text.isEmpty { focused = false } else { text = "" } }.onChange(of: focusTrigger) { focused = true }
            Group {
                if text.hasPrefix("/") { TemplateHint(text: text) { text = "/\($0.command)"; submit() } }
                else if !text.trimmingCharacters(in: .whitespaces).isEmpty { HintLine(input: store.parse(text)) }
                else if focused, teaches { FlowLayout(spacing: 16, lineSpacing: 4) { ForEach(["!h !m !l priority", "at 4pm", "every friday", "tomorrow", store.labels.first.map { "#\($0.name) label" } ?? "@home label"] + (store.templates.isEmpty ? [] : ["/ template"]), id: \.self) { Text(verbatim: $0) } }.note() }
                else { Color.clear.frame(height: 1) }
            }.padding(.horizontal, 18).frame(minHeight: 18, alignment: .topLeading) // always there, so the page doesn't jump
        }.frame(maxWidth: 600, alignment: .leading)
    }

    private func submit() {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        add(TemplateHint.chosen(text, store)); text = ""; focused = true
    }
}

/// "+ Add" that turns into a field.
struct QuickAddRow: View {
    let title: String
    let add: (String) -> Void
    @State private var typing = false
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        if typing {
            TextField(title, text: $text, prompt: Text("")).placeholder("New task, then Return", when: text.isEmpty).focused($focused).modifier(FieldBox(focused: focused, height: 40, radius: 10))
                .onAppear { focused = true }.onSubmit { save(); focused = true }.onExitCommand { text = ""; typing = false }.onChange(of: focused) { if !focused { save(); typing = false } }
        } else { Button { typing = true } label: { Text("+ Add").foregroundStyle(Palette.soft).frame(minHeight: 44).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(title) }
    }

    private func save() { if !text.trimmingCharacters(in: .whitespaces).isEmpty { add(text) }; text = "" }
}
