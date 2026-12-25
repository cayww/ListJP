import SwiftUI
import Combine

/// 根 Tab：首页 / 单词 / 语法 / 真题。iPhone 与 iPad 都使用系统 Tab 栏，各页在 iPad 自行分栏。
enum RootTab: String, Hashable, CaseIterable, Identifiable {
    case home
    case words
    case grammar
    case exam

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "首页"
        case .words: return "单词"
        case .grammar: return "语法"
        case .exam: return "真题"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .words: return "book"
        case .grammar: return "list.bullet"
        case .exam: return "doc.text"
        }
    }
}

/// 当前选中的 Tab：首页的入口与主按钮通过它跳到单词 / 语法，真题计时保护也读它。
@MainActor
final class RootTabRouter: ObservableObject {
    @Published var selection: RootTab = .home
}

/// 入口式首页：今日计划主卡 + 本周打卡 + 学习本 / 工具两组入口。
/// iPhone 单列；iPad 竖屏主卡通栏、学习本与工具并排；iPad 横屏三栏：左侧主卡与打卡、右侧学习本与工具。
struct HomeView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: RootTabRouter
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var sheetItem: HomeSheet?

    private enum HomeSheet: Identifiable {
        case settings
        case planCenter(PlanSubject)
        case wordbook
        case grammarBook
        case wrongBook
        case favoriteBook
        case notes
        case search
        case stats
        case examRecords
        case kana
        case sentence

        var id: String {
            switch self {
            case .planCenter(let subject): return "planCenter-\(subject.rawValue)"
            case .settings: return "settings"
            case .wordbook: return "wordbook"
            case .grammarBook: return "grammarBook"
            case .wrongBook: return "wrongBook"
            case .favoriteBook: return "favoriteBook"
            case .notes: return "notes"
            case .search: return "search"
            case .stats: return "stats"
            case .examRecords: return "examRecords"
            case .kana: return "kana"
            case .sentence: return "sentence"
            }
        }
    }

    private enum WeekDayStatus {
        case done
        case partial
        case none
    }

    private struct WeekDay: Identifiable {
        let id: String
        let weekday: String
        let day: Int
        let isToday: Bool
        let status: WeekDayStatus
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEE"
        return f
    }()

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let isPadLayout = horizontalSizeClass == .regular && width >= 700
            let isPadWide = isPadLayout && width >= 900
            let contentMaxWidth: CGFloat = isPadWide ? 1120 : (isPadLayout ? 780 : .infinity)

            ScrollView {
                VStack(alignment: .leading, spacing: isPadWide ? 18 : (isPadLayout ? 16 : 12)) {
                    header
                    if isPadWide {
                        // iPad 横屏：左栏主卡与打卡，中栏学习本，右栏工具；顶部标题与设置通栏。
                        HStack(alignment: .top, spacing: 16) {
                            VStack(spacing: 16) {
                                heroCard
                                weekCard
                            }
                            .frame(maxWidth: .infinity, alignment: .top)

                            booksCard
                                .frame(maxWidth: .infinity, alignment: .top)

                            toolsCard
                                .frame(maxWidth: .infinity, alignment: .top)
                        }
                    } else if isPadLayout {
                        // iPad 竖屏：主卡通栏，学习本与工具并排，本周打卡在底部通栏。
                        heroCard
                        HStack(alignment: .top, spacing: 16) {
                            booksCard
                                .frame(maxWidth: .infinity, alignment: .top)
                            toolsCard
                                .frame(maxWidth: .infinity, alignment: .top)
                        }
                        weekCard
                    } else {
                        heroCard
                        weekCard
                        booksCard
                        toolsCard
                    }
                }
                .frame(maxWidth: contentMaxWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, isPadLayout ? (isPadWide ? 28 : 24) : 16)
                .padding(.top, isPadLayout ? 20 : 8)
                .padding(.bottom, 24)
            }
            .background(AppBackground())
        }
        .background(AppBackground())
        .sheet(item: $sheetItem) { item in
            sheetContent(for: item)
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text(dayTitle)
                    .font(.system(size: 34, weight: .bold))
                    .foregroundColor(.primary)
                Spacer(minLength: 8)
                settingsButton
            }
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    if let link = planLinkText {
                        planLinkButton(text: link, subject: .words)
                    }
                    if let link = grammarPlanLinkText {
                        planLinkButton(text: link, subject: .grammar)
                    }
                }
                Spacer(minLength: 8)
                Text(Self.dateFormatter.string(from: Date()))
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .padding(.top, 1)
            }
        }
    }

    private var dayTitle: String {
        if store.plan != nil { return "第 \(store.viewDay) 天" }
        if store.grammarPlan != nil { return "第 \(store.grammarViewDay) 天" }
        return "学习"
    }

    private var planLinkText: String? {
        guard let p = store.plan else { return nil }
        return "\(store.vocabLibrary.title) \(store.activeTitle) · \(p.lists.count) 组"
    }

    private var grammarPlanLinkText: String? {
        guard let p = store.grammarPlan else { return nil }
        let title = store.grammarPlanTitle(for: p.config)
        let shortTitle = title.hasPrefix("语法 ") ? String(title.dropFirst(3)) : title
        return "\(store.grammarLibrary.title) \(shortTitle) · \(p.lists.count) 组"
    }

    private func planLinkButton(text: String, subject: PlanSubject) -> some View {
        Button {
            sheetItem = .planCenter(subject)
        } label: {
            HStack(spacing: 3) {
                Text(text)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.brandAccent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.brandAccent)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("切换\(subject.title)学习计划")
    }

    private var settingsButton: some View {
        Button {
            sheetItem = .settings
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("设置")
    }

    // MARK: - 今日计划主卡

    private var heroCard: some View {
        let plan = store.todayPlanSummary()
        let fraction: Double = {
            guard plan.totalTasks > 0 else { return 0 }
            return min(max(Double(plan.completedTasks) / Double(plan.totalTasks), 0), 1)
        }()
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("今日计划")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer(minLength: 8)
                if plan.hasTasks {
                    Text("已完成 \(plan.completedTasks) / \(plan.totalTasks) 组")
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                }
            }
            if plan.hasTasks {
                ProgressView(value: fraction)
                    .tint(plan.allDone ? .doneGreen : .brandAccent)
                VStack(spacing: 0) {
                    if let word = plan.word {
                        moduleRow(title: "单词", module: word, tab: .words)
                    }
                    if plan.word != nil && plan.grammar != nil {
                        Divider().padding(.leading, 46)
                    }
                    if let grammar = plan.grammar {
                        moduleRow(title: "语法", module: grammar, tab: .grammar)
                    }
                }
                callToAction(plan)
            } else {
                Text("今天没有需要新学或复习的内容")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.card))
    }

    private func moduleRow(title: String, module: TodayPlanModule, tab: RootTab) -> some View {
        Button {
            router.selection = tab
        } label: {
            HStack(spacing: 12) {
                if module.isDone {
                    CompletionStamp()
                } else {
                    Image(systemName: module.doneTasks > 0 ? "circle.lefthalf.filled" : "circle")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundColor(module.doneTasks > 0 ? .brandAccent : Color.secondary.opacity(0.6))
                        .frame(width: 34, height: 34)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.primary)
                    Text(module.itemsText)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(module.isDone ? "已完成" : (module.doneTasks > 0 ? "进行中" : "待学"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(module.isDone ? .doneGreen : .secondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color.secondary.opacity(0.5))
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func callToAction(_ plan: TodayPlanSummary) -> some View {
        if plan.allDone {
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                CompletionStamp()
                Text("今日计划已完成")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.doneGreen)
                Spacer(minLength: 0)
            }
            .padding(.top, 2)
        } else if let next = nextModule(plan) {
            Button {
                router.selection = next.tab
            } label: {
                Text("开始学\(next.name)")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.accentFill))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // iPad 上主卡通栏时，主按钮不跟着拉满整行，保持舒适的点击宽度。
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func nextModule(_ plan: TodayPlanSummary) -> (tab: RootTab, name: String)? {
        if let word = plan.word, !word.isDone { return (.words, "单词") }
        if let grammar = plan.grammar, !grammar.isDone { return (.grammar, "语法") }
        return nil
    }

    // MARK: - 本周打卡

    private var weekCard: some View {
        let days = weekDays()
        let doneCount = days.filter { $0.status == .done }.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("本周打卡")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer(minLength: 8)
                Text("已打卡 \(doneCount) 天")
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }
            HStack(spacing: 0) {
                ForEach(days) { day in
                    VStack(spacing: 6) {
                        Text(day.weekday)
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                        Text("\(day.day)")
                            .font(.system(size: 15, weight: day.isToday ? .bold : .medium))
                            .monospacedDigit()
                            .foregroundColor(day.isToday ? .brandAccent : .primary)
                            .frame(width: 30, height: 30)
                            .background(
                                Circle()
                                    .stroke(Color.brandAccent, lineWidth: 1.5)
                                    .opacity(day.isToday ? 1 : 0)
                            )
                        weekMark(for: day.status)
                            .frame(height: 24)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.card))
    }

    @ViewBuilder
    private func weekMark(for status: WeekDayStatus) -> some View {
        switch status {
        case .done:
            Text("済")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.brandAccent)
                .frame(width: 22, height: 22)
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(Color.brandAccent, lineWidth: 1.2)
                )
                .accessibilityLabel("已打卡")
        case .partial:
            Circle()
                .stroke(Color.secondary.opacity(0.55), lineWidth: 1.5)
                .frame(width: 11, height: 11)
                .accessibilityLabel("学过未打卡")
        case .none:
            Color.clear
        }
    }

    private func weekDays() -> [WeekDay] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let weekdayIndex = cal.component(.weekday, from: today) // 1 = 周日
        let daysSinceMonday = (weekdayIndex + 5) % 7
        let monday = cal.date(byAdding: .day, value: -daysSinceMonday, to: today) ?? today
        let symbols = ["一", "二", "三", "四", "五", "六", "日"]
        var out: [WeekDay] = []
        for offset in 0..<7 {
            guard let date = cal.date(byAdding: .day, value: offset, to: monday) else { continue }
            let key = AppStore.dayKey(date)
            let rec = store.record(key: key)
            let done = (rec?.wordCheckedIn == true) || (rec?.grammarCheckedIn == true)
            let status: WeekDayStatus
            if done {
                status = .done
            } else if rec != nil {
                status = .partial
            } else {
                status = .none
            }
            out.append(WeekDay(
                id: key,
                weekday: symbols[offset],
                day: cal.component(.day, from: date),
                isToday: cal.isDate(date, inSameDayAs: today),
                status: status
            ))
        }
        return out
    }

    // MARK: - 学习本 / 工具入口

    private var compactColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 0, maximum: .infinity), spacing: 4), count: 5)
    }

    private var booksCard: some View {
        sectionCard("学习本") {
            LazyVGrid(columns: compactColumns, spacing: 6) {
                compactEntry(icon: "star", title: "生词本", count: store.starredWords().count, unit: "个生词") {
                    sheetItem = .wordbook
                }
                compactEntry(icon: "text.book.closed", title: "语法本", count: store.starredGrammarCount(), unit: "条语法") {
                    sheetItem = .grammarBook
                }
                compactEntry(icon: "bookmark", title: "错题本", count: store.wrongBookEntries(kind: .wrong).count, unit: "道错题") {
                    sheetItem = .wrongBook
                }
                compactEntry(icon: "heart", title: "收藏本", count: store.favoriteCount(), unit: "道收藏") {
                    sheetItem = .favoriteBook
                }
                compactEntry(icon: "note.text", title: "笔记本", count: store.allNotes().count, unit: "篇笔记") {
                    sheetItem = .notes
                }
            }
        }
    }

    private var toolsCard: some View {
        sectionCard("工具") {
            LazyVGrid(columns: compactColumns, spacing: 6) {
                compactEntry(icon: "magnifyingglass", title: "全部搜索", count: nil, unit: nil) {
                    sheetItem = .search
                }
                compactEntry(icon: "chart.bar", title: "学习统计", count: nil, unit: nil) {
                    sheetItem = .stats
                }
                compactEntry(icon: "checkmark.seal", title: "真题成绩", count: nil, unit: nil) {
                    sheetItem = .examRecords
                }
                compactEntry(icon: "a.square", title: "五十音表", count: nil, unit: nil) {
                    sheetItem = .kana
                }
                compactEntry(icon: "list.bullet.indent", title: "句法解析", count: nil, unit: nil) {
                    sheetItem = .sentence
                }
            }
        }
    }

    private func sectionCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle(title)
            content()
                .padding(.horizontal, 8)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.card))
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.secondary)
            .padding(.leading, 6)
    }

    private func compactEntry(
        icon: String,
        title: String,
        count: Int?,
        unit: String?,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .regular))
                    .foregroundColor(.primary)
                    .frame(height: 22)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let count {
                    Text(unit.map { "\(count) \($0)" } ?? "\(count)")
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count.map { "\(title)，\($0) \(unit ?? "")" } ?? title)
    }

    // MARK: - Sheets

    @ViewBuilder
    private func sheetContent(for item: HomeSheet) -> some View {
        switch item {
        case .settings:
            SettingsView()
        case .planCenter(let subject):
            PlanCenterView(subject: subject)
        case .wordbook:
            WordbookView()
        case .grammarBook:
            GrammarBookView()
        case .wrongBook:
            WrongBookView(kind: .wrong)
        case .favoriteBook:
            WrongBookView(kind: .favorite)
        case .notes:
            NotesListView()
        case .search:
            StudySearchView()
        case .stats:
            StatsView()
        case .examRecords:
            ExamRecordsView()
        case .kana:
            KanaTableView()
        case .sentence:
            SentenceAnalysisView()
        }
    }
}
