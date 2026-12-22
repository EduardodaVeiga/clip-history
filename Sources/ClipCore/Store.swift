import Foundation
import SQLite3

public struct StoreError: Error, CustomStringConvertible { public let description: String }

/// History on disk. Safe to call from any thread.
public final class Store: @unchecked Sendable {
    public static let maxAge: TimeInterval = 30 * 24 * 3600
    public static let maxCount = 1000
    /// Characters of each entry held in memory for search and preview.
    static let memoryTextLimit = 100_000

    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()

    public init(directory: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let path = directory.appendingPathComponent("history.sqlite").path
        if !fm.fileExists(atPath: path) { fm.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600]) }
        guard sqlite3_open(path, &db) == SQLITE_OK else { throw error() }
        // secure_delete overwrites removed entries, so a deleted password does not linger in the file.
        for pragma in ["auto_vacuum = FULL", "secure_delete = ON", "foreign_keys = ON", "journal_mode = TRUNCATE"] {
            try run("PRAGMA \(pragma)")
        }
        try run("""
            CREATE TABLE IF NOT EXISTS items(
              id INTEGER PRIMARY KEY AUTOINCREMENT, hash TEXT NOT NULL UNIQUE, kind TEXT NOT NULL, text TEXT NOT NULL,
              ocr TEXT, app_name TEXT, app_id TEXT, copied_at REAL NOT NULL, pinned INTEGER NOT NULL DEFAULT 0,
              bytes INTEGER NOT NULL, width INTEGER NOT NULL, height INTEGER NOT NULL, thumb BLOB)
            """)
        try run("""
            CREATE TABLE IF NOT EXISTS reps(
              item_id INTEGER NOT NULL REFERENCES items(id) ON DELETE CASCADE,
              part INTEGER NOT NULL, position INTEGER NOT NULL, type TEXT NOT NULL, data BLOB NOT NULL,
              PRIMARY KEY(item_id, part, position))
            """)
        // Version 1 changed image thumbnails to wide strips; dropping the old ones makes the app redraw them.
        if try query("PRAGMA user_version", map: { sqlite3_column_int($0, 0) }).first == 0 {
            try run("UPDATE items SET thumb = NULL")
            try run("PRAGMA user_version = 1")
        }
    }

    deinit { sqlite3_close(db) }

    /// Adds a copy. Copying the same thing again refreshes the existing entry (and keeps its pin).
    @discardableResult
    public func insert(_ c: Capture, at date: Date = .now) throws -> Int64 {
        try transaction {
            let bytes = c.items.joined().reduce(0) { $0 + $1.data.count }
            try run("""
                INSERT INTO items(hash, kind, text, app_name, app_id, copied_at, bytes, width, height, thumb)
                VALUES(?,?,?,?,?,?,?,?,?,?)
                ON CONFLICT(hash) DO UPDATE SET app_name = excluded.app_name, app_id = excluded.app_id,
                  copied_at = excluded.copied_at, bytes = excluded.bytes
                """, c.hash, c.kind.rawValue, c.text, c.appName, c.appBundleID, date.timeIntervalSince1970,
                bytes, c.width, c.height, c.thumbnail)
            let id = try query("SELECT id FROM items WHERE hash = ?", c.hash) { sqlite3_column_int64($0, 0) }[0]
            try run("DELETE FROM reps WHERE item_id = ?", id)
            for (part, group) in c.items.enumerated() {
                for (position, rep) in group.enumerated() {
                    try run("INSERT INTO reps VALUES(?,?,?,?,?)", id, part, position, rep.type, rep.data)
                }
            }
            return id
        }
    }

    /// Pinned first, then most recent.
    public func items() throws -> [ClipItem] {
        try query("""
            SELECT id, kind, substr(text, 1, \(Self.memoryTextLimit)), ocr, app_name, app_id, copied_at, pinned, bytes,
              length(text), width, height, thumb
            FROM items ORDER BY pinned DESC, copied_at DESC, id DESC
            """) { s in
            ClipItem(id: sqlite3_column_int64(s, 0), kind: ClipKind(rawValue: string(s, 1) ?? "") ?? .text,
                     text: string(s, 2) ?? "", ocr: string(s, 3), appName: string(s, 4), appBundleID: string(s, 5),
                     copiedAt: Date(timeIntervalSince1970: sqlite3_column_double(s, 6)), pinned: sqlite3_column_int(s, 7) != 0,
                     byteCount: Int(sqlite3_column_int64(s, 8)), characterCount: Int(sqlite3_column_int64(s, 9)),
                     width: Int(sqlite3_column_int64(s, 10)), height: Int(sqlite3_column_int64(s, 11)),
                     thumbnail: blob(s, 12))
        }
    }

    public func fullText(_ id: Int64) throws -> String {
        try query("SELECT text FROM items WHERE id = ?", id) { string($0, 0) ?? "" }.first ?? ""
    }

    public func reps(_ id: Int64) throws -> [[Rep]] {
        var groups: [[Rep]] = []
        var lastPart = -1
        for (part, rep) in try query("SELECT part, type, data FROM reps WHERE item_id = ? ORDER BY part, position", id, map: { s in
            (Int(sqlite3_column_int(s, 0)), Rep(type: string(s, 1) ?? "", data: blob(s, 2) ?? Data()))
        }) {
            if part != lastPart { groups.append([]); lastPart = part }
            groups[groups.count - 1].append(rep)
        }
        return groups
    }

    public func touch(_ id: Int64, at date: Date = .now) throws {
        try run("UPDATE items SET copied_at = ? WHERE id = ?", date.timeIntervalSince1970, id)
    }
    public func setPinned(_ id: Int64, _ pinned: Bool) throws {
        try run("UPDATE items SET pinned = ? WHERE id = ?", pinned ? 1 : 0, id)
    }
    public func setOCR(_ id: Int64, _ text: String) throws { try run("UPDATE items SET ocr = ? WHERE id = ?", text, id) }
    public func imagesWithoutOCR() throws -> [Int64] {
        try query("SELECT id FROM items WHERE kind = 'image' AND ocr IS NULL ORDER BY copied_at DESC") { sqlite3_column_int64($0, 0) }
    }
    public func setThumbnail(_ id: Int64, _ data: Data) throws { try run("UPDATE items SET thumb = ? WHERE id = ?", data, id) }
    public func imagesWithoutThumbnail() throws -> [Int64] {
        try query("SELECT id FROM items WHERE kind = 'image' AND thumb IS NULL ORDER BY copied_at DESC") { sqlite3_column_int64($0, 0) }
    }
    public func delete(_ id: Int64) throws { try run("DELETE FROM items WHERE id = ?", id) }
    public func clear(includingPinned: Bool) throws {
        try run(includingPinned ? "DELETE FROM items" : "DELETE FROM items WHERE pinned = 0")
    }

    /// Drops unpinned entries past the age or count limit.
    public func prune(now: Date = .now, maxAge: TimeInterval = Store.maxAge, maxCount: Int = Store.maxCount) throws {
        try run("DELETE FROM items WHERE pinned = 0 AND copied_at < ?", now.timeIntervalSince1970 - maxAge)
        try run("""
            DELETE FROM items WHERE pinned = 0 AND id NOT IN
              (SELECT id FROM items WHERE pinned = 0 ORDER BY copied_at DESC, id DESC LIMIT ?)
            """, maxCount)
    }

    // MARK: SQLite

    private func error() -> StoreError { StoreError(description: String(cString: sqlite3_errmsg(db))) }

    private func transaction<T>(_ body: () throws -> T) throws -> T {
        lock.lock(); defer { lock.unlock() }
        try run("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try run("COMMIT")
            return result
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    private func run(_ sql: String, _ args: Any?...) throws { _ = try step(sql, args) { _ in () } }
    private func query<T>(_ sql: String, _ args: Any?..., map: (OpaquePointer) -> T) throws -> [T] { try step(sql, args, map) }

    private func step<T>(_ sql: String, _ args: [Any?], _ map: (OpaquePointer) -> T) throws -> [T] {
        lock.lock(); defer { lock.unlock() }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let s = statement else { throw error() }
        defer { sqlite3_finalize(s) }
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, arg) in args.enumerated() {
            let n = Int32(i + 1)
            let rc: Int32
            switch arg {
            case nil: rc = sqlite3_bind_null(s, n)
            case let v as Int: rc = sqlite3_bind_int64(s, n, Int64(v))
            case let v as Int64: rc = sqlite3_bind_int64(s, n, v)
            case let v as Double: rc = sqlite3_bind_double(s, n, v)
            case let v as String:
                rc = Array(v.utf8).withUnsafeBufferPointer { b in
                    b.isEmpty ? sqlite3_bind_text(s, n, "", 0, copy)
                        : b.withMemoryRebound(to: CChar.self) { sqlite3_bind_text(s, n, $0.baseAddress, Int32($0.count), copy) }
                }
            case let v as Data:
                rc = v.isEmpty ? sqlite3_bind_zeroblob(s, n, 0)
                    : v.withUnsafeBytes { sqlite3_bind_blob(s, n, $0.baseAddress, Int32($0.count), copy) }
            default: throw StoreError(description: "unsupported value")
            }
            guard rc == SQLITE_OK else { throw error() }
        }
        var rows: [T] = []
        while true {
            switch sqlite3_step(s) {
            case SQLITE_ROW: rows.append(map(s))
            case SQLITE_DONE: return rows
            default: throw error()
            }
        }
    }

    private func string(_ s: OpaquePointer, _ i: Int32) -> String? {
        guard let p = sqlite3_column_text(s, i) else { return nil }
        return String(decoding: UnsafeBufferPointer(start: p, count: Int(sqlite3_column_bytes(s, i))), as: UTF8.self)
    }
    private func blob(_ s: OpaquePointer, _ i: Int32) -> Data? {
        guard let p = sqlite3_column_blob(s, i) else { return nil }
        return Data(bytes: p, count: Int(sqlite3_column_bytes(s, i)))
    }
}
