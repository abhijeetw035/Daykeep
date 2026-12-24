import DaykeepDomain
import DaykeepServices
import SwiftUI

struct LabelSettings: View {
    @Environment(DaykeepStore.self) private var store
    @State private var editing: TaskLabel?

    var body: some View {
        SettingsPage(title: "Labels") {
            if store.labels.isEmpty { Text("Type @name in a task to make a label, or add one here.").foregroundStyle(Palette.soft).padding(.bottom, 12) }
            ForEach(store.labels) { l in
                HStack(spacing: 14) {
                    Dot(color: Palette.labelDot(l.color), size: 12); Text(l.title); Spacer()
                    Text(Self.describe(l)).note().lineLimit(1)
                    MoreMenu { Button("Edit Label…") { editing = l }; Button("Delete Label", role: .destructive) { store.deleteLabel(l.id) } }
                }.frame(minHeight: 52).overlay(alignment: .top) { Palette.line.frame(height: 1) }
            }
            Button("New label…") { editing = .new }.buttonStyle(BoxButton()).padding(.top, 8)
        }.sheet(item: $editing) { LabelEditor(label: $0, isNew: store.label($0.id) == nil) { editing = nil } }
    }

    static func describe(_ l: TaskLabel) -> String { (l.hasLane ? "Own card" : "Shares the Today card") + (l.countsAsWork ? ", counts as work" : "") }
}

/// A list of words edited as text separated by commas.
struct WordsField: View {
    let title: String
    @Binding var words: [String]
    var prompt = ""
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(title, text: $text, prompt: Text(verbatim: prompt).foregroundStyle(Palette.soft), axis: .vertical).lineLimit(1...5).focused($focused).padding(.vertical, 7).modifier(FieldBox(focused: focused, height: 34, radius: 7))
            .onChange(of: words, initial: true) { if !focused { text = words.joined(separator: ", ") } }
            .onChange(of: text) { if focused { words = Self.split(text) } }
    }

    static func split(_ s: String) -> [String] {
        s.split(whereSeparator: { $0 == "," || $0.isNewline }).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.reduce(into: []) { if !$1.isEmpty, !$0.contains($1) { $0.append($1) } }
    }
}
