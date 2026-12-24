import SwiftUI

/// 学习统计：汇总 / 记单词 / 记语法三个视角，连续打卡、测试正确率与打卡日历。
struct StatsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    private enum Scope: String, CaseIterable, Identifiable {
        case all
        case words
        case grammar

        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: return "汇总"
            case .words: return "记单词"
            case .grammar: return "记语法"
            }
        }
    }

    @State private var scope: Scope = .all
    @State private var monthAnchor: Date = StatsView.startOfMonth(Date())
    @State private var selectedKey: String = AppStore.dayKey()

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.locale = Locale(identifier: "zh_CN")
        return c
    }

    private var log: [String: StudyDayRecord] { store.state.studyLog }

    private var totalWords: Int {
        log.values.reduce(0) { $0 + $1.learned + $1.reviewed }
    }

    private var totalGrammar: Int {
        log.values.reduce(0) { $0 + ($1.grammarLearned ?? 0) + ($1.grammarReviewed ?? 0) }
    }

    private var quizTotalAll: Int { log.values.reduce(0) { $0 + $1.quizTotal } }
    private var quizCorrectAll: Int { log.values.reduce(0) { $0 + $1.quizCorrect } }

    private var wordQuizTotal: Int { log.values.reduce(0) { $0 + wordQuizCount($1).total } }
    private var wordQuizCorrect: Int { log.values.reduce(0) { $0 + wordQuizCount($1).correct } }

    private var grammarQuizTotal: Int { log.values.reduce(0) { $0 + ($1.grammarQuizTotal ?? 0) } }
    private var grammarQuizCorrect: Int { log.values.reduce(0) { $0 + ($1.grammarQuizCorrect ?? 0) } }

    /// 兼容旧记录：没有分项且只有 quizTotal 时，旧测试全部归入单词测试。
    private func wordQuizCount(_ rec: StudyDayRecord) -> (total: Int, correct: Int) {
        if let total = rec.wordQuizTotal {
            return (total, rec.wordQuizCorrect ?? 0)
        }
        if rec.grammarQuizTotal == nil {
            return (rec.quizTotal, rec.quizCorrect)
        }
        return (0, 0)
    }

    /// 单词视角当天是否打卡成功：需要当天全部词单任务（新学 + 当天所有复习）都完成。
    /// 旧版记录没有打卡标记（nil），回退到按学习量判断，避免升级后历史打卡丢失。
    private func wordCheckedIn(_ rec: StudyDayRecord) -> Bool {
        if let checked = rec.wordCheckedIn { return checked }
        return rec.learned > 0 || rec.reviewed > 0 || wordQuizCount(rec).total > 0
    }

    /// 语法视角当天是否打卡成功：需要当天全部语法任务（新学 + 当天所有复习）都完成。
    private func grammarCheckedIn(_ rec: StudyDayRecord) -> Bool {
        if let checked = rec.grammarCheckedIn { return checked }
        return (rec.grammarLearned ?? 0) > 0 || (rec.grammarReviewed ?? 0) > 0 || (rec.grammarQuizTotal ?? 0) > 0
    }

    private func isActive(_ rec: StudyDayRecord) -> Bool {
        switch scope {
        case .all: return wordCheckedIn(rec) || grammarCheckedIn(rec)
        case .words: return wordCheckedIn(rec)
        case .grammar: return grammarCheckedIn(rec)
        }
    }

    /// 当前视角下当天是否有任意学习 / 测试记录（用于决定是否展示当日明细）。
    private func hasActivity(_ rec: StudyDayRecord) -> Bool {
        switch scope {
        case .all: return rec.hasActivity
        case .words: return rec.learned > 0 || rec.reviewed > 0 || wordQuizCount(rec).total > 0
        case .grammar:
            return (rec.grammarLearned ?? 0) > 0 || (rec.grammarReviewed ?? 0) > 0 || (rec.grammarQuizTotal ?? 0) > 0
        }
    }

    private var incompleteCheckInText: String {
        switch scope {
        case .all: return "未完成当日全部任务"
        case .words: return "未完成当日全部词单"
        case .grammar: return "未完成当日全部语法单"
        }
    }

    private var checkedDays: Int { log.values.filter { isActive($0) }.count }

    private var streak: Int {
        var count = 0
        var cursor = calendar.startOfDay(for: Date())
        if store.record(key: AppStore.dayKey(cursor)).map({ isActive($0) }) != true {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = yesterday
        }
        while let rec = store.record(key: AppStore.dayKey(cursor)), isActive(rec) {
            count += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return count
    }

    private func accuracy(_ correct: Int, _ total: Int) -> (value: String, unit: String) {
        total > 0
            ? ("\(Int(round(Double(correct) / Double(total) * 100)))", "%")
            : ("—", "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("", selection: $scope) {
                        ForEach(Scope.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    if store.settings.dailyGoal > 0 {
                        dailyGoalCard
                    }
                    summaryGrid
                    studyReportCard
                    quizAnalysisCard
                    calendarCard
                    dayDetail
                }
                .padding(16)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("学习统计")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var dailyGoalCard: some View {
        let done = (store.record(key: AppStore.dayKey())?.learned ?? 0)
            + (store.record(key: AppStore.dayKey())?.reviewed ?? 0)
            + (store.record(key: AppStore.dayKey())?.grammarLearned ?? 0)
            + (store.record(key: AppStore.dayKey())?.grammarReviewed ?? 0)
        let goal = store.settings.dailyGoal
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("今日学习目标")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer(minLength: 0)
                Text(done >= goal ? "已达成" : "还差 \(goal - done) 个")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(done >= goal ? Color.brandAccent : .secondary)
            }
            HStack(alignment: .bottom, spacing: 4) {
                Text("\(done)")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(.brandAccent)
                Text("/ \(goal) 个")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
            }
            ProgressView(value: Double(min(done, goal)), total: Double(goal))
                .tint(.brandAccent)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }

    private var summaryGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
            ForEach(Array(cards.enumerated()), id: \.offset) { _, card in
                statCard(title: card.title, value: card.value, unit: card.unit)
            }
        }
    }

    private var cards: [(title: String, value: String, unit: String)] {
        let streakText = "\(streak)"
        let daysText = "\(checkedDays)"
        switch scope {
        case .all:
            let acc = accuracy(quizCorrectAll, quizTotalAll)
            return [
                ("连续打卡", streakText, "天"),
                ("累计打卡", daysText, "天"),
                ("累计词次", "\(totalWords)", "词"),
                ("累计语法", "\(totalGrammar)", "条"),
                ("测试正确率", acc.value, acc.unit),
                ("累计时长", Self.durationText(store.totalStudySeconds()), ""),
            ]
        case .words:
            let acc = accuracy(wordQuizCorrect, wordQuizTotal)
            return [
                ("连续打卡", streakText, "天"),
                ("累计打卡", daysText, "天"),
                ("累计词次", "\(totalWords)", "词"),
                ("已掌握", "\(store.knownWordIDs().count)", "词"),
                ("单词测试", acc.value, acc.unit),
            ]
        case .grammar:
            let acc = accuracy(grammarQuizCorrect, grammarQuizTotal)
            return [
                ("连续打卡", streakText, "天"),
                ("累计打卡", daysText, "天"),
                ("累计语法", "\(totalGrammar)", "条"),
                ("已掌握", "\(store.masteredGrammarCount())", "条"),
                ("语法测试", acc.value, acc.unit),
            ]
        }
    }

    private func statCard(title: String, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 14))
                .foregroundColor(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 26, weight: .semibold))
                    .monospacedDigit()
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private var calendarCard: some View {
        VStack(spacing: 12) {
            HStack {
                Button {
                    shiftMonth(-1)
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 40, height: 36)
                }

                Spacer()

                Text(monthTitle)
                    .font(.system(size: 17, weight: .semibold))

                Spacer()

                Button {
                    shiftMonth(1)
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 40, height: 36)
                }
            }

            HStack(spacing: 0) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { day in
                    Text(day)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                ForEach(0..<leadingBlanks, id: \.self) { _ in
                    Color.clear.frame(height: 38)
                }
                ForEach(monthDays, id: \.self) { day in
                    dayCell(day)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func dayCell(_ day: Int) -> some View {
        let date = dateFor(day)
        let key = AppStore.dayKey(date)
        let active = store.record(key: key).map { isActive($0) } == true
        let selected = key == selectedKey
        let isToday = calendar.isDateInToday(date)

        return Button {
            selectedKey = key
        } label: {
            Text("\(day)")
                .font(.system(size: 15, weight: active || selected ? .semibold : .regular))
                .monospacedDigit()
                .foregroundColor(selected ? .white : (active ? .brandAccent : .primary))
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(selected ? Color.accentFill : (active ? Color.brandAccent.opacity(0.14) : Color.clear))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(isToday && !selected ? Color.brandAccent : Color.clear, lineWidth: 1.2)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var dayDetail: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(selectedDateTitle)
                .font(.system(size: 16, weight: .semibold))
            if let rec = store.record(key: selectedKey), hasActivity(rec) {
                detailLine("打卡", isActive(rec) ? "已打卡" : incompleteCheckInText)
                if scope != .grammar {
                    if rec.learned > 0 {
                        detailLine("学习", "\(rec.learned) 词")
                    }
                    if rec.reviewed > 0 {
                        detailLine("复习", "\(rec.reviewed) 词")
                    }
                    let wq = wordQuizCount(rec)
                    if wq.total > 0 {
                        detailLine("单词测试", "\(wq.correct) / \(wq.total) 正确")
                    }
                }
                if scope != .words {
                    if let learned = rec.grammarLearned, learned > 0 {
                        detailLine("语法学习", "\(learned) 条")
                    }
                    if let reviewed = rec.grammarReviewed, reviewed > 0 {
                        detailLine("语法复习", "\(reviewed) 条")
                    }
                    if let gq = rec.grammarQuizTotal, gq > 0 {
                        detailLine("语法测试", "\(rec.grammarQuizCorrect ?? 0) / \(gq) 正确")
                    }
                }
                if scope == .all && rec.quizTotal > 0 && wordQuizCount(rec).total > 0 && (rec.grammarQuizTotal ?? 0) > 0 {
                    detailLine("测试合计", "\(rec.quizCorrect) / \(rec.quizTotal) 正确")
                }
            } else {
                Text(scope == .all ? "无学习记录" : (scope == .words ? "无单词学习记录" : "无语法学习记录"))
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func detailLine(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 15))
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 15, weight: .medium))
        }
    }

    private var monthTitle: String {
        let comps = calendar.dateComponents([.year, .month], from: monthAnchor)
        return "\(comps.year ?? 0)年\(comps.month ?? 0)月"
    }

    private var selectedDateTitle: String {
        let parts = selectedKey.split(separator: "-")
        guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2]) else { return selectedKey }
        return "\(m)月\(d)日"
    }

    private var monthDays: [Int] {
        guard let range = calendar.range(of: .day, in: .month, for: monthAnchor) else { return [] }
        return Array(range)
    }

    private var leadingBlanks: Int {
        let comps = calendar.dateComponents([.year, .month], from: monthAnchor)
        guard let first = calendar.date(from: comps) else { return 0 }
        let weekday = calendar.component(.weekday, from: first)
        return (weekday - calendar.firstWeekday + 7) % 7
    }

    private func dateFor(_ day: Int) -> Date {
        var comps = calendar.dateComponents([.year, .month], from: monthAnchor)
        comps.day = day
        return calendar.date(from: comps) ?? monthAnchor
    }

    private func shiftMonth(_ delta: Int) {
        if let newDate = calendar.date(byAdding: .month, value: delta, to: monthAnchor) {
            monthAnchor = newDate
        }
    }

    private static func startOfMonth(_ date: Date) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        let comps = c.dateComponents([.year, .month], from: date)
        return c.date(from: comps) ?? date
    }

    // MARK: 学习时长与周 / 月报告

    private enum ReportRange: String, CaseIterable, Identifiable {
        case week
        case month
        var id: String { rawValue }
        var title: String { self == .week ? "近 7 天" : "近 30 天" }
        var days: Int { self == .week ? 7 : 30 }
    }

    @State private var reportRange: ReportRange = .week

    private var studyReportCard: some View {
        let days = reportRange.days
        let byDay = store.studySecondsByDay(lastDays: days)
        let totalSeconds = byDay.values.reduce(0, +)
        let activeDays = byDay.values.filter { $0 > 0 }.count
        let maxSeconds = byDay.values.max() ?? 0
        let avgSeconds = activeDays > 0 ? totalSeconds / activeDays : 0

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("学习报告")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer(minLength: 0)
                Picker("", selection: $reportRange) {
                    ForEach(ReportRange.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
            }

            HStack(spacing: 8) {
                reportTile(title: "总时长", value: Self.durationText(totalSeconds))
                reportTile(title: "学习天数", value: "\(activeDays) 天")
                reportTile(title: "日均时长", value: Self.durationText(avgSeconds))
            }

            // 每日时长柱状图
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<days, id: \.self) { offset in
                    let date = calendar.date(byAdding: .day, value: -(days - 1 - offset), to: calendar.startOfDay(for: Date())) ?? Date()
                    let key = AppStore.dayKey(date)
                    let secs = byDay[key] ?? 0
                    let ratio = maxSeconds > 0 ? Double(secs) / Double(maxSeconds) : 0
                    VStack(spacing: 2) {
                        Rectangle()
                            .fill(secs > 0 ? Color.brandAccent : Color.secondary.opacity(0.15))
                            .frame(height: max(4, 56 * ratio))
                            .cornerRadius(2)
                        if days == 7 || offset % 5 == 0 {
                            Text(Self.shortDayLabel(date))
                                .font(.system(size: 9))
                                .foregroundColor(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 76)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }

    private func reportTile(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.brandAccent)
            Text(title)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(.systemGroupedBackground)))
    }

    private static func durationText(_ seconds: Int) -> String {
        let minutes = seconds / 60
        let h = minutes / 60
        let m = minutes % 60
        if h > 0 { return "\(h)小时\(m)分" }
        return "\(m) 分钟"
    }

    private static func shortDayLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "d"
        return f.string(from: date)
    }

    // MARK: 测试结果分析（按级别强弱项）

    private var quizAnalysisCard: some View {
        let buckets = store.quizBuckets()
        let levelOrder = ["N5", "N4", "N3", "N2", "N1", "未分级", ""]
        let rows: [(label: String, kind: String, bucket: QuizBucket)] = levelOrder.compactMap { lv in
            let wKey = "word:\(lv)"
            let gKey = "grammar:\(lv)"
            let w = buckets[wKey]
            let g = buckets[gKey]
            if w == nil && g == nil { return nil }
            let total = (w?.total ?? 0) + (g?.total ?? 0)
            guard total > 0 else { return nil }
            let correct = (w?.correct ?? 0) + (g?.correct ?? 0)
            let label = lv.isEmpty ? "未分级" : (lv == "未分级" ? lv : "JLPT \(lv)")
            return (label, lv, QuizBucket(correct: correct, total: total))
        }
        let ranked = rows.filter { $0.bucket.total >= 3 }.sorted { $0.bucket.accuracy < $1.bucket.accuracy }
        let weakest = ranked.first
        let strongest = ranked.last

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("测试结果分析")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer(minLength: 0)
                Text("按级别")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            if rows.isEmpty {
                Text("完成几次单词或语法强化测试后，这里会按级别显示正确率，帮你找到强弱项。")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            } else {
                if let w = weakest, let s = strongest, w.label != s.label {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12))
                            .foregroundColor(.green)
                        Text("较强：\(s.label) \(Int((s.bucket.accuracy * 100).rounded()))%")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.down.right")
                            .font(.system(size: 12))
                            .foregroundColor(.orange)
                        Text("较弱：\(w.label) \(Int((w.bucket.accuracy * 100).rounded()))%")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                }
                ForEach(rows, id: \.kind) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(row.label)
                                .font(.system(size: 13, weight: .medium))
                            Spacer(minLength: 8)
                            Text("\(Int((row.bucket.accuracy * 100).rounded()))% · \(row.bucket.correct)/\(row.bucket.total)")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.secondary.opacity(0.15)).frame(height: 6)
                                Capsule().fill(Color.brandAccent)
                                    .frame(width: geo.size.width * row.bucket.accuracy, height: 6)
                            }
                        }
                        .frame(height: 6)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }
}
