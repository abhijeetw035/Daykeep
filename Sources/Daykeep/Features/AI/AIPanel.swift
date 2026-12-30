import AppKit
import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Talking to AI, at the right of the window. It sits beside the page, or over it in a narrow window.
struct AIPanel: View {
    static let width: CGFloat = 350
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav
    @FocusState private var typing: Bool
    private var chat: AIChat { nav.chat }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                Text("Ask AI").font(Heading.window).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                IconButton(title: "New chat", icon: "square.and.pencil", size: 32) { withAnimation(.glide(0.28)) { chat.startOver() }; typing = true }.disabled(chat.messages.isEmpty)
                IconButton(title: "Close", icon: "xmark", size: 32) { nav.showsAI = false }
            }.padding(EdgeInsets(top: 20, leading: 20, bottom: 8, trailing: 12))
            conversation
            field
            Text("Nothing changes on your Board until you press Add.").font(.system(size: 12)).foregroundStyle(Palette.soft).padding(EdgeInsets(top: 0, leading: 20, bottom: 16, trailing: 20))
        }
        .frame(width: Self.width).frame(maxHeight: .infinity).background { Palette.sidebar.shadow(color: .black.opacity(nav.overlaysAI ? 0.2 : 0), radius: 14) }.overlay(alignment: .leading) { Palette.line.frame(width: 1) }
        .onExitCommand { if chat.draft.isEmpty { nav.showsAI = false } }
        .onChange(of: nav.chatFocus, initial: true) { old, new in if new != old || new > nav.chatFocused { typing = true }; nav.chatFocused = new }
        .onChange(of: chat.messages.last?.id) { if let m = chat.messages.last, m.from != .you { AccessibilityNotification.Announcement(m.text).post() } }
        .accessibilityElement(children: .contain).accessibilityLabel("Ask AI")
    }

    private var conversation: some View {
        GeometryReader { room in
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if chat.messages.isEmpty { starters }
                        ForEach(chat.messages) { m in message(m).transition(.offset(y: 8).combined(with: .opacity)) }
                        if chat.waiting { waiting.transition(.opacity) }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12)
                    .frame(maxWidth: .infinity, minHeight: room.size.height, alignment: chat.messages.isEmpty ? .bottomLeading : .topLeading)
                }.scrollBounceBehavior(.basedOnSize).defaultScrollAnchor(.bottom)
                    .onChange(of: chat.messages.count) { withAnimation(.glide(0.28)) { reader.scrollTo("end", anchor: .bottom) } }
                    .onChange(of: chat.waiting) { withAnimation(.glide(0.28)) { reader.scrollTo("end", anchor: .bottom) } }
            }.animation(.glide(0.28), value: chat.messages.count).animation(.glide(0.28), value: chat.waiting)
        }
    }

    // MARK: Empty

    @ViewBuilder private var starters: some View {
        Text("What do you need?").foregroundStyle(Palette.soft)
        VStack(spacing: 10) {
            starter("Brain dump", "Turn messy notes into tasks", "list.bullet") { chat.dumping = true; typing = true }
            starter("Plan my day", "Put today’s tasks in a good order", "calendar") { chat.ask("Plan my day", .planDay, in: store) }
            starter("Write my standup", "As sentences you can say", "bell") { chat.ask("Write my standup", .standup, in: store) }
        }
    }

    private func starter(_ title: String, _ note: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(alignment: .firstTextBaseline, spacing: 11) {
                Image(systemName: icon).font(.system(size: 14)).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) { Text(title).fontWeight(.semibold); Text(note).font(.system(size: 13)).foregroundStyle(Palette.soft) }
                Spacer(minLength: 0)
            }.padding(.horizontal, 14).padding(.vertical, 11)
        }.buttonStyle(StarterStyle())
    }

    // MARK: Messages

    @ViewBuilder private func message(_ m: AIChat.Message) -> some View {
        switch m.from {
        case .you:
            Text(m.text).textSelection(.enabled).padding(.horizontal, 13).padding(.vertical, 9).environment(\.cardColor, .dusk)
                .background(Palette.fill(.dusk), in: .rect(topLeadingRadius: 14, bottomLeadingRadius: 14, bottomTrailingRadius: 4, topTrailingRadius: 14))
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 36).accessibilityLabel("You: \(m.text)")
        case .problem:
            VStack(alignment: .leading, spacing: 4) {
                Text(m.text).foregroundStyle(Palette.danger).fixedSize(horizontal: false, vertical: true)
                if m.id == chat.messages.last?.id { WordButton("Try again", strong: true) { chat.tryAgain(store) } }
            }
        case .ai:
            VStack(alignment: .leading, spacing: 10) {
                Text(m.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                if m.copies { WordButton("Copy", strong: true) { StandupCard.copy(m.text); store.notice = Notice(text: "Standup copied", canUndo: false) } }
                if !m.rows.isEmpty { suggestions(m) }
            }
        }
    }

    private func suggestions(_ m: AIChat.Message) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(m.rows) { row($0, in: m) }
            if let outcome = m.outcome { Text("\(outcome) ⌘Z undoes it.").font(.system(size: 14)).foregroundStyle(Palette.soft).padding(.top, 8) }
            else {
                Button(AIChat.title(m.rows)) { withAnimation(.glide(0.28)) { chat.agree(m.id, store) } }
                    .buttonStyle(AgreeStyle()).disabled(!m.rows.contains(where: \.keep)).padding(.top, 8)
            }
        }.padding(EdgeInsets(top: 6, leading: 14, bottom: 14, trailing: 14)).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.group, in: .rect(cornerRadius: 12)).overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.line, lineWidth: 1) }
    }

    @ViewBuilder private func row(_ r: AIChat.Row, in m: AIChat.Message) -> some View {
        let open = m.outcome == nil
        HStack(alignment: .top, spacing: 10) {
            Button { chat.change(m.id, r.id) { $0.keep.toggle() } } label: { CheckMark(on: r.keep) }.buttonStyle(RoomStyle()).padding(.top, 1).disabled(!open).accessibilityLabel(r.words).accessibilityValue(r.keep ? "Yes" : "No")
            if let p = r.adding {
                VStack(alignment: .leading, spacing: 1) {
                    // The name can still be changed.
                    if open { TextField("Task", text: Binding { p.text } set: { new in chat.change(m.id, r.id) { $0.adding?.text = new } }, axis: .vertical).textFieldStyle(.plain).fixedSize(horizontal: false, vertical: true) } else { Text(p.text).fixedSize(horizontal: false, vertical: true) }
                    Text(details(p)).font(.system(size: 13)).foregroundStyle(Palette.soft)
                }
            } else {
                Text(r.words).foregroundStyle(r.deletes ? Palette.danger : Palette.ink).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect).onTapGesture { chat.change(m.id, r.id) { $0.keep.toggle() } }.accessibilityHidden(true)
            }
        }.padding(.vertical, 7).opacity(r.keep ? 1 : 0.55)
    }

    /// "Fri 25 Dec, 3:00 pm, Work, high priority"
    private func details(_ p: ParsedInput) -> String {
        let label = p.labels.first.map { n in store.labels.first { $0.name == n }?.title ?? TaskLabel(name: n, color: .fog).title }, priority = p.priority ?? store.settings.priorityEngine.priority(for: p.text)
        return [DayFormat.relative(p.due ?? store.today, today: store.today), p.time?.clock, label, priority == .mid ? nil : "\(priority.name) priority"].compactMap { $0 }.joined(separator: ", ")
    }

    private var waiting: some View {
        HStack(spacing: 14) { WaitingDots(); WordButton("Stop") { chat.stop() } }.accessibilityElement(children: .contain).accessibilityLabel("Waiting for an answer")
    }

    // MARK: The field

    private var field: some View {
        @Bindable var chat = nav.chat
        return VStack(alignment: .leading, spacing: 6) {
            if chat.dumping {
                HStack(spacing: 5) { Text("Brain dump").font(.system(size: 13, weight: .medium)); IconButton(title: "Not a brain dump", icon: "xmark", size: 20) { chat.dumping = false } }
                    .padding(.leading, 9).padding(.trailing, 2).background(Palette.control, in: .rect(cornerRadius: 6))
            }
            HStack(alignment: .bottom, spacing: 8) {
                // The hidden text gives the field its height, so it grows with what you write.
                Text(chat.draft + " ").lineLimit(2...9).frame(maxWidth: .infinity, minHeight: 40, alignment: .topLeading).fixedSize(horizontal: false, vertical: true).hidden().accessibilityHidden(true)
                    .overlay {
                        TextEditor(text: $chat.draft).scrollContentBackground(.hidden).scrollIndicators(.never).padding(.horizontal, -5).focused($typing).accessibilityLabel(chat.dumping ? "Messy notes" : "Ask AI")
                            .onKeyPress(.return, phases: .down) { k in
                                // While Japanese or Chinese is being composed, Return belongs to that.
                                if k.modifiers.contains(.shift) || (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true { return .ignored }
                                chat.send(store); return .handled
                            }
                            .onKeyPress(.escape) { guard chat.draft.isEmpty else { return .ignored }; nav.showsAI = false; return .handled }
                    }
                    .overlay(alignment: .topLeading) { if chat.draft.isEmpty { Text(chat.dumping ? "Write or paste it messy…" : "Ask, or paste messy notes…").foregroundStyle(Palette.soft).allowsHitTesting(false).accessibilityHidden(true) } }
                let ready = !chat.waiting && !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Button("Send", systemImage: "arrow.up") { chat.send(store) }.labelStyle(.iconOnly).buttonStyle(SendStyle()).disabled(!ready).help("Send (Return)")
            }
        }.padding(EdgeInsets(top: 10, leading: 14, bottom: 8, trailing: 8)).background(Palette.background, in: .rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(typing ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(Palette.outline), lineWidth: typing ? 2 : 1) }
            .padding(EdgeInsets(top: 0, leading: 14, bottom: 8, trailing: 14))
    }
}

/// Three soft dots that take turns.
private struct WaitingDots: View {
    @State private var on = false
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { i in
                Circle().fill(Palette.soft).frame(width: 6, height: 6).opacity(on ? 1 : 0.3)
                    .animation(Ticking.reduced ? nil : .easeInOut(duration: 0.5).repeatForever(autoreverses: true).delay(Double(i) * 0.16), value: on)
            }
        }.onAppear { on = true }.accessibilityHidden(true)
    }
}

private struct StarterStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(c: configuration) }
    private struct Face: View {
        let c: Configuration
        @State private var hovering = false
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 12)
            c.label.multilineTextAlignment(.leading).background { shape.fill(Palette.group).overlay { shape.fill(Palette.hover).opacity(hovering ? 1 : 0) } }.overlay { shape.strokeBorder(Palette.line, lineWidth: 1) }
                .contentShape(shape).modifier(Press(down: c.isPressed)).onHover { h in withAnimation(.easeOut(duration: 0.16)) { hovering = h } }
        }
    }
}

private struct AgreeStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.fontWeight(.medium).foregroundStyle(Palette.tick).padding(.horizontal, 14).frame(minHeight: 34).background(Palette.ticked, in: .rect(cornerRadius: 9)).opacity(enabled ? 1 : 0.4).contentShape(.rect).modifier(Press(down: configuration.isPressed))
    }
}

private struct SendStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.tick).frame(width: 34, height: 34).background(Palette.ticked, in: .circle).opacity(enabled ? 1 : 0.4).contentShape(.circle).modifier(Press(down: configuration.isPressed))
    }
}
