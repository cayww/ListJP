import SwiftUI

/// 记语法入口：尚未创建语法计划时显示设置，已有计划时进入每日遗忘曲线学习。
struct GrammarStudyView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        if store.grammarPlan == nil {
            GrammarSetupView()
        } else {
            GrammarPlanStudyView()
        }
    }
}

/// 独立的语法计划设置页（仅创建单词计划后切到记语法且尚无语法计划时使用）。
struct GrammarSetupView: View {
    @EnvironmentObject var store: AppStore

    @State private var level: String = GrammarStore.shared.levels.first ?? "N5"
    @State private var selectedCollectionID: String? = nil
    @State private var listCount: Int = 15
    @State private var sequential: Bool = false
    @State private var reviewPreset: ReviewPreset = .standard
    @State private var didInit = false

    private var selectedCollection: GrammarCollection? {
        guard let selectedCollectionID else { return nil }
        return GrammarStore.shared.collection(id: selectedCollectionID)
    }
    private var total: Int {
        if let selectedCollection { return GrammarStore.shared.points(ids: selectedCollection.ids).count }
        return GrammarStore.shared.points(level: level).count
    }

    var body: some View {
        Form {
            GrammarPlanSections(
                level: $level,
                selectedCollectionID: $selectedCollectionID,
                listCount: $listCount,
                sequential: $sequential,
                reviewPreset: $reviewPreset
            )
        }
        .readableFormWidth()
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(alignment: .center) {
                Text("语法学习计划")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer(minLength: 8)
                Button("开始") { start() }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(total == 0 ? .secondary : .brandAccent)
                    .disabled(total == 0)
                    .accessibilityLabel("开始语法学习计划")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
        .onAppear {
            guard !didInit else { return }
            didInit = true
            let preferred = store.settings.grammarDefaultLevel
            if GrammarStore.shared.levels.contains(preferred) {
                level = preferred
            }
        }
    }

    private func start() {
        guard total > 0 else { return }
        store.updateSettings { $0.studyModeRaw = StudyMode.grammar.rawValue }
        if let collection = selectedCollection {
            _ = store.startGrammarCollectionPlan(
                collectionID: collection.id,
                totalLists: listCount,
                sequential: sequential,
                reviewOffsets: reviewPreset.offsets
            )
        } else {
            _ = store.startGrammarPlan(
                level: level,
                totalLists: listCount,
                sequential: sequential,
                reviewOffsets: reviewPreset.offsets
            )
        }
    }
}

/// 可嵌入 Form 的语法计划设置分组：语法库、精选合集、分组划分与复习间隔。
struct GrammarPlanSections: View {
    @EnvironmentObject var store: AppStore
    @Binding var level: String
    @Binding var selectedCollectionID: String?
    @Binding var listCount: Int
    @Binding var sequential: Bool
    @Binding var reviewPreset: ReviewPreset
    var reviewHeader: String = "复习间隔"

    private var selectedCollection: GrammarCollection? {
        guard let selectedCollectionID else { return nil }
        return GrammarStore.shared.collection(id: selectedCollectionID)
    }
    private var total: Int {
        if let selectedCollection { return GrammarStore.shared.points(ids: selectedCollection.ids).count }
        return GrammarStore.shared.points(level: level).count
    }
    private var perList: Int { max(1, Int(ceil(Double(total) / Double(max(1, listCount))))) }
    private var actualLists: Int { total == 0 ? 0 : Int(ceil(Double(total) / Double(perList))) }
    private var reviewOffsets: [Int] { reviewPreset.offsets }
    private var totalDays: Int { actualLists + (reviewOffsets.max() ?? 15) }

    var body: some View {
        Section {
            ForEach(GrammarLibrary.allCases) { lib in
                Button {
                    guard lib != store.grammarLibrary else { return }
                    store.selectGrammarLibrary(lib)
                    if !lib.levels.contains(level) { level = lib.levels.first ?? "N5" }
                    selectedCollectionID = nil
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lib.title)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundColor(.primary)
                            Text(lib.detail)
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: store.grammarLibrary == lib ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20))
                            .foregroundColor(store.grammarLibrary == lib ? .brandAccent : Color.secondary.opacity(0.35))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("语法库版本")
        }

        Section {
            ForEach(GrammarStore.shared.levels, id: \.self) { lv in
                Button {
                    level = lv
                    selectedCollectionID = nil
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(GrammarStore.levelTitle(lv))
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundColor(.primary)
                            Text("\(GrammarStore.shared.points(level: lv).count) 条语法")
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: (selectedCollectionID == nil && level == lv) ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20))
                            .foregroundColor((selectedCollectionID == nil && level == lv) ? .brandAccent : Color.secondary.opacity(0.35))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("语法库")
        }

        Section("精选合集") {
            ForEach(GrammarStore.shared.collections) { collection in
                Button {
                    selectedCollectionID = collection.id
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(collection.name)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundColor(.primary)
                                .multilineTextAlignment(.leading)
                            Text("\(GrammarStore.shared.points(ids: collection.ids).count) 条语法")
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: selectedCollectionID == collection.id ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20))
                            .foregroundColor(selectedCollectionID == collection.id ? .brandAccent : Color.secondary.opacity(0.35))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }

        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 16) {
                    Picker("分组数量", selection: $listCount) {
                        ForEach(Array(10...40), id: \.self) { n in
                            Text("\(n)").tag(n)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(width: 92, height: 110)
                    .clipped()

                    VStack(alignment: .leading, spacing: 6) {
                        summaryLine("语法共", "\(total) 条")
                        summaryLine("每组约", "\(perList) 条")
                        summaryLine("实际分为", "\(actualLists) 组")
                        summaryLine("每组学", "\(1 + reviewOffsets.count) 次")
                        summaryLine("计划天数", "\(totalDays) 天")
                    }
                    Spacer(minLength: 0)
                }

                Divider()

                Picker("排序版本", selection: $sequential) {
                    Text("乱序版").tag(false)
                    Text("正序版").tag(true)
                }
                .pickerStyle(.segmented)
            }
            .padding(.vertical, 4)
        } header: {
            Text("语法分组")
        }

        Section {
            Picker("复习间隔", selection: $reviewPreset) {
                ForEach(ReviewPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }
        } header: {
            Text(reviewHeader)
        }
    }

    private func summaryLine(_ title: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 15))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.primary)
        }
    }
}

/// 记语法主界面：按天学习新语法 + 按遗忘曲线复习，含进度、打卡与任务切换。
struct GrammarPlanStudyView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var libraryTarget: LibraryTarget?
    @State private var showPlan = false
    @State private var showCollections = false
    @State private var showGrammarBook = false
    @State private var showSettings = false
    @State private var showQuiz = false
    @State private var showStats = false
    @State private var showSpelling = false
    @State private var detailPoint: GrammarPoint?
    @State private var filter: GrammarTaskFilter = .all

    struct LibraryTarget: Identifiable {
        let id = UUID()
        let startSearch: Bool
        var initialFilter: GrammarFilter = .all
        var initialLevel: String? = nil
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

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                HStack(spacing: 0) {
                    iPadSidebar
                        .frame(width: 300)
                    Divider()
                    VStack(spacing: 0) {
                        iPadMainHeader
                        planList
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 0) {
                    topBar
                    planList
                }
            }
        }
        .background(AppBackground())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if horizontalSizeClass != .regular { bottomBar }
        }
        .sheet(item: $libraryTarget) { target in
            GrammarLibraryView(startSearch: target.startSearch, onPlanStarted: { libraryTarget = nil })
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showPlan) {
            GrammarPlanSheet()
        }
        .sheet(isPresented: $showQuiz) {
            GrammarQuizView()
        }
        .sheet(isPresented: $showSpelling) {
            GrammarSpellingView(points: baseTaskPoints, title: task?.displayName ?? "")
        }
        .sheet(isPresented: $showStats) {
            StatsView()
        }
        .sheet(isPresented: $showGrammarBook) {
            GrammarBookView()
        }
        .sheet(isPresented: $showCollections) {
            NavigationStack {
                GrammarCollectionsView(onPlanStarted: { showCollections = false })
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { showCollections = false }
                        }
                    }
            }
            .presentationDragIndicator(.visible)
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
                    quizGlassButton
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

    /// 强化测试从「更多」移出，做成工具栏玻璃按钮。
    private var quizGlassButton: some View {
        Button {
            showQuiz = true
        } label: {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("强化测试")
    }

    /// 天数切换：左右箭头 + 「第 N 天」放进同一个玻璃胶囊，居中显示。
    private var dayStepper: some View {
        HStack(spacing: 0) {
            Button {
                store.goPrevGrammarDay()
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

    private var planList: some View {
        List {
            if allTaskPoints.isEmpty {
                Section {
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
                }
            } else if baseTaskPoints.isEmpty {
                Section {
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
                }
            } else if taskPoints.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 34))
                            .foregroundColor(.secondary)
                        Text("没有符合「\(filter.title)」的语法")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                        Button("显示全部") { filter = .all }
                            .font(.system(size: 15, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 44)
                    .listRowSeparator(.hidden)
                }
            } else {
                ForEach(Array(taskPoints.enumerated()), id: \.element.id) { index, point in
                    row(for: point, index: index + 1)
                }
                if masteredTaskCount > 0 {
                    masteredRow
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
                        sidebarIcon("square.stack.3d.up") {
                            showCollections = true
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        store.goPrevGrammarDay()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(store.grammarViewDay <= 1 ? Color.secondary.opacity(0.35) : .primary)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .disabled(store.grammarViewDay <= 1)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(progressTitle)
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                        ProgressView(value: progressFraction)
                            .tint(.brandAccent)
                            .animation(.easeInOut(duration: 0.25), value: progressFraction)
                            .accessibilityLabel(progressTitle)
                            .accessibilityValue("\(progressPercent)%")
                    }

                    Button {
                        store.goNextGrammarDay()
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
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.displayName)
                                        .font(.system(size: 17, weight: task?.id == item.id ? .semibold : .regular))
                                    Text(item.kind.title)
                                        .font(.system(size: 14))
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if item.done {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.doneGreen)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Section("工具") {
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
                        showStats = true
                    } label: {
                        Label("学习统计", systemImage: "chart.bar")
                    }
                    Button {
                        showGrammarBook = true
                    } label: {
                        Label("语法本", systemImage: "star")
                    }
                    Button {
                        showCollections = true
                    } label: {
                        Label("精选合集", systemImage: "square.stack.3d.up")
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
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(task?.displayName ?? "今日语法")
                    .font(.system(size: 20, weight: .semibold))
                Text(iPadTaskSubtitle)
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
            sortMenu
            filterMenu
            displayModeMenu
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private var iPadTaskSubtitle: String {
        guard let task else { return "今天没有任务" }
        let prefix = filter == .all ? "" : "\(filter.title) · "
        return "\(task.kind.title) · \(prefix)\(taskPoints.count) 条语法"
    }

    private var displayModeMenu: some View {
        Menu {
            ForEach(DisplayMode.allCases) { mode in
                Button {
                    store.updateSettings { $0.grammarDisplayModeRaw = mode.rawValue }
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
                } label: {
                    HStack {
                        Text(behavior.title)
                        if store.settings.grammarTapBehavior == behavior { Image(systemName: "checkmark") }
                    }
                }
            }
        } label: {
            Label("显示与点击", systemImage: "eye")
        }
    }

    @ViewBuilder
    private var moreMenuContent: some View {
        displayModeMenu
        Divider()
        Button {
            showSpelling = true
        } label: {
            Label("拼句模式", systemImage: "square.grid.3x3")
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
            Label("语法本", systemImage: "star")
        }
        Button {
            showCollections = true
        } label: {
            Label("精选合集", systemImage: "square.stack.3d.up")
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
        return GrammarPlanRow(point: point, index: index) {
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
                Label(state.starred ? "移出语法本" : "语法本", systemImage: state.starred ? "star.slash" : "star.fill")
            }
            .tint(.yellow)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                store.toggleGrammarMastered(point.id)
                ToolHaptic.success()
                store.toast = "已标记为掌握，已从当前列表收起"
            } label: {
                Label("掌握", systemImage: "checkmark")
            }
            .tint(Color.doneGreen)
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
        libraryTarget = LibraryTarget(
            startSearch: false,
            initialFilter: .mastered,
            initialLevel: plan?.config.level
        )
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

    // MARK: - Bottom bar

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                sortMenu

                Divider().frame(height: 22)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 22) {
                        ForEach(tasks) { item in
                            tabButton(item)
                        }
                    }
                    .padding(.horizontal, 2)
                }
                .frame(maxWidth: .infinity)

                Divider().frame(height: 22)

                Button {
                    showPlan = true
                } label: {
                    Image(systemName: "calendar")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(.primary)
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("语法复习计划")
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
        }
        .background {
            Rectangle()
                .fill(.bar)
                .ignoresSafeArea(.container, edges: [.bottom, .horizontal])
        }
    }

    private var sortMenu: some View {
        Menu {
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
        } label: {
            Label("排序", systemImage: "arrow.up.arrow.down")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.primary)
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("排序")
    }

    private var filterMenu: some View {
        Menu {
            ForEach(GrammarTaskFilter.allCases) { option in
                Button {
                    filter = option
                } label: {
                    HStack {
                        Text(option.title)
                        if filter == option { Image(systemName: "checkmark") }
                    }
                }
            }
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

    private func tabButton(_ item: GrammarTask) -> some View {
        let selected = task?.id == item.id
        return Button {
            store.selectGrammarTask(item)
        } label: {
            HStack(spacing: 4) {
                if item.done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                }
                Text(item.displayName)
                    .font(.system(size: 16, weight: selected ? .semibold : .regular))
            }
            .foregroundColor(item.done ? .doneGreen : (selected ? .brandAccent : .secondary))
            .frame(height: 44)
            .overlay(alignment: .bottom) {
                if selected {
                    Capsule(style: .continuous)
                        .fill(Color.brandAccent)
                        .frame(height: 2)
                        .padding(.horizontal, 4)
                }
            }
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
            GrammarRow(point: point)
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
