import { describe, it, expect, vi } from 'vitest';
import { renderToStaticMarkup } from 'react-dom/server';
import { KnowledgeGraphView } from '../../src/components/KnowledgeGraphView';
import { BookDetailView } from '../../src/components/BookDetailView';
import { InsightsView } from '../../src/components/InsightsView';
import { GlobalSearchView } from '../../src/components/GlobalSearchView';
import { AnnotationItem, BookItem, ColorSemanticConfig } from '../../electron/types/ipc';

const mockSemantics: ColorSemanticConfig[] = [
  { colorKey: 'yellow', label: '核心论点', hexColor: '#F5A623' },
  { colorKey: 'blue', label: '概念与背景', hexColor: '#4A90E2' }
];

const mockBooks: BookItem[] = [
  {
    assetId: 'book-1',
    title: '纳瓦尔宝典',
    author: '埃里克·乔根森',
    genre: '商业',
    epubPath: null,
    readingProgress: 85, // 已是百分比值（0-100），用于回归验证不会显示 8500%
    lastOpenDateMs: 1700000000000,
    coverUrl: null,
    highlightsCount: 2
  },
  {
    assetId: 'book-hidden',
    title: '被隐藏的测试书',
    author: '隐名作者',
    genre: '杂记',
    epubPath: null,
    readingProgress: 0.5,
    lastOpenDateMs: 1700000000000,
    coverUrl: null,
    highlightsCount: 1
  }
];

const mockAnnotations: AnnotationItem[] = [
  {
    uuid: 'anno-1',
    assetId: 'book-1',
    bookTitle: '纳瓦尔宝典',
    selectedText: '追求财富，而不是追求金钱或地位。',
    note: '复利资产',
    representativeText: null,
    colorKey: 'yellow',
    locationCfi: null,
    chapterTitle: '第一章 积累财富',
    creationDateMs: 1700000000000,
    modificationDateMs: 1700000000000,
    sortIndex: 1,
    customNote: '睡后收入',
    isStarred: true,
    tags: ['财富']
  },
  {
    uuid: 'anno-2',
    assetId: 'book-1',
    bookTitle: '纳瓦尔宝典',
    selectedText: '长期主义者最终会得到复利回报。',
    note: null,
    representativeText: null,
    colorKey: 'blue',
    locationCfi: null,
    chapterTitle: '第二章 判断力',
    creationDateMs: 1700001000000,
    modificationDateMs: 1700001000000,
    sortIndex: 2,
    customNote: '',
    isStarred: false,
    tags: []
  },
  {
    uuid: 'anno-hidden',
    assetId: 'book-hidden',
    bookTitle: '被隐藏的测试书',
    selectedText: '隐藏书籍中的专属金句不应该出现在统计范围内',
    note: null,
    representativeText: null,
    colorKey: 'yellow',
    locationCfi: null,
    chapterTitle: '隐藏章',
    creationDateMs: 1700002000000,
    modificationDateMs: 1700002000000,
    sortIndex: 1,
    customNote: '',
    isStarred: false,
    tags: ['隐藏标签']
  }
];

describe('Bugfix Regressions', () => {
  it('KnowledgeGraphView renders untagged annotations group in topic-clusters view even when activeTags exist', () => {
    const html = renderToStaticMarkup(
      <KnowledgeGraphView
        annotations={mockAnnotations}
        books={mockBooks}
        colorSemantics={mockSemantics}
        availableTags={['财富']}
        onSelectBook={vi.fn()}
        onManageTags={vi.fn()}
        onToggleStar={vi.fn()}
        onUpdateCustomNote={vi.fn()}
        onAddTag={vi.fn()}
        onRemoveTag={vi.fn()}
        onOpenQuoteModal={vi.fn()}
        onRequestContext={vi.fn()}
      />
    );
    expect(html).toContain('未打标签的高亮');
    expect(html).toContain('长期主义者最终会得到复利回报。');
  });

  it('BookDetailView normalizes percentage readingProgress > 1 instead of multiplying by 100 twice', () => {
    const html = renderToStaticMarkup(
      <BookDetailView
        book={mockBooks[0]}
        annotations={mockAnnotations.slice(0, 2)}
        colorSemantics={mockSemantics}
        availableTags={['财富']}
        onBack={vi.fn()}
        onOpenInAppleBooks={vi.fn()}
        onExportMarkdown={vi.fn()}
        onManageTags={vi.fn()}
        onToggleStar={vi.fn()}
        onUpdateCustomNote={vi.fn()}
        onAddTag={vi.fn()}
        onRemoveTag={vi.fn()}
        onOpenQuoteModal={vi.fn()}
        onRequestContext={vi.fn()}
      />
    );
    expect(html).toContain('阅读进度 85%');
    expect(html).not.toContain('8500%');
  });

  it('InsightsView excludes hiddenBookIds by default and keeps progress normalized', () => {
    const html = renderToStaticMarkup(
      <InsightsView
        books={mockBooks}
        annotations={mockAnnotations}
        colorSemantics={mockSemantics}
        hiddenBookIds={['book-hidden']}
        onSelectBook={vi.fn()}
      />
    );
    expect(html).toContain('已排除隐藏 1 本');
    expect(html).toContain('85%');
    expect(html).not.toContain('8500%');
    expect(html).not.toContain('被隐藏的测试书');
  });

  it('GlobalSearchView ignores stale searchResults that do not match current searchKeyword', () => {
    const html = renderToStaticMarkup(
      <GlobalSearchView
        books={mockBooks}
        annotations={mockAnnotations}
        searchResults={[mockAnnotations[2]]} // 旧关键词的结果：不包含“纳瓦尔”或“复利”
        colorSemantics={mockSemantics}
        availableTags={['财富']}
        searchKeyword="复利"
        onSearchKeywordChange={vi.fn()}
        onSelectBook={vi.fn()}
        onManageTags={vi.fn()}
        onToggleStar={vi.fn()}
        onUpdateCustomNote={vi.fn()}
        onAddTag={vi.fn()}
        onRemoveTag={vi.fn()}
        onOpenQuoteModal={vi.fn()}
        onRequestContext={vi.fn()}
      />
    );
    expect(html).toContain('追求财富，而不是追求金钱或地位。');
    expect(html).not.toContain('隐藏书籍中的专属金句不应该出现在统计范围内');
  });
});
