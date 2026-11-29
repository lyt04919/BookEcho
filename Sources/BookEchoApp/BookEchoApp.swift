import SwiftUI
import AppKit

/// BookEcho 原生 macOS 应用入口（采用 hiddenTitleBar 还原沉浸式无边框窗体）
@main
struct BookEchoApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
                .preferredColorScheme(appState.themeMode.colorScheme)
                .frame(minWidth: 900, minHeight: 600)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1200, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appSettings) {
                Button("偏好设置...") {
                    appState.openSettings(tab: .general)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandMenu("书库") {
                Button("同步最新划线") {
                    appState.loadInitialData()
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("精选与检索") {
                    appState.selectedBook = nil
                    appState.selectedTag = nil
                    appState.currentTab = .search
                }
                .keyboardShortcut("k", modifiers: .command)

                Divider()

                Button(appState.isSidebarCollapsed ? "展开侧边栏" : "收起侧边栏") {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        appState.isSidebarCollapsed.toggle()
                    }
                }
                .keyboardShortcut("s", modifiers: [.command, .option])
            }
        }
    }
}
