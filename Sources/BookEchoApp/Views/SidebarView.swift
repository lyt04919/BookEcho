import SwiftUI
import AppKit
import BookEchoCore

/// 1:1 还原 Electron 版 `Sidebar.tsx` 的固定侧边栏
struct SidebarView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var scheme

    private var pinnedBooks: [BookItem] {
        let pinnedSet = Set(appState.activePinnedBookIds)
        return appState.activeBooks
            .filter { pinnedSet.contains($0.assetId) }
            .sorted { $0.highlightsCount > $1.highlightsCount }
    }

    private var booksWithNotes: [BookItem] {
        appState.activeBooks
            .filter { $0.highlightsCount > 0 }
            .sorted { $0.highlightsCount > $1.highlightsCount }
            .prefix(10)
            .map { $0 }
    }

    private var visibleChapters: [ChapterItem] {
        appState.onlyChaptersWithNotes
            ? appState.bookChapters.filter { $0.notesCount > 0 }
            : appState.bookChapters
    }

    var body: some View {
        VStack(spacing: 0) {
            // 1. 顶部固定区域：Traffic Lights 占位 + 品牌区 + 主导航
            VStack(alignment: .leading, spacing: 16) {
                Color.clear
                    .frame(height: 22)

                brandHeader

                if appState.selectedBook != nil {
                    Button {
                        appState.selectTab(.books)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.left")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(BookEchoTheme.accent(scheme))
                            Text("返回全部书架")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                        .shadow(color: Color.black.opacity(scheme == .dark ? 0.25 : 0.04), radius: 2, y: 1)
                    }
                    .buttonStyle(.plain)
                } else {
                    VStack(spacing: 4) {
                        navButton(
                            title: "全部书架",
                            systemImage: "book",
                            iconColor: BookEchoTheme.accent(scheme),
                            isSelected: appState.currentTab == .books && appState.selectedTag == nil
                        ) {
                            appState.selectTab(.books)
                        }

                        navButton(
                            title: "批注与星标",
                            systemImage: "quote.bubble",
                            iconColor: .purple,
                            isSelected: appState.currentTab == .starredNotes && appState.selectedTag == nil
                        ) {
                            appState.selectTab(.starredNotes)
                        }

                        navButton(
                            title: "全局搜索",
                            systemImage: "magnifyingglass",
                            iconColor: .blue,
                            isSelected: appState.currentTab == .search && appState.selectedTag == nil
                        ) {
                            appState.selectTab(.search)
                        }

                        navButton(
                            title: "知识网络",
                            systemImage: "point.3.connected.trianglepath.dotted",
                            iconColor: .orange,
                            badge: appState.activeTags.isEmpty ? nil : "\(appState.activeTags.count)",
                            isSelected: appState.currentTab == .graph || appState.selectedTag != nil
                        ) {
                            appState.selectTab(.graph)
                        }

                        navButton(
                            title: "阅读足迹",
                            systemImage: "chart.bar",
                            iconColor: Color(hex: "#059669"),
                            isSelected: appState.currentTab == .insights
                        ) {
                            appState.selectTab(.insights)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 12)

            // 2. 中间自适应滚动区：单书章节目录 / 重点笔记书单
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if appState.selectedBook != nil {
                        chapterSection
                    } else if !appState.activeBooks.isEmpty {
                        pinnedBooksSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            .frame(maxHeight: .infinity)

            // 3. 底部固定操作区
            VStack(spacing: 4) {
                Rectangle()
                    .fill(BookEchoTheme.border(scheme))
                    .frame(height: 1)
                    .padding(.bottom, 6)

                SidebarFooterAction(
                    title: appState.isLoading ? "正在同步数据..." : "同步最新划线",
                    systemImage: "arrow.clockwise",
                    iconColor: BookEchoTheme.accent(scheme),
                    textColor: BookEchoTheme.accent(scheme),
                    hoverBackground: BookEchoTheme.accent(scheme).opacity(0.1),
                    isDisabled: appState.isLoading
                ) {
                    appState.loadInitialData()
                }

                if appState.isDemoMode {
                    Button {
                        appState.toggleDemoMode()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 12))
                                .foregroundStyle(.orange)
                            Text("切回原生数据")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.orange)
                            Spacer()
                            Text("DEMO")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.18), in: Capsule())
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }

                SidebarFooterAction(
                    title: "偏好设置",
                    systemImage: "gearshape",
                    iconColor: BookEchoTheme.accent(scheme).opacity(0.85),
                    textColor: BookEchoTheme.textMuted(scheme),
                    hoverBackground: BookEchoTheme.textPrimary(scheme).opacity(0.05),
                    shortcutBadge: "⌘,"
                ) {
                    appState.showSettingsSheet = true
                }

                let isDark = appState.isDarkModeResolved(systemScheme: scheme)
                SidebarFooterAction(
                    title: isDark ? "浅色模式" : "深色夜读",
                    systemImage: isDark ? "sun.max" : "moon",
                    iconColor: isDark ? .orange : BookEchoTheme.textMuted(scheme),
                    textColor: BookEchoTheme.textMuted(scheme),
                    hoverBackground: BookEchoTheme.textPrimary(scheme).opacity(0.05)
                ) {
                    appState.toggleDarkMode(currentScheme: scheme)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .background(BookEchoTheme.sidebarBg(scheme))
    }

    private var brandHeader: some View {
        HStack(spacing: 10) {
            brandIconImage
                .frame(width: 32, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .shadow(color: Color.black.opacity(0.1), radius: 2, y: 1)

            VStack(alignment: .leading, spacing: 1) {
                Text("BookEcho")
                    .font(BookEchoTheme.quoteFont(size: 19))
                    .fontWeight(.bold)
                    .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                Text("个人读书精华馆")
                    .font(.system(size: 11.5))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
            }
            Spacer()
        }
        .padding(.horizontal, 6)
    }

    @ViewBuilder
    private var brandIconImage: some View {
        if let url = Bundle.main.url(forResource: "brand-icon", withExtension: "png"),
           let nsImg = NSImage(contentsOf: url) {
            Image(nsImage: nsImg)
                .resizable()
                .scaledToFill()
        } else {
            Image(systemName: "books.vertical.fill")
                .font(.system(size: 16))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(BookEchoTheme.accent(scheme))
        }
    }

    private func navButton(
        title: String,
        systemImage: String,
        iconColor: Color,
        badge: String? = nil,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        SidebarNavItem(
            title: title,
            systemImage: systemImage,
            iconColor: iconColor,
            badge: badge,
            isSelected: isSelected,
            action: action
        )
    }

    private var chapterSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 5) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 11))
                        .foregroundStyle(BookEchoTheme.accent(scheme))
                    Text("章节目录")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                }
                Spacer()
                if !appState.bookChapters.isEmpty {
                    Button {
                        appState.onlyChaptersWithNotes.toggle()
                    } label: {
                        Text(appState.onlyChaptersWithNotes ? "仅看有笔记" : "全部章节")
                            .font(.system(size: 10))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 6)

            if appState.bookChapters.isEmpty {
                Text("本书暂无可用章节目录（可能受 DRM 保护或暂未解析出目录结构）。")
                    .font(.system(size: 11))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(BookEchoTheme.drawerBg(scheme).opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4]))
                            .foregroundStyle(BookEchoTheme.border(scheme))
                    )
            } else if visibleChapters.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("当前暂无包含笔记的章节。")
                        .font(.system(size: 11))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    Button {
                        appState.onlyChaptersWithNotes = false
                    } label: {
                        Text("显示全部 \(appState.bookChapters.count) 个章节")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(BookEchoTheme.accent(scheme))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
                .background(BookEchoTheme.drawerBg(scheme).opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            } else {
                VStack(spacing: 2) {
                    ForEach(visibleChapters) { ch in
                        SidebarChapterRow(
                            chapter: ch,
                            isActive: appState.activeChapter == ch.title
                        ) {
                            appState.activeChapter = ch.title
                        }
                    }
                }
            }
        }
    }

    private var pinnedBooksSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 5) {
                    Image(systemName: "bookmark")
                        .font(.system(size: 11))
                        .foregroundStyle(BookEchoTheme.accent(scheme))
                    Text("重点笔记书单")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                }
                Spacer()
                if !pinnedBooks.isEmpty {
                    Text("\(pinnedBooks.count)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                }
            }
            .padding(.horizontal, 6)

            if pinnedBooks.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("暂未选择重点书籍，可在书架卡片或书籍详情页点按书签加入。")
                        .font(.system(size: 11))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .fixedSize(horizontal: false, vertical: true)

                    if !booksWithNotes.isEmpty {
                        Button {
                            appState.batchPinBooks(booksWithNotes.map(\.assetId))
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "plus")
                                    .font(.system(size: 10, weight: .bold))
                                Text("加入有笔记的 \(booksWithNotes.count) 本书")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundStyle(BookEchoTheme.accent(scheme))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .background(BookEchoTheme.drawerBg(scheme).opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4]))
                        .foregroundStyle(BookEchoTheme.border(scheme))
                )
            } else {
                VStack(spacing: 2) {
                    ForEach(pinnedBooks) { b in
                        PinnedBookRow(book: b)
                    }
                }
            }
        }
    }
}

private struct PinnedBookRow: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var scheme
    let book: BookItem
    @State private var isHovered = false

    var body: some View {
        HStack {
            Text(book.title)
                .font(BookEchoTheme.quoteFont(size: 12))
                .foregroundStyle(isHovered ? BookEchoTheme.accent(scheme) : BookEchoTheme.textMuted(scheme))
                .lineLimit(1)
            Spacer()
            HStack(spacing: 4) {
                Text("\(book.highlightsCount)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(BookEchoTheme.drawerBg(scheme), in: Capsule())

                if isHovered {
                    Button {
                        appState.togglePinBook(book.assetId)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    }
                    .buttonStyle(.plain)
                    .help("从重点书单移出")
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isHovered ? BookEchoTheme.textPrimary(scheme).opacity(0.05) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            appState.selectBook(book)
        }
    }
}

private struct SidebarNavItem: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    let systemImage: String
    let iconColor: Color
    let badge: String?
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 13.5))
                    .foregroundStyle(iconColor)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 13.5, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(
                        (isSelected || isHovered)
                            ? BookEchoTheme.textPrimary(scheme)
                            : BookEchoTheme.textMuted(scheme)
                    )
                Spacer()
                if let badge {
                    Text(badge)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(BookEchoTheme.drawerBg(scheme), in: Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                isSelected
                    ? BookEchoTheme.cardBg(scheme)
                    : (isHovered ? BookEchoTheme.textPrimary(scheme).opacity(0.05) : Color.clear),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .shadow(color: isSelected ? Color.black.opacity(scheme == .dark ? 0.25 : 0.06) : .clear, radius: 3, y: 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct SidebarChapterRow: View {
    @Environment(\.colorScheme) private var scheme
    let chapter: ChapterItem
    let isActive: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(chapter.title)
                    .font(BookEchoTheme.quoteFont(size: 12))
                    .foregroundStyle(
                        (isActive || isHovered)
                            ? BookEchoTheme.accent(scheme)
                            : BookEchoTheme.textMuted(scheme)
                    )
                    .lineLimit(1)
                Spacer()
                if chapter.notesCount > 0 {
                    Text("\(chapter.notesCount)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(BookEchoTheme.accent(scheme))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(BookEchoTheme.drawerBg(scheme), in: Capsule())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                isActive
                    ? BookEchoTheme.cardBg(scheme)
                    : (isHovered ? BookEchoTheme.textPrimary(scheme).opacity(0.05) : Color.clear),
                in: RoundedRectangle(cornerRadius: 6)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct SidebarFooterAction: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    let systemImage: String
    let iconColor: Color
    let textColor: Color
    let hoverBackground: Color
    var shortcutBadge: String? = nil
    var isDisabled: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 12))
                    .foregroundStyle(iconColor)
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(isHovered && textColor == BookEchoTheme.textMuted(scheme) ? BookEchoTheme.textPrimary(scheme) : textColor)
                Spacer()
                if let shortcutBadge {
                    Text(shortcutBadge)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme).opacity(0.8))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(BookEchoTheme.textPrimary(scheme).opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                isHovered && !isDisabled ? hoverBackground : Color.clear,
                in: RoundedRectangle(cornerRadius: 6)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover { isHovered = $0 }
    }
}
