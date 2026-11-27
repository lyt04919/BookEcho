import Foundation

/// Markdown 读书笔记导出器。
/// 支持标准 Markdown 与 Obsidian Callout + YAML Frontmatter 两种格式，以及跨书籍精选批注合集导出。
public enum MarkdownExporter {
    private static func escapeYamlString(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
    }

    private static func resolveColorLabel(_ colorKey: HighlightColor, semantics: [ColorSemanticConfig]?) -> String {
        if let custom = semantics?.first(where: { $0.colorKey == colorKey }) {
            let trimmed = custom.label.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return "\(colorKey.emojiIcon) \(trimmed)"
            }
        }
        return "\(colorKey.emojiIcon) \(colorKey.defaultLabel)"
    }

    /// 为多行文本每行统一添加前缀（默认 `> `）。
    public static func prefixLines(_ text: String, prefix: String = "> ") -> [String] {
        text.components(separatedBy: "\n").map { "\(prefix)\($0)" }
    }

    /// 按章节名称分组批注，保留原有顺序。
    public static func groupAnnotationsByChapter(_ annotations: [AnnotationItem]) -> [(chapter: String, items: [AnnotationItem])] {
        var order: [String] = []
        var grouped: [String: [AnnotationItem]] = [:]
        for anno in annotations {
            let chapter = anno.chapterTitle.isEmpty ? "默认章节" : anno.chapterTitle
            if grouped[chapter] == nil {
                order.append(chapter)
            }
            grouped[chapter, default: []].append(anno)
        }
        return order.map { ($0, grouped[$0] ?? []) }
    }

    /// 将单本书籍的高亮与批注格式化为标准 Markdown 文档。
    public static func formatStandardMarkdown(
        book: BookItem,
        annotations: [AnnotationItem],
        colorSemantics: [ColorSemanticConfig]? = nil
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateStyle = .medium

        var lines: [String] = [
            "# \(book.title)",
            "",
            "- **作者**：\(book.author ?? "未知")",
            "- **分类**：\(book.genre ?? "未分类")",
            "- **笔记总数**：\(annotations.count) 条",
            "- **导出时间**：\(formatter.string(from: Date()))",
            "",
            "---",
            ""
        ]

        for (chapter, items) in groupAnnotationsByChapter(annotations) {
            lines.append("## \(chapter)")
            lines.append("")
            for item in items {
                let star = item.isStarred ? "⭐ " : ""
                let colorTag = colorSemantics != nil ? "`\(resolveColorLabel(item.colorKey, semantics: colorSemantics))` " : ""
                lines.append(contentsOf: prefixLines("\(star)\(colorTag)\(item.selectedText)"))
                lines.append(">")
                if let note = item.note, !note.isEmpty {
                    lines.append(contentsOf: prefixLines("**批注**：\(note)"))
                }
                if !item.customNote.isEmpty {
                    lines.append(contentsOf: prefixLines("**延伸思考**：\(item.customNote)"))
                }
                if !item.tags.isEmpty {
                    let tagLine = item.tags.map { "`#\($0)`" }.joined(separator: " ")
                    lines.append("> **标签**：\(tagLine)")
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// 将单本书籍的高亮与批注格式化为 Obsidian Callout + YAML Frontmatter 格式。
    public static func formatObsidianMarkdown(
        book: BookItem,
        annotations: [AnnotationItem],
        colorSemantics: [ColorSemanticConfig]? = nil
    ) -> String {
        let iso = ISO8601DateFormatter().string(from: Date())
        var lines: [String] = [
            "---",
            "title: \"\(escapeYamlString(book.title))\"",
            "author: \"\(escapeYamlString(book.author ?? "未知"))\"",
            "highlights_count: \(annotations.count)",
            "exported_at: \"\(iso)\"",
            "tags:",
            "  - books/highlights",
            "---",
            "",
            "# \(book.title)",
            ""
        ]

        for (chapter, items) in groupAnnotationsByChapter(annotations) {
            lines.append("## \(chapter)")
            lines.append("")
            for item in items {
                let calloutHeader = resolveColorLabel(item.colorKey, semantics: colorSemantics)
                let star = item.isStarred ? "⭐ " : ""
                lines.append("> [!quote] \(calloutHeader)")
                lines.append(contentsOf: prefixLines("\(star)\(item.selectedText)"))
                if let note = item.note, !note.isEmpty {
                    lines.append("> ")
                    lines.append(contentsOf: prefixLines("**想法**：\(note)"))
                }
                if !item.customNote.isEmpty {
                    lines.append("> ")
                    lines.append(contentsOf: prefixLines("**扩展**：\(item.customNote)"))
                }
                if !item.tags.isEmpty {
                    lines.append("> ")
                    lines.append("> \(item.tags.map { "#\($0)" }.joined(separator: " "))")
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// 将跨书籍精选批注合集导出为 Markdown 文档。
    public static func formatCollectionMarkdown(
        collectionTitle: String,
        annotations: [AnnotationItem],
        format: ExportFormat,
        colorSemantics: [ColorSemanticConfig]? = nil
    ) -> String {
        var lines: [String] = []
        if format == .obsidian {
            let iso = ISO8601DateFormatter().string(from: Date())
            lines.append(contentsOf: [
                "---",
                "title: \"\(escapeYamlString(collectionTitle))\"",
                "highlights_count: \(annotations.count)",
                "exported_at: \"\(iso)\"",
                "tags:",
                "  - books/highlights",
                "  - books/starred_notes",
                "---",
                ""
            ])
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateStyle = .medium

        lines.append("# \(collectionTitle)")
        lines.append("")
        lines.append("> 汇聚全书库精选思考 · 共收录 \(annotations.count) 条批注与星标 · 导出时间：\(formatter.string(from: Date()))")
        lines.append("")

        var bookOrder: [String] = []
        var byBook: [String: [AnnotationItem]] = [:]
        for item in annotations {
            let bTitle = item.bookTitle ?? "未知书籍"
            if byBook[bTitle] == nil { bookOrder.append(bTitle) }
            byBook[bTitle, default: []].append(item)
        }

        for bTitle in bookOrder {
            lines.append("## 《\(bTitle)》")
            lines.append("")
            for (chapter, items) in groupAnnotationsByChapter(byBook[bTitle] ?? []) {
                lines.append("### \(chapter)")
                lines.append("")
                for item in items {
                    let star = item.isStarred ? "⭐ " : ""
                    if format == .obsidian {
                        let calloutHeader = resolveColorLabel(item.colorKey, semantics: colorSemantics)
                        lines.append("> [!quote] \(calloutHeader)")
                        lines.append(contentsOf: prefixLines("\(star)\(item.selectedText)"))
                        if let note = item.note, !note.isEmpty {
                            lines.append("> ")
                            lines.append(contentsOf: prefixLines("**想法**：\(note)"))
                        }
                        if !item.customNote.isEmpty {
                            lines.append("> ")
                            lines.append(contentsOf: prefixLines("**延伸思考**：\(item.customNote)"))
                        }
                        if !item.tags.isEmpty {
                            lines.append("> ")
                            lines.append("> 标签：\(item.tags.map { "#\($0)" }.joined(separator: " "))")
                        }
                    } else {
                        lines.append(contentsOf: prefixLines("\(star)\(item.selectedText)"))
                        lines.append(">")
                        if let note = item.note, !note.isEmpty {
                            lines.append(contentsOf: prefixLines("**批注**：\(note)"))
                        }
                        if !item.customNote.isEmpty {
                            lines.append(contentsOf: prefixLines("**延伸思考**：\(item.customNote)"))
                        }
                        if !item.tags.isEmpty {
                            lines.append("> **标签**：\(item.tags.map { "#\($0)" }.joined(separator: " "))")
                        }
                    }
                    lines.append("")
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}
