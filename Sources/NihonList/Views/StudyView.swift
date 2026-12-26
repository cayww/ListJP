import SwiftUI

/// 主页面：大标题（天 / 进度 / 工具栏）、当前词单的单词列表、标题下词单 Chip。
struct StudyView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var chipNamespace

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    @State private var showPlan = false
    @State private var showDictation = false
    @State private var showSpelling = false
    @State private var showListMenu = false
    @State private var showSearch = false
    @State private var showStats = false
    @State private var showQuiz = false
    @State private var showPlanCenter = false
    @State private var showWordbook = false
    @State private var showNotes = false
    @State private var showWordSettings = false
    @State private var wordFilter: WordFilter = .all

    @State private var detailWord: VocabWord?
    @State private var knownTarget: KnownListTarget?
    @State private var revealed: Set<String> = []

    private var settings: AppSettings { store.settings }
    private var tasks: [StudyTask] { store.tasksForViewDay }
    private var task: StudyTask? { store.currentTask }
    private var baseWords: [VocabWord] {
        guard let t = task else { return [] }
        return store.visibleWords(forList: t.listIndex)
    }
    private var words: [VocabWord] {
        switch wordFilter {
        case .all:
            return baseWords
        case .starred:
            return baseWords.filter { store.isStarred($0.id) }
        case .hard:
            return baseWords.filter { store.hardness($0.id) >= 3 }
        case .unmarked:
            return baseWords.filter { store.hardness($0.id) == 0 }
        }
    }

    private var masteredCount: Int {
        guard let t = task else { return 0 }
        return store.knownIDs(listIndex: t.listIndex).count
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
                        wordList(showsSectionHeader: false)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 0) {
                    topBar
                    taskChipsRow
                    if store.isViewingNextWordDay {
                        nextDayNotice
                    }
                    wordList(showsSectionHeader: true)
                }
            }
        }
        .background(AppBackground())
        .sheet(isPresented: $showPlan) { PlanSheet() }
        .sheet(isPresented: $showSearch) { SearchView() }
        .sheet(isPresented: $showStats) { StatsView(initialScope: .words) }
        .sheet(isPresented: $showQuiz) { QuizView() }
        .sheet(isPresented: $showWordbook) { WordbookView() }
        .sheet(isPresented: $showNotes) { NotesListView(scope: .word) }
        .sheet(isPresented: $showPlanCenter) {
            PlanCenterView(subject: .words)
        }
        .sheet(isPresented: $showWordSettings) {
            NavigationStack {
                WordSettingsView(onClose: { showWordSettings = false })
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { showWordSettings = false }
                        }
                    }
            }
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showDictation) {
            DictationView(words: baseWords, title: task?.displayName ?? "")
        }
        .sheet(isPresented: $showSpelling) {
            SpellingView()
        }
        .sheet(item: $detailWord) { w in DictionarySheet(word: w, listIndex: task?.listIndex) }
        .sheet(item: $knownTarget) { t in KnownListView(listIndex: t.id) }
        .confirmationDialog(
            "词单操作",
            isPresented: $showListMenu,
            titleVisibility: .visible
        ) {
            if let t = task {
                Button("查看词单\(t.listNumber)已掌握") { knownTarget = KnownListTarget(id: t.listIndex) }
                Button("听写模式") { showDictation = true }
                Button("清空当前词单的「不会程度」", role: .destructive) {
                    store.clearHardness(listIndex: t.listIndex)
                    store.toast = "已清空词单\(t.listNumber)的「不会程度」记录"
                }
            }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: - Top bar

    private var doneTaskCount: Int {
        tasks.filter { $0.done }.count
    }

    private var totalTaskCount: Int {
        tasks.count
    }

    private var progressFraction: Double {
        guard totalTaskCount > 0 else { return 0 }
        return min(max(Double(doneTaskCount) / Double(totalTaskCount), 0), 1)
    }

    private var progressPercent: Int {
        Int((progressFraction * 100).rounded())
    }

    private var progressTitle: String {
        if totalTaskCount == 0 { return "今天没有任务" }
        if doneTaskCount == totalTaskCount { return "今日任务已完成" }
        return "今日共 \(totalTaskCount) 项，还剩 \(totalTaskCount - doneTaskCount) 项"
    }

    /// 单词页统一标题：主标题为当前词单，副标题为数量（筛选时带筛选条件）。
    private var pageTitle: String { task?.displayName ?? "今日任务" }

    private var pageSubtitle: String {
        let count = "\(words.count) 词"
        return wordFilter == .all ? count : "\(wordFilter.title) · \(count)"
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
            showSearch = true
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("搜索单词")
    }

    /// 筛选从「更多」移出，做成工具栏玻璃按钮。
    private var filterGlassMenu: some View {
        Menu {
            ForEach(WordFilter.allCases) { filter in
                Button {
                    wordFilter = filter
                    revealed.removeAll()
                } label: {
                    HStack {
                        Text(filter.title)
                        if wordFilter == filter { Image(systemName: "checkmark") }
                    }
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(wordFilter == .all ? .primary : .brandAccent)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .accessibilityLabel("筛选当前词单")
    }

    /// 天数切换：左右箭头 + 「第 N 天」放进同一个玻璃胶囊，居中显示。
    private var dayStepper: some View {
        HStack(spacing: 0) {
            Button {
                store.goPrevDay()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(store.viewDay <= 1 ? Color.secondary.opacity(0.35) : .primary)
                    .frame(width: 32, height: StudyTopBarMetrics.glassButtonSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(store.viewDay <= 1)
            .accessibilityLabel("前一天")

            Text("第 \(store.viewDay) 天")
                .font(.system(size: 15, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(.primary)
                .lineLimit(1)
                .fixedSize()

            Button {
                store.goNextDay()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(store.canGoNextDay ? .primary : Color.secondary.opacity(0.35))
                    .frame(width: 32, height: StudyTopBarMetrics.glassButtonSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!store.canGoNextDay)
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
            dayMenuContent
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

    @ViewBuilder
    private var dayMenuContent: some View {
        displayModeMenu
        sortMenu
        Divider()
        Button {
            showDictation = true
        } label: {
            Label("听写模式", systemImage: "ear")
        }
        Button {
            showSpelling = true
        } label: {
            Label("拼词模式", systemImage: "square.grid.3x3")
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
            showWordbook = true
        } label: {
            Label("生词本", systemImage: "character.book.closed")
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
            showWordSettings = true
        } label: {
            Label("单词设置", systemImage: "gearshape")
        }
    }

    @ViewBuilder
    private var displayModeMenuContent: some View {
        ForEach(DisplayMode.allCases) { mode in
            Button {
                store.updateSettings { $0.displayMode = mode }
                revealed.removeAll()
            } label: {
                HStack {
                    Text(mode.title)
                    if settings.displayMode == mode { Image(systemName: "checkmark") }
                }
            }
        }
        Divider()
        ForEach(TapBehavior.allCases) { behavior in
            Button {
                store.updateSettings { $0.tapBehavior = behavior }
                revealed.removeAll()
            } label: {
                HStack {
                    Text(behavior.title)
                    if settings.tapBehavior == behavior { Image(systemName: "checkmark") }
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

    private var dayMenu: some View {
        Menu {
            dayMenuContent
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: 36, height: 38)
                .contentShape(Rectangle())
        }
    }

    @ViewBuilder
    private var filterMenuContent: some View {
        ForEach(WordFilter.allCases) { filter in
            Button {
                wordFilter = filter
                revealed.removeAll()
            } label: {
                HStack {
                    Text(filter.title)
                    if wordFilter == filter { Image(systemName: "checkmark") }
                }
            }
        }
    }

    private var filterMenu: some View {
        Menu {
            filterMenuContent
        } label: {
            Label("筛选当前词单", systemImage: "line.3.horizontal.decrease.circle")
        }
    }

    private func headerFilterMenu(showsText: Bool) -> some View {
        Menu {
            filterMenuContent
        } label: {
            StudyHeaderMenuLabel(
                title: "筛选当前词单",
                systemImage: "line.3.horizontal.decrease.circle",
                showsText: showsText,
                tint: wordFilter == .all ? .primary : .brandAccent
            )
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

    private func headerDisplayModeMenu(showsText: Bool) -> some View {
        Menu {
            displayModeMenuContent
        } label: {
            StudyHeaderMenuLabel(title: "显示与点击", systemImage: "eye", showsText: showsText)
        }
    }

    // MARK: - iPad wide layout

    private var iPadSidebar: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 4) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("第 \(store.viewDay) 天")
                            .font(.system(size: 28, weight: .bold))
                        Text(store.activeTitle)
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 0) {
                        sidebarIcon("magnifyingglass") { showSearch = true }
                        sidebarIcon("calendar") { showPlan = true }
                        sidebarIcon("list.bullet.rectangle") { showPlanCenter = true }
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        store.goPrevDay()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(store.viewDay <= 1 ? Color.secondary.opacity(0.35) : .primary)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .disabled(store.viewDay <= 1)
                    VStack(alignment: .leading, spacing: 6) {
                        if store.isViewingNextWordDay {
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
                    }
                    Button {
                        store.goNextDay()
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(store.canGoNextDay ? .primary : Color.secondary.opacity(0.35))
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .disabled(!store.canGoNextDay)
                }
            }
            .padding(16)

            Divider()

            List {
                Section("今日任务") {
                    ForEach(tasks) { t in
                        Button {
                            store.select(t)
                            revealed.removeAll()
                        } label: {
                            HStack(spacing: 10) {
                                let selected = task?.id == t.id
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.displayName)
                                        .font(.system(size: 17, weight: selected ? .semibold : .regular))
                                        .foregroundColor(selected ? .brandAccent : .primary)
                                    Text(t.kind.title)
                                        .font(.system(size: 14))
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if t.done {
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
                        .listRowBackground(task?.id == t.id ? Color.brandAccent.opacity(0.12) : nil)
                    }
                }
                Section("工具") {
                    Button { showWordbook = true } label: { Label("生词本", systemImage: "character.book.closed") }
                    Button { showNotes = true } label: { Label("笔记本", systemImage: "note.text") }
                    Button { showDictation = true } label: { Label("听写模式", systemImage: "ear") }
                    Button { showSpelling = true } label: { Label("拼词模式", systemImage: "square.grid.3x3") }
                    Button { showQuiz = true } label: { Label("强化测试", systemImage: "checkmark.circle") }
                    Button { showPlanCenter = true } label: { Label("学习计划", systemImage: "list.bullet.rectangle") }
                    Button { showStats = true } label: { Label("学习统计", systemImage: "chart.bar") }
                    Button { showWordSettings = true } label: { Label("单词设置", systemImage: "gearshape") }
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

    // MARK: - Word list

    private func wordList(showsSectionHeader: Bool) -> some View {
        List {
            Section {
                if store.isPlanDeferred(startDate: store.plan?.startDate) {
                    VStack(spacing: 10) {
                        Image(systemName: "calendar.badge.clock")
                            .font(.system(size: 34))
                            .foregroundColor(.brandAccent)
                        Text("单词新计划明天开始")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.primary)
                        Text("今天的打卡记录会保留，明天再按新计划开始学习。")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("今天立即开始") {
                            _ = store.switchWordPlan(key: store.activePlanKey ?? "", deferToTomorrow: false)
                        }
                        .font(.system(size: 15, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 48)
                    .listRowSeparator(.hidden)
                } else if words.isEmpty {
                    VStack(spacing: 10) {
                    if wordFilter != .all && !baseWords.isEmpty {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 34))
                            .foregroundColor(.secondary)
                        Text("没有符合「\(wordFilter.title)」的单词")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                        Button("显示全部") {
                            wordFilter = .all
                        }
                        .font(.system(size: 15, weight: .medium))
                    } else {
                        Image(systemName: "checkmark.seal")
                            .font(.system(size: 34))
                            .foregroundColor(.secondary)
                        Text("当前词单的单词都已掌握")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                        if let t = task {
                            Button("查看已掌握") { knownTarget = KnownListTarget(id: t.listIndex) }
                                .font(.system(size: 15, weight: .medium))
                        }
                    }
                }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(Array(words.enumerated()), id: \.element.id) { index, word in
                        row(for: word, index: index + 1)
                    }
                    if !baseWords.isEmpty && masteredCount > 0 {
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

    private func row(for word: VocabWord, index: Int) -> some View {
        WordRow(
            index: index,
            word: word,
            display: store.meaning(for: word),
            hardness: store.hardness(word.id),
            mode: settings.displayMode,
            singleStyle: settings.singleStyle,
            revealed: revealed.contains(word.id),
            onTap: { isLeftHalf in
                handleTap(word: word, isLeftHalf: isLeftHalf)
            },
            onLongPress: {
                detailWord = word
            },
            onRevealToggle: {
                toggleReveal(word.id)
            }
        )
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button {
                store.decreaseHardness(word.id)
                ToolHaptic.tap()
            } label: {
                Label("−1", systemImage: "arrow.down")
            }
            .tint(.orange)

            Button {
                let wasStarred = store.isStarred(word.id)
                if wasStarred {
                    store.unstar(word)
                } else {
                    store.star(word)
                }
                ToolHaptic.success()
                store.toast = wasStarred ? "已移出生词本" : "已加入生词本"
            } label: {
                Label(
                    store.isStarred(word.id) ? "移出生词本" : "生词本",
                    systemImage: store.isStarred(word.id) ? "character.book.closed.fill" : "character.book.closed"
                )
            }
            .tint(.brandAccent)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if let t = task {
                if settings.displayMode != .bilingual {
                    Button {
                        toggleReveal(word.id)
                    } label: {
                        Label(revealed.contains(word.id) ? "隐藏" : "显示", systemImage: "eye")
                    }
                    .tint(.brandBlue)
                }
                Button {
                    let wasStarred = store.isStarred(word.id)
                    store.markKnown(wordID: word.id, listIndex: t.listIndex)
                    revealed.remove(word.id)
                    ToolHaptic.success()
                    store.toast = wasStarred ? "已标记为掌握，已移出生词本与当前列表" : "已标记为掌握，已从当前列表收起"
                } label: {
                    Label("掌握", systemImage: "checkmark")
                }
                .tint(Color.doneGreen)
            }
        }
    }

    private var masteredRow: some View {
        Button {
            if let t = task {
                knownTarget = KnownListTarget(id: t.listIndex)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.doneGreen)
                Text("已掌握 \(masteredCount) 词")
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

    /// 底部完成提示：回看历史天只提示已打卡；当天全部完成后会自动进入下一天，这里只兜底旧数据/最后一天。
    private var footerHintText: String {
        let currentDay = store.plan?.currentDay ?? store.viewDay
        if store.viewDay < currentDay { return "本日打卡成功" }
        if store.canGoNextDay { return "本日打卡成功，点上方箭头进入第 \(store.viewDay + 1) 天" }
        return "本日打卡成功，已完成全部学习计划"
    }

    @ViewBuilder
    private var footerRow: some View {
        if let t = task {
            let allDone = !tasks.isEmpty && tasks.allSatisfy { $0.done }
            VStack(spacing: 8) {
                if t.id == task?.id && t.done {
                    HStack(spacing: 10) {
                        // 朱印「済」只代表当天打卡成功：当天全部词单任务都完成后才显示；
                        // 只完成部分任务时用绿色对勾表示该词单已完成。
                        if allDone {
                            CompletionStamp()
                                .transition(motionAllowed ? .scale(scale: 0.8).combined(with: .opacity) : .identity)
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
                        withAnimation(motionAllowed ? MotionSpec.state : nil) {
                            store.checkIn(t)
                        }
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
                    .buttonStyle(PressableButtonStyle())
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

    // MARK: - 词单切换 chips（标题下方一行胶囊，替代原底栏）

    private var taskChipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tasks) { t in
                    taskChip(t)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private var sortMenuContent: some View {
        ForEach(SortMode.allCases) { mode in
            Button {
                store.setSortMode(mode)
            } label: {
                HStack {
                    Text(mode.title(sequential: store.plan?.config.sequential ?? true))
                    if store.plan?.sortMode == mode { Image(systemName: "checkmark") }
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
    }

    private func taskChip(_ t: StudyTask) -> some View {
        let selected = task?.id == t.id
        return Button {
            withAnimation(motionAllowed ? MotionSpec.selection : nil) {
                store.select(t)
            }
            revealed.removeAll()
        } label: {
            HStack(spacing: 4) {
                if t.done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(t.displayName)
                    .font(.system(size: 14, weight: selected ? .semibold : .regular))
            }
            .foregroundColor(t.done ? .doneGreen : (selected ? .brandAccent : .primary))
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background {
                if selected {
                    Capsule(style: .continuous)
                        .fill(Color.brandAccent.opacity(0.14))
                        .matchedGeometryEffect(id: "selectedTaskChip", in: chipNamespace)
                } else {
                    Capsule(style: .continuous)
                        .fill(Color.card)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                if selected {
                    ToolHaptic.tap()
                    showListMenu = true
                }
            }
        )
    }

    // MARK: - Actions

    private func handleTap(word: VocabWord, isLeftHalf: Bool) {
        let behavior = settings.tapBehavior
        let counts: Bool
        switch behavior {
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
            store.addHardness(word.id)
        }
        pronounce(word, rate: settings.speechRate)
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
}

struct KnownListTarget: Identifiable {
    let id: Int
}

// MARK: - Word row

private struct RowWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 340
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct WordRow: View {
    let index: Int
    let word: VocabWord
    let display: String
    let hardness: Int
    let mode: DisplayMode
    let singleStyle: SingleStyle
    let revealed: Bool
    var onTap: (Bool) -> Void
    var onLongPress: () -> Void
    var onRevealToggle: () -> Void

    @State private var longPressFired = false
    @State private var rowWidth: CGFloat = 340

    private var showWord: Bool { mode != .chineseOnly || revealed }
    private var showMeaning: Bool { mode != .japaneseOnly || revealed }
    private var wordMasked: Bool { singleStyle == .hidden && mode == .chineseOnly && !revealed }
    private var meaningMasked: Bool { singleStyle == .hidden && mode == .japaneseOnly && !revealed }
    private var showWordColumn: Bool { showWord || wordMasked }
    private var showMeaningColumn: Bool { showMeaning || meaningMasked }

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            HardnessBar(level: hardness)
                .frame(width: 10)
            Text("\(index)")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .frame(width: 26, alignment: .center)

            if showWordColumn && showMeaningColumn {
                wordColumn
                    .frame(width: 112)
                    .padding(.horizontal, 2)
                meaningColumn
                    .frame(maxWidth: .infinity)
            } else if showWordColumn {
                wordColumn
                    .frame(maxWidth: .infinity)
            } else {
                meaningColumn
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 60)
        .frame(maxWidth: .infinity)
        .background(Color.clear)
        .contentShape(Rectangle())
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: RowWidthKey.self, value: geo.size.width)
            }
        )
        .onPreferenceChange(RowWidthKey.self) { width in
            if width > 0 { rowWidth = width }
        }
        .highPriorityGesture(
            SpatialTapGesture().onEnded { value in
                if longPressFired {
                    longPressFired = false
                    return
                }
                handleTap(at: value.location)
            }
        )
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                longPressFired = true
                ToolHaptic.tap()
                onLongPress()
            }
        )
    }

    private var wordColumn: some View {
        let hasKana = word.k != word.w
        let accent = word.a?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return VStack(spacing: 3) {
            if wordMasked {
                Text("点按显示单词")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.brandAccent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.softFill))
            } else {
                Text(word.w)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                if hasKana || !accent.isEmpty {
                    HStack(spacing: 4) {
                        if hasKana {
                            Text(word.k)
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                        }
                        if !accent.isEmpty {
                            Text(accent)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.brandAccent)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 42)
    }

    private var meaningColumn: some View {
        Group {
            if meaningMasked {
                Text("点按显示释义")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.brandAccent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.softFill))
            } else {
                Text(display)
                    .font(.system(size: 15))
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 6)
    }

    private func handleTap(at location: CGPoint) {
        if wordMasked {
            // 隐藏样式、只显示中文：点击遮住的单词区域先显示单词
            onRevealToggle()
            return
        }
        if meaningMasked {
            // 隐藏样式、只显示日语：点击遮住的释义区域显示释义；点单词区域正常发音
            let wordAreaWidth: CGFloat = 10 + 26 + 112 + 4
            if location.x > wordAreaWidth {
                onRevealToggle()
                return
            }
        }
        onTap(location.x < rowWidth / 2)
    }
}

enum WordFilter: String, CaseIterable, Identifiable {
    case all
    case starred
    case hard
    case unmarked

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .starred: return "生词本"
        case .hard: return "不会程度 ≥ 3"
        case .unmarked: return "未标记"
        }
    }
}
