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
        VStack(alignment: .leading, spacing: 18) {
            Text(store.templates.contains { $0.id == template.id } ? "Edit template" : "New template").font(Heading.window)
            FormRow(title: "Name", width: 70) {
                TextField("Name", text: $template.name, prompt: Text(verbatim: "Release day").foregroundStyle(Palette.soft)).focused($focus, equals: .name).modifier(FieldBox(focused: focus == .name, height: 34, radius: 7))
                if taken { Text("There’s already a template called that.").font(.system(size: 14)).foregroundStyle(Palette.danger) } else if !template.command.isEmpty { Text("Type /\(template.command) in any add field to use it.").note() }
            }
            FormRow(title: "Tasks", width: 70) {
                TextEditor(text: $template.text).font(.system(size: 15)).scrollContentBackground(.hidden).focused($focus, equals: .text).padding(8).frame(height: 200).background(Palette.background, in: .rect(cornerRadius: 7))
                    .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(focus == .text ? Palette.accent : Palette.outline, lineWidth: focus == .text ? 2 : 1) }
                Text("One task per line. Start a line with a space to make it a step. “!h”, “@work” and “tomorrow at 10am” work here too, and count from the day you use it.").note().fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction).buttonStyle(BoxButton())
                Button("Save") { store.saveTemplate(template); close() }.keyboardShortcut(.return).buttonStyle(BoxButton(kind: .main)).disabled(template.command.isEmpty || template.lines.isEmpty || taken)
            }
        }.padding(26).frame(width: 560).background(Palette.background).daykeepText().onAppear { focus = template.name.isEmpty ? .name : .text }
    }
}

struct TemplateSettings: View {
    @Environment(DaykeepStore.self) private var store
    @State private var editing: Template?

    var body: some View {
        SettingsPage(title: "Templates") {
            Text("Lists you use again and again. Type / in any add field, or right-click a card and choose Save as Template.").foregroundStyle(Palette.soft).fixedSize(horizontal: false, vertical: true).padding(.bottom, 14)
            ForEach(store.templates) { t in
                HStack(spacing: 14) {
                    Text(t.name); Spacer()
                    Text("/\(t.command), \(t.lines.count) task\(t.lines.count == 1 ? "" : "s")").note().lineLimit(1)
                    MoreMenu { Button("Edit Template…") { editing = t }; Button("Delete Template", role: .destructive) { store.deleteTemplate(t.id) } }
                }.frame(minHeight: 52).overlay(alignment: .top) { Palette.line.frame(height: 1) }
            }
            Button("New template…") { editing = Template(name: "") }.buttonStyle(BoxButton()).padding(.top, 8)
        }.sheet(item: $editing) { TemplateEditor(template: $0) { editing = nil } }
    }
}
