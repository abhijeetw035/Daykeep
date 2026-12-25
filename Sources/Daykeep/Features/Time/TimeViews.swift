import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Counts up once a minute while the timer runs.
struct RunningTime: View {
    let since: Date
    var before: TimeInterval = 0
    var body: some View { TimelineView(.periodic(from: since, by: 60)) { t in Text(TimeSpent.exact(before + max(0, t.date.timeIntervalSince(since)))).monospacedDigit() } }
}

struct TimerButton: View {
    let task: UUID
    @Environment(DaykeepStore.self) private var store
    var body: some View {
        let r = store.running.flatMap { $0.taskID == task ? $0 : nil }
        HStack(spacing: 6) {
            if let r { RunningTime(since: r.start, before: store.entries(task).filter { $0.id != r.id }.reduce(0) { $0 + $1.seconds(now: r.start) }).note() }
            IconButton(title: r == nil ? "Start timer" : "Stop timer", icon: r == nil ? "play" : "stop.fill", size: 28) { if r == nil { store.startTimer(task) } else { store.stopTimer() } }
        }
    }
}

/// The stretches of work on one task, to correct when you forgot to stop.
struct TimeEditor: View {
    let task: TaskItem
    let close: () -> Void
    @Environment(DaykeepStore.self) private var store

    var body: some View {
        let all = store.entries(task.id)
        VStack(alignment: .leading, spacing: 12) {
            Text("Time spent").font(.system(size: 15, weight: .semibold))
            if all.isEmpty { Text("None yet. Start the timer from the task’s menu or from Focus.").note().fixedSize(horizontal: false, vertical: true) }
            ForEach(all) { e in
                HStack {
                    Text(DayFormat.scheduled(e.start, today: store.today, calendar: store.clock.calendar)).note()
                    Spacer()
                    if e.end == nil { Text("Running").note() } else {
                        Stepper { Text(TimeSpent.exact(e.seconds(now: store.clock.now))).monospacedDigit() } onIncrement: { change(e, 5) } onDecrement: { change(e, -5) }
                        IconButton(title: "Delete", icon: "trash", size: 26) { store.deleteTime(e.id) }
                    }
                }
            }
            HStack { Spacer(); Button("Done", action: close).keyboardShortcut(.defaultAction).buttonStyle(BoxButton(kind: .main)) }
        }.padding(18).frame(width: 360).daykeepText()
    }

    private func change(_ e: TimeEntry, _ by: Int) { store.setLength(e.id, minutes: Int(e.seconds(now: store.clock.now) / 60) + by) }
}
