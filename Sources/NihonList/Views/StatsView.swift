import SwiftUI

/// 学习统计：汇总 / 单词 / 语法 / 真题四个视角，连续打卡、测试正确率与日历。
struct StatsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    enum Scope: String, CaseIterable, Identifiable {
        case all
        case words
        case grammar
        case exam

        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: return "汇总"
            case .words: return "单词"
            case .grammar: return "语法"
            case .exam: return "真题"
            }
        }
    }

    @State private var scope: Scope = .all
    @State private var monthAnchor: Date = StatsView.startOfMonth(Date())
    @State private var monthDirection: Int = 1
    @State private var selectedKey: String = AppStore.dayKey()
    /// 从单词 / 语法 / 真题 tab 进入时锁定统计范围，只显示对应内容；首页入口传 nil 可看汇总和切换视角。
    private let lockedScope: Scope?

    init(initialScope: Scope? = nil) {
        self.lockedScope = initialScope
        _scope = State(initialValue: initialScope ?? .all)
    }

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.locale = Locale(identifier: "zh_CN")
        return c
    }

    private var log: [String: StudyDayRecord] { store.state.studyLog }

    private var exams: [ExamRecord] { store.examRecords() }
    private var examCount: Int { exams.count }
    private var examTotalCorrect: Int { exams.reduce(0) { $0 + $1.correct } }
    private var examTotalAnswered: Int { exams.reduce(0) { $0 + $1.answered } }
    private var examTotalQuestions: Int { exams.reduce(0) { $0 + $1.total } }
    private var examBestScore: Int { exams.map(\.score).max() ?? 0 }
    private var examAverageScore: Int {
        guard !exams.isEmpty else { return 0 }
        return Int((Double(exams.reduce(0) { $0 + $1.score }) / Double(exams.count)).rounded())
    }
    private var examTotalSeconds: Int { exams.reduce(0) { $0 + $1.elapsedSeconds } }
    private var examDayKeys: Set<String> { Set(exams.map { AppStore.dayKey($0.finishedAt) }) }

    private func examRecords(on key: String) -> [ExamRecord] {
        exams.filter { AppStore.dayKey($0.finishedAt) == key }
    }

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

    private func wordQuizCount(_ rec: StudyDayRecord) -> (total: Int, correct: Int) {
        (rec.wordQuizTotal ?? 0, rec.wordQuizCorrect ?? 0)
    }

    /// 单词视角当天是否打卡成功：需要当天全部词单任务（新学 + 当天所有复习）都完成。
    private func wordCheckedIn(_ rec: StudyDayRecord) -> Bool {
        rec.wordCheckedIn ?? false
    }

    /// 语法视角当天是否打卡成功：需要当天全部语法任务（新学 + 当天所有复习）都完成。
    private func grammarCheckedIn(_ rec: StudyDayRecord) -> Bool {
        rec.grammarCheckedIn ?? false
    }

    private func isActive(_ rec: StudyDayRecord) -> Bool {
        switch scope {
        case .all: return store.isPlanCheckedIn(record: rec)
        case .words: return wordCheckedIn(rec)
        case .grammar: return grammarCheckedIn(rec)
        case .exam: return false
        }
    }

    /// 当前视角下当天是否有任意学习 / 测试记录（用于决定是否展示当日明细）。
    private func hasActivity(_ rec: StudyDayRecord) -> Bool {
        switch scope {
        case .all: return rec.hasActivity
        case .words: return rec.learned > 0 || rec.reviewed > 0 || wordQuizCount(rec).total > 0
        case .grammar:
            return (rec.grammarLearned ?? 0) > 0 || (rec.grammarReviewed ?? 0) > 0 || (rec.grammarQuizTotal ?? 0) > 0
        case .exam: return false
        }
    }

    private var incompleteCheckInText: String {
        switch scope {
        case .all: return "未完成当日全部任务"
        case .words: return "未完成当日全部词单"
        case .grammar: return "未完成当日全部语法单"
        case .exam: return "未完成"
        }
    }

    private var checkedDays: Int {
        if scope == .exam { return examDayKeys.count }
        return log.values.filter { isActive($0) }.count
    }

    private var streak: Int {
        if scope == .exam { return examStreak }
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

    private var examStreak: Int {
        var count = 0
        var cursor = calendar.startOfDay(for: Date())
        if !examDayKeys.contains(AppStore.dayKey(cursor)) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = yesterday
        }
        while examDayKeys.contains(AppStore.dayKey(cursor)) {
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
                    if lockedScope == nil {
                        Picker("", selection: $scope) {
                            ForEach(Scope.allCases) { item in
                                Text(item.title).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    if scope == .exam {
                        examTodayCard
                    } else {
                        todayPlanCard
                    }
                    summaryGrid
                    if scope == .all {
                        studyReportCard
                    }
                    if scope == .exam {
                        examCategoryCard
                        recentExamCard
                    } else {
                        quizAnalysisCard
                    }
                    calendarCard
                    dayDetail
                }
                .padding(16)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(AppBackground())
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

    private var todayPlanCard: some View {
        let summary = store.todayPlanSummary()
        let word = scope == .grammar ? nil : summary.word
        let grammar = scope == .words ? nil : summary.grammar
        let modules = [word, grammar].compactMap { $0 }
        let hasTasks = !modules.isEmpty
        let allDone = hasTasks && modules.allSatisfy { $0.isDone }
        let title: String = {
            switch scope {
            case .words: return "今日单词计划"
            case .grammar: return "今日语法计划"
            default: return "今日学习计划"
            }
        }()
        let emptyText: String = {
            switch scope {
            case .words: return "今天没有需要新学或复习的单词"
            case .grammar: return "今天没有需要新学或复习的语法"
            default: return "今天没有需要新学或复习的内容"
            }
        }()
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer(minLength: 0)
                if hasTasks {
                    Text(allDone ? "已完成" : "未完成")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(allDone ? .doneGreen : .secondary)
                } else if summary.todayCheckedIn {
                    Text("今日已打卡")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.doneGreen)
                }
            }
            if let word {
                TodayPlanModuleRow(title: "单词", module: word)
            }
            if let grammar {
                TodayPlanModuleRow(title: "语法", module: grammar)
            }
            if hasTasks, let notice = summary.deferredNotice {
                Text(notice)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            }
            if !hasTasks {
                Text(summary.deferredNotice ?? emptyText)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            }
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
                ("真题考试", "\(examCount)", "次"),
                ("真题均分", examCount > 0 ? "\(examAverageScore)" : "—", examCount > 0 ? "分" : ""),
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
        case .exam:
            let acc = accuracy(examTotalCorrect, examTotalAnswered)
            return [
                ("连续考试", streakText, "天"),
                ("考试天数", daysText, "天"),
                ("考试次数", "\(examCount)", "次"),
                ("平均得分", examCount > 0 ? "\(examAverageScore)" : "—", examCount > 0 ? "分" : ""),
                ("最高得分", examCount > 0 ? "\(examBestScore)" : "—", examCount > 0 ? "分" : ""),
                ("正确率", acc.value, acc.unit),
                ("累计答对", "\(examTotalCorrect)", "题"),
                ("累计用时", Self.durationText(examTotalSeconds), ""),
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

    // MARK: 真题卡片

    private static let examDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日"
        return f
    }()

    private var examTodayCard: some View {
        let today = examRecords(on: AppStore.dayKey())
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("今日真题")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer(minLength: 0)
                Text(today.isEmpty ? "未考试" : "已完成 \(today.count) 次")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(today.isEmpty ? .secondary : .doneGreen)
            }
            if today.isEmpty {
                Text("今天还没有做真题")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            } else {
                ForEach(Array(today.prefix(3).enumerated()), id: \.element.id) { index, rec in
                    if index > 0 { Divider() }
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(rec.examTag ?? "JLPT") · \(rec.examTitle)")
                                .font(.system(size: 15, weight: .medium))
                                .lineLimit(1)
                            Text("\(rec.correct) / \(rec.total) 题 · \(Self.durationText(rec.elapsedSeconds))")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        Spacer(minLength: 8)
                        Text("\(rec.score) 分")
                            .font(.system(size: 16, weight: .semibold))
                            .monospacedDigit()
                            .foregroundColor(.brandAccent)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }

    private var examCategoryTotals: [(category: ExamCategory, correct: Int, answered: Int, total: Int)] {
        var merged: [String: ExamCategoryStat] = [:]
        for r in exams {
            for (key, stat) in r.categoryStats {
                var acc = merged[key] ?? ExamCategoryStat(correct: 0, answered: 0, total: 0)
                acc.correct += stat.correct
                acc.answered += stat.answered
                acc.total += stat.total
                merged[key] = acc
            }
        }
        return ExamCategory.allCases.compactMap { cat in
            guard let s = merged[cat.rawValue], s.total > 0 else { return nil }
            return (cat, s.correct, s.answered, s.total)
        }
    }

    private var examCategoryCard: some View {
        let rows = examCategoryTotals
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("板块正确率")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer(minLength: 0)
                Text("全部真题")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            if rows.isEmpty {
                Text("暂无板块统计")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            } else {
                ForEach(rows, id: \.category) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: row.category.icon)
                                .font(.system(size: 12))
                                .foregroundColor(.brandAccent)
                            Text(row.category.title)
                                .font(.system(size: 13, weight: .medium))
                            Spacer(minLength: 8)
                            Text(row.answered > 0
                                 ? "\(Self.percentText(Double(row.correct) / Double(row.answered))) · \(row.correct)/\(row.answered)"
                                 : "—")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        GrowingProgressBar(
                            fraction: row.answered > 0 ? Double(row.correct) / Double(row.answered) : 0,
                            height: 6
                        )
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }

    private var recentExamCard: some View {
        let recent = Array(exams.prefix(5))
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("最近考试")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer(minLength: 0)
                Text("共 \(exams.count) 次")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            if recent.isEmpty {
                Text("暂无考试记录")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            } else {
                ForEach(Array(recent.enumerated()), id: \.element.id) { index, rec in
                    if index > 0 { Divider() }
                    HStack(spacing: 12) {
                        Text(rec.examTag ?? "JLPT")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.brandAccent)
                            .frame(width: 40, height: 40)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(Color.brandAccent.opacity(0.5), lineWidth: 1)
                            )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rec.examTitle)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                            Text("\(Self.examDateFormatter.string(from: rec.finishedAt)) · \(rec.correct) / \(rec.total) 题")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        Spacer(minLength: 8)
                        Text("\(rec.score) 分")
                            .font(.system(size: 16, weight: .semibold))
                            .monospacedDigit()
                            .foregroundColor(.brandAccent)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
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

            ZStack(alignment: .top) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                    ForEach(0..<leadingBlanks, id: \.self) { _ in
                        Color.clear.frame(height: 38)
                    }
                    ForEach(monthDays, id: \.self) { day in
                        dayCell(day)
                    }
                }
                .id(monthTitle)
                .transition(
                    AnyTransition.appMotionSlide(
                        edge: monthDirection >= 0 ? .trailing : .leading,
                        distance: 12,
                        reduceMotion: reduceMotion,
                        enabled: motionAllowed
                    )
                )
            }
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func dayCell(_ day: Int) -> some View {
        let date = dateFor(day)
        let key = AppStore.dayKey(date)
        let active: Bool = {
            if scope == .exam { return !examRecords(on: key).isEmpty }
            return store.record(key: key).map { isActive($0) } == true
        }()
        let selected = key == selectedKey
        let isToday = calendar.isDateInToday(date)

        return Button {
            selectedKey = key
        } label: {
            VStack(spacing: 1) {
                Text("\(day)")
                    .font(.system(size: 15, weight: active || selected ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundColor(selected ? .white : (isToday ? .brandAccent : .primary))
                    .frame(maxWidth: .infinity)
                    .frame(height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(selected ? Color.accentFill : Color.clear)
                    )
                if active {
                    Text("记")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.brandAccent)
                        .frame(width: 14, height: 14)
                        .overlay(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .stroke(Color.brandAccent, lineWidth: 1)
                        )
                        .accessibilityLabel(scope == .exam ? "有真题记录" : "已打卡")
                } else {
                    Color.clear
                        .frame(width: 14, height: 14)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isToday && !selected ? Color.brandAccent : Color.clear, lineWidth: 1.2)
            )
            .contentShape(Rectangle())
            .animation(motionAllowed ? MotionSpec.quick : nil, value: selected)
        }
        .buttonStyle(.plain)
    }

    private var dayDetail: some View {
        let rec = store.record(key: selectedKey)
        let dayExams = examRecords(on: selectedKey)
        let showStudy = scope != .exam && (rec.map { hasActivity($0) } ?? false)
        let showExams = (scope == .exam || scope == .all) && !dayExams.isEmpty
        let emptyText: String = {
            switch scope {
            case .all: return "无学习记录"
            case .words: return "无单词学习记录"
            case .grammar: return "无语法学习记录"
            case .exam: return "无真题记录"
            }
        }()
        return VStack(alignment: .leading, spacing: 8) {
            Text(selectedDateTitle)
                .font(.system(size: 16, weight: .semibold))
            if !showStudy && !showExams {
                Text(emptyText)
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            } else {
                if showStudy, let rec {
                    detailLine("打卡", isActive(rec) ? "已打卡" : incompleteCheckInText)
                    if scope != .grammar {
                        if rec.learned > 0 {
                            detailLine("单词学习", "\(rec.learned) 词")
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
                }
                if showExams {
                    detailLine("真题", "\(dayExams.count) 次")
                    ForEach(dayExams) { exam in
                        detailLine("\(exam.examTag ?? "JLPT") · \(exam.examTitle)", "\(exam.score) 分")
                    }
                }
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
        guard let newDate = calendar.date(byAdding: .month, value: delta, to: monthAnchor) else { return }
        monthDirection = delta
        withAnimation(motionAllowed ? MotionSpec.state : nil) {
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
                Picker("", selection: Binding(
                    get: { reportRange },
                    set: { newValue in
                        withAnimation(motionAllowed ? MotionSpec.state : nil) {
                            reportRange = newValue
                        }
                    }
                )) {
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
                    .transition(.opacity)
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
        String(Calendar.current.component(.day, from: date))
    }

    // MARK: 测试结果分析（按级别强弱项）

    private var quizAnalysisCard: some View {
        let allBuckets = store.quizBuckets()
        let kinds: [String] = scope == .all ? ["word", "grammar"] : (scope == .words ? ["word"] : ["grammar"])
        let levelOrder = ["N5", "N4", "N3", "N2", "N1", "未分级"]
        let rows: [(label: String, kind: String, bucket: QuizBucket)] = levelOrder.compactMap { lv in
            var correct = 0
            var total = 0
            for kind in kinds {
                if let b = allBuckets["\(kind):\(lv)"] {
                    correct += b.correct
                    total += b.total
                }
            }
            guard total > 0 else { return nil }
            let label = lv == "未分级" ? "其他词汇" : "JLPT \(lv)"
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
                Text("暂无测试统计")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            } else {
                if let w = weakest, let s = strongest, w.label != s.label {
                    Text("较强：\(s.label) \(Self.percentText(s.bucket.accuracy))　较弱：\(w.label) \(Self.percentText(w.bucket.accuracy))")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                ForEach(rows, id: \.kind) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(row.label)
                                .font(.system(size: 13, weight: .medium))
                            Spacer(minLength: 8)
                            Text("\(Self.percentText(row.bucket.accuracy)) · \(row.bucket.correct)/\(row.bucket.total)")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        GrowingProgressBar(fraction: row.bucket.accuracy, height: 6)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }

    private static func percentText(_ accuracy: Double) -> String {
        "\(Int((accuracy * 100).rounded()))%"
    }
}
