import SwiftUI
import BookEchoCore

/// 1:1 还原 Electron 版 `ExportModal.tsx`
struct ExportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let target: ExportTarget
    let defaultFormat: ExportFormat
    let onConfirm: (ExportFormat) -> Void

    @State private var selectedFormat: ExportFormat

    init(target: ExportTarget, defaultFormat: ExportFormat, onConfirm: @escaping (ExportFormat) -> Void) {
        self.target = target
        self.defaultFormat = defaultFormat
        self.onConfirm = onConfirm
        self._selectedFormat = State(initialValue: defaultFormat)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("导出 Markdown 笔记")
                    .font(BookEchoTheme.quoteFont(size: 18))
                    .fontWeight(.bold)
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
                .keyboardShortcut(.cancelAction)
            }

            Rectangle().fill(BookEchoTheme.border(scheme)).frame(height: 1)

            VStack(alignment: .leading, spacing: 12) {
                Text("正在导出《\(target.displayTitle)》的全部高亮、批注与延伸思考：")
                    .font(.system(size: 12.5))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))

                formatCard(
                    format: .obsidian,
                    title: "Obsidian 知识库增强格式（推荐）",
                    desc: "包含 YAML Frontmatter 标头、[!quote] Callout 色彩语义高亮块，无缝融入个人双链网状知识库。"
                )

                formatCard(
                    format: .standard,
                    title: "标准通用精排 Markdown",
                    desc: "通用语法，兼容 Notion、Typora、GitHub 与常见博客平台，无任何扩展语法依赖。"
                )
            }

            HStack {
                Spacer()
                Button("取消") {
                    dismiss()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                .padding(.horizontal, 8)

                Button {
                    let chosen = selectedFormat
                    dismiss()
                    onConfirm(chosen)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 12.5))
                        Text("选择位置并保存")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(BookEchoTheme.accent(scheme), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(24)
        .frame(width: 460)
        .background(BookEchoTheme.cardBg(scheme))
    }

    private func formatCard(format: ExportFormat, title: String, desc: String) -> some View {
        let isSel = selectedFormat == format
        return Button {
            selectedFormat = format
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isSel ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(isSel ? BookEchoTheme.accent(scheme) : BookEchoTheme.textMuted(scheme))
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                    Text(desc)
                        .font(.system(size: 11.5))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(14)
            .background(isSel ? BookEchoTheme.drawerBg(scheme) : BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSel ? BookEchoTheme.accent(scheme) : BookEchoTheme.border(scheme), lineWidth: isSel ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}
