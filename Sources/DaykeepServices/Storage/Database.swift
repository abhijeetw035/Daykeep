import Foundation
import SQLite3

public enum StorageError: Error, Equatable {
    case sqlite(code: Int32, message: String)
    case damaged
    case notADaykeepFile
}

/// A thin layer over the SQLite built into macOS. Not thread-safe: `SQLiteRepository` owns it.
final class Database {
    enum Value { case null, int(Int), real(Double), text(String), blob(Data) }

    private var handle: OpaquePointer?
    private var statements: [String: OpaquePointer] = [:]
    private static let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(path: String) throws {
        let code = sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
        guard code == SQLITE_OK else { defer { sqlite3_close_v2(handle) }; throw error(code) }
        sqlite3_busy_timeout(handle, 2000)
    }

    deinit { close() }
    /// Lets go without closing. Closing would write what is waiting in the -wal file into a file that should stay as it is.
    func abandon() { handle = nil }

    func close() {
        statements.values.forEach { sqlite3_finalize($0) }
        statements = [:]
        sqlite3_close_v2(handle)
        handle = nil
    }

    func execute(_ sql: String) throws {
        let code = sqlite3_exec(handle, sql, nil, nil, nil)
        guard code == SQLITE_OK else { throw error(code) }
    }

    func run(_ sql: String, _ values: [Value] = []) throws { _ = try query(sql, values) { _ in } }

    func query<T>(_ sql: String, _ values: [Value] = [], row: (Row) throws -> T) throws -> [T] {
        let statement = try prepare(sql)
        defer { sqlite3_reset(statement); sqlite3_clear_bindings(statement) }
        for (i, value) in values.enumerated() {
            let n = Int32(i + 1)
            switch value {
            case .null: sqlite3_bind_null(statement, n)
            case .int(let v): sqlite3_bind_int64(statement, n, Int64(v))
            case .real(let v): sqlite3_bind_double(statement, n, v)
            case .text(let v): sqlite3_bind_text(statement, n, v, -1, Self.copy)
            case .blob(let v): _ = v.withUnsafeBytes { sqlite3_bind_blob(statement, n, $0.baseAddress, Int32(v.count), Self.copy) }
            }
        }
        var out: [T] = []
        while true {
            let code = sqlite3_step(statement)
            if code == SQLITE_DONE { return out }
            guard code == SQLITE_ROW else { throw error(code) }
            out.append(try row(Row(statement: statement)))
        }
    }

    /// Everything in `body` is saved, or none of it is.
    func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        if let s = statements[sql] { return s }
        var s: OpaquePointer?
        let code = sqlite3_prepare_v3(handle, sql, -1, UInt32(SQLITE_PREPARE_PERSISTENT), &s, nil)
        guard code == SQLITE_OK, let s else { throw error(code) }
        statements[sql] = s
        return s
    }

    private func error(_ code: Int32) -> StorageError {
        code == SQLITE_CORRUPT || code == SQLITE_NOTADB ? .damaged : .sqlite(code: code, message: String(cString: sqlite3_errmsg(handle)))
    }

    struct Row {
        fileprivate let statement: OpaquePointer
        func isNull(_ i: Int32) -> Bool { sqlite3_column_type(statement, i) == SQLITE_NULL }
        func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(statement, i)) }
        func bool(_ i: Int32) -> Bool { int(i) != 0 }
        func real(_ i: Int32) -> Double { sqlite3_column_double(statement, i) }
        func text(_ i: Int32) -> String { sqlite3_column_text(statement, i).map { String(cString: $0) } ?? "" }
        func optionalText(_ i: Int32) -> String? { isNull(i) ? nil : text(i) }
        func date(_ i: Int32) -> Date? { isNull(i) ? nil : Date(timeIntervalSinceReferenceDate: real(i)) }
        func uuid(_ i: Int32) -> UUID? { optionalText(i).flatMap(UUID.init(uuidString:)) }
        func uuids(_ i: Int32) -> [UUID] { text(i).split(separator: ",").compactMap { UUID(uuidString: String($0)) } }
        func data(_ i: Int32) -> Data { sqlite3_column_blob(statement, i).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(statement, i))) } ?? Data() }
    }
}

extension Database.Value {
    static func date(_ d: Date?) -> Self { d.map { .real($0.timeIntervalSinceReferenceDate) } ?? .null }
    static func uuid(_ u: UUID?) -> Self { u.map { .text($0.uuidString) } ?? .null }
    static func uuids(_ u: [UUID]) -> Self { .text(u.map(\.uuidString).joined(separator: ",")) }
    static func string(_ s: String?) -> Self { s.map { .text($0) } ?? .null }
    static func bool(_ b: Bool) -> Self { .int(b ? 1 : 0) }
}
