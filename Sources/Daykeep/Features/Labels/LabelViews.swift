import DaykeepDomain
import DaykeepServices
import SwiftUI

extension TaskLabel { static var new: TaskLabel { TaskLabel(name: "", color: .fog) } }

struct LabelEditor: View {
    @State var label: TaskLabel
    let isNew: Bool
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isNew ? "New label" : "Edit label").font(Heading.window).accessibilityAddTraits(.isHeader)
            RowGroup {
                GroupRow("Name") { TextField("Name", text: $label.name, prompt: Text("")).textFieldStyle(.plain).placeholder("Garden", when: label.name.isEmpty).focused($focused).softField(230) }
                HStack(alignment: .top) { Text("Colour"); Spacer(); ColorSwatches(selected: label.color, dots: true, size: 24, gap: 12) { label.color = $0 } }.padding(.vertical, 11).modifier(RowLine())
                HStack(alignment: .top, spacing: 14) { Text("Words").padding(.top, 3); WordChips(words: $label.keywords).frame(maxWidth: .infinity, alignment: .trailing) }.padding(.vertical, 9).modifier(RowLine())
            }
            Text(label.hasLane ? "New tasks with one of these words get this label." : "Words only work when the label has its own card.").font(.system(size: 13)).foregroundStyle(Palette.soft).padding(.horizontal, 2)
            RowGroup {
                GroupSwitch("Its own card each day", isOn: $label.hasLane)
                GroupSwitch("Counts as work, so it goes in Standup", isOn: $label.countsAsWork)
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction).buttonStyle(PanelButton())
                Button(isNew ? "Create label" : "Save") { store.updateLabel(label); close() }.keyboardShortcut(.defaultAction).buttonStyle(PanelButton(kind: .main)).disabled(TaskLabel.clean(label.name).isEmpty)
            }.padding(.top, 2)
        }.windowSurface(width: 440).onAppear { focused = isNew }
    }
}

/// Words as small chips. Click one to take it out, or the plus to add more.
struct WordChips: View {
    @Binding var words: [String]
    @State private var typing = false
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        FlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(words, id: \.self) { w in Chip(word: w) { words.removeAll { $0 == w } } }
            if typing {
                TextField("New word", text: $text, prompt: Text("")).textFieldStyle(.plain).placeholder("word", when: text.isEmpty).focused($focused).frame(width: 90).padding(.horizontal, 10).frame(height: 26).overlay { Capsule().strokeBorder(Palette.accent) }
                    .onSubmit { if text.isEmpty { typing = false } else { add(); focused = true } }.onExitCommand { text = ""; typing = false }.onChange(of: focused) { if !focused { add(); typing = false } }
            } else { Button("Add a word", systemImage: "plus") { typing = true; focused = true }.labelStyle(.iconOnly).buttonStyle(RoomStyle(width: 26, height: 26)).font(.system(size: 12)).help("Add a word") }
        }
    }

    private func add() { words += WordsField.split(text).filter { !words.contains($0) }; text = "" }

    private struct Chip: View {
        let word: String
        let remove: () -> Void
        @State private var hovering = false
        var body: some View {
            Button(action: remove) { Text(word).strikethrough(hovering).padding(.horizontal, 10).frame(height: 26).background(Palette.control, in: .capsule).contentShape(.capsule) }
                .buttonStyle(.plain).onHover { hovering = $0 }.help("Remove").accessibilityLabel("Remove \(word)")
        }
    }
}

struct LabelMenu: View {
    let selected: [UUID]
    let toggle: (UUID) -> Void
    /// Set where a common label can be added in one step.
    var add: ((String) -> Void)?
    var create: (() -> Void)?
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        Menu("Label", systemImage: "tag") {
            ForEach(store.labels) { l in Toggle(l.title, isOn: Binding { selected.contains(l.id) } set: { _ in toggle(l.id) }) }
            if let add {
                let ideas = ["work", "home", "errands"].filter { i in !store.labels.contains { $0.name == i } }
                if !ideas.isEmpty { Divider() }
                ForEach(ideas, id: \.self) { i in Button("Add “\(i.capitalized)”") { add(i) } }
            } else if store.labels.isEmpty, create == nil { Text("Type @name in a task to make a label") }
            if let create { Divider(); Button("New label…", action: create) }
        }
    }
}
