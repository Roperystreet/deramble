import Foundation
import SQLite3

/// One finished dictation.
public struct HistoryEntry: Identifiable, Equatable, Sendable {
    public struct Timings: Equatable, Sendable {
        public var audio: Double
        public var speech: Double
        /// From letting go of the key to the paste being sent.
        public var total: Double

        public init(audio: Double, speech: Double, total: Double) {
            self.audio = audio
            self.speech = speech
            self.total = total
        }
    }

    public var id: Int64 = 0
    public var date: Date
    /// What the speech model heard.
    public var raw: String
    /// What was pasted.
    public var text: String
    public var appName: String
    public var bundleID: String
    /// Seconds.
    public var timings: Timings

    public init(date: Date = .now, raw: String, text: String, appName: String, bundleID: String, timings: Timings) {
        self.date = date
        self.raw = raw
        self.text = text
        self.appName = appName
        self.bundleID = bundleID
        self.timings = timings
    }
}

/// Past dictations in a SQLite file that only this user can read.
public actor History {
    public struct Failure: LocalizedError {
        let message: String
        public var errorDescription: String? { "History: \(message)" }
    }

    private let file: URL
    /// Opened on first use and kept open.
    private var connection: Connection?

    public init(file: URL = AppPaths.support.appending(path: "history.sqlite")) {
        self.file = file
    }

    public func add(_ entry: HistoryEntry) throws {
        try run(
            """
            INSERT INTO dictations (date, raw, text, app_name, bundle_id, audio_seconds, speech_seconds, total_seconds)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            """,
            [
                .number(entry.date.timeIntervalSince1970), .text(entry.raw), .text(entry.text),
                .text(entry.appName), .text(entry.bundleID),
                .number(entry.timings.audio), .number(entry.timings.speech), .number(entry.timings.total),
            ])
    }

    /// Newest first. An empty search returns everything, up to `limit`.
    public func entries(matching search: String = "", limit: Int = 500) throws -> [HistoryEntry] {
        var found: [HistoryEntry] = []
        try run(
            """
            SELECT id, date, raw, text, app_name, bundle_id, audio_seconds, speech_seconds, total_seconds
            FROM dictations
            WHERE ?1 = '' OR instr(lower(text), lower(?1)) OR instr(lower(raw), lower(?1)) OR instr(lower(app_name), lower(?1))
            ORDER BY date DESC, id DESC LIMIT ?2
            """,
            [.text(search), .number(Double(limit))]
        ) { row in
            var entry = HistoryEntry(
                date: Date(timeIntervalSince1970: sqlite3_column_double(row, 1)),
                raw: Self.text(row, 2), text: Self.text(row, 3),
                appName: Self.text(row, 4), bundleID: Self.text(row, 5),
                timings: .init(
                    audio: sqlite3_column_double(row, 6), speech: sqlite3_column_double(row, 7),
                    total: sqlite3_column_double(row, 8)))
            entry.id = sqlite3_column_int64(row, 0)
            found.append(entry)
        }
        return found
    }

    public func deleteEntries(before date: Date) throws {
        try run("DELETE FROM dictations WHERE date < ?", [.number(date.timeIntervalSince1970)])
    }

    public func deleteAll() throws {
        try run("DELETE FROM dictations")
        try run("VACUUM")
    }

    // MARK: - SQLite

    /// Closes the database when the history goes away. Only ever used from inside the actor.
    private final class Connection: @unchecked Sendable {
        let handle: OpaquePointer
        init(_ handle: OpaquePointer) { self.handle = handle }
        deinit { sqlite3_close(handle) }
    }

    private enum Value {
        case text(String)
        case number(Double)
    }

    private func open() throws -> OpaquePointer {
        if let connection { return connection.handle }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: file.path) {
            FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        var handle: OpaquePointer?
        guard sqlite3_open(file.path, &handle) == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "could not open the file"
            sqlite3_close(handle)
            throw Failure(message: message)
        }
        // secure_delete overwrites deleted text instead of leaving it in the file.
        let setup = """
            PRAGMA secure_delete = ON;
            CREATE TABLE IF NOT EXISTS dictations (
                id INTEGER PRIMARY KEY, date REAL NOT NULL, raw TEXT NOT NULL, text TEXT NOT NULL,
                app_name TEXT NOT NULL, bundle_id TEXT NOT NULL,
                audio_seconds REAL NOT NULL, speech_seconds REAL NOT NULL, total_seconds REAL NOT NULL);
            CREATE INDEX IF NOT EXISTS dictations_by_date ON dictations (date);
            """
        guard sqlite3_exec(handle, setup, nil, nil, nil) == SQLITE_OK else {
            let message = String(cString: sqlite3_errmsg(handle))
            sqlite3_close(handle)
            throw Failure(message: message)
        }
        connection = Connection(handle)
        return handle
    }

    private func run(_ sql: String, _ values: [Value] = [], row: (OpaquePointer) -> Void = { _ in }) throws {
        let database = try open()
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw Failure(message: String(cString: sqlite3_errmsg(database)))
        }
        // Tells SQLite to copy the string, because Swift frees it after the call.
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            switch value {
            case .text(let text): sqlite3_bind_text(statement, position, text, -1, copy)
            case .number(let number): sqlite3_bind_double(statement, position, number)
            }
        }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: row(statement)
            case SQLITE_DONE: return
            default: throw Failure(message: String(cString: sqlite3_errmsg(database)))
            }
        }
    }

    private static func text(_ row: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(row, column).map { String(cString: $0) } ?? ""
    }
}
