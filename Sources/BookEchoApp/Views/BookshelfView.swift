import SwiftUI
import AppKit
import BookEchoCore

enum BookshelfFilter: String, CaseIterable, Identifiable {
    case all = "全部藏书"
    case hasNotes = "有笔记的书"
    case pinned = "重点书单"

    var id: String { rawValue }
}

enum BookshelfSortBy: String, CaseIterable, Identifiable {
    case recent = "最近阅读"
    case highlights = "笔记数量"
    case title = "书名"

    var id: String { rawValue }
}

/// 1:1 还原 Electron 版 `BookshelfView.tsx`
struct BookshelfView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var filterNamespace
    @Namespace private var sortNamespace

    @State private var filterMode: BookshelfFilter = .all
    @State private var sortBy: BookshelfSortBy = .recent
    @State private var showVisibilityModal = false

    private var visibleShelfBooks: [BookItem] {
        let hiddenSet = Set(appState.activeHiddenBookIds)
        return appState.activeBooks.filter { !hiddenSet.contains($0.assetId) }
    }

    private var hiddenCount: Int {
        appState.activeBooks.count - visibleShelfBooks.count
    }

    private var pinnedBooks: [BookItem] {
        let pinnedSet = Set(appState.activePinnedBookIds)
        return visibleShelfBooks.filter { pinnedSet.contains($0.assetId) }
    }

    private var booksWithNotes: [BookItem] {
        visibleShelfBooks.filter { $0.highlightsCount > 0 }
    }

    private var totalHighlights: Int {
        visibleShelfBooks.reduce(0) { $0 + $1.highlightsCount }
    }

    private var sortedBooks: [BookItem] {
        let display: [BookItem]
        switch filterMode {
        case .all: display = visibleShelfBooks
        case .hasNotes: display = booksWithNotes
        case .pinned: display = pinnedBooks
        }

        return display.sorted { a, b in
            switch sortBy {
            case .highlights:
                return a.highlightsCount > b.highlightsCount
            case .title:
                return a.title.localizedCompare(b.title) == .orderedAscending
            case .recent:
                return (a.lastOpenDateMs ?? 0) > (b.lastOpenDateMs ?? 0)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // 1. 顶部固定标题与统计横幅
            VStack(alignment: .leading, spacing: 6) {
                Text("我的书库")
                    .font(BookEchoTheme.quoteFont(size: 30))
                    .fontWeight(.bold)
                    .foregroundStyle(BookEchoTheme.textPrimary(scheme))

                Text(
                    hiddenCount > 0
                        ? "共展示 \(visibleShelfBooks.count) 本书（已隐藏 \(hiddenCount) 本）· 累计 \(totalHighlights) 条高亮与思考"
                        : "共收录 \(appState.activeBooks.count) 本书 · 累计 \(totalHighlights) 条高亮与思考"
                )
                .font(.system(size: 13.5))
                .foregroundStyle(BookEchoTheme.textMuted(scheme))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 32)
            .padding(.top, 32)
            .padding(.bottom, 20)

            Rectangle()
                .fill(BookEchoTheme.border(scheme))
                .frame(height: 1)

            // 2. 可滚动内容区：工具栏 + 书籍网格
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    toolbarBar

                    if sortedBooks.isEmpty {
                        emptyStateView
                    } else {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 180), spacing: 24, alignment: .top)],
                            alignment: .leading,
                            spacing: 24
                        ) {
                            ForEach(sortedBooks) { book in
                                BookshelfCard(
                                    book: book,
                                    isPinned: appState.activePinnedBookIds.contains(book.assetId),
                                    onSelect: { appState.selectBook(book) },
                                    onTogglePin: { appState.togglePinBook(book.assetId) },
                                    onHide: { appState.hideBook(book.assetId) }
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 32)
                .padding(.top, 20)
                .padding(.bottom, 32)
            }
        }
        .sheet(isPresented: $showVisibilityModal) {
            BookshelfVisibilitySheet(
                books: appState.activeBooks,
                hiddenIds: appState.activeHiddenBookIds,
                onSave: { nextIds in
                    appState.updateHiddenBooks(nextIds)
                }
            )
            .preferredColorScheme(appState.themeMode.colorScheme)
        }
    }

    private var toolbarBar: some View {
        BookEchoAdaptiveRowLayout(horizontalSpacing: 12, verticalSpacing: 10, expandTrailingWhenStacked: false) {
            BookEchoFlowLayout(spacing: 8, lineSpacing: 8) {
                // 左侧筛选胶囊组
                HStack(spacing: 2) {
                    filterPill(
                        title: "全部藏书 (\(visibleShelfBooks.count))",
                        icon: "books.vertical",
                        iconColor: nil,
                        isSelected: filterMode == .all
                    ) {
                        filterMode = .all
                    }

                    filterPill(
                        title: "有笔记的书 (\(booksWithNotes.count))",
                        icon: "highlighter",
                        iconColor: .orange,
                        isSelected: filterMode == .hasNotes
                    ) {
                        filterMode = .hasNotes
                    }

                    filterPill(
                        title: "重点书单 (\(pinnedBooks.count))",
                        icon: "bookmark",
                        iconColor: BookEchoTheme.accent(scheme),
                        isSelected: filterMode == .pinned
                    ) {
                        filterMode = .pinned
                    }
                }
                .padding(3)
                .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(BookEchoTheme.border(scheme).opacity(0.7), lineWidth: 1))

                if !appState.activeBooks.isEmpty {
                    Button {
                        showVisibilityModal = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 12))
                            Text(hiddenCount > 0 ? "管理书架 (已隐藏 \(hiddenCount) 本)" : "管理书架")
                                .font(.system(size: 12, weight: hiddenCount > 0 ? .medium : .regular))
                                .lineLimit(1)
                        }
                        .foregroundStyle(hiddenCount > 0 ? BookEchoTheme.accent(scheme) : BookEchoTheme.textMuted(scheme))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .fixedSize(horizontal: true, vertical: true)
                        .background(
                            hiddenCount > 0 ? BookEchoTheme.accent(scheme).opacity(0.1) : BookEchoTheme.cardBg(scheme),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(hiddenCount > 0 ? BookEchoTheme.accent(scheme).opacity(0.5) : BookEchoTheme.border(scheme), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            // 右侧排序切换
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 11.5))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                Text("排序方式:")
                    .font(.system(size: 12))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: true)

                ForEach(BookshelfSortBy.allCases) { option in
                    let isSelected = sortBy == option
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
                            sortBy = option
                        }
                    } label: {
                        Text(option.rawValue)
                            .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                            .lineLimit(1)
                            .foregroundStyle(isSelected ? BookEchoTheme.textPrimary(scheme) : BookEchoTheme.textMuted(scheme))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .fixedSize(horizontal: true, vertical: true)
                            .background {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(BookEchoTheme.cardBg(scheme))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6)
                                                .stroke(BookEchoTheme.border(scheme).opacity(0.7), lineWidth: 1)
                                        )
                                        .shadow(color: Color.black.opacity(0.05), radius: 2, y: 1)
                                        .matchedGeometryEffect(id: "bookshelfSortSlider", in: sortNamespace)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func filterPill(
        title: String,
        icon: String,
        iconColor: Color?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
                action()
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11.5))
                    .foregroundStyle(iconColor ?? (isSelected ? BookEchoTheme.textPrimary(scheme) : BookEchoTheme.textMuted(scheme)))
                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? BookEchoTheme.textPrimary(scheme) : BookEchoTheme.textMuted(scheme))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .fixedSize(horizontal: true, vertical: true)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(BookEchoTheme.cardBg(scheme))
                        .shadow(color: Color.black.opacity(0.05), radius: 1.5, y: 1)
                        .matchedGeometryEffect(id: "bookshelfFilterSlider", in: filterNamespace)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var emptyStateView: some View {
        VStack(spacing: 10) {
            Image(systemName: "book")
                .font(.system(size: 42))
                .foregroundStyle(BookEchoTheme.textMuted(scheme).opacity(0.4))
                .padding(.bottom, 4)

            Text(
                filterMode == .hasNotes ? "暂无包含笔记的书籍" :
                filterMode == .pinned ? "重点书单暂无书籍" :
                (!appState.activeBooks.isEmpty && visibleShelfBooks.isEmpty) ? "当前已隐藏全部藏书" : "暂无书籍"
            )
            .font(BookEchoTheme.quoteFont(size: 16))
            .fontWeight(.medium)
            .foregroundStyle(BookEchoTheme.textPrimary(scheme))

            Text(
                filterMode == .hasNotes ? "可切换回“全部藏书”查看所有书籍" :
                filterMode == .pinned ? "可点击书籍封面右上角书签加入重点书单" :
                (!appState.activeBooks.isEmpty && visibleShelfBooks.isEmpty) ? "点击下方按钮重新挑选需要在书架中展示的书籍" :
                "请在 Apple Books 中阅读并添加高亮，或先进入体验模式预览"
            )
            .font(.system(size: 12))
            .foregroundStyle(BookEchoTheme.textMuted(scheme))

            if filterMode == .hasNotes || filterMode == .pinned {
                BookEchoButton(
                    title: "查看全部藏书 (\(visibleShelfBooks.count))",
                    variant: .primary,
                    horizontalPadding: 14,
                    verticalPadding: 7,
                    cornerRadius: 8,
                    fontSize: 12
                ) {
                    filterMode = .all
                }
                .padding(.top, 6)
            } else if !appState.activeBooks.isEmpty && visibleShelfBooks.isEmpty {
                BookEchoButton(
                    title: "选择要展示的书籍",
                    variant: .primary,
                    horizontalPadding: 14,
                    verticalPadding: 7,
                    cornerRadius: 8,
                    fontSize: 12
                ) {
                    showVisibilityModal = true
                }
                .padding(.top, 6)
            } else if appState.activeBooks.isEmpty && !appState.isDemoMode {
                BookEchoButton(
                    title: "体验测试数据",
                    variant: .primary,
                    horizontalPadding: 14,
                    verticalPadding: 7,
                    cornerRadius: 8,
                    fontSize: 12
                ) {
                    appState.toggleDemoMode()
                }
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 90)
    }
}

/// 单张书籍卡片：3:4 封面 + 左上隐藏 + 右上书签 + 右下高亮数 + 底部进度条 + 日期与百分比
private struct BookshelfCard: View {
    @Environment(\.colorScheme) private var scheme
    let book: BookItem
    let isPinned: Bool
    let onSelect: () -> Void
    let onTogglePin: () -> Void
    let onHide: () -> Void

    @State private var isHovered = false

    private var progressPercent: Int {
        guard book.readingProgress > 0 else { return 0 }
        let raw = book.readingProgress <= 1 ? book.readingProgress * 100 : book.readingProgress
        return min(100, Int(raw.rounded()))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 3:4 封面拟真区域（使用 Color.clear 锁定严格 3:4 比例，防止宽图/方图撑破网格）
            Color.clear
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .background(BookEchoTheme.drawerBg(scheme))
                .overlay {
                    BookCoverView(book: book)
                }
                .clipped()
                .overlay(alignment: .topLeading) {
                    if isHovered {
                        Button {
                            onHide()
                        } label: {
                            Image(systemName: "eye.slash")
                                .font(.system(size: 11))
                                .foregroundStyle(.white)
                                .padding(6)
                                .background(Color.black.opacity(0.55), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .padding(8)
                        .help("从书架中隐藏")
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isPinned || isHovered {
                        Button {
                            onTogglePin()
                        } label: {
                            Image(systemName: isPinned ? "bookmark.fill" : "bookmark")
                                .font(.system(size: 11))
                                .foregroundStyle(.white)
                                .padding(6)
                                .background(
                                    isPinned ? BookEchoTheme.accent(scheme) : Color.black.opacity(0.55),
                                    in: Circle()
                                )
                        }
                        .buttonStyle(.plain)
                        .padding(8)
                        .help(isPinned ? "从重点书单移出" : "加入重点书单")
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    HStack(spacing: 4) {
                        Image(systemName: "highlighter")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                        Text("\(book.highlightsCount)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 5))
                    .padding(8)
                }
                .overlay(alignment: .bottom) {
                    if progressPercent > 0 {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(Color.black.opacity(0.2))
                                Rectangle()
                                    .fill(BookEchoTheme.accent(scheme))
                                    .frame(width: geo.size.width * CGFloat(progressPercent) / 100.0)
                            }
                        }
                        .frame(height: 4)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(
                            isHovered ? BookEchoTheme.accent(scheme).opacity(0.4) : BookEchoTheme.border(scheme).opacity(0.6),
                            lineWidth: 1
                        )
                )
                .padding(.bottom, 12)

            // 书籍信息
            Text(book.title)
                .font(BookEchoTheme.quoteFont(size: 14))
                .fontWeight(.bold)
                .foregroundStyle(isHovered ? BookEchoTheme.accent(scheme) : BookEchoTheme.textPrimary(scheme))
                .lineLimit(1)

            Text(book.author ?? "未知作者")
                .font(.system(size: 12))
                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                .lineLimit(1)
                .padding(.top, 2)

            Rectangle()
                .fill(BookEchoTheme.border(scheme).opacity(0.45))
                .frame(height: 1)
                .padding(.vertical, 8)

            HStack {
                if let ms = book.lastOpenDateMs {
                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                            .font(.system(size: 10.5))
                        Text(Self.formatDate(ms))
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(BookEchoTheme.textMuted(scheme).opacity(0.85))
                } else {
                    Text(" ")
                        .font(.system(size: 11))
                }
                Spacer()
                if progressPercent > 0 {
                    Text("\(progressPercent)%")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(
                    isHovered ? BookEchoTheme.accent(scheme).opacity(0.4) : BookEchoTheme.border(scheme),
                    lineWidth: 1
                )
        )
        .shadow(color: isHovered ? Color.black.opacity(scheme == .dark ? 0.35 : 0.08) : .clear, radius: 8, y: 3)
        .offset(y: isHovered ? -3 : 0)
        .animation(.easeOut(duration: 0.16), value: isHovered)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(perform: onSelect)
    }

    private static func formatDate(_ ms: Int64) -> String {
        let date = Date(timeIntervalSince1970: Double(ms) / 1000.0)
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy/M/d"
        return f.string(from: date)
    }
}

/// 通用封面渲染组件（支持 Base64 Data URI / 文件路径 / 书卷占位封面）
struct BookCoverView: View {
    @Environment(\.colorScheme) private var scheme
    let book: BookItem

    var body: some View {
        if let coverUrl = book.coverUrl, let nsImage = decodeCoverImage(from: coverUrl) {
            Image(nsImage: nsImage)
                .resizable()
                .scaledToFill()
        } else {
            VStack(spacing: 8) {
                Image(systemName: "book")
                    .font(.system(size: 28))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme).opacity(0.55))
                Text(book.title)
                    .font(BookEchoTheme.quoteFont(size: 12.5))
                    .fontWeight(.semibold)
                    .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(BookEchoTheme.drawerBg(scheme))
        }
    }

    private func decodeCoverImage(from source: String) -> NSImage? {
        if source.hasPrefix("data:"), let comma = source.range(of: ",") {
            let b64 = String(source[comma.upperBound...])
            if let data = Data(base64Encoded: b64) {
                return NSImage(data: data)
            }
        }
        if FileManager.default.fileExists(atPath: source) {
            return NSImage(contentsOfFile: source)
        }
        return nil
    }
}

/// 1:1 还原 Electron 版 `BookshelfVisibilityModal.tsx`
private struct BookshelfVisibilitySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    private enum StatusFilter: String, CaseIterable {
        case all = "全部"
        case visible = "展示中"
        case hidden = "已隐藏"
    }

    let books: [BookItem]
    @State private var hiddenSet: Set<String>
    @State private var searchKeyword = ""
    @State private var statusFilter: StatusFilter = .all
    let onSave: ([String]) -> Void

    init(books: [BookItem], hiddenIds: [String], onSave: @escaping ([String]) -> Void) {
        self.books = books.sorted {
            if $0.highlightsCount != $1.highlightsCount {
                return $0.highlightsCount > $1.highlightsCount
            }
            return ($0.lastOpenDateMs ?? 0) > ($1.lastOpenDateMs ?? 0)
        }
        self._hiddenSet = State(initialValue: Set(hiddenIds))
        self.onSave = onSave
    }

    private var visibleCount: Int {
        books.filter { !hiddenSet.contains($0.assetId) }.count
    }

    private var hiddenCount: Int {
        books.count - visibleCount
    }

    private var filteredBooks: [BookItem] {
        let kw = searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return books.filter { b in
            let isHidden = hiddenSet.contains(b.assetId)
            if statusFilter == .visible && isHidden { return false }
            if statusFilter == .hidden && !isHidden { return false }
            if !kw.isEmpty {
                return b.title.lowercased().contains(kw) || (b.author ?? "").lowercased().contains(kw)
            }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // 头部标题
            HStack {
                HStack(spacing: 10) {
                    Image(systemName: "eye")
                        .font(.system(size: 15))
                        .foregroundStyle(BookEchoTheme.accent(scheme))
                        .frame(width: 32, height: 32)
                        .background(BookEchoTheme.accent(scheme).opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("管理书架展示书籍")
                            .font(BookEchoTheme.quoteFont(size: 16))
                            .fontWeight(.bold)
                        Text("自由勾选需要在书架中显示的藏书（隐藏仅作用于展示，不会删除原有笔记与书籍）")
                            .font(.system(size: 11.5))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    }
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .padding(5)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .background(BookEchoTheme.sidebarBg(scheme).opacity(0.5))

            Rectangle().fill(BookEchoTheme.border(scheme)).frame(height: 1)

            // 过滤与快捷批处理栏
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        TextField("搜索书名或作者...", text: $searchKeyword)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                        if !searchKeyword.isEmpty {
                            Button { searchKeyword = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(BookEchoTheme.border(scheme), lineWidth: 1))

                    HStack(spacing: 2) {
                        statusPill(.all, label: "全部 (\(books.count))")
                        statusPill(.visible, label: "展示中 (\(visibleCount))")
                        statusPill(.hidden, label: "已隐藏 (\(hiddenCount))")
                    }
                    .padding(3)
                    .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(BookEchoTheme.border(scheme).opacity(0.7), lineWidth: 1))
                }

                HStack(spacing: 8) {
                    Text("快捷挑选：")
                        .font(.system(size: 11))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))

                    quickButton(title: "全部展示", icon: "checkmark.square", iconColor: Color(hex: "#10B981")) {
                        hiddenSet.removeAll()
                    }
                    quickButton(title: "仅保留有笔记的书", icon: "sparkles", iconColor: .orange) {
                        hiddenSet = Set(books.filter { $0.highlightsCount <= 0 }.map(\.assetId))
                    }
                    quickButton(title: "清空勾选（逐本自选）", icon: "square", iconColor: BookEchoTheme.textMuted(scheme)) {
                        hiddenSet = Set(books.map(\.assetId))
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(BookEchoTheme.paperBg(scheme).opacity(0.6))

            Rectangle().fill(BookEchoTheme.border(scheme)).frame(height: 1)

            // 书籍复选清单
            ScrollView {
                LazyVStack(spacing: 8) {
                    if filteredBooks.isEmpty {
                        Text("没有符合筛选条件的书籍")
                            .font(.system(size: 12))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            .padding(.vertical, 48)
                    } else {
                        ForEach(filteredBooks) { book in
                            let isVisible = !hiddenSet.contains(book.assetId)
                            VisibilityBookRow(book: book, isVisible: isVisible) {
                                if isVisible { hiddenSet.insert(book.assetId) }
                                else { hiddenSet.remove(book.assetId) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }

            Rectangle().fill(BookEchoTheme.border(scheme)).frame(height: 1)

            // 底部汇总保存栏
            HStack {
                HStack(spacing: 0) {
                    Text("书架将展示 ")
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    Text("\(visibleCount)")
                        .fontWeight(.bold)
                        .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                    Text(" / \(books.count) 本书籍\(hiddenCount > 0 ? "（隐藏 \(hiddenCount) 本）" : "")")
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                }
                .font(.system(size: 12))

                Spacer()

                HStack(spacing: 8) {
                    Button {
                        dismiss()
                    } label: {
                        Text("取消")
                            .font(.system(size: 12))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    BookEchoButton(
                        title: "保存设置",
                        systemImage: "checkmark",
                        variant: .primary,
                        horizontalPadding: 16,
                        verticalPadding: 7,
                        cornerRadius: 8,
                        fontSize: 12
                    ) {
                        onSave(Array(hiddenSet))
                        dismiss()
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .background(BookEchoTheme.sidebarBg(scheme).opacity(0.2))
        }
        .frame(width: 672, height: 580)
        .background(BookEchoTheme.cardBg(scheme))
    }

    private func statusPill(_ filter: StatusFilter, label: String) -> some View {
        let isSel = statusFilter == filter
        return Button(label) {
            statusFilter = filter
        }
        .font(.system(size: 11.5, weight: isSel ? .medium : .regular))
        .foregroundStyle(isSel ? BookEchoTheme.textPrimary(scheme) : BookEchoTheme.textMuted(scheme))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(isSel ? BookEchoTheme.cardBg(scheme) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        .buttonStyle(.plain)
    }

    private func quickButton(title: String, icon: String, iconColor: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundStyle(iconColor)
                Text(title)
                    .font(.system(size: 11.5))
                    .foregroundStyle(BookEchoTheme.textPrimary(scheme))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// 书架展示管理弹窗中的单行书籍项（1:1 对齐 `BookshelfVisibilityModal.tsx` 图二样式）
private struct VisibilityBookRow: View {
    @Environment(\.colorScheme) private var scheme
    let book: BookItem
    let isVisible: Bool
    let onToggle: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 12) {
                // 1. 复选状态方块 (w-5 h-5 rounded-md)
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isVisible ? BookEchoTheme.accent(scheme) : BookEchoTheme.cardBg(scheme))
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isVisible ? BookEchoTheme.accent(scheme) : BookEchoTheme.border(scheme), lineWidth: 1)
                    if isVisible {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 20, height: 20)

                // 2. 封面缩略图 (w-8 h-11 -> 32x44pt, rounded 4pt)
                Color.clear
                    .frame(width: 32, height: 44)
                    .background(BookEchoTheme.drawerBg(scheme))
                    .overlay {
                        if let coverUrl = book.coverUrl, !coverUrl.isEmpty {
                            BookCoverView(book: book)
                        } else {
                            Image(systemName: "book")
                                .font(.system(size: 14))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme).opacity(0.6))
                        }
                    }
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(BookEchoTheme.border(scheme).opacity(0.6), lineWidth: 1)
                    )

                // 3. 书名与作者
                VStack(alignment: .leading, spacing: 2) {
                    Text(book.title)
                        .font(BookEchoTheme.quoteFont(size: 13.5))
                        .fontWeight(.semibold)
                        .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                        .lineLimit(1)
                    Text(book.author ?? "未知作者")
                        .font(.system(size: 11))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                // 4. 右侧笔记数胶囊（仅 >0 时显示）与显隐状态徽章
                HStack(spacing: 8) {
                    if book.highlightsCount > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: "highlighter")
                                .font(.system(size: 10.5))
                            Text("\(book.highlightsCount)")
                                .font(.system(size: 11, design: .monospaced))
                        }
                        .foregroundStyle(scheme == .dark ? Color(hex: "#FCD34D") : Color(hex: "#B45309"))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color(hex: "#F59E0B").opacity(0.12), in: Capsule())
                    }

                    HStack(spacing: 4) {
                        Image(systemName: isVisible ? "eye" : "eye.slash")
                            .font(.system(size: 10.5))
                        Text(isVisible ? "显示" : "隐藏")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(
                        isVisible
                            ? (scheme == .dark ? Color(hex: "#34D399") : Color(hex: "#059669"))
                            : BookEchoTheme.textMuted(scheme)
                    )
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        isVisible
                            ? Color(hex: "#10B981").opacity(0.12)
                            : BookEchoTheme.textPrimary(scheme).opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 5)
                    )
                }
            }
            .padding(10)
            .background(
                isVisible
                    ? BookEchoTheme.accent(scheme).opacity(0.05)
                    : BookEchoTheme.drawerBg(scheme).opacity(0.4),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        isVisible
                            ? (isHovered ? BookEchoTheme.accent(scheme) : BookEchoTheme.accent(scheme).opacity(0.4))
                            : BookEchoTheme.border(scheme).opacity(0.6),
                        lineWidth: 1
                    )
            )
            .opacity(isVisible || isHovered ? 1.0 : 0.65)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
