import DaykeepDomain
import DaykeepServices
import SwiftUI

struct LabelsSection: View {
    @Environment(DaykeepStore.self) private var store
    @State private var editing: TaskLabel?

    var body: some View {
        Section("Labels") {
            ForEach(store.labels) { l in
                Label { Text(l.name) } icon: { Circle().fill(Palette.fill(l.color)).strokeBorder(.primary.opacity(0.25)).frame(width: 12, height: 12) }
                    .tag(Page.label(l.id))
                    .contextMenu {
                        Button("Edit…") { editing = l }
                        Button("Delete", role: .destructive) { store.deleteLabel(l.id) }
                    }
            }
            Button("New Label…", systemImage: "plus") { editing = TaskLabel(name: "", color: .fog) }.buttonStyle(.plain).foregroundStyle(Palette.soft)
                // On one row, not the section: SwiftUI repeats a section's modifiers for every row, which opened one pop-up per row.
                .sheet(item: $editing) { LabelEditor(label: $0, isNew: store.label($0.id) == nil) { editing = nil } }
        }
    }
}

struct LabelEditor: View {
    @State var label: TaskLabel
    let isNew: Bool
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        Form {
            TextField("Name", text: $label.name)
            LabeledContent("Colour") { ColorSwatches(selected: $label.color) }
            Section {
                Toggle("Own card each day", isOn: $label.hasLane)
                if label.hasLane { WordsField(title: "Words", words: $label.keywords, prompt: "gym, run, dentist") }
            } footer: { if label.hasLane { Text("Tasks with one of these words go to this card on their own.").foregroundStyle(Palette.soft) } }
            Toggle("Counts as work", isOn: $label.countsAsWork).help("Tasks with this label appear in your standup")
        }
        .formStyle(.grouped).frame(width: 420)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close) }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { store.updateLabel(label); close() }.disabled(TaskLabel.clean(label.name).isEmpty) }
        }
    }
}

struct ColorSwatches: View {
    @Binding var selected: CardColor

    var body: some View {
        HStack(spacing: 5) {
            ForEach(CardColor.allCases, id: \.self) { c in
                Button { selected = c } label: {
                    Circle().fill(Palette.fill(c)).strokeBorder(.primary.opacity(c == selected ? 0.9 : 0.2), lineWidth: c == selected ? 2 : 1).frame(width: 19, height: 19)
                }.buttonStyle(.plain).help(c.rawValue.capitalized).accessibilityLabel(c.rawValue).accessibilityAddTraits(c == selected ? .isSelected : [])
            }
        }
    }
}

/// Moves a task between the cards of one day.
struct LaneMenu: View {
    let task: TaskItem, lane: UUID?
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        let lanes = store.labels.filter { $0.hasLane && $0.id != lane }
        if lane != nil || !lanes.isEmpty {
            Menu("Move to Card") {
                if lane != nil { Button("General") { store.moveToLane(task.id, nil) } }
                ForEach(lanes) { l in Button(l.name) { store.moveToLane(task.id, l.id) } }
            }
        }
    }
}

struct LabelMenu: View {
    let selected: [UUID]
    let toggle: (UUID) -> Void
    /// Set where a new label can be typed in the same place.
    var add: ((String) -> Void)?
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        Menu("Labels", systemImage: "tag") {
            ForEach(store.labels) { l in Toggle(l.name, isOn: Binding { selected.contains(l.id) } set: { _ in toggle(l.id) }) }
            if let add {
                let ideas = ["work", "home", "errands"].filter { i in !store.labels.contains { $0.name == i } }
                if !ideas.isEmpty { Divider() }
                ForEach(ideas, id: \.self) { i in Button("Add “\(i)”") { add(i) } }
            } else if store.labels.isEmpty { Text("Type @name in a task to make a label") }
        }
    }
}
