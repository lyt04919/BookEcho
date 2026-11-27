import Foundation

/// 解析后的 Apple Books `readingGoals` JSON 结构
public struct ParsedBooksMessagesGoals: Sendable {
    public let todayReadingSec: Int
    public let dailyGoalSec: Int
    public let currentStreakDays: Int
    public let allTimeRecordStreakDays: Int
    public let currentYearBooksFinished: Int
    public let yearlyBooksFinishedGoal: Int
    public let snapshotDateKey: String?
    public let recentHistory: [DailyReadingStat]
}

private struct ProtoItem {
    let f: Int
    let w: Int
    let v: UInt64?
    let buf: Data?
}

private func readVarint(_ data: Data, pos: Int) -> (val: UInt64, next: Int)? {
    var res: UInt64 = 0
    var shift: UInt64 = 0
    var cursor = pos
    while cursor < data.count {
        let byte = data[cursor]
        cursor += 1
        res |= UInt64(byte & 0x7f) << shift
        if (byte & 0x80) == 0 {
            return (res, cursor)
        }
        shift += 7
        if shift > 63 { return nil }
    }
    return nil
}

private func parseProtoFields(_ data: Data) -> [ProtoItem]? {
    var pos = 0
    var items: [ProtoItem] = []
    while pos < data.count {
        guard let tag = readVarint(data, pos: pos) else { return nil }
        pos = tag.next
        let field = Int(tag.val >> 3)
        let wire = Int(tag.val & 7)
        if field == 0 || field > 1000 { return nil }

        switch wire {
        case 0:
            guard let v = readVarint(data, pos: pos) else { return nil }
            pos = v.next
            items.append(ProtoItem(f: field, w: 0, v: v.val, buf: nil))
        case 1:
            guard pos + 8 <= data.count else { return nil }
            pos += 8
            items.append(ProtoItem(f: field, w: 1, v: nil, buf: nil))
        case 2:
            guard let len = readVarint(data, pos: pos) else { return nil }
            pos = len.next
            guard len.val <= UInt64(data.count - pos) else { return nil }
            let n = Int(len.val)
            let sub = data.subdata(in: pos..<(pos + n))
            items.append(ProtoItem(f: field, w: 2, v: nil, buf: sub))
            pos += n
        case 5:
            guard pos + 4 <= data.count else { return nil }
            pos += 4
            items.append(ProtoItem(f: field, w: 5, v: nil, buf: nil))
        default:
            return nil
        }
    }
    return items
}

private func extractEntityProps(_ bodyBuf: Data) -> [String: Data] {
    var props: [String: Data] = [:]
    for bf in parseProtoFields(bodyBuf) ?? [] where bf.f == 4 && bf.w == 2 {
        guard let buf = bf.buf else { continue }
        for kv in parseProtoFields(buf) ?? [] {
            guard let kvBuf = kv.buf else { continue }
            let kvParts = parseProtoFields(kvBuf) ?? []
            if let keyBuf = kvParts.first(where: { $0.f == 1 && $0.buf != nil })?.buf,
               let key = String(data: keyBuf, encoding: .utf8),
               let val = kvParts.first(where: { $0.f == 2 && $0.buf != nil })?.buf {
                props[key] = val
            }
        }
    }
    return props
}

private func parseCrdtIntObjectDict(_ dictBuf: Data) -> [(kNum: Int, targetUuid: Data)] {
    guard let parts = parseProtoFields(dictBuf),
          let f3 = parts.first(where: { $0.f == 3 && $0.buf != nil })?.buf else {
        return []
    }
    var entries: [(kNum: Int, targetUuid: Data)] = []
    for p in parseProtoFields(f3) ?? [] where p.f == 3 {
        guard let pBuf = p.buf else { continue }
        let ep = parseProtoFields(pBuf) ?? []
        guard let keyBuf = ep.first(where: { $0.f == 1 && $0.buf != nil })?.buf,
              let valBuf = ep.first(where: { $0.f == 2 && $0.buf != nil })?.buf else {
            continue
        }
        guard let kNum64 = parseProtoFields(keyBuf)?.first(where: { $0.f == 1 && $0.w == 0 })?.v,
              kNum64 <= UInt64(Int.max) else {
            continue
        }
        let v1 = parseProtoFields(valBuf)?.first(where: { $0.f == 1 && $0.buf != nil })?.buf
        let v3 = v1.flatMap { parseProtoFields($0)?.first(where: { $0.f == 3 && $0.buf != nil })?.buf }
        let refHex = v3.flatMap { parseProtoFields($0)?.first(where: { $0.f == 6 && $0.buf != nil })?.buf }
        if let targetUuid = refHex.flatMap({ parseProtoFields($0)?.first(where: { $0.f == 1 && $0.buf != nil })?.buf }) {
            entries.append((Int(kNum64), targetUuid))
        }
    }
    return entries
}

/// 解码 Apple Books `CRDTModelSync-ReadingHistoryModel` 中的 `ZPROTODATA` 二进制（`crdt\x04\x00\x00\x00` + Protobuf）。
/// - Parameter raw: 原始二进制数据
/// - Returns: 按日期升序排列的每日阅读统计数组
public func decodeCrdtReadingHistory(_ raw: Data) -> [DailyReadingStat] {
    guard raw.count >= 12 else { return [] }
    let magic = String(data: raw.subdata(in: 0..<4), encoding: .ascii)
    let payload = magic == "crdt" ? raw.subdata(in: 8..<raw.count) : raw
    guard let top = parseProtoFields(payload), !top.isEmpty else { return [] }

    var objects: [Data: Data] = [:]
    var rootBuf: Data?

    for item in top {
        if item.f == 1 && item.w == 2, let buf = item.buf, rootBuf == nil {
            rootBuf = buf
        } else if item.f == 2 && item.w == 2, let buf = item.buf {
            let fields = parseProtoFields(buf) ?? []
            if let uuid = fields.first(where: { $0.f == 1 && $0.buf != nil })?.buf,
               let body = fields.first(where: { $0.f == 3 && $0.buf != nil })?.buf {
                objects[uuid] = body
            }
        }
    }

    guard let rootBuf else { return [] }
    let rootProps = extractEntityProps(rootBuf)
    guard let monthsBuf = rootProps["months"] else { return [] }

    let months = parseCrdtIntObjectDict(monthsBuf)
    var results: [DailyReadingStat] = []

    for m in months {
        let year = m.kNum / 100
        let monthNum = m.kNum % 100
        guard year >= 2000, (1...12).contains(monthNum),
              let mBody = objects[m.targetUuid] else { continue }
        let mProps = extractEntityProps(mBody)
        guard let daysBuf = mProps["days"] else { continue }

        let yyyy = String(year)
        let mm = String(format: "%02d", monthNum)
        let days = parseCrdtIntObjectDict(daysBuf)

        for d in days {
            guard (1...31).contains(d.kNum),
                  let dBody = objects[d.targetUuid] else { continue }
            let dProps = extractEntityProps(dBody)

            var readingTimeSec = 0
            if let rtBuf = dProps["readingTime"],
               let f7 = parseProtoFields(rtBuf)?.first(where: { $0.f == 7 && $0.buf != nil })?.buf,
               let entries = parseProtoFields(f7)?.first(where: { $0.f == 2 && $0.buf != nil })?.buf {
                for e in parseProtoFields(entries) ?? [] where e.f == 1 {
                    guard let eBuf = e.buf,
                          let valBuf = parseProtoFields(eBuf)?.first(where: { $0.f == 2 && $0.buf != nil })?.buf,
                          valBuf.count >= 2, valBuf[0] == 0,
                          let v = readVarint(valBuf, pos: 1) else {
                        continue
                    }
                    readingTimeSec += Int(min(v.val, UInt64(Int.max - readingTimeSec)))
                }
            }

            var readingGoalSec = 0
            if let rgBuf = dProps["readingGoal"],
               let f1 = parseProtoFields(rgBuf)?.first(where: { $0.f == 1 && $0.buf != nil })?.buf,
               let f3 = parseProtoFields(f1)?.first(where: { $0.f == 3 && $0.buf != nil })?.buf,
               let v = parseProtoFields(f3)?.first(where: { $0.f == 1 && $0.w == 0 })?.v {
                readingGoalSec = Int(min(v, UInt64(Int.max)))
            }

            if readingTimeSec > 0 || readingGoalSec > 0 {
                let dd = String(format: "%02d", d.kNum)
                results.append(DailyReadingStat(
                    date: "\(yyyy)-\(mm)-\(dd)",
                    readingTimeSec: readingTimeSec,
                    readingGoalSec: readingGoalSec,
                    goalMet: readingGoalSec > 0 && readingTimeSec >= readingGoalSec
                ))
            }
        }
    }

    return results.sorted { $0.date < $1.date }
}

private func formatYYYYMMDD(_ raw: String) -> String? {
    if raw.count == 8, raw.allSatisfy(\.isNumber) {
        let y = raw.prefix(4)
        let m = raw.dropFirst(4).prefix(2)
        let d = raw.dropFirst(6).prefix(2)
        return "\(y)-\(m)-\(d)"
    }
    if raw.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil {
        return raw
    }
    return nil
}

private func localTodayKey(_ now: Date = Date()) -> String {
    let cal = Calendar.current
    let comps = cal.dateComponents([.year, .month, .day], from: now)
    return String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
}

/// 解析 Apple Books `BooksMessages.sqlite` 中的 `readingGoals` JSON 负载。
public func parseBooksMessagesGoals(_ jsonText: String, now: Date = Date()) -> ParsedBooksMessagesGoals? {
    guard !jsonText.isEmpty,
          let data = jsonText.data(using: .utf8),
          let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
        return nil
    }

    func intVal(_ key: String, in obj: [String: Any]) -> Int {
        if let n = obj[key] as? NSNumber { return n.intValue }
        return 0
    }

    let dailyGoalSec = intVal("readingGoal", in: dict)
    let rawTodaySec = intVal("timeReadToday", in: dict)
    let currentStreakDays = intVal("currentStreakLength", in: dict)
    let allTimeRecordStreakDays = intVal("allTimeRecordStreak", in: dict)
    let currentYearBooksFinished = intVal("currentYearBooksFinished", in: dict)
    let yearlyBooksFinishedGoal = intVal("yearlyBooksFinishedGoal", in: dict)

    var snapshotDateKey: String?
    if let dateStr = dict["date"] as? String {
        let iso1 = ISO8601DateFormatter()
        iso1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()
        if let parsed = iso1.date(from: dateStr) ?? iso2.date(from: dateStr) {
            snapshotDateKey = localTodayKey(parsed)
        }
    }

    var recentHistory: [DailyReadingStat] = []
    if let hist = dict["readingHistory"] as? [[String: Any]] {
        for item in hist {
            guard let rawDate = item["date"] as? String,
                  let dateKey = formatYYYYMMDD(rawDate) else { continue }
            let sec = intVal("timeRead", in: item)
            let goal = (item["readingGoal"] as? NSNumber)?.intValue ?? dailyGoalSec
            let isStreak = (item["isStreakDay"] as? Bool) ?? false
            let goalMet = isStreak || (goal > 0 && sec >= goal)
            recentHistory.append(DailyReadingStat(
                date: dateKey,
                readingTimeSec: sec,
                readingGoalSec: goal,
                goalMet: goalMet
            ))
        }
    }

    let todayKey = localTodayKey(now)
    let todayReadingSec = recentHistory.first(where: { $0.date == todayKey })?.readingTimeSec
        ?? (snapshotDateKey == todayKey ? rawTodaySec : 0)

    return ParsedBooksMessagesGoals(
        todayReadingSec: todayReadingSec,
        dailyGoalSec: dailyGoalSec,
        currentStreakDays: currentStreakDays,
        allTimeRecordStreakDays: allTimeRecordStreakDays,
        currentYearBooksFinished: currentYearBooksFinished,
        yearlyBooksFinishedGoal: yearlyBooksFinishedGoal,
        snapshotDateKey: snapshotDateKey,
        recentHistory: recentHistory
    )
}

/// Apple Books 阅读统计与连续阅读天数同步器。
/// 融合 `CRDTModelSync-ReadingHistoryModel` 全量历史记录与 `BooksMessages.sqlite` 实时阅读目标。
public final class ReadingStatsSyncer {
    private let cacheDir: String
    private let groupContainerDir: String
    private var snapshotSignatures: [String: String] = [:]
    private let lock = NSLock()

    public init(cacheDir: String, groupContainerDir: String? = nil) {
        self.cacheDir = cacheDir
        try? FileManager.default.createDirectory(atPath: cacheDir, withIntermediateDirectories: true)
        self.groupContainerDir = groupContainerDir
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Group Containers/group.com.apple.iBooks").path
    }

    private func sourceSignature(for sourceDbPath: String) -> String {
        let fm = FileManager.default
        func sig(_ path: String) -> String? {
            guard let attrs = try? fm.attributesOfItem(atPath: path),
                  let mod = attrs[.modificationDate] as? Date,
                  let size = attrs[.size] as? NSNumber else { return nil }
            return "\(mod.timeIntervalSince1970):\(size.int64Value)"
        }
        guard let main = sig(sourceDbPath) else { return "" }
        return "\(main)|wal:\(sig("\(sourceDbPath)-wal") ?? "none")|shm:\(sig("\(sourceDbPath)-shm") ?? "none")"
    }

    private func createSnapshot(sourceDbPath: String, targetName: String) throws -> String {
        let fm = FileManager.default
        let targetPath = URL(fileURLWithPath: cacheDir).appendingPathComponent(targetName).path
        let sig = sourceSignature(for: sourceDbPath)

        lock.lock()
        let cached = snapshotSignatures[targetName]
        lock.unlock()
        if !sig.isEmpty, cached == sig, fm.fileExists(atPath: targetPath) {
            return targetPath
        }

        if fm.fileExists(atPath: targetPath) { try fm.removeItem(atPath: targetPath) }
        try fm.copyItem(atPath: sourceDbPath, toPath: targetPath)
        for suffix in ["-wal", "-shm"] {
            let srcAux = "\(sourceDbPath)\(suffix)"
            let dstAux = "\(targetPath)\(suffix)"
            if fm.fileExists(atPath: dstAux) { try fm.removeItem(atPath: dstAux) }
            if fm.fileExists(atPath: srcAux) { try fm.copyItem(atPath: srcAux, toPath: dstAux) }
        }

        if !sig.isEmpty {
            lock.lock()
            snapshotSignatures[targetName] = sig
            lock.unlock()
        }
        return targetPath
    }

    private func findCrdtReadingHistoryDb() -> String? {
        let dir = URL(fileURLWithPath: groupContainerDir)
            .appendingPathComponent("Documents/BCCloudData-BookDataStoreService/CRDTModelSync-ReadingHistoryModel")
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return nil }
        let candidates = files.filter { !$0.hasSuffix("-wal") && !$0.hasSuffix("-shm") && !$0.hasPrefix(".") }
        guard !candidates.isEmpty else { return nil }
        let exact = candidates.first(where: { $0 == "CRDTModelSync-ReadingHistoryModel" }) ?? candidates[0]
        return dir.appendingPathComponent(exact).path
    }

    /// 提取并聚合 Apple Books 的每日阅读时长、连续阅读天数及年度阅读目标进度。
    public func extractReadingStats(now: Date = Date()) -> AppleBooksReadingStats {
        var historyByDate: [String: DailyReadingStat] = [:]

        // 1. 解析全量历史 CRDT 数据库
        if let crdtPath = findCrdtReadingHistoryDb(),
           let snap = try? createSnapshot(sourceDbPath: crdtPath, targetName: "snapshot_CRDTReadingHistory.sqlite"),
           let conn = try? SQLiteConnection(path: snap, readonly: true) {
            defer { conn.close() }
            if let blob = try? conn.queryOne("SELECT ZPROTODATA FROM ZCRDTMODELSYNCENTITY LIMIT 1", map: { $0.data(0) }),
               let protoData = blob {
                for d in decodeCrdtReadingHistory(protoData) {
                    historyByDate[d.date] = d
                }
            }
        }

        // 2. 解析实时明文 BooksMessages.sqlite (readingGoals)
        var goals: ParsedBooksMessagesGoals?
        let msgPath = URL(fileURLWithPath: groupContainerDir)
            .appendingPathComponent("EngagementCollector/BooksMessages.sqlite").path
        if FileManager.default.fileExists(atPath: msgPath),
           let snap = try? createSnapshot(sourceDbPath: msgPath, targetName: "snapshot_BooksMessages.sqlite"),
           let conn = try? SQLiteConnection(path: snap, readonly: true) {
            defer { conn.close() }
            if let blob = try? conn.queryOne(
                "SELECT ZDATA FROM ZCDPROPERTY WHERE ZKEY = 'readingGoals' LIMIT 1",
                map: { $0.data(0) }
            ),
               let jsonData = blob,
               let jsonText = String(data: jsonData, encoding: .utf8) {
                goals = parseBooksMessagesGoals(jsonText, now: now)
            }
        }

        if let goals {
            for d in goals.recentHistory {
                if let prev = historyByDate[d.date] {
                    if d.readingTimeSec >= prev.readingTimeSec {
                        historyByDate[d.date] = d
                    }
                } else {
                    historyByDate[d.date] = d
                }
            }
        }

        let dailyHistory = historyByDate.values
            .filter { $0.readingTimeSec > 0 }
            .sorted { $0.date < $1.date }

        if goals == nil && dailyHistory.isEmpty {
            return AppleBooksReadingStats(available: false)
        }

        let totalReadingSec = dailyHistory.reduce(0) { $0 + $1.readingTimeSec }
        let todayKey = localTodayKey(now)
        let todayReadingSec = historyByDate[todayKey]?.readingTimeSec ?? goals?.todayReadingSec ?? 0
        let latestGoalSec = (goals?.dailyGoalSec ?? 0) > 0
            ? (goals?.dailyGoalSec ?? 0)
            : (dailyHistory.last?.readingGoalSec ?? 0)

        return AppleBooksReadingStats(
            available: true,
            todayReadingSec: todayReadingSec,
            dailyGoalSec: latestGoalSec,
            currentStreakDays: goals?.currentStreakDays ?? 0,
            allTimeRecordStreakDays: goals?.allTimeRecordStreakDays ?? 0,
            currentYearBooksFinished: goals?.currentYearBooksFinished ?? 0,
            yearlyBooksFinishedGoal: goals?.yearlyBooksFinishedGoal ?? 0,
            totalReadingSec: totalReadingSec,
            dailyHistory: dailyHistory
        )
    }
}
