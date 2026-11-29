import SwiftUI
import AppKit
import BookEchoCore

/// 侧边栏主导航页签（1:1 对齐 Electron 版 5 大入口）
enum NavTab: String, CaseIterable, Identifiable {
    case books
    case search
    case graph
    case insights

    var id: String { rawValue }
}

/// 偏好设置面板 Tab 页签
enum SettingsTabId: String, CaseIterable, Identifiable {
    case general
    case highlights
    case storage
    case export
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "外观与偏好"
        case .highlights: return "高亮色彩语义"
        case .storage: return "数据源与同步"
        case .export: return "Markdown 导出"
        case .about: return "关于 BookEcho"
        }
    }
}

/// Markdown 导出目标
enum ExportTarget: Identifiable {
    case book(BookItem)
    case collection(title: String, annotations: [AnnotationItem])

    var id: String {
        switch self {
        case let .book(b): return "book:\(b.assetId)"
        case let .collection(title, annotations): return "collection:\(title):\(annotations.count)"
        }
    }

    var displayTitle: String {
        switch self {
        case let .book(b): return b.title
        case let .collection(title, _): return title
        }
    }
}

/// BookEcho 原生应用全局状态管理
@MainActor
@Observable
final class AppState {
    // MARK: - 导航与视图状态
    var currentTab: NavTab = .books
    var selectedBook: BookItem?
    var selectedTag: String?
    var focusedGraphNodeId: String?
    var searchKeyword: String = ""
    var activeChapter: String?
    var onlyChaptersWithNotes: Bool = false
    var isSidebarCollapsed: Bool = false
    var showSettingsSheet: Bool = false
    var settingsInitialTab: SettingsTabId = .general
    var exportingTarget: ExportTarget?

    // MARK: - 真实数据源与用户扩展库
    private var vault: UserVaultDb?
    private var syncer: SnapshotSyncer?
    private var readingStatsSyncer: ReadingStatsSyncer?
    private let epubEngine = EpubContextEngine()

    var books: [BookItem] = []
    var allAnnotations: [AnnotationItem] = []
    var bookAnnotations: [AnnotationItem] = []
    var bookChapters: [ChapterItem] = []
    var tags: [String] = []
    var readingStats: AppleBooksReadingStats?
    var colorSemantics: [ColorSemanticConfig] = HighlightColor.allCases.map {
        ColorSemanticConfig(colorKey: $0, label: $0.defaultLabel, hexColor: $0.defaultHexColor)
    }

    // MARK: - 用户偏好设置
    var pinnedBookIds: [String] = []
    var hiddenBookIds: [String] = []
    var customDataDir: String?
    var themeMode: ThemeMode = .system
    var defaultExportFormat: ExportFormat = .obsidian

    // MARK: - 体验模式（Demo Mode）
    var isDemoMode: Bool = false
    private var demoAnnotations: [AnnotationItem] = DemoData.annotations
    private var demoTags: [String] = DemoData.tags
    private var demoPinnedIds: [String] = ["demo-book-naval", "demo-book-munger"]
    private var demoHiddenIds: [String] = []

    // MARK: - 运行时 UI 状态
    var isLoading: Bool = false
    var hasPermissionError: Bool = false
    var permissionErrorMessage: String = ""
    var toastMessage: String?

    private let allowedSettings: Set<String> = [
        "pinned_book_ids",
        "hidden_book_ids",
        "custom_apple_books_dir",
        "export_format",
        "theme_mode"
    ]

    init() {
        initializeServices()
        loadInitialData()
    }

    // MARK: - 派生计算属性
    var activeBooks: [BookItem] {
        isDemoMode ? DemoData.books : books
    }

    var activeAnnotations: [AnnotationItem] {
        isDemoMode ? demoAnnotations : allAnnotations
    }

    var activeTags: [String] {
        isDemoMode ? demoTags : tags
    }

    var activePinnedBookIds: [String] {
        isDemoMode ? demoPinnedIds : pinnedBookIds
    }

    var activeHiddenBookIds: [String] {
        isDemoMode ? demoHiddenIds : hiddenBookIds
    }

    var activeReadingStats: AppleBooksReadingStats? {
        isDemoMode ? DemoData.readingStats : readingStats
    }

    var activeStarredAnnotations: [AnnotationItem] {
        activeAnnotations.filter {
            $0.isStarred || !($0.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !$0.customNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    func isDarkModeResolved(systemScheme: ColorScheme) -> Bool {
        switch themeMode {
        case .dark: return true
        case .light: return false
        case .system: return systemScheme == .dark
        }
    }

    // MARK: - 服务初始化与数据加载
    func initializeServices() {
        vault?.close()

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let baseDir = appSupport.appendingPathComponent("BookEcho", isDirectory: true)
        let cacheDir = baseDir.appendingPathComponent("snapshots", isDirectory: true).path
        let vaultPath = baseDir.appendingPathComponent("user_vault.sqlite").path

        do {
            let db = try UserVaultDb(dbPath: vaultPath)
            self.vault = db
            self.customDataDir = try db.getSetting("custom_apple_books_dir")
            if let customDir = self.customDataDir, !customDir.isEmpty {
                let resolved = resolveAppleBooksDirs(customDir)
                self.syncer = SnapshotSyncer(cacheDir: cacheDir, customBkDir: resolved.bkDir, customAeDir: resolved.aeDir)
            } else {
                self.syncer = SnapshotSyncer(cacheDir: cacheDir)
            }
            self.readingStatsSyncer = ReadingStatsSyncer(cacheDir: cacheDir)
        } catch {
            showToast("初始化本地扩展库失败：\(error.localizedDescription)")
        }
    }

    func loadInitialData() {
        isLoading = true
        hasPermissionError = false
        permissionErrorMessage = ""

        loadPreferencesFromVault()

        guard let syncer, let vault else {
            isLoading = false
            return
        }

        do {
            var fetchedBooks = try syncer.extractBooks()
            for idx in fetchedBooks.indices {
                if fetchedBooks[idx].coverUrl == nil, let epubPath = fetchedBooks[idx].epubPath {
                    fetchedBooks[idx].coverUrl = epubEngine.extractCover(epubPath: epubPath)
                }
            }
            self.books = fetchedBooks

            let bookMap = Dictionary(uniqueKeysWithValues: fetchedBooks.map { ($0.assetId, $0) })
            let rawAnnos = try syncer.extractAnnotations()
            let allMetas = try vault.getAllAnnotationMetas()
            let allTagsGrouped = try vault.getAllTagsGrouped()

            self.allAnnotations = rawAnnos.map { raw in
                let meta = allMetas[raw.uuid]
                let annoTags = allTagsGrouped[raw.uuid] ?? []
                let book = bookMap[raw.assetId]
                var item = raw
                item.bookTitle = book?.title ?? "未知书籍"
                item.author = book?.author
                item.chapterTitle = meta?.resolvedChapter ?? raw.chapterTitle
                item.sortIndex = meta?.sortIndex ?? raw.sortIndex
                item.customNote = meta?.customNote ?? ""
                item.isStarred = meta?.isStarred ?? false
                item.reviewStatus = meta?.reviewStatus ?? .active
                item.reviewCount = meta?.reviewCount ?? 0
                item.lastReviewedAtMs = meta?.lastReviewedAtMs
                item.tags = annoTags
                return item
            }.sorted { $0.creationDateMs > $1.creationDateMs }

            self.tags = try vault.getAllTags()
            self.colorSemantics = try vault.getColorSemantics()
            self.readingStats = readingStatsSyncer?.extractReadingStats()

            if let currentBook = selectedBook,
               let refreshed = fetchedBooks.first(where: { $0.assetId == currentBook.assetId }) {
                selectBook(refreshed)
            }
        } catch let err as SyncPermissionError {
            hasPermissionError = true
            permissionErrorMessage = err.localizedDescription
        } catch {
            showToast("同步 Apple Books 数据失败：\(error.localizedDescription)")
        }

        isLoading = false
    }

    private func loadPreferencesFromVault() {
        guard let vault else { return }
        if let pinnedJson = try? vault.getSetting("pinned_book_ids"),
           let data = pinnedJson.data(using: .utf8),
           let ids = try? JSONDecoder().decode([String].self, from: data) {
            self.pinnedBookIds = ids
        }
        if let hiddenJson = try? vault.getSetting("hidden_book_ids"),
           let data = hiddenJson.data(using: .utf8),
           let ids = try? JSONDecoder().decode([String].self, from: data) {
            self.hiddenBookIds = ids
        }
        if let themeStr = try? vault.getSetting("theme_mode"),
           let mode = ThemeMode(rawValue: themeStr) {
            self.themeMode = mode
        }
        if let fmtStr = try? vault.getSetting("export_format"),
           let fmt = ExportFormat(rawValue: fmtStr) {
            self.defaultExportFormat = fmt
        }
    }

    // MARK: - 导航与书籍选择
    func selectTab(_ tab: NavTab) {
        self.selectedBook = nil
        self.selectedTag = nil
        self.focusedGraphNodeId = nil
        self.activeChapter = nil
        self.currentTab = tab
    }

    func openInGraph(annotation: AnnotationItem) {
        self.selectedBook = nil
        self.selectedTag = nil
        self.activeChapter = nil
        self.focusedGraphNodeId = "anno:\(annotation.uuid)"
        self.currentTab = .graph
    }

    func openTagInGraph(_ tag: String) {
        self.selectedBook = nil
        self.selectedTag = nil
        self.activeChapter = nil
        self.focusedGraphNodeId = "tag:\(tag)"
        self.currentTab = .graph
    }

    func selectBook(_ book: BookItem) {
        self.selectedBook = book
        self.currentTab = .books
        self.activeChapter = nil

        if isDemoMode {
            let annos = demoAnnotations.filter { $0.assetId == book.assetId }
                .sorted { $0.sortIndex < $1.sortIndex }
            self.bookAnnotations = annos
            var counts: [String: Int] = [:]
            var order: [String] = []
            for a in annos {
                if counts[a.chapterTitle] == nil { order.append(a.chapterTitle) }
                counts[a.chapterTitle, default: 0] += 1
            }
            self.bookChapters = order.map { ChapterItem(title: $0, notesCount: counts[$0] ?? 0) }
            return
        }

        let isFallback: (String?) -> Bool = { t in
            guard let t, !t.isEmpty else { return true }
            return t == "默认章节" || t == "正文" || t == "未命名章节"
        }

        var resolvedList: [AnnotationItem] = []
        for var item in allAnnotations where item.assetId == book.assetId {
            if isFallback(item.chapterTitle), let epubPath = book.epubPath {
                let res = epubEngine.resolveChapter(epubPath: epubPath, locationCfi: item.locationCfi)
                if res.resolved {
                    item.chapterTitle = res.chapterTitle
                    item.sortIndex = res.sortIndex
                    try? vault?.updateAnnotationMeta(uuid: item.uuid, resolvedChapter: res.chapterTitle, sortIndex: res.sortIndex)
                }
            }
            resolvedList.append(item)
        }
        resolvedList.sort {
            if $0.sortIndex != $1.sortIndex { return $0.sortIndex < $1.sortIndex }
            return $0.creationDateMs < $1.creationDateMs
        }
        self.bookAnnotations = resolvedList

        var chapterCounts: [String: Int] = [:]
        for a in resolvedList {
            chapterCounts[a.chapterTitle, default: 0] += 1
        }
        var tocTitles = book.epubPath.map { epubEngine.extractTableOfContents(epubPath: $0) } ?? []
        if tocTitles.isEmpty {
            tocTitles = Array(chapterCounts.keys)
        } else {
            for ch in chapterCounts.keys where ch != "默认章节" && !tocTitles.contains(ch) {
                tocTitles.append(ch)
            }
        }
        self.bookChapters = tocTitles.map { ChapterItem(title: $0, notesCount: chapterCounts[$0] ?? 0) }
    }

    func jumpToBook(assetId: String) {
        if let book = activeBooks.first(where: { $0.assetId == assetId }) {
            selectBook(book)
        }
    }

    // MARK: - 批注编辑与标签操作
    func toggleStar(uuid: String) {
        if isDemoMode {
            if let idx = demoAnnotations.firstIndex(where: { $0.uuid == uuid }) {
                demoAnnotations[idx].isStarred.toggle()
            }
            if let book = selectedBook { refreshCurrentBookAnnotations(book) }
            return
        }
        guard let idx = allAnnotations.firstIndex(where: { $0.uuid == uuid }) else { return }
        let nextVal = !allAnnotations[idx].isStarred
        allAnnotations[idx].isStarred = nextVal
        if let bIdx = bookAnnotations.firstIndex(where: { $0.uuid == uuid }) {
            bookAnnotations[bIdx].isStarred = nextVal
        }
        try? vault?.updateAnnotationMeta(uuid: uuid, isStarred: nextVal)
    }

    func updateCustomNote(uuid: String, note: String) {
        if isDemoMode {
            if let idx = demoAnnotations.firstIndex(where: { $0.uuid == uuid }) {
                demoAnnotations[idx].customNote = note
            }
            if let book = selectedBook { refreshCurrentBookAnnotations(book) }
            showToast("已保存延伸思考")
            return
        }
        if let idx = allAnnotations.firstIndex(where: { $0.uuid == uuid }) {
            allAnnotations[idx].customNote = note
        }
        if let bIdx = bookAnnotations.firstIndex(where: { $0.uuid == uuid }) {
            bookAnnotations[bIdx].customNote = note
        }
        try? vault?.updateAnnotationMeta(uuid: uuid, customNote: note)
        showToast("已保存延伸思考")
    }

    func addTag(uuid: String, tag: String) {
        let cleaned = tag.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard !cleaned.isEmpty else { return }
        if isDemoMode {
            if let idx = demoAnnotations.firstIndex(where: { $0.uuid == uuid }),
               !demoAnnotations[idx].tags.contains(cleaned) {
                demoAnnotations[idx].tags.append(cleaned)
            }
            if !demoTags.contains(cleaned) { demoTags.append(cleaned) }
            if let book = selectedBook { refreshCurrentBookAnnotations(book) }
            return
        }
        if let idx = allAnnotations.firstIndex(where: { $0.uuid == uuid }),
           !allAnnotations[idx].tags.contains(cleaned) {
            allAnnotations[idx].tags.append(cleaned)
        }
        if let bIdx = bookAnnotations.firstIndex(where: { $0.uuid == uuid }),
           !bookAnnotations[bIdx].tags.contains(cleaned) {
            bookAnnotations[bIdx].tags.append(cleaned)
        }
        if !tags.contains(cleaned) {
            tags = (tags + [cleaned]).sorted()
        }
        try? vault?.addTag(uuid: uuid, tag: cleaned)
    }

    func removeTag(uuid: String, tag: String) {
        if isDemoMode {
            if let idx = demoAnnotations.firstIndex(where: { $0.uuid == uuid }) {
                demoAnnotations[idx].tags.removeAll { $0 == tag }
            }
            if let book = selectedBook { refreshCurrentBookAnnotations(book) }
            return
        }
        if let idx = allAnnotations.firstIndex(where: { $0.uuid == uuid }) {
            allAnnotations[idx].tags.removeAll { $0 == tag }
        }
        if let bIdx = bookAnnotations.firstIndex(where: { $0.uuid == uuid }) {
            bookAnnotations[bIdx].tags.removeAll { $0 == tag }
        }
        try? vault?.removeTag(uuid: uuid, tag: tag)
    }

    func createGlobalTag(_ tag: String) {
        let cleaned = tag.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard !cleaned.isEmpty else { return }
        if isDemoMode {
            if !demoTags.contains(cleaned) { demoTags = (demoTags + [cleaned]).sorted() }
            return
        }
        if !tags.contains(cleaned) { tags = (tags + [cleaned]).sorted() }
        try? vault?.createGlobalTag(cleaned)
    }

    func renameGlobalTag(oldTag: String, newTag: String) {
        let cleanOld = oldTag.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        let cleanNew = newTag.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard !cleanOld.isEmpty, !cleanNew.isEmpty, cleanOld != cleanNew else { return }
        if isDemoMode {
            demoTags = Array(Set(demoTags.map { $0 == cleanOld ? cleanNew : $0 })).sorted()
            for idx in demoAnnotations.indices {
                demoAnnotations[idx].tags = Array(Set(demoAnnotations[idx].tags.map { $0 == cleanOld ? cleanNew : $0 }))
            }
            if selectedTag == cleanOld { selectedTag = cleanNew }
            return
        }
        tags = Array(Set(tags.map { $0 == cleanOld ? cleanNew : $0 })).sorted()
        for idx in allAnnotations.indices {
            allAnnotations[idx].tags = Array(Set(allAnnotations[idx].tags.map { $0 == cleanOld ? cleanNew : $0 }))
        }
        for idx in bookAnnotations.indices {
            bookAnnotations[idx].tags = Array(Set(bookAnnotations[idx].tags.map { $0 == cleanOld ? cleanNew : $0 }))
        }
        if selectedTag == cleanOld { selectedTag = cleanNew }
        try? vault?.renameGlobalTag(oldTag: cleanOld, newTag: cleanNew)
    }

    func deleteGlobalTag(_ tag: String) {
        let clean = tag.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard !clean.isEmpty else { return }
        if isDemoMode {
            demoTags.removeAll { $0 == clean }
            for idx in demoAnnotations.indices {
                demoAnnotations[idx].tags.removeAll { $0 == clean }
            }
            if selectedTag == clean { selectedTag = nil }
            return
        }
        tags.removeAll { $0 == clean }
        for idx in allAnnotations.indices {
            allAnnotations[idx].tags.removeAll { $0 == clean }
        }
        for idx in bookAnnotations.indices {
            bookAnnotations[idx].tags.removeAll { $0 == clean }
        }
        if selectedTag == clean { selectedTag = nil }
        try? vault?.deleteGlobalTag(clean)
    }

    private func refreshCurrentBookAnnotations(_ book: BookItem) {
        self.bookAnnotations = demoAnnotations
            .filter { $0.assetId == book.assetId }
            .sorted { $0.sortIndex < $1.sortIndex }
    }

    func requestContextAsync(for annotation: AnnotationItem) async -> HighlightContextResult {
        guard let book = activeBooks.first(where: { $0.assetId == annotation.assetId }),
              let epubPath = book.epubPath else {
            return HighlightContextResult(available: false, reason: .fileNotDownloaded, selectedText: annotation.selectedText)
        }
        let engine = epubEngine
        let cfi = annotation.locationCfi
        let text = annotation.selectedText
        return await Task.detached(priority: .userInitiated) {
            engine.extractParagraphContext(epubPath: epubPath, locationCfi: cfi, selectedText: text)
        }.value
    }

    func requestChapterContentAsync(for book: BookItem, chapterTitle: String) async -> ChapterContentResult {
        guard let epubPath = book.epubPath else {
            return ChapterContentResult(available: false, chapterTitle: chapterTitle, paragraphs: [])
        }
        let engine = epubEngine
        return await Task.detached(priority: .userInitiated) {
            engine.extractChapterContent(epubPath: epubPath, chapterTitle: chapterTitle)
        }.value
    }

    // MARK: - 书架管理与系统设置
    func togglePinBook(_ assetId: String) {
        if isDemoMode {
            if demoPinnedIds.contains(assetId) {
                demoPinnedIds.removeAll { $0 == assetId }
            } else {
                demoPinnedIds.insert(assetId, at: 0)
            }
            return
        }
        if pinnedBookIds.contains(assetId) {
            pinnedBookIds.removeAll { $0 == assetId }
        } else {
            pinnedBookIds.insert(assetId, at: 0)
        }
        persistArraySetting("pinned_book_ids", ids: pinnedBookIds)
    }

    func batchPinBooks(_ assetIds: [String]) {
        if isDemoMode {
            for id in assetIds where !demoPinnedIds.contains(id) {
                demoPinnedIds.append(id)
            }
            return
        }
        for id in assetIds where !pinnedBookIds.contains(id) {
            pinnedBookIds.append(id)
        }
        persistArraySetting("pinned_book_ids", ids: pinnedBookIds)
        showToast("已将 \(assetIds.count) 本书加入重点书单")
    }

    func updateHiddenBooks(_ nextIds: [String]) {
        if isDemoMode {
            demoHiddenIds = nextIds
            return
        }
        hiddenBookIds = nextIds
        persistArraySetting("hidden_book_ids", ids: nextIds)
    }

    func hideBook(_ assetId: String) {
        let current = activeHiddenBookIds
        if !current.contains(assetId) {
            updateHiddenBooks(current + [assetId])
            showToast("已从书架隐藏，可在“管理书架”随时恢复")
        }
    }

    private func persistArraySetting(_ key: String, ids: [String]) {
        if let data = try? JSONEncoder().encode(ids),
           let json = String(data: data, encoding: .utf8) {
            saveSetting(key, value: json)
        }
    }

    func updateThemeMode(_ mode: ThemeMode) {
        self.themeMode = mode
        saveSetting("theme_mode", value: mode.rawValue)
    }

    func toggleDarkMode(currentScheme: ColorScheme) {
        let currentlyDark = isDarkModeResolved(systemScheme: currentScheme)
        updateThemeMode(currentlyDark ? .light : .dark)
    }

    func updateColorSemantic(colorKey: HighlightColor, label: String) {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let idx = colorSemantics.firstIndex(where: { $0.colorKey == colorKey }) {
            colorSemantics[idx].label = trimmed
        }
        if !isDemoMode {
            try? vault?.updateColorSemantic(colorKey: colorKey, label: trimmed)
        }
    }

    func saveColorSemantics(_ updated: [ColorSemanticConfig]) {
        self.colorSemantics = updated
        if !isDemoMode {
            for item in updated {
                try? vault?.updateColorSemantic(colorKey: item.colorKey, label: item.label, hexColor: item.hexColor)
            }
        }
        showToast("已保存色彩语义配置")
    }

    func openSettings(tab: SettingsTabId = .general) {
        settingsInitialTab = tab
        showSettingsSheet = true
    }

    func updateExportFormat(_ format: ExportFormat) {
        defaultExportFormat = format
        saveSetting("export_format", value: format.rawValue)
    }

    func updateAnnotationChapter(uuid: String, chapterTitle: String) {
        let clean = chapterTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if isDemoMode {
            if let idx = demoAnnotations.firstIndex(where: { $0.uuid == uuid }) {
                demoAnnotations[idx].chapterTitle = clean
            }
            if let book = selectedBook { selectBook(book) }
            showToast("已更新章节归属")
            return
        }
        if let idx = allAnnotations.firstIndex(where: { $0.uuid == uuid }) {
            allAnnotations[idx].chapterTitle = clean
        }
        if let bIdx = bookAnnotations.firstIndex(where: { $0.uuid == uuid }) {
            bookAnnotations[bIdx].chapterTitle = clean
        }
        try? vault?.updateAnnotationMeta(uuid: uuid, resolvedChapter: clean)
        if selectedBook != nil {
            var counts: [String: Int] = [:]
            for a in bookAnnotations { counts[a.chapterTitle, default: 0] += 1 }
            var titles = bookChapters.map(\.title)
            if !titles.contains(clean) { titles.append(clean) }
            bookChapters = titles.map { ChapterItem(title: $0, notesCount: counts[$0] ?? 0) }
        }
        showToast("已更新章节归属")
    }

    private func saveSetting(_ key: String, value: String) {
        guard allowedSettings.contains(key) else { return }
        try? vault?.setSetting(key, value: value)
    }

    func toggleDemoMode() {
        isDemoMode.toggle()
        selectedBook = nil
        selectedTag = nil
        activeChapter = nil
        if !isDemoMode {
            loadInitialData()
        }
    }

    // MARK: - macOS 系统交互
    func openSystemPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    func selectCustomDataDir() {
        let panel = NSOpenPanel()
        panel.title = "选择 Apple Books 数据备份或同步目录"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            saveSetting("custom_apple_books_dir", value: url.path)
            initializeServices()
            loadInitialData()
            showToast("已切换数据源目录")
        }
    }

    func resetCustomDataDir() {
        saveSetting("custom_apple_books_dir", value: "")
        initializeServices()
        loadInitialData()
        showToast("已恢复默认 Apple Books 目录")
    }

    func openInAppleBooks(_ book: BookItem) {
        if let epubPath = book.epubPath,
           !epubPath.contains("\0"),
           FileManager.default.fileExists(atPath: epubPath) {
            let lower = epubPath.lowercased()
            if lower.hasSuffix(".epub") || lower.hasSuffix(".ibooks") {
                NSWorkspace.shared.open(URL(fileURLWithPath: epubPath))
                return
            }
        }
        if let url = URL(string: "ibooks://") {
            NSWorkspace.shared.open(url)
        }
    }

    func exportBookMarkdown(book: BookItem, format: ExportFormat) {
        let annos = isDemoMode
            ? demoAnnotations.filter { $0.assetId == book.assetId }
            : bookAnnotations
        let content = format == .obsidian
            ? MarkdownExporter.formatObsidianMarkdown(book: book, annotations: annos, colorSemantics: colorSemantics)
            : MarkdownExporter.formatStandardMarkdown(book: book, annotations: annos, colorSemantics: colorSemantics)

        let safeTitle = book.title.replacingOccurrences(of: "[/\\\\?%*:|\"<>]", with: "_", options: .regularExpression)
        presentSavePanel(defaultFileName: "\(safeTitle)_笔记.md", content: content)
    }

    func exportCollectionMarkdown(title: String, annotations: [AnnotationItem], format: ExportFormat) {
        let content = MarkdownExporter.formatCollectionMarkdown(
            collectionTitle: title,
            annotations: annotations,
            format: format,
            colorSemantics: colorSemantics
        )
        let safeTitle = title.replacingOccurrences(of: "[/\\\\?%*:|\"<>]", with: "_", options: .regularExpression)
        presentSavePanel(defaultFileName: "\(safeTitle)_笔记.md", content: content)
    }

    private func presentSavePanel(defaultFileName: String, content: String) {
        let panel = NSSavePanel()
        panel.title = "导出读书笔记 Markdown"
        panel.nameFieldStringValue = defaultFileName
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try content.write(to: url, atomically: true, encoding: .utf8)
                showToast("已导出至 \(url.lastPathComponent)")
            } catch {
                showToast("导出失败：\(error.localizedDescription)")
            }
        }
    }

    func showToast(_ message: String) {
        toastMessage = message
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.4))
            if self.toastMessage == message {
                self.toastMessage = nil
            }
        }
    }
}
