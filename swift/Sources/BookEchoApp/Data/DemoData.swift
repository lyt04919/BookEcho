import Foundation
import BookEchoCore

/// 内置体验测试数据，供未授予“完全磁盘访问权限”时预览完整交互体验
enum DemoData {
    static let books: [BookItem] = [
        BookItem(
            assetId: "demo-book-naval",
            title: "纳瓦尔宝典",
            author: "埃里克·乔根森",
            genre: "商业与哲学",
            epubPath: nil,
            readingProgress: 0.92,
            lastOpenDateMs: 1_730_000_000_000,
            coverUrl: nil,
            highlightsCount: 3
        ),
        BookItem(
            assetId: "demo-book-munger",
            title: "穷查理宝典",
            author: "彼得·考夫曼",
            genre: "投资与思维",
            epubPath: nil,
            readingProgress: 0.78,
            lastOpenDateMs: 1_729_800_000_000,
            coverUrl: nil,
            highlightsCount: 2
        ),
        BookItem(
            assetId: "demo-book-kahneman",
            title: "思考，快与慢",
            author: "丹尼尔·卡尼曼",
            genre: "心理学",
            epubPath: nil,
            readingProgress: 0.54,
            lastOpenDateMs: 1_729_400_000_000,
            coverUrl: nil,
            highlightsCount: 2
        )
    ]

    static let tags: [String] = ["心智模型", "复利", "认知偏差", "长期主义"]

    static let annotations: [AnnotationItem] = [
        AnnotationItem(
            uuid: "demo-anno-naval-1",
            assetId: "demo-book-naval",
            selectedText: "追求财富，而不是追求金钱或地位。财富是指在你睡觉时仍能为你赚钱的资产。",
            note: "核心定义：区分被动资产与时间换钱。",
            colorKey: .yellow,
            chapterTitle: "第一章 积累财富",
            creationDateMs: 1_729_900_000_000,
            modificationDateMs: 1_729_900_000_000,
            sortIndex: 1,
            customNote: "软件产品、数字内容与股权都是典型的无边际复制成本资产。",
            isStarred: true,
            tags: ["复利", "长期主义"],
            bookTitle: "纳瓦尔宝典",
            author: "埃里克·乔根森"
        ),
        AnnotationItem(
            uuid: "demo-anno-naval-2",
            assetId: "demo-book-naval",
            selectedText: "在自己真正热爱且擅长的领域做到极致，社会终将以你无法想象的方式回报你。",
            note: nil,
            colorKey: .green,
            chapterTitle: "第一章 积累财富",
            creationDateMs: 1_729_910_000_000,
            modificationDateMs: 1_729_910_000_000,
            sortIndex: 2,
            customNote: "",
            isStarred: false,
            tags: ["长期主义"],
            bookTitle: "纳瓦尔宝典",
            author: "埃里克·乔根森"
        ),
        AnnotationItem(
            uuid: "demo-anno-naval-3",
            assetId: "demo-book-naval",
            selectedText: "阅读是所有元技能的基石。只要你喜欢阅读，你就拥有了自学任何事物的能力。",
            note: "保持每天至少 30 分钟深度阅读。",
            colorKey: .pink,
            chapterTitle: "第三章 幸福与阅读",
            creationDateMs: 1_729_920_000_000,
            modificationDateMs: 1_729_920_000_000,
            sortIndex: 3,
            customNote: "",
            isStarred: true,
            tags: ["心智模型"],
            bookTitle: "纳瓦尔宝典",
            author: "埃里克·乔根森"
        ),
        AnnotationItem(
            uuid: "demo-anno-munger-1",
            assetId: "demo-book-munger",
            selectedText: "反过来想，总是反过来想。许多难题在正向推导时无解，但逆向思考却豁然开朗。",
            note: "先排查如何会失败，再避开所有致命错误。",
            colorKey: .blue,
            chapterTitle: "第二讲 多元思维模型",
            creationDateMs: 1_729_750_000_000,
            modificationDateMs: 1_729_750_000_000,
            sortIndex: 1,
            customNote: "上线前审查清单本质上也是逆向思维的工程化应用。",
            isStarred: true,
            tags: ["心智模型"],
            bookTitle: "穷查理宝典",
            author: "彼得·考夫曼"
        ),
        AnnotationItem(
            uuid: "demo-anno-munger-2",
            assetId: "demo-book-munger",
            selectedText: "手里拿着铁锤的人，看什么都像钉子。",
            note: nil,
            colorKey: .purple,
            chapterTitle: "第二讲 多元思维模型",
            creationDateMs: 1_729_760_000_000,
            modificationDateMs: 1_729_760_000_000,
            sortIndex: 2,
            customNote: "警惕单一工具或单一学科视角。",
            isStarred: false,
            tags: ["心智模型", "认知偏差"],
            bookTitle: "穷查理宝典",
            author: "彼得·考夫曼"
        ),
        AnnotationItem(
            uuid: "demo-anno-kahneman-1",
            assetId: "demo-book-kahneman",
            selectedText: "眼见即为事实（WYSIATI）是系统 1 最核心的运作机制，它擅长用有限的碎片拼凑出连贯的故事。",
            note: nil,
            colorKey: .blue,
            chapterTitle: "第一部分 系统 1 与系统 2",
            creationDateMs: 1_729_350_000_000,
            modificationDateMs: 1_729_350_000_000,
            sortIndex: 1,
            customNote: "",
            isStarred: false,
            tags: ["认知偏差"],
            bookTitle: "思考，快与慢",
            author: "丹尼尔·卡尼曼"
        ),
        AnnotationItem(
            uuid: "demo-anno-kahneman-2",
            assetId: "demo-book-kahneman",
            selectedText: "我们对损失的痛苦感受，大约是对同等收益快乐感受的两倍。",
            note: "损失厌恶效应",
            colorKey: .underline,
            chapterTitle: "第四部分 选择与风险",
            creationDateMs: 1_729_360_000_000,
            modificationDateMs: 1_729_360_000_000,
            sortIndex: 2,
            customNote: "",
            isStarred: true,
            tags: ["认知偏差"],
            bookTitle: "思考，快与慢",
            author: "丹尼尔·卡尼曼"
        )
    ]

    static let readingStats: AppleBooksReadingStats = {
        let cal = Calendar.current
        let today = Date()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let durations = [900, 1500, 1800, 600, 2100, 1320, 2400, 1080, 1620, 1200, 2640, 1440, 1980, 1560]
        let history: [DailyReadingStat] = durations.enumerated().compactMap { offset, sec in
            guard let d = cal.date(byAdding: .day, value: -(durations.count - 1 - offset), to: today) else { return nil }
            return DailyReadingStat(
                date: formatter.string(from: d),
                readingTimeSec: sec,
                readingGoalSec: 1200,
                goalMet: sec >= 1200
            )
        }
        return AppleBooksReadingStats(
            available: true,
            todayReadingSec: 1560,
            dailyGoalSec: 1200,
            currentStreakDays: 5,
            allTimeRecordStreakDays: 14,
            currentYearBooksFinished: 6,
            yearlyBooksFinishedGoal: 12,
            totalReadingSec: history.reduce(0) { $0 + $1.readingTimeSec },
            dailyHistory: history
        )
    }()
}
