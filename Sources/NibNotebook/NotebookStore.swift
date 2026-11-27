import Foundation
import NibInk
import SQLite3

public struct NotebookStoreError: Error, LocalizedError {
    public let message: String

    public init(message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}

public struct NotebookInfo: Identifiable, Equatable, Sendable {
    public let id: Int64
    public var title: String
    public var updated: Date
}

public struct PageInfo: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let notebookID: Int64
    public var sort: Int
    public var background: InkBackground
    public var updated: Date
}

/// Notebooks and pages in one SQLite file. Each page keeps its strokes as JSON in one row, so a
/// page saves and loads in a single statement. Not thread-safe: use from one thread.
public final class NotebookStore {
    public let url: URL
    private var db: OpaquePointer?

    /// Current schema. Bump it and add a step to `migrate()` when the tables change.
    static let schemaVersion: Int32 = 1
    /// Page size in points (A4 proportions), used for drawing and PDF export.
    public static let pageSize = CGSize(width: 1000, height: 1414)

    public init(url: URL) throws {
        self.url = url
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            sqlite3_close(db)
            db = nil
            throw NotebookStoreError(message: "Could not open the notebook database: \(message)")
        }
        try exec("PRAGMA foreign_keys = ON")
        try exec("PRAGMA journal_mode = WAL")
        try migrate()
    }

    deinit { sqlite3_close(db) }

    private func migrate() throws {
        let version = try query("PRAGMA user_version") { sqlite3_column_int($0, 0) }.first ?? 0
        if version < 1 {
            try transaction {
                try exec("""
                    CREATE TABLE notebooks (
                        id INTEGER PRIMARY KEY,
                        title TEXT NOT NULL,
                        sort INTEGER NOT NULL,
                        created REAL NOT NULL,
                        updated REAL NOT NULL)
                    """)
                try exec("""
                    CREATE TABLE pages (
                        id INTEGER PRIMARY KEY,
                        notebook_id INTEGER NOT NULL REFERENCES notebooks(id) ON DELETE CASCADE,
                        sort INTEGER NOT NULL,
                        background TEXT NOT NULL,
                        strokes BLOB NOT NULL,
                        created REAL NOT NULL,
                        updated REAL NOT NULL)
                    """)
                try exec("CREATE INDEX pages_by_notebook ON pages(notebook_id, sort)")
                try exec("PRAGMA user_version = \(Self.schemaVersion)")
            }
        }
    }

    // MARK: Notebooks

    public func notebooks() throws -> [NotebookInfo] {
        try query("SELECT id, title, updated FROM notebooks ORDER BY sort, id") { stmt in
            NotebookInfo(id: sqlite3_column_int64(stmt, 0), title: Self.text(stmt, 1),
                         updated: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2)))
        }
    }

    /// Creates a notebook with one empty page.
    @discardableResult
    public func createNotebook(title: String, background: InkBackground = .ruled) throws -> NotebookInfo {
        let now = Date().timeIntervalSince1970
        var id: Int64 = 0
        try transaction {
            let sort = try query("SELECT COALESCE(MAX(sort), 0) + 1 FROM notebooks") { sqlite3_column_int($0, 0) }.first ?? 1
            try run("INSERT INTO notebooks (title, sort, created, updated) VALUES (?, ?, ?, ?)",
                    .text(title), .int(Int64(sort)), .real(now), .real(now))
            id = sqlite3_last_insert_rowid(db)
            _ = try insertPage(notebook: id, sort: 1, background: background, now: now)
        }
        return NotebookInfo(id: id, title: title, updated: Date(timeIntervalSince1970: now))
    }

    public func renameNotebook(_ id: Int64, to title: String) throws {
        try run("UPDATE notebooks SET title = ?, updated = ? WHERE id = ?", .text(title), .real(Date().timeIntervalSince1970), .int(id))
    }

    /// Deletes a notebook and all its pages.
    public func deleteNotebook(_ id: Int64) throws {
        try run("DELETE FROM notebooks WHERE id = ?", .int(id))
    }

    // MARK: Pages

    public func pages(in notebook: Int64) throws -> [PageInfo] {
        try query("SELECT id, notebook_id, sort, background, updated FROM pages WHERE notebook_id = ? ORDER BY sort, id",
                  .int(notebook)) { stmt in
            PageInfo(id: sqlite3_column_int64(stmt, 0), notebookID: sqlite3_column_int64(stmt, 1),
                     sort: Int(sqlite3_column_int(stmt, 2)),
                     background: InkBackground(rawValue: Self.text(stmt, 3)) ?? .white,
                     updated: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 4)))
        }
    }

    /// Adds a page after `after` (or at the end), shifting later pages down.
    @discardableResult
    public func addPage(to notebook: Int64, background: InkBackground, after: Int64? = nil) throws -> PageInfo {
        let now = Date().timeIntervalSince1970
        var page: PageInfo?
        try transaction {
            let existing = try pages(in: notebook)
            let sort: Int
            if let after, let anchor = existing.first(where: { $0.id == after }) {
                sort = anchor.sort + 1
                try run("UPDATE pages SET sort = sort + 1 WHERE notebook_id = ? AND sort >= ?", .int(notebook), .int(Int64(sort)))
            } else {
                sort = (existing.map(\.sort).max() ?? 0) + 1
            }
            page = try insertPage(notebook: notebook, sort: sort, background: background, now: now)
            try touch(notebook: notebook, now: now)
        }
        guard let page else { throw NotebookStoreError(message: "The page was not created.") }
        return page
    }

    private func insertPage(notebook: Int64, sort: Int, background: InkBackground, now: Double) throws -> PageInfo {
        try run("INSERT INTO pages (notebook_id, sort, background, strokes, created, updated) VALUES (?, ?, ?, ?, ?, ?)",
                .int(notebook), .int(Int64(sort)), .text(background.rawValue), .blob(Data("[]".utf8)), .real(now), .real(now))
        return PageInfo(id: sqlite3_last_insert_rowid(db), notebookID: notebook, sort: sort, background: background,
                        updated: Date(timeIntervalSince1970: now))
    }

    public func deletePage(_ id: Int64) throws {
        try run("DELETE FROM pages WHERE id = ?", .int(id))
    }

    public func setBackground(_ background: InkBackground, page: Int64) throws {
        try run("UPDATE pages SET background = ?, updated = ? WHERE id = ?",
                .text(background.rawValue), .real(Date().timeIntervalSince1970), .int(page))
    }

    public func strokes(page: Int64) throws -> [InkStroke] {
        guard let data = try query("SELECT strokes FROM pages WHERE id = ?", .int(page), map: Self.blob).first else {
            throw NotebookStoreError(message: "Page \(page) does not exist.")
        }
        do {
            return try JSONDecoder().decode([InkStroke].self, from: data)
        } catch {
            throw NotebookStoreError(message: "Page \(page) could not be read: \(error.localizedDescription)")
        }
    }

    public func save(strokes: [InkStroke], page: Int64) throws {
        let data = try JSONEncoder().encode(strokes)
        let now = Date().timeIntervalSince1970
        try transaction {
            try run("UPDATE pages SET strokes = ?, updated = ? WHERE id = ?", .blob(data), .real(now), .int(page))
            try run("UPDATE notebooks SET updated = ? WHERE id = (SELECT notebook_id FROM pages WHERE id = ?)",
                    .real(now), .int(page))
        }
    }

    private func touch(notebook: Int64, now: Double) throws {
        try run("UPDATE notebooks SET updated = ? WHERE id = ?", .real(now), .int(notebook))
    }

    // MARK: Backups

    /// Writes today's backup into `folder` unless one exists, and keeps only the newest `keep`.
    /// Returns the backup written, or nil when today's already existed.
    @discardableResult
    public func backupDaily(into folder: URL, keep: Int = 7, today: Date = Date()) throws -> URL? {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let file = folder.appendingPathComponent("Notebook \(formatter.string(from: today)).sqlite")
        var written: URL?
        if !FileManager.default.fileExists(atPath: file.path) {
            try run("VACUUM INTO ?", .text(file.path))
            written = file
        }
        let backups = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("Notebook ") && $0.pathExtension == "sqlite" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in backups.dropFirst(keep) { try FileManager.default.removeItem(at: old) }
        return written
    }

    // MARK: SQLite plumbing

    enum Value {
        case int(Int64)
        case real(Double)
        case text(String)
        case blob(Data)
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private func error(_ what: String) -> NotebookStoreError {
        NotebookStoreError(message: "\(what): \(String(cString: sqlite3_errmsg(db)))")
    }

    private func exec(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw error("Database error") }
    }

    private func transaction(_ body: () throws -> Void) throws {
        try exec("BEGIN IMMEDIATE")
        do {
            try body()
            try exec("COMMIT")
        } catch {
            // Roll back so a failed step leaves no half-written change; the original error is rethrown.
            sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
            throw error
        }
    }

    private func prepare(_ sql: String, _ values: [Value]) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw error("Database error") }
        for (i, value) in values.enumerated() {
            let index = Int32(i + 1)
            let rc: Int32
            switch value {
            case let .int(v): rc = sqlite3_bind_int64(stmt, index, v)
            case let .real(v): rc = sqlite3_bind_double(stmt, index, v)
            case let .text(v): rc = sqlite3_bind_text(stmt, index, v, -1, Self.transient)
            case let .blob(v): rc = v.withUnsafeBytes { sqlite3_bind_blob(stmt, index, $0.baseAddress, Int32($0.count), Self.transient) }
            }
            guard rc == SQLITE_OK else {
                sqlite3_finalize(stmt)
                throw error("Database error")
            }
        }
        return stmt
    }

    private func run(_ sql: String, _ values: Value...) throws {
        let stmt = try prepare(sql, values)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw error("Database error") }
    }

    private func query<T>(_ sql: String, _ values: Value..., map: (OpaquePointer?) -> T) throws -> [T] {
        let stmt = try prepare(sql, values)
        defer { sqlite3_finalize(stmt) }
        var rows: [T] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW { rows.append(map(stmt)); continue }
            if rc == SQLITE_DONE { break }
            throw error("Database error")
        }
        return rows
    }

    private static func text(_ stmt: OpaquePointer?, _ column: Int32) -> String {
        sqlite3_column_text(stmt, column).map { String(cString: $0) } ?? ""
    }

    private static func blob(_ stmt: OpaquePointer?) -> Data {
        let count = Int(sqlite3_column_bytes(stmt, 0))
        guard count > 0, let bytes = sqlite3_column_blob(stmt, 0) else { return Data() }
        return Data(bytes: bytes, count: count)
    }
}
