import AppKit
import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Follows your tasks until you edit it. Your version lasts until the end of the day.
struct StandupCard: View {
    @Environment(DaykeepStore.self) private var store
    @State private var draft: String?
    /// The text before AI rewrote it.
    @State private var original: String?
    @State private var copied = false
    @FocusState private var focused: Bool
    private var standup: Standup { store.standupNow ?? Standup() }

    var body: some View {
        KeepCard(fill: store.settings.standupColor, recolor: draft == nil ? { c in store.updateSettings { $0.standupColor = c } } : nil) {
            VStack(alignment: .leading, spacing: 0) {
                CardHead(title: "Standup") { Text(when) }
                if draft != nil {
                    // The hidden text gives the field its height, so it grows with what you write.
                    Text((draft ?? "") + "\n ").font(.system(size: 15)).padding(12).frame(maxWidth: .infinity, minHeight: 160, maxHeight: 420, alignment: .topLeading).hidden().accessibilityHidden(true)
                        .overlay { TextEditor(text: Binding { draft ?? "" } set: { draft = $0 }).font(.system(size: 15)).foregroundStyle(Palette.ink).scrollContentBackground(.hidden).scrollIndicators(.never).focused($focused).padding(.vertical, 12).padding(.horizontal, 8) }
                        .background(Palette.background, in: .rect(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(focused ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(Palette.outline)) }
                        .environment(\.cardColor, .white)
                } else { Button(action: begin) { words.frame(maxWidth: .infinity, alignment: .leading).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if store.standupNow != nil { Saved.standupHeight = $0 } }.contentShape(.rect) }.buttonStyle(.plain).accessibilityHint("Edits the standup") }
            }
        } footer: { footer }
        // Saved a moment after typing stops, and when leaving the page.
        .task(id: draft) { try? await Task.sleep(for: .milliseconds(400)); if !Task.isCancelled { save() } }.onDisappear(perform: save)
        .onChange(of: store.revision) { copied = false }
        .accessibilityElement(children: .contain).accessibilityLabel("Standup")
    }

    @ViewBuilder private var words: some View {
        if let edit = store.standupEdit { Text(edit).lineSpacing(3).multilineTextAlignment(.leading) }
        else if store.standupNow == nil { Color.clear.frame(height: Saved.standupHeight) } // its place is kept while it is worked out
        else if standup.isEmpty { Text("Fills in as you add and tick tasks.").foregroundStyle(Palette.soft).padding(.vertical, 4) }
        else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(standup.sections, id: \.title) { s in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.title).font(.system(size: 14, weight: .semibold))
                        ForEach(s.lines, id: \.self) { Text($0).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true) }
                    }.padding(.top, 4).padding(.bottom, 8)
                }
            }
        }
    }

    @ViewBuilder private var footer: some View {
        if draft == nil {
            WordButton(copied ? "Copied" : "Copy", strong: true) { Self.copy(store.standupEdit ?? standup.text); copied = true }
            WordButton("Edit", action: begin)
            if store.standupEdit != nil { WordButton("Back to list") { store.standupBackToList() } }
        } else {
            WordButton("Done", strong: true) { save(); draft = nil; original = nil }
            if store.ai?.isOn == true { WordButton(store.ai?.busy != nil ? "Rewriting…" : original == nil ? "Make it natural" : "Try again", action: rewrite).disabled(store.ai?.busy != nil) }
            Spacer(minLength: 0)
            if let original { WordButton("Go back to list") { draft = original; self.original = nil } } else { WordButton("Undo edits") { store.editStandup(nil); draft = nil } }
        }
    }

    private func begin() { draft = store.standupEdit ?? standup.text; focused = true }
    private func save() { if let draft { store.editStandup(draft == standup.text ? nil : draft, spoken: original != nil || store.standupSpoken) } }

    /// The day and time of the next standup.
    private var when: String {
        _ = store.lateTick // changes when today's standup is over
        let at = store.settings.standupAt, day = StandupBuilder.nextDay(now: TimeOfDay(store.clock.now, calendar: store.clock.calendar), at: at, today: store.today)
        return "\(day == store.today ? "Today" : day.weekday.short), \(at.clock)"
    }

    private func rewrite() {
        let text = original ?? (store.standupSpoken ? standup.text : draft ?? "")
        Task { let brief = await store.standupBrief(text); if let new = await store.ai?.run("Rewriting…", { try await $0.standup(brief) }), draft != nil { original = text; draft = new } }
    }

    static func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
}

struct FocusPanel: View {
    let open: (UUID) -> Void
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Your top 3").font(.system(size: 16, weight: .semibold)).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
            if store.focus.isEmpty { Text("Nothing open. Enjoy the quiet.").foregroundStyle(Palette.soft) }
            ForEach(store.focus) { t in
                HStack(alignment: .top, spacing: 12) {
                    Checkbox(task: t).padding(.top, 1)
                    VStack(alignment: .leading, spacing: 1) { Text(t.text).font(.system(size: 16)); Text(FocusRanker.reason(t, today: store.today, now: store.clock.now, calendar: store.clock.calendar)).font(.system(size: 14)).foregroundStyle(Palette.soft) }
                    Spacer(minLength: 0)
                    TimerButton(task: t.id)
                }.padding(.vertical, 6).contentShape(.rect).onTapGesture { open(t.cardID) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).motion(store.focus).popoverSurface(width: 330, padding: 18)
    }
}
