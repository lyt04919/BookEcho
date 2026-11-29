import SwiftUI
import BookEchoCore

/// 主窗口布局：1:1 还原 Electron 版固定 240pt 侧边栏 + 1px 分割线 + 右侧主内容区（含 Demo 横幅与导出/设置弹窗）
struct ContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        @Bindable var state = appState

        ZStack(alignment: .bottom) {
            HStack(spacing: 0) {
                if !appState.isSidebarCollapsed {
                    SidebarView()
                        .frame(width: 240)
                        .transition(.move(edge: .leading))

                    Rectangle()
                        .fill(BookEchoTheme.border(scheme))
                        .frame(width: 1)
                }

                VStack(spacing: 0) {
                    if appState.isDemoMode {
                        demoBanner
                    }

                    detailContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(BookEchoTheme.paperBg(scheme))
                .overlay(alignment: .topLeading) {
                    if appState.isSidebarCollapsed {
                        BookEchoHoverIconButton(
                            systemImage: "sidebar.left",
                            fontSize: 13,
                            helpText: "展开侧边栏 (⌥⌘S)"
                        ) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                appState.isSidebarCollapsed = false
                            }
                        }
                        .padding(.leading, 78)
                        .padding(.top, 6)
                    }
                }
            }
            .animation(.easeInOut(duration: 0.2), value: appState.isSidebarCollapsed)
            .ignoresSafeArea(.container, edges: .top)
            .sheet(isPresented: $state.showSettingsSheet) {
                SettingsView(initialTab: appState.settingsInitialTab)
                    .environment(appState)
                    .preferredColorScheme(appState.themeMode.colorScheme)
            }
            .sheet(item: $state.exportingTarget) { target in
                ExportSheet(
                    target: target,
                    defaultFormat: appState.defaultExportFormat
                ) { format in
                    appState.updateExportFormat(format)
                    switch target {
                    case let .book(book):
                        appState.exportBookMarkdown(book: book, format: format)
                    case let .collection(title, annotations):
                        appState.exportCollectionMarkdown(title: title, annotations: annotations, format: format)
                    }
                }
                .preferredColorScheme(appState.themeMode.colorScheme)
            }

            if let msg = appState.toastMessage {
                Text(msg)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Color.black.opacity(0.84), in: Capsule())
                    .padding(.bottom, 22)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: appState.toastMessage)
    }

    private var demoBanner: some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 13))
                    .foregroundStyle(.orange)
                Text("正在体验精品测试数据：已预置精选书籍与跨书互联标签，可在「知识网络」探索交织星图。")
                    .font(.system(size: 12))
                    .foregroundStyle(scheme == .dark ? Color(hex: "#FCD34D") : Color(hex: "#B45309"))
            }
            Spacer()
            Button {
                appState.toggleDemoMode()
            } label: {
                HStack(spacing: 4) {
                    Text("切回原生书库")
                        .font(.system(size: 12, weight: .medium))
                    Image(systemName: "xmark")
                        .font(.system(size: 11))
                }
                .foregroundStyle(scheme == .dark ? Color(hex: "#FDE68A") : Color(hex: "#92400E"))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 9)
        .background(Color.orange.opacity(0.11))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.orange.opacity(0.22)).frame(height: 1)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        if appState.hasPermissionError && !appState.isDemoMode {
            PermissionGuideView()
        } else if let selectedBook = appState.selectedBook {
            BookDetailView(book: selectedBook)
        } else {
            switch appState.currentTab {
            case .books:
                BookshelfView()
            case .search:
                GlobalSearchView()
            case .graph:
                KnowledgeGraphView()
            case .insights:
                InsightsView()
            }
        }
    }
}
