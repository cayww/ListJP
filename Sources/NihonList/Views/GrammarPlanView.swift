import SwiftUI

struct GrammarStudyView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        if store.grammarPlan == nil {
            NewPlanFlowView(subject: .grammar, showsCancel: false)
        } else {
            GrammarPlanStudyView()
        }
    }
}


/// 记语法主界面：按天学习新语法 + 按遗忘曲线复习，含进度、打卡与任务切换。
struct GrammarPlanStudyView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    @State private var libraryTarget: LibraryTarget?
    @State private var showPlan = false
    @State private var showPlanCenter = false
    @State private var showGrammarBook = false
    @State private var showNotes = false
    @State private var showSettings = false
    @State private var showQuiz = false
    @State private var showStats = false
    @State private var showSpelling = false
    @State private var detailPoint: GrammarPoint?
    @State private var filter: GrammarTaskFilter = .all
    /// 单语显示时临时展开的语法：控制侧滑「显示 / 隐藏」与行内隐藏部分的显示。
    @State private var revealed: Set<String> = []

    struct LibraryTarget: Identifiable {
        let id = UUID()
        let startSearch: Bool
        /// 「查看已掌握」入口：只看已掌握的语法（不改变搜索页默认的全部范围）。
        var masteredOnly: Bool = false
    }

    private var plan: GrammarPlanProgress? { store.grammarPlan }
    private var tasks: [GrammarTask] { store.grammarTasksForViewDay }
    private var task: GrammarTask? { store.currentGrammarTask }

    private var allTaskPoints: [GrammarPoint] {
        guard let task else { return [] }
        return store.grammarVisiblePoints(for: task)
    }

    private var baseTaskPoints: [GrammarPoint] {
        allTaskPoints.filter { !store.grammarState($0.id).mastered }
    }

    private var taskPoints: [GrammarPoint] {
        switch filter {
        case .all:
            return baseTaskPoints
        case .starred:
            return baseTaskPoints.filter { store.grammarState($0.id).starred }
        case .hard:
            return baseTaskPoints.filter { store.grammarHardness($0.id) >= 3 }
        case .unmarked:
            return baseTaskPoints.filter { store.grammarHardness($0.id) == 0 }
        }
    }

    private var masteredTaskCount: Int {
        allTaskPoints.count - baseTaskPoints.count
    }

    private var doneCount: Int { tasks.filter { $0.done }.count }

    private var progressFraction: Double {
        guard !tasks.isEmpty else { return 0 }
        return min(max(Double(doneCount) / Double(tasks.count), 0), 1)
    }

    private var progressPercent: Int {
        Int((progressFraction * 100).rounded())
    }

    private var progressTitle: String {
        if tasks.isEmpty { return "今天没有任务" }
        if doneCount == tasks.count { return "今日任务已完成" }
        return "今日共 \(tasks.count) 项，还剩 \(tasks.count - doneCount) 项"
    }

    /// 语法页统一标题：主标题为当前任务，副标题为数量（筛选时带筛选条件）。
    private var pageTitle: String { task?.displayName ?? "今日语法" }

    private var pageSubtitle: String {
        let count = "\(taskPoints.count) 条语法"
        return filter == .all ? count : "\(filter.title) · \(count)"
    }

    private var listSectionTitle: String { "\(pageTitle) · \(pageSubtitle)" }

    private var listSectionHeader: some View {
        Text(listSectionTitle)
            .font(.system(size: 13))
            .foregroundColor(.secondary)
            .textCase(nil)
    }

    private var nextDayNotice: some View {
        return HStack(spacing: 8) {
            Image(systemName: "info.circle")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.brandAccent)
            Text("下一天内容 · 可继续学习")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                HStack(spacing: 0) {
                    iPadSidebar
                        .frame(width: 300)
                    Divider()
                    VStack(spacing: 0) {
                        iPadMainHeader
                        planList(showsSectionHeader: false)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 0) {
                    topBar
                    taskChipsRow
                    if store.isViewingNextGrammarDay {
                        nextDayNotice
                    }
                    planList(showsSectionHeader: true)
                }
            }
        }
        .background(AppBackground())
        .sheet(item: $libraryTarget) { target in
            GrammarLibraryView(startSearch: target.startSearch, masteredOnly: target.masteredOnly)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showPlan) {
            GrammarPlanSheet()
        }
        .sheet(isPresented: $showQuiz) {
            GrammarQuizView()
        }
        .sheet(isPresented: $showSpelling) {
            GrammarSpellingView()
        }
        .sheet(isPresented: $showStats) {
            StatsView(initialScope: .grammar)
        }
        .sheet(isPresented: $showGrammarBook) {
            GrammarBookView()
        }
        .sheet(isPresented: $showNotes) {
            NotesListView(scope: .grammar)
        }
        .sheet(isPresented: $showPlanCenter) {
            PlanCenterView(subject: .grammar)
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                GrammarSettingsView(onClose: { showSettings = false })
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { showSettings = false }
                        }
                    }
            }
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $detailPoint) { point in
            NavigationStack {
                GrammarDetailView(point: point)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { detailPoint = nil }
                        }
                    }
            }
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(alignment: .center, spacing: 8) {
            LiquidGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    searchGlassButton
                    filterGlassMenu
                }
            }

            Spacer(minLength: 0)

            dayStepper

            Spacer(minLength: 0)

            LiquidGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    planGlassButton
                    moreGlassMenu
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 8)
    }

    private var searchGlassButton: some View {
        Button {
            libraryTarget = LibraryTarget(startSearch: true)
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("搜索语法")
    }

    /// 筛选从「更多」移出，做成工具栏玻璃按钮。
    private var filterGlassMenu: some View {
        Menu {
            ForEach(GrammarTaskFilter.allCases) { option in
                Button {
                    filter = option
                    revealed.removeAll()
                } label: {
                    HStack {
                        Text(option.title)
                        if filter == option { Image(systemName: "checkmark") }
                    }
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(filter == .all ? .primary : .brandAccent)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .accessibilityLabel("筛选当前语法")
    }

    /// 天数切换：左右箭头 + 「第 N 天」放进同一个玻璃胶囊，居中显示。
    private var dayStepper: some View {
        HStack(spacing: 0) {
            Button {
                store.goPrevGrammarDay()
                revealed.removeAll()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(store.grammarViewDay <= 1 ? Color.secondary.opacity(0.35) : .primary)
                    .frame(width: 32, height: StudyTopBarMetrics.glassButtonSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(store.grammarViewDay <= 1)
            .accessibilityLabel("前一天")

            Text("第 \(store.grammarViewDay) 天")
                .font(.system(size: 15, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(.primary)
                .lineLimit(1)
                .fixedSize()

            Button {
                store.goNextGrammarDay()
                revealed.removeAll()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(store.canGoNextGrammarDay ? .primary : Color.secondary.opacity(0.35))
                    .frame(width: 32, height: StudyTopBarMetrics.glassButtonSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!store.canGoNextGrammarDay)
            .accessibilityLabel("后一天")
        }
        .liquidGlassCapsule()
    }

    /// 复习计划从「更多」移到工具栏，和左侧两个按钮对称，让天数胶囊保持居中。
    private var planGlassButton: some View {
        Button {
            showPlan = true
        } label: {
            Image(systemName: "calendar")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("复习计划")
    }

    private var moreGlassMenu: some View {
        Menu {
            moreMenuContent
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .accessibilityLabel("更多")
    }

    private func planList(showsSectionHeader: Bool) -> some View {
        List {
            Section {
                if store.isPlanDeferred(startDate: store.grammarPlan?.startDate) {
                    VStack(spacing: 10) {
                        Image(systemName: "calendar.badge.clock")
                            .font(.system(size: 34))
                            .foregroundColor(.brandAccent)
                        Text("语法新计划明天开始")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.primary)
                        Text("今天的打卡记录会保留，明天再按新计划开始学习。")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("今天立即开始") {
                            store.switchGrammarPlan(key: store.grammarActiveKey ?? "", deferToTomorrow: false)
                        }
                        .font(.system(size: 15, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 48)
                    .listRowSeparator(.hidden)
                } else if allTaskPoints.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "checkmark.seal")
                            .font(.system(size: 34))
                            .foregroundColor(.secondary)
                        Text("今天没有语法任务")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .listRowSeparator(.hidden)
                } else if baseTaskPoints.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 34))
                            .foregroundColor(.doneGreen)
                        Text("当前任务的语法都已掌握")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                        Button("查看已掌握") { openMastered() }
                            .font(.system(size: 15, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 44)
                    .listRowSeparator(.hidden)
                } else if taskPoints.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 34))
                            .foregroundColor(.secondary)
                        Text("没有符合「\(filter.title)」的语法")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                        Button("显示全部") {
                            filter = .all
                            revealed.removeAll()
                        }
                            .font(.system(size: 15, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 44)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(Array(taskPoints.enumerated()), id: \.element.id) { index, point in
                        row(for: point, index: index + 1)
                    }
                    if masteredTaskCount > 0 {
                        masteredRow
                    }
                }
            } header: {
                if showsSectionHeader {
                    listSectionHeader
                }
            }
            Section {
                footerRow
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, 8, for: .scrollContent)
        .environment(\.defaultMinListRowHeight, 10)
    }

    // MARK: - iPad wide layout

    private var iPadSidebar: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 4) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("第 \(store.grammarViewDay) 天")
                            .font(.system(size: 28, weight: .bold))
                        Text(plan.map { store.grammarPlanTitle(for: $0.config) } ?? "")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 0) {
                        sidebarIcon("magnifyingglass") {
                            libraryTarget = LibraryTarget(startSearch: true)
                        }
                        sidebarIcon("calendar") {
                            showPlan = true
                        }
                        sidebarIcon("list.bullet.rectangle") {
                            showPlanCenter = true
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        store.goPrevGrammarDay()
                        revealed.removeAll()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(store.grammarViewDay <= 1 ? Color.secondary.opacity(0.35) : .primary)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .disabled(store.grammarViewDay <= 1)

                    VStack(alignment: .leading, spacing: 6) {
                        if store.isViewingNextGrammarDay {
                            HStack(spacing: 4) {
                                Image(systemName: "info.circle")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.brandAccent)
                                Text("下一天内容 · 可继续学习")
                                    .font(.system(size: 14))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.9)
                            }
                        } else {
                            Text(progressTitle)
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                        }
                        ProgressView(value: progressFraction)
                            .tint(.brandAccent)
                            .animation(motionAllowed ? MotionSpec.state : nil, value: progressFraction)
                            .accessibilityLabel(progressTitle)
                            .accessibilityValue("\(progressPercent)%")
                    }

                    Button {
                        store.goNextGrammarDay()
                        revealed.removeAll()
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(store.canGoNextGrammarDay ? .primary : Color.secondary.opacity(0.35))
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .disabled(!store.canGoNextGrammarDay)
                }
            }
            .padding(16)

            Divider()

            List {
                Section("今日任务") {
                    ForEach(tasks) { item in
                        Button {
                            store.selectGrammarTask(item)
                            revealed.removeAll()
                        } label: {
                            let selected = task?.id == item.id
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.displayName)
                                        .font(.system(size: 17, weight: selected ? .semibold : .regular))
                                        .foregroundColor(selected ? .brandAccent : .primary)
                                    Text(item.kind.title)
                                        .font(.system(size: 14))
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if item.done {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.doneGreen)
                                }
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(.brandAccent)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(task?.id == item.id ? Color.brandAccent.opacity(0.12) : nil)
                    }
                }
                Section("工具") {
                    Button {
                        showGrammarBook = true
                    } label: {
                        Label("语法本", systemImage: "text.book.closed")
                    }
                    Button {
                        showNotes = true
                    } label: {
                        Label("笔记本", systemImage: "note.text")
                    }
                    Button {
                        showSpelling = true
                    } label: {
                        Label("拼句模式", systemImage: "square.grid.3x3")
                    }
                    Button {
                        showQuiz = true
                    } label: {
                        Label("强化测试", systemImage: "checkmark.circle")
                    }
                    Button {
                        showPlanCenter = true
                    } label: {
                        Label("学习计划", systemImage: "list.bullet.rectangle")
                    }
                    Button {
                        showStats = true
                    } label: {
                        Label("学习统计", systemImage: "chart.bar")
                    }
                    Button {
                        showSettings = true
                    } label: {
                        Label("语法设置", systemImage: "gearshape")
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
        .background(Color(.secondarySystemGroupedBackground))
    }

    private func sidebarIcon(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: 36, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var iPadMainHeader: some View {
        GeometryReader { geo in
            let showsText = geo.size.width >= StudyTopBarMetrics.wideHeaderLabelMinWidth
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(pageTitle)
                        .font(.system(size: 20, weight: .semibold))
                        .lineLimit(1)
                    Text(pageSubtitle)
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                headerSortMenu(showsText: showsText)
                headerFilterMenu(showsText: showsText)
                headerDisplayModeMenu(showsText: showsText)
            }
            .padding(.horizontal, 20)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(height: 56)
        .background(.bar)
    }

    @ViewBuilder
    private var displayModeMenuContent: some View {
        ForEach(DisplayMode.allCases) { mode in
            Button {
                store.updateSettings { $0.grammarDisplayModeRaw = mode.rawValue }
                revealed.removeAll()
            } label: {
                HStack {
                    Text(mode.title)
                    if store.settings.grammarDisplayMode == mode { Image(systemName: "checkmark") }
                }
            }
        }
        Divider()
        ForEach(GrammarTapBehavior.allCases) { behavior in
            Button {
                store.updateSettings { $0.grammarTapBehaviorRaw = behavior.rawValue }
                revealed.removeAll()
            } label: {
                HStack {
                    Text(behavior.title)
                    if store.settings.grammarTapBehavior == behavior { Image(systemName: "checkmark") }
                }
            }
        }
    }

    private var displayModeMenu: some View {
        Menu {
            displayModeMenuContent
        } label: {
            Label("显示与点击", systemImage: "eye")
        }
    }

    private func headerSortMenu(showsText: Bool) -> some View {
        Menu {
            sortMenuContent
        } label: {
            StudyHeaderMenuLabel(
                title: "排序",
                systemImage: StudyTopBarMetrics.sortSymbol,
                showsText: showsText
            )
        }
    }

    private func headerFilterMenu(showsText: Bool) -> some View {
        Menu {
            filterMenuContent
        } label: {
            StudyHeaderMenuLabel(
                title: "筛选当前语法",
                systemImage: "line.3.horizontal.decrease.circle",
                showsText: showsText,
                tint: filter == .all ? .primary : .brandAccent
            )
        }
    }

    private func headerDisplayModeMenu(showsText: Bool) -> some View {
        Menu {
            displayModeMenuContent
        } label: {
            StudyHeaderMenuLabel(title: "显示与点击", systemImage: "eye", showsText: showsText)
        }
    }

    @ViewBuilder
    private var moreMenuContent: some View {
        displayModeMenu
        sortMenu
        Divider()
        Button {
            showSpelling = true
        } label: {
            Label("拼句模式", systemImage: "square.grid.3x3")
        }
        Button {
            showQuiz = true
        } label: {
            Label("强化测试", systemImage: "checkmark.circle")
        }
        Divider()
        Button {
            showStats = true
        } label: {
            Label("学习统计", systemImage: "chart.bar")
        }
        Divider()
        Button {
            showGrammarBook = true
        } label: {
            Label("语法本", systemImage: "text.book.closed")
        }
        Button {
            showNotes = true
        } label: {
            Label("笔记本", systemImage: "note.text")
        }
        Button {
            showPlanCenter = true
        } label: {
            Label("学习计划", systemImage: "list.bullet.rectangle")
        }
        Button {
            showSettings = true
        } label: {
            Label("语法设置", systemImage: "gearshape")
        }
    }

    private var moreMenu: some View {
        Menu {
            moreMenuContent
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: 36, height: 38)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("更多")
    }

    // MARK: - List

    private func row(for point: GrammarPoint, index: Int) -> some View {
        let state = store.grammarState(point.id)
        return GrammarPlanRow(point: point, index: index, revealed: revealed.contains(point.id)) {
            detailPoint = point
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button {
                store.decreaseGrammarHardness(point.id)
                ToolHaptic.tap()
            } label: {
                Label("−1", systemImage: "arrow.down")
            }
            .tint(.orange)

            Button {
                store.toggleGrammarStarred(point.id)
                ToolHaptic.success()
                store.toast = state.starred ? "已移出语法本" : "已加入语法本"
            } label: {
                Label(state.starred ? "移出语法本" : "语法本", systemImage: state.starred ? "text.book.closed.fill" : "text.book.closed")
            }
            .tint(.brandAccent)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if store.settings.grammarDisplayMode != .bilingual {
                Button {
                    toggleReveal(point.id)
                } label: {
                    Label(revealed.contains(point.id) ? "隐藏" : "显示", systemImage: "eye")
                }
                .tint(.brandBlue)
            }
            Button {
                store.toggleGrammarMastered(point.id)
                revealed.remove(point.id)
                ToolHaptic.success()
                store.toast = "已标记为掌握，已从当前列表收起"
            } label: {
                Label("掌握", systemImage: "checkmark")
            }
            .tint(Color.doneGreen)
        }
    }

    private func toggleReveal(_ id: String) {
        withAnimation(motionAllowed ? MotionSpec.quick : nil) {
            if revealed.contains(id) {
                revealed.remove(id)
            } else {
                revealed.insert(id)
            }
        }
    }

    private var masteredRow: some View {
        Button {
            openMastered()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.doneGreen)
                Text("已掌握 \(masteredTaskCount) 条")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                Spacer()
                Text("查看")
                    .font(.system(size: 15))
                    .foregroundColor(.brandAccent)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color.secondary.opacity(0.5))
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func openMastered() {
        libraryTarget = LibraryTarget(startSearch: false, masteredOnly: true)
    }

    /// 底部完成提示：回看历史天只提示已打卡；当天全部完成后会自动进入下一天，这里只兜底旧数据/最后一天。
    private var footerHintText: String {
        let currentDay = plan?.currentDay ?? store.grammarViewDay
        if store.grammarViewDay < currentDay { return "本日打卡成功" }
        if store.canGoNextGrammarDay { return "本日打卡成功，点上方箭头进入第 \(store.grammarViewDay + 1) 天" }
        return "本日打卡成功，已完成全部语法计划"
    }

    @ViewBuilder
    private var footerRow: some View {
        if let t = task {
            let allDone = !tasks.isEmpty && tasks.allSatisfy { $0.done }
            VStack(spacing: 8) {
                if t.id == task?.id && t.done {
                    HStack(spacing: 10) {
                        // 朱印「済」只代表当天打卡成功：当天全部语法任务都完成后才显示；
                        // 只完成部分任务时用绿色对勾表示该语法单已完成。
                        if allDone {
                            CompletionStamp()
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 20))
                                .foregroundColor(.doneGreen)
                        }
                        Text("已完成\(t.displayName)的\(t.kind == .learn ? "记忆" : "复习")")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 12)
                } else if t.id == task?.id {
                    Button {
                        store.checkInGrammar(t)
                        ToolHaptic.success()
                    } label: {
                        Text(t.actionTitle)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.accentFill))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if allDone {
                    Text(footerHintText)
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .padding(.bottom, 10)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - 任务切换 chips（标题下方一行胶囊，替代原底栏）

    private var taskChipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tasks) { item in
                    taskChip(item)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private var sortMenuContent: some View {
        ForEach(SortMode.allCases.filter { $0 != .frequency }) { mode in
            Button {
                store.setGrammarSortMode(mode)
            } label: {
                HStack {
                    Text(grammarSortTitle(mode))
                    if store.grammarSortMode == mode { Image(systemName: "checkmark") }
                }
            }
        }
    }

    private var sortMenu: some View {
        Menu {
            sortMenuContent
        } label: {
            Label("排序", systemImage: StudyTopBarMetrics.sortSymbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.primary)
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("排序")
    }

    @ViewBuilder
    private var filterMenuContent: some View {
        ForEach(GrammarTaskFilter.allCases) { option in
            Button {
                filter = option
                revealed.removeAll()
            } label: {
                HStack {
                    Text(option.title)
                    if filter == option { Image(systemName: "checkmark") }
                }
            }
        }
    }

    private var filterMenu: some View {
        Menu {
            filterMenuContent
        } label: {
            Label("筛选当前语法", systemImage: "line.3.horizontal.decrease.circle")
        }
    }

    private func grammarSortTitle(_ mode: SortMode) -> String {
        switch mode {
        case .initial: return "初始排列"
        case .frequency: return "按词频排序"
        case .alphabetical: return "按句型排序"
        case .random: return "随机打乱"
        case .hardFirst: return "不熟的语法排在前面"
        }
    }

    private func taskChip(_ item: GrammarTask) -> some View {
        let selected = task?.id == item.id
        return Button {
            store.selectGrammarTask(item)
            revealed.removeAll()
        } label: {
            HStack(spacing: 4) {
                if item.done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(item.displayName)
                    .font(.system(size: 14, weight: selected ? .semibold : .regular))
            }
            .foregroundColor(item.done ? .doneGreen : (selected ? .brandAccent : .primary))
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(
                Capsule(style: .continuous)
                    .fill(selected ? Color.brandAccent.opacity(0.14) : Color.card)
            )
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 记语法计划列表筛选：与记单词的 WordFilter 对应。
enum GrammarTaskFilter: String, CaseIterable, Identifiable {
    case all
    case starred
    case hard
    case unmarked

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .starred: return "语法本"
        case .hard: return "不熟次数 ≥ 3"
        case .unmarked: return "未标记"
        }
    }
}

/// 记语法计划列表行：与记单词行交互完全一致——点按朗读句型（系统 TTS）并按设置决定是否让「不熟次数」+1，
/// 左右半区可区分；长按展开详情。
struct GrammarPlanRow: View {
    @EnvironmentObject var store: AppStore
    let point: GrammarPoint
    let index: Int
    var revealed: Bool = false
    var onDetail: () -> Void

    @State private var longPressFired = false
    @State private var rowWidth: CGFloat = 340

    var body: some View {
        let hardness = store.grammarHardness(point.id)
        HStack(alignment: .center, spacing: 0) {
            HardnessBar(level: hardness)
                .frame(width: 10)
                .accessibilityLabel("不熟次数 \(hardness)")
            Text("\(index)")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .monospacedDigit()
                .frame(width: 26, alignment: .center)
            GrammarRow(point: point, revealed: revealed)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: GrammarRowWidthKey.self, value: geo.size.width)
            }
        )
        .onPreferenceChange(GrammarRowWidthKey.self) { width in
            if width > 0 { rowWidth = width }
        }
        .highPriorityGesture(
            SpatialTapGesture().onEnded { value in
                if longPressFired {
                    longPressFired = false
                    return
                }
                handleTap(isLeftHalf: value.location.x < rowWidth / 2)
            }
        )
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                longPressFired = true
                ToolHaptic.tap()
                onDetail()
            }
        )
    }

    private func handleTap(isLeftHalf: Bool) {
        let counts: Bool
        switch store.settings.grammarTapBehavior {
        case .default:
            counts = true
        case .leftSpeakOnly:
            counts = !isLeftHalf
        case .rightSpeakOnly:
            counts = isLeftHalf
        case .speakOnly:
            counts = false
        }
        if counts {
            store.addGrammarHardness(point.id)
        }
        pronouncePattern()
    }

    /// 优先播放句型的真实音频，未命中回退系统 TTS。
    private func pronouncePattern() {
        guard let speech = GrammarSpeech.patternText(point.pattern),
              SpeechService.japaneseTTSAvailable || ExampleAudioCache.shared.hasAudio(for: point.pattern) else { return }
        ToolHaptic.tap()
        SpeechService.shared.speakExample(
            rawText: point.pattern,
            fallbackSpeech: speech,
            rate: Float(store.settings.speechRate)
        )
    }
}

private struct GrammarRowWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 340
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
