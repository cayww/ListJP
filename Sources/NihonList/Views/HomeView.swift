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

private struct HomeHeaderHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 85
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// 入口式首页：今日计划主卡 + 打卡日历 + 学习本 / 工具箱两组入口。
/// iPhone 单列；iPad 竖屏主卡通栏、学习本与工具并排；iPad 横屏三栏：左侧主卡与本月打卡、中栏学习本、右栏工具箱。
struct HomeView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: RootTabRouter
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var sheetItem: HomeSheet?
    @State private var headerHeight: CGFloat = 85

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

    private enum WeekDayStatus: Equatable {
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

    private struct MonthDay: Identifiable {
        let id: String
        let day: Int?
        let isToday: Bool
        let isFuture: Bool
        let status: WeekDayStatus
    }

    /// iPad 横屏三栏看板的高度，让左栏主卡 + 月历、中栏学习本、右栏工具箱上下对齐并填满一屏。
    private static let wideDashboardHeight: CGFloat = 622
    private static let wideHeroHeight: CGFloat = 278
    private static let wideMonthHeight: CGFloat = 328

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月"
        return f
    }()

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let isPadLayout = horizontalSizeClass == .regular && width >= 700
            let isPadWide = isPadLayout && width >= 900
            let contentMaxWidth: CGFloat = isPadWide ? 1120 : (isPadLayout ? 780 : .infinity)
            let wideTopPadding: CGFloat = -8
            let wideBottomPadding: CGFloat = 12
            let wideDashboardHeight = max(
                Self.wideDashboardHeight,
                proxy.size.height - headerHeight - 18 - wideTopPadding - wideBottomPadding
            )
            let wideMonthHeight = max(
                Self.wideMonthHeight,
                wideDashboardHeight - 16 - Self.wideHeroHeight
            )

            ScrollView {
                VStack(alignment: .leading, spacing: isPadWide ? 18 : (isPadLayout ? 16 : 12)) {
                    header
                        .background(
                            GeometryReader { geo in
                                Color.clear.preference(key: HomeHeaderHeightKey.self, value: geo.size.height)
                            }
                        )
                    if isPadWide {
                        // iPad 横屏：左栏主卡与本月打卡，中栏学习本、右栏工具箱放大为纵向入口列表，三栏等高。
                        HStack(alignment: .top, spacing: 16) {
                            VStack(spacing: 16) {
                                heroCard(isWide: true)
                                monthCard(fixedHeight: true, height: wideMonthHeight)
                            }
                            .frame(maxWidth: .infinity, alignment: .top)

                            booksCard(isWide: true, boardHeight: wideDashboardHeight)
                                .frame(maxWidth: .infinity, alignment: .top)

                            toolsCard(isWide: true, boardHeight: wideDashboardHeight)
                                .frame(maxWidth: .infinity, alignment: .top)
                        }
                    } else if isPadLayout {
                        // iPad 竖屏：主卡通栏，学习本与工具并排，本月打卡在底部通栏。
                        heroCard()
                        HStack(alignment: .top, spacing: 16) {
                            booksCard()
                                .frame(maxWidth: .infinity, alignment: .top)
                            toolsCard()
                                .frame(maxWidth: .infinity, alignment: .top)
                        }
                        monthCard()
                    } else {
                        heroCard()
                        weekCard
                        booksCard()
                        toolsCard()
                    }
                }
                .frame(maxWidth: contentMaxWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, isPadLayout ? (isPadWide ? 28 : 24) : 16)
                .padding(.top, isPadWide ? wideTopPadding : 8)
                .padding(.bottom, isPadWide ? wideBottomPadding : 24)
            }
            .onPreferenceChange(HomeHeaderHeightKey.self) { headerHeight = $0 }
            .background(AppBackground())
        }
        .background(AppBackground())
        .sheet(item: $sheetItem) { item in
            sheetContent(for: item)
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Text(dayTitle)
                    .font(.system(size: 34, weight: .bold))
                    .foregroundColor(.primary)
                Spacer(minLength: 8)
                Text(jlptCountdownText)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                settingsButton
            }
            if planLinkText != nil || grammarPlanLinkText != nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        planChips
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        planChips
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var planChips: some View {
        if let link = planLinkText {
            planChip(text: link, subject: .words)
        }
        if let link = grammarPlanLinkText {
            planChip(text: link, subject: .grammar)
        }
    }

    private var dayTitle: String { "当前计划" }

    /// 距离下一次 JLPT（每年 7 月、12 月第一个周日）还有多少天。
    private var jlptCountdownText: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let today = calendar.startOfDay(for: Date())
        let currentYear = calendar.component(.year, from: today)
        let examDates: [Date] = [currentYear, currentYear + 1].flatMap { year in
            [7, 12].compactMap { month -> Date? in
                guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return nil }
                let weekday = calendar.component(.weekday, from: first)
                let offset = (1 - weekday + 7) % 7
                return calendar.date(byAdding: .day, value: offset, to: first)
            }
        }
        guard let next = examDates.filter({ $0 >= today }).min() else { return "JLPT 倒计时" }
        let days = calendar.dateComponents([.day], from: today, to: next).day ?? 0
        if days == 0 { return "今日 JLPT 考试" }
        return "距 JLPT \(days) 天"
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

    private func planChip(text: String, subject: PlanSubject) -> some View {
        Button {
            sheetItem = .planCenter(subject)
        } label: {
            HStack(spacing: 5) {
                Text(text)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.brandAccent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.brandAccent)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.card)
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(Color.brandAccent.opacity(0.16), lineWidth: 1)
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(PressableButtonStyle(pressedScale: 0.97))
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

    private func heroCard(isWide: Bool = false) -> some View {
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
                    HStack(spacing: 6) {
                        if plan.todayCheckedIn && !plan.allDone {
                            Text("今日已打卡")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.doneGreen)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule(style: .continuous).fill(Color.doneGreen.opacity(0.12)))
                        }
                        Text("已完成 \(plan.completedTasks) / \(plan.totalTasks) 组")
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                }
            }
            if plan.hasTasks {
                GrowingProgressBar(
                    fraction: fraction,
                    tint: plan.allDone ? .doneGreen : .brandAccent,
                    height: 6
                )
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
                if let notice = plan.deferredNotice {
                    HStack(spacing: 6) {
                        Image(systemName: "calendar.badge.clock")
                        Text(notice)
                    }
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                }
                if isWide {
                    Spacer(minLength: 0)
                }
                callToAction(plan)
            } else if let notice = plan.deferredNotice {
                GrowingProgressBar(
                    fraction: plan.todayCheckedIn ? 1 : 0,
                    tint: plan.todayCheckedIn ? .doneGreen : .brandAccent,
                    height: 6
                )
                VStack(spacing: 8) {
                    if plan.todayCheckedIn {
                        CompletionStamp()
                        Text("今日计划已完成")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.doneGreen)
                    } else {
                        Image(systemName: "calendar.badge.clock")
                            .font(.system(size: 24))
                            .foregroundColor(.brandAccent)
                        Text("今天暂无学习任务")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    Text(notice)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                if isWide {
                    Spacer(minLength: 0)
                }
            } else {
                Text("今天没有需要新学或复习的内容")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: isWide ? Self.wideHeroHeight : nil, alignment: .topLeading)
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
            .buttonStyle(PressableButtonStyle())
            // iPad 上主卡通栏时，主按钮保持舒适的点击宽度，并在卡片内居中。
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func nextModule(_ plan: TodayPlanSummary) -> (tab: RootTab, name: String)? {
        if let word = plan.word, !word.isDone { return (.words, "单词") }
        if let grammar = plan.grammar, !grammar.isDone { return (.grammar, "语法") }
        return nil
    }

    // MARK: - 本月打卡（iPad 横屏与竖屏）

    private var monthColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 0, maximum: .infinity), spacing: 0), count: 7)
    }

    private func monthCard(fixedHeight: Bool = false, height: CGFloat = Self.wideMonthHeight) -> some View {
        let month = monthCalendar()
        let doneCount = month.cells.filter { $0.status == .done }.count
        let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("本月打卡")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                Text(month.title)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                Spacer(minLength: 8)
                Text("已打卡 \(doneCount) 天")
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }
            VStack(spacing: 6) {
                HStack(spacing: 0) {
                    ForEach(weekdays, id: \.self) { symbol in
                        Text(symbol)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                LazyVGrid(columns: monthColumns, spacing: 2) {
                    ForEach(month.cells) { cell in
                        monthDayCell(cell)
                    }
                }
            }
            // 横屏固定高度时，把月历在剩余空间内垂直居中：上方多一点留白，下方不再空一大截。
            .frame(maxHeight: fixedHeight ? .infinity : nil, alignment: .center)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: fixedHeight ? height : nil, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.card))
    }

    @ViewBuilder
    private func monthDayCell(_ cell: MonthDay) -> some View {
        if let day = cell.day {
            VStack(spacing: 0) {
                Text("\(day)")
                    .font(.system(size: 13, weight: cell.isToday ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundColor(cell.isToday ? .brandAccent : (cell.isFuture ? Color.secondary.opacity(0.45) : .primary))
                    .frame(width: 25, height: 25)
                    .background(
                        Circle()
                            .stroke(Color.brandAccent, lineWidth: 1.5)
                            .opacity(cell.isToday ? 1 : 0)
                    )
                monthMark(for: cell.status)
                    .frame(height: 14)
                    .opacity(cell.isFuture ? 0 : 1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 39)
        } else {
            Color.clear
                .frame(height: 39)
        }
    }

    @ViewBuilder
    private func monthMark(for status: WeekDayStatus) -> some View {
        switch status {
        case .done:
            Text("済")
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(.brandAccent)
                .frame(width: 16, height: 16)
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(Color.brandAccent, lineWidth: 1)
                )
                .accessibilityLabel("已打卡")
        case .partial:
            Circle()
                .stroke(Color.secondary.opacity(0.55), lineWidth: 1.3)
                .frame(width: 8, height: 8)
                .accessibilityLabel("学过未打卡")
        case .none:
            Color.clear
        }
    }

    private func monthCalendar() -> (title: String, cells: [MonthDay]) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let comps = cal.dateComponents([.year, .month], from: today)
        let first = cal.date(from: comps) ?? today
        let range = cal.range(of: .day, in: .month, for: first) ?? 1..<1
        let weekdayIndex = cal.component(.weekday, from: first) // 1 = 周日
        let leading = (weekdayIndex + 5) % 7 // 周一开头
        var cells: [MonthDay] = []
        for offset in 0..<leading {
            cells.append(MonthDay(id: "lead-\(offset)", day: nil, isToday: false, isFuture: false, status: .none))
        }
        for day in range {
            guard let date = cal.date(byAdding: .day, value: day - 1, to: first) else { continue }
            let key = AppStore.dayKey(date)
            let rec = store.record(key: key)
            let done = store.isPlanCheckedIn(record: rec)
            let future = date > today
            let status: WeekDayStatus = future ? .none : (done ? .done : (rec != nil ? .partial : .none))
            cells.append(MonthDay(
                id: key,
                day: day,
                isToday: cal.isDate(date, inSameDayAs: today),
                isFuture: future,
                status: status
            ))
        }
        while cells.count % 7 != 0 {
            cells.append(MonthDay(id: "tail-\(cells.count)", day: nil, isToday: false, isFuture: false, status: .none))
        }
        return (Self.monthFormatter.string(from: first), cells)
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
                    VStack(spacing: 5) {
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
                        if day.status != .none {
                            weekMark(for: day.status)
                                .frame(height: 18)
                        }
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
            let done = store.isPlanCheckedIn(record: rec)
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

    // MARK: - 学习本 / 工具箱入口

    private var compactColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 0, maximum: .infinity), spacing: 4), count: 5)
    }

    @ViewBuilder
    private func booksCard(isWide: Bool = false, boardHeight: CGFloat = Self.wideDashboardHeight) -> some View {
        if isWide {
            wideSectionCard("学习本", height: boardHeight) {
                VStack(spacing: 0) {
                    wideEntry(icon: "character.book.closed", title: "生词本", count: store.starredWords().count, unit: "个生词") {
                        sheetItem = .wordbook
                    }
                    wideDivider
                    wideEntry(icon: "text.book.closed", title: "语法本", count: store.starredGrammarCount(), unit: "条语法") {
                        sheetItem = .grammarBook
                    }
                    wideDivider
                    wideEntry(icon: "bookmark", title: "错题本", count: store.wrongBookEntries(kind: .wrong).count, unit: "道错题") {
                        sheetItem = .wrongBook
                    }
                    wideDivider
                    wideEntry(icon: "heart", title: "收藏本", count: store.favoriteCount(), unit: "道收藏") {
                        sheetItem = .favoriteBook
                    }
                    wideDivider
                    wideEntry(icon: "note.text", title: "笔记本", count: store.allNotes().count, unit: "篇笔记") {
                        sheetItem = .notes
                    }
                }
            }
        } else {
            sectionCard("学习本") {
                LazyVGrid(columns: compactColumns, spacing: 6) {
                    compactEntry(icon: "character.book.closed", title: "生词本", count: store.starredWords().count, unit: "个生词") {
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
    }

    @ViewBuilder
    private func toolsCard(isWide: Bool = false, boardHeight: CGFloat = Self.wideDashboardHeight) -> some View {
        if isWide {
            wideSectionCard("工具箱", height: boardHeight) {
                VStack(spacing: 0) {
                    wideEntry(icon: "magnifyingglass", title: "全部搜索", count: nil, unit: nil) {
                        sheetItem = .search
                    }
                    wideDivider
                    wideEntry(icon: "chart.bar", title: "学习统计", count: nil, unit: nil) {
                        sheetItem = .stats
                    }
                    wideDivider
                    wideEntry(icon: "checkmark.seal", title: "真题成绩", count: nil, unit: nil) {
                        sheetItem = .examRecords
                    }
                    wideDivider
                    wideEntry(icon: "a.square", title: "五十音表", count: nil, unit: nil) {
                        sheetItem = .kana
                    }
                    wideDivider
                    wideEntry(icon: "list.bullet.indent", title: "句法解析", count: nil, unit: nil) {
                        sheetItem = .sentence
                    }
                }
            }
        } else {
            sectionCard("工具箱") {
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

    private func wideSectionCard<Content: View>(
        _ title: String,
        height: CGFloat,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.secondary)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 6)
            content()
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.card))
        .frame(height: height, alignment: .top)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.secondary)
            .padding(.leading, 6)
    }

    private var wideDivider: some View {
        Divider().padding(.leading, 58)
    }

    private func wideEntry(
        icon: String,
        title: String,
        count: Int?,
        unit: String?,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .medium))
                    .foregroundColor(.brandAccent)
                    .frame(width: 46, height: 46)
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(Color.brandAccent.opacity(0.10))
                    )
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    if let count {
                        Text(unit.map { "\(count) \($0)" } ?? "\(count)")
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color.secondary.opacity(0.4))
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel(count.map { "\(title)，\($0) \(unit ?? "")" } ?? title)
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
        .buttonStyle(PressableButtonStyle())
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
