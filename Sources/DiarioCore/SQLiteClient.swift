import Foundation
import SQLite3

/// SQLite 绑定参数值类型。
enum SQLValue {
    case null
    case int(Int64)
    case double(Double)
    case text(String)
}

/// 单行 SQLite 查询结果，封装强类型列读取，避免裸指针越界。
final class SQLRow {
    private let stmt: OpaquePointer

    init(stmt: OpaquePointer) {
        self.stmt = stmt
    }

    func int64(_ index: Int32) -> Int64 {
        sqlite3_column_int64(stmt, index)
    }

    func int(_ index: Int32) -> Int {
        Int(sqlite3_column_int64(stmt, index))
    }

    func optionalInt64(_ index: Int32) -> Int64? {
        if sqlite3_column_type(stmt, index) == SQLITE_NULL { return nil }
        return sqlite3_column_int64(stmt, index)
    }

    func text(_ index: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: cStr)
    }

    func bool(_ index: Int32) -> Bool {
        sqlite3_column_int64(stmt, index) != 0
    }
}

/// 轻量级线程安全 SQLite3 封装，直接复用系统 libsqlite3。
final class SQLiteConnection: @unchecked Sendable {
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()
    let path: String

    /// 打开或创建 SQLite 数据库（readOnly = true 用于只读迁移，绝不修改源文件）。
    init(path: String, readOnly: Bool = false) throws {
        self.path = path
        if !readOnly {
            let dir = URL(fileURLWithPath: path).deletingLastPathComponent()
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            } catch {
                throw DiarioError.io("无法创建数据库目录 \(dir.path): \(error.localizedDescription)")
            }
        }

        let flags: Int32 = readOnly
            ? (SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX)
            : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX)

        var handle: OpaquePointer?
        let rc = sqlite3_open_v2(path, &handle, flags, nil)
        guard rc == SQLITE_OK, let opened = handle else {
            let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "sqlite open rc=\(rc)"
            if let handle { sqlite3_close(handle) }
            throw DiarioError.database("打开数据库失败（\(path)）: \(msg)")
        }
        self.db = opened

        if !readOnly {
            try execute("PRAGMA journal_mode = WAL;")
            try execute("PRAGMA busy_timeout = 5000;")
            try execute("PRAGMA foreign_keys = ON;")
        } else {
            try execute("PRAGMA busy_timeout = 5000;")
        }
    }

    deinit {
        lock.lock()
        if let db {
            sqlite3_close_v2(db)
            self.db = nil
        }
        lock.unlock()
    }

    /// 显式执行 WAL checkpoint（用于备份或停写前收口）。
    func checkpointTruncate() throws {
        try withLock {
            try execute("PRAGMA wal_checkpoint(TRUNCATE);")
        }
    }

    /// 在锁内执行原子操作。
    func withLock<T>(_ body: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    /// 在事务内执行多条语句，任何异常自动回滚（防止半写入与未释放事务）。
    func transaction<T>(_ body: () throws -> T) throws -> T {
        try withLock {
            try execute("BEGIN IMMEDIATE;")
            do {
                let result = try body()
                try execute("COMMIT;")
                return result
            } catch {
                _ = try? execute("ROLLBACK;")
                throw error
            }
        }
    }

    /// 执行无返回行的多语句 SQL（如 DDL / PRAGMA）。
    func execute(_ sql: String) throws {
        try withLock {
            guard let db else { throw DiarioError.database("数据库连接已关闭") }
            var errMsg: UnsafeMutablePointer<CChar>?
            let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
            if rc != SQLITE_OK {
                let message = errMsg.map { String(cString: $0) } ?? currentErrorMessage()
                if let errMsg { sqlite3_free(errMsg) }
                throw DiarioError.database("SQL 执行失败: \(message)")
            }
        }
    }

    /// 执行带参数的写语句，返回受影响行数。
    @discardableResult
    func run(_ sql: String, _ params: [SQLValue] = []) throws -> Int {
        try withLock {
            let stmt = try prepare(sql, params)
            defer { sqlite3_finalize(stmt) }
            let rc = sqlite3_step(stmt)
            guard rc == SQLITE_DONE || rc == SQLITE_ROW else {
                throw DiarioError.database("SQL 写入失败: \(currentErrorMessage())")
            }
            guard let db else { return 0 }
            return Int(sqlite3_changes(db))
        }
    }

    /// 执行插入语句并返回新插入的 rowid。
    func insert(_ sql: String, _ params: [SQLValue] = []) throws -> Int64 {
        try withLock {
            let stmt = try prepare(sql, params)
            defer { sqlite3_finalize(stmt) }
            let rc = sqlite3_step(stmt)
            guard rc == SQLITE_DONE else {
                throw DiarioError.database("SQL 插入失败: \(currentErrorMessage())")
            }
            guard let db else { throw DiarioError.database("数据库连接已关闭") }
            return sqlite3_last_insert_rowid(db)
        }
    }

    /// 查询多行结果。
    func query<T>(_ sql: String, _ params: [SQLValue] = [], map: (SQLRow) throws -> T) throws -> [T] {
        try withLock {
            let stmt = try prepare(sql, params)
            defer { sqlite3_finalize(stmt) }
            var results: [T] = []
            while true {
                let rc = sqlite3_step(stmt)
                if rc == SQLITE_ROW {
                    results.append(try map(SQLRow(stmt: stmt)))
                } else if rc == SQLITE_DONE {
                    break
                } else {
                    throw DiarioError.database("SQL 查询失败: \(currentErrorMessage())")
                }
            }
            return results
        }
    }

    /// 查询首行结果（无结果返回 nil）。
    func queryOne<T>(_ sql: String, _ params: [SQLValue] = [], map: (SQLRow) throws -> T) throws -> T? {
        try withLock {
            let stmt = try prepare(sql, params)
            defer { sqlite3_finalize(stmt) }
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                return try map(SQLRow(stmt: stmt))
            } else if rc == SQLITE_DONE {
                return nil
            } else {
                throw DiarioError.database("SQL 单行查询失败: \(currentErrorMessage())")
            }
        }
    }

    private func prepare(_ sql: String, _ params: [SQLValue]) throws -> OpaquePointer {
        guard let db else { throw DiarioError.database("数据库连接已关闭") }
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let prepared = stmt else {
            throw DiarioError.database("SQL 预编译失败: \(currentErrorMessage()) | SQL: \(sql)")
        }
        for (idx, value) in params.enumerated() {
            let col = Int32(idx + 1)
            let bindRC: Int32
            switch value {
            case .null:
                bindRC = sqlite3_bind_null(prepared, col)
            case .int(let v):
                bindRC = sqlite3_bind_int64(prepared, col, v)
            case .double(let v):
                bindRC = sqlite3_bind_double(prepared, col, v)
            case .text(let s):
                bindRC = s.withCString { cStr in
                    sqlite3_bind_text(prepared, col, cStr, -1, Self.transient)
                }
            }
            if bindRC != SQLITE_OK {
                sqlite3_finalize(prepared)
                throw DiarioError.database("SQL 参数绑定失败 (pos=\(col)): \(currentErrorMessage())")
            }
        }
        return prepared
    }

    private func currentErrorMessage() -> String {
        guard let db else { return "database closed" }
        return String(cString: sqlite3_errmsg(db))
    }
}
