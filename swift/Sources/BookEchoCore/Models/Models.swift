import Foundation

/// Apple Books 支持的高亮颜色与下划线类型枚举
public enum HighlightColor: String, CaseIterable, Codable, Sendable, Hashable {
    case yellow
    case green
    case blue
    case pink
    case purple
    case underline

    /// 默认中文语义名称
    public var defaultLabel: String {
        switch self {
        case .yellow: return "核心论点"
        case .green: return "行动与实践"
        case .blue: return "概念与背景"
        case .pink: return "灵感与金句"
        case .purple: return "存疑与深思"
        case .underline: return "重点下划线"
        }
    }

    /// 默认十六进制色值
    public var defaultHexColor: String {
        switch self {
        case .yellow: return "#F5A623"
        case .green: return "#5CB85C"
        case .blue: return "#4A90E2"
        case .pink: return "#E86F88"
        case .purple: return "#9B6B9E"
        case .underline: return "#D9534F"
        }
    }

    /// 导出时使用的 Emoji 图标
    public var emojiIcon: String {
        switch self {
        case .yellow: return "🟡"
        case .green: return "🟢"
        case .blue: return "🔵"
        case .pink: return "🌸"
        case .purple: return "🟣"
        case .underline: return "🔴"
        }
    }
}

/// 书架单本图书的数据模型
public struct BookItem: Identifiable, Codable, Sendable, Hashable {
    public var id: String { assetId }
    public let assetId: String
    public let title: String
    public let author: String?
    public let genre: String?
    public let epubPath: String?
    public let readingProgress: Double
    public let lastOpenDateMs: Int64?
    public var coverUrl: String?
    public let highlightsCount: Int

    public init(
        assetId: String,
        title: String,
        author: String? = nil,
        genre: String? = nil,
        epubPath: String? = nil,
        readingProgress: Double = 0,
        lastOpenDateMs: Int64? = nil,
        coverUrl: String? = nil,
        highlightsCount: Int = 0
    ) {
        self.assetId = assetId
        self.title = title
        self.author = author
        self.genre = genre
        self.epubPath = epubPath
        self.readingProgress = readingProgress
        self.lastOpenDateMs = lastOpenDateMs
        self.coverUrl = coverUrl
        self.highlightsCount = highlightsCount
    }
}

/// 复习状态枚举
public enum ReviewStatus: String, Codable, Sendable, Hashable {
    case active
    case mastered
    case archived
}

/// 单条高亮与笔记的完整数据结构（融合 Apple Books 原生数据与用户扩展库元数据）
public struct AnnotationItem: Identifiable, Codable, Sendable, Hashable {
    public var id: String { uuid }
    public let uuid: String
    public let assetId: String
    public let selectedText: String
    public let note: String?
    public let representativeText: String?
    public let colorKey: HighlightColor
    public let locationCfi: String?
    public var chapterTitle: String
    public let creationDateMs: Int64
    public let modificationDateMs: Int64
    public var sortIndex: Double

    // 用户扩展库字段
    public var customNote: String
    public var isStarred: Bool
    public var reviewStatus: ReviewStatus
    public var reviewCount: Int
    public var lastReviewedAtMs: Int64?
    public var tags: [String]
    public var bookTitle: String?
    public var author: String?

    public init(
        uuid: String,
        assetId: String,
        selectedText: String,
        note: String? = nil,
        representativeText: String? = nil,
        colorKey: HighlightColor = .yellow,
        locationCfi: String? = nil,
        chapterTitle: String = "默认章节",
        creationDateMs: Int64 = 0,
        modificationDateMs: Int64 = 0,
        sortIndex: Double = 0,
        customNote: String = "",
        isStarred: Bool = false,
        reviewStatus: ReviewStatus = .active,
        reviewCount: Int = 0,
        lastReviewedAtMs: Int64? = nil,
        tags: [String] = [],
        bookTitle: String? = nil,
        author: String? = nil
    ) {
        self.uuid = uuid
        self.assetId = assetId
        self.selectedText = selectedText
        self.note = note
        self.representativeText = representativeText
        self.colorKey = colorKey
        self.locationCfi = locationCfi
        self.chapterTitle = chapterTitle
        self.creationDateMs = creationDateMs
        self.modificationDateMs = modificationDateMs
        self.sortIndex = sortIndex
        self.customNote = customNote
        self.isStarred = isStarred
        self.reviewStatus = reviewStatus
        self.reviewCount = reviewCount
        self.lastReviewedAtMs = lastReviewedAtMs
        self.tags = tags
        self.bookTitle = bookTitle
        self.author = author
    }
}

/// 高亮上下文不可用原因
public enum ContextUnavailableReason: String, Codable, Sendable, Hashable {
    case drmProtected = "DRM_PROTECTED"
    case fileNotDownloaded = "FILE_NOT_DOWNLOADED"
    case notFound = "NOT_FOUND"
}

/// 高亮所在 EPUB 原文段落上下文的抽取结果
public struct HighlightContextResult: Codable, Sendable, Hashable {
    public let available: Bool
    public let reason: ContextUnavailableReason?
    public let chapterTitle: String?
    public let beforeParagraphs: [String]
    public let currentParagraph: String
    public let selectedText: String
    public let afterParagraphs: [String]

    public init(
        available: Bool,
        reason: ContextUnavailableReason? = nil,
        chapterTitle: String? = nil,
        beforeParagraphs: [String] = [],
        currentParagraph: String = "",
        selectedText: String,
        afterParagraphs: [String] = []
    ) {
        self.available = available
        self.reason = reason
        self.chapterTitle = chapterTitle
        self.beforeParagraphs = beforeParagraphs
        self.currentParagraph = currentParagraph
        self.selectedText = selectedText
        self.afterParagraphs = afterParagraphs
    }
}

/// 高亮颜色的自定义语义标签与十六进制色值配置
public struct ColorSemanticConfig: Identifiable, Codable, Sendable, Hashable {
    public var id: HighlightColor { colorKey }
    public let colorKey: HighlightColor
    public var label: String
    public var hexColor: String

    public init(colorKey: HighlightColor, label: String, hexColor: String) {
        self.colorKey = colorKey
        self.label = label
        self.hexColor = hexColor
    }
}

/// 书籍章节目录项及其包含的笔记数
public struct ChapterItem: Identifiable, Codable, Sendable, Hashable {
    public var id: String { title }
    public let title: String
    public let notesCount: Int

    public init(title: String, notesCount: Int) {
        self.title = title
        self.notesCount = notesCount
    }
}

/// 章节正文段落提取结果
public struct ChapterContentResult: Codable, Sendable, Hashable {
    public let available: Bool
    public let chapterTitle: String
    public let paragraphs: [String]

    public init(available: Bool, chapterTitle: String, paragraphs: [String]) {
        self.available = available
        self.chapterTitle = chapterTitle
        self.paragraphs = paragraphs
    }
}

/// Markdown 导出格式
public enum ExportFormat: String, CaseIterable, Codable, Sendable {
    case standard
    case obsidian
}

/// 单日阅读时长与目标达成记录
public struct DailyReadingStat: Identifiable, Codable, Sendable, Hashable {
    public var id: String { date }
    public let date: String
    public let readingTimeSec: Int
    public let readingGoalSec: Int
    public let goalMet: Bool

    public init(date: String, readingTimeSec: Int, readingGoalSec: Int, goalMet: Bool) {
        self.date = date
        self.readingTimeSec = readingTimeSec
        self.readingGoalSec = readingGoalSec
        self.goalMet = goalMet
    }
}

/// Apple Books 阅读时间线、连续阅读天数与年度目标聚合数据
public struct AppleBooksReadingStats: Codable, Sendable, Hashable {
    public let available: Bool
    public let todayReadingSec: Int
    public let dailyGoalSec: Int
    public let currentStreakDays: Int
    public let allTimeRecordStreakDays: Int
    public let currentYearBooksFinished: Int
    public let yearlyBooksFinishedGoal: Int
    public let totalReadingSec: Int
    public let dailyHistory: [DailyReadingStat]

    public init(
        available: Bool,
        todayReadingSec: Int = 0,
        dailyGoalSec: Int = 0,
        currentStreakDays: Int = 0,
        allTimeRecordStreakDays: Int = 0,
        currentYearBooksFinished: Int = 0,
        yearlyBooksFinishedGoal: Int = 0,
        totalReadingSec: Int = 0,
        dailyHistory: [DailyReadingStat] = []
    ) {
        self.available = available
        self.todayReadingSec = todayReadingSec
        self.dailyGoalSec = dailyGoalSec
        self.currentStreakDays = currentStreakDays
        self.allTimeRecordStreakDays = allTimeRecordStreakDays
        self.currentYearBooksFinished = currentYearBooksFinished
        self.yearlyBooksFinishedGoal = yearlyBooksFinishedGoal
        self.totalReadingSec = totalReadingSec
        self.dailyHistory = dailyHistory
    }
}

/// 同步 Apple Books 数据时的权限错误
public enum SyncPermissionError: Error, LocalizedError, Sendable {
    case fullDiskAccessRequired(path: String)

    public var errorDescription: String? {
        switch self {
        case let .fullDiskAccessRequired(path):
            return "没有权限读取 Apple Books 数据目录 (\(path))，请授予“完全磁盘访问权限”或选择自定义备份目录。"
        }
    }
}
