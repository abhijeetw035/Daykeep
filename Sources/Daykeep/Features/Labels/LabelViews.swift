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
        VStack(alignment: .leading, spacing: 18) {
            Text(isNew ? "New label" : "Edit label").font(Heading.window)
            FormRow(title: "Name", width: 110) { TextField("Name", text: $label.name).focused($focused).modifier(FieldBox(focused: focused, height: 34, radius: 7)) }
            FormRow(title: "Colour", width: 110) { ColorSwatches(selected: label.color, dots: true) { label.color = $0 } }
            FormRow(title: "Words", width: 110) {
                WordsField(title: "Words", words: $label.keywords, prompt: "plants, seeds, lawn")
                Text(label.hasLane ? "New tasks with one of these words go to this label’s card. Put a comma between words." : "Words only work with “Own card” on.").note().fixedSize(horizontal: false, vertical: true)
            }
            FormRow(title: "Own card", width: 110) { Toggle("Give it its own card each day", isOn: $label.hasLane).toggleStyle(TrailingSwitch()).padding(.top, 5) }
            FormRow(title: "Work", width: 110) { Toggle("Counts as work, so it goes in Standup", isOn: $label.countsAsWork).toggleStyle(TrailingSwitch()).padding(.top, 5) }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction).buttonStyle(BoxButton())
                Button(isNew ? "Create label" : "Save") { store.updateLabel(label); close() }.keyboardShortcut(.defaultAction).buttonStyle(BoxButton(kind: .main)).disabled(TaskLabel.clean(label.name).isEmpty)
            }
        }.padding(26).frame(width: 560).background(Palette.background).daykeepText().onAppear { focused = isNew }
    }
}

/// A switch with its words after it.
struct TrailingSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 14) { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch).labelsHidden(); configuration.label.accessibilityHidden(true) }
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
            if let create { Divider(); Button("New Label…", action: create) }
        }
    }
}
