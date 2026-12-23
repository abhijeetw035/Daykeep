import CryptoKit
import DaykeepDomain
import Foundation

/// Reads the Electron app's `data.json` and its backups.
public struct V1Migrator {
    let calendar: Calendar
    public init(calendar: Calendar = .current) { self.calendar = calendar }

    private struct Meta: Decodable { var rules: [V1Rule]?, labels: [V1Label]?, settings: V1Settings? }
    private struct V1Label: Decodable { var id: String, name: String, color: String? }
    private struct V1Rule: Decodable { var id: String, text: String, freq: String, days: [Int]?, dom: Int?, time: String?, pri: String?, priManual: Bool?, labels: [String]?, start: String?, lastMade: String? }
    private struct V1Settings: Decodable { var issueBase: String?, archiveDays: Int?, escalate: Bool?, autoPri: Bool?, notify: Bool?, morningOn: Bool?, morningAt: String?, eveningOn: Bool?, eveningAt: String? }
    private struct Note: Decodable {
        var id: String, title: String?, body: String?, tasks: [V1Task]?, pinned: Bool?, archived: Bool?, trashed: Bool?, trashedAt: Double?, day: String?, order: Double?, created: Double?, updated: Double?, kind: String?, color: String?, labels: [String]?
    }
    private struct V1Task: Decodable {
        var id: String, text: String?, done: Bool?, doneAt: Double?, pri: String?, priManual: Bool?, blocker: Bool?, created: Double?, touched: Double?, due: String?, remindAt: Double?, notified: Bool?, ruleId: String?, carriedFrom: String?, labels: [String]?, parent: String?, snooze: Double?
    }
    /// One unreadable card must not stop the rest from coming over.
    private struct Lossy<T: Decodable>: Decodable { let value: T?; init(from d: Decoder) throws { value = try? T(from: d) } }
    private struct Backup: Decodable { var notes: [Lossy<Note>], meta: Lossy<Meta>? }

    /// v1 ids are short strings. The same v1 id always gives the same UUID, so importing twice doesn't make copies.
    static func uuid(_ id: String) -> UUID {
        var b = Array(SHA256.hash(data: Data("daykeep-v1:\(id)".utf8)).prefix(16))
        b[6] = b[6] & 0x0F | 0x50; b[8] = b[8] & 0x3F | 0x80
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }

    public func read(_ data: Data) throws -> Archive {
        let decoder = JSONDecoder()
        if let backup = try? decoder.decode(Backup.self, from: data) { return convert(backup.notes.compactMap(\.value), backup.meta?.value) }
        guard let top = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw StorageError.notADaykeepFile }
        func decode<T: Decodable>(_ value: Any) -> T? { (try? JSONSerialization.data(withJSONObject: value)).flatMap { try? decoder.decode(T.self, from: $0) } }
        let notes: [Note] = top.filter { $0.key != "meta" }.values.compactMap { $0 is [String: Any] ? decode($0) : nil }
        guard !notes.isEmpty || top["meta"] is [String: Any] else { throw StorageError.notADaykeepFile }
        return convert(notes, top["meta"].flatMap { $0 is [String: Any] ? decode($0) : nil })
    }

    private func convert(_ notes: [Note], _ meta: Meta?) -> Archive {
        let date = { (ms: Double?) in ms.map { Date(timeIntervalSince1970: $0 / 1000) } }
        let priority = { (s: String?) -> Priority in s == "high" ? .high : s == "low" ? .low : .mid }
        let ids = { (l: [String]?) in (l ?? []).map(Self.uuid) }
        let time = { (s: String?) -> TimeOfDay? in s.flatMap { let p = $0.split(separator: ":").compactMap { Int($0) }; return p.count == 2 ? TimeOfDay(p[0], p[1]) : nil } }
        var out = Archive()
        out.labels = (meta?.labels ?? []).enumerated().map { TaskLabel(id: Self.uuid($1.id), name: TaskLabel.clean($1.name), color: $1.color.flatMap(CardColor.init(rawValue:)) ?? .fog, order: Double($0)) }
        out.rules = (meta?.rules ?? []).compactMap { r in
            let start = r.start.flatMap { LocalDate($0) } ?? LocalDate(Date(), calendar: calendar), days = (r.days ?? []).compactMap(Weekday.init(rawValue:))
            let f: Rule.Frequency
            switch r.freq {
            case "daily": f = .daily
            case "weekdays": f = .weekdays
            case "monthly": f = .monthly(day: r.dom ?? start.day)
            default: f = .weekly(days.isEmpty ? [start.weekday] : days.sorted())
            }
            return Rule(id: Self.uuid(r.id), text: r.text, frequency: f, time: time(r.time), priority: r.pri.map(priority), labelIDs: ids(r.labels), start: start, lastMade: r.lastMade.flatMap { LocalDate($0) })
        }
        var dayCards: [LocalDate: UUID] = [:]
        for n in notes.sorted(by: { ($0.created ?? 0) < ($1.created ?? 0) }) {
            let created = date(n.created) ?? Date(), day = n.day.flatMap { LocalDate($0) }, id = Self.uuid(n.id)
            // v1 made a card for every day, used or not.
            if day != nil, n.trashed != true, (n.tasks ?? []).isEmpty, (n.body ?? "").isEmpty { continue }
            let trashed = n.trashed == true ? date(n.trashedAt) ?? created : nil
            // v1 wrote the day into the title; v2 works it out.
            let title = day.map { n.title == "\($0.day) \(DayFormat.months[$0.month - 1])" } == true ? "" : n.title ?? ""
            out.cards.append(Card(id: id, kind: day != nil ? .day : n.kind == "summary" ? .summary : .note, day: day, title: title, body: n.body ?? "", labelIDs: ids(n.labels), pinned: n.pinned ?? false,
                                  archived: n.archived ?? false, trashedAt: trashed, color: n.color.flatMap(CardColor.init(rawValue:)), order: (n.order ?? n.created).map { $0 / 1000 }, createdAt: created, updatedAt: date(n.updated)))
            if let day, trashed == nil { dayCards[day] = dayCards[day] ?? id }
        }
        for n in notes {
            for (i, t) in (n.tasks ?? []).enumerated() {
                let created = date(t.created) ?? Date(), noteDay = n.day.flatMap { LocalDate($0) }, due = t.due.flatMap { LocalDate($0) }, done = t.done == true
                var card = Self.uuid(n.id)
                // v1 let a task in a note have its own date. In v2 the day is the card, so it moves to that day.
                if noteDay == nil, let due, !done, n.trashed != true {
                    if dayCards[due] == nil {
                        let made = Card(id: Self.uuid("day:\(due)"), kind: .day, day: due, createdAt: created)
                        out.cards.append(made); dayCards[due] = made.id
                    }
                    card = dayCards[due]!
                }
                let remind = date(t.remindAt)
                out.tasks.append(TaskItem(id: Self.uuid(t.id), cardID: card, parentID: t.parent.map(Self.uuid), text: t.text ?? "", doneAt: done ? date(t.doneAt) ?? date(t.touched) ?? created : nil, priority: priority(t.pri),
                                          priorityIsManual: t.priManual ?? false, blocker: t.blocker ?? false, labelIDs: ids(t.labels), remindAt: remind, remindedAt: t.notified == true ? remind : nil, ruleID: t.ruleId.map(Self.uuid),
                                          originDay: t.carriedFrom.flatMap { LocalDate($0) } ?? noteDay ?? due ?? LocalDate(created, calendar: calendar), snoozedUntil: date(t.snooze), createdAt: created, touchedAt: date(t.touched), order: Double(i)))
            }
        }
        if let s = meta?.settings {
            var a = AppSettings()
            a.issueBase = s.issueBase ?? ""; a.archiveAfterDays = s.archiveDays ?? a.archiveAfterDays; a.escalate = s.escalate ?? true; a.autoPriority = s.autoPri ?? true; a.notifications = s.notify ?? true
            a.morningOn = s.morningOn ?? true; a.morningAt = time(s.morningAt) ?? a.morningAt; a.eveningOn = s.eveningOn ?? true; a.eveningAt = time(s.eveningAt) ?? a.eveningAt
            out.settings = try? JSONEncoder().encode(a)
        }
        return out
    }
}
