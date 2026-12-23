import AppKit
import DaykeepDomain
import DaykeepServices
import SwiftUI

struct FocusButton: View {
    let open: (UUID) -> Void
    @State private var shown = false
    var body: some View {
        Button("Focus", systemImage: "scope") { shown.toggle() }.help("Your top three right now").popover(isPresented: $shown) { FocusPanel { shown = false; open($0) } }
    }
}

struct FocusPanel: View {
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Focus").font(.title3.weight(.semibold))
            Text("Picked by priority, age and reminders coming up. Blocked tasks sit this out.").font(.callout).foregroundStyle(Palette.soft)
            if store.focus.isEmpty { Text("Nothing open. Enjoy the quiet.") }
            ForEach(store.focus) { t in
                HStack(alignment: .firstTextBaseline) {
                    Checkbox(task: t) { store.toggle(t.id) }
                    Circle().fill(Palette.dot(t.priority)).frame(width: 9, height: 9).accessibilityLabel("\(t.priority.name) priority")
                    Text(t.text).font(.title3).onTapGesture { open(t.cardID) }
                }
            }
        }.padding(18).frame(width: 380, alignment: .leading)
    }
}

struct StandupButton: View {
    @State private var shown = false
    var body: some View {
        Button("Standup", systemImage: "person.wave.2") { shown.toggle() }.help("Write my standup").popover(isPresented: $shown) { StandupPanel() }
    }
}

struct StandupPanel: View {
    @Environment(DaykeepStore.self) private var store
    @State private var text = ""
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Standup").font(.title3.weight(.semibold))
            TextEditor(text: $text).font(.body).frame(height: 260)
            HStack {
                if store.ai?.isOn == true { Button("Make It Natural", systemImage: "sparkles") { rewrite() }.disabled(store.ai?.busy != nil) }
                Spacer()
                Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string); copied = true }.keyboardShortcut(.defaultAction)
            }
        }.padding(16).frame(width: 400).task { text = await store.standup() }.onChange(of: text) { copied = false }
    }

    private func rewrite() { Task { if let new = await store.ai?.run("Rewriting…", { [text] in try await $0.rewrite(standup: text) }) { text = new } } }
}

struct StaleBanner: View {
    let tasks: [TaskItem]
    @Environment(DaykeepStore.self) private var store
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(tasks.count == 1 ? "“\(tasks[0].text)” hasn’t moved in a week" : "\(tasks.count) tasks haven’t moved in a week", systemImage: "hourglass")
                Spacer()
                Button(expanded ? "Hide" : "Review") { expanded.toggle() }
                Button("Later") { store.snoozeStale() }.buttonStyle(.borderless)
            }
            if expanded {
                ForEach(tasks) { t in
                    HStack {
                        Text(t.text)
                        Spacer()
                        Button("Do today") { store.move([t.id], to: store.today); store.keep(t.id) }
                        Button("Keep") { store.keep(t.id) }
                        Button("Delete") { store.deleteTask(t.id) }
                    }.buttonStyle(.borderless)
                }
            }
        }.padding(12).background(Palette.raised, in: .rect(cornerRadius: 10)).frame(maxWidth: 640)
    }
}

struct SummariesView: View {
    @Environment(DaykeepStore.self) private var store
    @State private var cards: [CardWithTasks] = []
    @State private var loaded = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text("Summaries").font(.title2.weight(.semibold))
                if loaded, cards.isEmpty { ContentUnavailableView("No summaries yet", systemImage: "chart.bar.doc.horizontal", description: Text("One is written after each week you finish something in.")).padding(.top, 50) }
                ForEach(cards) { c in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { Text(c.card.title).font(.headline); Spacer(); IconButton(title: "Delete", icon: "trash") { store.trash(c.id) } }
                        Text(c.card.body).textSelection(.enabled)
                    }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Palette.raised, in: .rect(cornerRadius: 10))
                }
            }.padding(24).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }.task(id: store.revision) { cards = await store.summaries(); loaded = true }
    }
}
