import XCTest
@testable import BookEchoCore

final class BookEchoCoreTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirs.removeAll()
        super.tearDown()
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BookEchoTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirs.append(dir)
        return dir
    }

    func testCoreDataTimestampAndColorMapping() {
        XCTAssertNil(coreDataToUnixMs(nil))
        XCTAssertEqual(coreDataToUnixMs(0), 978_307_200_000)

        XCTAssertEqual(mapStyleToColorKey(style: 1, isUnderline: 0), .green)
        XCTAssertEqual(mapStyleToColorKey(style: 2, isUnderline: 0), .blue)
        XCTAssertEqual(mapStyleToColorKey(style: 3, isUnderline: 0), .yellow)
        XCTAssertEqual(mapStyleToColorKey(style: 4, isUnderline: 0), .pink)
        XCTAssertEqual(mapStyleToColorKey(style: 5, isUnderline: 0), .purple)
        XCTAssertEqual(mapStyleToColorKey(style: 3, isUnderline: 1), .underline)
    }

    func testResolveAppleBooksDirsVariants() throws {
        let root = try makeTempDir()
        let docs = root.appendingPathComponent("Data/Documents", isDirectory: true)
        let bk = docs.appendingPathComponent("BKLibrary", isDirectory: true)
        let ae = docs.appendingPathComponent("AEAnnotation", isDirectory: true)
        try FileManager.default.createDirectory(at: bk, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: ae, withIntermediateDirectories: true)
        try Data().write(to: bk.appendingPathComponent("BKLibrary-1-0.sqlite"))

        let resolved = resolveAppleBooksDirs(root.path)
        XCTAssertEqual(resolved.bkDir, bk.path)
        XCTAssertEqual(resolved.aeDir, ae.path)
    }

    func testSnapshotSyncerExtractsBooksAndAnnotations() throws {
        let root = try makeTempDir()
        let bkDir = root.appendingPathComponent("BKLibrary", isDirectory: true)
        let aeDir = root.appendingPathComponent("AEAnnotation", isDirectory: true)
        let cacheDir = root.appendingPathComponent("cache", isDirectory: true)
        try FileManager.default.createDirectory(at: bkDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: aeDir, withIntermediateDirectories: true)

        let bkConn = try SQLiteConnection(path: bkDir.appendingPathComponent("BKLibrary-1.sqlite").path)
        try bkConn.execute("""
            CREATE TABLE ZBKLIBRARYASSET (
              ZASSETID TEXT, ZTITLE TEXT, ZAUTHOR TEXT, ZGENRE TEXT,
              ZPATH TEXT, ZREADINGPROGRESS REAL, ZLASTOPENDATE REAL, ZCOVERURL TEXT
            );
            INSERT INTO ZBKLIBRARYASSET VALUES ('book-1', '纳瓦尔宝典', '埃里克', '商业', NULL, 0.85, 700000000, NULL);
        """)
        bkConn.close()

        let aeConn = try SQLiteConnection(path: aeDir.appendingPathComponent("AEAnnotation-1.sqlite").path)
        try aeConn.execute("""
            CREATE TABLE ZAEANNOTATION (
              ZANNOTATIONUUID TEXT, ZANNOTATIONASSETID TEXT, ZANNOTATIONSELECTEDTEXT TEXT,
              ZANNOTATIONNOTE TEXT, ZANNOTATIONREPRESENTATIVETEXT TEXT, ZANNOTATIONSTYLE INTEGER,
              ZANNOTATIONISUNDERLINE INTEGER, ZANNOTATIONLOCATION TEXT,
              ZANNOTATIONCREATIONDATE REAL, ZANNOTATIONMODIFICATIONDATE REAL,
              ZANNOTATIONDELETED INTEGER, ZFUTUREPROOFING5 TEXT
            );
            INSERT INTO ZAEANNOTATION VALUES (
              'anno-1', 'book-1', '追求财富，而不是金钱', '核心定义', NULL,
              3, 0, 'epubcfi(/6/4!/4/2)', 700000000, 700000100, 0, '第一章'
            );
            INSERT INTO ZAEANNOTATION VALUES (
              'anno-deleted', 'book-1', '已删除内容', NULL, NULL,
              3, 0, NULL, 700000000, 700000100, 1, '第一章'
            );
        """)
        aeConn.close()

        let syncer = SnapshotSyncer(cacheDir: cacheDir.path, customBkDir: bkDir.path, customAeDir: aeDir.path)
        let books = try syncer.extractBooks()
        XCTAssertEqual(books.count, 1)
        XCTAssertEqual(books[0].title, "纳瓦尔宝典")
        XCTAssertEqual(books[0].highlightsCount, 1)

        let annos = try syncer.extractAnnotations(assetId: "book-1")
        XCTAssertEqual(annos.count, 1)
        XCTAssertEqual(annos[0].uuid, "anno-1")
        XCTAssertEqual(annos[0].colorKey, .yellow)
        XCTAssertEqual(annos[0].chapterTitle, "第一章")
    }

    func testUserVaultDbCrudAndTags() throws {
        let root = try makeTempDir()
        let db = try UserVaultDb(dbPath: root.appendingPathComponent("user_vault.sqlite").path)
        defer { db.close() }

        let semantics = try db.getColorSemantics()
        XCTAssertEqual(semantics.count, 6)

        try db.updateColorSemantic(colorKey: .yellow, label: "核心观点")
        let updatedSemantics = try db.getColorSemantics()
        XCTAssertEqual(updatedSemantics.first(where: { $0.colorKey == .yellow })?.label, "核心观点")

        try db.updateAnnotationMeta(uuid: "u-1", customNote: "延伸思考", isStarred: true)
        let meta = try db.getAnnotationMeta(uuid: "u-1")
        XCTAssertEqual(meta?.customNote, "延伸思考")
        XCTAssertEqual(meta?.isStarred, true)

        try db.addTag(uuid: "u-1", tag: "#复利")
        XCTAssertEqual(try db.getAllTags(), ["复利"])

        try db.renameGlobalTag(oldTag: "复利", newTag: "长期复利")
        XCTAssertEqual(try db.getAllTags(), ["长期复利"])
        XCTAssertEqual(try db.getAllTagsGrouped()["u-1"], ["长期复利"])

        try db.deleteGlobalTag("长期复利")
        XCTAssertTrue(try db.getAllTags().isEmpty)

        try db.setSetting("theme_mode", value: "dark")
        XCTAssertEqual(try db.getSetting("theme_mode"), "dark")
    }

    func testEpubContextEngineDirectoryAndPathTraversalGuard() throws {
        let root = try makeTempDir()
        let secretFile = root.appendingPathComponent("secret.txt")
        try "TOP_SECRET".write(to: secretFile, atomically: true, encoding: .utf8)

        let epubDir = root.appendingPathComponent("SampleBook.epub", isDirectory: true)
        let metaInf = epubDir.appendingPathComponent("META-INF", isDirectory: true)
        let oebps = epubDir.appendingPathComponent("OEBPS", isDirectory: true)
        try FileManager.default.createDirectory(at: metaInf, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: oebps, withIntermediateDirectories: true)

        try """
        <?xml version="1.0"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles>
            <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
          </rootfiles>
        </container>
        """.write(to: metaInf.appendingPathComponent("container.xml"), atomically: true, encoding: .utf8)

        try """
        <?xml version="1.0"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0">
          <manifest>
            <item id="nav" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>
            <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
            <item id="escape" href="../../secret.txt" media-type="text/plain"/>
          </manifest>
          <spine>
            <itemref idref="ch1"/>
          </spine>
        </package>
        """.write(to: oebps.appendingPathComponent("content.opf"), atomically: true, encoding: .utf8)

        try """
        <html><body><nav><a href="ch1.xhtml">第一章 原则</a></nav></body></html>
        """.write(to: oebps.appendingPathComponent("nav.xhtml"), atomically: true, encoding: .utf8)

        try """
        <html><body>
          <h1>第一章 原则</h1>
          <p>前导段落内容。</p>
          <p>这是被高亮的核心句子，用来测试上下文提取。</p>
          <p>后续段落内容。</p>
        </body></html>
        """.write(to: oebps.appendingPathComponent("ch1.xhtml"), atomically: true, encoding: .utf8)

        let engine = EpubContextEngine()
        let toc = engine.extractTableOfContents(epubPath: epubDir.path)
        XCTAssertEqual(toc, ["第一章 原则"])

        let resolved = engine.resolveChapter(epubPath: epubDir.path, locationCfi: "epubcfi(/6/2[ch1]!/4/2)")
        XCTAssertTrue(resolved.resolved)
        XCTAssertEqual(resolved.chapterTitle, "第一章 原则")

        let ctx = engine.extractParagraphContext(
            epubPath: epubDir.path,
            locationCfi: "epubcfi(/6/2!/4/2)",
            selectedText: "这是被高亮的核心句子"
        )
        XCTAssertTrue(ctx.available)
        XCTAssertEqual(ctx.beforeParagraphs, ["第一章 原则", "前导段落内容。"])
        XCTAssertEqual(ctx.afterParagraphs, ["后续段落内容。"])

        // 路径穿越测试：尝试读取 epub 目录外的 secret.txt 必须被拦截
        let escaped = engine.extractChapterContent(epubPath: epubDir.path, chapterTitle: "../../secret.txt")
        XCTAssertFalse(escaped.available)
    }

    func testEpubContextEngineNestedNavPointsDoNotBacktrack() throws {
        let root = try makeTempDir()
        let epubDir = root.appendingPathComponent("NestedNcx.epub", isDirectory: true)
        let metaInf = epubDir.appendingPathComponent("META-INF", isDirectory: true)
        let oebps = epubDir.appendingPathComponent("OEBPS", isDirectory: true)
        try FileManager.default.createDirectory(at: metaInf, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: oebps, withIntermediateDirectories: true)

        try """
        <?xml version="1.0"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
        </container>
        """.write(to: metaInf.appendingPathComponent("container.xml"), atomically: true, encoding: .utf8)

        try """
        <?xml version="1.0"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="2.0">
          <manifest>
            <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
            <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
          </manifest>
          <spine toc="ncx"><itemref idref="ch1"/></spine>
        </package>
        """.write(to: oebps.appendingPathComponent("content.opf"), atomically: true, encoding: .utf8)

        var ncxNavPoints = ""
        for i in 1...60 {
            ncxNavPoints += "<navPoint id=\"np-\(i)\"><navLabel><text>Chapter \(i) with long padding text to stress regex</text></navLabel><content src=\"other_\(i).xhtml\"/>\n"
        }
        for _ in 1...60 { ncxNavPoints += "</navPoint>\n" }
        try "<ncx><navMap>\(ncxNavPoints)</navMap></ncx>"
            .write(to: oebps.appendingPathComponent("toc.ncx"), atomically: true, encoding: .utf8)

        try "<html><body><h1>真实标题</h1><p>目标上下文段落在这里。</p></body></html>"
            .write(to: oebps.appendingPathComponent("ch1.xhtml"), atomically: true, encoding: .utf8)

        let engine = EpubContextEngine()
        let start = Date()
        let resolved = engine.resolveChapter(epubPath: epubDir.path, locationCfi: "epubcfi(/6/2!/4/2)")
        let ctx = engine.extractParagraphContext(epubPath: epubDir.path, locationCfi: "epubcfi(/6/2!/4/2)", selectedText: "目标上下文段落")
        let elapsed = Date().timeIntervalSince(start)

        XCTAssertTrue(resolved.resolved)
        XCTAssertEqual(resolved.chapterTitle, "真实标题")
        XCTAssertTrue(ctx.available)
        XCTAssertLessThan(elapsed, 0.5)
    }

    func testMarkdownExporterFormats() {
        let book = BookItem(assetId: "b1", title: "测试书名", author: "作者A", genre: "技术")
        let anno = AnnotationItem(
            uuid: "a1",
            assetId: "b1",
            selectedText: "第一性原理思考",
            note: "原生批注",
            colorKey: .yellow,
            chapterTitle: "第一章",
            customNote: "个人思考",
            isStarred: true,
            tags: ["思维"],
            bookTitle: "测试书名"
        )

        let std = MarkdownExporter.formatStandardMarkdown(book: book, annotations: [anno])
        XCTAssertTrue(std.contains("# 测试书名"))
        XCTAssertTrue(std.contains("⭐ 第一性原理思考"))
        XCTAssertTrue(std.contains("`#思维`"))

        let obs = MarkdownExporter.formatObsidianMarkdown(book: book, annotations: [anno])
        XCTAssertTrue(obs.contains("title: \"测试书名\""))
        XCTAssertTrue(obs.contains("> [!quote] 🟡 核心论点"))
    }

    func testReadingStatsSyncerParsesBooksMessagesGoalsAndCrdtGuard() throws {
        XCTAssertTrue(decodeCrdtReadingHistory(Data()).isEmpty)
        XCTAssertTrue(decodeCrdtReadingHistory(Data("invalid".utf8)).isEmpty)

        let json = """
        {
          "readingGoal": 1200,
          "timeReadToday": 1500,
          "currentStreakLength": 4,
          "allTimeRecordStreak": 12,
          "currentYearBooksFinished": 5,
          "yearlyBooksFinishedGoal": 12,
          "readingHistory": [
            { "date": "20261125", "timeRead": 1800, "readingGoal": 1200, "isStreakDay": true },
            { "date": "20261126", "timeRead": 900, "readingGoal": 1200, "isStreakDay": false }
          ]
        }
        """
        let parsed = parseBooksMessagesGoals(json)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.dailyGoalSec, 1200)
        XCTAssertEqual(parsed?.currentStreakDays, 4)
        XCTAssertEqual(parsed?.yearlyBooksFinishedGoal, 12)
        XCTAssertEqual(parsed?.recentHistory.count, 2)
        XCTAssertEqual(parsed?.recentHistory[0].date, "2026-11-25")
        XCTAssertEqual(parsed?.recentHistory[0].goalMet, true)
        XCTAssertEqual(parsed?.recentHistory[1].goalMet, false)
    }
}
