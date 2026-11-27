import Foundation

/// 用户扩展库中单条批注的附加元数据记录
public struct AnnotationMetaRecord: Sendable {
    public let annotationUuid: String
    public let customNote: String
    public let isStarred: Bool
    public let reviewStatus: ReviewStatus
    public let reviewCount: Int
    public let lastReviewedAtMs: Int64?
    public let resolvedChapter: String?
    public let sortIndex: Double
}

/// 本地用户扩展数据库封装类（兼容 Electron 版 `user_vault.sqlite` 表结构）。
/// 负责持久化批注延伸笔记、星标状态、标签体系、间隔复习状态、色彩语义及应用设置。
public final class UserVaultDb {
    private let conn: SQLiteConnection

    /// 打开或创建用户扩展数据库并初始化表结构与默认色彩语义。
    /// - Parameter dbPath: SQLite 数据库文件路径
    public init(dbPath: String) throws {
        let dir = URL(fileURLWithPath: dbPath).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.conn = try SQLiteConnection(path: dbPath, readonly: false)
        try initTables()
        try seedDefaultColorSemantics()
    }

    /// 关闭数据库连接。
    public func close() {
        conn.close()
    }

    private func initTables() throws {
        try conn.execute("""
            CREATE TABLE IF NOT EXISTS annotation_meta (
              annotation_uuid TEXT PRIMARY KEY,
              custom_note TEXT DEFAULT '',
              is_starred INTEGER DEFAULT 0,
              review_status TEXT DEFAULT 'active',
              review_count INTEGER DEFAULT 0,
              last_reviewed_at INTEGER DEFAULT NULL,
              resolved_chapter TEXT DEFAULT NULL,
              sort_index REAL DEFAULT 0,
              updated_at INTEGER NOT NULL
            );

            CREATE TABLE IF NOT EXISTS annotation_tags (
              annotation_uuid TEXT NOT NULL,
              tag_name TEXT NOT NULL,
              created_at INTEGER NOT NULL,
              PRIMARY KEY (annotation_uuid, tag_name)
            );

            CREATE TABLE IF NOT EXISTS tag_definitions (
              tag_name TEXT PRIMARY KEY,
              created_at INTEGER NOT NULL
            );

            CREATE TABLE IF NOT EXISTS color_semantics (
              color_key TEXT PRIMARY KEY,
              label TEXT NOT NULL,
              hex_color TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS app_settings (
              setting_key TEXT PRIMARY KEY,
              setting_value TEXT NOT NULL
            );
        """)
    }

    private func seedDefaultColorSemantics() throws {
        for color in HighlightColor.allCases {
            try conn.run("""
                INSERT OR IGNORE INTO color_semantics (color_key, label, hex_color)
                VALUES (?, ?, ?)
            """, params: [.text(color.rawValue), .text(color.defaultLabel), .text(color.defaultHexColor)])
        }
    }

    /// 获取全部高亮颜色的语义名称与十六进制色值配置。
    public func getColorSemantics() throws -> [ColorSemanticConfig] {
        let rows: [ColorSemanticConfig] = try conn.query("""
            SELECT color_key, label, hex_color FROM color_semantics
        """) { row in
            let keyStr = row.string(0) ?? "yellow"
            let colorKey = HighlightColor(rawValue: keyStr) ?? .yellow
            return ColorSemanticConfig(
                colorKey: colorKey,
                label: row.string(1) ?? colorKey.defaultLabel,
                hexColor: row.string(2) ?? colorKey.defaultHexColor
            )
        }
        let order = HighlightColor.allCases
        return rows.sorted {
            (order.firstIndex(of: $0.colorKey) ?? 99) < (order.firstIndex(of: $1.colorKey) ?? 99)
        }
    }

    /// 更新指定高亮颜色的语义标签与可选十六进制色值。
    public func updateColorSemantic(colorKey: HighlightColor, label: String, hexColor: String? = nil) throws {
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanLabel.isEmpty else { return }

        if let hex = hexColor?.trimmingCharacters(in: .whitespacesAndNewlines),
           hex.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil {
            try conn.run(
                "UPDATE color_semantics SET label = ?, hex_color = ? WHERE color_key = ?",
                params: [.text(cleanLabel), .text(hex), .text(colorKey.rawValue)]
            )
        } else {
            try conn.run(
                "UPDATE color_semantics SET label = ? WHERE color_key = ?",
                params: [.text(cleanLabel), .text(colorKey.rawValue)]
            )
        }
    }

    /// 查询单条批注的用户扩展元数据。
    public func getAnnotationMeta(uuid: String) throws -> AnnotationMetaRecord? {
        try conn.queryOne("""
            SELECT
              annotation_uuid, custom_note, is_starred, review_status,
              review_count, last_reviewed_at, resolved_chapter, sort_index
            FROM annotation_meta
            WHERE annotation_uuid = ?
        """, params: [.text(uuid)]) { row in
            AnnotationMetaRecord(
                annotationUuid: row.string(0) ?? uuid,
                customNote: row.string(1) ?? "",
                isStarred: (row.int(2) ?? 0) == 1,
                reviewStatus: ReviewStatus(rawValue: row.string(3) ?? "active") ?? .active,
                reviewCount: row.int(4) ?? 0,
                lastReviewedAtMs: row.int64(5),
                resolvedChapter: row.string(6),
                sortIndex: row.double(7) ?? 0
            )
        }
    }

    /// 批量加载全库批注元数据并按 UUID 索引，避免 N+1 查询瓶颈。
    public func getAllAnnotationMetas() throws -> [String: AnnotationMetaRecord] {
        let rows: [AnnotationMetaRecord] = try conn.query("""
            SELECT
              annotation_uuid, custom_note, is_starred, review_status,
              review_count, last_reviewed_at, resolved_chapter, sort_index
            FROM annotation_meta
        """) { row in
            AnnotationMetaRecord(
                annotationUuid: row.string(0) ?? "",
                customNote: row.string(1) ?? "",
                isStarred: (row.int(2) ?? 0) == 1,
                reviewStatus: ReviewStatus(rawValue: row.string(3) ?? "active") ?? .active,
                reviewCount: row.int(4) ?? 0,
                lastReviewedAtMs: row.int64(5),
                resolvedChapter: row.string(6),
                sortIndex: row.double(7) ?? 0
            )
        }
        var dict: [String: AnnotationMetaRecord] = [:]
        dict.reserveCapacity(rows.count)
        for item in rows where !item.annotationUuid.isEmpty {
            dict[item.annotationUuid] = item
        }
        return dict
    }

    /// 插入或局部更新指定批注的用户扩展元数据。
    public func updateAnnotationMeta(
        uuid: String,
        customNote: String? = nil,
        isStarred: Bool? = nil,
        reviewStatus: ReviewStatus? = nil,
        resolvedChapter: String? = nil,
        sortIndex: Double? = nil
    ) throws {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if let existing = try getAnnotationMeta(uuid: uuid) {
            let newNote = customNote ?? existing.customNote
            let newStarred: Int64 = (isStarred ?? existing.isStarred) ? 1 : 0
            let newStatus = (reviewStatus ?? existing.reviewStatus).rawValue
            let newChapter = resolvedChapter ?? existing.resolvedChapter
            let newSort = sortIndex ?? existing.sortIndex

            try conn.run("""
                UPDATE annotation_meta
                SET custom_note = ?, is_starred = ?, review_status = ?, resolved_chapter = ?, sort_index = ?, updated_at = ?
                WHERE annotation_uuid = ?
            """, params: [
                .text(newNote),
                .int(newStarred),
                .text(newStatus),
                .from(newChapter),
                .double(newSort),
                .int(now),
                .text(uuid)
            ])
        } else {
            try conn.run("""
                INSERT INTO annotation_meta (
                  annotation_uuid, custom_note, is_starred, review_status, review_count,
                  last_reviewed_at, resolved_chapter, sort_index, updated_at
                ) VALUES (?, ?, ?, ?, 0, NULL, ?, ?, ?)
            """, params: [
                .text(uuid),
                .text(customNote ?? ""),
                .int((isStarred ?? false) ? 1 : 0),
                .text((reviewStatus ?? .active).rawValue),
                .from(resolvedChapter),
                .double(sortIndex ?? 0),
                .int(now)
            ])
        }
    }

    private func cleanTag(_ tag: String) -> String {
        var result = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        while result.hasPrefix("#") {
            result.removeFirst()
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 为指定批注绑定标签（自动去除前导 `#` 并写入全局标签定义表）。
    public func addTag(uuid: String, tag: String) throws {
        let trimmed = cleanTag(tag)
        guard !trimmed.isEmpty else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        try conn.run(
            "INSERT OR IGNORE INTO tag_definitions (tag_name, created_at) VALUES (?, ?)",
            params: [.text(trimmed), .int(now)]
        )
        try conn.run(
            "INSERT OR IGNORE INTO annotation_tags (annotation_uuid, tag_name, created_at) VALUES (?, ?, ?)",
            params: [.text(uuid), .text(trimmed), .int(now)]
        )
    }

    /// 从指定批注移除标签关联。
    public func removeTag(uuid: String, tag: String) throws {
        let trimmed = cleanTag(tag)
        guard !trimmed.isEmpty else { return }
        try conn.run(
            "DELETE FROM annotation_tags WHERE annotation_uuid = ? AND tag_name = ?",
            params: [.text(uuid), .text(trimmed)]
        )
    }

    /// 在全局标签定义表中创建标签。
    public func createGlobalTag(_ tag: String) throws {
        let trimmed = cleanTag(tag)
        guard !trimmed.isEmpty else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        try conn.run(
            "INSERT OR IGNORE INTO tag_definitions (tag_name, created_at) VALUES (?, ?)",
            params: [.text(trimmed), .int(now)]
        )
    }

    /// 在事务内重命名全局标签并迁移批注关联。
    public func renameGlobalTag(oldTag: String, newTag: String) throws {
        let cleanOld = cleanTag(oldTag)
        let cleanNew = cleanTag(newTag)
        guard !cleanOld.isEmpty, !cleanNew.isEmpty, cleanOld != cleanNew else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        try conn.transaction {
            try conn.run(
                "INSERT OR IGNORE INTO tag_definitions (tag_name, created_at) VALUES (?, ?)",
                params: [.text(cleanNew), .int(now)]
            )
            try conn.run(
                "DELETE FROM tag_definitions WHERE tag_name = ?",
                params: [.text(cleanOld)]
            )
            try conn.run("""
                INSERT OR IGNORE INTO annotation_tags (annotation_uuid, tag_name, created_at)
                SELECT annotation_uuid, ?, created_at FROM annotation_tags WHERE tag_name = ?
            """, params: [.text(cleanNew), .text(cleanOld)])
            try conn.run(
                "DELETE FROM annotation_tags WHERE tag_name = ?",
                params: [.text(cleanOld)]
            )
        }
    }

    /// 在事务内删除全局标签定义及其所有关联。
    public func deleteGlobalTag(_ tag: String) throws {
        let clean = cleanTag(tag)
        guard !clean.isEmpty else { return }
        try conn.transaction {
            try conn.run("DELETE FROM tag_definitions WHERE tag_name = ?", params: [.text(clean)])
            try conn.run("DELETE FROM annotation_tags WHERE tag_name = ?", params: [.text(clean)])
        }
    }

    /// 批量查询全库批注标签关联并按 UUID 分组。
    public func getAllTagsGrouped() throws -> [String: [String]] {
        let rows: [(String, String)] = try conn.query("""
            SELECT annotation_uuid, tag_name
            FROM annotation_tags
            ORDER BY created_at ASC, rowid ASC
        """) { row in
            (row.string(0) ?? "", row.string(1) ?? "")
        }
        var map: [String: [String]] = [:]
        for (uuid, tag) in rows where !uuid.isEmpty && !tag.isEmpty {
            map[uuid, default: []].append(tag)
        }
        return map
    }

    /// 获取全库所有可用标签（去重并按字典序排列）。
    public func getAllTags() throws -> [String] {
        try conn.query("""
            SELECT tag_name AS tag FROM tag_definitions
            UNION
            SELECT DISTINCT tag_name AS tag FROM annotation_tags
            ORDER BY tag ASC
        """) { row in
            row.string(0) ?? ""
        }.filter { !$0.isEmpty }
    }

    /// 读取持久化应用设置项。
    public func getSetting(_ key: String) throws -> String? {
        try conn.queryOne(
            "SELECT setting_value FROM app_settings WHERE setting_key = ?",
            params: [.text(key)]
        ) { row in
            row.string(0) ?? ""
        }
    }

    /// 写入或更新持久化应用设置项。
    public func setSetting(_ key: String, value: String) throws {
        try conn.run("""
            INSERT INTO app_settings (setting_key, setting_value)
            VALUES (?, ?)
            ON CONFLICT(setting_key) DO UPDATE SET setting_value = ?
        """, params: [.text(key), .text(value), .text(value)])
    }
}
