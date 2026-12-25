import DaykeepDomain
import DaykeepServices
import SwiftUI

struct AISettings: View {
    @Environment(DaykeepStore.self) private var store
    @State private var key = ""
    @State private var problem: String?
    @State private var testing = false
    @FocusState private var focused: Bool

    var body: some View {
        if let ai = store.ai {
            SettingsPage(title: "AI") {
                if ai.hasKey {
                    SettingRow("Groq key", "Kept in your Mac’s keychain") { Button("Remove") { do { try ai.disconnect() } catch { problem = error.localizedDescription } }.buttonStyle(BoxButton()) }
                    SettingRow("Model") {
                        Picker("Model", selection: store.setting(\.aiModel)) { ForEach(ai.models.contains(store.settings.aiModel) ? ai.models : [store.settings.aiModel] + ai.models, id: \.self) { Text($0).tag($0) } }.labelsHidden().frame(maxWidth: 260)
                    }
                } else {
                    SettingRow("Groq key", "Kept in your Mac’s keychain. AI is off until you add one.") { SecureField("Groq key", text: $key, prompt: Text(verbatim: "gsk_…").foregroundStyle(Palette.soft)).focused($focused).modifier(FieldBox(focused: focused, height: 34, radius: 7)).frame(width: 220).onSubmit { connect(ai) } }
                    SettingRow("", line: false) {
                        HStack(spacing: 14) {
                            if testing { ProgressView().controlSize(.small) }
                            Link("Get a key", destination: URL(string: "https://console.groq.com/keys")!)
                            Button("Test and save") { connect(ai) }.buttonStyle(BoxButton(kind: .main)).disabled(key.trimmingCharacters(in: .whitespaces).isEmpty || testing)
                        }
                    }
                }
                if let problem { Text(problem).font(.system(size: 14)).foregroundStyle(Palette.danger).padding(.bottom, 8) }
                Text("When you add a task, AI may").font(Heading.day).padding(.top, 18).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                Group {
                    SettingToggle("Find the day or time", "Only when Daykeep didn’t find one in what you typed", isOn: store.setting(\.aiTimes))
                    SettingToggle("Choose a label", "One of yours, if it clearly fits", isOn: store.setting(\.aiLabels))
                    SettingToggle("Improve the wording", "Changes your text: corrects spelling and makes it clearer. ⌘Z brings your words back.", isOn: store.setting(\.aiWording))
                }.disabled(!ai.isOn)
                Text("When AI is on, the text of the tasks and notes it works on is sent to Groq, along with your labels, their words and today’s date. Nothing else is sent.").note().fixedSize(horizontal: false, vertical: true).padding(.top, 12)
            }.task { await ai.loadModels() }
        }
    }

    private func connect(_ ai: AIController) {
        guard !testing, !key.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        testing = true; problem = nil
        Task {
            do { try await ai.connect(key); key = "" } catch { problem = (error as? AIError)?.message ?? error.localizedDescription }
            testing = false
        }
    }
}

struct BrainDumpView: View {
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var text = ""
    @State private var found: [Draft] = []
    @State private var problem: String?
    @FocusState private var focused: Bool
    struct Draft: Identifiable { let id = UUID(); var input: ParsedInput, keep = true }

    var body: some View {
        let busy = store.ai?.busy != nil, kept = found.filter(\.keep).count
        VStack(alignment: .leading, spacing: 12) {
            Text(found.isEmpty ? "Brain dump" : "\(found.count) task\(found.count == 1 ? "" : "s") found").font(Heading.window)
            Text(found.isEmpty ? "Write it messy. You’ll check the tasks before anything is added." : "Click a task to change it. Untick what you don’t want.").foregroundStyle(Palette.soft)
            if found.isEmpty {
                TextEditor(text: $text).font(.system(size: 15)).scrollContentBackground(.hidden).focused($focused).padding(10).frame(height: 220).background(Palette.background, in: .rect(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(focused ? Palette.accent : Palette.outline) }
                if let problem { Text(problem).foregroundStyle(Palette.danger).fixedSize(horizontal: false, vertical: true) }
            } else {
                ScrollView { VStack(alignment: .leading, spacing: 0) { ForEach($found) { row($0) } }.padding(2) }.frame(maxHeight: 340).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                if !found.isEmpty { Button("Back to notes") { found = [] }.buttonStyle(BoxButton()) }
                if busy { ProgressView().controlSize(.small); Text("Reading…").note() }
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction).buttonStyle(BoxButton())
                if found.isEmpty { Button("Turn into tasks", action: find).keyboardShortcut(.return).buttonStyle(BoxButton(kind: .main)).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy) }
                else { Button("Add \(kept) task\(kept == 1 ? "" : "s")") { store.addAll(found.filter(\.keep).map(\.input)); close() }.keyboardShortcut(.defaultAction).buttonStyle(BoxButton(kind: .main)).disabled(kept == 0) }
            }.padding(.top, 4)
        }.padding(26).frame(width: 600).background(Palette.background).daykeepText().onAppear { focused = true }
    }

    private func row(_ d: Binding<Draft>) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button { d.wrappedValue.keep.toggle() } label: { CheckMark(on: d.wrappedValue.keep) }.buttonStyle(.plain).padding(.top, 1).accessibilityLabel("Add \(d.wrappedValue.input.text)").accessibilityValue(d.wrappedValue.keep ? "Yes" : "No")
            VStack(alignment: .leading, spacing: 1) {
                TextField("Task", text: d.input.text).textFieldStyle(.plain).font(.system(size: 16))
                HintLine(input: d.wrappedValue.input, guesses: false)
            }
        }.padding(.vertical, 8).opacity(d.wrappedValue.keep ? 1 : 0.6)
    }

    private func find() {
        problem = nil
        Task {
            let labels = store.labels
            guard let tasks = await store.ai?.run("Reading…", { [text] in try await $0.tasks(from: text, labels: labels) }) else { problem = store.notice?.text ?? "That didn’t work. Your notes are still here."; return }
            found = tasks.map { Draft(input: $0) }; if tasks.isEmpty { problem = "No tasks in there." }
        }
    }
}
