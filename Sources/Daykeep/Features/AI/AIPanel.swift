import AppKit
import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Talking to AI, at the right of the window. It sits beside the page, or over it in a narrow window.
struct AIPanel: View {
    static let width: CGFloat = 350
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav
    @Environment(\.colorScheme) private var scheme
    @FocusState private var typing: Bool
    private var chat: AIChat { nav.chat }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                Text("Ask AI").font(Heading.panel).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                IconButton(title: "New chat", icon: "square.and.pencil", size: 32) { withAnimation(.glide(0.28)) { chat.startOver() }; typing = true }.disabled(chat.messages.isEmpty)
                IconButton(title: "Close", icon: "xmark", size: 32) { nav.showsAI = false }
            }.padding(EdgeInsets(top: 16, leading: 20, bottom: 2, trailing: 10))
            conversation
            field
        }
        .frame(width: Self.width).frame(maxHeight: .infinity).background { Palette.sidebar.shadow(color: .black.opacity(nav.overlaysAI ? 0.2 : 0), radius: 14) }.overlay(alignment: .leading) { Palette.line.frame(width: 1) }
        .onExitCommand { if chat.waiting { chat.stop() } else if chat.draft.isEmpty { nav.showsAI = false } }
        .onChange(of: nav.chatFocus, initial: true) { old, new in if new != old || new > nav.chatFocused { typing = true }; nav.chatFocused = new }
        .onChange(of: chat.messages.last?.id) { if let m = chat.messages.last, m.from != .you { AccessibilityNotification.Announcement(m.text).post() } }
        .accessibilityElement(children: .contain).accessibilityLabel("Ask AI")
    }

    /// The end of the chat is in sight, so new text may move it. If you scrolled up, it stays where you are.
    @State private var atEnd = true

    private var conversation: some View {
        GeometryReader { room in
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if chat.messages.isEmpty { starters }
                        ForEach(chat.messages) { m in message(m).transition(m.from == .you ? .offset(y: 8).combined(with: .opacity) : .opacity) }
                        if chat.waiting { waiting.transition(.opacity) }
                        Color.clear.frame(height: 1).id("end").onGeometryChange(for: Bool.self) { [height = room.size.height] in $0.frame(in: .named("chat")).minY <= height + 24 } action: { atEnd = $0 }
                    }
                    .font(.system(size: 15)).lineSpacing(4)
                    .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
                    .frame(maxWidth: .infinity, minHeight: room.size.height, alignment: chat.messages.isEmpty ? .bottomLeading : .topLeading)
                }.coordinateSpace(.named("chat")).scrollBounceBehavior(.basedOnSize).defaultScrollAnchor(.bottom)
                    .onChange(of: chat.messages.count) { follow(reader) }.onChange(of: chat.waiting) { follow(reader) }
                    // Text fades out under the title, instead of being cut off.
                    .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 16); Color.black } }
            }.animation(.glide(0.28), value: chat.messages.count).animation(.glide(0.28), value: chat.waiting)
        }
    }

    private func follow(_ reader: ScrollViewProxy) {
        guard atEnd || chat.messages.last?.from == .you else { return }
        withAnimation(.glide(0.28)) { reader.scrollTo("end", anchor: .bottom) }
    }

    // MARK: Empty

    @ViewBuilder private var starters: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("What do you need?").foregroundStyle(Palette.soft).padding(.bottom, 4)
            starter("Write my standup", "bell") { chat.ask("Write my standup", .standup, in: store) }
            starter("Plan my day", "calendar") { chat.ask("Plan my day", .planDay, in: store) }
            starter("Turn notes into tasks", "list.bullet") { chat.dumping = true; typing = true }
        }
    }

    private func starter(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 12) { Image(systemName: icon).font(.system(size: 14)).frame(width: 18); Text(title); Spacer(minLength: 0) }.padding(.horizontal, 10).padding(.vertical, 9)
        }.buttonStyle(StarterStyle()).padding(.horizontal, -10)
    }

    // MARK: Messages

    @ViewBuilder private func message(_ m: AIChat.Message) -> some View {
        switch m.from {
        case .you:
            VStack(alignment: .trailing, spacing: 6) {
                if !m.tags.isEmpty { FlowLayout(spacing: 6, lineSpacing: 6) { ForEach(m.tags, id: \.self) { TagChip(tag: $0) } }.fixedSize(horizontal: m.tags.count == 1, vertical: true).lineSpacing(0).accessibilityElement(children: .contain).accessibilityLabel("What AI saw") }
                FoldingText(text: m.text).padding(.horizontal, 13).padding(.vertical, 8).environment(\.cardColor, .dusk).foregroundStyle(Palette.ink)
                    .background(Palette.fill(.dusk), in: .rect(cornerRadius: 16)).frame(maxWidth: 290, alignment: .trailing).fixedSize(horizontal: false, vertical: true).accessibilityLabel("You: \(m.text)")
            }.frame(maxWidth: .infinity, alignment: .trailing)
        case .problem:
            VStack(alignment: .leading, spacing: 4) {
                Text(m.text).foregroundStyle(Palette.danger).fixedSize(horizontal: false, vertical: true)
                if m.id == chat.messages.last?.id { WordButton("Try again", strong: true) { chat.tryAgain(store) } }
            }
        case .ai:
            VStack(alignment: .leading, spacing: 16) {
                if m.copies { usable(m) } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(m.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        if let note = m.note { Text(note).font(.system(size: 14)).foregroundStyle(Palette.soft) }
                        if let need = m.needs, m.id == chat.messages.last?.id { Button("Let AI see \(store.name(need))", systemImage: need.icon) { withAnimation(.glide(0.28)) { chat.allow(m.id, store) } }.buttonStyle(NeedStyle()).disabled(chat.waiting) }
                    }
                }
                if !m.rows.isEmpty { suggestions(m) }
            }
        }
    }

    /// A text you will use: in a box of its own, with its buttons right there.
    @ViewBuilder private func usable(_ m: AIChat.Message) -> some View {
        if let intro = m.intro { Text(intro).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
        box {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(m.text.components(separatedBy: "\n\n").enumerated()), id: \.offset) { Text($0.element).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            }.padding(.horizontal, 16).padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading)
            Palette.line.frame(height: 1)
            HStack(spacing: 4) {
                CopyButton(text: m.text)
                if m.isStandup {
                    let there = store.standupSpoken && store.standupEdit == m.text
                    Button(there ? "On your Standup card" : "Put on Standup card") { store.putOnStandup(m.text) }.buttonStyle(TextBoxButton()).disabled(there)
                }
            }.padding(.horizontal, 8).padding(.vertical, 6)
        }
        if m.id == chat.messages.last?.id, !chat.waiting {
            HStack(spacing: 6) { ForEach(["Shorter", "More casual"], id: \.self) { s in Button(s) { chat.follow(s, store) }.buttonStyle(PillStyle()) } }.accessibilityElement(children: .contain).accessibilityLabel("Another version")
        }
    }

    /// White in light, a card in dark, with a thin edge.
    private func box(@ViewBuilder _ inside: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0, content: inside).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.fill(.white), in: .rect(cornerRadius: 12)).overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.line, lineWidth: 1) }
    }

    private func suggestions(_ m: AIChat.Message) -> some View {
        box {
            ForEach(m.rows) { r in row(r, in: m).padding(.horizontal, 16).padding(.vertical, 9); Palette.line.frame(height: 1) }
            Group {
                if let outcome = m.outcome { Text("\(outcome) ⌘Z undoes it.").font(.system(size: 14)).foregroundStyle(Palette.soft) }
                else {
                    Button(AIChat.title(m.rows)) { withAnimation(.glide(0.28)) { chat.agree(m.id, store) } }
                        .buttonStyle(AgreeStyle()).disabled(!m.rows.contains(where: \.keep))
                }
            }.padding(.horizontal, 14).padding(.vertical, 10)
        }
    }

    @ViewBuilder private func row(_ r: AIChat.Row, in m: AIChat.Message) -> some View {
        let open = m.outcome == nil
        HStack(alignment: .top, spacing: 10) {
            Button { chat.change(m.id, r.id) { $0.keep.toggle() } } label: { CheckMark(on: r.keep) }.buttonStyle(RoomStyle()).padding(.top, 1).disabled(!open).accessibilityLabel(r.words).accessibilityValue(r.keep ? "Yes" : "No")
            if let p = r.adding {
                VStack(alignment: .leading, spacing: 1) {
                    // The name can still be changed.
                    if open { TextField("Task", text: Binding { p.text } set: { new in chat.change(m.id, r.id) { $0.adding?.text = new } }, axis: .vertical).textFieldStyle(.plain).fixedSize(horizontal: false, vertical: true) } else { Text(p.text).fixedSize(horizontal: false, vertical: true) }
                    let label = p.labels.first.map { n in store.labels.first { $0.name == n } ?? TaskLabel(name: n, color: .fog) }
                    // One text, so a long one wraps inside the box.
                    (Text(store.details(p, label: false)) + (label.map { l in Text("   ") + Text(Image(systemName: "circle.fill")).font(.system(size: 9)).foregroundColor(Color(nsColor: Palette.rgb(Palette.dotHex(l.color, dark: scheme == .dark)))) + Text("  \(l.title)") } ?? Text("")))
                        .font(.system(size: 13)).lineSpacing(1).foregroundStyle(Palette.soft).fixedSize(horizontal: false, vertical: true).accessibilityLabel(store.details(p))
                }
            } else {
                Text(r.words).foregroundStyle(r.deletes ? Palette.danger : Palette.ink).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect).onTapGesture { chat.change(m.id, r.id) { $0.keep.toggle() } }.accessibilityHidden(true)
            }
        }.opacity(r.keep ? 1 : 0.55)
    }

    private var waiting: some View {
        HStack(spacing: 10) { WaitingDots(); Text(chat.doing).foregroundStyle(Palette.soft).contentTransition(.opacity).animation(.easeOut(duration: 0.2), value: chat.doing) }.accessibilityElement(children: .ignore).accessibilityLabel("\(chat.doing). Waiting for an answer")
    }

    // MARK: The field

    private var field: some View {
        @Bindable var chat = nav.chat
        let tags = chat.showing(store)
        return VStack(alignment: .leading, spacing: 10) {
            // The hidden text gives the field its height, so it grows with what you write.
            Text(chat.draft + " ").lineLimit(1...6).frame(maxWidth: .infinity, minHeight: 20, alignment: .topLeading).fixedSize(horizontal: false, vertical: true).hidden().accessibilityHidden(true)
                .overlay {
                    TextEditor(text: $chat.draft).scrollContentBackground(.hidden).scrollIndicators(.never).padding(.horizontal, -5).focused($typing).accessibilityLabel(chat.dumping ? "Messy notes" : "Ask AI")
                        .onKeyPress(.return, phases: .down) { k in
                            // While Japanese or Chinese is being composed, Return belongs to that.
                            if k.modifiers.contains(.shift) || (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true { return .ignored }
                            chat.send(store); return .handled
                        }
                        .onKeyPress(.escape) { if chat.waiting { chat.stop(); return .handled }; guard chat.draft.isEmpty else { return .ignored }; nav.showsAI = false; return .handled }
                }
                .overlay(alignment: .topLeading) { if chat.draft.isEmpty { Text(chat.dumping ? "Write or paste it messy…" : "Ask, or paste messy notes…").foregroundStyle(Palette.soft).allowsHitTesting(false).accessibilityHidden(true) } }
                .padding(.horizontal, 4)
            HStack(alignment: .bottom, spacing: 6) {
                if chat.dumping {
                    // Notes are only what you type here. Nothing of the Board goes with them.
                    HStack(spacing: 5) { Text("Brain dump").font(.system(size: 13, weight: .medium)); IconButton(title: "Not a brain dump", icon: "xmark", size: 20) { chat.dumping = false } }
                        .padding(.leading, 10).padding(.trailing, 4).frame(height: 28).background(Palette.control, in: .rect(cornerRadius: 8))
                    Spacer(minLength: 0)
                } else {
                    // The plus is in the same rows, so the first row always starts right beside it.
                    FlowLayout(spacing: 6, lineSpacing: 6) { TagMenu(chat: chat); ForEach(tags, id: \.self) { tag in TagChip(tag: tag) { chat.remove(tag) }.transition(.opacity) } }.frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .contain).accessibilityLabel(tags.isEmpty ? "AI can see nothing of your Board" : "What AI can see")
                }
                let ready = !chat.waiting && !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                // One button in one place: Send, and Stop while it works.
                Button(chat.waiting ? "Stop" : "Send", systemImage: chat.waiting ? "stop.fill" : "arrow.up") { if chat.waiting { chat.stop() } else { chat.send(store) } }
                    .labelStyle(.iconOnly).buttonStyle(SendStyle(small: chat.waiting)).disabled(!ready && !chat.waiting).help(chat.waiting ? "Stop (Esc)" : "Send (Return)")
            }.animation(.glide(0.2), value: tags)
        }.padding(EdgeInsets(top: 12, leading: 10, bottom: 10, trailing: 10)).background(Palette.background, in: .rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(typing ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(Palette.outline), lineWidth: typing ? 2 : 1) }
            .padding(EdgeInsets(top: 0, leading: 14, bottom: 14, trailing: 14))
    }
}

/// A long message folds after six lines, so the answer stays in sight.
private struct FoldingText: View {
    let text: String
    @State private var open = false
    @State private var heights: [Bool: CGFloat] = [:]
    var body: some View {
        let long = (heights[true] ?? 0) > (heights[false] ?? 0) + 1
        VStack(alignment: .leading, spacing: 4) {
            Text(text).textSelection(.enabled).lineLimit(open ? nil : 6).fixedSize(horizontal: false, vertical: true)
                // Both heights, to know if anything is hidden.
                .background(alignment: .top) { ForEach([true, false], id: \.self) { all in Text(text).lineLimit(all ? nil : 6).fixedSize(horizontal: false, vertical: true).hidden().onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[all] = $0 } }.accessibilityHidden(true) }
            if long { Button(open ? "Show less" : "Show more") { withAnimation(.glide(0.28)) { open.toggle() } }.buttonStyle(RoomStyle(height: 22)).font(.system(size: 14, weight: .semibold)) }
        }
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
            let shape = RoundedRectangle(cornerRadius: 9)
            c.label.multilineTextAlignment(.leading).background { shape.fill(Palette.hover).opacity(hovering ? 1 : 0) }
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

/// "Copied" for a moment. As wide as before, so nothing beside it moves.
private struct CopyButton: View {
    let text: String
    @State private var copied = 0
    @State private var shows = false
    var body: some View {
        Button { StandupCard.copy(text); copied += 1; shows = true; AccessibilityNotification.Announcement("Copied").post() } label: {
            HStack(spacing: 6) {
                Image(systemName: shows ? "checkmark" : "square.on.square").font(.system(size: 13)).frame(width: 16)
                ZStack(alignment: .leading) { Text("Copied").opacity(shows ? 1 : 0); Text("Copy").opacity(shows ? 0 : 1) }
            }
        }.buttonStyle(TextBoxButton()).accessibilityLabel("Copy")
            .task(id: copied) { guard copied > 0 else { return }; try? await Task.sleep(for: .seconds(1.5)); if !Task.isCancelled { shows = false } }
    }
}

/// A button in the row under a text.
private struct TextBoxButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .medium)).foregroundStyle(enabled ? AnyShapeStyle(Palette.ink) : AnyShapeStyle(Palette.soft)).lineLimit(1).padding(.horizontal, 10).frame(height: 32)
            .background { RoundedRectangle(cornerRadius: 7).fill(Palette.hover).opacity(hovering && enabled ? 1 : 0) }.contentShape(.rect).onHover { hovering = $0 }.modifier(Press(down: configuration.isPressed))
    }
}

private struct PillStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13)).foregroundStyle(Palette.ink).padding(.horizontal, 12).frame(height: 30).background { RoundedRectangle(cornerRadius: 14.9, style: .circular).fill(Palette.hover).opacity(hovering ? 1 : 0) }
            .overlay { RoundedRectangle(cornerRadius: 14.9, style: .circular).strokeBorder(Palette.outline, lineWidth: 1) }.contentShape(.rect(cornerRadius: 15)).onHover { hovering = $0 }.modifier(Press(down: configuration.isPressed))
    }
}

/// Lets AI see what it asked for.
private struct NeedStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.ink).lineLimit(1).padding(.horizontal, 12).frame(minHeight: 32).background { RoundedRectangle(cornerRadius: 8).fill(Palette.control).overlay { RoundedRectangle(cornerRadius: 8).fill(Palette.hover).opacity(hovering ? 1 : 0) } }
            .opacity(enabled ? 1 : 0.4).contentShape(.rect).onHover { hovering = $0 }.modifier(Press(down: configuration.isPressed))
    }
}

private struct SendStyle: ButtonStyle {
    var small = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: small ? 10 : 14, weight: .semibold)).foregroundStyle(enabled ? AnyShapeStyle(Palette.tick) : AnyShapeStyle(Palette.soft)).frame(width: 32, height: 32).background(enabled ? AnyShapeStyle(Palette.ticked) : AnyShapeStyle(Palette.control), in: .circle).contentShape(.circle).modifier(Press(down: configuration.isPressed))
    }
}
