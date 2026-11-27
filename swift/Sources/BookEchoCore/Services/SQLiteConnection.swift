import Foundation
import SQLite3

/// SQLite 操作错误类型
public enum SQLiteError: Error, LocalizedError, Sendable {
    case openFailed(path: String, message: String)
    case prepareFailed(sql: String, message: String)
    case stepFailed(sql: String, message: String)

    public var errorDescription: String? {
        switch self {
        case let .openFailed(path, msg):
            return "无法打开数据库 \(path): \(msg)"
        case let .prepareFailed(sql, msg):
            return "SQL 编译失败 (\(msg)): \(sql)"
        case let .stepFailed(sql, msg):
            return "SQL 执行失败 (\(msg)): \(sql)"
        }
    }
}

/// SQLite 参数绑定值枚举
public enum SQLiteValue: Sendable {
    case text(String)
    case int(Int64)
    case double(Double)
    case null

    public static func from(_ str: String?) -> SQLiteValue {
        if let str { return .text(str) }
        return .null
    }

    public static func from(_ num: Int?) -> SQLiteValue {
        if let num { return .int(Int64(num)) }
        return .null
    }

    public static func from(_ num: Int64?) -> SQLiteValue {
        if let num { return .int(num) }
        return .null
    }

    public static func from(_ num: Double?) -> SQLiteValue {
        if let num { return .double(num) }
        return .null
    }
}

/// 单行查询结果的列读取封装
public final class SQLiteRow {
    private let stmt: OpaquePointer

    init(stmt: OpaquePointer) {
        self.stmt = stmt
    }

    /// 读取指定列的字符串值，NULL 时返回 `nil`
    public func string(_ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let cStr = sqlite3_column_text(stmt, index) else {
            return nil
        }
        return String(cString: cStr)
    }

    /// 读取指定列的整型值，NULL 时返回 `nil`
    public func int64(_ index: Int32) -> Int64? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else {
            return nil
        }
        return sqlite3_column_int64(stmt, index)
    }

    /// 读取指定列的 `Int` 值，NULL 时返回 `nil`
    public func int(_ index: Int32) -> Int? {
        int64(index).map { Int($0) }
    }

    /// 读取指定列的浮点值，NULL 时返回 `nil`
    public func double(_ index: Int32) -> Double? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else {
            return nil
        }
        return sqlite3_column_double(stmt, index)
    }

    /// 读取指定列的二进制 BLOB 数据，NULL 时返回 `nil`
    public func data(_ index: Int32) -> Data? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else {
            return nil
        }
        let byteCount = Int(sqlite3_column_bytes(stmt, index))
        if byteCount == 0 { return Data() }
        guard let blob = sqlite3_column_blob(stmt, index) else {
            return nil
        }
        return Data(bytes: blob, count: byteCount)
    }
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// 基于系统 `SQLite3` 的轻量级安全数据库连接封装，支持只读/读写模式、参数化查询与事务。
public final class SQLiteConnection {
    private var db: OpaquePointer?

    /// 打开指定路径的 SQLite 数据库。
    /// - Parameters:
    ///   - path: 数据库文件路径
    ///   - readonly: 是否以只读模式打开，默认 `false`
    /// - Throws: 当数据库无法打开时抛出 `SQLiteError.openFailed`
    public init(path: String, readonly: Bool = false) throws {
        let flags = readonly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        var handle: OpaquePointer?
        let rc = sqlite3_open_v2(path, &handle, flags, nil)
        if rc != SQLITE_OK {
            let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "未知错误 (code \(rc))"
            if let handle { sqlite3_close(handle) }
            throw SQLiteError.openFailed(path: path, message: msg)
        }
        self.db = handle
    }

    deinit {
        close()
    }

    /// 关闭数据库连接并释放句柄。
    public func close() {
        if let db {
            sqlite3_close(db)
            self.db = nil
        }
    }

    private func lastErrorMessage() -> String {
        guard let db else { return "数据库已关闭" }
        return String(cString: sqlite3_errmsg(db))
    }

    private func bind(_ stmt: OpaquePointer, params: [SQLiteValue]) {
        for (idx, param) in params.enumerated() {
            let col = Int32(idx + 1)
            switch param {
            case let .text(val):
                sqlite3_bind_text(stmt, col, val, -1, sqliteTransient)
            case let .int(val):
                sqlite3_bind_int64(stmt, col, val)
            case let .double(val):
                sqlite3_bind_double(stmt, col, val)
            case .null:
                sqlite3_bind_null(stmt, col)
            }
        }
    }

    /// 执行无参数的多条建表或 DDL 语句。
    public func execute(_ sql: String) throws {
        guard let db else { throw SQLiteError.stepFailed(sql: sql, message: "数据库已关闭") }
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? lastErrorMessage()
            if let errMsg { sqlite3_free(errMsg) }
            throw SQLiteError.stepFailed(sql: sql, message: msg)
        }
    }

    /// 执行参数化更新语句（INSERT / UPDATE / DELETE）。
    public func run(_ sql: String, params: [SQLiteValue] = []) throws {
        guard let db else { throw SQLiteError.prepareFailed(sql: sql, message: "数据库已关闭") }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw SQLiteError.prepareFailed(sql: sql, message: lastErrorMessage())
        }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, params: params)

        let rc = sqlite3_step(stmt)
        if rc != SQLITE_DONE && rc != SQLITE_ROW {
            throw SQLiteError.stepFailed(sql: sql, message: lastErrorMessage())
        }
    }

    /// 执行参数化查询并返回所有匹配行的映射结果。
    public func query<T>(_ sql: String, params: [SQLiteValue] = [], map: (SQLiteRow) -> T) throws -> [T] {
        guard let db else { throw SQLiteError.prepareFailed(sql: sql, message: "数据库已关闭") }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw SQLiteError.prepareFailed(sql: sql, message: lastErrorMessage())
        }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, params: params)

        var results: [T] = []
        let row = SQLiteRow(stmt: stmt)
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                results.append(map(row))
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw SQLiteError.stepFailed(sql: sql, message: lastErrorMessage())
            }
        }
        return results
    }

    /// 执行参数化查询并返回首行结果，无记录时返回 `nil`。
    public func queryOne<T>(_ sql: String, params: [SQLiteValue] = [], map: (SQLiteRow) -> T) throws -> T? {
        try query(sql, params: params, map: map).first
    }

    /// 在显式事务中执行操作，出错时自动回滚。
    public func transaction(_ block: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE TRANSACTION;")
        do {
            try block()
            try execute("COMMIT;")
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }
}
