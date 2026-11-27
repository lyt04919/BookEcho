import Foundation

/// Apple CoreData 时间戳基准偏移量（2001-01-01T00:00:00Z 对应的 Unix 秒数）
public let coreDataOffsetSeconds: Double = 978_307_200

/// 将 Apple CoreData 秒级时间戳转换为标准 Unix 毫秒时间戳。
/// - Parameter coreDataSeconds: CoreData 时间戳（秒）
/// - Returns: Unix 毫秒时间戳；输入为 `nil` 时返回 `nil`
public func coreDataToUnixMs(_ coreDataSeconds: Double?) -> Int64? {
    guard let coreDataSeconds else { return nil }
    return Int64(((coreDataSeconds + coreDataOffsetSeconds) * 1000.0).rounded())
}

/// 将 Apple Books 数据库中的高亮样式编号与下划线标志映射为语义色键名。
/// - Parameters:
///   - style: `ZANNOTATIONSTYLE` 样式编号
///   - isUnderline: `ZANNOTATIONISUNDERLINE` 下划线标志（`1` 表示下划线）
/// - Returns: 对应的 `HighlightColor`
public func mapStyleToColorKey(style: Int, isUnderline: Int) -> HighlightColor {
    if isUnderline == 1 { return .underline }
    switch style {
    case 1: return .green
    case 2: return .blue
    case 3: return .yellow
    case 4: return .pink
    case 5: return .purple
    default: return .yellow
    }
}

/// 智能识别用户选择的 Apple Books 数据目录结构。
/// 支持 `Documents` / `com.apple.iBooksX` / `Data` / `BKLibrary` / `AEAnnotation` / 平铺备份目录。
/// - Parameter selectedDir: 用户选择的根目录路径
/// - Returns: 解析出的 `(bkDir, aeDir)` 路径元组
public func resolveAppleBooksDirs(_ selectedDir: String) -> (bkDir: String, aeDir: String) {
    let fm = FileManager.default
    let baseURL = URL(fileURLWithPath: selectedDir)

    func hasSqlite(in dir: URL, prefix: String) -> Bool {
        guard let items = try? fm.contentsOfDirectory(atPath: dir.path) else { return false }
        return items.contains { $0.hasPrefix(prefix) && $0.hasSuffix(".sqlite") }
    }

    let candidates = [
        baseURL,
        baseURL.appendingPathComponent("Documents"),
        baseURL.appendingPathComponent("Data/Documents")
    ]

    for candidate in candidates {
        let subBk = candidate.appendingPathComponent("BKLibrary")
        let subAe = candidate.appendingPathComponent("AEAnnotation")
        if hasSqlite(in: subBk, prefix: "BKLibrary") || hasSqlite(in: subAe, prefix: "AEAnnotation") {
            return (subBk.path, subAe.path)
        }
    }

    let baseName = baseURL.lastPathComponent
    if baseName == "BKLibrary" || hasSqlite(in: baseURL, prefix: "BKLibrary") {
        if hasSqlite(in: baseURL, prefix: "AEAnnotation") {
            return (baseURL.path, baseURL.path)
        }
        return (baseURL.path, baseURL.deletingLastPathComponent().appendingPathComponent("AEAnnotation").path)
    }

    if baseName == "AEAnnotation" || hasSqlite(in: baseURL, prefix: "AEAnnotation") {
        return (baseURL.deletingLastPathComponent().appendingPathComponent("BKLibrary").path, baseURL.path)
    }

    return (
        baseURL.appendingPathComponent("BKLibrary").path,
        baseURL.appendingPathComponent("AEAnnotation").path
    )
}

/// Apple Books 原生 SQLite 数据库只读快照同步器。
/// 通过复制源库及其 WAL/SHM 文件到本地缓存目录，避免直接锁定 Apple Books 正在使用的数据库。
public final class SnapshotSyncer {
    private let cacheDir: String
    private let bkDir: String
    private let aeDir: String
    private var snapshotSignatures: [String: String] = [:]
    private let lock = NSLock()

    /// 初始化快照同步器。
    /// - Parameters:
    ///   - cacheDir: 本地快照缓存目录
    ///   - customBkDir: 可选自定义 `BKLibrary` 目录
    ///   - customAeDir: 可选自定义 `AEAnnotation` 目录
    public init(cacheDir: String, customBkDir: String? = nil, customAeDir: String? = nil) {
        self.cacheDir = cacheDir
        try? FileManager.default.createDirectory(atPath: cacheDir, withIntermediateDirectories: true)

        let defaultBase = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.apple.iBooksX/Data/Documents")
        self.bkDir = customBkDir ?? defaultBase.appendingPathComponent("BKLibrary").path
        self.aeDir = customAeDir ?? defaultBase.appendingPathComponent("AEAnnotation").path
    }

    private static func isPermissionError(_ error: Error) -> Bool {
        let nsErr = error as NSError
        if nsErr.domain == NSCocoaErrorDomain && nsErr.code == NSFileReadNoPermissionError {
            return true
        }
        if nsErr.domain == NSPOSIXErrorDomain && (nsErr.code == EPERM || nsErr.code == EACCES) {
            return true
        }
        if let underlying = nsErr.userInfo[NSUnderlyingErrorKey] as? NSError {
            return isPermissionError(underlying)
        }
        return false
    }

    private func findDatabaseFile(in dir: String, prefix: String) throws -> String? {
        let fm = FileManager.default
        do {
            let files = try fm.contentsOfDirectory(atPath: dir)
            guard let match = files.first(where: { $0.hasPrefix(prefix) && $0.hasSuffix(".sqlite") }) else {
                return nil
            }
            return URL(fileURLWithPath: dir).appendingPathComponent(match).path
        } catch {
            if Self.isPermissionError(error) {
                throw SyncPermissionError.fullDiskAccessRequired(path: dir)
            }
            let nsErr = error as NSError
            if nsErr.domain == NSCocoaErrorDomain &&
                (nsErr.code == NSFileReadNoSuchFileError || nsErr.code == NSFileNoSuchFileError) {
                return nil
            }
            if nsErr.domain == NSPOSIXErrorDomain && (nsErr.code == ENOENT || nsErr.code == ENOTDIR) {
                return nil
            }
            throw error
        }
    }

    private func sourceSignature(for sourceDbPath: String) -> String {
        let fm = FileManager.default
        func fileSig(_ path: String) -> String? {
            guard let attrs = try? fm.attributesOfItem(atPath: path),
                  let modDate = attrs[.modificationDate] as? Date,
                  let size = attrs[.size] as? NSNumber else {
                return nil
            }
            return "\(modDate.timeIntervalSince1970):\(size.int64Value)"
        }

        guard let mainSig = fileSig(sourceDbPath) else { return "" }
        let walSig = fileSig("\(sourceDbPath)-wal") ?? "none"
        let shmSig = fileSig("\(sourceDbPath)-shm") ?? "none"
        return "\(mainSig)|wal:\(walSig)|shm:\(shmSig)"
    }

    private func createSnapshot(sourceDbPath: String, targetName: String) throws -> String {
        let fm = FileManager.default
        let targetPath = URL(fileURLWithPath: cacheDir).appendingPathComponent(targetName).path
        let sig = sourceSignature(for: sourceDbPath)

        lock.lock()
        let cachedSig = snapshotSignatures[targetName]
        lock.unlock()

        if !sig.isEmpty, cachedSig == sig, fm.fileExists(atPath: targetPath) {
            return targetPath
        }

        do {
            if fm.fileExists(atPath: targetPath) {
                try fm.removeItem(atPath: targetPath)
            }
            try fm.copyItem(atPath: sourceDbPath, toPath: targetPath)

            for suffix in ["-wal", "-shm"] {
                let srcAux = "\(sourceDbPath)\(suffix)"
                let dstAux = "\(targetPath)\(suffix)"
                if fm.fileExists(atPath: dstAux) {
                    try fm.removeItem(atPath: dstAux)
                }
                if fm.fileExists(atPath: srcAux) {
                    try fm.copyItem(atPath: srcAux, toPath: dstAux)
                }
            }
        } catch {
            if Self.isPermissionError(error) {
                throw SyncPermissionError.fullDiskAccessRequired(path: sourceDbPath)
            }
            throw error
        }

        if !sig.isEmpty {
            lock.lock()
            snapshotSignatures[targetName] = sig
            lock.unlock()
        }
        return targetPath
    }

    /// 从 Apple Books `BKLibrary` 与 `AEAnnotation` 快照中提取所有有效图书及其高亮数量。
    /// - Returns: 按最近打开时间倒序排列的 `BookItem` 数组
    /// - Throws: 无权限读取受保护目录时抛出 `SyncPermissionError.fullDiskAccessRequired`
    public func extractBooks() throws -> [BookItem] {
        guard let sourceBk = try findDatabaseFile(in: bkDir, prefix: "BKLibrary") else {
            return []
        }

        var highlightCounts: [String: Int] = [:]
        if let sourceAe = try findDatabaseFile(in: aeDir, prefix: "AEAnnotation") {
            let snapAe = try createSnapshot(sourceDbPath: sourceAe, targetName: "snapshot_AEAnnotation_count.sqlite")
            let aeConn = try SQLiteConnection(path: snapAe, readonly: true)
            defer { aeConn.close() }
            let rows = try aeConn.query("""
                SELECT ZANNOTATIONASSETID as assetId, count(*) as cnt
                FROM ZAEANNOTATION
                WHERE ZANNOTATIONDELETED = 0
                  AND ((ZANNOTATIONSELECTEDTEXT IS NOT NULL AND TRIM(ZANNOTATIONSELECTEDTEXT) != '')
                       OR (ZANNOTATIONNOTE IS NOT NULL AND TRIM(ZANNOTATIONNOTE) != ''))
                GROUP BY ZANNOTATIONASSETID
            """) { row in
                (row.string(0), row.int(1) ?? 0)
            }
            for (assetId, cnt) in rows {
                if let assetId { highlightCounts[assetId] = cnt }
            }
        }

        let snapBk = try createSnapshot(sourceDbPath: sourceBk, targetName: "snapshot_BKLibrary.sqlite")
        let bkConn = try SQLiteConnection(path: snapBk, readonly: true)
        defer { bkConn.close() }

        return try bkConn.query("""
            SELECT
              ZASSETID AS assetId,
              ZTITLE AS title,
              ZAUTHOR AS author,
              ZGENRE AS genre,
              ZPATH AS epubPath,
              ZREADINGPROGRESS AS readingProgress,
              ZLASTOPENDATE AS lastOpenDate,
              ZCOVERURL AS coverUrl
            FROM ZBKLIBRARYASSET
            WHERE ZTITLE IS NOT NULL AND ZASSETID IS NOT NULL
            ORDER BY ZLASTOPENDATE DESC
        """) { row in
            let assetId = row.string(0) ?? ""
            let title = row.string(1) ?? "未知书籍"
            return BookItem(
                assetId: assetId,
                title: title,
                author: row.string(2),
                genre: row.string(3),
                epubPath: row.string(4),
                readingProgress: row.double(5) ?? 0,
                lastOpenDateMs: coreDataToUnixMs(row.double(6)),
                coverUrl: row.string(7),
                highlightsCount: highlightCounts[assetId] ?? 0
            )
        }
    }

    /// 从 Apple Books `AEAnnotation` 快照中提取未删除的有效高亮与批注记录。
    /// - Parameter assetId: 可选，仅筛选指定书籍的 `ZANNOTATIONASSETID`
    /// - Returns: 原始 `AnnotationItem` 数组
    /// - Throws: 无权限读取受保护目录时抛出 `SyncPermissionError.fullDiskAccessRequired`
    public func extractAnnotations(assetId: String? = nil) throws -> [AnnotationItem] {
        guard let sourceAe = try findDatabaseFile(in: aeDir, prefix: "AEAnnotation") else {
            return []
        }

        let snapAe = try createSnapshot(sourceDbPath: sourceAe, targetName: "snapshot_AEAnnotation.sqlite")
        let conn = try SQLiteConnection(path: snapAe, readonly: true)
        defer { conn.close() }

        var sql = """
            SELECT
              ZANNOTATIONUUID AS uuid,
              ZANNOTATIONASSETID AS assetId,
              ZANNOTATIONSELECTEDTEXT AS selectedText,
              ZANNOTATIONNOTE AS note,
              ZANNOTATIONREPRESENTATIVETEXT AS representativeText,
              ZANNOTATIONSTYLE AS style,
              ZANNOTATIONISUNDERLINE AS isUnderline,
              ZANNOTATIONLOCATION AS locationCfi,
              ZANNOTATIONCREATIONDATE AS creationDate,
              ZANNOTATIONMODIFICATIONDATE AS modificationDate,
              ZFUTUREPROOFING5 AS chapterTitleHint
            FROM ZAEANNOTATION
            WHERE ZANNOTATIONDELETED = 0
              AND ((ZANNOTATIONSELECTEDTEXT IS NOT NULL AND TRIM(ZANNOTATIONSELECTEDTEXT) != '')
                   OR (ZANNOTATIONNOTE IS NOT NULL AND TRIM(ZANNOTATIONNOTE) != ''))
        """
        var params: [SQLiteValue] = []
        if let assetId {
            sql += " AND ZANNOTATIONASSETID = ?"
            params.append(.text(assetId))
        }
        sql += " ORDER BY ZANNOTATIONLOCATION ASC, ZANNOTATIONCREATIONDATE ASC"

        let fallbackNow = Int64(Date().timeIntervalSince1970 * 1000)
        return try conn.query(sql, params: params) { row in
            let style = row.int(5) ?? 0
            let isUnderline = row.int(6) ?? 0
            let chapter = row.string(10)
            return AnnotationItem(
                uuid: row.string(0) ?? UUID().uuidString,
                assetId: row.string(1) ?? "",
                selectedText: row.string(2) ?? "",
                note: row.string(3),
                representativeText: row.string(4),
                colorKey: mapStyleToColorKey(style: style, isUnderline: isUnderline),
                locationCfi: row.string(7),
                chapterTitle: (chapter?.isEmpty == false) ? chapter! : "默认章节",
                creationDateMs: coreDataToUnixMs(row.double(8)) ?? fallbackNow,
                modificationDateMs: coreDataToUnixMs(row.double(9)) ?? fallbackNow,
                sortIndex: 0
            )
        }
    }
}
