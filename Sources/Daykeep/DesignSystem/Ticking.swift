import AppKit
import DaykeepDomain
import DaykeepServices
import Observation
import SwiftUI

/// Keeps a ticked task in its place for a moment, so the tick and the line can be seen before the row moves.
/// Only what is on screen waits: the change itself is saved on the click.
@MainActor @Observable final class Ticking {
    static let shared = Ticking()
    /// Finished tasks still shown where they were.
    private(set) var held: [UUID: TaskItem] = [:]
    /// The ones that were under Left over, which leaves the list at once.
    private(set) var late: [UUID] = []
    /// When the last one was ticked, for the sun.
    @ObservationIgnored private(set) var last = Date.distantPast
    @ObservationIgnored private var timers: [UUID: Task<Void, Never>] = [:]

    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func tick(_ t: TaskItem, _ store: DaykeepStore, after wait: Double = 0.65) {
        if t.done || held[t.id] != nil { release(t.id, animated: !Self.reduced) } // unticked: it stays, or goes back to its old place
        else {
            last = Date()
            if !Self.reduced {
                var done = t; done.complete(at: store.clock.now)
                if store.backlog.contains(where: { $0.tasks.contains { $0.id == t.id } }) { late.append(t.id) }
                held[t.id] = done
                timers[t.id] = Task { [weak self] in try? await Task.sleep(for: .seconds(wait)); if !Task.isCancelled { self?.release(t.id, animated: true) } }
            }
        }
        store.toggle(t.id)
    }

    private func release(_ id: UUID, animated: Bool) {
        timers[id]?.cancel(); timers[id] = nil
        guard held[id] != nil else { return }
        withAnimation(animated ? .timingCurve(0.3, 0.9, 0.3, 1, duration: 0.34) : nil) { held[id] = nil; late.removeAll { $0 == id } }
    }

    /// Whether a task still belongs with the unfinished ones on screen.
    func isOpen(_ t: TaskItem) -> Bool { !t.done || held[t.id] != nil }
    /// The task as it should look now, even before the store has caught up.
    func now(_ t: TaskItem) -> TaskItem { held[t.id] ?? t }
    var lateTasks: [TaskItem] { late.compactMap { held[$0] } }
}

/// The tick itself, on an 18 point box.
struct TickShape: Shape {
    func path(in r: CGRect) -> Path { Path { p in let s = r.width / 18; p.move(to: CGPoint(x: 4.5 * s, y: 9.5 * s)); p.addLine(to: CGPoint(x: 7.8 * s, y: 12.7 * s)); p.addLine(to: CGPoint(x: 13.5 * s, y: 5.8 * s)) } }
}

/// A task's name. A finished one is crossed out; one that was just ticked gets its line drawn from left to right.
struct StruckText: View {
    let text: AttributedString, done: Bool
    var fresh = false
    @Environment(\.self) private var environment
    @State private var drawn = false

    var body: some View {
        if fresh {
            Text(text).foregroundStyle(drawn ? Palette.soft : Palette.ink)
                .overlay(alignment: .topLeading) { Text(struck).mask(alignment: .leading) { Rectangle().scaleEffect(x: drawn ? 1 : 0, anchor: .leading) }.accessibilityHidden(true) }
                .onAppear { withAnimation(.easeOut(duration: 0.26).delay(0.1)) { drawn = true } }
        } else { Text(text).strikethrough(done).foregroundStyle(done ? Palette.soft : Palette.ink) }
    }

    /// Only the line: the letters are clear.
    private var struck: AttributedString {
        var s = AttributedString(String(text.characters))
        s.foregroundColor = .clear; s.strikethroughStyle = Text.LineStyle(pattern: .solid, color: Palette.soft.resolve(in: environment))
        return s
    }
}

/// "All done for today." If it was just finished, the sun comes up out of its pocket.
struct AllDone: View {
    @State private var up = false
    var body: some View {
        HStack(spacing: 14) {
            Color(nsColor: Palette.rgb(0xF3EDFD)).frame(width: 44, height: 44)
                .overlay { Circle().fill(Color(nsColor: Palette.rgb(0xFFC53A))).frame(width: 22, height: 22).position(x: 22, y: 23).offset(y: up ? 0 : 26) }
                .overlay { Pocket().fill(Color(nsColor: Palette.rgb(0x6243C6))) }.clipShape(.rect(cornerRadius: 10)).accessibilityHidden(true)
            Text("All done for today.").font(.system(size: 16))
        }.padding(.vertical, 8)
            .onAppear {
                let fresh = Date().timeIntervalSince(Ticking.shared.last) < 2 && !Ticking.reduced
                withAnimation(fresh ? .timingCurve(0.2, 1.2, 0.4, 1, duration: 0.7).delay(0.15) : nil) { up = true }
            }
    }

    private struct Pocket: Shape {
        func path(in r: CGRect) -> Path { Path { p in p.move(to: CGPoint(x: 0, y: 24)); p.addCurve(to: CGPoint(x: 22, y: 31), control1: CGPoint(x: 8, y: 24), control2: CGPoint(x: 13, y: 31)); p.addCurve(to: CGPoint(x: 44, y: 24), control1: CGPoint(x: 31, y: 31), control2: CGPoint(x: 36, y: 24)); p.addLine(to: CGPoint(x: 44, y: 44)); p.addLine(to: CGPoint(x: 0, y: 44)); p.closeSubpath() } }
    }
}
