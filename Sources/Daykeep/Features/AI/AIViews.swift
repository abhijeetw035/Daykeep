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
                        GroupRow("Key", "Kept only on this Mac") { Button("Remove") { do { try ai.disconnect(); problem = nil; service = nil } catch { problem = error.localizedDescription } }.buttonStyle(PanelButton()) }
                        GroupRow("Model", "A smaller one is faster and costs less") { PopUp(title: "Model", selection: store.setting(\.aiModel), options: (ai.models.contains(store.settings.aiModel) ? ai.models : [store.settings.aiModel] + ai.models).map { ($0, $0) }) }
                    } else {
                        GroupRow("Your key", "From Claude, OpenAI, Gemini, Groq or another service. Kept only on this Mac.") { SecureField("Your key", text: $key, prompt: Text("")).textFieldStyle(.plain).placeholder("Paste it here", when: key.isEmpty).focused($focused).softField(220).onSubmit { connect(ai) } }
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
                GroupNote("When AI is on, the text of the tasks and notes it works on is sent to \(ai.hasKey ? ai.name : "the service you choose"), along with your labels, their words and today’s date. When you use Ask AI, your open tasks are sent too. Nothing else is.")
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

struct BrainDumpView: View {
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var text = ""
    @State private var found: [Draft] = []
    @State private var problem: String?
    @FocusState private var focused: Bool
    struct Draft: Identifiable { let id = UUID(); var input: ParsedInput, keep = true }

    init(found: [Draft] = [], close: @escaping () -> Void) { self.close = close; _found = State(initialValue: found) }

    var body: some View {
        let busy = store.ai?.busy != nil, kept = found.filter(\.keep).count
        VStack(alignment: .leading, spacing: 12) {
            Text(found.isEmpty ? "Brain dump" : "\(found.count) task\(found.count == 1 ? "" : "s") found").font(Heading.window).accessibilityAddTraits(.isHeader)
            Text(found.isEmpty ? "Write it messy. You’ll check the tasks before anything is added." : "Click a task to change it. Untick what you don’t want.").foregroundStyle(Palette.soft)
            if found.isEmpty {
                TextEditor(text: $text).font(.system(size: 15)).scrollContentBackground(.hidden).focused($focused).padding(.vertical, 12).padding(.horizontal, 9).frame(height: 220).background(Palette.group, in: .rect(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Palette.hairline, lineWidth: 0.5) }.accessibilityLabel("Notes")
                if let problem { Text(problem).foregroundStyle(Palette.danger).fixedSize(horizontal: false, vertical: true) }
            } else {
                ScrollView { VStack(alignment: .leading, spacing: 0) { ForEach($found) { row($0) } }.padding(2) }.frame(maxHeight: 340).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                if !found.isEmpty { Button("Back to notes") { found = [] }.buttonStyle(PanelButton()) }
                if busy { ProgressView().controlSize(.small); Text("Reading…").foregroundStyle(Palette.soft) }
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction).buttonStyle(PanelButton())
                if found.isEmpty { Button("Turn into tasks", action: find).keyboardShortcut(.return).buttonStyle(PanelButton(kind: .main)).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy) }
                else { Button("Add \(kept) task\(kept == 1 ? "" : "s")") { store.addAll(found.filter(\.keep).map(\.input)); close() }.keyboardShortcut(.defaultAction).buttonStyle(PanelButton(kind: .main)).disabled(kept == 0) }
            }.padding(.top, 4)
        }.windowSurface(width: 600, padding: 26).onAppear { focused = true }
    }

    private func row(_ d: Binding<Draft>) -> some View {
        let p = d.wrappedValue.input, priority = p.priority ?? store.settings.priorityEngine.priority(for: p.text)
        return HStack(alignment: .top, spacing: 12) {
            Button { d.wrappedValue.keep.toggle() } label: { CheckMark(on: d.wrappedValue.keep) }.buttonStyle(.plain).padding(.top, 1).accessibilityLabel("Add \(p.text)").accessibilityValue(d.wrappedValue.keep ? "Yes" : "No")
            VStack(alignment: .leading, spacing: 1) {
                TextField("Task", text: d.input.text, axis: .vertical).textFieldStyle(.plain).font(.system(size: 16))
                FlowLayout(spacing: 12) {
                    let day = DayFormat.relative(p.due ?? store.today, today: store.today)
                    if let t = p.time { Detail(text: "\(day), \(t.clock)", icon: "bell") } else { Text(day) }
                    ForEach(p.labels, id: \.self) { n in if let l = store.labels.first(where: { $0.name == n }) { LabelTag(label: l) } }
                }.foregroundStyle(Palette.soft)
            }.opacity(d.wrappedValue.keep ? 1 : 0.6)
            if priority != .mid { PriorityDot(priority: priority).padding(.top, 6) }
        }.padding(.vertical, 8)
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

/// Say what you want in plain words. AI plans the changes, and nothing happens until you agree.
struct AskView: View {
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store
    @State private var text: String
    @State private var plan: AIPlan?
    @State private var left: Set<UUID> = []
    @State private var problem: String?
    @FocusState private var focused: Bool

    init(request: String, plan: AIPlan? = nil, close: @escaping () -> Void) { self.close = close; _text = State(initialValue: request); _plan = State(initialValue: plan) }

    var body: some View {
        let busy = store.ai?.busy != nil, chosen = plan?.steps.filter { !left.contains($0.id) } ?? []
        VStack(alignment: .leading, spacing: 14) {
            Text("Ask AI").font(Heading.window).accessibilityAddTraits(.isHeader)
            TextField("What should change?", text: $text, prompt: Text(""), axis: .vertical).textFieldStyle(.plain).font(.system(size: 15)).lineLimit(1...5).placeholder("Move my work tasks to Monday and remind me about the demo at 10", when: text.isEmpty).focused($focused)
                .padding(.horizontal, 12).padding(.vertical, 11).background(Palette.group, in: .rect(cornerRadius: 9)).overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Palette.hairline, lineWidth: 0.5) }
                .onKeyPress(.return) { think(); return .handled }
            if let problem { Text(problem).foregroundStyle(Palette.danger).fixedSize(horizontal: false, vertical: true) }
            if let plan, !busy {
                Text(plan.reply).fixedSize(horizontal: false, vertical: true)
                if !plan.steps.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(plan.steps) { s in
                                let on = !left.contains(s.id), words = store.describe(s)
                                Button { if on { left.insert(s.id) } else { left.remove(s.id) } } label: {
                                    HStack(alignment: .top, spacing: 12) { CheckMark(on: on); Text(words).font(.system(size: 15)).multilineTextAlignment(.leading).opacity(on ? 1 : 0.6) }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 7).contentShape(.rect)
                                }.buttonStyle(Still()).accessibilityLabel(words).accessibilityValue(on ? "Yes" : "No")
                            }
                        }
                    }.scrollBounceBehavior(.basedOnSize).frame(maxHeight: 320).fixedSize(horizontal: false, vertical: true)
                }
            } else if !busy { Text("Your open tasks are sent to \(store.ai?.name ?? "the AI") with this. Nothing changes until you agree.").font(.system(size: 13)).foregroundStyle(Palette.soft) }
            HStack(spacing: 8) {
                if busy { ProgressView().controlSize(.small); Text("Thinking…").foregroundStyle(Palette.soft) }
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction).buttonStyle(PanelButton())
                if let plan, !plan.steps.isEmpty, !busy {
                    Button("Ask again", action: think).buttonStyle(PanelButton())
                    Button("Make \(chosen.count) change\(chosen.count == 1 ? "" : "s")") { store.run(chosen); close() }.keyboardShortcut(.return).buttonStyle(PanelButton(kind: .main)).disabled(chosen.isEmpty)
                } else { Button("Ask", action: think).buttonStyle(PanelButton(kind: .main)).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy) }
            }
        }.windowSurface(width: 560, padding: 24).onAppear { focused = true; if !text.isEmpty, plan == nil { think() } }
    }

    private func think() {
        let request = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty, store.ai?.busy == nil else { return }
        problem = nil; left = []
        Task { if let p = await store.plan(request) { plan = p } else { plan = nil; problem = store.notice?.text ?? "That didn’t work. Try again." } }
    }
}
