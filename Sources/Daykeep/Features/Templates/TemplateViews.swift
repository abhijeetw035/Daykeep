import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Offered while "/re" is being typed.
struct TemplateHint: View {
    let text: String
    let pick: (Template) -> Void
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        let found = Template.matching(text, in: store.templates)
        FlowLayout(spacing: 16, lineSpacing: 4) {
            if let t = Template.named(text, in: store.templates) { Detail(text: "Adds \(t.lines.count) task\(t.lines.count == 1 ? "" : "s") from “\(t.name)”", icon: "list.bullet.rectangle") }
            else if store.templates.isEmpty { Text("No templates yet. Make one in Settings › Templates.") }
            else if found.isEmpty { Text("No template with that name.") }
            else { ForEach(found.prefix(5)) { t in Button("/\(t.command)") { pick(t) }.buttonStyle(.plain).foregroundStyle(Palette.ink).fontWeight(.semibold) } }
        }.note()
    }

    /// What Return means: the exact template, or the first that fits.
    @MainActor static func chosen(_ text: String, _ store: DaykeepStore) -> String {
        guard text.hasPrefix("/"), Template.named(text, in: store.templates) == nil, let first = Template.matching(text, in: store.templates).first else { return text }
        return "/\(first.command)"
    }
}

struct TemplateEditor: View {
    @State var template: Template
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @FocusState private var focus: Field?
    private enum Field { case name, text }

    var body: some View {
        let taken = store.templates.contains { $0.id != template.id && $0.command == template.command }
        VStack(alignment: .leading, spacing: 12) {
            Text(store.templates.contains { $0.id == template.id } ? "Edit template" : "New template").font(Heading.window).accessibilityAddTraits(.isHeader)
            RowGroup {
                GroupRow("Name", taken ? "There’s already a template called that" : template.command.isEmpty ? "" : "Type /\(template.command) in any add field to use it") { TextField("Name", text: $template.name, prompt: Text("")).textFieldStyle(.plain).placeholder("Release day", when: template.name.isEmpty).focused($focus, equals: .name).softField(220) }
            }
            TextEditor(text: $template.text).font(.system(size: 15)).scrollContentBackground(.hidden).focused($focus, equals: .text).padding(.vertical, 12).padding(.horizontal, 9).frame(height: 200).background(Palette.group, in: .rect(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Palette.hairline, lineWidth: 0.5) }.accessibilityLabel("Tasks")
            Text("One task per line. Start a line with a space to make it a step. “!h”, “@work” and “tomorrow at 10am” work here too, and count from the day you use it.").font(.system(size: 13)).foregroundStyle(Palette.soft).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2)
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction).buttonStyle(PanelButton())
                Button("Save") { store.saveTemplate(template); close() }.keyboardShortcut(.return).buttonStyle(PanelButton(kind: .main)).disabled(template.command.isEmpty || template.lines.isEmpty || taken)
            }
        }.windowSurface(width: 520).onAppear { focus = template.name.isEmpty ? .name : .text }
    }
}

struct TemplateSettings: View {
    @Environment(DaykeepStore.self) private var store
    @State private var editing: Template?

    var body: some View {
        SettingsPage(title: "Templates") {
            if !store.templates.isEmpty {
                RowGroup {
                    ForEach(store.templates) { t in
                        HStack(spacing: 12) {
                            Text(t.name); Spacer()
                            Text("/\(t.command), \(t.lines.count) task\(t.lines.count == 1 ? "" : "s")").font(.system(size: 14)).foregroundStyle(Palette.soft).lineLimit(1)
                            MoreMenu { Button("Edit template…") { editing = t }; Button("Delete template", role: .destructive) { store.deleteTemplate(t.id) } }
                        }.modifier(RowLine(height: 48))
                    }
                }
            }
            Text("Lists you use again and again. Type / in any add field, or right-click a card and choose Save as template.").font(.system(size: 13)).foregroundStyle(Palette.soft).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2)
            Button("New template…") { editing = Template(name: "") }.buttonStyle(PanelButton())
        }.sheet(item: $editing) { TemplateEditor(template: $0) { editing = nil } }
    }
}
