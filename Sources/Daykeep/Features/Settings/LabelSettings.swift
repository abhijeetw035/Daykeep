import DaykeepDomain
import DaykeepServices
import SwiftUI

struct LabelSettings: View {
    @Environment(DaykeepStore.self) private var store
    @State private var editing: TaskLabel?

    var body: some View {
        Form {
            Section {
                if store.labels.isEmpty { Text("Type @name in a task to make a label, or add one here.").foregroundStyle(Palette.soft) }
                ForEach(store.labels) { l in
                    HStack {
                        Circle().fill(Palette.fill(l.color)).strokeBorder(.primary.opacity(0.25)).frame(width: 14, height: 14)
                        VStack(alignment: .leading, spacing: 2) { Text(l.name); Text(Self.describe(l)).font(.caption).foregroundStyle(Palette.soft).lineLimit(2) }
                        Spacer()
                        IconButton(title: "Edit", icon: "pencil") { editing = l }
                        IconButton(title: "Delete", icon: "trash") { store.deleteLabel(l.id) }
                    }
                }
                Button("New Label…") { editing = TaskLabel(name: "", color: .fog) }
            }
        }.formStyle(.grouped).sheet(item: $editing) { LabelEditor(label: $0, isNew: store.label($0.id) == nil) { editing = nil } }
    }

    static func describe(_ l: TaskLabel) -> String {
        [l.hasLane ? "Own card each day" : "Stays on the General card", l.countsAsWork ? "in standup" : "not in standup", l.keywords.isEmpty ? nil : "words: \(l.keywords.joined(separator: ", "))"].compactMap { $0 }.joined(separator: " · ")
    }
}

/// A list of words edited as text separated by commas.
struct WordsField: View {
    let title: String
    @Binding var words: [String]
    var prompt = ""
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(title, text: $text, prompt: Text(verbatim: prompt), axis: .vertical).lineLimit(1...5).focused($focused)
            .onChange(of: words, initial: true) { if !focused { text = words.joined(separator: ", ") } }
            .onChange(of: text) { if focused { words = Self.split(text) } }
    }

    static func split(_ s: String) -> [String] {
        s.split(whereSeparator: { $0 == "," || $0.isNewline }).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.reduce(into: []) { if !$1.isEmpty, !$0.contains($1) { $0.append($1) } }
    }
}
