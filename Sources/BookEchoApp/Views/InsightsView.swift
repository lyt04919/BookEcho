import SwiftUI
import BookEchoCore

private enum HeatmapMode: String, CaseIterable {
    case highlights = "按划线笔记"
    case duration = "按阅读时长"
}

private struct CalendarCell: Identifiable {
    var id: String { dateKey }
    let dateKey: String
    let count: Int
    let inRange: Bool
    let month: Int
    let dayOfMonth: Int
}

private struct ReadingRhythm {
    let hourlyCounts: [Int]
    let weekdayCounts: [Int]
    let peakHour: Int?
    let chronotypeLabel: String
}

private let weekdayNames = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

/// 1:1 还原 Electron 版 `InsightsView.tsx`
struct InsightsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var heatmapModeNamespace
    @Namespace private var rangeNamespace

    @State private var selectedDate: String?
    @State private var rangeKey: String = "rolling_year"
    @State private var heatmapMode: HeatmapMode = .highlights
    @State private var excludeHiddenBooks = true
    @State private var showAllActiveDates = false

    private var hiddenSet: Set<String> { Set(appState.activeHiddenBookIds) }

    private var visibleBooks: [BookItem] {
        excludeHiddenBooks ? appState.activeBooks.filter { !hiddenSet.contains($0.assetId) } : appState.activeBooks
    }

    private var scopedAnnotations: [AnnotationItem] {
        excludeHiddenBooks && !hiddenSet.isEmpty
            ? appState.activeAnnotations.filter { !hiddenSet.contains($0.assetId) }
            : appState.activeAnnotations
    }

    private var readingStats: AppleBooksReadingStats? {
        appState.activeReadingStats
    }

    private var effectiveHeatmapMode: HeatmapMode {
        if let stats = readingStats, stats.available, !stats.dailyHistory.isEmpty {
            return heatmapMode
        }
        return .highlights
    }

    // MARK: - 聚合数据计算
    private var dateAggregation: (
        dateMap: [String: [AnnotationItem]],
        dateCounts: [String: Int],
        years: [String],
        monthCurrent: Int,
        monthPrev: Int
    ) {
        var map: [String: [AnnotationItem]] = [:]
        var counts: [String: Int] = [:]
        var years = Set<String>()

        let cal = Calendar.current
        let now = Date()
        let curComps = cal.dateComponents([.year, .month], from: now)
        let curPrefix = String(format: "%04d-%02d", curComps.year ?? 2026, curComps.month ?? 1)
        let prevDate = cal.date(byAdding: .month, value: -1, to: now) ?? now
        let prevComps = cal.dateComponents([.year, .month], from: prevDate)
        let prevPrefix = String(format: "%04d-%02d", prevComps.year ?? 2026, prevComps.month ?? 1)

        var curCount = 0
        var prevCount = 0

        for anno in scopedAnnotations {
            let ts = anno.creationDateMs > 0 ? anno.creationDateMs : anno.modificationDateMs
            guard ts > 0 else { continue }
            let key = Self.toDateKey(ts)
            map[key, default: []].append(anno)
            counts[key, default: 0] += 1
            years.insert(String(key.prefix(4)))
            if key.hasPrefix(curPrefix) { curCount += 1 }
            else if key.hasPrefix(prevPrefix) { prevCount += 1 }
        }

        if let history = readingStats?.dailyHistory {
            for d in history where d.date.count >= 4 {
                years.insert(String(d.date.prefix(4)))
            }
        }

        return (map, counts, years.sorted(by: >), curCount, prevCount)
    }

    private var readingTimeMap: [String: DailyReadingStat] {
        Dictionary(uniqueKeysWithValues: (readingStats?.dailyHistory ?? []).map { ($0.date, $0) })
    }

    private var readingMinutesCountMap: [String: Int] {
        var m: [String: Int] = [:]
        for item in readingStats?.dailyHistory ?? [] where item.readingTimeSec > 0 {
            m[item.date] = max(1, Int((Double(item.readingTimeSec) / 60.0).rounded()))
        }
        return m
    }

    private var booksOpenedByDate: [String: [BookItem]] {
        var m: [String: [BookItem]] = [:]
        for b in visibleBooks {
            if let ms = b.lastOpenDateMs, ms > 0 {
                m[Self.toDateKey(ms), default: []].append(b)
            }
        }
        return m
    }

    private var streaks: (activeDays: Int, longest: Int, current: Int) {
        let keys = effectiveHeatmapMode == .duration
            ? Array(readingMinutesCountMap.keys)
            : Array(dateAggregation.dateMap.keys)
        return Self.calculateStreaks(keys)
    }

    private var rhythm: ReadingRhythm {
        Self.computeReadingRhythm(scopedAnnotations)
    }

    var body: some View {
        let agg = dateAggregation
        let notesAndStarredCount = scopedAnnotations.filter {
            $0.isStarred || !($0.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !$0.customNote.isEmpty
        }.count
        let totalHighlights = scopedAnnotations.count
        let thinkingRatio = totalHighlights > 0 ? Int((Double(notesAndStarredCount) / Double(totalHighlights) * 100).rounded()) : 0
        let totalChars = scopedAnnotations.reduce(0) {
            $0 + $1.selectedText.count + ($1.note?.count ?? 0) + $1.customNote.count
        }
        let formattedChars = totalChars >= 10000
            ? String(format: "%.1f 万", Double(totalChars) / 10000.0)
            : NumberFormatter.localizedString(from: NSNumber(value: totalChars), number: .decimal)
        let booksWithNotes = visibleBooks.filter { $0.highlightsCount > 0 }
        let monthDelta = agg.monthCurrent - agg.monthPrev

        VStack(spacing: 0) {
            // 顶部固定横幅
            BookEchoAdaptiveRowLayout(horizontalSpacing: 12, verticalSpacing: 10, expandTrailingWhenStacked: false) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Image(systemName: "chart.bar.xaxis")
                            .font(.system(size: 24))
                            .foregroundStyle(BookEchoTheme.accent(scheme))
                        Text("阅读足迹与思考洞察")
                            .font(BookEchoTheme.quoteFont(size: 30))
                            .fontWeight(.bold)
                            .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                    }
                    Text("以真实阅读时间线与思考深度，回顾你的藏书脉络、阅读节律与知识沉淀")
                        .font(.system(size: 13.5))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                }
                if !hiddenSet.isEmpty {
                    Button {
                        excludeHiddenBooks.toggle()
                    } label: {
                        Text(excludeHiddenBooks ? "统计口径：仅可见书架（已排除 \(hiddenSet.count) 本）" : "统计口径：全部藏书（含隐藏）")
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .fixedSize(horizontal: true, vertical: true)
                            .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 32)
            .padding(.top, 32)
            .padding(.bottom, 20)

            Rectangle().fill(BookEchoTheme.border(scheme)).frame(height: 1)

            GeometryReader { geo in
                let isWideSplit = geo.size.width >= 1120
                let isCompactColumns = geo.size.width < 760
                let drawerWidth = min(max(320, geo.size.width * 0.30), 420)

                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        // 1. 5 列核心指标卡
                        HStack(alignment: .top, spacing: 12) {
                            kpiCard(
                                title: "总藏书量",
                                icon: "book",
                                iconColor: BookEchoTheme.accent(scheme),
                                value: "\(visibleBooks.count)",
                                unit: "本",
                                sub: (!hiddenSet.isEmpty && excludeHiddenBooks) ? "已排除隐藏 \(hiddenSet.count) 本" : "全部藏书口径"
                            )
                            kpiCard(
                                title: "有笔记书籍",
                                icon: "rosette",
                                iconColor: .orange,
                                value: "\(booksWithNotes.count)",
                                unit: "本",
                                sub: "占比 \(visibleBooks.isEmpty ? 0 : Int((Double(booksWithNotes.count) / Double(visibleBooks.count) * 100).rounded()))%"
                            )
                            kpiCard(
                                title: "累计高亮条数",
                                icon: "highlighter",
                                iconColor: .green,
                                value: "\(totalHighlights)",
                                unit: "条",
                                sub: "本月 \(agg.monthCurrent) 条\(monthDelta != 0 ? "（较上月 \(monthDelta > 0 ? "+\(monthDelta)" : "\(monthDelta)")）" : "")"
                            )
                            kpiCard(
                                title: "批注与思考",
                                icon: "quote.bubble",
                                iconColor: .purple,
                                value: "\(notesAndStarredCount)",
                                unit: "条",
                                sub: "深度思考率 \(thinkingRatio)%",
                                subColor: .purple
                            )
                            kpiCard(
                                title: "累计摘录字数",
                                icon: "doc.text",
                                iconColor: .blue,
                                value: formattedChars,
                                unit: "字",
                                sub: "累计活跃 \(streaks.activeDays) 天"
                            )
                        }
                        .fixedSize(horizontal: false, vertical: true)

                        // 1.5 + 2 + 2.5：宽屏采用 7:3 日程分栏（左 70% 时长与热力图，右 30% 常驻当日阅读回溯时间轴），窄屏自动上下堆叠
                        if isWideSplit {
                            HStack(alignment: .top, spacing: 22) {
                                VStack(alignment: .leading, spacing: 24) {
                                    if let stats = readingStats, stats.available {
                                        readingDurationCard(stats: stats, agg: agg, isCompact: false)
                                    }
                                    heatmapCard(agg: agg)
                                }
                                .frame(maxWidth: .infinity, alignment: .topLeading)

                                dailyReviewPanel(
                                    agg: agg,
                                    fixedHeight: (readingStats?.available == true) ? 620 : 380,
                                    isCompactSidebar: true
                                )
                                .frame(width: drawerWidth)
                            }
                        } else {
                            if let stats = readingStats, stats.available {
                                readingDurationCard(stats: stats, agg: agg, isCompact: isCompactColumns)
                            }
                            heatmapCard(agg: agg)
                            dailyReviewPanel(agg: agg, fixedHeight: 280, isCompactSidebar: false)
                        }

                        // 3. 阅读生物钟 & 每周阅读节律
                        if isCompactColumns {
                            VStack(alignment: .leading, spacing: 18) {
                                hourlyRhythmCard
                                weekdayRhythmCard
                            }
                        } else {
                            HStack(alignment: .top, spacing: 20) {
                                hourlyRhythmCard
                                weekdayRhythmCard
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }

                        // 4. Top 5 重点精读书籍 & 6 色语义分布
                        if isCompactColumns {
                            VStack(alignment: .leading, spacing: 18) {
                                topBooksCard(booksWithNotes: booksWithNotes)
                                colorBreakdownCard(totalHighlights: totalHighlights)
                            }
                        } else {
                            HStack(alignment: .top, spacing: 20) {
                                topBooksCard(booksWithNotes: booksWithNotes)
                                colorBreakdownCard(totalHighlights: totalHighlights)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }

                        // 5. 高频思考主题标签 & 常读知识领域分布
                        tagsAndGenresRow(booksWithNotes: booksWithNotes)
                    }
                    .padding(32)
                }
            }
        }
    }

    // MARK: - 1. KPI 卡片
    private func kpiCard(
        title: String,
        icon: String,
        iconColor: Color,
        value: String,
        unit: String,
        sub: String,
        subColor: Color? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Spacer()
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(iconColor)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(BookEchoTheme.quoteFont(size: 24))
                    .fontWeight(.bold)
                    .monospacedDigit()
                    .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(unit)
                    .font(.system(size: 12))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
            }
            Spacer(minLength: 0)
            Text(sub)
                .font(.system(size: 11, weight: subColor != nil ? .medium : .regular))
                .monospacedDigit()
                .foregroundStyle(subColor ?? BookEchoTheme.textMuted(scheme).opacity(0.85))
                .lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
        .shadow(color: Color.black.opacity(scheme == .dark ? 0.16 : 0.04), radius: 2, y: 1)
    }

    // MARK: - 1.5 Apple Books 每日阅读时长卡片
    private func readingDurationCard(
        stats: AppleBooksReadingStats,
        agg: (dateMap: [String: [AnnotationItem]], dateCounts: [String: Int], years: [String], monthCurrent: Int, monthPrev: Int),
        isCompact: Bool = false
    ) -> some View {
        let selectedDayStat = selectedDate.flatMap { readingTimeMap[$0] }
        let focusSec = selectedDate != nil ? (selectedDayStat?.readingTimeSec ?? 0) : stats.todayReadingSec
        let focusGoal = (selectedDate != nil ? selectedDayStat?.readingGoalSec : nil) ?? stats.dailyGoalSec
        let focusPct = focusGoal > 0 ? min(100, Int((Double(focusSec) / Double(focusGoal) * 100).rounded())) : 0
        let focusMet = selectedDate != nil
            ? (selectedDayStat?.goalMet == true || (focusGoal > 0 && focusSec >= focusGoal))
            : (stats.dailyGoalSec > 0 && stats.todayReadingSec >= stats.dailyGoalSec)
        let todayKey = Self.toDateKey(Int64(Date().timeIntervalSince1970 * 1000))
        let todayAnnos = agg.dateMap[todayKey]?.count ?? 0
        let selectedAnnos = selectedDate.flatMap { agg.dateMap[$0]?.count } ?? 0
        let recentDays = Array(stats.dailyHistory.suffix(14))

        return VStack(alignment: .leading, spacing: 18) {
            BookEchoAdaptiveRowLayout(horizontalSpacing: 12, verticalSpacing: 8, expandTrailingWhenStacked: false) {
                BookEchoFlowLayout(spacing: 8, lineSpacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "timer")
                            .foregroundStyle(BookEchoTheme.accent(scheme))
                        Text("Apple Books 每日阅读时长与目标")
                            .font(BookEchoTheme.quoteFont(size: 16))
                            .fontWeight(.bold)
                            .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: true)

                    Text("同步自 Apple Books 统计")
                        .font(.system(size: 11))
                        .lineLimit(1)
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .fixedSize(horizontal: true, vertical: true)
                        .background(BookEchoTheme.drawerBg(scheme), in: Capsule())
                }

                if stats.yearlyBooksFinishedGoal > 0 {
                    HStack(spacing: 5) {
                        Image(systemName: "target")
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                        Text("年度完书目标：\(stats.currentYearBooksFinished) / \(stats.yearlyBooksFinishedGoal) 本")
                            .font(.system(size: 12))
                            .lineLimit(1)
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    }
                    .fixedSize(horizontal: true, vertical: true)
                }
            }

            Group {
                if isCompact {
                    VStack(alignment: .leading, spacing: 18) {
                        readingDurationLeftColumn(
                            stats: stats,
                            focusSec: focusSec,
                            focusGoal: focusGoal,
                            focusPct: focusPct,
                            focusMet: focusMet,
                            todayAnnos: todayAnnos,
                            selectedAnnos: selectedAnnos,
                            isCompact: true
                        )
                        readingDurationChartColumn(recentDays: recentDays, stats: stats, selectedDayStat: selectedDayStat)
                    }
                } else {
                    HStack(alignment: .top, spacing: 22) {
                        readingDurationLeftColumn(
                            stats: stats,
                            focusSec: focusSec,
                            focusGoal: focusGoal,
                            focusPct: focusPct,
                            focusMet: focusMet,
                            todayAnnos: todayAnnos,
                            selectedAnnos: selectedAnnos,
                            isCompact: false
                        )
                        readingDurationChartColumn(recentDays: recentDays, stats: stats, selectedDayStat: selectedDayStat)
                    }
                }
            }
        }
        .padding(22)
        .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
        .shadow(color: Color.black.opacity(scheme == .dark ? 0.16 : 0.04), radius: 2, y: 1)
    }

    private func readingDurationLeftColumn(
        stats: AppleBooksReadingStats,
        focusSec: Int,
        focusGoal: Int,
        focusPct: Int,
        focusMet: Bool,
        todayAnnos: Int,
        selectedAnnos: Int,
        isCompact: Bool
    ) -> some View {
        VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(selectedDate != nil ? "\(selectedDate!) 阅读时长" : "今日阅读进度")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            if selectedDate != nil {
                                Button("回到今日") {
                                    selectedDate = nil
                                }
                                .font(.system(size: 10.5))
                                .foregroundStyle(BookEchoTheme.accent(scheme))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 4))
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
                                .buttonStyle(.plain)
                            }
                            Spacer()
                            if focusMet {
                                Label("已达成目标", systemImage: "checkmark.circle.fill")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Color(hex: "#059669"))
                            } else {
                                Text("\(focusPct)%")
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            }
                        }

                        HStack(alignment: .firstTextBaseline) {
                            Text(Self.formatReadingDuration(focusSec))
                                .font(BookEchoTheme.quoteFont(size: 24))
                                .fontWeight(.bold)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: selectedDate)
                                .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                            Spacer()
                            if focusGoal > 0 {
                                Text("每日目标 \(Self.formatReadingDuration(focusGoal))")
                                    .font(.system(size: 11.5))
                                    .monospacedDigit()
                                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            }
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(BookEchoTheme.textPrimary(scheme).opacity(0.08))
                                Capsule()
                                    .fill(focusMet ? Color(hex: "#10B981") : BookEchoTheme.accent(scheme))
                                    .frame(width: geo.size.width * CGFloat(max(focusSec > 0 ? 4 : 0, focusPct)) / 100.0)
                            }
                        }
                        .frame(height: 8)

                        HStack {
                            if selectedDate != nil {
                                Text("今日已读：\(Self.formatReadingDuration(stats.todayReadingSec))")
                                Spacer()
                                Text("当日划线：\(selectedAnnos) 条")
                            } else {
                                Text("今日划线：\(todayAnnos) 条")
                                Spacer()
                                Text("点击右侧柱条或热力图可回溯任意日期")
                            }
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    }
                    .padding(14)
                    .background(BookEchoTheme.drawerBg(scheme).opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(BookEchoTheme.border(scheme).opacity(0.5), lineWidth: 1))

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("累计记录时长")
                                .font(.system(size: 11))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            Text(Self.formatReadingDuration(stats.totalReadingSec))
                                .font(BookEchoTheme.quoteFont(size: 16))
                                .fontWeight(.bold)
                            Text("覆盖 \(stats.dailyHistory.count) 个阅读日")
                                .font(.system(size: 10.5))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme).opacity(0.8))
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(BookEchoTheme.drawerBg(scheme).opacity(0.5), in: RoundedRectangle(cornerRadius: 10))

                        VStack(alignment: .leading, spacing: 3) {
                            Text("目标连续达标")
                                .font(.system(size: 11))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            Text("\(stats.currentStreakDays) 天")
                                .font(BookEchoTheme.quoteFont(size: 16))
                                .fontWeight(.bold)
                            Text("历史最长 \(stats.allTimeRecordStreakDays) 天")
                                .font(.system(size: 10.5))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme).opacity(0.8))
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(BookEchoTheme.drawerBg(scheme).opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                .frame(maxWidth: isCompact ? .infinity : 380)
    }

    private func readingDurationChartColumn(
        recentDays: [DailyReadingStat],
        stats: AppleBooksReadingStats,
        selectedDayStat: DailyReadingStat?
    ) -> some View {
                // 右栏：近 14 日阅读时长柱状图
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("近期活跃日每日阅读时长")
                            .font(.system(size: 12))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        Spacer()
                        if let selectedDate {
                            Text("已选 \(selectedDate) · \(Self.formatReadingDuration(selectedDayStat?.readingTimeSec ?? 0))")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(BookEchoTheme.accent(scheme))
                        } else {
                            Text("点击任意柱条可查看当日阅读详情")
                                .font(.system(size: 11))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        }
                    }

                    if recentDays.isEmpty {
                        Text("暂无每日阅读时长记录")
                            .font(.system(size: 12))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            .frame(maxWidth: .infinity, minHeight: 140)
                    } else {
                        let maxSec = max(stats.dailyGoalSec > 0 ? stats.dailyGoalSec : 1200, recentDays.map(\.readingTimeSec).max() ?? 1200)
                        HStack(alignment: .bottom, spacing: 6) {
                            ForEach(recentDays) { day in
                                let pct = max(0.08, Double(day.readingTimeSec) / Double(maxSec))
                                let isSel = selectedDate == day.date
                                let barLabel = day.readingTimeSec < 60
                                    ? "\(max(1, day.readingTimeSec))s"
                                    : "\(Int((Double(day.readingTimeSec) / 60.0).rounded()))m"

                                Button {
                                    selectedDate = (selectedDate == day.date) ? nil : day.date
                                } label: {
                                    VStack(spacing: 4) {
                                        Text(barLabel)
                                            .font(.system(size: 9.5, weight: isSel ? .semibold : .regular, design: .monospaced))
                                            .foregroundStyle(isSel ? BookEchoTheme.accent(scheme) : BookEchoTheme.textMuted(scheme))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(day.goalMet ? Color(hex: "#10B981").opacity(0.82) : BookEchoTheme.accent(scheme).opacity(0.68))
                                            .frame(maxWidth: 26)
                                            .frame(height: max(8, 108 * pct))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 4)
                                                    .stroke(isSel ? BookEchoTheme.textPrimary(scheme) : .clear, lineWidth: 1.5)
                                            )
                                        Text(String(day.date.dropFirst(5)))
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundStyle(isSel ? BookEchoTheme.accent(scheme) : BookEchoTheme.textMuted(scheme))
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("\(day.date)：阅读 \(Self.formatReadingDuration(day.readingTimeSec))\(day.goalMet ? "（已达标）" : "")")
                            }
                        }
                        .frame(height: 152, alignment: .bottom)
                        .overlay(alignment: .bottom) {
                            Rectangle()
                                .fill(BookEchoTheme.border(scheme).opacity(0.6))
                                .frame(height: 1)
                                .padding(.bottom, 16)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
    }

    // MARK: - 2. 52 周热力图卡片
    private func heatmapCard(
        agg: (dateMap: [String: [AnnotationItem]], dateCounts: [String: Int], years: [String], monthCurrent: Int, monthPrev: Int)
    ) -> some View {
        let activeCounts = effectiveHeatmapMode == .duration ? readingMinutesCountMap : agg.dateCounts
        let calendarData = Self.buildCalendarWeeks(counts: activeCounts, rangeKey: rangeKey)
        let activeList: [(key: String, label: String)] = {
            if effectiveHeatmapMode == .duration {
                let entries = readingTimeMap.filter { $0.value.readingTimeSec > 0 }
                let scoped = rangeKey == "rolling_year" ? Array(entries) : entries.filter { $0.key.hasPrefix(rangeKey) }
                return (scoped.isEmpty ? Array(entries) : scoped)
                    .sorted { $0.key > $1.key }
                    .prefix(12)
                    .map { ($0.key, "\($0.key) (\(Self.formatReadingDuration($0.value.readingTimeSec)))") }
            } else {
                let entries = agg.dateMap
                let scoped = rangeKey == "rolling_year" ? Array(entries) : entries.filter { $0.key.hasPrefix(rangeKey) }
                return (scoped.isEmpty ? Array(entries) : scoped)
                    .sorted { $0.key > $1.key }
                    .prefix(12)
                    .map { ($0.key, "\($0.key) (\($0.value.count))") }
            }
        }()

        return VStack(alignment: .leading, spacing: 14) {
            BookEchoAdaptiveRowLayout(horizontalSpacing: 12, verticalSpacing: 10, expandTrailingWhenStacked: false) {
                BookEchoFlowLayout(spacing: 8, lineSpacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar")
                            .foregroundStyle(BookEchoTheme.accent(scheme))
                        Text("思考活跃度热力图")
                            .font(BookEchoTheme.quoteFont(size: 16))
                            .fontWeight(.bold)
                            .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: true)

                    HStack(spacing: 6) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                        Text("活跃 \(streaks.activeDays) 天 · 最长连读 \(streaks.longest) 天\(streaks.current > 0 ? " · 当前连读 \(streaks.current) 天" : "")")
                            .font(.system(size: 11))
                            .lineLimit(1)
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .fixedSize(horizontal: true, vertical: true)
                    .background(BookEchoTheme.drawerBg(scheme), in: Capsule())
                }

                BookEchoFlowLayout(spacing: 8, lineSpacing: 6) {
                    if let stats = readingStats, stats.available, !stats.dailyHistory.isEmpty {
                        HStack(spacing: 2) {
                            ForEach(HeatmapMode.allCases, id: \.self) { mode in
                                let isSel = effectiveHeatmapMode == mode
                                Button {
                                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
                                        heatmapMode = mode
                                    }
                                } label: {
                                    Text(mode.rawValue)
                                        .font(.system(size: 11.5, weight: isSel ? .medium : .regular))
                                        .lineLimit(1)
                                        .foregroundStyle(isSel ? BookEchoTheme.textPrimary(scheme) : BookEchoTheme.textMuted(scheme))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .fixedSize(horizontal: true, vertical: true)
                                        .background {
                                            if isSel {
                                                RoundedRectangle(cornerRadius: 6)
                                                    .fill(BookEchoTheme.cardBg(scheme))
                                                    .matchedGeometryEffect(id: "heatmapModeSlider", in: heatmapModeNamespace)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                    }

                    HStack(spacing: 2) {
                        rangeButton(title: "近一年", key: "rolling_year")
                        ForEach(agg.years.prefix(4), id: \.self) { yr in
                            rangeButton(title: yr, key: yr)
                        }
                    }
                    .padding(3)
                    .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 8))
                }
            }

            // 52 周 × 7 天矩阵
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    ZStack(alignment: .leading) {
                        Color.clear.frame(height: 14)
                        ForEach(calendarData.monthLabels, id: \.weekIndex) { label in
                            Text(label.label)
                                .font(.system(size: 10))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                .offset(x: CGFloat(20 + label.weekIndex * 15))
                        }
                    }

                    HStack(alignment: .top, spacing: 6) {
                        VStack(spacing: 4) {
                            ForEach(0..<7, id: \.self) { row in
                                Text(row == 0 ? "一" : row == 2 ? "三" : row == 4 ? "五" : row == 6 ? "日" : "")
                                    .font(.system(size: 10))
                                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                    .frame(width: 14, height: 11)
                            }
                        }

                        HStack(spacing: 4) {
                            ForEach(Array(calendarData.weeks.enumerated()), id: \.offset) { _, week in
                                VStack(spacing: 4) {
                                    ForEach(week) { cell in
                                        if !cell.inRange {
                                            Color.clear.frame(width: 11, height: 11)
                                        } else {
                                            let dayStat = readingTimeMap[cell.dateKey]
                                            let isClickable = cell.count > 0 || (dayStat?.readingTimeSec ?? 0) > 0
                                            let isSel = selectedDate == cell.dateKey
                                            HeatmapDayCell(
                                                fillColor: heatmapCellColor(cell: cell, dayStat: dayStat),
                                                isClickable: isClickable,
                                                isSelected: isSel,
                                                tooltip: effectiveHeatmapMode == .duration
                                                    ? "\(cell.dateKey)：\(dayStat != nil ? "阅读 \(Self.formatReadingDuration(dayStat!.readingTimeSec))" : "无阅读记录")"
                                                    : "\(cell.dateKey)：\(cell.count) 条划线\(dayStat != nil ? "（当日阅读 \(Self.formatReadingDuration(dayStat!.readingTimeSec))）" : "")",
                                                onTap: {
                                                    selectedDate = (selectedDate == cell.dateKey) ? nil : cell.dateKey
                                                }
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Rectangle().fill(BookEchoTheme.border(scheme).opacity(0.6)).frame(height: 1)

            HStack(alignment: .center, spacing: 12) {
                if activeList.isEmpty {
                    Text("暂无带时间戳的活跃记录")
                        .font(.system(size: 12))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                } else {
                    BookEchoFlowLayout(spacing: 6, lineSpacing: 6) {
                        Text("活跃阅读日：")
                            .font(.system(size: 11.5))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            .padding(.vertical, 3)
                        let visibleList = showAllActiveDates ? activeList : Array(activeList.prefix(6))
                        ForEach(visibleList, id: \.key) { item in
                            let isSel = selectedDate == item.key
                            Button {
                                selectedDate = (selectedDate == item.key) ? nil : item.key
                            } label: {
                                Text(item.label)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(isSel ? .white : BookEchoTheme.textMuted(scheme))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(isSel ? BookEchoTheme.accent(scheme) : BookEchoTheme.drawerBg(scheme), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        if activeList.count > 6 {
                            Button(showAllActiveDates ? "收起" : "展开更多 (\(activeList.count - 6))") {
                                showAllActiveDates.toggle()
                            }
                            .font(.system(size: 11))
                            .foregroundStyle(BookEchoTheme.accent(scheme))
                            .padding(.vertical, 3)
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    Text("少")
                    let baseColor = effectiveHeatmapMode == .duration ? Color(hex: "#10B981") : BookEchoTheme.accent(scheme)
                    RoundedRectangle(cornerRadius: 2).fill(BookEchoTheme.drawerBg(scheme)).frame(width: 10, height: 10)
                    RoundedRectangle(cornerRadius: 2).fill(baseColor.opacity(0.32)).frame(width: 10, height: 10)
                    RoundedRectangle(cornerRadius: 2).fill(baseColor.opacity(0.65)).frame(width: 10, height: 10)
                    RoundedRectangle(cornerRadius: 2).fill(baseColor).frame(width: 10, height: 10)
                    Text("多")
                }
                .font(.system(size: 10))
                .foregroundStyle(BookEchoTheme.textMuted(scheme))
            }
        }
        .padding(22)
        .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
        .shadow(color: Color.black.opacity(scheme == .dark ? 0.16 : 0.04), radius: 2, y: 1)
    }

    private func rangeButton(title: String, key: String) -> some View {
        let isSel = rangeKey == key
        return Button {
            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
                rangeKey = key
            }
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: isSel ? .medium : .regular))
                .lineLimit(1)
                .foregroundStyle(isSel ? BookEchoTheme.textPrimary(scheme) : BookEchoTheme.textMuted(scheme))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .fixedSize(horizontal: true, vertical: true)
                .background {
                    if isSel {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(BookEchoTheme.cardBg(scheme))
                            .matchedGeometryEffect(id: "heatmapRangeSlider", in: rangeNamespace)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private func heatmapCellColor(cell: CalendarCell, dayStat: DailyReadingStat?) -> Color {
        if effectiveHeatmapMode == .duration {
            let sec = dayStat?.readingTimeSec ?? 0
            let goal = (dayStat?.readingGoalSec ?? 0) > 0 ? dayStat!.readingGoalSec : 1200
            guard sec > 0 else { return BookEchoTheme.drawerBg(scheme) }
            if Double(sec) < Double(goal) * 0.5 { return Color(hex: "#10B981").opacity(0.3) }
            if sec < goal { return Color(hex: "#10B981").opacity(0.6) }
            return Color(hex: "#10B981")
        } else {
            guard cell.count > 0 else { return BookEchoTheme.drawerBg(scheme) }
            if cell.count <= 2 { return BookEchoTheme.accent(scheme).opacity(0.35) }
            if cell.count <= 5 { return BookEchoTheme.accent(scheme).opacity(0.65) }
            return BookEchoTheme.accent(scheme)
        }
    }

    // MARK: - 2.5 固定高度（或宽屏右侧分栏）当日阅读回溯面板
    private func dailyReviewPanel(
        agg: (dateMap: [String: [AnnotationItem]], dateCounts: [String: Int], years: [String], monthCurrent: Int, monthPrev: Int),
        fixedHeight: CGFloat = 280,
        isCompactSidebar: Bool = false
    ) -> some View {
        let dayAnnos = selectedDate.flatMap { agg.dateMap[$0] } ?? []
        let dayRead = selectedDate.flatMap { readingTimeMap[$0] }
        let dayBooks = selectedDate.flatMap { booksOpenedByDate[$0] } ?? []
        let hasContent = selectedDate != nil && (!dayAnnos.isEmpty || (dayRead?.readingTimeSec ?? 0) > 0 || !dayBooks.isEmpty)
        let bookMap = Dictionary(uniqueKeysWithValues: appState.activeBooks.map { ($0.assetId, $0) })
        let semMap = Dictionary(uniqueKeysWithValues: appState.colorSemantics.map { ($0.colorKey, $0) })

        return VStack(alignment: .leading, spacing: 12) {
            if hasContent, let selectedDate {
                if isCompactSidebar {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text("📅 \(selectedDate)\(Self.weekdayLabel(for: selectedDate))")
                                .font(BookEchoTheme.quoteFont(size: 15))
                                .fontWeight(.bold)
                                .foregroundStyle(BookEchoTheme.accent(scheme))
                                .lineLimit(1)
                            Spacer()
                            Button("清除选择") {
                                self.selectedDate = nil
                            }
                            .font(.system(size: 11.5))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 6))
                            .buttonStyle(.plain)
                        }

                        HStack(spacing: 8) {
                            Text("当日阅读回溯")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))

                            if let dayRead, dayRead.readingTimeSec > 0 {
                                Text("阅读 \(Self.formatReadingDuration(dayRead.readingTimeSec))\(dayRead.goalMet ? " · 已达标" : "")")
                                    .font(.system(size: 11, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(Color(hex: "#059669"))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Color(hex: "#10B981").opacity(0.12), in: Capsule())
                            }

                            Text("\(dayAnnos.count) 条划线")
                                .font(.system(size: 11.5))
                                .monospacedDigit()
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        }
                    }
                } else {
                    HStack {
                        HStack(spacing: 8) {
                            Text("📅 \(selectedDate)\(Self.weekdayLabel(for: selectedDate)) 当日阅读回溯")
                                .font(BookEchoTheme.quoteFont(size: 16))
                                .fontWeight(.bold)
                                .foregroundStyle(BookEchoTheme.accent(scheme))

                            if let dayRead, dayRead.readingTimeSec > 0 {
                                Text("阅读 \(Self.formatReadingDuration(dayRead.readingTimeSec))\(dayRead.goalMet ? " · 已达标" : "")")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(Color(hex: "#059669"))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color(hex: "#10B981").opacity(0.12), in: Capsule())
                            }

                            Text("\(dayAnnos.count) 条划线")
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        }
                        Spacer()
                        Button("清除选择") {
                            self.selectedDate = nil
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 6))
                        .buttonStyle(.plain)
                    }
                }

                Rectangle().fill(BookEchoTheme.border(scheme).opacity(0.6)).frame(height: 1)

                if !dayBooks.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Text("当日在读书籍：")
                                .font(.system(size: 11))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                            ForEach(dayBooks) { b in
                                Button {
                                    appState.selectBook(b)
                                } label: {
                                    HStack(spacing: 3) {
                                        Text("《\(b.title)》")
                                            .font(BookEchoTheme.quoteFont(size: 11.5))
                                        Image(systemName: "arrow.up.right")
                                            .font(.system(size: 9))
                                    }
                                    .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(BookEchoTheme.drawerBg(scheme), in: RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if dayAnnos.isEmpty {
                    Text(dayRead != nil && dayRead!.readingTimeSec > 0
                        ? "当日在 Apple Books 阅读了 \(Self.formatReadingDuration(dayRead!.readingTimeSec))，未留下新的划线笔记。"
                        : "当日有 Apple Books 阅读记录，但未留下新的划线笔记。")
                        .font(.system(size: 12))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(dayAnnos) { a in
                                let targetBook = bookMap[a.assetId]
                                let sem = semMap[a.colorKey]
                                let barColor = Color(hex: sem?.hexColor ?? "#B85D3B")
                                VStack(alignment: .leading, spacing: 6) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            if let targetBook {
                                                Button {
                                                    appState.selectBook(targetBook)
                                                } label: {
                                                    HStack(spacing: 3) {
                                                        Text("《\(targetBook.title)》")
                                                            .font(BookEchoTheme.quoteFont(size: 12))
                                                            .fontWeight(.semibold)
                                                            .lineLimit(1)
                                                        Image(systemName: "arrow.up.right")
                                                            .font(.system(size: 9))
                                                    }
                                                    .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                                                }
                                                .buttonStyle(.plain)
                                            }

                                            if !isCompactSidebar {
                                                Text("· \(a.chapterTitle)")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                                    .lineLimit(1)
                                            }

                                            Spacer(minLength: 4)

                                            if let sem {
                                                Text(sem.label)
                                                    .font(.system(size: 10, weight: .medium))
                                                    .foregroundStyle(barColor)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(barColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 4))
                                            }
                                        }

                                        if isCompactSidebar && !a.chapterTitle.isEmpty {
                                            Text(a.chapterTitle)
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                                .lineLimit(1)
                                        }
                                    }

                                    Text("“\(a.selectedText)”")
                                        .font(BookEchoTheme.quoteFont(size: 13.5))
                                        .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                                        .textSelection(.enabled)

                                    if let note = a.note, !note.isEmpty {
                                        HStack(alignment: .top, spacing: 4) {
                                            Text("想法：")
                                                .fontWeight(.medium)
                                                .foregroundStyle(BookEchoTheme.textPrimary(scheme).opacity(0.8))
                                            Text(note)
                                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                        }
                                        .font(.system(size: 11))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(BookEchoTheme.cardBg(scheme).opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
                                    }
                                    if !a.customNote.isEmpty {
                                        HStack(alignment: .top, spacing: 4) {
                                            Text("延伸思考：")
                                                .fontWeight(.medium)
                                                .foregroundStyle(BookEchoTheme.accent(scheme))
                                            Text(a.customNote)
                                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                        }
                                        .font(.system(size: 11))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(BookEchoTheme.accent(scheme).opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                                    }
                                }
                                .padding(.leading, 14)
                                .padding(.trailing, 12)
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(BookEchoTheme.drawerBg(scheme).opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
                                .overlay(alignment: .leading) {
                                    Rectangle().fill(barColor).frame(width: 3.5)
                                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10))
                                }
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(BookEchoTheme.border(scheme).opacity(0.5), lineWidth: 1)
                                )
                            }
                        }
                    }
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "calendar")
                        .font(.system(size: 24))
                        .foregroundStyle(BookEchoTheme.accent(scheme).opacity(0.6))
                    Text("当日阅读回溯")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(BookEchoTheme.textPrimary(scheme).opacity(0.85))
                    Text("点击上方阅读时长柱条、热力图方格或活跃阅读日，在此固定区域查看当日阅读时长、在读书籍与完整划线笔记。")
                        .font(.system(size: 12))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(22)
        .frame(height: fixedHeight)
        .frame(maxWidth: .infinity)
        .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(hasContent ? BookEchoTheme.accent(scheme).opacity(0.45) : BookEchoTheme.border(scheme), lineWidth: 1)
        )
    }

    // MARK: - 3. 24 小时阅读生物钟 & 每周阅读节律
    private var hourlyRhythmCard: some View {
        let maxH = max(1, rhythm.hourlyCounts.max() ?? 1)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .foregroundStyle(BookEchoTheme.accent(scheme))
                    Text("24 小时阅读生物钟")
                        .font(BookEchoTheme.quoteFont(size: 16))
                        .fontWeight(.bold)
                }
                Spacer()
                Text("\(rhythm.chronotypeLabel)\(rhythm.peakHour != nil ? String(format: " · 峰值 %02d:00", rhythm.peakHour!) : "")")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BookEchoTheme.accent(scheme))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(BookEchoTheme.drawerBg(scheme), in: Capsule())
            }

            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<24, id: \.self) { hour in
                    let cnt = rhythm.hourlyCounts[hour]
                    let pct = cnt > 0 ? max(0.12, Double(cnt) / Double(maxH)) : 0.04
                    let isPeak = hour == rhythm.peakHour && cnt > 0
                    RoundedRectangle(cornerRadius: 2)
                        .fill(
                            cnt == 0 ? BookEchoTheme.drawerBg(scheme) :
                            isPeak ? BookEchoTheme.accent(scheme) : BookEchoTheme.accent(scheme).opacity(0.45)
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: 100 * pct)
                        .help(String(format: "%02d:00–%02d:00：%d 条划线", hour, hour + 1, cnt))
                }
            }
            .frame(height: 104, alignment: .bottom)

            HStack {
                Text("00:00"); Spacer(); Text("06:00"); Spacer(); Text("12:00"); Spacer(); Text("18:00"); Spacer(); Text("23:00")
            }
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(BookEchoTheme.textMuted(scheme))
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
    }

    private var weekdayRhythmCard: some View {
        let maxW = max(1, rhythm.weekdayCounts.max() ?? 1)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "square.stack.3d.up")
                        .foregroundStyle(BookEchoTheme.accent(scheme))
                    Text("每周阅读节律分布")
                        .font(BookEchoTheme.quoteFont(size: 16))
                        .fontWeight(.bold)
                }
                Spacer()
                Text("周一至周日累计分布")
                    .font(.system(size: 11.5))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
            }

            HStack(alignment: .bottom, spacing: 10) {
                ForEach(0..<7, id: \.self) { idx in
                    let cnt = rhythm.weekdayCounts[idx]
                    let pct = cnt > 0 ? max(0.12, Double(cnt) / Double(maxW)) : 0.05
                    let isWeekend = idx >= 5
                    VStack(spacing: 4) {
                        Text(cnt > 0 ? "\(cnt)" : " ")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        RoundedRectangle(cornerRadius: 4)
                            .fill(
                                cnt == 0 ? BookEchoTheme.drawerBg(scheme) :
                                isWeekend ? Color.orange.opacity(0.82) : BookEchoTheme.accent(scheme).opacity(0.75)
                            )
                            .frame(maxWidth: 32)
                            .frame(height: 82 * pct)
                            .help("\(weekdayNames[idx])：\(cnt) 条记录")
                        Text(weekdayNames[idx])
                            .font(.system(size: 11))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 120, alignment: .bottom)
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
    }

    // MARK: - 4. Top 5 重点精读书籍 & 6 色语义分布
    private func topBooksCard(booksWithNotes: [BookItem]) -> some View {
        let top5 = Array(booksWithNotes.sorted { $0.highlightsCount > $1.highlightsCount }.prefix(5))
        let maxCount = max(1, top5.first?.highlightsCount ?? 1)

        var noteCounts: [String: Int] = [:]
        for a in scopedAnnotations {
            if a.isStarred || !(a.note ?? "").isEmpty || !a.customNote.isEmpty {
                noteCounts[a.assetId, default: 0] += 1
            }
        }

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 6) {
                Image(systemName: "rosette")
                    .foregroundStyle(BookEchoTheme.accent(scheme))
                Text("重点精读书籍 Top 5")
                    .font(BookEchoTheme.quoteFont(size: 16))
                    .fontWeight(.bold)
            }

            if top5.isEmpty {
                Text("暂无带划线笔记的书籍")
                    .font(.system(size: 12))
                    .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
            } else {
                VStack(spacing: 14) {
                    ForEach(Array(top5.enumerated()), id: \.element.assetId) { idx, b in
                        let noted = noteCounts[b.assetId] ?? 0
                        let pct = b.readingProgress <= 1 ? Int((b.readingProgress * 100).rounded()) : Int(b.readingProgress.rounded())
                        HStack(spacing: 12) {
                            Color.clear
                                .frame(width: 32, height: 44)
                                .background(BookEchoTheme.drawerBg(scheme))
                                .overlay { BookCoverView(book: b) }
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(BookEchoTheme.border(scheme), lineWidth: 1))

                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Button {
                                        appState.selectBook(b)
                                    } label: {
                                        Text("\(idx + 1). \(b.title)")
                                            .font(BookEchoTheme.quoteFont(size: 13))
                                            .fontWeight(.medium)
                                            .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                                            .lineLimit(1)
                                    }
                                    .buttonStyle(.plain)
                                    Spacer()
                                    Text("\(b.highlightsCount) 条\(noted > 0 ? " · \(noted) 批注" : "") · \(min(100, pct))%")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                }

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(BookEchoTheme.drawerBg(scheme))
                                        Capsule()
                                            .fill(BookEchoTheme.accent(scheme))
                                            .frame(width: geo.size.width * max(0.08, CGFloat(b.highlightsCount) / CGFloat(maxCount)))
                                    }
                                }
                                .frame(height: 7)
                            }
                        }
                    }
                }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
    }

    private func colorBreakdownCard(totalHighlights: Int) -> some View {
        var counts: [HighlightColor: Int] = [:]
        var noted: [HighlightColor: Int] = [:]
        for a in scopedAnnotations {
            counts[a.colorKey, default: 0] += 1
            if a.isStarred || !(a.note ?? "").isEmpty || !a.customNote.isEmpty {
                noted[a.colorKey, default: 0] += 1
            }
        }

        let items = appState.colorSemantics.map { sem -> (sem: ColorSemanticConfig, count: Int, pct: Int, noteRate: Int) in
            let c = counts[sem.colorKey] ?? 0
            let n = noted[sem.colorKey] ?? 0
            let pct = totalHighlights > 0 ? Int((Double(c) / Double(totalHighlights) * 100).rounded()) : 0
            let nr = c > 0 ? Int((Double(n) / Double(c) * 100).rounded()) : 0
            return (sem, c, pct, nr)
        }

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "paintpalette")
                        .foregroundStyle(BookEchoTheme.accent(scheme))
                    Text("高亮色彩语义分布")
                        .font(BookEchoTheme.quoteFont(size: 16))
                        .fontWeight(.bold)
                }
                Spacer()
                Button {
                    appState.openSettings(tab: .highlights)
                } label: {
                    Label("自定义语义", systemImage: "pencil")
                        .font(.system(size: 11.5))
                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                }
                .buttonStyle(.plain)
            }

            // 堆叠比例条
            GeometryReader { geo in
                HStack(spacing: 2) {
                    let active = items.filter { $0.count > 0 }
                    let sumCount = max(1, active.reduce(0) { $0 + $1.count })
                    if active.isEmpty {
                        Capsule().fill(BookEchoTheme.drawerBg(scheme))
                    } else {
                        ForEach(active, id: \.sem.colorKey) { item in
                            Rectangle()
                                .fill(Color(hex: item.sem.hexColor))
                                .frame(width: max(4, (geo.size.width - CGFloat(max(0, active.count - 1) * 2)) * CGFloat(item.count) / CGFloat(sumCount)))
                        }
                    }
                }
            }
            .frame(height: 11)
            .clipShape(Capsule())

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(items, id: \.sem.colorKey) { item in
                    HStack {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(Color(hex: item.sem.hexColor))
                                .frame(width: 9, height: 9)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.sem.label)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                                if item.count > 0 {
                                    Text("批注率 \(item.noteRate)%")
                                        .font(.system(size: 10))
                                        .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                }
                            }
                        }
                        Spacer()
                        Text("\(item.count) (\(item.pct)%)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                    }
                    .padding(10)
                    .background(BookEchoTheme.drawerBg(scheme).opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
    }

    // MARK: - 5. 高频主题标签 & 常读知识领域
    private func computeTopTagsAndGenres(booksWithNotes: [BookItem]) -> (topTags: [(String, Int)], topGenres: [(String, Int)]) {
        var tagCounts: [String: Int] = [:]
        for a in scopedAnnotations {
            for t in a.tags { tagCounts[t, default: 0] += 1 }
        }
        let topTags = tagCounts.sorted { $0.value > $1.value }.prefix(10).map { ($0.key, $0.value) }

        var genreCounts: [String: Int] = [:]
        for b in booksWithNotes {
            if let g = b.genre?.trimmingCharacters(in: .whitespacesAndNewlines), !g.isEmpty, g != "未分类" {
                genreCounts[g, default: 0] += max(1, b.highlightsCount)
            }
        }
        let topGenres = genreCounts.sorted { $0.value > $1.value }.prefix(6).map { ($0.key, $0.value) }
        return (topTags, topGenres)
    }

    @ViewBuilder
    private func tagsAndGenresRow(booksWithNotes: [BookItem]) -> some View {
        let computed = computeTopTagsAndGenres(booksWithNotes: booksWithNotes)
        let topTags = computed.topTags
        let topGenres = computed.topGenres

        if !topTags.isEmpty || !topGenres.isEmpty {
            HStack(alignment: .top, spacing: 20) {
                if !topTags.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            HStack(spacing: 6) {
                                Image(systemName: "number")
                                    .foregroundStyle(BookEchoTheme.accent(scheme))
                                Text("高频思考主题标签")
                                    .font(BookEchoTheme.quoteFont(size: 16))
                                    .fontWeight(.bold)
                            }
                            Spacer()
                            Text("点击标签前往知识网络")
                                .font(.system(size: 11))
                                .foregroundStyle(BookEchoTheme.textMuted(scheme))
                        }

                        BookEchoFlowLayout(spacing: 8, lineSpacing: 8) {
                            ForEach(topTags, id: \.0) { tag, count in
                                Button {
                                    appState.openTagInGraph(tag)
                                } label: {
                                    HStack(spacing: 6) {
                                        Text("#\(tag)")
                                            .font(.system(size: 12))
                                        Text("\(count)")
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                    }
                                    .foregroundStyle(BookEchoTheme.textPrimary(scheme))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(BookEchoTheme.drawerBg(scheme).opacity(0.7), in: Capsule())
                                    .overlay(Capsule().stroke(BookEchoTheme.border(scheme), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
                }

                if !topGenres.isEmpty {
                    let maxG = max(1, topGenres.first?.1 ?? 1)
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 6) {
                            Image(systemName: "book")
                                .foregroundStyle(BookEchoTheme.accent(scheme))
                            Text("常读知识领域分布")
                                .font(BookEchoTheme.quoteFont(size: 16))
                                .fontWeight(.bold)
                        }

                        VStack(spacing: 12) {
                            ForEach(topGenres, id: \.0) { genre, count in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(genre)
                                            .font(.system(size: 12, weight: .medium))
                                        Spacer()
                                        Text("\(count) 条笔记")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(BookEchoTheme.textMuted(scheme))
                                    }
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(BookEchoTheme.drawerBg(scheme))
                                            Capsule()
                                                .fill(Color.orange.opacity(0.8))
                                                .frame(width: geo.size.width * max(0.1, CGFloat(count) / CGFloat(maxG)))
                                        }
                                    }
                                    .frame(height: 6)
                                }
                            }
                        }
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(BookEchoTheme.cardBg(scheme), in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(BookEchoTheme.border(scheme), lineWidth: 1))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 辅助算法函数
    private static func formatReadingDuration(_ seconds: Int) -> String {
        guard seconds > 0 else { return "0 分钟" }
        if seconds < 60 { return "\(seconds) 秒" }
        if seconds < 3600 {
            let mins = Double(seconds) / 60.0
            let formatted = mins < 10 ? String(format: "%.1f", mins).replacingOccurrences(of: ".0", with: "") : "\(Int(mins.rounded()))"
            return "\(formatted) 分钟"
        }
        let hours = String(format: "%.1f", Double(seconds) / 3600.0).replacingOccurrences(of: ".0", with: "")
        return "\(hours) 小时"
    }

    private static func toDateKey(_ ms: Int64) -> String {
        let date = Date(timeIntervalSince1970: Double(ms) / 1000.0)
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
    }

    private static func weekdayLabel(for dateKey: String) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        guard let d = fmt.date(from: dateKey) else { return "" }
        let idx = (Calendar.current.component(.weekday, from: d) + 5) % 7
        guard (0..<7).contains(idx) else { return "" }
        return "（\(weekdayNames[idx])）"
    }

    private static func buildCalendarWeeks(
        counts: [String: Int],
        rangeKey: String
    ) -> (weeks: [[CalendarCell]], monthLabels: [(weekIndex: Int, label: String)]) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())

        let startDate: Date
        let endDate: Date
        if rangeKey == "rolling_year" {
            endDate = today
            startDate = cal.date(byAdding: .day, value: -363, to: endDate) ?? endDate
        } else {
            let year = Int(rangeKey) ?? cal.component(.year, from: today)
            startDate = cal.date(from: DateComponents(year: year, month: 1, day: 1)) ?? today
            endDate = cal.date(from: DateComponents(year: year, month: 12, day: 31)) ?? today
        }

        func mondayIndex(_ date: Date) -> Int {
            // weekday: 1=Sun, 2=Mon .. 7=Sat -> 0=Mon .. 6=Sun
            (cal.component(.weekday, from: date) + 5) % 7
        }

        let gridStart = cal.date(byAdding: .day, value: -mondayIndex(startDate), to: startDate) ?? startDate
        let gridEnd = cal.date(byAdding: .day, value: 6 - mondayIndex(endDate), to: endDate) ?? endDate

        var weeks: [[CalendarCell]] = []
        var monthLabels: [(weekIndex: Int, label: String)] = []
        var lastMonth = -1
        var cursor = gridStart

        while cursor <= gridEnd {
            var week: [CalendarCell] = []
            let wIdx = weeks.count
            for _ in 0..<7 {
                let inRange = cursor >= startDate && cursor <= endDate
                let comps = cal.dateComponents([.year, .month, .day], from: cursor)
                let key = String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
                let month = comps.month ?? 1
                let day = comps.day ?? 1
                if inRange && month != lastMonth && day <= 7 {
                    monthLabels.append((wIdx, "\(month)月"))
                    lastMonth = month
                }
                week.append(CalendarCell(
                    dateKey: key,
                    count: inRange ? (counts[key] ?? 0) : 0,
                    inRange: inRange,
                    month: month,
                    dayOfMonth: day
                ))
                cursor = cal.date(byAdding: .day, value: 1, to: cursor) ?? cursor.addingTimeInterval(86400)
            }
            weeks.append(week)
        }
        return (weeks, monthLabels)
    }

    private static func calculateStreaks(_ keys: [String]) -> (activeDays: Int, longest: Int, current: Int) {
        let sorted = Array(Set(keys.filter { $0.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil })).sorted()
        guard !sorted.isEmpty else { return (0, 0, 0) }

        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        fmt.timeZone = TimeZone(secondsFromGMT: 0)

        let dayNums = sorted.compactMap { fmt.date(from: $0).map { Int($0.timeIntervalSince1970 / 86400) } }
        guard !dayNums.isEmpty else { return (0, 0, 0) }

        var longest = 1
        var running = 1
        for i in 1..<dayNums.count {
            if dayNums[i] - dayNums[i - 1] == 1 {
                running += 1
                longest = max(longest, running)
            } else {
                running = 1
            }
        }

        let todayNum = Int(Date().timeIntervalSince1970 / 86400)
        var current = 0
        if let last = dayNums.last, todayNum - last <= 1 {
            current = 1
            var i = dayNums.count - 2
            while i >= 0 {
                if dayNums[i + 1] - dayNums[i] == 1 {
                    current += 1
                    i -= 1
                } else {
                    break
                }
            }
        }
        return (sorted.count, longest, current)
    }

    private static func computeReadingRhythm(_ annotations: [AnnotationItem]) -> ReadingRhythm {
        var hourly = [Int](repeating: 0, count: 24)
        var weekday = [Int](repeating: 0, count: 7)
        let cal = Calendar.current

        for a in annotations {
            let ts = a.creationDateMs > 0 ? a.creationDateMs : a.modificationDateMs
            guard ts > 0 else { continue }
            let d = Date(timeIntervalSince1970: Double(ts) / 1000.0)
            let hr = cal.component(.hour, from: d)
            let dow = (cal.component(.weekday, from: d) + 5) % 7
            if (0..<24).contains(hr) { hourly[hr] += 1 }
            if (0..<7).contains(dow) { weekday[dow] += 1 }
        }

        var peakHour: Int?
        var peakVal = 0
        for h in 0..<24 where hourly[h] > peakVal {
            peakVal = hourly[h]
            peakHour = h
        }

        let label: String
        if let peakHour {
            switch peakHour {
            case 5..<9: label = "🌅 清晨阅读者"
            case 9..<12: label = "☀️ 上午专注型"
            case 12..<18: label = "🌤 午后漫读型"
            case 18..<22: label = "🌆 傍晚沉淀型"
            default: label = "🌙 深夜沉浸型"
            }
        } else {
            label = "等待更多划线记录"
        }

        return ReadingRhythm(hourlyCounts: hourly, weekdayCounts: weekday, peakHour: peakHour, chronotypeLabel: label)
    }
}

/// 热力图单日方格（悬停放大 + 选中态内衬外环）
private struct HeatmapDayCell: View {
    @Environment(\.colorScheme) private var scheme
    let fillColor: Color
    let isClickable: Bool
    let isSelected: Bool
    let tooltip: String
    let onTap: () -> Void

    @State private var isHovered = false

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(fillColor)
            .frame(width: 11, height: 11)
            .overlay(
                RoundedRectangle(cornerRadius: 2)
                    .stroke(isSelected ? BookEchoTheme.cardBg(scheme) : .clear, lineWidth: 1)
                    .padding(-1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 3)
                    .stroke(isSelected ? BookEchoTheme.textPrimary(scheme) : .clear, lineWidth: 1.5)
                    .padding(-2)
            )
            .scaleEffect(isClickable && isHovered ? 1.25 : 1.0)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { isHovered = $0 }
            .onTapGesture {
                if isClickable { onTap() }
            }
            .help(tooltip)
    }
}
