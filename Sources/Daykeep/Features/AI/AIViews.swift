import AppKit
import DaykeepDomain
import DaykeepServices
import SwiftUI

struct AISettings: View {
    @Environment(DaykeepStore.self) private var store
    @State private var key = ""
    @State private var service: AIService?
    @State private var address = ""
    @State private var problem: String?
    @State private var testing = false
    @FocusState private var focused: Bool

    var body: some View {
        if let ai = store.ai {
            SettingsPage(title: "AI") {
                let found = service ?? AIService.of(key: key)
                RowGroup {
                    if ai.hasKey {
                        GroupRow("Service", store.settings.aiService == .other ? store.settings.aiAddress : "") { Text(store.settings.aiService?.name ?? "").foregroundStyle(Palette.soft) }
                        GroupRow("Key", "In your Mac’s Keychain") { Button("Remove") { do { try ai.disconnect(); problem = nil; service = nil } catch { problem = error.localizedDescription } }.buttonStyle(PanelButton()) }
                        GroupRow("Model", "A smaller one is faster and costs less") { PopUp(title: "Model", selection: store.setting(\.aiModel), options: (ai.models.contains(store.settings.aiModel) ? ai.models : [store.settings.aiModel] + ai.models).map { ($0, $0) }) }
                    } else {
                        GroupRow("Your key", "From Claude, OpenAI, Gemini, Groq or another service. Kept in your Mac’s Keychain.") { SecureField("Your key", text: $key, prompt: Text("")).textFieldStyle(.plain).placeholder("Paste it here", when: key.isEmpty).focused($focused).softField(220).onSubmit { connect(ai) } }
                        GroupRow("Service") { PopUp(title: "Service", selection: Binding { found } set: { service = $0 }, options: [(nil, key.isEmpty ? "Found from your key" : "Choose…")] + AIService.allCases.map { ($0, $0 == .other ? "Other…" : $0.name) }) }
                        if found == .other { GroupRow("Address", "Any service that works like OpenAI’s. A model on this Mac needs no key.") { TextField("Address", text: $address, prompt: Text("")).textFieldStyle(.plain).placeholder("http://localhost:11434/v1", when: address.isEmpty).softField(260).onSubmit { connect(ai) } } }
                    }
                }.onChange(of: key) { if let s = AIService.of(key: key) { service = s } }
                if let problem { GroupNote(problem, danger: true) }
                if !ai.hasKey {
                    HStack(spacing: 8) {
                        if let page = found?.keyPage, let url = URL(string: page) { Button("Get a \(found?.name ?? "") key") { NSWorkspace.shared.open(url) }.buttonStyle(PanelButton()) }
                        Button("Test and save") { connect(ai) }.buttonStyle(PanelButton(kind: .main)).disabled(key.trimmingCharacters(in: .whitespaces).isEmpty && found != .other || testing)
                        if testing { ProgressView().controlSize(.small) }
                    }
                }
                Text("When you add a task, AI may").fontWeight(.semibold).padding(.top, 6).padding(.bottom, -4).accessibilityAddTraits(.isHeader)
                RowGroup {
                    GroupSwitch("Find the day or time", "Only when Daykeep didn’t find one in what you typed", isOn: store.setting(\.aiTimes))
                    GroupSwitch("Choose a label", "Work and personal stay apart. Makes a Work label if you have none.", isOn: store.setting(\.aiLabels))
                    GroupSwitch("Improve the wording", "Changes your text: corrects spelling and makes it clearer. ⌘Z brings your words back.", isOn: store.setting(\.aiWording))
                }.disabled(!ai.isOn)
                GroupNote("When AI is on, the text of the tasks and notes it works on is sent to \(ai.hasKey ? ai.name : "the service you choose"), along with the names of your labels and today’s date. In the AI panel, only what the tags show, what you type and that chat are sent. Nothing else is.")
            }.task { await ai.loadModels() }
        }
    }

    private func connect(_ ai: AIController) {
        guard !testing, service == .other || !key.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        testing = true; problem = nil
        Task {
            do { try await ai.connect(key, service: service, address: address); key = "" } catch { problem = (error as? AIError)?.message((service ?? AIService.of(key: key))?.name ?? "The service") ?? error.localizedDescription }
            testing = false
        }
    }
}
