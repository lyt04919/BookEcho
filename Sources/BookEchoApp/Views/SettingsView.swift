import SwiftUI
import AppKit
import BookEchoCore

private struct SemanticPreset: Identifiable {
    let id: String
    let name: String
    let description: String
    let labels: [HighlightColor: String]
}

private let semanticPresets: [SemanticPreset] = [
    SemanticPreset(
        id: "default",
        name: "经典精读流",
        description: "兼顾论点提炼、实践落地与深度反思",
        labels: [
            .yellow: "核心论点", .green: "行动与实践", .blue: "概念与背景",
            .pink: "灵感与金句", .purple: "存疑与深思", .underline: "重点下划线"
        ]
    ),
    SemanticPreset(
        id: "zettelkasten",
        name: "卡片盒写作流",
        description: "面向输出与知识卡片拆解（Zettelkasten）",
        labels: [
            .yellow: "永久观点", .green: "方法拆解", .blue: "事实数据",
            .pink: "精彩金句", .purple: "反驳与质疑", .underline: "待核实考证"
        ]
    ),
    SemanticPreset(
        id: "language",
        name: "外语精学流",
        description: "适合英文原版与外语精读词汇句法归类",
        labels: [
            .yellow: "核心生词", .green: "地道搭配", .blue: "语法句型",
            .pink: "精彩修辞", .purple: "文化背景", .underline: "易错难点"
        ]
    )
]

/// 1:1 还原 Electron 版 `SettingsModal.tsx`（760×580 双栏 5-Tab 偏好设置）
struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    var initialTab: SettingsTabId = .general

    @State private var activeTab: SettingsTabId = .general
    @State private var colorDraft: [ColorSemanticConfig] = []
    @State private var isColorSaved = false
    @State private var colorResetNotice: String? = nil
    @State private var copiedGithub = false
    @State private var pendingAction: PendingUnsavedAction?

    private enum PendingUnsavedAction {
        case close
        case switchTab(SettingsTabId)
    }

    private var hasUnsavedColors: Bool {
        colorDraft.contains { draft in
            guard let origin = appState.colorSemantics.first(where: { $0.colorKey == draft.colorKey }) else {
                return true
            }
            return origin.label != draft.label || origin.hexColor != draft.hexColor
        }
    }

    private var colorCounts: [HighlightColor: Int] {
        var map: [HighlightColor: Int] = [:]
        for a in appState.activeAnnotations {
            map[a.colorKey, default: 0] += 1
        }
        return map
    }

    var body: some View {
        HStack(spacing: 0) {
            // 左侧垂直 Tab 栏 (200pt)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12))
                        .foregroundStyle(BookEchoTheme.accent(scheme))
                    Text("偏好设置")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                tabButton(.general, icon: "slider.horizontal.3")
                tabButton(.highlights, icon: "paintpalette", showDot: hasUnsavedColors)
                tabButton(.storage, icon: "internaldrive")
                tabButton(.export, icon: "doc.text")
                tabButton(.about, icon: "info.circle")

                Spacer()

                HStack(spacing: 4) {
                    Text("按")
                    Text("Esc")
                        .font(.system(size: 10, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(BookEchoTheme.textPrimary(scheme).opacity(0.07), in: RoundedRectangle(cornerRadius: 4))
                    Text("退出")
                }
                .font(.system(size: 11))
                .foregroundStyle(BookEchoTheme.textMuted(scheme).opacity(0.75))
                .padding(.horizontal, 12)
            }
            .padding(16)
            .frame(width: 204)
            .background(BookEchoTheme.drawerBg(scheme))

            Rectangle().fill(BookEchoTheme.border(scheme)).frame(width: 1)

            // 右侧设置详情面板
            VStack(spacing: 0) {
                HStack {
                    Text(panelTitle)
                        .font(BookEchoTheme.quoteFont(size: 16))
                        .fontWeight(.bold)
                        .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                    Spacer()
                    Button {
                        requestClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            .padding(6)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)

                Rectangle().fill(BookEchoTheme.border(scheme)).frame(height: 1)

                if pendingAction != nil {
                    unsavedBanner
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch activeTab {
                        case .general: generalTab
                        case .highlights: highlightsTab
                        case .storage: storageTab
                        case .export: exportTab
                        case .about: aboutTab
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .background(BookEchoTheme.cardBg(scheme))
        }
        .frame(width: 760, height: 580)
        .onAppear {
            activeTab = initialTab
            syncDraftFromState()
        }
    }

    private var panelTitle: String {
        switch activeTab {
        case .general: return "外观与偏好"
        case .highlights: return "高亮色彩语义配置"
        case .storage: return "数据源与本地存储"
        case .export: return "Markdown 导出配置"
        case .about: return "关于 BookEcho"
        }
    }

    private func tabButton(_ tab: SettingsTabId, icon: String, showDot: Bool = false) -> some View {
        let isSel = activeTab == tab
        return Button {
            if tab == activeTab { return }
            if activeTab == .highlights && hasUnsavedColors {
                pendingAction = .switchTab(tab)
            } else {
                pendingAction = nil
                activeTab = tab
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .frame(width: 16)
                Text(tab.title)
                    .font(.system(size: 12.5, weight: isSel ? .medium : .regular))
                Spacer()
                if showDot {
                    Circle()
                        .fill(BookEchoTheme.accent(scheme))
                        .frame(width: 6, height: 6)
                }
            }
            .foregroundStyle(isSel ? BookEchoTheme.accent(scheme) : BookEchoTheme.textMuted(scheme))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(isSel ? BookEchoTheme.cardBg(scheme) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .shadow(color: isSel ? Color.black.opacity(0.05) : .clear, radius: 2, y: 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var unsavedBanner: some View {
        HStack {
            Text("「高亮色彩语义」有尚未保存的修改，是否保存？")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(scheme == .dark ? Color(hex: "#FDE68A") : Color(hex: "#92400E"))
            Spacer()
            Button("保存并继续") {
                saveColors()
                proceedPending()
            }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(BookEchoTheme.accent(scheme), in: RoundedRectangle(cornerRadius: 6))
            .buttonStyle(.plain)

            Button("放弃更改") {
                syncDraftFromState()
                proceedPending()
            }
            .font(.system(size: 11.5))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
            .buttonStyle(.plain)

            Button("留下") {
                pendingAction = nil
            }
            .font(.system(size: 11.5))
            .foregroundStyle(BookEchoTheme.textMuted(scheme))
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.12))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.orange.opacity(0.28)).frame(height: 1)
        }
    }

    // MARK: - Tab 1: 外观与偏好
    private var generalTab: some View {
        let isDark = appState.isDarkModeResolved(systemScheme: scheme)
        return VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("界面主题外观")
                    .font(.system(size: 12.5, weight: .semibold))

                HStack(spacing: 12) {
                    themeCard(
                        title: "浅色羊皮纸",
                        subtitle: "温润柔和纸张质感",
                        icon: "sun.max.fill",
                        iconBg: Color.orange.opacity(0.14),
                        iconColor: .orange,
                        isSelected: !isDark
                    ) {
                        appState.updateThemeMode(.light)
                    }

                    themeCard(
                        title: "深色夜读",
                        subtitle: "沉浸静心夜读模式",
                        icon: "moon.fill",
                        iconBg: Color(hex: "#1E293B"),
                        iconColor: .orange,
                        isSelected: isDark
                    ) {
                        appState.updateThemeMode(.dark)
                    }
                }
            }

            Rectangle().fill(BookEchoTheme.border(scheme)).frame(height: 1)

            VStack(alignment: .leading, spacing: 10) {
                Text("快捷键指引")
                    .font(.system(size: 12.5, weight: .semibold))

                shortcutRow(label: "打开 / 关闭偏好设置", keys: "⌘ ,")
                shortcutRow(label: "全局探索与检索", keys: "⌘ K")
                shortcutRow(label: "关闭弹窗 / 返回上一级", keys: "Esc")
            }
            .frame(maxWidth: 420)
        }
    }

    private func themeCard(
        title: String,
        subtitle: String,
        icon: String,
        iconBg: Color,
        iconColor: Color,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15))
                    .foregroundStyle(iconColor)
                    .frame(width: 34, height: 34)
                    .background(iconBg, in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                }
                Spacer()
            }
            .padding(14)
            .frame(width: 210)
            .background(isSelected ? BookEchoTheme.accent(scheme).opacity(0.07) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? BookEchoTheme.accent(scheme) : BookEchoTheme.border(scheme), lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func shortcutRow(label: String, keys: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(BookEchoTheme.textMuted(scheme))
            Spacer()
            Text(keys)
                .font(.system(size: 11, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Tab 2: 高亮色彩语义
    private var highlightsTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("为 Apple Books 中的划线色彩赋予思考维度标签与色彩映射：")
                    .font(.system(size: 12))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                Spacer()
                HStack(spacing: 6) {
                    ForEach(semanticPresets) { preset in
                        Button(preset.name) {
                            colorDraft = colorDraft.map { item in
                                ColorSemanticConfig(
                                    colorKey: item.colorKey,
                                    label: preset.labels[item.colorKey] ?? item.label,
                                    hexColor: item.hexColor
                                )
                            }
                            isColorSaved = false
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 6))
                        .buttonStyle(.plain)
                        .help(preset.description)
                    }
                }
            }

            VStack(spacing: 10) {
                ForEach(colorDraft.indices, id: \.self) { idx in
                    let item = colorDraft[idx]
                    let nativeName = nativeColorName(item.colorKey)
                    let cnt = colorCounts[item.colorKey] ?? 0
                    HStack(spacing: 12) {
                        Circle()
                            .fill(Color(hex: item.hexColor))
                            .frame(width: 16, height: 16)
                            .overlay(Circle().stroke(Color.black.opacity(0.1), lineWidth: 1))

                        VStack(alignment: .leading, spacing: 1) {
                            Text(nativeName)
                                .font(.system(size: 12, weight: .semibold))
                            Text(appState.activeAnnotations.isEmpty ? item.colorKey.rawValue : "\(cnt) 条高亮")
                                .font(.system(size: 10))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        }
                        .frame(width: 96, alignment: .leading)

                        TextField("输入含义标签...", text: Binding(
                            get: { colorDraft[idx].label },
                            set: {
                                colorDraft[idx].label = $0
                                isColorSaved = false
                            }
                        ))
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(BookEchoTheme.border(scheme), lineWidth: 1))

                        ColorPicker("", selection: Binding(
                            get: { Color(hex: colorDraft[idx].hexColor) },
                            set: { newColor in
                                if let hex = newColor.toHexString() {
                                    colorDraft[idx].hexColor = hex
                                    isColorSaved = false
                                }
                            }
                        ), supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: 28)

                        Text(item.hexColor)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            .frame(width: 58, alignment: .leading)
                    }
                    .padding(10)
                    .background(BookEchoTheme.drawerBg(scheme).opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
                }
            }

            HStack {
                Button {
                    colorDraft = HighlightColor.allCases.map {
                        ColorSemanticConfig(colorKey: $0, label: $0.defaultLabel, hexColor: $0.defaultHexColor)
                    }
                    isColorSaved = false
                } label: {
                    Label("恢复默认预设", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 12))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                }
                .buttonStyle(.plain)

                Spacer()

                if let colorResetNotice {
                    Text(colorResetNotice)
                        .font(.system(size: 11))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                } else if hasUnsavedColors && !isColorSaved {
                    Text("有未保存的改动")
                        .font(.system(size: 11))
                        .foregroundStyle(BookEchoTheme.accent(scheme))
                }

                Button {
                    saveColors()
                } label: {
                    HStack(spacing: 5) {
                        if isColorSaved {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                        }
                        Text(isColorSaved ? "保存成功" : "应用色彩设置")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(BookEchoTheme.accent(scheme), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Tab 3: 数据源与同步
    private var storageTab: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Apple Books 数据源目录")
                    .font(.system(size: 12.5, weight: .semibold))
                Text("BookEcho 默认以只读安全方式从 macOS 系统原生的 Apple Books Containers 提取划线与书籍元数据。")
                    .font(.system(size: 12))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(appState.customDataDir?.isEmpty == false ? appState.customDataDir! : "系统默认：~/Library/Containers/com.apple.iBooksX/...")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            .lineLimit(1)
                        Spacer()
                        Text(appState.customDataDir?.isEmpty == false ? "自定义备份" : "系统原生默认")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(appState.customDataDir?.isEmpty == false ? Color.blue : Color(hex: "#059669"))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                (appState.customDataDir?.isEmpty == false ? Color.blue : Color(hex: "#10B981")).opacity(0.12),
                                in: Capsule()
                            )
                    }

                    HStack(spacing: 10) {
                        BookEchoButton(
                            title: "更换数据源目录",
                            systemImage: "folder",
                            variant: .secondary,
                            horizontalPadding: 12,
                            verticalPadding: 6,
                            cornerRadius: 8,
                            fontSize: 12
                        ) {
                            appState.selectCustomDataDir()
                        }

                        if appState.customDataDir?.isEmpty == false {
                            Button("恢复系统默认路径") {
                                appState.resetCustomDataDir()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        }
                    }
                }
                .padding(14)
                .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
            }

            Rectangle().fill(BookEchoTheme.border(scheme)).frame(height: 1)

            VStack(alignment: .leading, spacing: 10) {
                Text("当前知识库概览")
                    .font(.system(size: 12.5, weight: .semibold))
                HStack(spacing: 12) {
                    overviewStat(label: "收录书籍", value: "\(appState.activeBooks.count) 本")
                    overviewStat(label: "累计高亮", value: "\(appState.activeAnnotations.count) 条")
                    overviewStat(label: "概念标签", value: "\(appState.activeTags.count) 个")
                }
            }

            Rectangle().fill(BookEchoTheme.border(scheme)).frame(height: 1)

            VStack(alignment: .leading, spacing: 8) {
                Text("体验测试数据 (Demo Mode)")
                    .font(.system(size: 12.5, weight: .semibold))
                Text("一键载入《纳瓦尔宝典》《穷查理宝典》《思考，快与慢》等精选书籍与跨书知识网络样本，便于快速体验全部功能。")
                    .font(.system(size: 12))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))

                HStack {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(.orange)
                        Text("当前状态：\(appState.isDemoMode ? "体验模式运行中" : "使用原生真实数据")")
                            .font(.system(size: 12, weight: .medium))
                    }
                    Spacer()
                    Button(appState.isDemoMode ? "切回原生真实数据" : "载入体验数据") {
                        appState.toggleDemoMode()
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(appState.isDemoMode ? Color.orange : BookEchoTheme.accent(scheme), in: RoundedRectangle(cornerRadius: 8))
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
            }
        }
    }

    private func overviewStat(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(BookEchoTheme.textMuted(scheme))
            Text(value)
                .font(BookEchoTheme.quoteFont(size: 17))
                .fontWeight(.bold)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(BookEchoTheme.border(scheme).opacity(0.6), lineWidth: 1))
    }

    // MARK: - Tab 4: Markdown 导出
    private var exportTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Markdown 导出格式偏好")
                .font(.system(size: 12.5, weight: .semibold))
            Text("导出整书或精选星标为 Markdown 时所采用的卡片与引用语法：")
                .font(.system(size: 12))
                .foregroundStyle(BookEchoTheme.textMuted(scheme))

            exportOptionCard(
                format: .obsidian,
                title: "Obsidian 增强格式（推荐）",
                desc: "采用 > [!quote] Callout 块引用卡片与 YAML Frontmatter，天然兼容 Obsidian、Logseq、Notion"
            )
            exportOptionCard(
                format: .standard,
                title: "标准 Markdown 引用格式",
                desc: "采用通用的 > 标准引用语法，可在任何基础 Markdown 编辑器中无差别渲染"
            )
        }
        .frame(maxWidth: 440, alignment: .leading)
    }

    private func exportOptionCard(format: ExportFormat, title: String, desc: String) -> some View {
        let isSel = appState.defaultExportFormat == format
        return Button {
            appState.updateExportFormat(format)
            appState.showToast("已更新默认导出格式")
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isSel ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSel ? BookEchoTheme.accent(scheme) : BookEchoTheme.textMuted(scheme))
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                    Text(desc)
                        .font(.system(size: 11.5))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(14)
            .background(isSel ? BookEchoTheme.accent(scheme).opacity(0.06) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSel ? BookEchoTheme.accent(scheme) : BookEchoTheme.border(scheme), lineWidth: isSel ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 5: 关于
    private var aboutTab: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 16) {
                Group {
                    if let url = Bundle.main.url(forResource: "brand-icon", withExtension: "png"),
                       let nsImg = NSImage(contentsOf: url) {
                        Image(nsImage: nsImg).resizable().scaledToFill()
                    } else {
                        Image(systemName: "books.vertical.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(.white)
                            .background(BookEchoTheme.accent(scheme))
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 14))

                VStack(alignment: .leading, spacing: 3) {
                    Text("BookEcho")
                        .font(BookEchoTheme.quoteFont(size: 20))
                        .fontWeight(.bold)
                    Text("个人读书精华馆 · Apple Books 原生笔记工作室")
                        .font(.system(size: 12))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    Text("v1.0.0 · Swift + SwiftUI Native")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme).opacity(0.8))
                }
            }

            Rectangle().fill(BookEchoTheme.border(scheme)).frame(height: 1)

            HStack(spacing: 10) {
                BookEchoButton(
                    title: "访问 GitHub 仓库",
                    systemImage: "arrow.up.right.square",
                    variant: .secondary,
                    horizontalPadding: 12,
                    verticalPadding: 6,
                    cornerRadius: 8,
                    fontSize: 12
                ) {
                    if let url = URL(string: "https://github.com/lyt04919/BookEcho") {
                        NSWorkspace.shared.open(url)
                    }
                }

                BookEchoButton(
                    title: copiedGithub ? "已复制链接" : "复制仓库地址",
                    systemImage: copiedGithub ? "checkmark" : "doc.on.doc",
                    iconColor: copiedGithub ? Color(hex: "#10B981") : nil,
                    variant: .secondary,
                    horizontalPadding: 12,
                    verticalPadding: 6,
                    cornerRadius: 8,
                    fontSize: 12
                ) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("https://github.com/lyt04919/BookEcho", forType: .string)
                    copiedGithub = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(2))
                        copiedGithub = false
                    }
                }
            }
        }
    }

    // MARK: - 辅助逻辑
    private func nativeColorName(_ key: HighlightColor) -> String {
        switch key {
        case .yellow: return "黄色高亮"
        case .green: return "绿色高亮"
        case .blue: return "蓝色高亮"
        case .pink: return "粉色高亮"
        case .purple: return "紫色高亮"
        case .underline: return "红色下划线"
        }
    }

    private func syncDraftFromState() {
        colorDraft = HighlightColor.allCases.map { def in
            appState.colorSemantics.first(where: { $0.colorKey == def })
                ?? ColorSemanticConfig(colorKey: def, label: def.defaultLabel, hexColor: def.defaultHexColor)
        }
    }

    private func saveColors() {
        var hadBlank = false
        let sanitized = colorDraft.map { item -> ColorSemanticConfig in
            let trimmed = item.label.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { hadBlank = true }
            return ColorSemanticConfig(
                colorKey: item.colorKey,
                label: trimmed.isEmpty ? item.colorKey.defaultLabel : trimmed,
                hexColor: item.hexColor
            )
        }
        colorDraft = sanitized
        appState.saveColorSemantics(sanitized)
        colorResetNotice = hadBlank ? "空白标签已自动恢复为默认名称" : nil
        isColorSaved = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            isColorSaved = false
        }
        if hadBlank {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3.2))
                colorResetNotice = nil
            }
        }
    }

    private func requestClose() {
        if activeTab == .highlights && hasUnsavedColors {
            pendingAction = .close
        } else {
            dismiss()
        }
    }

    private func proceedPending() {
        let act = pendingAction
        pendingAction = nil
        switch act {
        case .close: dismiss()
        case let .switchTab(t): activeTab = t
        case .none: break
        }
    }
}
