import SwiftUI
import AppKit
import BookEchoCore

enum QuoteCardTheme: String, CaseIterable, Identifiable {
    case classic = "经典纸书"
    case swiss = "瑞士极简"
    case obsidian = "暗夜流光"
    case sage = "森林晨雾"

    var id: String { rawValue }

    var bgColor: Color {
        switch self {
        case .classic: return Color(hex: "#FAF7F2")
        case .swiss: return .white
        case .obsidian: return Color(hex: "#141413")
        case .sage: return Color(hex: "#EBF0EC")
        }
    }

    var textColor: Color {
        switch self {
        case .classic: return Color(hex: "#1E1D1A")
        case .swiss: return .black
        case .obsidian: return Color(hex: "#EAE6DF")
        case .sage: return Color(hex: "#1C2820")
        }
    }

    var subTextColor: Color {
        switch self {
        case .classic: return Color(hex: "#6E6A63")
        case .swiss: return Color(hex: "#737373")
        case .obsidian: return Color(hex: "#9A958C")
        case .sage: return Color(hex: "#4A5D50")
        }
    }

    var borderColor: Color {
        switch self {
        case .classic: return Color(hex: "#E6E1D6")
        case .swiss: return .black
        case .obsidian: return Color(hex: "#302F2C")
        case .sage: return Color(hex: "#D1DDD3")
        }
    }
}

/// 1:1 还原 Electron 版 `QuoteCardModal.tsx`（金句卡片设计工坊 + 2.5x 高清 PNG 导出）
struct QuoteCardSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let annotation: AnnotationItem
    let onNotify: (String) -> Void

    @State private var theme: QuoteCardTheme = .classic
    @State private var showNote = true
    @State private var isEditingContent = false
    @State private var customQuote: String
    @State private var customNote: String
    @State private var customBookTitle: String
    @State private var customAuthor: String
    @State private var customWatermark: String = "BookEcho"
    @State private var isCopied = false
    @State private var isSaved = false

    init(annotation: AnnotationItem, onNotify: @escaping (String) -> Void) {
        self.annotation = annotation
        self.onNotify = onNotify
        self._customQuote = State(initialValue: annotation.selectedText)
        let initialNote = !annotation.customNote.isEmpty ? annotation.customNote : (annotation.note ?? "")
        self._customNote = State(initialValue: initialNote)
        self._customBookTitle = State(initialValue: annotation.bookTitle ?? "未知书籍")
        self._customAuthor = State(initialValue: annotation.author ?? "未知作者")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("金句卡片设计工坊")
                    .font(BookEchoTheme.quoteFont(size: 18))
                    .fontWeight(.bold)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .padding(6)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }

            Divider()

            // 模板与控制栏
            HStack {
                HStack(spacing: 6) {
                    Text("主题模板:")
                        .font(.system(size: 12))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    ForEach(QuoteCardTheme.allCases) { item in
                        let isSel = theme == item
                        Button(item.rawValue) {
                            theme = item
                        }
                        .font(.system(size: 12, weight: isSel ? .medium : .regular))
                        .foregroundStyle(isSel ? .white : BookEchoTheme.textPrimary(scheme))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(isSel ? BookEchoTheme.accent(scheme) : BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 6))
                        .buttonStyle(.plain)
                    }
                }

                Spacer()

                Toggle("展示批注/思考", isOn: $showNote)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))

                Button {
                    isEditingContent.toggle()
                } label: {
                    Label(isEditingContent ? "收起文案微调" : "微调文案", systemImage: "pencil")
                        .font(.system(size: 12, weight: isEditingContent ? .medium : .regular))
                        .foregroundStyle(isEditingContent ? BookEchoTheme.accent(scheme) : BookEchoTheme.textMuted(scheme))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(isEditingContent ? BookEchoTheme.accent(scheme).opacity(0.14) : BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }

            if isEditingContent {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("自由微调金句卡片展示文案（不影响原始笔记）：")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        Spacer()
                        Button {
                            customQuote = annotation.selectedText
                            customNote = !annotation.customNote.isEmpty ? annotation.customNote : (annotation.note ?? "")
                            customBookTitle = annotation.bookTitle ?? "未知书籍"
                            customAuthor = annotation.author ?? "未知作者"
                            customWatermark = "BookEcho"
                        } label: {
                            Label("还原", systemImage: "arrow.counterclockwise")
                                .font(.system(size: 11))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        }
                        .buttonStyle(.plain)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("金句正文")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            TextEditor(text: $customQuote)
                                .font(.system(size: 12.5))
                                .scrollContentBackground(.hidden)
                                .frame(height: 54)
                                .padding(6)
                                .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
                        }

                        HStack(spacing: 10) {
                            labeledInputField(title: "批注 / 感悟短评", placeholder: "输入延伸批注...", text: $customNote)
                            labeledInputField(title: "书籍标题", placeholder: "输入书籍标题...", text: $customBookTitle)
                        }

                        HStack(spacing: 10) {
                            labeledInputField(title: "作者", placeholder: "输入作者...", text: $customAuthor)
                            labeledInputField(title: "底部角标", placeholder: "BookEcho", text: $customWatermark)
                        }
                    }
                }
                .padding(12)
                .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
            }

            // 预览区
            ScrollView {
                cardPreview
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }

            Divider()

            // 底部导出操作栏
            HStack(spacing: 10) {
                Spacer()
                BookEchoButton(
                    title: isCopied ? "已复制高清图片" : "复制高清图片",
                    systemImage: isCopied ? "checkmark" : "doc.on.doc",
                    iconColor: isCopied ? Color(hex: "#10B981") : nil,
                    variant: .secondary,
                    horizontalPadding: 14,
                    verticalPadding: 7,
                    cornerRadius: 8,
                    fontSize: 12
                ) {
                    copyCardImage()
                }

                BookEchoButton(
                    title: isSaved ? "已保存 PNG" : "保存 PNG 图片",
                    systemImage: isSaved ? "checkmark" : "arrow.down.circle",
                    variant: .primary,
                    horizontalPadding: 16,
                    verticalPadding: 7,
                    cornerRadius: 8,
                    fontSize: 12
                ) {
                    saveCardImage()
                }
            }
        }
        .padding(22)
        .frame(width: 680, height: isEditingContent ? 690 : 540)
        .background(BookEchoTheme.cardBg(scheme))
    }

    private func labeledInputField(title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(BookEchoTheme.textMuted(scheme))
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var cardPreview: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("“")
                .font(BookEchoTheme.quoteFont(size: 40))
                .foregroundStyle(theme.subTextColor.opacity(0.45))
                .padding(.bottom, -24)

            Text(customQuote)
                .font(BookEchoTheme.quoteFont(size: 19))
                .lineSpacing(8)
                .foregroundStyle(theme.textColor)
                .fixedSize(horizontal: false, vertical: true)

            if showNote && !customNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    Rectangle()
                        .fill(theme.subTextColor.opacity(0.45))
                        .frame(width: 2.5)
                    Text(customNote)
                        .font(.system(size: 13))
                        .lineSpacing(4)
                        .foregroundStyle(theme.subTextColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Rectangle()
                .fill(theme.borderColor)
                .frame(height: 1)

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("《\(customBookTitle)》")
                        .font(BookEchoTheme.quoteFont(size: 13.5))
                        .fontWeight(.bold)
                        .foregroundStyle(theme.textColor)
                    Text(customAuthor)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.subTextColor)
                }
                Spacer()
                Text(customWatermark)
                    .font(.system(size: 11, weight: .medium, design: .serif))
                    .foregroundStyle(theme.subTextColor.opacity(0.75))
            }
        }
        .padding(32)
        .frame(width: 500, alignment: .leading)
        .background(theme.bgColor, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(theme.borderColor, lineWidth: theme == .swiss ? 1.5 : 1)
        )
        .shadow(color: Color.black.opacity(0.1), radius: 10, y: 4)
    }

    @MainActor
    private func renderCardPngData() -> Data? {
        let renderer = ImageRenderer(content: cardPreview.padding(16))
        renderer.scale = 2.5
        guard let nsImage = renderer.nsImage,
              let tiff = nsImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        return rep.representation(using: .png, properties: [:])
    }

    @MainActor
    private func copyCardImage() {
        guard let pngData = renderCardPngData() else {
            onNotify("生成图片失败")
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(pngData, forType: .png)
        isCopied = true
        onNotify("已将高清金句卡片复制到剪贴板")
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            isCopied = false
        }
    }

    @MainActor
    private func saveCardImage() {
        guard let pngData = renderCardPngData() else {
            onNotify("导出 PNG 图片失败")
            return
        }
        let safeTitle = customBookTitle
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "[/\\\\?%*:|\"<>]", with: "_", options: .regularExpression)
        let panel = NSSavePanel()
        panel.title = "保存高清金句卡片"
        panel.nameFieldStringValue = "\(safeTitle.isEmpty ? "BookEcho" : safeTitle)_金句卡片.png"
        panel.allowedContentTypes = [.png]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try pngData.write(to: url)
                isSaved = true
                onNotify("已保存至 \(url.lastPathComponent)")
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2))
                    isSaved = false
                }
            } catch {
                onNotify("保存失败：\(error.localizedDescription)")
            }
        }
    }
}
