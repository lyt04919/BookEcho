import Foundation

/// EPUB 内容与上下文解析引擎。
/// 支持压缩态 `.epub` 文件及 Apple Books 解压目录格式，提供封面提取、目录解析、CFI 章节定位、段落上下文抽取及目录穿越防护。
public final class EpubContextEngine: @unchecked Sendable {
    private struct SpineItem {
        let id: String
        let href: String
    }

    private struct OpfManifest {
        let opfDir: String
        let spine: [SpineItem]
        let tocHref: String?
    }

    // MARK: - 预编译正则常量（避免循环内重复编译）
    private static let containerFullPathRegex = try! NSRegularExpression(pattern: #"full-path\s*=\s*["']([^"']+)["']"#, options: [.caseInsensitive])
    private static let attrRegex = try! NSRegularExpression(pattern: #"([A-Za-z0-9_:\-]+)\s*=\s*["']([^"']*)["']"#)
    private static let entityRegex = try! NSRegularExpression(pattern: #"&(#x?[0-9a-fA-F]+|[a-zA-Z]+);"#)
    private static let htmlTagRegex = try! NSRegularExpression(pattern: #"<[^>]+>"#)
    private static let whitespaceRegex = try! NSRegularExpression(pattern: #"\s+"#)
    private static let headRegex = try! NSRegularExpression(pattern: #"<head\b[\s\S]*?</head>"#, options: [.caseInsensitive])
    private static let scriptStyleRegex = try! NSRegularExpression(pattern: #"<(?:script|style)\b[\s\S]*?</(?:script|style)>"#, options: [.caseInsensitive])
    private static let blockSplitRegex = try! NSRegularExpression(
        pattern: #"</?(?:p|li|blockquote|h[1-6]|div|section|article|tr|dt|dd|figcaption|caption)(?:\s[^>]*)?>|<br\s*/?>"#,
        options: [.caseInsensitive]
    )
    private static let cfiStepRegex = try! NSRegularExpression(pattern: #"epubcfi\(/6/(\d+)(?:\[([^\]]+)\])?"#)
    private static let cfiStepOnlyRegex = try! NSRegularExpression(pattern: #"epubcfi\(/6/(\d+)"#)
    private static let digitsRegex = try! NSRegularExpression(pattern: #"\d+"#)
    private static let anchorRegex = try! NSRegularExpression(pattern: #"<a\b([^>]*)>([\s\S]*?)</a>"#, options: [.caseInsensitive])
    private static let ncxNavLabelRegex = try! NSRegularExpression(pattern: #"<navLabel>\s*<text>([\s\S]*?)</text>"#, options: [.caseInsensitive])
    private static let ncxTextRegex = try! NSRegularExpression(pattern: #"<text[^>]*>([\s\S]*?)</text>"#, options: [.caseInsensitive])
    private static let ncxContentRegex = try! NSRegularExpression(pattern: #"<content\b([^>]*)/?>"#, options: [.caseInsensitive])
    private static let h12Regex = try! NSRegularExpression(pattern: #"<h[1-2][^>]*>([\s\S]*?)</h[1-2]>"#, options: [.caseInsensitive])
    private static let h13Regex = try! NSRegularExpression(pattern: #"<h[1-3][^>]*>([\s\S]*?)</h[1-3]>"#, options: [.caseInsensitive])
    private static let titleRegex = try! NSRegularExpression(pattern: #"<title[^>]*>([\s\S]*?)</title>"#, options: [.caseInsensitive])

    private var zipCache: [String: (zip: MiniZipReader, mtime: TimeInterval)] = [:]
    private var coverCache: [String: (data: Data?, mtime: TimeInterval)] = [:]
    private var tocCache: [String: (toc: [String], mtime: TimeInterval)] = [:]
    private let lock = NSLock()

    public init() {}

    private func fileMtime(_ path: String) -> TimeInterval? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let date = attrs[.modificationDate] as? Date else {
            return nil
        }
        return date.timeIntervalSince1970
    }

    private func isDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    private func getZip(epubPath: String) -> MiniZipReader? {
        guard let mtime = fileMtime(epubPath) else { return nil }
        lock.lock()
        if let cached = zipCache[epubPath], cached.mtime == mtime {
            lock.unlock()
            return cached.zip
        }
        lock.unlock()

        guard let reader = MiniZipReader(filePath: epubPath) else { return nil }
        lock.lock()
        if zipCache.count >= 15, let firstKey = zipCache.keys.first {
            zipCache.removeValue(forKey: firstKey)
        }
        zipCache[epubPath] = (reader, mtime)
        lock.unlock()
        return reader
    }

    /// 校验目标路径是否严格位于 `baseDir` 目录边界内，防止 `../` 路径穿越。
    private func isWithinBaseDir(_ targetURL: URL, baseURL: URL) -> Bool {
        let basePath = baseURL.standardizedFileURL.path
        let targetPath = targetURL.standardizedFileURL.path
        return targetPath == basePath || targetPath.hasPrefix(basePath + "/")
    }

    private func readEpubData(epubPath: String, relativePath: String) -> Data? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: epubPath) else { return nil }

        let normalizedRel = relativePath
            .replacingOccurrences(of: "\\", with: "/")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        if isDirectory(epubPath) {
            let baseURL = URL(fileURLWithPath: epubPath).standardizedFileURL
            let candidate = baseURL.appendingPathComponent(normalizedRel)
            if isWithinBaseDir(candidate, baseURL: baseURL),
               let data = try? Data(contentsOf: candidate) {
                return data
            }
            if let decoded = normalizedRel.removingPercentEncoding {
                let decodedCandidate = baseURL.appendingPathComponent(decoded)
                if isWithinBaseDir(decodedCandidate, baseURL: baseURL),
                   let data = try? Data(contentsOf: decodedCandidate) {
                    return data
                }
            }
            return nil
        }

        return getZip(epubPath: epubPath)?.readEntryData(named: normalizedRel)
    }

    private func readEpubText(epubPath: String, relativePath: String) -> String? {
        guard let data = readEpubData(epubPath: epubPath, relativePath: relativePath) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private func getOpfPath(epubPath: String) -> String? {
        guard let containerXml = readEpubText(epubPath: epubPath, relativePath: "META-INF/container.xml") else {
            return nil
        }
        return firstCapture(in: containerXml, regex: Self.containerFullPathRegex)
    }

    private func parseAttributes(in tagContent: String) -> [String: String] {
        var attrs: [String: String] = [:]
        let ns = tagContent as NSString
        for match in Self.attrRegex.matches(in: tagContent, range: NSRange(location: 0, length: ns.length)) {
            let key = ns.substring(with: match.range(at: 1))
            let val = ns.substring(with: match.range(at: 2))
            attrs[key] = val
        }
        return attrs
    }

    private func allTagAttributes(in xml: String, tagName: String) -> [[String: String]] {
        let pattern = "<\(tagName)\\b([^>]*)/?>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let ns = xml as NSString
        return regex.matches(in: xml, range: NSRange(location: 0, length: ns.length)).map {
            parseAttributes(in: ns.substring(with: $0.range(at: 1)))
        }
    }

    private func parseSpineAndManifest(epubPath: String, opfPath: String) -> OpfManifest {
        let normOpf = opfPath.replacingOccurrences(of: "\\", with: "/")
        let opfDir = (normOpf as NSString).deletingLastPathComponent
        guard let opfContent = readEpubText(epubPath: epubPath, relativePath: normOpf) else {
            return OpfManifest(opfDir: opfDir, spine: [], tocHref: nil)
        }

        var manifestMap: [String: String] = [:]
        var tocHref: String?

        for attrs in allTagAttributes(in: opfContent, tagName: "item") {
            let id = attrs["id"]
            let href = attrs["href"]
            if let id, let href {
                manifestMap[id] = href
            }
            if attrs["properties"] == "nav" ||
                id == "toc" ||
                id == "ncx" ||
                attrs["media-type"] == "application/x-dtbncx+xml" {
                tocHref = href
            }
        }

        if let spineAttrs = allTagAttributes(in: opfContent, tagName: "spine").first,
           let tocId = spineAttrs["toc"],
           let mappedHref = manifestMap[tocId] {
            tocHref = mappedHref
        }

        var spine: [SpineItem] = []
        for attrs in allTagAttributes(in: opfContent, tagName: "itemref") {
            if let idref = attrs["idref"], let href = manifestMap[idref] {
                spine.append(SpineItem(id: idref, href: href))
            }
        }

        return OpfManifest(opfDir: opfDir, spine: spine, tocHref: tocHref)
    }

    private func joinPosixPath(_ dir: String, _ file: String) -> String {
        let cleanFile = file.split(separator: "#").first.map(String.init) ?? file
        let strippedQuery = cleanFile.split(separator: "?").first.map(String.init) ?? cleanFile
        if dir.isEmpty || dir == "." {
            return strippedQuery
        }
        return (dir as NSString).appendingPathComponent(strippedQuery)
    }

    private func decodeHtmlEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let namedMap: [String: String] = [
            "nbsp": " ", "ensp": " ", "emsp": " ", "thinsp": " ",
            "lt": "<", "gt": ">", "amp": "&", "quot": "\"", "apos": "'",
            "ldquo": "“", "rdquo": "”", "lsquo": "‘", "rsquo": "’",
            "mdash": "—", "ndash": "–", "hellip": "…", "middot": "·",
            "bull": "•", "copy": "©", "reg": "®", "trade": "™",
            "times": "×", "divide": "÷"
        ]
        let ns = text as NSString
        let matches = Self.entityRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        if matches.isEmpty { return text }

        var output = ""
        output.reserveCapacity(text.count)
        var lastEnd = 0
        for match in matches {
            output += ns.substring(with: NSRange(location: lastEnd, length: match.range.location - lastEnd))
            let entity = ns.substring(with: match.range(at: 1))
            let full = ns.substring(with: match.range)
            if entity.lowercased().hasPrefix("#x"),
               let code = UInt32(entity.dropFirst(2), radix: 16),
               let scalar = UnicodeScalar(code) {
                output.append(Character(scalar))
            } else if entity.hasPrefix("#"),
                      let code = UInt32(entity.dropFirst(1), radix: 10),
                      let scalar = UnicodeScalar(code) {
                output.append(Character(scalar))
            } else {
                output += namedMap[entity.lowercased()] ?? full
            }
            lastEnd = match.range.location + match.range.length
        }
        output += ns.substring(from: lastEnd)
        return output
    }

    private func stripTags(_ html: String) -> String {
        replacing(in: html, regex: Self.htmlTagRegex, with: "")
    }

    private func replacing(in text: String, regex: NSRegularExpression, with template: String) -> String {
        regex.stringByReplacingMatches(
            in: text,
            range: NSRange(location: 0, length: (text as NSString).length),
            withTemplate: template
        )
    }

    private func firstCapture(in text: String, regex: NSRegularExpression, group: Int = 1) -> String? {
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > group else {
            return nil
        }
        let range = match.range(at: group)
        guard range.location != NSNotFound else { return nil }
        return ns.substring(with: range)
    }

    /// 极速移除所有空白字符（纯 Swift 遍历，避免循环内调用正则）。
    private func compactWhitespace(_ text: String) -> String {
        String(text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) })
    }

    private func extractHtmlParagraphs(_ htmlContent: String) -> [String] {
        var cleaned = replacing(in: htmlContent, regex: Self.headRegex, with: "")
        cleaned = replacing(in: cleaned, regex: Self.scriptStyleRegex, with: "")

        let ns = cleaned as NSString
        let matches = Self.blockSplitRegex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))
        var chunks: [String] = []
        chunks.reserveCapacity(matches.count + 1)
        var cursor = 0
        for m in matches {
            if m.range.location > cursor {
                chunks.append(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))
            }
            cursor = m.range.location + m.range.length
        }
        if cursor < ns.length {
            chunks.append(ns.substring(from: cursor))
        }

        var paragraphs: [String] = []
        paragraphs.reserveCapacity(chunks.count)
        for chunk in chunks {
            let stripped = stripTags(chunk)
            let decoded = decodeHtmlEntities(stripped)
            let normalized = replacing(in: decoded, regex: Self.whitespaceRegex, with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !normalized.isEmpty {
                paragraphs.append(normalized)
            }
        }
        return paragraphs
    }

    /// 线性 $O(n)$ 解析 TOC 匹配的章节标题，避免任何正则回溯。
    private func findTitleInToc(_ tocContent: String, cleanTargetHref: String, targetBaseName: String) -> String? {
        // 1. EPUB 3 HTML Nav: 线性扫描所有 <a> 标签
        let ns = tocContent as NSString
        for match in Self.anchorRegex.matches(in: tocContent, range: NSRange(location: 0, length: ns.length)) {
            let attrsStr = ns.substring(with: match.range(at: 1))
            let attrs = parseAttributes(in: attrsStr)
            if let href = attrs["href"] {
                let cleanHref = href.split(separator: "#").first.map(String.init)?
                    .split(separator: "?").first.map(String.init) ?? href
                if cleanHref == cleanTargetHref ||
                    cleanHref.hasSuffix("/" + cleanTargetHref) ||
                    (cleanHref as NSString).lastPathComponent == targetBaseName {
                    let rawTitle = ns.substring(with: match.range(at: 2))
                    let cleaned = replacing(in: decodeHtmlEntities(stripTags(rawTitle)), regex: Self.whitespaceRegex, with: " ")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleaned.isEmpty { return cleaned }
                }
            }
        }

        // 2. EPUB 2 NCX: 按 <navPoint 线性切分后提取 <text> 与 <content src="...">，时间复杂度 O(n)
        let blocks = tocContent.components(separatedBy: "<navPoint")
        for block in blocks.dropFirst() {
            // 仅取到下一个子 <navPoint 或 </navPoint> 之前的内容，兼容嵌套 navPoint
            let segment = block.components(separatedBy: "</navPoint>").first ?? block
            if let contentAttrsStr = firstCapture(in: segment, regex: Self.ncxContentRegex) {
                let attrs = parseAttributes(in: contentAttrsStr)
                if let src = attrs["src"] {
                    let cleanSrc = src.split(separator: "#").first.map(String.init)?
                        .split(separator: "?").first.map(String.init) ?? src
                    if cleanSrc == cleanTargetHref ||
                        cleanSrc.hasSuffix("/" + cleanTargetHref) ||
                        (cleanSrc as NSString).lastPathComponent == targetBaseName {
                        if let rawText = firstCapture(in: segment, regex: Self.ncxTextRegex) {
                            let cleaned = decodeHtmlEntities(stripTags(rawText)).trimmingCharacters(in: .whitespacesAndNewlines)
                            if !cleaned.isEmpty { return cleaned }
                        }
                    }
                }
            }
        }

        return nil
    }

    /// 根据 EPUB CFI 定位信息解析所属章节标题及章节内细粒度排序索引。
    public func resolveChapter(epubPath: String, locationCfi: String?) -> (chapterTitle: String, sortIndex: Double, resolved: Bool) {
        guard !epubPath.isEmpty, let locationCfi, !locationCfi.isEmpty else {
            return ("未命名章节", 0, false)
        }
        guard let opfPath = getOpfPath(epubPath: epubPath) else {
            return ("正文", 0, false)
        }

        let manifest = parseSpineAndManifest(epubPath: epubPath, opfPath: opfPath)
        var spineIndex = 0
        var sortIndex = 0.0

        var idHint: String?
        if let match = Self.cfiStepRegex.firstMatch(in: locationCfi, range: NSRange(location: 0, length: (locationCfi as NSString).length)) {
            let ns = locationCfi as NSString
            if let step = Int(ns.substring(with: match.range(at: 1))) {
                spineIndex = max(0, (step / 2) - 1)
            }
            if match.range(at: 2).location != NSNotFound {
                idHint = ns.substring(with: match.range(at: 2))
            }
        }

        if let bangRange = locationCfi.range(of: "!/") {
            let inner = String(locationCfi[bangRange.upperBound...])
            let ns = inner as NSString
            let nums = Self.digitsRegex.matches(in: inner, range: NSRange(location: 0, length: ns.length))
                .compactMap { Double(ns.substring(with: $0.range)) }
            let fractional = nums.enumerated().reduce(0.0) { acc, pair in
                acc + pair.element * pow(0.1, Double(pair.offset + 1))
            }
            sortIndex = Double(spineIndex * 100_000) + fractional
        } else {
            sortIndex = Double(spineIndex * 100_000)
        }

        var targetSpine: SpineItem? = spineIndex < manifest.spine.count ? manifest.spine[spineIndex] : nil
        if targetSpine == nil, let idHint {
            targetSpine = manifest.spine.first { $0.id == idHint }
        }
        if targetSpine == nil {
            targetSpine = manifest.spine.first
        }
        guard let target = targetSpine else {
            return ("正文", sortIndex, false)
        }

        let cleanTargetHref = target.href.split(separator: "#").first.map(String.init)?
            .split(separator: "?").first.map(String.init) ?? target.href
        let targetBaseName = (cleanTargetHref as NSString).lastPathComponent

        if let tocHref = manifest.tocHref {
            let tocFullPath = joinPosixPath(manifest.opfDir, tocHref)
            if let tocContent = readEpubText(epubPath: epubPath, relativePath: tocFullPath),
               let title = findTitleInToc(tocContent, cleanTargetHref: cleanTargetHref, targetBaseName: targetBaseName) {
                return (title, sortIndex, true)
            }
        }

        let chapterPath = joinPosixPath(manifest.opfDir, cleanTargetHref)
        if let html = readEpubText(epubPath: epubPath, relativePath: chapterPath) {
            if let hMatch = firstCapture(in: html, regex: Self.h12Regex) {
                let text = replacing(in: decodeHtmlEntities(stripTags(hMatch)), regex: Self.whitespaceRegex, with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { return (text, sortIndex, true) }
            }
            if let tMatch = firstCapture(in: html, regex: Self.titleRegex) {
                let text = decodeHtmlEntities(tMatch).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { return (text, sortIndex, true) }
            }
        }

        return ("第 \(spineIndex + 1) 节", sortIndex, true)
    }

    /// 根据高亮文本与 CFI 位置从 EPUB 原文中抽取前后段落上下文。
    public func extractParagraphContext(epubPath: String, locationCfi: String?, selectedText: String) -> HighlightContextResult {
        guard !epubPath.isEmpty, FileManager.default.fileExists(atPath: epubPath) else {
            return HighlightContextResult(available: false, reason: .fileNotDownloaded, selectedText: selectedText)
        }
        guard let opfPath = getOpfPath(epubPath: epubPath) else {
            return HighlightContextResult(available: false, reason: .drmProtected, selectedText: selectedText)
        }

        let manifest = parseSpineAndManifest(epubPath: epubPath, opfPath: opfPath)
        guard !manifest.spine.isEmpty else {
            return HighlightContextResult(available: false, reason: .notFound, selectedText: selectedText)
        }

        var targetHrefs: [String] = []
        if let locationCfi,
           let stepStr = firstCapture(in: locationCfi, regex: Self.cfiStepOnlyRegex),
           let stepVal = Int(stepStr) {
            let idx = max(0, (stepVal / 2) - 1)
            if idx < manifest.spine.count {
                targetHrefs.append(manifest.spine[idx].href)
            }
        }
        for item in manifest.spine where !targetHrefs.contains(item.href) {
            targetHrefs.append(item.href)
        }

        let compactSelected = String(compactWhitespace(selectedText).prefix(30))
        guard !compactSelected.isEmpty else {
            return HighlightContextResult(available: false, reason: .notFound, selectedText: selectedText)
        }

        // 提取一个连续词锚点做粗筛，避免对不包含目标的整书几十个章节逐一做 HTML 段落切分
        let anchorWord = selectedText
            .components(separatedBy: CharacterSet.whitespacesAndNewlines)
            .first(where: { $0.count >= 4 })

        func searchChapters(useAnchorFilter: Bool) -> HighlightContextResult? {
            for href in targetHrefs {
                let fullHref = joinPosixPath(manifest.opfDir, href)
                guard let html = readEpubText(epubPath: epubPath, relativePath: fullHref) else { continue }
                if useAnchorFilter, let anchorWord, !html.contains(anchorWord) {
                    continue
                }
                let paragraphs = extractHtmlParagraphs(html)
                if let hitIdx = paragraphs.firstIndex(where: { compactWhitespace($0).contains(compactSelected) }) {
                    let before = Array(paragraphs[max(0, hitIdx - 2)..<hitIdx])
                    let current = paragraphs[hitIdx]
                    let after = Array(paragraphs[min(paragraphs.count, hitIdx + 1)..<min(paragraphs.count, hitIdx + 3)])
                    let resolved = resolveChapter(epubPath: epubPath, locationCfi: locationCfi)
                    return HighlightContextResult(
                        available: true,
                        chapterTitle: resolved.chapterTitle,
                        beforeParagraphs: before,
                        currentParagraph: current,
                        selectedText: selectedText,
                        afterParagraphs: after
                    )
                }
            }
            return nil
        }

        if let hit = searchChapters(useAnchorFilter: true) {
            return hit
        }
        if anchorWord != nil, let fallbackHit = searchChapters(useAnchorFilter: false) {
            return fallbackHit
        }

        return HighlightContextResult(available: false, reason: .notFound, selectedText: selectedText)
    }

    /// 从 EPUB 清单与元数据中提取书籍封面图片二进制数据（带修改时间缓存）。
    public func extractCoverData(epubPath: String) -> Data? {
        guard !epubPath.isEmpty,
              FileManager.default.fileExists(atPath: epubPath),
              let mtime = fileMtime(epubPath) else {
            return nil
        }

        lock.lock()
        if let cached = coverCache[epubPath], cached.mtime == mtime {
            lock.unlock()
            return cached.data
        }
        lock.unlock()

        func cacheAndReturn(_ data: Data?) -> Data? {
            lock.lock()
            coverCache[epubPath] = (data, mtime)
            lock.unlock()
            return data
        }

        guard let opfPath = getOpfPath(epubPath: epubPath),
              let opfContent = readEpubText(epubPath: epubPath, relativePath: opfPath) else {
            return cacheAndReturn(nil)
        }

        let opfDir = (opfPath.replacingOccurrences(of: "\\", with: "/") as NSString).deletingLastPathComponent
        let items = allTagAttributes(in: opfContent, tagName: "item")
        let metas = allTagAttributes(in: opfContent, tagName: "meta")

        var coverHref: String? = items.first { $0["properties"] == "cover-image" }?["href"]
        if coverHref == nil,
           let coverMeta = metas.first(where: { $0["name"] == "cover" }),
           let contentId = coverMeta["content"] {
            coverHref = items.first { $0["id"] == contentId }?["href"]
        }
        if coverHref == nil {
            coverHref = items.first {
                ($0["id"] ?? "").range(of: "^(cover|cover-image)$", options: [.regularExpression, .caseInsensitive]) != nil
            }?["href"]
        }
        if coverHref == nil {
            coverHref = items.first {
                ($0["href"] ?? "").range(of: #"cover.*\.(jpe?g|png|webp)$"#, options: [.regularExpression, .caseInsensitive]) != nil
            }?["href"]
        }

        guard let href = coverHref else { return cacheAndReturn(nil) }
        let decodedHref = href.removingPercentEncoding ?? href
        let candidates = Array(Set([joinPosixPath(opfDir, decodedHref), joinPosixPath(opfDir, href)]))

        for rel in candidates {
            if let img = readEpubData(epubPath: epubPath, relativePath: rel) {
                return cacheAndReturn(img)
            }
        }
        return cacheAndReturn(nil)
    }

    /// 从 EPUB 提取封面并返回 Base64 Data URI 字符串。
    public func extractCover(epubPath: String) -> String? {
        guard let data = extractCoverData(epubPath: epubPath) else { return nil }
        let isPng = data.starts(with: [0x89, 0x50, 0x4E, 0x47])
        let mime = isPng ? "image/png" : "image/jpeg"
        return "data:\(mime);base64,\(data.base64EncodedString())"
    }

    /// 解析 EPUB 的完整目录（TOC）章节标题列表，兼容 EPUB 3 Nav、EPUB 2 NCX 及 spine 标题回退。
    public func extractTableOfContents(epubPath: String) -> [String] {
        guard !epubPath.isEmpty,
              FileManager.default.fileExists(atPath: epubPath),
              let mtime = fileMtime(epubPath) else {
            return []
        }

        lock.lock()
        if let cached = tocCache[epubPath], cached.mtime == mtime {
            lock.unlock()
            return cached.toc
        }
        lock.unlock()

        guard let opfPath = getOpfPath(epubPath: epubPath) else { return [] }
        let manifest = parseSpineAndManifest(epubPath: epubPath, opfPath: opfPath)
        var titles: [String] = []

        if let tocHref = manifest.tocHref {
            let tocFullPath = joinPosixPath(manifest.opfDir, tocHref)
            if let tocContent = readEpubText(epubPath: epubPath, relativePath: tocFullPath) {
                let ns = tocContent as NSString
                if tocContent.contains("<navMap>") || tocHref.lowercased().hasSuffix(".ncx") {
                    for m in Self.ncxNavLabelRegex.matches(in: tocContent, range: NSRange(location: 0, length: ns.length)) {
                        let text = decodeHtmlEntities(stripTags(ns.substring(with: m.range(at: 1))))
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        if !text.isEmpty && !titles.contains(text) {
                            titles.append(text)
                        }
                    }
                } else {
                    for m in Self.anchorRegex.matches(in: tocContent, range: NSRange(location: 0, length: ns.length)) {
                        let text = replacing(in: decodeHtmlEntities(stripTags(ns.substring(with: m.range(at: 2)))), regex: Self.whitespaceRegex, with: " ")
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        if !text.isEmpty && !titles.contains(text) {
                            titles.append(text)
                        }
                    }
                }
            }
        }

        if titles.count < 2 {
            for item in manifest.spine {
                let path = joinPosixPath(manifest.opfDir, item.href)
                guard let html = readEpubText(epubPath: epubPath, relativePath: path) else { continue }
                if let h = firstCapture(in: html, regex: Self.h12Regex) {
                    let text = decodeHtmlEntities(stripTags(h)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty && !titles.contains(text) {
                        titles.append(text)
                        continue
                    }
                }
                if let t = firstCapture(in: html, regex: Self.titleRegex) {
                    let text = decodeHtmlEntities(t).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty && !titles.contains(text) {
                        titles.append(text)
                    }
                }
            }
        }

        lock.lock()
        tocCache[epubPath] = (titles, mtime)
        lock.unlock()
        return titles
    }

    /// 根据章节标题提取该章节的纯文本段落列表。
    public func extractChapterContent(epubPath: String, chapterTitle: String) -> ChapterContentResult {
        let targetTitle = chapterTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !epubPath.isEmpty,
              FileManager.default.fileExists(atPath: epubPath),
              !targetTitle.isEmpty,
              let opfPath = getOpfPath(epubPath: epubPath) else {
            return ChapterContentResult(available: false, chapterTitle: targetTitle, paragraphs: [])
        }

        let manifest = parseSpineAndManifest(epubPath: epubPath, opfPath: opfPath)
        for item in manifest.spine {
            let path = joinPosixPath(manifest.opfDir, item.href)
            guard let html = readEpubText(epubPath: epubPath, relativePath: path) else { continue }
            let hTitle = firstCapture(in: html, regex: Self.h13Regex)
                .map { decodeHtmlEntities(stripTags($0)).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
            let docTitle = firstCapture(in: html, regex: Self.titleRegex)
                .map { decodeHtmlEntities($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""

            let matched = (!hTitle.isEmpty && (hTitle == targetTitle || hTitle.contains(targetTitle) || targetTitle.contains(hTitle)))
                || (!docTitle.isEmpty && (docTitle == targetTitle || docTitle.contains(targetTitle)))
            if matched {
                let paras = extractHtmlParagraphs(html)
                if !paras.isEmpty {
                    return ChapterContentResult(available: true, chapterTitle: targetTitle, paragraphs: paras)
                }
            }
        }

        let toc = extractTableOfContents(epubPath: epubPath)
        if let idx = toc.firstIndex(of: targetTitle), idx < manifest.spine.count {
            let path = joinPosixPath(manifest.opfDir, manifest.spine[idx].href)
            if let html = readEpubText(epubPath: epubPath, relativePath: path) {
                let paras = extractHtmlParagraphs(html)
                if !paras.isEmpty {
                    return ChapterContentResult(available: true, chapterTitle: targetTitle, paragraphs: paras)
                }
            }
        }

        return ChapterContentResult(available: false, chapterTitle: targetTitle, paragraphs: [])
    }
}
