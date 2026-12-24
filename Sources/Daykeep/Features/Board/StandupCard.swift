import AppKit
import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Follows your tasks until you edit it. Your version lasts until the end of the day.
struct StandupCard: View {
    @Environment(DaykeepStore.self) private var store
    @State private var standup = Standup()
    @State private var draft: String?
    /// The text before AI rewrote it.
    @State private var original: String?
    @State private var copied = false
    @FocusState private var focused: Bool

    var body: some View {
        KeepCard(fill: store.settings.standupColor, recolor: draft == nil ? { c in store.updateSettings { $0.standupColor = c } } : nil) {
            VStack(alignment: .leading, spacing: 0) {
                CardHead(title: "Standup") { Text(when) }
                if draft != nil {
                    TextEditor(text: Binding { draft ?? "" } set: { draft = $0 }).font(.system(size: 14)).scrollContentBackground(.hidden).focused($focused).padding(8).frame(height: 230)
                        .background(Palette.background, in: .rect(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(focused ? Palette.accent : Palette.outline) }
                } else if let edit = store.standupEdit { Text(edit).lineSpacing(3).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                else if standup.isEmpty { Text("Fills in as you add and tick tasks.").foregroundStyle(Palette.soft).padding(.vertical, 4) }
                else {
                    ForEach(standup.sections, id: \.title) { s in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(s.title).font(.system(size: 14, weight: .semibold))
                            ForEach(s.lines, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
                        }.padding(.top, 4).padding(.bottom, 8).textSelection(.enabled)
                    }
                }
            }
        } footer: { footer }
        .task(id: store.revision) { standup = await store.standup(); copied = false }
        .accessibilityElement(children: .contain).accessibilityLabel("Standup")
    }

    @ViewBuilder private var footer: some View {
        if draft == nil {
            WordButton(copied ? "Copied" : "Copy", strong: true) { Self.copy(store.standupEdit ?? standup.text); copied = true }
            WordButton("Edit") { draft = store.standupEdit ?? standup.text; focused = true }
            if store.standupEdit != nil { WordButton("Undo edits") { store.editStandup(nil) } }
        } else {
            WordButton("Done", strong: true) { store.editStandup(draft == standup.text ? nil : draft); draft = nil; original = nil }
            if store.ai?.isOn == true { WordButton(store.ai?.busy != nil ? "Rewriting…" : original == nil ? "Make it natural" : "Try again", action: rewrite).disabled(store.ai?.busy != nil) }
            Spacer(minLength: 0)
            if let original { WordButton("Go back to list") { draft = original; self.original = nil } } else { WordButton("Undo edits") { store.editStandup(nil); draft = nil } }
        }
    }

    /// The day and time of the next standup.
    private var when: String {
        let at = store.settings.standupAt, day = StandupBuilder.nextDay(now: TimeOfDay(store.clock.now, calendar: store.clock.calendar), at: at, today: store.today)
        return "\(day == store.today ? "Today" : day.weekday.short), \(at.clock)"
    }

    private func rewrite() {
        let text = original ?? draft ?? ""
        Task { if let new = await store.ai?.run("Rewriting…", { try await $0.rewrite(standup: text) }), draft != nil { original = text; draft = new } }
    }

    static func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
}

struct FocusPanel: View {
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Your top 3").font(.system(size: 16, weight: .semibold)).padding(.bottom, 4)
            if store.focus.isEmpty { Text("Nothing open. Enjoy the quiet.").foregroundStyle(Palette.soft) }
            ForEach(store.focus) { t in
                HStack(alignment: .top, spacing: 12) {
                    Checkbox(task: t) { store.toggle(t.id) }.padding(.top, 1)
                    VStack(alignment: .leading, spacing: 1) { Text(IssueNumber.split(t.text).text).font(.system(size: 16)); Text(FocusRanker.reason(t, today: store.today, now: store.clock.now, calendar: store.clock.calendar)).note() }
                    Spacer(minLength: 0)
                }.padding(.vertical, 6).contentShape(.rect).onTapGesture { open(t.cardID) }
            }
        }.padding(EdgeInsets(top: 18, leading: 20, bottom: 14, trailing: 20)).frame(width: 330, alignment: .leading).motion(store.focus).daykeepText()
    }
}
