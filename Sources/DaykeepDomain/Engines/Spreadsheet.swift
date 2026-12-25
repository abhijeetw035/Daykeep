import Foundation

/// Every task as a row, for Numbers, Excel or Google Sheets.
public enum Spreadsheet {
    public static func csv(cards: [Card], tasks: [TaskItem], labels: [TaskLabel], rules: [Rule], times: [TimeEntry], now: Date, calendar: Calendar) -> String {
        let card = Dictionary(cards.map { ($0.id, $0) }) { a, _ in a }, text = Dictionary(tasks.map { ($0.id, $0.text) }) { a, _ in a }, spent = TimeSpent.byTask(times, now: now)
        func stamp(_ d: Date?) -> String { d.map { let t = TimeOfDay($0, calendar: calendar); return "\(LocalDate($0, calendar: calendar)) " + String(format: "%02d:%02d", t.hour, t.minute) } ?? "" }
        let rows = tasks.filter { card[$0.cardID].map { $0.trashedAt == nil } ?? false }.sorted { a, b in
            let x = card[a.cardID]!, y = card[b.cardID]!
            return (x.day?.description ?? "", x.order, a.order) < (y.day?.description ?? "", y.order, b.order)
        }.map { t -> [String] in
            let c = card[t.cardID]!
            return [c.day?.description ?? "", c.title, t.text, t.parentID.flatMap { text[$0] } ?? "", t.done ? "Yes" : "No", stamp(t.doneAt), t.priority.name.capitalized, labels.filter { t.labelIDs.contains($0.id) }.map(\.title).joined(separator: ", "),
                    t.blocker ? "Yes" : "", stamp(t.remindAt), rules.first { $0.id == t.ruleID }.map { RuleEngine.title($0.frequency) } ?? "", t.originDay.description, stamp(t.createdAt), spent[t.id].map { String(Int($0 / 60)) } ?? ""]
        }
        let head = ["Day", "Card", "Task", "Step of", "Done", "Finished", "Priority", "Labels", "Blocked", "Reminder", "Repeats", "First planned", "Added", "Minutes spent"]
        // The mark at the start tells Excel the file is UTF-8.
        return "\u{FEFF}" + ([head] + rows).map { $0.map(cell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    /// Text that begins like a formula gets an apostrophe, so a spreadsheet shows it instead of running it.
    static func cell(_ s: String) -> String {
        let s = s.first.map { "=+-@\t\r".contains($0) } == true ? "'" + s : s
        return s.contains { ",\"\n\r".contains($0) } ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }
}
