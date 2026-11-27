import SwiftUI
import AppKit
import BookEchoCore

private enum ResonanceViewMode: String, CaseIterable, Identifiable {
    case topicClusters = "按标签分组"
    case globalStream = "全部平铺"
    case bookClusters = "按书籍分组"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .topicClusters: return "rectangle.split.3x1"
        case .globalStream: return "square.grid.2x2"
        case .bookClusters: return "books.vertical"
        }
    }

    var helpText: String {
        switch self {
        case .topicClusters: return "按自定义 #标签 主题分组聚合跨书笔记"
        case .globalStream: return "全部高亮卡片网格平铺，悬停标签可高亮关联卡片"
        case .bookClusters: return "按书籍分组展示划线"
        }
    }
}

private enum FocusedNodeType {
    case tag
    case book
    case highlight

    var badgeTitle: String {
        switch self {
        case .tag: return "标签网络中心"
        case .book: return "书籍星系核心"
        case .highlight: return "高亮网络节点"
        }
    }
}

private struct FocusedNodeInfo {
    let type: FocusedNodeType
    let label: String
    let subLabel: String?
    let annotations: [AnnotationItem]
    let book: BookItem?
}

/// 1:1 还原 Electron 版 `KnowledgeGraphView.tsx`
struct KnowledgeGraphView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var viewModeNamespace

    @State private var viewMode: ResonanceViewMode = .topicClusters
    @State private var selectedTagFilter: String = "all"
    @State private var selectedBookFilter: String = "all"
    @State private var searchKeyword: String = ""
    @State private var onlyConnected = false
    @State private var hoveredTag: String? = nil
    @State private var focusedNodeId: String? = nil

    @State private var newTagName = ""
    @State private var editingTag: String? = nil
    @State private var editingValue = ""
    @State private var pendingDeleteTag: String? = nil
    @State private var isCopiedGlobal = false
    @State private var isCopiedDrawer = false
    @State private var copiedTopicTag: String? = nil
    @State private var tagFormNotice: String? = nil

    private var bookMap: [String: BookItem] {
        Dictionary(uniqueKeysWithValues: appState.activeBooks.map { ($0.assetId, $0) })
    }

    private var tagStats: [String: (count: Int, bookIds: Set<String>)] {
        var map: [String: (count: Int, bookIds: Set<String>)] = [:]
        for a in appState.activeAnnotations {
            for t in a.tags {
                var cur = map[t] ?? (0, [])
                cur.count += 1
                cur.bookIds.insert(a.assetId)
                map[t] = cur
            }
        }
        return map
    }

    private var connectedUuids: Set<String> {
        var set = Set<String>()
        for a in appState.activeAnnotations {
            if a.tags.contains(where: { (tagStats[$0]?.bookIds.count ?? 0) > 1 }) {
                set.insert(a.uuid)
            }
        }
        return set
    }

    private var activeTags: [String] {
        appState.activeTags.sorted {
            let c1 = tagStats[$0]?.count ?? 0
            let c2 = tagStats[$1]?.count ?? 0
            if c1 != c2 { return c1 > c2 }
            return $0 < $1
        }
    }

    private var filteredAnnotations: [AnnotationItem] {
        let kw = searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return appState.activeAnnotations.filter { a in
            if selectedBookFilter != "all" && a.assetId != selectedBookFilter { return false }
            if selectedTagFilter != "all" && !a.tags.contains(selectedTagFilter) { return false }
            if onlyConnected && !connectedUuids.contains(a.uuid) { return false }
            if !kw.isEmpty {
                return a.selectedText.lowercased().contains(kw)
                    || (a.note ?? "").lowercased().contains(kw)
                    || a.customNote.lowercased().contains(kw)
                    || (a.bookTitle ?? "").lowercased().contains(kw)
                    || a.tags.contains(where: { $0.lowercased().contains(kw) })
            }
            return true
        }
    }

    private var focusedNodeInfo: FocusedNodeInfo? {
        guard let focusedNodeId else { return nil }
        if focusedNodeId.hasPrefix("tag:") {
            let tag = String(focusedNodeId.dropFirst(4))
            let annos = appState.activeAnnotations.filter { $0.tags.contains(tag) }
            return FocusedNodeInfo(
                type: .tag,
                label: "#\(tag)",
                subLabel: "汇聚 \(annos.count) 条同主题思考",
                annotations: annos,
                book: nil
            )
        } else if focusedNodeId.hasPrefix("book:") {
            let assetId = String(focusedNodeId.dropFirst(5))
            let book = bookMap[assetId]
            let annos = appState.activeAnnotations.filter { $0.assetId == assetId }
            return FocusedNodeInfo(
                type: .book,
                label: "《\(book?.title ?? "未知书籍")》",
                subLabel: "全书精选 \(annos.count) 条划线",
                annotations: annos,
                book: book
            )
        } else if focusedNodeId.hasPrefix("anno:") {
            let uuid = String(focusedNodeId.dropFirst(5))
            guard let target = appState.activeAnnotations.first(where: { $0.uuid == uuid }) else { return nil }
            let targetTags = Set(target.tags)
            let annos = appState.activeAnnotations.filter {
                $0.uuid == uuid || $0.tags.contains(where: { targetTags.contains($0) })
            }
            let preview = target.selectedText.count > 20
                ? String(target.selectedText.prefix(20)) + "..."
                : target.selectedText
            return FocusedNodeInfo(
                type: .highlight,
                label: preview,
                subLabel: "与 \(max(0, annos.count - 1)) 条跨书划线具有共同标签",
                annotations: annos,
                book: nil
            )
        }
        return nil
    }

    private var gridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 320, maximum: 500), spacing: 16, alignment: .top)]
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            VStack(spacing: 0) {
                headerSection
                gravityFieldBar
                mainContentScroll
            }
            .background(BookEchoTheme.paperBg(scheme))

            if let info = focusedNodeInfo {
                GraphFocusDrawer(
                    info: info,
                    bookMap: bookMap,
                    isCopied: isCopiedDrawer,
                    onSelectBook: { appState.selectBook($0) },
                    onOpenInGraph: { focusedNodeId = "anno:\($0.uuid)" },
                    onCopyCluster: {
                        let tagName = info.type == .tag ? String(info.label.dropFirst()) : nil
                        copyClusterMarkdown(
                            targetTag: tagName,
                            overrideAnnotations: info.annotations,
                            overrideTitle: info.label,
                            fromDrawer: true
                        )
                    },
                    onClose: {
                        focusedNodeId = nil
                        appState.focusedGraphNodeId = nil
                    }
                )
                .transition(.move(edge: .trailing))
            }
        }
        .animation(.easeOut(duration: 0.2), value: focusedNodeId != nil)
        .onAppear {
            if let tag = appState.selectedTag {
                selectedTagFilter = tag
            }
            if let focused = appState.focusedGraphNodeId {
                focusedNodeId = focused
            }
        }
        .onChange(of: appState.selectedTag) { _, newTag in
            selectedTagFilter = newTag ?? "all"
        }
        .onChange(of: appState.focusedGraphNodeId) { _, newFocused in
            focusedNodeId = newFocused
        }
    }

    // MARK: - 1. 顶部 Header 与控制栏
    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 18))
                        .foregroundStyle(BookEchoTheme.accent(scheme))
                        .padding(8)
                        .background(BookEchoTheme.accent(scheme).opacity(0.1), in: RoundedRectangle(cornerRadius: 12))

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text("知识网络图谱")
                                .font(BookEchoTheme.quoteFont(size: 18))
                                .fontWeight(.bold)
                                .foregroundStyle(BookEchoTheme.textPrimary(scheme))

                            Text("\(activeTags.count) 标签枢纽 · \(connectedUuids.count) 读书高亮节点互联")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(BookEchoTheme.drawerBg(scheme), in: Capsule())
                        }
                        Text("同标签高亮自动在网络中聚簇互联，探索跨越书本边界的思想脉络")
                            .font(.system(size: 11.5))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    }
                }

                Spacer()

                HStack(spacing: 8) {
                    HStack(spacing: 2) {
                        ForEach(ResonanceViewMode.allCases) { mode in
                            let isSelected = viewMode == mode
                            Button {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
                                    viewMode = mode
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: mode.systemImage)
                                        .font(.system(size: 11.5))
                                    Text(mode.rawValue)
                                        .font(.system(size: 12, weight: .medium))
                                }
                                .foregroundStyle(isSelected ? .white : BookEchoTheme.textMuted(scheme))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background {
                                    if isSelected {
                                        RoundedRectangle(cornerRadius: 6)
                                            .fill(BookEchoTheme.accent(scheme))
                                            .shadow(color: Color.black.opacity(0.06), radius: 1.5, y: 1)
                                            .matchedGeometryEffect(id: "graphViewModeSlider", in: viewModeNamespace)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .help(mode.helpText)
                        }
                    }
                    .padding(2)
                    .background(BookEchoTheme.sidebarBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(BookEchoTheme.border(scheme), lineWidth: 1))

                    BookEchoButton(
                        title: isCopiedGlobal ? "已复制全网" : "导出 Markdown",
                        systemImage: isCopiedGlobal ? "checkmark" : "doc.on.doc",
                        iconColor: isCopiedGlobal ? Color(hex: "#10B981") : nil,
                        variant: .secondary,
                        horizontalPadding: 12,
                        verticalPadding: 6,
                        cornerRadius: 8,
                        fontSize: 12
                    ) {
                        copyClusterMarkdown()
                    }
                    .help("一键复制当前筛选的所有高亮为 Markdown")
                }
            }

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 11.5))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    TextField("搜索网络节点...", text: $searchKeyword)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                    if !searchKeyword.isEmpty {
                        Button {
                            searchKeyword = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(width: 176)
                .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(BookEchoTheme.border(scheme), lineWidth: 1))

                BookEchoSelect(
                    selection: $selectedTagFilter,
                    options: tagSelectOptions,
                    systemImage: "tag",
                    searchPlaceholder: "搜索标签...",
                    dropdownWidth: 224
                )

                BookEchoSelect(
                    selection: $selectedBookFilter,
                    options: bookSelectOptions,
                    systemImage: "book",
                    searchPlaceholder: "搜索书名...",
                    dropdownWidth: 288
                )

                Button {
                    onlyConnected.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "point.3.connected.trianglepath.dotted")
                            .font(.system(size: 11.5))
                        Text("仅看连接")
                            .font(.system(size: 12, weight: onlyConnected ? .medium : .regular))
                    }
                    .foregroundStyle(onlyConnected ? BookEchoTheme.accent(scheme) : BookEchoTheme.textMuted(scheme))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        onlyConnected ? BookEchoTheme.accent(scheme).opacity(0.1) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(
                                onlyConnected ? BookEchoTheme.accent(scheme).opacity(0.6) : BookEchoTheme.border(scheme),
                                lineWidth: 1
                            )
                    )
                }
                .buttonStyle(.plain)
                .help("仅展示在多本书中打上相同标签产生共鸣的划线")

                Spacer()

                if let hoveredTag {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12))
                        Text("正在高亮 #\(hoveredTag) 相关的全网思考")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(BookEchoTheme.accent(scheme))
                }
            }
        }
        .padding(.top, 28)
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
        .background(BookEchoTheme.cardBg(scheme).opacity(0.92))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(BookEchoTheme.border(scheme).opacity(0.8))
                .frame(height: 1)
        }
    }

    private var tagSelectOptions: [BookEchoSelectOption] {
        var list = [BookEchoSelectOption(value: "all", label: "全部标签星团 (\(activeTags.count))")]
        for t in activeTags {
            list.append(BookEchoSelectOption(value: t, label: "#\(t)", count: tagStats[t]?.count ?? 0))
        }
        return list
    }

    private var bookSelectOptions: [BookEchoSelectOption] {
        var list = [BookEchoSelectOption(value: "all", label: "全书库范围 (\(appState.activeBooks.count))")]
        for b in appState.activeBooks {
            list.append(BookEchoSelectOption(
                value: b.assetId,
                label: b.title,
                subLabel: b.author,
                count: b.highlightsCount > 0 ? b.highlightsCount : nil
            ))
        }
        return list
    }

    // MARK: - 2. 思想引力场横条
    private var gravityFieldBar: some View {
        HStack(alignment: .center, spacing: 12) {
            BookEchoFlowLayout(spacing: 8, lineSpacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "tag")
                        .font(.system(size: 11.5))
                        .foregroundStyle(BookEchoTheme.accent(scheme))
                    Text("思想引力场 (\(activeTags.count))：")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                }
                .padding(.vertical, 4)

                if activeTags.isEmpty {
                    Text("暂无标签，在右侧输入框创建你的第一个主题标签 →")
                        .font(.system(size: 11.5))
                        .italic()
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .padding(.vertical, 3)
                } else {
                    ForEach(activeTags, id: \.self) { tag in
                        GravityTagChip(
                            tag: tag,
                            stat: tagStats[tag],
                            isSelected: selectedTagFilter == tag,
                            isHovered: hoveredTag == tag,
                            isEditing: editingTag == tag,
                            isPendingDelete: pendingDeleteTag == tag,
                            editingValue: $editingValue,
                            onSelect: {
                                selectedTagFilter = (selectedTagFilter == tag) ? "all" : tag
                            },
                            onHoverChanged: { inside in
                                hoveredTag = inside ? tag : (hoveredTag == tag ? nil : hoveredTag)
                            },
                            onStartRename: {
                                editingTag = tag
                                editingValue = tag
                            },
                            onCommitRename: { commitRename(tag) },
                            onCancelRename: {
                                editingTag = nil
                                editingValue = ""
                            },
                            onRequestDelete: { triggerDeleteTag(tag) },
                            onCancelDelete: { pendingDeleteTag = nil }
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // 右侧一体化新建标签输入组件
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 4) {
                    HStack(spacing: 4) {
                        Text("#")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        TextField("新建标签...", text: $newTagName)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                            .frame(width: 108)
                            .onSubmit { createTag() }
                    }
                    .padding(.leading, 8)
                    .padding(.trailing, 4)

                    let canCreate = !newTagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Button {
                        createTag()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: 10.5, weight: .bold))
                            Text("新建")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(BookEchoTheme.accent(scheme), in: RoundedRectangle(cornerRadius: 8))
                        .opacity(canCreate ? 1.0 : 0.4)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canCreate)
                }
                .padding(4)
                .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.04), radius: 2, y: 1)

                if let tagFormNotice {
                    Text(tagFormNotice)
                        .font(.system(size: 10.5))
                        .foregroundStyle(BookEchoTheme.accent(scheme))
                        .padding(.trailing, 4)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(BookEchoTheme.sidebarBg(scheme).opacity(0.5))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(BookEchoTheme.border(scheme).opacity(0.6))
                .frame(height: 1)
        }
    }

    // MARK: - 3. 主体卡片展区
    private var mainContentScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if filteredAnnotations.isEmpty {
                    emptyFilteredState
                } else {
                    switch viewMode {
                    case .topicClusters:
                        topicClustersContent
                    case .bookClusters:
                        bookClustersContent
                    case .globalStream:
                        globalStreamContent
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var emptyFilteredState: some View {
        VStack(spacing: 12) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 24))
                .foregroundStyle(BookEchoTheme.accent(scheme))
                .frame(width: 48, height: 48)
                .background(BookEchoTheme.accent(scheme).opacity(0.1), in: RoundedRectangle(cornerRadius: 14))

            Text("未找到符合条件的网络连接")
                .font(BookEchoTheme.quoteFont(size: 16))
                .fontWeight(.bold)
                .foregroundStyle(BookEchoTheme.textPrimary(scheme))

            Text("尝试清除筛选条件，或为划线添加标签以在不同书籍之间建立思想桥梁")
                .font(.system(size: 12))
                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            BookEchoButton(
                title: "重置所有筛选",
                variant: .primary,
                horizontalPadding: 14,
                verticalPadding: 7,
                cornerRadius: 8,
                fontSize: 12
            ) {
                selectedTagFilter = "all"
                selectedBookFilter = "all"
                searchKeyword = ""
                onlyConnected = false
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 72)
    }

    // A. 按标签分组
    private var topicClustersContent: some View {
        let tagsToShow = activeTags.filter { selectedTagFilter == "all" || selectedTagFilter == $0 }
        let untagged = selectedTagFilter == "all"
            ? filteredAnnotations.filter { $0.tags.isEmpty }
            : []

        return VStack(alignment: .leading, spacing: 24) {
            ForEach(tagsToShow, id: \.self) { tag in
                let items = filteredAnnotations.filter { $0.tags.contains(tag) }
                if !items.isEmpty {
                    topicClusterSection(tag: tag, items: items)
                }
            }

            if !untagged.isEmpty {
                untaggedClusterSection(items: untagged)
            }
        }
    }

    private func topicClusterSection(tag: String, items: [AnnotationItem]) -> some View {
        let isHovered = hoveredTag == tag
        let bookCount = tagStats[tag]?.bookIds.count ?? Set(items.map(\.assetId)).count

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Image(systemName: "tag")
                            .font(.system(size: 14))
                            .foregroundStyle(BookEchoTheme.accent(scheme))
                        Text("#\(tag)")
                            .font(BookEchoTheme.quoteFont(size: 16))
                            .fontWeight(.bold)
                            .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                        Text("覆盖 \(bookCount) 本书 · 共 \(items.count) 条观点")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(BookEchoTheme.accent(scheme))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(BookEchoTheme.accent(scheme).opacity(0.1), in: Capsule())
                    }
                    Text("在不同作者的视角下探索关于「\(tag)」的思想共振")
                        .font(.system(size: 12))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                }

                Spacer()

                HStack(spacing: 6) {
                    BookEchoButton(
                        title: "重命名",
                        systemImage: "pencil",
                        variant: .secondary,
                        horizontalPadding: 10,
                        verticalPadding: 5,
                        cornerRadius: 8,
                        fontSize: 11.5
                    ) {
                        editingTag = tag
                        editingValue = tag
                    }

                    if pendingDeleteTag == tag {
                        HStack(spacing: 6) {
                            Text("删除 #\(tag)？")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Color(hex: "#E11D48"))

                            Button("确认") {
                                triggerDeleteTag(tag)
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color(hex: "#F43F5E"), in: RoundedRectangle(cornerRadius: 5))
                            .buttonStyle(.plain)

                            Button("取消") {
                                pendingDeleteTag = nil
                            }
                            .font(.system(size: 11))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            .padding(.horizontal, 4)
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(hex: "#F43F5E").opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#FB7185"), lineWidth: 1))
                    } else {
                        BookEchoButton(
                            title: "删除",
                            systemImage: "trash",
                            variant: .secondary,
                            horizontalPadding: 10,
                            verticalPadding: 5,
                            cornerRadius: 8,
                            fontSize: 11.5
                        ) {
                            triggerDeleteTag(tag)
                        }
                    }

                    BookEchoButton(
                        title: copiedTopicTag == tag ? "已复制" : "复制本主题",
                        systemImage: copiedTopicTag == tag ? "checkmark" : "doc.on.doc",
                        iconColor: copiedTopicTag == tag ? Color(hex: "#10B981") : nil,
                        variant: .secondary,
                        horizontalPadding: 10,
                        verticalPadding: 5,
                        cornerRadius: 8,
                        fontSize: 11.5
                    ) {
                        copyClusterMarkdown(targetTag: tag)
                    }
                }
            }
            .padding(.bottom, 12)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(BookEchoTheme.border(scheme).opacity(0.6))
                    .frame(height: 1)
            }

            LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 16) {
                ForEach(items) { anno in
                    let isResonating = hoveredTag.map { anno.tags.contains($0) } ?? false
                    let isDimmed = hoveredTag != nil && !isResonating

                    gridCardItem(anno: anno, isDimmed: isDimmed, isHighlighted: false)
                }
            }
        }
        .padding(18)
        .background(
            isHovered
                ? BookEchoTheme.accent(scheme).opacity(0.05)
                : BookEchoTheme.cardBg(scheme).opacity(0.45),
            in: RoundedRectangle(cornerRadius: 16)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(
                    isHovered ? BookEchoTheme.accent(scheme) : BookEchoTheme.border(scheme).opacity(0.8),
                    lineWidth: isHovered ? 2 : 1
                )
        )
        .shadow(color: isHovered ? BookEchoTheme.accent(scheme).opacity(0.12) : .clear, radius: 10, y: 4)
        .animation(.easeOut(duration: 0.16), value: isHovered)
    }

    private func untaggedClusterSection(items: [AnnotationItem]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if activeTags.isEmpty {
                HStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: "tag")
                            .font(.system(size: 14))
                            .foregroundStyle(BookEchoTheme.accent(scheme))
                        Text("当前暂无 #标签，给不同书的卡片点按左下角「+ 标签」后，即可在此自动按主题聚合成组。")
                            .font(.system(size: 12))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    }
                    Spacer()
                    BookEchoButton(
                        title: "切换为「按书籍分组」",
                        variant: .subtle,
                        horizontalPadding: 12,
                        verticalPadding: 6,
                        cornerRadius: 8,
                        fontSize: 12
                    ) {
                        viewMode = .bookClusters
                    }
                }
                .padding(14)
                .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4]))
                        .foregroundStyle(BookEchoTheme.border(scheme))
                )
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "tag")
                        .font(.system(size: 13.5))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    Text("未打标签的高亮")
                        .font(BookEchoTheme.quoteFont(size: 16))
                        .fontWeight(.bold)
                        .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                    Text("待归类 · \(items.count) 条")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(BookEchoTheme.drawerBg(scheme), in: Capsule())
                }
                .padding(.top, 8)
                .overlay(alignment: .top) {
                    Rectangle().fill(BookEchoTheme.border(scheme).opacity(0.6)).frame(height: 1)
                }
            }

            LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 16) {
                ForEach(items) { anno in
                    gridCardItem(anno: anno, isDimmed: false, isHighlighted: false)
                }
            }
        }
    }

    // B. 按书籍分组
    private var bookClustersContent: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(appState.activeBooks) { book in
                let items = filteredAnnotations.filter { $0.assetId == book.assetId }
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .center) {
                            HStack(spacing: 10) {
                                Image(systemName: "book")
                                    .font(.system(size: 17))
                                    .foregroundStyle(BookEchoTheme.accent(scheme))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("《\(book.title)》")
                                        .font(BookEchoTheme.quoteFont(size: 16))
                                        .fontWeight(.bold)
                                        .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                                    Text("著者：\(book.author ?? "未知") · 精选 \(items.count) 条划线")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                }
                            }
                            Spacer()
                            BookEchoButton(
                                title: "精读本书",
                                systemImage: "book",
                                variant: .primary,
                                horizontalPadding: 12,
                                verticalPadding: 6,
                                cornerRadius: 8,
                                fontSize: 12
                            ) {
                                appState.selectBook(book)
                            }
                        }
                        .padding(.bottom, 12)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(BookEchoTheme.border(scheme).opacity(0.6)).frame(height: 1)
                        }

                        LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 16) {
                            ForEach(items) { anno in
                                HighlightCardView(
                                    annotation: anno,
                                    showBookHeader: false,
                                    fixedHeight: true,
                                    onOpenInGraph: { focusedNodeId = "anno:\($0.uuid)" }
                                )
                            }
                        }
                    }
                    .padding(18)
                    .background(BookEchoTheme.cardBg(scheme).opacity(0.45), in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(BookEchoTheme.border(scheme).opacity(0.8), lineWidth: 1))
                }
            }
        }
    }

    // C. 全部平铺
    private var globalStreamContent: some View {
        LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 16) {
            ForEach(filteredAnnotations) { anno in
                let isResonating = hoveredTag.map { anno.tags.contains($0) } ?? false
                let isDimmed = hoveredTag != nil && !isResonating
                gridCardItem(anno: anno, isDimmed: isDimmed, isHighlighted: isResonating)
            }
        }
    }

    private func gridCardItem(anno: AnnotationItem, isDimmed: Bool, isHighlighted: Bool) -> some View {
        let book = bookMap[anno.assetId]
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                if let book {
                    appState.selectBook(book)
                } else {
                    appState.jumpToBook(assetId: anno.assetId)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "book")
                        .font(.system(size: 11))
                        .foregroundStyle(BookEchoTheme.accent(scheme))
                    Text("《\(book?.title ?? anno.bookTitle ?? "未知书籍")》")
                        .font(BookEchoTheme.quoteFont(size: 12))
                        .fontWeight(.medium)
                        .lineLimit(1)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9.5))
                        .opacity(0.6)
                }
                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                .padding(.horizontal, 4)
            }
            .buttonStyle(.plain)

            HighlightCardView(
                annotation: anno,
                showBookHeader: false,
                fixedHeight: true,
                onOpenInGraph: { focusedNodeId = "anno:\($0.uuid)" }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isHighlighted ? BookEchoTheme.accent(scheme) : .clear, lineWidth: 2)
            )
            .shadow(color: isHighlighted ? BookEchoTheme.accent(scheme).opacity(0.2) : .clear, radius: 8, y: 3)
        }
        .opacity(isDimmed ? 0.35 : 1.0)
        .saturation(isDimmed ? 0.8 : 1.0)
        .animation(.easeOut(duration: 0.18), value: isDimmed)
        .animation(.easeOut(duration: 0.18), value: isHighlighted)
    }

    // MARK: - 交互逻辑
    private func showTagNotice(_ msg: String) {
        tagFormNotice = msg
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            if tagFormNotice == msg { tagFormNotice = nil }
        }
    }

    private func createTag() {
        let cleaned = newTagName.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard !cleaned.isEmpty else { return }
        if appState.activeTags.contains(where: { $0.caseInsensitiveCompare(cleaned) == .orderedSame }) {
            showTagNotice("标签 #\(cleaned) 已存在")
            return
        }
        tagFormNotice = nil
        appState.createGlobalTag(cleaned)
        newTagName = ""
    }

    private func commitRename(_ oldTag: String) {
        let cleaned = editingValue.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        if cleaned.isEmpty {
            showTagNotice("标签名称不能为空")
            editingTag = nil
            editingValue = ""
            return
        }
        if cleaned != oldTag && appState.activeTags.contains(where: { $0.caseInsensitiveCompare(cleaned) == .orderedSame }) {
            showTagNotice("标签 #\(cleaned) 已存在")
            editingTag = nil
            editingValue = ""
            return
        }
        if cleaned != oldTag {
            tagFormNotice = nil
            appState.renameGlobalTag(oldTag: oldTag, newTag: cleaned)
            if selectedTagFilter == oldTag {
                selectedTagFilter = cleaned
            }
        }
        editingTag = nil
        editingValue = ""
    }

    private func triggerDeleteTag(_ tag: String) {
        if pendingDeleteTag != tag {
            pendingDeleteTag = tag
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(5))
                if pendingDeleteTag == tag {
                    pendingDeleteTag = nil
                }
            }
            return
        }
        pendingDeleteTag = nil
        appState.deleteGlobalTag(tag)
        if selectedTagFilter == tag {
            selectedTagFilter = "all"
        }
    }

    private func copyClusterMarkdown(
        targetTag: String? = nil,
        overrideAnnotations: [AnnotationItem]? = nil,
        overrideTitle: String? = nil,
        fromDrawer: Bool = false
    ) {
        let exportAnnos: [AnnotationItem]
        if let overrideAnnotations {
            exportAnnos = overrideAnnotations
        } else if let targetTag {
            exportAnnos = appState.activeAnnotations.filter { $0.tags.contains(targetTag) }
        } else {
            exportAnnos = filteredAnnotations
        }

        let title = overrideTitle ?? (targetTag != nil ? "知识主题汇聚 · #\(targetTag!)" : "BookEcho 知识共鸣网络")
        let df = DateFormatter()
        df.dateStyle = .short

        var lines: [String] = [
            "# \(title)",
            "> 关联思考数量：\(exportAnnos.count) 条 · 导出时间：\(df.string(from: Date()))\n"
        ]

        for a in exportAnnos {
            let bookTitle = bookMap[a.assetId]?.title ?? a.bookTitle ?? "未知书籍"
            let chapter = a.chapterTitle.isEmpty ? "默认章节" : a.chapterTitle
            lines.append("> [!quote] 《\(bookTitle)》· \(chapter)")
            lines.append("> “\(a.selectedText)”")
            if let note = a.note, !note.isEmpty { lines.append("> 原文划线想法：\(note)") }
            if !a.customNote.isEmpty { lines.append("> 延伸深度思考：\(a.customNote)") }
            if !a.tags.isEmpty { lines.append("> 标签：\(a.tags.map { "#\($0)" }.joined(separator: " "))") }
            lines.append("")
        }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)

        if fromDrawer {
            isCopiedDrawer = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                isCopiedDrawer = false
            }
        } else if let targetTag {
            copiedTopicTag = targetTag
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                if copiedTopicTag == targetTag { copiedTopicTag = nil }
            }
        } else {
            isCopiedGlobal = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                isCopiedGlobal = false
            }
        }
    }
}

// MARK: - 思想引力场单枚标签胶囊（支持行内重命名、悬停管理与两步删除）
private struct GravityTagChip: View {
    @Environment(\.colorScheme) private var scheme

    let tag: String
    let stat: (count: Int, bookIds: Set<String>)?
    let isSelected: Bool
    let isHovered: Bool
    let isEditing: Bool
    let isPendingDelete: Bool
    @Binding var editingValue: String

    let onSelect: () -> Void
    let onHoverChanged: (Bool) -> Void
    let onStartRename: () -> Void
    let onCommitRename: () -> Void
    let onCancelRename: () -> Void
    let onRequestDelete: () -> Void
    let onCancelDelete: () -> Void

    var body: some View {
        if isEditing {
            HStack(spacing: 4) {
                Text("#")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(BookEchoTheme.accent(scheme))
                TextField("", text: $editingValue)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .frame(width: 80)
                    .onSubmit(onCommitRename)
                Button(action: onCommitRename) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(Color(hex: "#10B981"))
                        .padding(2)
                }
                .buttonStyle(.plain)
                .help("保存重命名")
                Button(action: onCancelRename) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .padding(2)
                }
                .buttonStyle(.plain)
                .help("取消")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(BookEchoTheme.cardBg(scheme), in: Capsule())
            .overlay(Capsule().stroke(BookEchoTheme.accent(scheme), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.05), radius: 2, y: 1)
        } else {
            HStack(spacing: 6) {
                Text("#\(tag)")
                    .font(.system(size: 12, weight: (isSelected || isHovered) ? .medium : .regular))
                    .foregroundStyle(chipTextColor)

                Text(stat.map { "\($0.bookIds.count)书·\($0.count)条" } ?? "0条")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(chipTextColor.opacity(0.75))

                if isPendingDelete {
                    HStack(spacing: 4) {
                        Button("确认删除", action: onRequestDelete)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(hex: "#F43F5E"), in: RoundedRectangle(cornerRadius: 4))
                            .buttonStyle(.plain)

                        Button(action: onCancelDelete) {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(isSelected ? .white : BookEchoTheme.textMuted(scheme))
                                .padding(2)
                        }
                        .buttonStyle(.plain)
                        .help("取消删除")
                    }
                } else if isHovered {
                    HStack(spacing: 2) {
                        Button(action: onStartRename) {
                            Image(systemName: "pencil")
                                .font(.system(size: 9.5))
                                .foregroundStyle(isSelected ? .white : BookEchoTheme.textMuted(scheme))
                                .padding(2)
                        }
                        .buttonStyle(.plain)
                        .help("重命名标签")

                        Button(action: onRequestDelete) {
                            Image(systemName: "trash")
                                .font(.system(size: 9.5))
                                .foregroundStyle(isSelected ? .white : BookEchoTheme.textMuted(scheme))
                                .padding(2)
                        }
                        .buttonStyle(.plain)
                        .help("删除标签")
                    }
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .padding(.vertical, 4)
            .background(chipBackground, in: Capsule())
            .overlay(Capsule().stroke(chipBorder, lineWidth: 1))
            .scaleEffect(isSelected ? 1.04 : 1.0)
            .shadow(color: isSelected ? Color.black.opacity(0.08) : .clear, radius: 2, y: 1)
            .contentShape(Capsule())
            .onHover(perform: onHoverChanged)
            .onTapGesture(perform: onSelect)
        }
    }

    private var chipTextColor: Color {
        if isSelected { return .white }
        if isHovered { return BookEchoTheme.accent(scheme) }
        return BookEchoTheme.textPrimary(scheme).opacity(0.85)
    }

    private var chipBackground: Color {
        if isSelected { return BookEchoTheme.accent(scheme) }
        if isHovered { return BookEchoTheme.accent(scheme).opacity(0.16) }
        return BookEchoTheme.cardBg(scheme).opacity(0.85)
    }

    private var chipBorder: Color {
        if isSelected { return BookEchoTheme.accent(scheme) }
        if isHovered { return BookEchoTheme.accent(scheme) }
        return BookEchoTheme.border(scheme)
    }
}

// MARK: - 右侧 420pt 滑出聚焦抽屉
private struct GraphFocusDrawer: View {
    @Environment(\.colorScheme) private var scheme

    let info: FocusedNodeInfo
    let bookMap: [String: BookItem]
    let isCopied: Bool
    let onSelectBook: (BookItem) -> Void
    let onOpenInGraph: (AnnotationItem) -> Void
    let onCopyCluster: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(info.type.badgeTitle)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(BookEchoTheme.accent(scheme))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(BookEchoTheme.accent(scheme).opacity(0.1), in: RoundedRectangle(cornerRadius: 5))

                        Text("相连思考 (\(info.annotations.count))")
                            .font(.system(size: 11.5))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    }

                    Text(info.label)
                        .font(BookEchoTheme.quoteFont(size: 18))
                        .fontWeight(.bold)
                        .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                        .lineLimit(2)

                    if let sub = info.subLabel {
                        Text(sub)
                            .font(.system(size: 11.5))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    }
                }

                Spacer(minLength: 4)

                HStack(spacing: 6) {
                    if info.type == .book, let book = info.book {
                        BookEchoButton(
                            title: "精读",
                            systemImage: "book",
                            variant: .primary,
                            horizontalPadding: 10,
                            verticalPadding: 5,
                            cornerRadius: 8,
                            fontSize: 11.5
                        ) {
                            onSelectBook(book)
                        }
                    }

                    if !info.annotations.isEmpty {
                        BookEchoButton(
                            title: isCopied ? "已复制" : "复制本簇",
                            systemImage: isCopied ? "checkmark" : "doc.on.doc",
                            iconColor: isCopied ? Color(hex: "#10B981") : nil,
                            variant: .secondary,
                            horizontalPadding: 10,
                            verticalPadding: 5,
                            cornerRadius: 8,
                            fontSize: 11.5,
                            action: onCopyCluster
                        )
                    }

                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            .padding(5)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .help("关闭网络抽屉")
                }
            }
            .padding(.top, 28)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)

            Rectangle().fill(BookEchoTheme.border(scheme)).frame(height: 1)

            ScrollView {
                LazyVStack(spacing: 16) {
                    if info.annotations.isEmpty {
                        Text("暂无同标签关联的高亮")
                            .font(.system(size: 12))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 48)
                    } else {
                        ForEach(info.annotations) { anno in
                            let book = bookMap[anno.assetId]
                            VStack(alignment: .leading, spacing: 5) {
                                Button {
                                    if let book { onSelectBook(book) }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "book")
                                            .font(.system(size: 11))
                                            .foregroundStyle(BookEchoTheme.accent(scheme))
                                        Text("《\(book?.title ?? anno.bookTitle ?? "未知书籍")》")
                                            .font(BookEchoTheme.quoteFont(size: 12))
                                            .fontWeight(.medium)
                                            .lineLimit(1)
                                        Image(systemName: "arrow.up.right")
                                            .font(.system(size: 10))
                                    }
                                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                    .padding(.horizontal, 4)
                                }
                                .buttonStyle(.plain)

                                HighlightCardView(
                                    annotation: anno,
                                    showBookHeader: false,
                                    fixedHeight: false,
                                    onOpenInGraph: onOpenInGraph
                                )
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
        .frame(width: 420)
        .frame(maxHeight: .infinity)
        .background(BookEchoTheme.cardBg(scheme))
        .overlay(alignment: .leading) {
            Rectangle().fill(BookEchoTheme.border(scheme)).frame(width: 1)
        }
        .shadow(color: Color.black.opacity(scheme == .dark ? 0.4 : 0.16), radius: 18, x: -4)
    }
}
