/** Apple Books 支持的高亮颜色与下划线类型枚举 */
export type HighlightColor = 'yellow' | 'green' | 'blue' | 'pink' | 'purple' | 'underline';

/** 书架单本图书的数据模型 */
export interface BookItem {
  assetId: string;
  title: string;
  author: string | null;
  genre: string | null;
  epubPath: string | null;
  readingProgress: number;
  lastOpenDateMs: number | null;
  coverUrl: string | null;
  highlightsCount: number;
}

/** 单条高亮与笔记的完整数据结构（融合 Apple Books 原生数据与用户扩展库元数据） */
export interface AnnotationItem {
  uuid: string;
  assetId: string;
  selectedText: string;
  note: string | null;
  representativeText: string | null;
  colorKey: HighlightColor;
  locationCfi: string | null;
  chapterTitle: string;
  creationDateMs: number;
  modificationDateMs: number;
  sortIndex: number;
  // 来自用户扩展库的数据
  customNote?: string;
  isStarred?: boolean;
  tags?: string[];
  bookTitle?: string;
}

/** 高亮所在 EPUB 原文段落上下文的抽取结果 */
export interface HighlightContextResult {
  available: boolean;
  reason?: 'DRM_PROTECTED' | 'FILE_NOT_DOWNLOADED' | 'NOT_FOUND';
  chapterTitle?: string;
  beforeParagraphs: string[];
  currentParagraph: string;
  selectedText: string;
  afterParagraphs: string[];
}

/** 高亮颜色的自定义语义标签与十六进制色值配置 */
export interface ColorSemanticConfig {
  colorKey: HighlightColor;
  label: string;
  hexColor: string;
}

/** 书籍章节目录项及其包含的笔记数 */
export interface ChapterItem {
  title: string;
  notesCount: number;
}

/** 章节正文段落提取结果 */
export interface ChapterContentResult {
  available: boolean;
  chapterTitle: string;
  paragraphs: string[];
}

/** 单日阅读时长与目标达成记录 */
export interface DailyReadingStat {
  date: string; // 'YYYY-MM-DD'
  readingTimeSec: number;
  readingGoalSec: number;
  goalMet: boolean;
}

/** Apple Books 阅读时间线、连续阅读天数与年度目标聚合数据 */
export interface AppleBooksReadingStats {
  available: boolean;
  todayReadingSec: number;
  dailyGoalSec: number;
  currentStreakDays: number;
  allTimeRecordStreakDays: number;
  currentYearBooksFinished: number;
  yearlyBooksFinishedGoal: number;
  totalReadingSec: number;
  dailyHistory: DailyReadingStat[];
}

/** 渲染进程通过 `window.bookEchoAPI` 调用的主进程 IPC 契约接口 */
export interface BookEchoAPI {
  // 书架与高亮读取
  getBooks: () => Promise<BookItem[]>;
  getBookAnnotations: (assetId?: string) => Promise<AnnotationItem[]>;
  getBookChapters: (assetId: string) => Promise<ChapterItem[]>;
  getChapterContent: (assetId: string, chapterTitle: string) => Promise<ChapterContentResult>;
  searchAnnotations: (keyword: string) => Promise<AnnotationItem[]>;
  getHighlightContext: (assetId: string, locationCfi: string, selectedText: string) => Promise<HighlightContextResult>;

  // 用户扩展操作
  updateAnnotationMeta: (uuid: string, updates: { customNote?: string; isStarred?: boolean; resolvedChapter?: string }) => Promise<void>;
  addTag: (uuid: string, tag: string) => Promise<void>;
  removeTag: (uuid: string, tag: string) => Promise<void>;
  getAllTags: () => Promise<string[]>;
  createGlobalTag: (tag: string) => Promise<void>;
  renameGlobalTag: (oldTag: string, newTag: string) => Promise<void>;
  deleteGlobalTag: (tag: string) => Promise<void>;

  // 阅读统计
  getReadingStats: () => Promise<AppleBooksReadingStats>;

  // 色彩配置与系统
  getColorSemantics: () => Promise<ColorSemanticConfig[]>;
  updateColorSemantic: (colorKey: HighlightColor, label: string, hexColor?: string) => Promise<void>;
  getSetting: (key: string) => Promise<string | null>;
  setSetting: (key: string, value: string) => Promise<void>;
  openInAppleBooks: (assetId: string, epubPath?: string | null) => Promise<boolean>;
  openSystemPrivacySettings: () => Promise<boolean>;
  selectCustomDataDir: () => Promise<string | null>;
  exportMarkdown: (assetId: string, format: 'standard' | 'obsidian') => Promise<{ success: boolean; filePath?: string }>;
}

declare global {
  interface Window {
    bookEchoAPI: BookEchoAPI;
  }
}
