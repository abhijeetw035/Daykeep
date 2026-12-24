import DaykeepDomain
import DaykeepServices
import SwiftUI

struct AISettings: View {
    @Environment(DaykeepStore.self) private var store
    @State private var key = ""
    @State private var problem: String?
    @State private var testing = false

    var body: some View {
        if let ai = store.ai {
            Form {
                Section {
                    if ai.hasKey {
                        LabeledContent("Groq key") { HStack { Text("Saved in your keychain").foregroundStyle(Palette.soft); Button("Remove") { do { try ai.disconnect() } catch { problem = error.localizedDescription } } } }
                        Picker("Model", selection: store.setting(\.aiModel)) {
                            ForEach(ai.models.contains(store.settings.aiModel) ? ai.models : [store.settings.aiModel] + ai.models, id: \.self) { Text($0).tag($0) }
                        }
                    } else {
                        SecureField("Groq key", text: $key, prompt: Text(verbatim: "gsk_…"))
                        HStack {
                            Link("Get a key", destination: URL(string: "https://console.groq.com/keys")!)
                            Spacer()
                            if testing { ProgressView().controlSize(.small) }
                            Button("Test and Save") { connect(ai) }.disabled(key.trimmingCharacters(in: .whitespaces).isEmpty || testing)
                        }
                    }
                    if let problem { Text(problem).font(.caption).foregroundStyle(Palette.high) }
                } footer: {
                    Text("AI is optional and off until you add a key. When it’s on, the text of the tasks and notes it works on is sent to Groq, along with your labels, their words and today’s date. Nothing else is sent.").foregroundStyle(Palette.soft).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                }
                Section("When you add a task") {
                    Toggle("Find a day or time Daykeep missed", isOn: store.setting(\.aiTimes))
                    Toggle("Choose a label", isOn: store.setting(\.aiLabels))
                }.disabled(!ai.isOn)
            }.formStyle(.grouped).task { await ai.loadModels() }
        }
    }

    private func connect(_ ai: AIController) {
        testing = true; problem = nil
        Task {
            do { try await ai.connect(key); key = "" } catch { problem = (error as? AIError)?.message ?? error.localizedDescription }
            testing = false
        }
    }
}

struct BrainDumpButton: View {
    @Environment(DaykeepStore.self) private var store
    @State private var shown = false
    var body: some View {
        if store.ai?.isOn == true { Button("Brain Dump", systemImage: "sparkles") { shown = true }.help("Turn messy notes into tasks").sheet(isPresented: $shown) { BrainDumpView { shown = false } } }
    }
}

struct BrainDumpView: View {
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var text = ""
    @State private var found: [Draft] = []
    @State private var nothing = false
    struct Draft: Identifiable { let id = UUID(); var input: ParsedInput, keep = true }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(found.isEmpty ? "Brain Dump" : "Found \(found.count) task\(found.count == 1 ? "" : "s")").font(.title3.weight(.semibold))
            if found.isEmpty {
                Text("Write or paste anything: meeting notes, a chat, thoughts. AI picks out the tasks, and you choose which to add.").font(.callout).foregroundStyle(Palette.soft)
                TextEditor(text: $text).font(.body).frame(height: 220).overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.line) }
                if nothing { Text("No tasks in there.").foregroundStyle(Palette.soft) }
            } else {
                ScrollView { VStack(alignment: .leading, spacing: 9) { ForEach($found) { row($0) } }.padding(2) }.frame(height: 260)
            }
            HStack {
                if store.ai?.busy != nil { ProgressView().controlSize(.small); Text("Reading…").foregroundStyle(Palette.soft) }
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                if found.isEmpty { Button("Find Tasks", action: find).keyboardShortcut(.defaultAction).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.ai?.busy != nil) }
                else { Button("Add \(found.filter(\.keep).count)") { store.addAll(found.filter(\.keep).map(\.input)); close() }.keyboardShortcut(.defaultAction).disabled(!found.contains(where: \.keep)) }
            }
        }.padding(18).frame(width: 520)
    }

    private func row(_ d: Binding<Draft>) -> some View {
        HStack(alignment: .top) {
            Toggle("Add", isOn: d.keep).labelsHidden()
            VStack(alignment: .leading, spacing: 4) {
                TextField("Task", text: d.input.text).textFieldStyle(.plain)
                HintChips(input: d.wrappedValue.input)
            }
        }.opacity(d.wrappedValue.keep ? 1 : 0.5)
    }

    private func find() {
        Task {
            let labels = store.labels
            guard let tasks = await store.ai?.run("Reading…", { [text] in try await $0.tasks(from: text, labels: labels) }) else { return }
            found = tasks.map { Draft(input: $0) }; nothing = tasks.isEmpty
        }
    }
}
