import SwiftUI
import AppKit
import BookEchoCore

/// 1:1 还原 Electron 版 `HighlightCard.tsx`
struct HighlightCardView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var scheme

    let annotation: AnnotationItem
    var showBookHeader: Bool = false
    var fixedHeight: Bool = false
    var chapterSuggestions: [String] = []
    var onOpenInGraph: ((AnnotationItem) -> Void)? = nil

    @State private var isEditingNote = false
    @State private var draftNote = ""
    @State private var newTagText = ""
    @State private var showTagSelector = false
    @State private var isCopied = false
    @State private var isCardHovered = false
    @State private var contextResult: HighlightContextResult?
    @State private var showContextSheet = false
    @State private var showQuoteSheet = false
    @State private var openQuoteAfterContextDismiss = false

    private var semanticConfig: ColorSemanticConfig {
        appState.colorSemantics.first(where: { $0.colorKey == annotation.colorKey })
            ?? ColorSemanticConfig(
                colorKey: annotation.colorKey,
                label: annotation.colorKey.defaultLabel,
                hexColor: annotation.colorKey.defaultHexColor
            )
    }

    var body: some View {
        let color = Color(hex: semanticConfig.hexColor)

        ZStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: fixedHeight ? 0 : 12) {
                // 顶部工具栏：语义胶囊 + 日期 + 可选书名 + 3 个操作按钮
                headerBar(color: color)
                    .padding(.bottom, fixedHeight ? 8 : 0)

                if fixedHeight {
                    // 固定高度模式（264pt）：正文自适应弹性填充，不撑破网格
                    VStack(alignment: .leading, spacing: 6) {
                        Text("“\(annotation.selectedText)”")
                            .font(BookEchoTheme.quoteFont(size: 15))
                            .lineSpacing(5)
                            .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                            .lineLimit(4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .help(annotation.selectedText)

                        Spacer(minLength: 0)

                        VStack(alignment: .leading, spacing: 5) {
                            if let note = annotation.note, !note.isEmpty {
                                HStack(spacing: 4) {
                                    Text("原文划线想法：")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                    Text(note)
                                        .font(.system(size: 11))
                                        .foregroundStyle(BookEchoTheme.textPrimary(scheme).opacity(0.9))
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(BookEchoTheme.sidebarBg(scheme).opacity(0.6), in: RoundedRectangle(cornerRadius: 7))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .stroke(BookEchoTheme.border(scheme).opacity(0.6), lineWidth: 1)
                                )
                                .help("原文划线想法：\(note)")
                            }

                            customNoteCompactRow
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.bottom, 8)
                } else {
                    // 自适应模式（书本精读 / 搜索流）
                    Text("“\(annotation.selectedText)”")
                        .font(BookEchoTheme.quoteFont(size: 16))
                        .lineSpacing(6)
                        .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                        .textSelection(.enabled)

                    if let note = annotation.note, !note.isEmpty {
                        HStack(alignment: .top, spacing: 4) {
                            Text("原文划线想法：")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            Text(note)
                                .font(.system(size: 12))
                                .foregroundStyle(BookEchoTheme.textPrimary(scheme).opacity(0.9))
                                .textSelection(.enabled)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(BookEchoTheme.sidebarBg(scheme).opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(BookEchoTheme.border(scheme).opacity(0.6), lineWidth: 1)
                        )
                    }

                    customNoteAdaptiveSection
                }

                // 底部工具条（顶部分割线 + 左侧标签胶囊/+标签 + 右侧 查看原文语境 ↗）
                Rectangle()
                    .fill(BookEchoTheme.border(scheme).opacity(0.4))
                    .frame(height: 1)
                    .padding(.top, fixedHeight ? 0 : 2)
                    .padding(.bottom, fixedHeight ? 8 : 0)

                HStack(spacing: 8) {
                    tagsSection
                    Spacer(minLength: 4)
                    Button {
                        contextResult = nil
                        showContextSheet = true
                        Task {
                            contextResult = await appState.requestContextAsync(for: annotation)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "book")
                                .font(.system(size: 11))
                                .foregroundStyle(BookEchoTheme.accent(scheme).opacity(0.85))
                            Text("查看原文语境")
                                .font(.system(size: 11))
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 10))
                                .opacity(0.75)
                        }
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    }
                    .buttonStyle(.plain)
                    .help("打开居中窗口查看原文语境")
                }

                if !fixedHeight && showTagSelector {
                    tagSelectorPanel
                }
            }
            .padding(.leading, 22)
            .padding(.trailing, fixedHeight ? 18 : 20)
            .padding(.vertical, fixedHeight ? 16 : 18)

            // 固定高度模式下的标签浮动面板
            if fixedHeight && showTagSelector {
                tagSelectorPanel
                    .shadow(color: Color.black.opacity(scheme == .dark ? 0.32 : 0.12), radius: 10, y: 4)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 44)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            // 固定高度模式下的二次思考编辑浮层（不撑破 264pt 卡片高度）
            if fixedHeight && isEditingNote {
                fixedHeightNoteOverlay
                    .transition(.opacity)
            }
        }
        .frame(height: fixedHeight ? 264 : nil)
        .background {
            BookEchoTheme.cardBg(scheme)
            if annotation.isStarred {
                Color.orange.opacity(scheme == .dark ? 0.045 : 0.035)
            }
        }
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(color)
                .frame(width: 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(
                    annotation.isStarred
                        ? Color.orange.opacity(scheme == .dark ? 0.45 : 0.42)
                        : BookEchoTheme.border(scheme),
                    lineWidth: annotation.isStarred ? 1.2 : 1
                )
        )
        .shadow(
            color: isCardHovered
                ? Color.black.opacity(scheme == .dark ? (fixedHeight ? 0.32 : 0.22) : (fixedHeight ? 0.08 : 0.04))
                : .clear,
            radius: fixedHeight ? 8 : 4,
            y: fixedHeight ? 3 : 2
        )
        .animation(.easeOut(duration: 0.15), value: isCardHovered)
        .onHover { isCardHovered = $0 }
        .sheet(
            isPresented: $showContextSheet,
            onDismiss: {
                if openQuoteAfterContextDismiss {
                    openQuoteAfterContextDismiss = false
                    showQuoteSheet = true
                }
            }
        ) {
            ContextPreviewSheet(
                context: contextResult,
                annotation: annotation,
                bookTitle: annotation.bookTitle ?? "原文上下文",
                colorHex: semanticConfig.hexColor,
                semanticLabel: semanticConfig.label,
                chapterSuggestions: chapterSuggestions,
                onOpenInGraph: { target in
                    if let onOpenInGraph {
                        onOpenInGraph(target)
                    } else {
                        appState.openInGraph(annotation: target)
                    }
                },
                onOpenQuoteModal: {
                    openQuoteAfterContextDismiss = true
                    showContextSheet = false
                }
            )
            .environment(appState)
            .preferredColorScheme(appState.themeMode.colorScheme)
        }
        .sheet(isPresented: $showQuoteSheet) {
            QuoteCardSheet(annotation: annotation) { msg in
                appState.showToast(msg)
            }
            .preferredColorScheme(appState.themeMode.colorScheme)
        }
    }

    private func headerBar(color: Color) -> some View {
        HStack(spacing: 8) {
            Button {
                appState.openSettings(tab: .highlights)
            } label: {
                Text(semanticConfig.label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(color)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .help("点击自定义此颜色代表的含义与配色")

            if annotation.isStarred {
                HStack(spacing: 3) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 9.5))
                    Text("星标")
                        .font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.orange)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .fixedSize(horizontal: true, vertical: true)
                .background(Color.orange.opacity(scheme == .dark ? 0.18 : 0.12), in: RoundedRectangle(cornerRadius: 5))
            }

            Text(Self.formatDate(annotation.creationDateMs))
                .font(.system(size: 11))
                .foregroundStyle(BookEchoTheme.textMuted(scheme))

            if showBookHeader, let bookTitle = annotation.bookTitle {
                Button {
                    appState.jumpToBook(assetId: annotation.assetId)
                } label: {
                    Text("《\(bookTitle)》")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(BookEchoTheme.accent(scheme))
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            }

            Spacer()

            HStack(spacing: 4) {
                BookEchoHoverIconButton(
                    systemImage: isCopied ? "checkmark" : "doc.on.doc",
                    baseColor: isCopied ? Color(hex: "#10B981") : BookEchoTheme.textMuted(scheme),
                    hoverColor: isCopied ? Color(hex: "#10B981") : BookEchoTheme.textPrimary(scheme),
                    activeBackground: isCopied ? Color(hex: "#10B981").opacity(0.12) : nil,
                    fontSize: 13,
                    helpText: isCopied ? "已复制到剪贴板" : "复制引用文字"
                ) {
                    copyQuote()
                }

                BookEchoHoverIconButton(
                    systemImage: "photo",
                    baseColor: BookEchoTheme.textMuted(scheme),
                    hoverColor: BookEchoTheme.accent(scheme),
                    fontSize: 13,
                    helpText: "生成金句卡片"
                ) {
                    showQuoteSheet = true
                }

                BookEchoHoverIconButton(
                    systemImage: annotation.isStarred ? "star.fill" : "star",
                    baseColor: annotation.isStarred ? Color.orange : BookEchoTheme.textMuted(scheme),
                    hoverColor: Color.orange,
                    fontSize: 13.5,
                    helpText: annotation.isStarred ? "取消核心重点" : "标记核心重点"
                ) {
                    appState.toggleStar(uuid: annotation.uuid)
                }
            }
        }
    }

    @ViewBuilder
    private var customNoteCompactRow: some View {
        if !annotation.customNote.isEmpty {
            HStack(spacing: 5) {
                Image(systemName: "text.bubble")
                    .font(.system(size: 11))
                    .foregroundStyle(BookEchoTheme.accent(scheme))
                Text(annotation.customNote)
                    .font(.system(size: 11))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    .lineLimit(1)
                Spacer()
            }
            .contentShape(Rectangle())
            .help("二次思考：\(annotation.customNote)")
            .onTapGesture {
                draftNote = annotation.customNote
                isEditingNote = true
            }
        } else {
            Button {
                draftNote = ""
                isEditingNote = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.system(size: 10.5))
                    Text("补充深度想法")
                        .font(.system(size: 11))
                }
                .foregroundStyle(BookEchoTheme.textMuted(scheme).opacity(0.75))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var customNoteAdaptiveSection: some View {
        if isEditingNote {
            VStack(alignment: .trailing, spacing: 8) {
                TextEditor(text: $draftNote)
                    .font(.system(size: 12.5))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 72, maxHeight: 130)
                    .padding(8)
                    .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(BookEchoTheme.border(scheme), lineWidth: 1))

                HStack(spacing: 8) {
                    Button("取消") { isEditingNote = false }
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)

                    BookEchoButton(
                        title: "保存思考",
                        variant: .primary,
                        horizontalPadding: 12,
                        verticalPadding: 5,
                        cornerRadius: 6,
                        fontSize: 12
                    ) {
                        appState.updateCustomNote(uuid: annotation.uuid, note: draftNote)
                        isEditingNote = false
                    }
                }
            }
        } else if !annotation.customNote.isEmpty {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "text.bubble")
                    .font(.system(size: 12))
                    .foregroundStyle(BookEchoTheme.accent(scheme))
                    .padding(.top, 2)
                Text(annotation.customNote)
                    .font(.system(size: 12.5))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    .textSelection(.enabled)
                Spacer()
            }
            .contentShape(Rectangle())
            .onTapGesture {
                draftNote = annotation.customNote
                isEditingNote = true
            }
        } else {
            Button {
                draftNote = ""
                isEditingNote = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.system(size: 11))
                    Text("补充深度想法")
                        .font(.system(size: 11.5))
                }
                .foregroundStyle(BookEchoTheme.textMuted(scheme).opacity(0.75))
            }
            .buttonStyle(.plain)
        }
    }

    private var fixedHeightNoteOverlay: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("二次思考与联想")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                Spacer()
                Button {
                    isEditingNote = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .padding(4)
                }
                .buttonStyle(.plain)
            }

            TextEditor(text: $draftNote)
                .font(.system(size: 12))
                .scrollContentBackground(.hidden)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(8)
                .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(BookEchoTheme.border(scheme), lineWidth: 1))

            HStack {
                Spacer()
                Button("取消") { isEditingNote = false }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)

                BookEchoButton(
                    title: "保存思考",
                    variant: .primary,
                    horizontalPadding: 12,
                    verticalPadding: 5,
                    cornerRadius: 6,
                    fontSize: 12
                ) {
                    appState.updateCustomNote(uuid: annotation.uuid, note: draftNote)
                    isEditingNote = false
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BookEchoTheme.cardBg(scheme))
    }

    @ViewBuilder
    private var tagsSection: some View {
        if fixedHeight {
            HStack(spacing: 5) {
                ForEach(annotation.tags, id: \.self) { tag in
                    TagPillView(tag: tag, compact: true) {
                        appState.removeTag(uuid: annotation.uuid, tag: tag)
                    }
                }
                addTagTriggerButton
            }
            .clipped()
        } else {
            BookEchoFlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(annotation.tags, id: \.self) { tag in
                    TagPillView(tag: tag, compact: false) {
                        appState.removeTag(uuid: annotation.uuid, tag: tag)
                    }
                }
                addTagTriggerButton
            }
        }
    }

    private var addTagTriggerButton: some View {
        Button {
            showTagSelector.toggle()
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "plus")
                    .font(.system(size: 9.5, weight: .bold))
                Text("标签")
                    .font(.system(size: fixedHeight ? 10.5 : 11))
            }
            .foregroundStyle(showTagSelector ? .white : BookEchoTheme.textMuted(scheme))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                showTagSelector ? BookEchoTheme.accent(scheme) : BookEchoTheme.drawerBg(scheme).opacity(0.75),
                in: RoundedRectangle(cornerRadius: 5)
            )
        }
        .buttonStyle(.plain)
    }

    private var tagSelectorPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            if fixedHeight {
                HStack {
                    Text("点选添加标签：")
                        .font(.system(size: 10.5))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    Spacer()
                    Button {
                        showTagSelector = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    }
                    .buttonStyle(.plain)
                }
                Rectangle().fill(BookEchoTheme.border(scheme).opacity(0.45)).frame(height: 1)
            }

            if appState.activeTags.isEmpty {
                HStack {
                    Text("标签库暂无标签，请先在「知识网络」中统一创建")
                        .font(.system(size: 11))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    Spacer()
                    Button("去新建标签 →") {
                        showTagSelector = false
                        appState.selectTab(.graph)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(BookEchoTheme.accent(scheme))
                    .buttonStyle(.plain)
                }
            } else {
                BookEchoFlowLayout(spacing: 6, lineSpacing: 6) {
                    if !fixedHeight {
                        Text("点选标签：")
                            .font(.system(size: 11))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            .padding(.vertical, 3)
                    }

                    ForEach(appState.activeTags, id: \.self) { tag in
                        let attached = annotation.tags.contains(tag)
                        Button {
                            if attached {
                                appState.removeTag(uuid: annotation.uuid, tag: tag)
                            } else {
                                appState.addTag(uuid: annotation.uuid, tag: tag)
                            }
                        } label: {
                            HStack(spacing: 3) {
                                if attached {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                Text("#\(tag)")
                                    .font(.system(size: 11, weight: attached ? .medium : .regular))
                            }
                            .foregroundStyle(attached ? .white : BookEchoTheme.textPrimary(scheme))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(attached ? BookEchoTheme.accent(scheme) : BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 5))
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(attached ? .clear : BookEchoTheme.border(scheme), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text("#")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    TextField("新标签...", text: $newTagText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .frame(width: 96)
                        .onSubmit { submitTag() }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(BookEchoTheme.border(scheme), lineWidth: 1))

                BookEchoButton(
                    title: "添加",
                    variant: .primary,
                    horizontalPadding: 10,
                    verticalPadding: 4,
                    cornerRadius: 6,
                    fontSize: 11
                ) {
                    submitTag()
                }

                Spacer()

                Button("管理标签库 →") {
                    showTagSelector = false
                    appState.selectTab(.graph)
                }
                .font(.system(size: 11))
                .foregroundStyle(BookEchoTheme.accent(scheme))
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(
            fixedHeight ? BookEchoTheme.cardBg(scheme) : BookEchoTheme.drawerBg(scheme).opacity(0.85),
            in: RoundedRectangle(cornerRadius: fixedHeight ? 12 : 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: fixedHeight ? 12 : 8)
                .stroke(BookEchoTheme.border(scheme).opacity(fixedHeight ? 1 : 0.6), lineWidth: 1)
        )
    }

    private func submitTag() {
        let trimmed = newTagText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            appState.addTag(uuid: annotation.uuid, tag: trimmed)
        }
        newTagText = ""
    }

    private func copyQuote() {
        var lines = ["“\(annotation.selectedText)”"]
        if let note = annotation.note, !note.isEmpty { lines.append("划线想法：\(note)") }
        if !annotation.customNote.isEmpty { lines.append("延伸思考：\(annotation.customNote)") }
        var sourceParts: [String] = []
        if let title = annotation.bookTitle, !title.isEmpty { sourceParts.append(title) }
        if !annotation.chapterTitle.isEmpty && annotation.chapterTitle != "默认章节" {
            sourceParts.append(annotation.chapterTitle)
        }
        if !sourceParts.isEmpty {
            lines.append("——《\(sourceParts.joined(separator: " · "))》")
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        isCopied = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            isCopied = false
        }
    }

    private static func formatDate(_ ms: Int64) -> String {
        let date = Date(timeIntervalSince1970: Double(ms) / 1000.0)
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy/M/d"
        return f.string(from: date)
    }
}

private struct TagPillView: View {
    @Environment(\.colorScheme) private var scheme
    let tag: String
    var compact: Bool = false
    let onRemove: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "tag")
                .font(.system(size: compact ? 8.5 : 9))
            Text("#\(tag)")
                .font(.system(size: compact ? 10 : 11))
                .lineLimit(1)
            if isHovered {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(BookEchoTheme.textMuted(scheme))
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, 3)
        .frame(maxWidth: compact ? 90 : nil)
        .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(BookEchoTheme.border(scheme).opacity(0.45), lineWidth: 1))
        .onHover { isHovered = $0 }
    }
}

/// 1:1 还原 Electron 版 `HighlightCard.tsx` 居中原文语境弹窗
private struct ContextPreviewSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let context: HighlightContextResult?
    let annotation: AnnotationItem
    let bookTitle: String
    let colorHex: String
    let semanticLabel: String
    let chapterSuggestions: [String]
    let onOpenInGraph: (AnnotationItem) -> Void
    let onOpenQuoteModal: () -> Void

    @State private var copiedContext = false
    @State private var isEditingChapter = false
    @State private var chapterInput: String

    init(
        context: HighlightContextResult?,
        annotation: AnnotationItem,
        bookTitle: String,
        colorHex: String,
        semanticLabel: String,
        chapterSuggestions: [String],
        onOpenInGraph: @escaping (AnnotationItem) -> Void,
        onOpenQuoteModal: @escaping () -> Void
    ) {
        self.context = context
        self.annotation = annotation
        self.bookTitle = bookTitle
        self.colorHex = colorHex
        self.semanticLabel = semanticLabel
        self.chapterSuggestions = chapterSuggestions
        self.onOpenInGraph = onOpenInGraph
        self.onOpenQuoteModal = onOpenQuoteModal
        self._chapterInput = State(initialValue: context?.chapterTitle ?? annotation.chapterTitle)
    }

    private var linkedHighlights: [AnnotationItem] {
        guard !annotation.tags.isEmpty else { return [] }
        let tagSet = Set(annotation.tags)
        return appState.activeAnnotations.filter { item in
            item.uuid != annotation.uuid && item.tags.contains(where: { tagSet.contains($0) })
        }
    }

    var body: some View {
        let color = Color(hex: colorHex)

        VStack(spacing: 0) {
            // 1. 顶部 6px 彩色强调指示条
            Rectangle()
                .fill(color)
                .frame(height: 6)

            // 2. 弹窗头部
            HStack(spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "book")
                        .font(.system(size: 14.5))
                        .foregroundStyle(BookEchoTheme.accent(scheme))

                    VStack(alignment: .leading, spacing: 3) {
                        Text("《\(bookTitle)》")
                            .font(BookEchoTheme.quoteFont(size: 15.5))
                            .fontWeight(.bold)
                            .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                            .lineLimit(1)

                        if isEditingChapter {
                            HStack(spacing: 6) {
                                TextField("输入或选择所属章节...", text: $chapterInput)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 11.5))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .frame(width: 200)
                                    .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 5))
                                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(BookEchoTheme.accent(scheme), lineWidth: 1))
                                    .onSubmit { saveChapter() }

                                if !chapterSuggestions.isEmpty {
                                    Menu {
                                        ForEach(chapterSuggestions, id: \.self) { ch in
                                            Button(ch) {
                                                chapterInput = ch
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "chevron.down.circle")
                                            .font(.system(size: 12))
                                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                    }
                                    .menuStyle(.borderlessButton)
                                    .frame(width: 18)
                                }

                                Button {
                                    saveChapter()
                                } label: {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Color(hex: "#059669"))
                                        .padding(4)
                                }
                                .buttonStyle(.plain)
                                .help("保存章节")

                                Button {
                                    isEditingChapter = false
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 11))
                                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                        .padding(4)
                                }
                                .buttonStyle(.plain)
                                .help("取消")
                            }
                        } else {
                            HStack(spacing: 6) {
                                Text(context?.chapterTitle ?? (chapterInput.isEmpty ? annotation.chapterTitle : chapterInput))
                                    .font(.system(size: 12))
                                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                    .lineLimit(1)
                                Button {
                                    chapterInput = context?.chapterTitle ?? annotation.chapterTitle
                                    isEditingChapter = true
                                } label: {
                                    Image(systemName: "pencil")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                        .padding(2)
                                }
                                .buttonStyle(.plain)
                                .help("修改/归类所属章节")
                            }
                        }
                    }
                }

                Spacer()

                HStack(spacing: 8) {
                    Button {
                        dismiss()
                        appState.openSettings(tab: .highlights)
                    } label: {
                        Text(semanticLabel)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(color)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help("点击自定义该颜色的语义名称与配色")

                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            .padding(6)
                    }
                    .buttonStyle(.plain)
                    .help("关闭窗口 (Esc)")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(BookEchoTheme.cardBg(scheme))
            .overlay(BookEchoTheme.sidebarBg(scheme).opacity(0.4).allowsHitTesting(false))
            .zIndex(2)

            Rectangle()
                .fill(BookEchoTheme.border(scheme).opacity(0.7))
                .frame(height: 1)
                .zIndex(2)

            // 3. 弹窗主体正文：EPUB 原文语境展示
            Group {
                if let context {
                    if context.available {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                if !context.beforeParagraphs.isEmpty {
                                    VStack(alignment: .leading, spacing: 10) {
                                        ForEach(context.beforeParagraphs, id: \.self) { para in
                                            Text(para)
                                                .font(BookEchoTheme.quoteFont(size: 14))
                                                .lineSpacing(6)
                                                .foregroundStyle(BookEchoTheme.textPrimary(scheme).opacity(0.6))
                                        }
                                    }
                                }

                                // 核心划线段落卡片
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        Image(systemName: "quote.opening")
                                            .font(.system(size: 12))
                                        Text("核心划线段落")
                                            .font(.system(size: 12, weight: .medium))
                                    }
                                    .foregroundStyle(color)

                                    highlightedParagraph(
                                        context.currentParagraph.isEmpty ? context.selectedText : context.currentParagraph,
                                        selectedText: context.selectedText,
                                        colorHex: colorHex
                                    )
                                    .font(BookEchoTheme.quoteFont(size: 15.5))
                                    .lineSpacing(6.5)
                                    .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(color.opacity(0.08))
                                .overlay(alignment: .leading) {
                                    Rectangle()
                                        .fill(color)
                                        .frame(width: 4)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 12))

                                // 原生想法与二次延伸思考
                                if (annotation.note?.isEmpty == false) || !annotation.customNote.isEmpty {
                                    VStack(alignment: .leading, spacing: 8) {
                                        if let note = annotation.note, !note.isEmpty {
                                            HStack(alignment: .top, spacing: 4) {
                                                Text("当时划线想法：")
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                                Text(note)
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(BookEchoTheme.textPrimary(scheme).opacity(0.9))
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 9)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(BookEchoTheme.sidebarBg(scheme).opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8)
                                                    .stroke(BookEchoTheme.border(scheme).opacity(0.6), lineWidth: 1)
                                            )
                                        }

                                        if !annotation.customNote.isEmpty {
                                            HStack(alignment: .top, spacing: 6) {
                                                Image(systemName: "text.bubble")
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(BookEchoTheme.accent(scheme))
                                                    .padding(.top, 2)
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text("二次延伸思考：")
                                                        .font(.system(size: 12, weight: .semibold))
                                                        .foregroundStyle(BookEchoTheme.accent(scheme))
                                                    Text(annotation.customNote)
                                                        .font(.system(size: 12))
                                                        .foregroundStyle(BookEchoTheme.textPrimary(scheme).opacity(0.9))
                                                }
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 9)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8)
                                                    .stroke(BookEchoTheme.border(scheme).opacity(0.6), lineWidth: 1)
                                            )
                                        }
                                    }
                                    .padding(.vertical, 4)
                                }

                                if !context.afterParagraphs.isEmpty {
                                    VStack(alignment: .leading, spacing: 10) {
                                        ForEach(context.afterParagraphs, id: \.self) { para in
                                            Text(para)
                                                .font(BookEchoTheme.quoteFont(size: 14))
                                                .lineSpacing(6)
                                                .foregroundStyle(BookEchoTheme.textPrimary(scheme).opacity(0.6))
                                        }
                                    }
                                }

                                // 跨书思想连接拓展区
                                if !linkedHighlights.isEmpty {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Rectangle()
                                            .fill(BookEchoTheme.border(scheme).opacity(0.6))
                                            .frame(height: 1)
                                            .padding(.top, 6)

                                        HStack {
                                            HStack(spacing: 6) {
                                                Image(systemName: "point.3.connected.trianglepath.dotted")
                                                    .font(.system(size: 12))
                                                Text("跨书思想共振（\(linkedHighlights.count) 条相连）")
                                                    .font(.system(size: 12, weight: .medium))
                                            }
                                            .foregroundStyle(BookEchoTheme.accent(scheme))

                                            Spacer()

                                            Button {
                                                dismiss()
                                                onOpenInGraph(annotation)
                                            } label: {
                                                HStack(spacing: 3) {
                                                    Text("在图谱中全景漫游")
                                                    Image(systemName: "arrow.up.right")
                                                        .font(.system(size: 10))
                                                }
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(BookEchoTheme.accent(scheme))
                                            }
                                            .buttonStyle(.plain)
                                        }

                                        VStack(spacing: 8) {
                                            ForEach(linkedHighlights.prefix(3)) { linked in
                                                let preview = linked.selectedText.count > 50
                                                    ? String(linked.selectedText.prefix(50)) + "..."
                                                    : linked.selectedText
                                                HStack(alignment: .top, spacing: 0) {
                                                    Text("《\(linked.bookTitle ?? "未知书籍")》")
                                                        .font(BookEchoTheme.quoteFont(size: 12))
                                                        .fontWeight(.medium)
                                                        .foregroundStyle(BookEchoTheme.textPrimary(scheme).opacity(0.9))
                                                    Text("：\(preview)")
                                                        .font(.system(size: 12))
                                                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                                }
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .padding(10)
                                                .background(BookEchoTheme.sidebarBg(scheme).opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 8)
                                                        .stroke(BookEchoTheme.border(scheme).opacity(0.4), lineWidth: 1)
                                                )
                                            }
                                        }
                                    }
                                    .padding(.top, 8)
                                }
                            }
                            .padding(22)
                            .textSelection(.enabled)
                        }
                    } else {
                        // DRM / 未下载回退卡片
                        ScrollView {
                            VStack(spacing: 14) {
                                VStack(alignment: .leading) {
                                    highlightedParagraph(
                                        "“\(annotation.selectedText)”",
                                        selectedText: "“\(annotation.selectedText)”",
                                        colorHex: colorHex
                                    )
                                    .font(BookEchoTheme.quoteFont(size: 15))
                                    .lineSpacing(6)
                                }
                                .padding(16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(color.opacity(0.08))
                                .overlay(alignment: .leading) {
                                    Rectangle()
                                        .fill(color)
                                        .frame(width: 4)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 12))

                                Text(unavailableMessage(context.reason))
                                    .font(.system(size: 12))
                                    .italic()
                                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                    .multilineTextAlignment(.center)
                            }
                            .padding(24)
                        }
                    }
                } else {
                    BookEchoParagraphSkeleton(caption: "正在从 EPUB 文件中定位并提取前后自然段...")
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .layoutPriority(1)

            Rectangle()
                .fill(BookEchoTheme.border(scheme).opacity(0.7))
                .frame(height: 1)
                .zIndex(2)

            // 4. 弹窗底部操作条
            HStack(spacing: 8) {
                if let context, context.available {
                    BookEchoButton(
                        title: copiedContext ? "已复制全段语境" : "复制全段语境",
                        systemImage: copiedContext ? "checkmark" : "doc.on.doc",
                        iconColor: copiedContext ? Color(hex: "#10B981") : nil,
                        variant: .secondary,
                        horizontalPadding: 12,
                        verticalPadding: 6,
                        cornerRadius: 8,
                        fontSize: 12
                    ) {
                        copyFullContext(context)
                    }
                }

                BookEchoButton(
                    title: "制作金句卡片",
                    systemImage: "photo",
                    variant: .secondary,
                    horizontalPadding: 12,
                    verticalPadding: 6,
                    cornerRadius: 8,
                    fontSize: 12
                ) {
                    onOpenQuoteModal()
                }

                Spacer(minLength: 8)

                BookEchoButton(
                    title: "关闭",
                    variant: .primary,
                    horizontalPadding: 16,
                    verticalPadding: 6,
                    cornerRadius: 8,
                    fontSize: 12
                ) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(BookEchoTheme.cardBg(scheme))
            .overlay(BookEchoTheme.sidebarBg(scheme).opacity(0.2).allowsHitTesting(false))
            .zIndex(2)
        }
        .frame(width: 672, height: 560)
        .background(BookEchoTheme.cardBg(scheme))
        .clipped()
    }

    private func saveChapter() {
        let trimmed = chapterInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            appState.updateAnnotationChapter(uuid: annotation.uuid, chapterTitle: trimmed)
        }
        isEditingChapter = false
    }

    private func highlightedParagraph(_ paragraph: String, selectedText: String, colorHex: String) -> Text {
        var attr = AttributedString(paragraph)
        attr.foregroundColor = BookEchoTheme.textPrimary(scheme)

        let trimmed = selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            if let range = attr.range(of: trimmed) {
                attr[range].backgroundColor = Color(hex: colorHex).opacity(0.27)
                attr[range].underlineStyle = .single
                attr[range].underlineColor = NSColor(Color(hex: colorHex))
                attr[range].font = BookEchoTheme.quoteFont(size: 15.5).bold()
            } else {
                // 容忍空白符/换行差异的二次匹配
                let tokens = trimmed.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
                if !tokens.isEmpty && tokens.count <= 150 {
                    let pattern = tokens.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "\\s*")
                    if let regex = try? NSRegularExpression(pattern: pattern),
                       let match = regex.firstMatch(in: paragraph, range: NSRange(paragraph.startIndex..., in: paragraph)),
                       let swiftRange = Range(match.range, in: paragraph),
                       let lower = AttributedString.Index(swiftRange.lowerBound, within: attr),
                       let upper = AttributedString.Index(swiftRange.upperBound, within: attr) {
                        attr[lower..<upper].backgroundColor = Color(hex: colorHex).opacity(0.27)
                        attr[lower..<upper].underlineStyle = .single
                        attr[lower..<upper].underlineColor = NSColor(Color(hex: colorHex))
                        attr[lower..<upper].font = BookEchoTheme.quoteFont(size: 15.5).bold()
                    }
                }
            }
        }
        return Text(attr)
    }

    private func copyFullContext(_ context: HighlightContextResult) {
        var parts = context.beforeParagraphs
        parts.append("【原文划线】\(context.currentParagraph.isEmpty ? context.selectedText : context.currentParagraph)")
        parts.append(contentsOf: context.afterParagraphs)
        parts.append("——《\(bookTitle)》\(annotation.chapterTitle.isEmpty ? "" : " · \(annotation.chapterTitle)")")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(parts.joined(separator: "\n\n"), forType: .string)
        copiedContext = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            copiedContext = false
        }
    }

    private func unavailableMessage(_ reason: ContextUnavailableReason?) -> String {
        switch reason {
        case .fileNotDownloaded:
            return "此书籍为 iCloud 在线资源，未在本地发现解压 .epub 文件包"
        case .drmProtected, .notFound, .none:
            return "受 Apple Books DRM 保护或未找到对应章节原文，已为您呈现完整划线内容"
        }
    }
}
