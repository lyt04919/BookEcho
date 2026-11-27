import { BookItem, AnnotationItem, HighlightColor, ColorSemanticConfig } from '../types/ipc';

const COLOR_ICONS: Record<HighlightColor, string> = {
  yellow: '🟡',
  green: '🟢',
  blue: '🔵',
  pink: '🌸',
  purple: '🟣',
  underline: '🔴'
};

const COLOR_EMOJIS: Record<HighlightColor, string> = {
  yellow: '🟡 核心论点',
  green: '🟢 行动与实践',
  blue: '🔵 概念与背景',
  pink: '🌸 灵感与金句',
  purple: '🟣 存疑与深思',
  underline: '🔴 重点下划线'
};

/**
 * Markdown 读书笔记导出器。
 * 支持标准 Markdown 与 Obsidian Callout + YAML Frontmatter 两种格式的导出，以及全书库精选合集导出。
 */
export class MarkdownExporter {
  private static escapeYamlString(value: string): string {
    return value
      .replace(/\\/g, '\\\\')
      .replace(/"/g, '\\"')
      .replace(/\r?\n/g, ' ');
  }

  private static resolveColorLabel(
    colorKey: HighlightColor,
    colorSemantics?: ColorSemanticConfig[]
  ): string {
    const custom = colorSemantics?.find(c => c.colorKey === colorKey);
    if (custom?.label?.trim()) {
      return `${COLOR_ICONS[colorKey] || '🟡'} ${custom.label.trim()}`;
    }
    return COLOR_EMOJIS[colorKey] || '🟡 高亮';
  }
  /**
   * 为多行文本的每一行统一添加指定前缀（默认用于 Markdown 引用块 `> `）。
   * @param text 原始多行文本
   * @param prefix 行前缀，默认 `'> '`
   * @returns 添加前缀后的行数组
   */
  public static prefixLines(text: string, prefix = '> '): string[] {
    return text.split('\n').map(line => `${prefix}${line}`);
  }

  /**
   * 按章节名称对批注列表进行分组，保留原有遍历顺序。
   * @param annotations 批注数组
   * @returns 以章节名为键、批注数组为值的有序 `Map`
   */
  public static groupAnnotationsByChapter(annotations: AnnotationItem[]): Map<string, AnnotationItem[]> {
    const map = new Map<string, AnnotationItem[]>();
    for (const anno of annotations) {
      const chapter = anno.chapterTitle || '默认章节';
      if (!map.has(chapter)) {
        map.set(chapter, []);
      }
      map.get(chapter)!.push(anno);
    }
    return map;
  }

  /**
   * 将单本书籍的高亮与批注格式化为通用标准 Markdown 文档。
   * @param book 书籍元数据
   * @param annotations 批注列表
   * @param colorSemantics 可选色彩语义配置，用于输出颜色标签
   * @returns 完整的 Markdown 文本
   */
  public static formatStandardMarkdown(
    book: BookItem,
    annotations: AnnotationItem[],
    colorSemantics?: ColorSemanticConfig[]
  ): string {
    const lines: string[] = [];

    lines.push(`# ${book.title}`);
    lines.push('');
    lines.push(`- **作者**：${book.author || '未知'}`);
    lines.push(`- **分类**：${book.genre || '未分类'}`);
    lines.push(`- **笔记总数**：${annotations.length} 条`);
    lines.push(`- **导出时间**：${new Date().toLocaleDateString('zh-CN')}`);
    lines.push('');
    lines.push('---');
    lines.push('');

    const grouped = this.groupAnnotationsByChapter(annotations);

    for (const [chapter, items] of grouped.entries()) {
      lines.push(`## ${chapter}`);
      lines.push('');

      for (const item of items) {
        const star = item.isStarred ? '⭐ ' : '';
        const colorTag = colorSemantics ? `\`${this.resolveColorLabel(item.colorKey, colorSemantics)}\` ` : '';
        const tagLine = item.tags && item.tags.length > 0 ? item.tags.map(t => `\`#${t}\``).join(' ') : '';

        lines.push(...this.prefixLines(`${star}${colorTag}${item.selectedText}`));
        lines.push('>');

        if (item.note) {
          lines.push(...this.prefixLines(`**批注**：${item.note}`));
        }
        if (item.customNote) {
          lines.push(...this.prefixLines(`**延伸思考**：${item.customNote}`));
        }
        if (tagLine) {
          lines.push(`> **标签**：${tagLine}`);
        }

        lines.push('');
      }
    }

    return lines.join('\n');
  }

  /**
   * 将单本书籍的高亮与批注格式化为包含 YAML Frontmatter 与 `[!quote]` Callout 语法的 Obsidian 笔记。
   * @param book 书籍元数据
   * @param annotations 批注列表
   * @param colorSemantics 可选色彩语义配置
   * @returns Obsidian 兼容的 Markdown 文本
   */
  public static formatObsidianMarkdown(
    book: BookItem,
    annotations: AnnotationItem[],
    colorSemantics?: ColorSemanticConfig[]
  ): string {
    const lines: string[] = [];

    // YAML Frontmatter
    lines.push('---');
    lines.push(`title: "${this.escapeYamlString(book.title)}"`);
    lines.push(`author: "${this.escapeYamlString(book.author || '未知')}"`);
    lines.push(`highlights_count: ${annotations.length}`);
    lines.push(`exported_at: "${new Date().toISOString()}"`);
    lines.push('tags:');
    lines.push('  - books/highlights');
    lines.push('---');
    lines.push('');
    lines.push(`# ${book.title}`);
    lines.push('');

    const grouped = this.groupAnnotationsByChapter(annotations);

    for (const [chapter, items] of grouped.entries()) {
      lines.push(`## ${chapter}`);
      lines.push('');

      for (const item of items) {
        const calloutHeader = this.resolveColorLabel(item.colorKey, colorSemantics);
        const star = item.isStarred ? '⭐ ' : '';
        lines.push(`> [!quote] ${calloutHeader}`);
        lines.push(...this.prefixLines(`${star}${item.selectedText}`));

        if (item.note) {
          lines.push(`> `);
          lines.push(...this.prefixLines(`**想法**：${item.note}`));
        }
        if (item.customNote) {
          lines.push(`> `);
          lines.push(...this.prefixLines(`**扩展**：${item.customNote}`));
        }
        if (item.tags && item.tags.length > 0) {
          lines.push(`> `);
          lines.push(`> ${item.tags.map(t => `#${t}`).join(' ')}`);
        }

        lines.push('');
      }
    }

    return lines.join('\n');
  }

  /**
   * 将跨书籍的精选批注与星标合集按书名与章节聚合导出为 Markdown 文档。
   * @param collectionTitle 合集标题
   * @param annotations 跨书籍批注数组
   * @param format 导出格式（`'standard'` 或 `'obsidian'`）
   * @param colorSemantics 可选色彩语义配置
   * @returns 聚合后的 Markdown 文本
   */
  public static formatCollectionMarkdown(
    collectionTitle: string,
    annotations: AnnotationItem[],
    format: 'standard' | 'obsidian',
    colorSemantics?: ColorSemanticConfig[]
  ): string {
    const lines: string[] = [];

    if (format === 'obsidian') {
      lines.push('---');
      lines.push(`title: "${this.escapeYamlString(collectionTitle)}"`);
      lines.push(`highlights_count: ${annotations.length}`);
      lines.push(`exported_at: "${new Date().toISOString()}"`);
      lines.push('tags:');
      lines.push('  - books/highlights');
      lines.push('  - books/starred_notes');
      lines.push('---');
      lines.push('');
    }

    lines.push(`# ${collectionTitle}`);
    lines.push('');
    lines.push(`> 汇聚全书库精选思考 · 共收录 ${annotations.length} 条批注与星标 · 导出时间：${new Date().toLocaleDateString('zh-CN')}`);
    lines.push('');

    // 按书籍聚合
    const bookMap = new Map<string, AnnotationItem[]>();
    for (const a of annotations) {
      const bTitle = a.bookTitle || '未知书籍';
      if (!bookMap.has(bTitle)) {
        bookMap.set(bTitle, []);
      }
      bookMap.get(bTitle)!.push(a);
    }

    for (const [bTitle, bAnnos] of bookMap.entries()) {
      lines.push(`## 《${bTitle}》`);
      lines.push('');

      const groupedByChapter = this.groupAnnotationsByChapter(bAnnos);
      for (const [chapter, items] of groupedByChapter.entries()) {
        lines.push(`### ${chapter}`);
        lines.push('');

        for (const item of items) {
          const star = item.isStarred ? '⭐ ' : '';
          const tagLine = item.tags && item.tags.length > 0 ? item.tags.map(t => `#${t}`).join(' ') : '';

          if (format === 'obsidian') {
            const calloutHeader = this.resolveColorLabel(item.colorKey, colorSemantics);
            lines.push(`> [!quote] ${calloutHeader}`);
            lines.push(...this.prefixLines(`${star}${item.selectedText}`));
            if (item.note) {
              lines.push('> ');
              lines.push(...this.prefixLines(`**想法**：${item.note}`));
            }
            if (item.customNote) {
              lines.push('> ');
              lines.push(...this.prefixLines(`**延伸思考**：${item.customNote}`));
            }
            if (tagLine) {
              lines.push('> ');
              lines.push(`> 标签：${tagLine}`);
            }
          } else {
            lines.push(...this.prefixLines(`${star}${item.selectedText}`));
            lines.push('>');
            if (item.note) {
              lines.push(...this.prefixLines(`**批注**：${item.note}`));
            }
            if (item.customNote) {
              lines.push(...this.prefixLines(`**延伸思考**：${item.customNote}`));
            }
            if (tagLine) {
              lines.push(`> **标签**：${tagLine}`);
            }
          }

          lines.push('');
        }
      }
    }

    return lines.join('\n');
  }
}
