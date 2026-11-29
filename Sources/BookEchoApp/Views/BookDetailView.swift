import SwiftUI
import BookEchoCore

/// 1:1 还原 Electron 版 `BookDetailView.tsx`：顶栏操作 + 书籍信息横幅 + 单书筛选条 + 章节分组阅读流
struct BookDetailView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var scheme

    let book: BookItem
    @State private var selectedColor: HighlightColor?
    @State private var onlyStarred = false
    @State private var onlyNotes = false
    @State private var searchKeyword = ""
    @State private var readingChapterContent: ChapterContentResult?
    @State private var isLoadingChapterContent = false

    private var isPinned: Bool {
        appState.activePinnedBookIds.contains(book.assetId)
    }

    private var progressPercent: Int {
        guard book.readingProgress > 0 else { return 0 }
        let raw = book.readingProgress <= 1 ? book.readingProgress * 100 : book.readingProgress
        return min(100, Int(raw.rounded()))
    }

    private var usedColors: [(config: ColorSemanticConfig, count: Int)] {
        var counts: [HighlightColor: Int] = [:]
        for a in appState.bookAnnotations {
            counts[a.colorKey, default: 0] += 1
        }
        return appState.colorSemantics.compactMap { sem in
            guard let c = counts[sem.colorKey], c > 0 else { return nil }
            return (sem, c)
        }
    }

    private var starredCount: Int {
        appState.bookAnnotations.filter(\.isStarred).count
    }

    private var notesCount: Int {
        appState.bookAnnotations.filter { !($0.note ?? "").isEmpty || !$0.customNote.isEmpty }.count
    }

    private var isAnyFilterActive: Bool {
        selectedColor != nil || onlyStarred || onlyNotes || !searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var filteredAnnotations: [AnnotationItem] {
        let kw = searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return appState.bookAnnotations.filter { a in
            if let selectedColor, a.colorKey != selectedColor { return false }
            if onlyStarred && !a.isStarred { return false }
            if onlyNotes && (a.note ?? "").isEmpty && a.customNote.isEmpty { return false }
            if !kw.isEmpty {
                let hit = a.selectedText.lowercased().contains(kw)
                    || (a.note ?? "").lowercased().contains(kw)
                    || a.customNote.lowercased().contains(kw)
                    || a.tags.contains(where: { $0.lowercased().contains(kw) })
                if !hit { return false }
            }
            return true
        }
    }

    private var chapterGroups: [(chapter: String, items: [AnnotationItem])] {
        var order: [String] = []
        var grouped: [String: [AnnotationItem]] = [:]
        for a in filteredAnnotations {
            let ch = a.chapterTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "默认章节" : a.chapterTitle
            if grouped[ch] == nil { order.append(ch) }
            grouped[ch, default: []].append(a)
        }
        return order.map { ($0, grouped[$0] ?? []) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // 1. 顶部固定导航栏
            HStack {
                Button {
                    appState.selectTab(.books)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 13))
                        Text("返回全部书架")
                            .font(.system(size: 13.5))
                            .lineLimit(1)
                    }
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    .fixedSize(horizontal: true, vertical: true)
                }
                .buttonStyle(.plain)

                Spacer()

                HStack(spacing: 10) {
                    Button {
                        appState.togglePinBook(book.assetId)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isPinned ? "bookmark.fill" : "bookmark")
                                .font(.system(size: 12))
                            Text(isPinned ? "已在重点书单" : "加入重点书单")
                                .font(.system(size: 12, weight: isPinned ? .medium : .regular))
                                .lineLimit(1)
                        }
                        .foregroundStyle(isPinned ? BookEchoTheme.accent(scheme) : BookEchoTheme.textMuted(scheme))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .fixedSize(horizontal: true, vertical: true)
                        .background(
                            isPinned ? BookEchoTheme.accent(scheme).opacity(0.1) : BookEchoTheme.cardBg(scheme),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(isPinned ? BookEchoTheme.accent(scheme).opacity(0.5) : BookEchoTheme.border(scheme), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        appState.openInAppleBooks(book)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.up.right.square")
                                .font(.system(size: 12))
                            Text("在 Apple Books 中阅读")
                                .font(.system(size: 12))
                                .lineLimit(1)
                        }
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .fixedSize(horizontal: true, vertical: true)
                        .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        appState.exportingTarget = .book(book)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 12))
                            Text("导出 Markdown")
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .fixedSize(horizontal: true, vertical: true)
                        .background(BookEchoTheme.accent(scheme), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 32)
            .padding(.top, 32)
            .padding(.bottom, 20)

            Rectangle()
                .fill(BookEchoTheme.border(scheme))
                .frame(height: 1)

            // 2. 正文滚动区
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        bookBanner

                        if !appState.bookAnnotations.isEmpty {
                            filterBar
                        }

                        if isLoadingChapterContent || readingChapterContent != nil {
                            chapterReaderPanel(readingChapterContent)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if let activeCh = appState.activeChapter,
                           !chapterGroups.contains(where: { $0.chapter == activeCh }),
                           !appState.bookAnnotations.isEmpty {
                            emptyChapterCard(chapter: activeCh)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if appState.bookAnnotations.isEmpty {
                            VStack(spacing: 6) {
                                Text("该书暂无划线高亮")
                                    .font(BookEchoTheme.quoteFont(size: 16))
                                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                Text("在 Apple Books 中阅读并添加划线后，将在此自动同步")
                                    .font(.system(size: 12))
                                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 64)
                        } else if chapterGroups.isEmpty {
                            VStack(spacing: 12) {
                                Text("未找到符合当前筛选条件的高亮")
                                    .font(BookEchoTheme.quoteFont(size: 16))
                                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                BookEchoButton(
                                    title: "重置筛选，查看全部",
                                    variant: .primary,
                                    horizontalPadding: 14,
                                    verticalPadding: 6,
                                    cornerRadius: 8,
                                    fontSize: 12
                                ) {
                                    selectedColor = nil
                                    onlyStarred = false
                                    onlyNotes = false
                                    searchKeyword = ""
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 64)
                        } else {
                            let chapterNames = appState.bookChapters.map(\.title)
                            VStack(alignment: .leading, spacing: 36) {
                                ForEach(chapterGroups, id: \.chapter) { group in
                                    VStack(alignment: .leading, spacing: 14) {
                                        HStack(spacing: 8) {
                                            Circle()
                                                .fill(BookEchoTheme.accent(scheme))
                                                .frame(width: 8, height: 8)
                                            Text(group.chapter)
                                                .font(BookEchoTheme.quoteFont(size: 18))
                                                .fontWeight(.bold)
                                                .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                                            Text("(\(group.items.count)条)")
                                                .font(.system(size: 12))
                                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                            Spacer()
                                            if book.epubPath != nil {
                                                Button {
                                                    loadChapterContent(chapterTitle: group.chapter)
                                                } label: {
                                                    HStack(spacing: 5) {
                                                        Image(systemName: "book")
                                                            .font(.system(size: 11.5))
                                                        Text("阅读本章原文")
                                                            .font(.system(size: 11.5))
                                                    }
                                                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 5)
                                                    .background(BookEchoTheme.drawerBg(scheme).opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
                                                }
                                                .buttonStyle(.plain)
                                                .help("展开阅读本章完整 EPUB 原文")
                                            }
                                        }
                                        .id(group.chapter)

                                        ForEach(group.items) { anno in
                                            HighlightCardView(
                                                annotation: anno,
                                                showBookHeader: false,
                                                fixedHeight: false,
                                                chapterSuggestions: chapterNames
                                            )
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(32)
                }
                .onChange(of: appState.activeChapter) { _, newChapter in
                    if let newChapter, !newChapter.isEmpty {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            proxy.scrollTo(newChapter, anchor: .top)
                        }
                    }
                }
            }
        }
        .onChange(of: book.assetId) {
            selectedColor = nil
            onlyStarred = false
            onlyNotes = false
            searchKeyword = ""
            readingChapterContent = nil
            isLoadingChapterContent = false
        }
    }

    private func loadChapterContent(chapterTitle: String) {
        isLoadingChapterContent = true
        readingChapterContent = nil
        Task {
            let res = await appState.requestChapterContentAsync(for: book, chapterTitle: chapterTitle)
            readingChapterContent = res
            isLoadingChapterContent = false
        }
    }

    private var bookBanner: some View {
        HStack(spacing: 24) {
            Color.clear
                .frame(width: 96, height: 128)
                .background(BookEchoTheme.cardBg(scheme))
                .overlay {
                    BookCoverView(book: book)
                }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.08), radius: 4, y: 2)

            VStack(alignment: .leading, spacing: 6) {
                Text(book.title)
                    .font(BookEchoTheme.quoteFont(size: 24))
                    .fontWeight(.bold)
                    .foregroundStyle(BookEchoTheme.textPrimary(scheme))

                Text("\(book.author ?? "未知作者") · \(book.genre ?? "未分类")")
                    .font(.system(size: 13.5))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))

                Text("共精选 \(appState.bookAnnotations.count) 条划线笔记 · 阅读进度 \(progressPercent)%")
                    .font(.system(size: 12))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme).opacity(0.85))
                    .padding(.top, 4)
            }
            Spacer()
        }
        .padding(.bottom, 24)
        .overlay(alignment: .bottom) {
            Rectangle().fill(BookEchoTheme.border(scheme).opacity(0.6)).frame(height: 1)
        }
    }

    private var filterBar: some View {
        BookEchoAdaptiveRowLayout(horizontalSpacing: 12, verticalSpacing: 10, expandTrailingWhenStacked: true) {
            BookEchoFlowLayout(spacing: 8, lineSpacing: 8) {
                Button {
                    selectedColor = nil
                } label: {
                    Text("全部 (\(appState.bookAnnotations.count))")
                        .lineLimit(1)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(selectedColor == nil ? .white : BookEchoTheme.textMuted(scheme))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            selectedColor == nil ? BookEchoTheme.accent(scheme) : BookEchoTheme.drawerBg(scheme),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                        .fixedSize(horizontal: true, vertical: true)
                }
                .buttonStyle(.plain)

                ForEach(usedColors, id: \.config.colorKey) { item in
                    let isSel = selectedColor == item.config.colorKey
                    Button {
                        selectedColor = isSel ? nil : item.config.colorKey
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color(hex: item.config.hexColor))
                                .frame(width: 9, height: 9)
                            Text(item.config.label)
                                .lineLimit(1)
                            Text("(\(item.count))")
                                .lineLimit(1)
                                .opacity(0.7)
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isSel ? BookEchoTheme.textPrimary(scheme) : BookEchoTheme.textMuted(scheme))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(isSel ? BookEchoTheme.sidebarBg(scheme) : BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(isSel ? BookEchoTheme.border(scheme) : Color.clear, lineWidth: 1)
                        )
                        .fixedSize(horizontal: true, vertical: true)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    appState.openSettings(tab: .highlights)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "paintpalette")
                            .font(.system(size: 11.5))
                        Text("编辑语义")
                            .lineLimit(1)
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .fixedSize(horizontal: true, vertical: true)
                }
                .buttonStyle(.plain)
                .help("自定义高亮颜色代表的含义")

                if notesCount > 0 {
                    Button {
                        onlyNotes.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 11.5))
                            Text("有批注 (\(notesCount))")
                                .lineLimit(1)
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(onlyNotes ? .white : BookEchoTheme.textMuted(scheme))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(onlyNotes ? Color.blue : BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                        .fixedSize(horizontal: true, vertical: true)
                    }
                    .buttonStyle(.plain)
                }

                if starredCount > 0 {
                    Button {
                        onlyStarred.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 11.5))
                            Text("星标 (\(starredCount))")
                                .lineLimit(1)
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(onlyStarred ? .white : BookEchoTheme.textMuted(scheme))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(onlyStarred ? Color.orange : BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                        .fixedSize(horizontal: true, vertical: true)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                TextField("在本书中检索句子与想法...", text: $searchKeyword)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .frame(minWidth: 175, idealWidth: 195, maxWidth: .infinity)
                if isAnyFilterActive {
                    Button {
                        selectedColor = nil
                        onlyStarred = false
                        onlyNotes = false
                        searchKeyword = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
        }
        .padding(12)
        .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
    }

    private func emptyChapterCard(chapter: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "book")
                .font(.system(size: 20))
                .foregroundStyle(BookEchoTheme.accent(scheme))
                .frame(width: 44, height: 44)
                .background(BookEchoTheme.drawerBg(scheme), in: Circle())

            Text("《\(chapter)》暂无划线笔记")
                .font(BookEchoTheme.quoteFont(size: 16))
                .fontWeight(.bold)
                .foregroundStyle(BookEchoTheme.textPrimary(scheme))

            Text("你在此章节中尚未留下划线或批注。可直接前往 Apple Books 继续阅读并勾画重点。")
                .font(.system(size: 12))
                .foregroundStyle(BookEchoTheme.textMuted(scheme))

            HStack(spacing: 10) {
                BookEchoButton(
                    title: "在 Apple Books 中阅读本章",
                    systemImage: "arrow.up.right.square",
                    variant: .primary,
                    horizontalPadding: 14,
                    verticalPadding: 7,
                    cornerRadius: 8,
                    fontSize: 12
                ) {
                    appState.openInAppleBooks(book)
                }

                if book.epubPath != nil {
                    BookEchoButton(
                        title: "阅读本章原文",
                        systemImage: "book",
                        variant: .secondary,
                        horizontalPadding: 12,
                        verticalPadding: 7,
                        cornerRadius: 8,
                        fontSize: 12
                    ) {
                        loadChapterContent(chapterTitle: chapter)
                    }
                }

                BookEchoButton(
                    title: "查看全部章节笔记",
                    variant: .subtle,
                    horizontalPadding: 12,
                    verticalPadding: 7,
                    cornerRadius: 8,
                    fontSize: 12
                ) {
                    appState.activeChapter = nil
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 24)
        .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
    }

    private func chapterReaderPanel(_ content: ChapterContentResult?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "book.pages")
                        .foregroundStyle(BookEchoTheme.accent(scheme))
                    Text(content?.chapterTitle ?? "正在加载章节原文...")
                        .font(BookEchoTheme.quoteFont(size: 18))
                        .fontWeight(.bold)
                        .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                    if let content, content.available {
                        Text("（共 \(content.paragraphs.count) 段正文）")
                            .font(.system(size: 12))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    }
                }
                Spacer()
                Button {
                    readingChapterContent = nil
                    isLoadingChapterContent = false
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11))
                        Text("收起原文")
                            .font(.system(size: 12))
                    }
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }

            Rectangle().fill(BookEchoTheme.border(scheme)).frame(height: 1)

            if isLoadingChapterContent {
                BookEchoParagraphSkeleton(caption: "正在从本地 EPUB 解析本章正文段落...", compact: true)
            } else if let content, content.available {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(content.paragraphs.enumerated()), id: \.offset) { _, para in
                            Text(para)
                                .font(BookEchoTheme.quoteFont(size: 15))
                                .lineSpacing(6)
                                .foregroundStyle(BookEchoTheme.textPrimary(scheme).opacity(0.9))
                                .textSelection(.enabled)
                        }
                    }
                }
                .frame(maxHeight: 420)
            } else {
                Text("未能在本地 EPUB 文件中提取到该章节的正文内容（可能书籍尚未下载到本地或受 DRM 保护）。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            }
        }
        .padding(22)
        .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(BookEchoTheme.accent(scheme).opacity(0.4), lineWidth: 1))
    }
}
