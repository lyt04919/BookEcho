import SwiftUI
import BookEchoCore

private enum SearchSortMode: String, CaseIterable {
    case recent = "按时间最新"
    case book = "按书籍聚合"
}

/// 1:1 还原 Electron 版 `GlobalSearchView.tsx`
struct GlobalSearchView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var scheme

    @State private var selectedBookId: String = "all"
    @State private var selectedColor: HighlightColor?
    @State private var onlyNotes = false
    @State private var onlyStarred = false
    @State private var sortMode: SearchSortMode = .recent
    @State private var visibleCount = 30

    private var booksWithNotes: [BookItem] {
        appState.activeBooks.filter { $0.highlightsCount > 0 }
    }

    private var colorCounts: [HighlightColor: Int] {
        var map: [HighlightColor: Int] = [:]
        for a in appState.activeAnnotations {
            map[a.colorKey, default: 0] += 1
        }
        return map
    }

    private var hasActiveFilter: Bool {
        !appState.searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || selectedBookId != "all"
            || selectedColor != nil
            || appState.selectedTag != nil
            || onlyNotes
            || onlyStarred
    }

    private var filteredResults: [AnnotationItem] {
        let kw = appState.searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let raw = appState.activeAnnotations.filter { item in
            if selectedBookId != "all" && item.assetId != selectedBookId { return false }
            if let selectedColor, item.colorKey != selectedColor { return false }
            if let tag = appState.selectedTag, !item.tags.contains(tag) { return false }
            if onlyStarred && !item.isStarred { return false }
            if onlyNotes && (item.note ?? "").isEmpty && item.customNote.isEmpty { return false }
            if !kw.isEmpty {
                return item.selectedText.lowercased().contains(kw)
                    || (item.note ?? "").lowercased().contains(kw)
                    || item.customNote.lowercased().contains(kw)
                    || (item.bookTitle ?? "").lowercased().contains(kw)
                    || item.chapterTitle.lowercased().contains(kw)
                    || item.tags.contains(where: { $0.lowercased().contains(kw) })
            }
            return true
        }
        if sortMode == .book {
            return raw.sorted {
                if $0.assetId != $1.assetId { return $0.assetId < $1.assetId }
                return $0.sortIndex < $1.sortIndex
            }
        }
        return raw.sorted {
            max($0.modificationDateMs, $0.creationDateMs) > max($1.modificationDateMs, $1.creationDateMs)
        }
    }

    private var filterSignature: String {
        "\(appState.searchKeyword)|\(selectedBookId)|\(selectedColor?.rawValue ?? "")|\(appState.selectedTag ?? "")|\(onlyNotes)|\(onlyStarred)|\(sortMode.rawValue)"
    }

    private var bookSelectOptions: [BookEchoSelectOption] {
        var list = [BookEchoSelectOption(value: "all", label: "全部书籍 (\(booksWithNotes.count))")]
        for b in booksWithNotes {
            list.append(BookEchoSelectOption(
                value: b.assetId,
                label: b.title,
                subLabel: b.author,
                count: b.highlightsCount
            ))
        }
        return list
    }

    var body: some View {
        @Bindable var state = appState
        let displayed = hasActiveFilter ? Array(filteredResults.prefix(visibleCount)) : Array(filteredResults.prefix(20))
        let matchedBooksCount = Set(filteredResults.map(\.assetId)).count

        VStack(spacing: 0) {
            // 顶部标题栏
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 24))
                        .foregroundStyle(BookEchoTheme.accent(scheme))
                    Text("全局探索与检索")
                        .font(BookEchoTheme.quoteFont(size: 30))
                        .fontWeight(.bold)
                        .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                }
                HStack(spacing: 4) {
                    Text("跨书检索高亮原句、批注思考、书名章节与标签，支持多维交叉过滤（快捷键")
                    Text("⌘K")
                        .font(.system(size: 11, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 4))
                    Text("）")
                }
                .font(.system(size: 12))
                .foregroundStyle(BookEchoTheme.textMuted(scheme))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 32)
            .padding(.top, 32)
            .padding(.bottom, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // 1. 大尺寸智能搜索框
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        TextField("搜索高亮句子、想法或批注...（支持跨书检索书名、章节与 #标签）", text: $state.searchKeyword)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13.5))
                        if !appState.searchKeyword.isEmpty {
                            Button {
                                appState.searchKeyword = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(BookEchoTheme.border(scheme), lineWidth: 1))

                    // 2. 3 行多维交叉筛选面板
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            HStack(spacing: 4) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 11.5))
                                Text("筛选：")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))

                            BookEchoSelect(
                                selection: $selectedBookId,
                                options: bookSelectOptions,
                                systemImage: "book",
                                searchPlaceholder: "搜索书名...",
                                dropdownWidth: 288
                            )

                            Button {
                                onlyNotes.toggle()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "text.bubble")
                                        .font(.system(size: 11))
                                    Text("有批注/思考")
                                }
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(onlyNotes ? .white : BookEchoTheme.textMuted(scheme))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(onlyNotes ? Color.blue : BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)

                            Button {
                                onlyStarred.toggle()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 11))
                                    Text("星标金句")
                                }
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(onlyStarred ? .white : BookEchoTheme.textMuted(scheme))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(onlyStarred ? Color.orange : BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            HStack(spacing: 2) {
                                ForEach(SearchSortMode.allCases, id: \.self) { mode in
                                    let isSel = sortMode == mode
                                    Button(mode.rawValue) {
                                        sortMode = mode
                                    }
                                    .font(.system(size: 11, weight: isSel ? .medium : .regular))
                                    .foregroundStyle(isSel ? BookEchoTheme.textPrimary(scheme) : BookEchoTheme.textMuted(scheme))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(isSel ? BookEchoTheme.cardBg(scheme) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(3)
                            .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 7))

                            if hasActiveFilter {
                                Button("重置全部") {
                                    resetAll()
                                }
                                .font(.system(size: 11.5))
                                .foregroundStyle(.red)
                                .buttonStyle(.plain)
                            }
                        }

                        Rectangle().fill(BookEchoTheme.border(scheme).opacity(0.5)).frame(height: 1)

                        // 第 2 行：6 色语义胶囊
                        HStack(alignment: .top, spacing: 6) {
                            Text("色彩：")
                                .font(.system(size: 11))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                .padding(.top, 5)
                            BookEchoFlowLayout(spacing: 6, lineSpacing: 6) {
                                ForEach(appState.colorSemantics) { sem in
                                    let isSel = selectedColor == sem.colorKey
                                    let cnt = colorCounts[sem.colorKey] ?? 0
                                    Button {
                                        selectedColor = isSel ? nil : sem.colorKey
                                    } label: {
                                        HStack(spacing: 5) {
                                            Circle()
                                                .fill(Color(hex: sem.hexColor))
                                                .frame(width: 8, height: 8)
                                            Text(sem.label)
                                            Text("(\(cnt))")
                                                .opacity(0.7)
                                                .font(.system(size: 10.5, design: .monospaced))
                                        }
                                        .font(.system(size: 11, weight: isSel ? .medium : .regular))
                                        .foregroundStyle(isSel ? BookEchoTheme.paperBg(scheme) : BookEchoTheme.textMuted(scheme))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(isSel ? BookEchoTheme.textPrimary(scheme) : BookEchoTheme.drawerBg(scheme).opacity(0.75), in: RoundedRectangle(cornerRadius: 7))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        // 第 3 行：全局标签
                        if !appState.activeTags.isEmpty {
                            Rectangle().fill(BookEchoTheme.border(scheme).opacity(0.5)).frame(height: 1)
                            HStack(alignment: .top, spacing: 6) {
                                Text("标签：")
                                    .font(.system(size: 11))
                                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                    .padding(.top, 4)
                                BookEchoFlowLayout(spacing: 6, lineSpacing: 6) {
                                    ForEach(appState.activeTags, id: \.self) { t in
                                        let isSel = appState.selectedTag == t
                                        Button {
                                            appState.selectedTag = isSel ? nil : t
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: "tag")
                                                    .font(.system(size: 9))
                                                Text("#\(t)")
                                            }
                                            .font(.system(size: 11, weight: isSel ? .medium : .regular))
                                            .foregroundStyle(isSel ? .white : BookEchoTheme.textMuted(scheme))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(isSel ? BookEchoTheme.accent(scheme) : BookEchoTheme.drawerBg(scheme).opacity(0.75), in: RoundedRectangle(cornerRadius: 5))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(BookEchoTheme.border(scheme), lineWidth: 1))

                    // 3. 结果统计提示栏
                    Group {
                        if hasActiveFilter {
                            HStack(spacing: 0) {
                                Text("共检索到 ")
                                Text("\(filteredResults.count)")
                                    .fontWeight(.bold)
                                    .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                                Text(" 条匹配记录（分布于 ")
                                Text("\(matchedBooksCount)")
                                    .fontWeight(.bold)
                                    .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                                Text(" 本书中）")
                            }
                        } else {
                            Text("✨ 探索流：最近记录的 \(displayed.count) 条高亮与思考（可输入关键词或点击上方胶囊精确筛选）")
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    .padding(.horizontal, 4)

                    // 4. 结果流
                    if displayed.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 36))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme).opacity(0.4))
                            Text("未找到匹配的高亮或批注")
                                .font(BookEchoTheme.quoteFont(size: 16))
                            Text("尝试更换搜索词，或点击下方按钮重置筛选条件")
                                .font(.system(size: 12))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            if hasActiveFilter {
                                BookEchoButton(
                                    title: "重置所有筛选条件",
                                    variant: .primary,
                                    horizontalPadding: 14,
                                    verticalPadding: 7,
                                    cornerRadius: 8,
                                    fontSize: 12
                                ) {
                                    resetAll()
                                }
                                .padding(.top, 4)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 60)
                        .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
                    } else {
                        LazyVStack(spacing: 18) {
                            ForEach(displayed) { item in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        HStack(spacing: 5) {
                                            Image(systemName: "book")
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(BookEchoTheme.accent(scheme))
                                            Button {
                                                appState.jumpToBook(assetId: item.assetId)
                                            } label: {
                                                Text("《\(item.bookTitle ?? "未知书籍")》")
                                                    .font(BookEchoTheme.quoteFont(size: 12.5))
                                                    .fontWeight(.bold)
                                                    .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                                            }
                                            .buttonStyle(.plain)
                                            Text("· \(item.chapterTitle)")
                                                .font(.system(size: 12))
                                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Button {
                                            appState.jumpToBook(assetId: item.assetId)
                                        } label: {
                                            HStack(spacing: 2) {
                                                Text("定位原书")
                                                Image(systemName: "arrow.up.right")
                                                    .font(.system(size: 10))
                                            }
                                            .font(.system(size: 11))
                                            .foregroundStyle(BookEchoTheme.accent(scheme))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 4)

                                    HighlightCardView(annotation: item, showBookHeader: false)
                                }
                            }
                        }

                        if hasActiveFilter && filteredResults.count > displayed.count {
                            HStack {
                                Spacer()
                                BookEchoButton(
                                    title: "加载更多结果（已显示 \(displayed.count) / \(filteredResults.count) 条）",
                                    variant: .secondary,
                                    horizontalPadding: 16,
                                    verticalPadding: 8,
                                    cornerRadius: 12,
                                    fontSize: 12
                                ) {
                                    visibleCount += 30
                                }
                                Spacer()
                            }
                            .padding(.top, 6)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 32)
                .padding(.bottom, 32)
            }
        }
        .onChange(of: filterSignature) {
            visibleCount = 30
        }
    }

    private func resetAll() {
        appState.searchKeyword = ""
        selectedBookId = "all"
        selectedColor = nil
        appState.selectedTag = nil
        onlyNotes = false
        onlyStarred = false
    }
}

/// 1:1 还原 Electron 版「批注与星标精选」独立汇聚馆
struct StarredNotesView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Image(systemName: "quote.bubble")
                            .font(.system(size: 24))
                            .foregroundStyle(BookEchoTheme.accent(scheme))
                        Text("批注与星标精选")
                            .font(BookEchoTheme.quoteFont(size: 30))
                            .fontWeight(.bold)
                            .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                    }
                    Text("共收录全书库 \(appState.activeStarredAnnotations.count) 条深度思考想法与星标金句")
                        .font(.system(size: 13.5))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                }
                Spacer()
                if !appState.activeStarredAnnotations.isEmpty {
                    Button {
                        appState.exportingTarget = .starredCollection
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 12))
                            Text("导出笔记")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(BookEchoTheme.accent(scheme), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 32)
            .padding(.top, 32)
            .padding(.bottom, 20)

            Rectangle().fill(BookEchoTheme.border(scheme)).frame(height: 1)

            if appState.activeStarredAnnotations.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 38))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme).opacity(0.4))
                    Text("暂无批注与星标")
                        .font(BookEchoTheme.quoteFont(size: 16))
                        .fontWeight(.medium)
                    Text("在书籍高亮上标记 ⭐ 星标或补充二次想法，将自动汇集在此")
                        .font(.system(size: 12))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(appState.activeStarredAnnotations) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                Button {
                                    appState.jumpToBook(assetId: item.assetId)
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "book")
                                            .font(.system(size: 11))
                                            .foregroundStyle(BookEchoTheme.accent(scheme))
                                        Text("《\(item.bookTitle ?? "未知书籍")》 · \(item.chapterTitle)")
                                            .font(BookEchoTheme.quoteFont(size: 12))
                                            .fontWeight(.medium)
                                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                    }
                                }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 4)

                                HighlightCardView(annotation: item, showBookHeader: false)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(32)
                }
            }
        }
    }
}
