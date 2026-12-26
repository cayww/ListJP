import SwiftUI

/// 试卷做题页：模式在试卷信息页选定后固定（练习 / 考试），本页不再切换；
/// 听力播放器放在「聴解」模块内，按需下载并离线缓存。
struct ExamDetailView: View {
    let exam: ExamIndexEntry
    let mode: ExamMode
    /// 是否为当前展示的试卷：常驻层中离开本页时清空页面内考试状态，再次进入时恢复上次暂停的考试进度。
    let isActive: Bool
    /// 供外层返回按钮判断考试是否正在进行（进行中需先暂停才能退出）。
    @Binding var examRunning: Bool
    /// 从成绩记录进入评卷时传入；普通练习 / 考试为 nil。
    let reviewRecord: ExamRecord?

    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var loader = ExamPaperLoader()

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }
    private var headerAnimation: Animation? {
        appAnimationsEnabled ? (reduceMotion ? MotionSpec.quick : MotionSpec.state) : nil
    }
    private var headerTransition: AnyTransition {
        .appMotionSlide(edge: .top, distance: 10, reduceMotion: reduceMotion, enabled: appAnimationsEnabled)
    }
    // 用 @State 持有引用（而非 @StateObject），避免播放器每 0.25 秒的进度更新带动整个试卷页重算；
    // 只有听力卡片自己 @ObservedObject 订阅播放器。
    @State private var practicePlayer = ExamAudioPlayer()
    @State private var examPlayer = ExamAudioPlayer()
    @State private var clipPlayer = ExamAudioPlayer()
    @State private var expandedCategories: Set<ExamCategory> = []
    /// 原文 / 译文展开状态由父视图持有，避免 LazyVStack 重建 cell 时丢失。
    @State private var expandedTextKeys: Set<String> = []
    @State private var examAnswers: [String: Int] = [:]
    @State private var examStarted = false
    /// 仅在用户开始 / 交卷时播放头部切换动画；恢复暂停会话与离开清理时直接切换，避免闪现「开始考试」。
    @State private var animateHeader = false
    /// 每次开始/重新开始考试都会换新 ID，让倒计时子视图以初始时间重建，把每秒 tick 留在子视图内部。
    @State private var examRunID = UUID()
    @State private var examPaused = false
    @State private var examTimeUp = false
    @State private var examWasPlaying = false
    /// 倒计时子视图把当前剩余秒数回传到引用盒，父视图只在暂停 / 离开时读取，避免每秒重算整页。
    @State private var examTimer = ExamTimerReference()
    /// 重建倒计时时使用的初始剩余秒数：新考试为整卷时长，恢复暂停会话为上次保存的剩余时间。
    @State private var examInitialRemaining = 0
    /// 交卷后的成绩与评卷筛选；非 nil 时页面进入评卷模式。
    @State private var examResult: ExamRecord?
    @State private var reviewFilter: ExamReviewFilter = .all
    @State private var loadedRowLimit = 60
    /// 练习模式里逐题展开的解析，由父视图持有以便切题时折叠。
    @State private var expandedAnalysisKeys: Set<String> = []
    /// 当前定位的题目，用于题号导航与答题卡跳转。
    @State private var currentQuestionID: String?
    @State private var showQuestionMap = false
    /// 从答题卡选中题目后先收起弹层，等弹层真正消失再滚动到该行，避免背后的惯性滚动吞掉跳转。
    @State private var pendingQuestionMapRowID: String?
    /// 程序跳题时短暂禁用列表滚动：先终止仍在进行的惯性减速，再执行定位，避免目标行被旧滚动覆盖。
    @State private var isScrollJumpLocked = false
    /// 滚动位置独立放在可观察对象里：父视图不订阅它，滚动时不会带动整页 body 重算。
    @State private var scrollState = ExamScrollState()
    /// 行模型缓存：只有在筛选、展开或作答变化时才重建行。
    @State private var rowCache = ExamRowCache()
    private var audioCache: ExamAudioCache { ExamAudioCache.shared }
    // 片段缓存只在叶子视图（ExamClipPlayerView）里观察，父视图只传引用，
    // 避免 1% 下载进度带动整页重算。
    private var clipCache: ExamClipCache { ExamClipCache.shared }
    @ObservedObject private var progress = ExamProgressStore.shared
    @ObservedObject private var sessionStore = ExamSessionStore.shared

    init(
        exam: ExamIndexEntry,
        mode: ExamMode,
        isActive: Bool,
        examRunning: Binding<Bool>,
        reviewRecord: ExamRecord? = nil
    ) {
        self.exam = exam
        self.mode = mode
        self.isActive = isActive
        self._examRunning = examRunning
        self.reviewRecord = reviewRecord
        if let record = reviewRecord {
            _examAnswers = State(initialValue: record.answers ?? [:])
            _examStarted = State(initialValue: true)
            _examTimeUp = State(initialValue: true)
            _examResult = State(initialValue: record)
            _expandedCategories = State(initialValue: [])
            _loadedRowLimit = State(initialValue: 300)
        }
    }

    private var examID: String { exam.examID ?? "" }
    private var isExam: Bool { mode == .exam }
    private var player: ExamAudioPlayer { isExam ? examPlayer : practicePlayer }
    /// 考试进行中（已开始、未暂停、未交卷/到时）：此时禁止退出，需先暂停。
    private var isExamRunning: Bool { isExam && examStarted && !examTimeUp && !examPaused }
    private var hasRestorableExamSession: Bool {
        isActive && isExam && reviewRecord == nil && !examStarted && sessionStore.session(for: examID) != nil
    }

    private var examDurationSeconds: TimeInterval {
        ExamStore.durationSeconds(tag: exam.tag)
    }

    var body: some View {
        Group {
            if let paper = loader.paper {
                paperView(paper)
                    .transition(appAnimationsEnabled ? .opacity : .identity)
            } else if loader.isLoading {
                loadingView
                    .transition(appAnimationsEnabled ? .opacity : .identity)
            } else {
                errorView
                    .transition(appAnimationsEnabled ? .opacity : .identity)
            }
        }
        .animation(appAnimationsEnabled ? MotionSpec.state : nil, value: loader.paper != nil)
        .animation(appAnimationsEnabled ? MotionSpec.state : nil, value: loader.isLoading)
        .background(AppBackground())
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            restoreExamSessionIfNeeded()
            loader.load(exam: exam)
            if isActive {
                if isExam, examStarted, examPaused, examTimer.remaining > 0 {
                    examInitialRemaining = clampedExamRemaining(examTimer.remaining)
                }
                examRunning = isExamRunning
            }
        }
        .onDisappear {
            // 仅停止音频；作答与评卷状态由 isActive 变为 false 时重置，避免进入 AI 设置等子页面回来丢失。
            if isActive {
                pauseExamForDisappearanceIfNeeded()
                examRunning = false
            }
            cancelScrollTasks()
            practicePlayer.stop()
            examPlayer.stop()
            clipPlayer.stop()
        }
        .onChange(of: isActive) { _, active in
            if !active {
                // 离开本页前保存暂停中的考试进度，再清空页面状态并彻底停止音频，避免锁屏 / 控制中心残留播放组件。
                if isExam, examStarted, !examTimeUp, reviewRecord == nil {
                    pauseExamForDisappearanceIfNeeded()
                }
                cancelScrollTasks()
                resetExamState()
                practicePlayer.stop()
                examPlayer.stop()
                clipPlayer.stop()
            } else {
                restoreExamSessionIfNeeded()
                examRunning = isExamRunning
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background || phase == .inactive, isExamRunning {
                pauseExamForDisappearanceIfNeeded()
                // 让自动备份在进入后台前立即带上刚保存的暂停会话，不等待 250ms 防抖。
                let appStore = store
                DispatchQueue.main.async { appStore.saveNow() }
            }
        }
        .onChange(of: sessionStore.generation) { _, _ in
            // 备份恢复 / 重置全部数据会整体替换会话存储；丢弃本页旧状态，避免离开时把旧快照写回。
            guard isActive, isExam, reviewRecord == nil else { return }
            cancelScrollTasks()
            resetExamState()
            practicePlayer.stop()
            examPlayer.stop()
            clipPlayer.stop()
            restoreExamSessionIfNeeded()
            examRunning = isExamRunning
        }
        .onChange(of: sessionStore.externalExamRevisions[examID]) { _, _ in
            handleExternalExamSessionChange()
        }
        .onChange(of: isExamRunning) { _, running in
            if isActive { examRunning = running }
        }
    }

    // MARK: - 页面

    /// 开始栏 → 倒计时 → 评卷头部的切换只做局部过渡，避免把整张试卷的滚动与行缓存卷入动画事务。
    /// 用 ZStack 让新旧头部交叠过渡，避免 VStack 在转场期间同时保留两者导致内容下推。
    private var examModeHeader: some View {
        ZStack(alignment: .top) {
            if examTimeUp, let result = examResult {
                examReviewHeader(result)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .transition(headerTransition)
            } else if hasRestorableExamSession {
                // 刚重新激活、尚未在 onChange 中恢复暂停会话时先占位，避免闪一帧「开始考试」。
                Color.clear.frame(height: 72)
            } else if examStarted {
                ExamCountdownView(
                    initialRemaining: examInitialRemaining,
                    unanswered: max(0, (loader.paper?.totalQuestions ?? 0) - examAnswers.count),
                    onExpire: { finishExam(remaining: 0) },
                    onSubmit: { remaining in finishExam(remaining: remaining) },
                    onRestart: { startExam() },
                    isPaused: audioPauseBinding,
                    timer: examTimer
                )
                .id(examRunID)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .transition(headerTransition)
            } else {
                startExamBar
                    .transition(headerTransition)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .animation(animateHeader ? headerAnimation : nil, value: examStarted)
        .animation(animateHeader ? headerAnimation : nil, value: examTimeUp)
    }

    private func paperView(_ paper: ExamPaper) -> some View {
        let total = paper.totalQuestions
        let answered = isExam ? examAnswers.count : progress.answeredCount(examID: examID)
        let rowKey = ExamRowCache.Key(
            examID: examID,
            paperVersion: loader.paperVersion,
            filter: activeReviewFilter,
            expandedCategories: expandedCategories,
            answers: isExam ? examAnswers : (progress.answers[examID] ?? [:]),
            isExam: isExam
        )
        let allRows = rowCache.rows(for: paper, key: rowKey) {
            buildRows(paper)
        }
        let visibleRows = allRows.prefix(loadedRowLimit)
        let allQuestions = paper.orderedQuestions
        let navigable = navigableQuestions(for: paper, all: allQuestions)
        let navigableIDs = Set(navigable.map { $0.id })
        return VStack(spacing: 0) {
            if isExam {
                examModeHeader
            }

            if !allQuestions.isEmpty {
                questionNavigatorBar(
                    paper: paper,
                    questions: allQuestions,
                    navigable: navigable
                )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }

            ExamPaperScrollView(
                scrollState: scrollState,
                isScrollDisabled: showQuestionMap || isScrollJumpLocked,
                paper: paper,
                navigable: navigable,
                navigableIDs: navigableIDs,
                currentQuestionID: $currentQuestionID,
                onJumpFinished: { token in
                    finishScrollJump(token: token)
                }
            ) {
                examHeader(total: total, answered: answered)
                    .id("exam-top")
                if visibleRows.isEmpty, isExam, examTimeUp {
                    Text("没有符合条件的题目")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .id("exam-empty")
                }
                ForEach(visibleRows) { row in
                    rowView(row, paper: paper)
                        .id(row.id)
                }
                if loadedRowLimit < allRows.count {
                    HStack {
                        Spacer()
                        ProgressView()
                            .padding(.vertical, 12)
                        Spacer()
                    }
                    .id("exam-more")
                    .onAppear {
                        loadedRowLimit += 60
                    }
                }
            }
        }
        .sheet(isPresented: $showQuestionMap, onDismiss: {
            resumePendingQuestionMapJump()
        }) {
            questionMapSheet(paper: paper, questions: allQuestions)
        }
        .onChange(of: reviewFilter) { _, _ in
            let filtered = navigableQuestions(for: paper, all: paper.orderedQuestions)
            if let currentQuestionID, filtered.contains(where: { $0.id == currentQuestionID }) { return }
            guard let first = filtered.first else {
                currentQuestionID = nil
                return
            }
            jumpToQuestion(first, in: paper)
        }
    }

    // MARK: - 题号导航与答题卡

    private func analysisBinding(for questionID: String) -> Binding<Bool> {
        Binding(
            get: { expandedAnalysisKeys.contains(questionID) },
            set: { newValue in
                if newValue {
                    expandedAnalysisKeys.insert(questionID)
                } else {
                    expandedAnalysisKeys.remove(questionID)
                }
            }
        )
    }

    @discardableResult
    private func holdScrollTracking(for seconds: TimeInterval = 0.6) -> UUID {
        let state = scrollState
        state.ignoreScrollTracking = true
        let token = UUID()
        state.scrollHoldToken = token
        state.scrollHoldTask?.cancel()
        state.scrollHoldTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
            } catch {
                return
            }
            guard !Task.isCancelled, state.scrollHoldToken == token else { return }
            state.ignoreScrollTracking = false
        }
        return token
    }

    private func scrollToRow(
        _ rowID: String,
        delay: TimeInterval,
        token: UUID
    ) {
        // `.scrollPosition(id:)` 的绑定是滚动位置的状态源：只调用 proxy.scrollTo
        // 会让下一次视图更新把列表恢复到旧绑定行（通常是最顶部）。
        // 跳转时先关闭滚动以终止惯性减速，并保持到内部 ScrollViewReader 重试结束，
        // 避免重试期间用户手势被反复拉回；父视图不持有 proxy，避免弹层关闭后旧 proxy 失效。
        let state = scrollState
        isScrollJumpLocked = true
        state.scrollJumpTask?.cancel()
        state.scrollJumpTask = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: UInt64(max(0.08, delay) * 1_000_000_000))
            } catch {
                return
            }
            guard !Task.isCancelled, state.scrollHoldToken == token else { return }
            do {
                try await Task.sleep(nanoseconds: 40_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled, state.scrollHoldToken == token else { return }
            // 滚动锁保持到内部 ScrollViewReader 的重试完成，避免重试期间用户手势被反复拉回。
            state.jumpRequest = ExamScrollJumpRequest(rowID: rowID, token: token)
            do {
                try await Task.sleep(nanoseconds: 750_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled, state.scrollHoldToken == token else { return }
            isScrollJumpLocked = false
            state.scrollJumpTask = nil
        }
    }

    private func finishScrollJump(token: UUID) {
        guard scrollState.scrollHoldToken == token else { return }
        scrollState.scrollJumpTask?.cancel()
        scrollState.scrollJumpTask = nil
        isScrollJumpLocked = false
    }

    private func cancelScrollTasks() {
        let state = scrollState
        state.scrollHoldTask?.cancel()
        state.scrollHoldTask = nil
        state.scrollJumpTask?.cancel()
        state.scrollJumpTask = nil
        state.scrollRetryTask?.cancel()
        state.scrollRetryTask = nil
        state.jumpRequest = nil
        state.ignoreScrollTracking = false
        pendingQuestionMapRowID = nil
        isScrollJumpLocked = false
    }

    private func questionAnchor(for question: ExamQuestion, in paper: ExamPaper) -> ExamQuestionLocation? {
        paper.locationByQuestionID[question.id]
    }

    private func navigableQuestions(for paper: ExamPaper, all questions: [ExamQuestion]) -> [ExamQuestion] {
        guard let filter = activeReviewFilter, filter != .all else { return questions }
        return questions.filter { matchesReviewFilter($0, filter: filter) }
    }

    private func startScrollJump(to rowID: String, delay: TimeInterval) {
        let token = holdScrollTracking(for: 1.0)
        scrollToRow(rowID, delay: delay, token: token)
    }

    private func resumePendingQuestionMapJump() {
        guard let rowID = pendingQuestionMapRowID else { return }
        pendingQuestionMapRowID = nil
        startScrollJump(to: rowID, delay: 0.05)
    }

    private func jumpToQuestion(
        _ question: ExamQuestion,
        in paper: ExamPaper,
        dismissSheet: Bool = false
    ) {
        guard let anchor = questionAnchor(for: question, in: paper) else { return }
        let previousID = currentQuestionID

        if !expandedCategories.contains(anchor.category) {
            expandedCategories.insert(anchor.category)
        }
        if let filter = activeReviewFilter, filter != .all, !matchesReviewFilter(question, filter: filter) {
            reviewFilter = .all
        }
        // 练习模式切题：收起上一题解析；跨材料时同时收起上一材料的原文 / 译文。
        if !isExam, let previousID, previousID != question.id {
            expandedAnalysisKeys.remove(previousID)
            if let previousAnchor = paper.locationByQuestionID[previousID],
               previousAnchor.materialID != anchor.materialID,
               let previousMaterialID = previousAnchor.materialID {
                expandedTextKeys = Set(expandedTextKeys.filter { !$0.hasPrefix("\(previousMaterialID):") })
            }
        }

        currentQuestionID = question.id
        let rows = buildRows(paper)
        if let rowIndex = rows.firstIndex(where: { $0.id == anchor.rowID }) {
            let needed = min(rows.count, rowIndex + 24)
            if loadedRowLimit < needed {
                loadedRowLimit = needed
            }
        } else {
            loadedRowLimit = max(loadedRowLimit, 300)
        }
        // 点击答题卡时等弹层完全收起后再滚动：弹层打开期间列表已停止惯性滚动，
        // 若此时抢跑，滚动视图仍在动画 / 减速中会把跳转目标覆盖回去。
        if dismissSheet {
            pendingQuestionMapRowID = anchor.rowID
            showQuestionMap = false
            return
        }
        startScrollJump(to: anchor.rowID, delay: 0.05)
    }

    private func moveQuestion(
        step: Int,
        in paper: ExamPaper,
        navigable: [ExamQuestion]
    ) {
        guard !navigable.isEmpty else { return }
        let currentIndex = currentQuestionID.flatMap { id in
            navigable.firstIndex(where: { $0.id == id })
        }
        let target: ExamQuestion?
        if let currentIndex {
            let newIndex = currentIndex + step
            guard navigable.indices.contains(newIndex) else { return }
            target = navigable[newIndex]
        } else if step > 0 {
            target = navigable.first
        } else {
            target = navigable.last
        }
        if let target {
            jumpToQuestion(target, in: paper)
        }
    }

    private func questionNavigatorBar(
        paper: ExamPaper,
        questions: [ExamQuestion],
        navigable: [ExamQuestion]
    ) -> some View {
        let currentIndex = currentQuestionID.flatMap { id in
            navigable.firstIndex(where: { $0.id == id })
        }
        let displayQuestion = currentQuestionID.flatMap { id in
            questions.first(where: { $0.id == id })
        } ?? navigable.first
        let canPrevious = currentIndex.map { $0 > 0 } ?? false
        let canNext: Bool = {
            guard !navigable.isEmpty else { return false }
            if let currentIndex { return currentIndex < navigable.count - 1 }
            return true
        }()

        return HStack(spacing: 8) {
            Button {
                moveQuestion(step: -1, in: paper, navigable: navigable)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.softFill))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canPrevious)
            .opacity(canPrevious ? 1 : 0.35)
            .accessibilityLabel("上一题")

            Button {
                showQuestionMap = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 13, weight: .semibold))
                    if let displayQuestion {
                        Text("第 \(displayQuestion.number) 题")
                            .font(.system(size: 14, weight: .semibold))
                            .monospacedDigit()
                        Text("/ \(questions.count) 题")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    } else {
                        Text("答题卡")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .foregroundColor(.primary)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.softFill))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("打开答题卡")

            Button {
                moveQuestion(step: 1, in: paper, navigable: navigable)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.softFill))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canNext)
            .opacity(canNext ? 1 : 0.35)
            .accessibilityLabel("下一题")
        }
    }

    private func selectedAnswer(for question: ExamQuestion) -> Int? {
        isExam ? examAnswers[question.id] : progress.answer(examID: examID, questionID: question.id)
    }

    private func questionMapStatus(for question: ExamQuestion) -> ExamQuestionMapStatus {
        guard let selected = selectedAnswer(for: question) else { return .unanswered }
        if isExam, !examTimeUp { return .answered }
        let correct = Int(question.block.rightAnswer ?? "") ?? -1
        return selected == correct ? .correct : .wrong
    }

    private func questionMapSheet(
        paper: ExamPaper,
        questions: [ExamQuestion]
    ) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 5)
        let showAnswers = !isExam || examTimeUp
        let answeredCount = questions.filter { selectedAnswer(for: $0) != nil }.count
        let categoryQuestions = Dictionary(grouping: questions, by: \.category)
        let wrongEntries = store.state.wrongBook ?? []
        let favoriteEntryIDs = Set(wrongEntries.filter { $0.isFavorite ?? false }.map(\.id))
        let wrongBookEntryIDs = Set(wrongEntries.filter { $0.source != "收藏" }.map(\.id))
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        questionMapLegendItem(title: "未答", color: nil)
                        if showAnswers {
                            questionMapLegendItem(title: "正确", color: Color.doneGreen)
                            questionMapLegendItem(title: "错误", color: Color.brandAccent)
                        } else {
                            questionMapLegendItem(title: "已答", color: Color.optionSelected)
                        }
                        Spacer(minLength: 0)
                        Text("\(answeredCount)/\(questions.count)")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 2)

                    ForEach(ExamCategory.allCases) { category in
                        let categoryItems = categoryQuestions[category] ?? []
                        if !categoryItems.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 6) {
                                    Image(systemName: category.icon)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(.brandAccent)
                                    Text(category.title)
                                        .font(.system(size: 15, weight: .semibold))
                                    Spacer(minLength: 0)
                                    Text("\(categoryItems.filter { selectedAnswer(for: $0) != nil }.count)/\(categoryItems.count)")
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                        .monospacedDigit()
                                }
                                LazyVGrid(columns: columns, spacing: 10) {
                                    ForEach(categoryItems) { question in
                                        questionMapCell(
                                            question,
                                            in: paper,
                                            favoriteEntryIDs: favoriteEntryIDs,
                                            wrongBookEntryIDs: wrongBookEntryIDs
                                        )
                                    }
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
                        }
                    }

                    Text("星标为已收藏，书签为已加入错题本")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 2)
                }
                .padding(16)
            }
            .background(AppBackground())
            .navigationTitle("答题卡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { showQuestionMap = false }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func questionMapLegendItem(title: String, color: Color?) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color?.opacity(0.22) ?? Color.softFill)
                .frame(width: 9, height: 9)
                .overlay(Circle().stroke(color ?? Color.primary.opacity(0.18), lineWidth: 1))
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
    }

    private func questionMapCell(
        _ question: ExamQuestion,
        in paper: ExamPaper,
        favoriteEntryIDs: Set<String>,
        wrongBookEntryIDs: Set<String>
    ) -> some View {
        let status = questionMapStatus(for: question)
        let entryID = "exam:\(examID):\(question.id)"
        let isFavorite = favoriteEntryIDs.contains(entryID)
        let isInWrongBook = wrongBookEntryIDs.contains(entryID)
        let isCurrent = currentQuestionID == question.id
        let foreground: Color
        let background: Color
        switch status {
        case .unanswered:
            foreground = .secondary
            background = Color.softFill
        case .answered:
            foreground = .optionSelected
            background = Color.optionSelected.opacity(0.16)
        case .correct:
            foreground = .doneGreen
            background = Color.doneGreen.opacity(0.16)
        case .wrong:
            foreground = .brandAccent
            background = Color.brandAccent.opacity(0.16)
        }
        return Button {
            jumpToQuestion(question, in: paper, dismissSheet: true)
        } label: {
            Text("\(question.number)")
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(foreground)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(background))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(
                            isCurrent ? Color.primary.opacity(0.55) : Color.primary.opacity(0.06),
                            lineWidth: isCurrent ? 1.5 : 0.5
                        )
                )
                .overlay(alignment: .topTrailing) {
                    if isFavorite || isInWrongBook {
                        HStack(spacing: 1) {
                            if isFavorite {
                                Image(systemName: "star.fill")
                                    .foregroundColor(.brandAccent)
                            }
                            if isInWrongBook {
                                Image(systemName: "bookmark.fill")
                                    .foregroundColor(.optionSelected)
                            }
                        }
                        .font(.system(size: 7, weight: .bold))
                        .padding(3)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("第 \(question.number) 题")
        .accessibilityValue(
            questionMapAccessibilityValue(
                status: status,
                isCurrent: isCurrent,
                isFavorite: isFavorite,
                isInWrongBook: isInWrongBook
            )
        )
    }

    private func questionMapAccessibilityValue(
        status: ExamQuestionMapStatus,
        isCurrent: Bool,
        isFavorite: Bool,
        isInWrongBook: Bool
    ) -> String {
        var parts: [String] = []
        switch status {
        case .unanswered: parts.append("未答")
        case .answered: parts.append("已答")
        case .correct: parts.append("答对")
        case .wrong: parts.append("答错")
        }
        if isCurrent { parts.append("当前题") }
        if isFavorite { parts.append("已收藏") }
        if isInWrongBook { parts.append("已加入错题本") }
        return parts.joined(separator: "，")
    }

    private var startExamBar: some View {
        Button {
            startExam()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "timer")
                    .font(.system(size: 18, weight: .semibold))
                Text("开始考试（\(examDurationLabel)）")
                    .font(.system(size: 16, weight: .semibold))
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
        }
        .buttonStyle(PressableButtonStyle())
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var examDurationLabel: String {
        let m = Int(examDurationSeconds) / 60
        return "\(m) 分钟"
    }

    private func startExam() {
        examAnswers = [:]
        examInitialRemaining = max(1, Int(examDurationSeconds))
        examTimer.remaining = examInitialRemaining
        examRunID = UUID()
        examTimeUp = false
        examPaused = false
        examWasPlaying = false
        examResult = nil
        reviewFilter = .all
        expandedTextKeys = []
        expandedAnalysisKeys = []
        animateHeader = true
        examStarted = true
        examPlayer.stop()
        loadedRowLimit = max(loadedRowLimit, 120)
        saveExamSession()
    }

    /// 清空页面内存中的考试作答状态（离开本页时调用；磁盘上的暂停会话由 ExamSessionStore 保留）。
    private func resetExamState() {
        examAnswers = [:]
        animateHeader = false
        examStarted = false
        examPaused = false
        examTimeUp = false
        examWasPlaying = false
        examResult = nil
        reviewFilter = .all
        expandedTextKeys = []
        expandedAnalysisKeys = []
        expandedCategories = []
        currentQuestionID = nil
        showQuestionMap = false
        pendingQuestionMapRowID = nil
        examTimer.remaining = 0
        cancelScrollTasks()
        scrollState.scrolledRowID = nil
        scrollState.scrollHoldToken = UUID()
    }

    private func clampedExamRemaining(_ value: Int) -> Int {
        min(max(0, Int(examDurationSeconds)), max(0, value))
    }

    /// 离开 / 退到后台 / 暂时消失时把进行中的考试转为可恢复的暂停状态，并同步当前剩余时间。
    private func pauseExamForDisappearanceIfNeeded() {
        guard isExam, reviewRecord == nil, examStarted, !examTimeUp else { return }
        let remaining = clampedExamRemaining(examTimer.remaining)
        if remaining > 0 {
            examInitialRemaining = remaining
        }
        if isExamRunning {
            examPaused = true
        }
        saveExamSession()
    }

    /// 保存当前考试为暂停会话；交卷 / 时间到 / 离开后重新开始会清理或覆盖它。
    private func saveExamSession() {
        guard isExam, reviewRecord == nil, examStarted, !examTimeUp else { return }
        let remaining = clampedExamRemaining(examTimer.remaining)
        guard remaining > 0 else {
            sessionStore.remove(examID: examID)
            return
        }
        let snapshot = ExamSessionSnapshot(
            answers: examAnswers,
            remainingSeconds: remaining,
            currentQuestionID: currentQuestionID,
            scrollRowID: scrollState.scrolledRowID,
            expandedCategories: expandedCategories.map(\.rawValue).sorted()
        )
        sessionStore.save(examID: examID, snapshot: snapshot)
    }

    /// iCloud 合并结果更新了当前试卷的会话：活动页按运行状态收敛，避免离开时用旧内存快照覆盖远端进度。
    private func handleExternalExamSessionChange() {
        guard isActive, isExam, reviewRecord == nil, !examTimeUp else { return }
        let remote = sessionStore.session(for: examID)
        if isExamRunning {
            // 正在本机作答：不打断当前页，只并入远端新增作答；同题冲突保留本机选择。
            guard let remote else { return }
            var merged = remote.answers
            for (questionID, option) in examAnswers {
                merged[questionID] = option
            }
            if merged != examAnswers {
                examAnswers = merged
            }
            return
        }
        if !examStarted {
            restoreExamSessionIfNeeded()
            examRunning = isExamRunning
            return
        }
        // 暂停态收到远端更新（或远端已交卷删除会话）：丢弃旧页面状态并按最新会话重建。
        cancelScrollTasks()
        resetExamState()
        restoreExamSessionIfNeeded()
        examRunning = isExamRunning
    }

    /// 重新进入考试时恢复上次暂停的会话：答案、剩余时间、当前题、滚动位置与展开板块。
    private func restoreExamSessionIfNeeded() {
        guard isActive, isExam, reviewRecord == nil, !examStarted else { return }
        guard let saved = sessionStore.session(for: examID) else { return }
        let duration = max(1, Int(examDurationSeconds))
        let remaining = min(duration, saved.remainingSeconds)
        guard remaining > 0 else {
            sessionStore.remove(examID: examID)
            return
        }
        examAnswers = saved.answers
        examInitialRemaining = remaining
        examTimer.remaining = remaining
        examRunID = UUID()
        animateHeader = false
        examStarted = true
        examPaused = true
        examTimeUp = false
        examWasPlaying = false
        examResult = nil
        reviewFilter = .all
        expandedCategories = Set(saved.expandedCategories.compactMap { ExamCategory(rawValue: $0) })
        expandedTextKeys = []
        expandedAnalysisKeys = []
        currentQuestionID = saved.currentQuestionID
        scrollState.scrolledRowID = saved.scrollRowID
        scrollState.scrollHoldToken = UUID()
        scrollState.ignoreScrollTracking = false
        loadedRowLimit = max(loadedRowLimit, 300)
        examPlayer.stop()
    }

    /// 交卷或时间到：锁定答案、记录成绩并立即进入评卷模式。
    private func finishExam(remaining: Int) {
        guard !examTimeUp else { return }
        sessionStore.remove(examID: examID)
        examTimer.remaining = 0
        animateHeader = true
        examTimeUp = true
        examPaused = false
        examWasPlaying = false
        examPlayer.stop()
        clipPlayer.stop()
        var wrongCount = 0
        var correctCount = 0
        var answeredCount = 0
        var totalCount = 0
        var catStats: [String: ExamCategoryStat] = [:]
        if let paper = loader.paper {
            for section in paper.outline {
                for item in section.items {
                    guard case .question(let q) = item else { continue }
                    totalCount += 1
                    let key = q.category.rawValue
                    var stat = catStats[key] ?? ExamCategoryStat(correct: 0, answered: 0, total: 0)
                    stat.total += 1
                    guard let selected = examAnswers[q.id] else {
                        catStats[key] = stat
                        continue
                    }
                    answeredCount += 1
                    stat.answered += 1
                    let correct = Int(q.block.rightAnswer ?? "") ?? -1
                    if selected == correct {
                        correctCount += 1
                        stat.correct += 1
                    } else {
                        wrongCount += 1
                    }
                    catStats[key] = stat
                }
            }
            // 用倒计时子视图交回的剩余时间反推实际用时：暂停期间不倒计时，也不计入用时
            let elapsed = Int(examDurationSeconds) - remaining
            let record = ExamRecord(
                id: UUID().uuidString,
                examID: examID,
                examKey: exam.key,
                examTitle: exam.title,
                examTag: exam.tag,
                finishedAt: Date(),
                elapsedSeconds: max(0, elapsed),
                correct: correctCount,
                answered: answeredCount,
                total: totalCount,
                categoryStats: catStats,
                answers: examAnswers
            )
            examResult = record
            store.addExamRecord(record)
        }
        reviewFilter = .all
        expandedCategories = []
        expandedAnalysisKeys = []
        loadedRowLimit = max(loadedRowLimit, 300)
        if wrongCount > 0 {
            store.toast = "已交卷，得分 \(correctCount)/\(totalCount)，答错 \(wrongCount) 题"
        } else {
            store.toast = "已交卷，得分 \(correctCount)/\(totalCount)"
        }
    }

    private func textBinding(key: String) -> Binding<Bool> {
        Binding(
            get: { expandedTextKeys.contains(key) },
            set: { value in
                if value { expandedTextKeys.insert(key) } else { expandedTextKeys.remove(key) }
            }
        )
    }

    private var audioPauseBinding: Binding<Bool> {
        Binding(
            get: { examPaused },
            set: { newValue in
                examPaused = newValue
                if newValue {
                    let remaining = clampedExamRemaining(examTimer.remaining)
                    if remaining > 0 { examInitialRemaining = remaining }
                    if examPlayer.isPlaying {
                        examWasPlaying = true
                        examPlayer.pause()
                    }
                    saveExamSession()
                    // 立即刷新自动备份，避免暂停后马上退出应用时备份还没跟上。
                    let appStore = store
                    DispatchQueue.main.async { appStore.saveNow() }
                } else if examWasPlaying {
                    examPlayer.play()
                    examWasPlaying = false
                }
            }
        )
    }

    /// 当前是否处于交卷后的评卷模式。
    private var activeReviewFilter: ExamReviewFilter? {
        guard isExam, examTimeUp else { return nil }
        return reviewFilter
    }

    private func matchesReviewFilter(_ question: ExamQuestion, filter: ExamReviewFilter?) -> Bool {
        guard let filter, filter != .all else { return true }
        let selected = examAnswers[question.id]
        let correct = Int(question.block.rightAnswer ?? "") ?? -1
        switch filter {
        case .all:
            return true
        case .correct:
            return selected == correct
        case .wrong:
            return selected != nil && selected != correct
        case .unanswered:
            return selected == nil
        }
    }

    /// 把展开后的所有内容拍平为单一列表，让 LazyVStack 能真正按行懒加载。
    /// 评卷模式下按全部 / 错题 / 未答 / 正确筛选题目，并跳过没有命中题目的板块与材料。
    private func buildRows(_ paper: ExamPaper) -> [ExamRow] {
        var rows: [ExamRow] = []
        let outline = paper.outline
        let filter = activeReviewFilter
        for category in ExamCategory.allCases {
            let catSections = outline.filter { $0.category == category }
            guard !catSections.isEmpty else { continue }
            var categoryBody: [ExamRow] = []
            var matchedQuestions = 0
            for section in catSections {
                var sectionRows: [ExamRow] = []
                if category == .listening {
                    // 听力：原文/译文与所属全部题目合并为一张卡片，一份原文只展开一次、多题共享。
                    var listeningGroup: (material: ExamMaterial, questions: [ExamQuestion])? = nil
                    func flushListeningGroup() {
                        guard let group = listeningGroup, !group.questions.isEmpty else {
                            listeningGroup = nil
                            return
                        }
                        sectionRows.append(.listeningGroup(group.material, group.questions))
                        listeningGroup = nil
                    }
                    for item in section.items {
                        switch item {
                        case .material(let material):
                            flushListeningGroup()
                            listeningGroup = (material, [])
                        case .question(let question):
                            guard matchesReviewFilter(question, filter: filter) else { continue }
                            matchedQuestions += 1
                            if var group = listeningGroup {
                                group.questions.append(question)
                                listeningGroup = group
                            } else {
                                let selected = isExam ? examAnswers[question.id] : progress.answer(examID: examID, questionID: question.id)
                                let correct = Int(question.block.rightAnswer ?? "") ?? -1
                                sectionRows.append(.question(question, selected: selected, correct: correct, text: paper.texts[question.id], material: nil))
                            }
                        }
                    }
                    flushListeningGroup()
                } else {
                    var currentMaterial: String? = nil
                    var pendingMaterial: ExamMaterial? = nil
                    for item in section.items {
                        switch item {
                        case .material(let material):
                            let text = paper.texts[material.id]
                            currentMaterial = [text?.plainTitle, text?.plainSubtitle]
                                .compactMap { $0 }.filter { !$0.isEmpty }
                                .joined(separator: "\n")
                            pendingMaterial = material
                        case .question(let question):
                            guard matchesReviewFilter(question, filter: filter) else { continue }
                            matchedQuestions += 1
                            if let material = pendingMaterial {
                                sectionRows.append(.material(material))
                                pendingMaterial = nil
                            }
                            let selected = isExam ? examAnswers[question.id] : progress.answer(examID: examID, questionID: question.id)
                            let correct = Int(question.block.rightAnswer ?? "") ?? -1
                            sectionRows.append(.question(question, selected: selected, correct: correct, text: paper.texts[question.id], material: currentMaterial))
                        }
                    }
                }
                if !sectionRows.isEmpty {
                    if !section.title.isEmpty {
                        categoryBody.append(.sectionTitle(id: section.id, title: section.titleMarkup))
                    }
                    categoryBody.append(contentsOf: sectionRows)
                }
            }
            if filter != nil, matchedQuestions == 0 { continue }
            let stat = categoryStats(catSections, category: category)
            rows.append(.header(category, answered: stat.answered, total: stat.total))
            guard expandedCategories.contains(category) else { continue }
            if category == .listening {
                rows.append(.audio)
            }
            rows.append(contentsOf: categoryBody)
        }
        return rows
    }

    @ViewBuilder
    private func rowView(_ row: ExamRow, paper: ExamPaper) -> some View {
        switch row {
        case .header(let category, let answered, let total):
            categoryHeader(category: category, answered: answered, total: total)
        case .sectionTitle(_, let markup):
            Text(examAttributedText(markup))
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        case .audio:
            ExamAudioCardView(
                exam: exam,
                audioEntry: ExamStore.shared.audio(for: exam),
                cache: audioCache,
                player: player,
                onPlayPause: { handlePlayPause() }
            )
        case .material(let material):
            ExamMaterialCard(
                material: material,
                text: paper.texts[material.id],
                allowsTranslation: !isExam || examTimeUp,
                showScript: textBinding(key: "\(material.id):script"),
                showTranslation: textBinding(key: "\(material.id):translation")
            )
        case .listeningGroup(let material, let questions):
            ExamListeningGroupCard(
                exam: exam,
                paper: paper,
                material: material,
                questions: questions,
                isExam: isExam,
                examFinished: examTimeUp,
                locked: isExam && (!examStarted || examTimeUp || examPaused),
                selectedFor: { qid in isExam ? examAnswers[qid] : progress.answer(examID: examID, questionID: qid) },
                analysisExpanded: { qid in analysisBinding(for: qid) },
                onChoose: { index, question in choose(index, for: question) },
                showScript: textBinding(key: "\(material.id):script"),
                showTranslation: textBinding(key: "\(material.id):translation"),
                clipCache: clipCache,
                clipPlayer: clipPlayer,
                onWillPlayClip: { player.pause() }
            )
        case .question(let question, let selected, let correct, let text, let material):
            ExamQuestionCard(
                exam: exam,
                paper: paper,
                question: question,
                selected: selected,
                correct: correct,
                text: text,
                material: material,
                isExam: isExam,
                examFinished: examTimeUp,
                locked: isExam && (!examStarted || examTimeUp || examPaused),
                analysisExpanded: analysisBinding(for: question.id),
                onChoose: { index in choose(index, for: question) }
            )
        }
    }

    private func categoryHeader(category: ExamCategory, answered: Int, total: Int) -> some View {
        let isExpanded = expandedCategories.contains(category)
        return Button {
            withAnimation(motionAllowed ? MotionSpec.state : nil) {
                if isExpanded {
                    expandedCategories.remove(category)
                } else {
                    expandedCategories.insert(category)
                }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: category.icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(isExpanded ? .brandAccent : .secondary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(isExpanded ? Color.brandAccent.opacity(0.14) : Color.softFill))
                VStack(alignment: .leading, spacing: 4) {
                    Text(category.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.primary)
                    Text("\(answered) / \(total) 题")
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .padding(16)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
        }
        .buttonStyle(.plain)
    }

    private func choose(_ index: Int, for question: ExamQuestion) {
        currentQuestionID = question.id
        if isExam {
            guard examStarted, !examTimeUp, !examPaused else { return }
            withAnimation(motionAllowed ? MotionSpec.quick : nil) {
                examAnswers[question.id] = index
            }
            saveExamSession()
            return
        }
        let correct = Int(question.block.rightAnswer ?? "") ?? -1
        // 已答对则锁定；答错允许重新选择（可能只是误触），以最新选择覆盖记录。
        if let existing = progress.answer(examID: examID, questionID: question.id), existing == correct { return }
        if index == correct {
            ToolHaptic.success()
        } else {
            ToolHaptic.warning()
        }
        withAnimation(motionAllowed ? MotionSpec.quick : nil) {
            progress.setAnswer(examID: examID, questionID: question.id, option: index)
        }
    }

    private func examHeader(total: Int, answered: Int) -> some View {
        let remaining = max(0, total - answered)
        let showsRemaining = isExam && examResult == nil
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(exam.title)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.primary)
                Text("JLPT \(exam.tag ?? "")")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.brandAccent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule(style: .continuous).fill(Color.brandAccent.opacity(0.12)))
                Spacer(minLength: 0)
                Text(showsRemaining ? "已答 \(answered) / \(total) · 剩 \(remaining) 题" : "已答 \(answered) / \(total)")
                    .font(.system(size: 14, weight: .medium))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if !isExam {
                ProgressView(value: total > 0 ? Double(answered) / Double(total) : 0)
                    .tint(.brandAccent)
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 4)
    }

    private func examReviewHeader(_ record: ExamRecord) -> some View {
        let wrong = max(0, record.answered - record.correct)
        let unanswered = max(0, record.total - record.answered)
        return VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("评卷结果")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(record.score)")
                            .font(.system(size: 30, weight: .bold))
                            .monospacedDigit()
                            .foregroundColor(.primary)
                        Text("分")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 4) {
                    Text("答对 \(record.correct) / \(record.total)")
                        .font(.system(size: 14, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(.primary)
                    Text("用时 \(examTimeText(TimeInterval(record.elapsedSeconds)))")
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                }
            }
            HStack(spacing: 8) {
                reviewStat(title: "正确", count: record.correct, color: .doneGreen)
                reviewStat(title: "错误", count: wrong, color: .brandAccent)
                reviewStat(title: "未答", count: unanswered, color: .secondary)
            }
            Picker("题目筛选", selection: $reviewFilter) {
                ForEach(ExamReviewFilter.allCases) { filter in
                    Text(reviewFilterTitle(filter, record: record)).tag(filter)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
    }

    private func reviewStat(title: String, count: Int, color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(count)")
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(color)
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.softFill))
    }

    private func reviewFilterTitle(_ filter: ExamReviewFilter, record: ExamRecord) -> String {
        switch filter {
        case .all: return "全部 \(record.total)"
        case .wrong: return "错题 \(max(0, record.answered - record.correct))"
        case .unanswered: return "未答 \(max(0, record.total - record.answered))"
        case .correct: return "正确 \(record.correct)"
        }
    }

    private func categoryStats(_ sections: [ExamOutlineSection], category: ExamCategory) -> (answered: Int, total: Int) {
        var total = 0
        var answered = 0
        for section in sections where section.category == category {
            for item in section.items {
                if case .question(let q) = item {
                    total += 1
                    let hasAnswer = isExam ? (examAnswers[q.id] != nil) : (progress.answer(examID: examID, questionID: q.id) != nil)
                    if hasAnswer { answered += 1 }
                }
            }
        }
        return (answered, total)
    }

    private var loadingView: some View {
        VStack(spacing: 12) {
            Group {
                if loader.progress > 0 {
                    ProgressView(value: loader.progress)
                } else {
                    ProgressView()
                }
            }
            .progressViewStyle(.linear)
            .tint(.brandAccent)
            .frame(maxWidth: 240)

            Text(loader.progress > 0 ? "正在加载试卷… \(Int((loader.progress * 100).rounded()))%" : "正在加载试卷…")
                .font(.system(size: 15))
                .monospacedDigit()
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var errorView: some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 30))
                .foregroundColor(.secondary)
            Text(loader.errorText ?? "加载失败")
                .font(.system(size: 15))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button("重试") {
                loader.load(exam: exam)
            }
            .buttonStyle(.bordered)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 播放

    private func handlePlayPause() {
        guard let entry = ExamStore.shared.audio(for: exam), let url = URL(string: entry.url) else { return }
        if let local = audioCache.localURL(for: examID) {
            if player.examID == examID {
                player.toggle()
            } else {
                player.load(examID: examID, url: local)
                player.play()
            }
            return
        }
        ToolHaptic.tap()
        audioCache.ensureLocal(examID: examID, url: url, expectedBytes: Int64(entry.bytes ?? 0)) { result in
            guard case .success(let local) = result else { return }
            if player.examID != examID {
                player.load(examID: examID, url: local)
            }
            player.play()
        }
    }

}

// MARK: - 听力播放器卡片

private struct ExamAudioCardView: View {
    let exam: ExamIndexEntry
    let audioEntry: ExamAudioEntry?
    @ObservedObject var cache: ExamAudioCache
    @ObservedObject var player: ExamAudioPlayer
    let onPlayPause: () -> Void

    @State private var scrubTime: TimeInterval?

    private var examID: String { exam.examID ?? "" }

    var body: some View {
        let local = cache.hasLocal(examID)
        let isDownloading = cache.downloading.contains(examID)
        let progressValue = cache.progress[examID] ?? 0
        let isCurrent = player.examID == examID
        let failed = cache.failed.contains(examID) && !local
        let displayTime = scrubTime ?? (isCurrent ? player.currentTime : 0)
        return VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button(action: onPlayPause) {
                    ZStack {
                        Circle()
                            .fill(Color.accentFill)
                            .frame(width: 44, height: 44)
                        if isDownloading {
                            ProgressView()
                                .progressViewStyle(.circular)
                                .tint(.white)
                        } else {
                            Image(systemName: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(.white)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(audioEntry == nil || isDownloading)
                .accessibilityLabel(isCurrent && player.isPlaying ? "暂停" : "播放")

                VStack(alignment: .leading, spacing: 4) {
                    Text(statusTitle(local: local, isDownloading: isDownloading, progressValue: progressValue))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(examTimeText(displayTime) + " / " + examTimeText(isCurrent ? player.duration : 0))
                        .font(.system(size: 15))
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
                if isCurrent && player.duration > 0 {
                    rateMenu
                }
            }
            if isDownloading {
                ProgressView(value: progressValue)
                    .tint(.brandAccent)
            }
            if isCurrent && player.duration > 0 {
                // 拖动期间只更新本地预览值，松手才真正 seek 一次，避免每帧重定位解码器造成卡顿。
                Slider(
                    value: Binding(
                        get: { scrubTime ?? min(player.currentTime, max(player.duration, 0.1)) },
                        set: { scrubTime = $0 }
                    ),
                    in: 0...max(player.duration, 0.1),
                    onEditingChanged: { editing in
                        if editing {
                            scrubTime = min(player.currentTime, max(player.duration, 0.1))
                        } else {
                            if let target = scrubTime { player.seek(to: target) }
                            scrubTime = nil
                        }
                    }
                )
                .tint(.brandAccent)
                HStack {
                    Button {
                        player.skip(-15)
                    } label: {
                        Image(systemName: "gobackward.15")
                            .font(.system(size: 18))
                            .foregroundColor(.primary)
                            .frame(width: 40, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("后退 15 秒")
                    Spacer()
                    Button {
                        player.skip(15)
                    } label: {
                        Image(systemName: "goforward.15")
                            .font(.system(size: 18))
                            .foregroundColor(.primary)
                            .frame(width: 40, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("前进 15 秒")
                }
            }
            if failed {
                Text("下载失败，点击播放按钮重试")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.card))
    }

    private func statusTitle(local: Bool, isDownloading: Bool, progressValue: Double) -> String {
        if isDownloading {
            return "正在下载听力 \(Int((progressValue * 100).rounded()))%"
        }
        if local { return "真题听力" }
        return "真题听力 · 点击下载播放"
    }

    private var rateMenu: some View {
        Menu {
            ForEach([0.75, 1.0, 1.25, 1.5], id: \.self) { value in
                Button {
                    player.setRate(Float(value))
                } label: {
                    if abs(Double(player.rate) - value) < 0.01 {
                        Label(examRateText(value), systemImage: "checkmark")
                    } else {
                        Text(examRateText(value))
                    }
                }
            }
        } label: {
            Text(examRateText(Double(player.rate)))
                .font(.system(size: 14, weight: .medium))
                .monospacedDigit()
                .foregroundColor(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Capsule(style: .continuous).fill(Color.softFill))
        }
        .accessibilityLabel("播放速度")
    }
}

// MARK: - 材料卡片（阅读文章 / 听力原文）

private struct ExamMaterialCard: View {
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let material: ExamMaterial
    let text: ExamBlockText?
    /// 考试进行中不显示阅读译文，交卷后的评卷模式再开放。
    let allowsTranslation: Bool
    @Binding var showScript: Bool
    @Binding var showTranslation: Bool

    var body: some View {
        let isListening = material.category == .listening
        let title = text?.plainTitle ?? ""
        let script = text?.plainSubtitle ?? ""
        let translation = text?.plainTranslation ?? ""
        let attributedTitle = text?.attributedPlainTitle ?? AttributedString(title)
        let attributedScript = text?.attributedPlainSubtitle ?? AttributedString(script)
        let passage = isListening ? attributedTitle : (title.isEmpty ? attributedScript : attributedTitle)
        let pictureID = material.block.imageId ?? ""
        return VStack(alignment: .leading, spacing: 12) {
            if isListening {
                HStack(spacing: 12) {
                    Spacer(minLength: 0)
                    if !script.isEmpty {
                        Button(showScript ? "收起原文" : "查看原文") {
                            withAnimation(appAnimationsEnabled && !reduceMotion ? MotionSpec.quick : nil) {
                                showScript.toggle()
                            }
                        }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.secondary)
                        .buttonStyle(.plain)
                    }
                }
                if showScript && !script.isEmpty {
                    Text(attributedScript)
                        .font(.system(size: 15))
                        .lineSpacing(4)
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(appAnimationsEnabled ? .opacity : .identity)
                }
            } else if !passage.characters.isEmpty {
                Text(passage)
                    .font(.system(size: 16))
                    .lineSpacing(4)
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !pictureID.isEmpty, ExamPictureStore.shared.hasPicture(for: pictureID) {
                ExamPictureView(imageId: pictureID)
            }
            if allowsTranslation, !translation.isEmpty {
                Button(showTranslation ? "收起译文" : "查看译文") {
                    withAnimation(appAnimationsEnabled && !reduceMotion ? MotionSpec.quick : nil) {
                        showTranslation.toggle()
                    }
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.secondary)
                .buttonStyle(.plain)
                if showTranslation {
                    Text(translation)
                        .font(.system(size: 15))
                        .lineSpacing(4)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(appAnimationsEnabled ? .opacity : .identity)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }
}

// MARK: - 听力材料 + 所属题目（合并为同一卡片）

/// 听力题的原文 / 译文与所属全部题目放在同一张卡片：原文只展开一次，多道题共享同一份上下文。
private struct ExamListeningGroupCard: View {
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let exam: ExamIndexEntry
    let paper: ExamPaper
    let material: ExamMaterial
    let questions: [ExamQuestion]
    let isExam: Bool
    let examFinished: Bool
    let locked: Bool
    let selectedFor: (String) -> Int?
    let analysisExpanded: (String) -> Binding<Bool>
    let onChoose: (Int, ExamQuestion) -> Void
    @Binding var showScript: Bool
    @Binding var showTranslation: Bool
    let clipCache: ExamClipCache
    @ObservedObject var clipPlayer: ExamAudioPlayer
    let onWillPlayClip: () -> Void

    private var script: String { paper.texts[material.id]?.plainSubtitle ?? "" }
    private var translation: String { paper.texts[material.id]?.plainTranslation ?? "" }
    private var materialContext: String {
        [script, paper.texts[material.id]?.plainTitle ?? ""]
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 逐题片段播放器（播放本题 + 逐句高亮原文 / 点句跳转）
            ExamClipPlayerView(
                exam: exam,
                materialID: material.id,
                subtitleHTML: material.block.subtitle ?? "",
                clipCache: clipCache,
                player: clipPlayer,
                onWillPlay: onWillPlayClip,
                allowsScript: !isExam || examFinished,
                showScript: $showScript
            )
            if let pictureID = material.block.imageId, !pictureID.isEmpty,
               ExamPictureStore.shared.hasPicture(for: pictureID) {
                ExamPictureView(imageId: pictureID)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            // 考试进行中不提供听力原文与译文，交卷后的评卷模式再开放。
            if (!isExam || examFinished), !translation.isEmpty {
                HStack(spacing: 16) {
                    Spacer(minLength: 0)
                    Button(showTranslation ? "收起译文" : "查看译文") {
                        withAnimation(appAnimationsEnabled && !reduceMotion ? MotionSpec.quick : nil) {
                            showTranslation.toggle()
                        }
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, showTranslation ? 8 : 0)
                if showTranslation {
                    Text(translation)
                        .font(.system(size: 14))
                        .lineSpacing(4)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16)
                        .transition(appAnimationsEnabled ? .opacity : .identity)
                        .padding(.bottom, 8)
                }
            }
            Divider().padding(.horizontal, 16)
            ForEach(Array(questions.enumerated()), id: \.element.id) { offset, question in
                let selected = selectedFor(question.id)
                ExamQuestionCard(
                    exam: exam,
                    paper: paper,
                    question: question,
                    selected: selected,
                    correct: Int(question.block.rightAnswer ?? "") ?? -1,
                    text: paper.texts[question.id],
                    material: materialContext,
                    isExam: isExam,
                    examFinished: examFinished,
                    locked: locked,
                    showsCard: false,
                    analysisExpanded: analysisExpanded(question.id),
                    onChoose: { onChoose($0, question) }
                )
                if offset + 1 < questions.count {
                    Divider().padding(.horizontal, 16)
                }
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }
}

// MARK: - 题目卡片

private struct ExamQuestionCard: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    let exam: ExamIndexEntry
    let paper: ExamPaper
    let question: ExamQuestion
    let selected: Int?
    let correct: Int
    let text: ExamBlockText?
    let material: String?
    let isExam: Bool
    let examFinished: Bool
    let locked: Bool
    /// 是否在听力分组内嵌显示（内嵌时不单独绘制卡片背景）。
    var showsCard: Bool = true
    @Binding var analysisExpanded: Bool
    let onChoose: (Int) -> Void

    @State private var aiText: String?
    @State private var aiError: String?
    @State private var aiLoading = false
    @State private var aiExpanded = false
    @State private var activeSheet: QuestionSheet?

    private enum QuestionSheet: String, Identifiable {
        case note, aiSettings
        var id: String { rawValue }
    }

    private var examID: String { exam.examID ?? exam.key }
    private var aiCacheID: String { "\(examID):\(question.id)" }
    /// 与 `WrongBookEntry.exam` 的 id 保持一致；视图刷新时不要构造完整条目（会扫描整卷材料）。
    private var entryID: String { "exam:\(examID):\(question.id)" }
    private var showAnswers: Bool { !isExam || examFinished }
    /// 考试评卷时所有题目都展示解析（含未作答）；练习模式答过才展示。
    private var showsAnalysis: Bool {
        isExam ? examFinished : selected != nil
    }
    private var wrongBookEntry: WrongBookEntry {
        .exam(exam: exam, question: question, paper: paper, selected: selected, source: isExam ? "考试" : "真题练习")
    }

    var body: some View {
        let stem = text?.lineTitle ?? ""
        let attributedStem = text?.attributedLineTitle ?? AttributedString(stem)
        let options = text?.optionLines ?? []
        let attributedOptions = text?.attributedOptionLines ?? options.map { AttributedString($0) }
        let analysis = text?.plainAnalysis ?? ""
        let pictureID = question.block.imageId ?? ""
        let isPictureOptions = !options.isEmpty && options.allSatisfy(\.isEmpty)
        return VStack(alignment: .leading, spacing: 12) {
            if showAnswers {
                HStack(spacing: 14) {
                    Spacer(minLength: 0)
                    Button {
                        activeSheet = .note
                    } label: {
                        let hasNote = store.hasNote(for: entryID)
                        Label(hasNote ? "已写笔记" : "笔记", systemImage: hasNote ? "note.text.badge.plus" : "note.text")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(hasNote ? Color.brandAccent : .secondary)
                    }
                    .buttonStyle(.plain)
                    Button {
                        store.toggleFavorite(wrongBookEntry)
                    } label: {
                        let fav = store.isFavorite(entryID)
                        Label(fav ? "已收藏" : "收藏题目", systemImage: fav ? "star.fill" : "star")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(fav ? Color.brandAccent : .secondary)
                    }
                    .buttonStyle(.plain)
                    Button {
                        store.toggleWrongBook(wrongBookEntry)
                    } label: {
                        let added = store.isInWrongBook(entryID)
                        Label(added ? "已收录" : "加入错题本", systemImage: added ? "bookmark.fill" : "bookmark")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(added ? Color.brandAccent : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(alignment: .top, spacing: 8) {
                Text("\(question.number)")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.brandAccent)
                    .frame(minWidth: 24, alignment: .leading)
                if stem.isEmpty {
                    Text(question.category == .listening ? "（听力题，请播放音频作答）" : "（请根据材料作答）")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                } else {
                    Text(attributedStem)
                        .font(.system(size: 16))
                        .lineSpacing(3)
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if isExam, examFinished {
                    Spacer(minLength: 8)
                    reviewStatusBadge
                }
            }
            if !pictureID.isEmpty, ExamPictureStore.shared.hasPicture(for: pictureID) {
                ExamPictureView(imageId: pictureID)
            }
            if isPictureOptions {
                HStack(spacing: 10) {
                    ForEach(options.indices, id: \.self) { index in
                        pictureOptionButton(index: index)
                    }
                }
            } else if !options.isEmpty {
                VStack(spacing: 8) {
                    ForEach(options.indices, id: \.self) { index in
                        optionRow(index: index, text: attributedOptions[index], isEmpty: options[index].isEmpty)
                    }
                }
            }
            if showAnswers, showsAnalysis, !analysis.isEmpty {
                // 练习与评卷模式答题后都先收起解析，点按再展开。
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        withAnimation(motionAllowed ? MotionSpec.quick : nil) {
                            analysisExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("解析")
                                .font(.system(size: 15, weight: .semibold))
                            Image(systemName: analysisExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                    if analysisExpanded {
                        Text(analysis)
                            .font(.system(size: 15))
                            .lineSpacing(4)
                            .foregroundColor(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .transition(appAnimationsEnabled ? .opacity : .identity)
                    }
                }
                .padding(.top, 4)
            }
            // 未作答的题不展示 AI 解析（练习模式与评卷中的未答题都适用）。
            if showAnswers, selected != nil {
                aiSection
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(showsCard ? Color.card : Color.clear))
        .onAppear {
            if aiText == nil {
                aiText = store.cachedAIExplanation(kind: .examQuestion, id: aiCacheID)
            }
        }
        .onChange(of: selected) { _, _ in
            analysisExpanded = false
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .note:
                NoteEditorView(
                    noteKey: entryID,
                    title: "第 \(question.number) 题 · \(exam.title)",
                    subtitle: [question.category.title, stem]
                        .filter { !$0.isEmpty }
                        .joined(separator: " · "),
                    initialText: store.note(for: entryID),
                    initialInkData: store.noteInk(for: entryID),
                    selectedOverride: selected
                )
            case .aiSettings:
                NavigationStack {
                    AISettingsView()
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("完成") { activeSheet = nil }
                            }
                        }
                }
                .presentationDragIndicator(.visible)
            }
        }
    }

    /// 评卷模式下每道题的作答结果标签：答对 / 答错 / 未答。
    @ViewBuilder
    private var reviewStatusBadge: some View {
        if selected == nil {
            Text("未答")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule(style: .continuous).fill(Color.softFill))
        } else if selected == correct {
            Label("答对", systemImage: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.doneGreen)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule(style: .continuous).fill(Color.doneGreen.opacity(0.12)))
        } else {
            Label("答错", systemImage: "xmark.circle.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.brandAccent)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule(style: .continuous).fill(Color.brandAccent.opacity(0.12)))
        }
    }

    /// AI 解析默认收起，点按展开后再生成 / 查看内容。
    private var aiSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !AIService.isConfigured(store.settings) {
                Button {
                    activeSheet = .aiSettings
                } label: {
                    Label("配置 AI 解析", systemImage: "key")
                        .font(.system(size: 14))
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    withAnimation(motionAllowed ? MotionSpec.quick : nil) {
                        aiExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("AI 解析")
                            .font(.system(size: 14, weight: .medium))
                        Image(systemName: aiExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 12, weight: .medium))
                    }
                }
                .buttonStyle(.plain)
                .foregroundColor(.secondary)

                if aiExpanded {
                    if let aiText {
                        VStack(alignment: .leading, spacing: 4) {
                            MarkdownContentView(source: aiText)
                                .textSelection(.enabled)
                            Text("AI 生成，仅供参考")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                        }
                        .padding(.top, 4)
                        .transition(appAnimationsEnabled ? .opacity : .identity)
                    }
                    if let aiError {
                        Text(aiError)
                            .font(.system(size: 14))
                            .foregroundColor(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button {
                        generateAIExplanation()
                    } label: {
                        HStack(spacing: 8) {
                            Text(aiText == nil ? "生成 AI 解析" : "重新生成")
                                .font(.system(size: 14, weight: .medium))
                            Spacer(minLength: 8)
                            ZStack { if aiLoading { ProgressView().controlSize(.small) } }
                                .frame(width: 18, height: 18)
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                    .disabled(aiLoading)
                }
            }
        }
        .padding(.top, 4)
    }

    private func generateAIExplanation() {
        aiLoading = true
        aiError = nil
        let selected = self.selected
        let correct = self.correct
        let settings = store.settings
        let exam = self.exam
        let question = self.question
        let material = self.material
        let cacheID = self.aiCacheID
        Task {
            do {
                let result = try await AIService.explain(
                    exam: exam,
                    question: question,
                    material: material,
                    selected: selected,
                    correct: correct,
                    settings: settings
                )
                store.saveAIExplanation(kind: .examQuestion, id: cacheID, content: result)
                withAnimation(motionAllowed ? MotionSpec.state : nil) {
                    aiText = result
                    aiLoading = false
                }
            } catch {
                aiError = error.localizedDescription
                aiLoading = false
            }
        }
    }

    /// 选项内容画在配图里时，只显示 1/2/3/4 编号供选择。
    private func pictureOptionButton(index: Int) -> some View {
        let answered = selected != nil
        let isSelected = selected == index
        let isCorrect = index == correct
        var background = Color.softFill
        var iconName: String?
        if isExam, !examFinished {
            if isSelected { background = Color.optionSelected.opacity(0.16) }
        } else if answered || examFinished {
            if isCorrect {
                background = Color.doneGreen.opacity(0.18)
                iconName = "checkmark.circle.fill"
            } else if isSelected {
                background = Color.brandAccent.opacity(0.16)
                iconName = "xmark.circle.fill"
            }
        }
        return Button {
            onChoose(index)
        } label: {
            Text("\(index + 1)")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.primary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .overlay(alignment: .trailing) {
                    if let iconName {
                        optionIcon(iconName, isCorrect: isCorrect)
                            .padding(.trailing, 10)
                            .transition(motionAllowed ? .scale(scale: 0.7).combined(with: .opacity) : .identity)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(background))
                .contentShape(Rectangle())
                .animation(motionAllowed ? MotionSpec.quick : nil, value: selected)
                .animation(motionAllowed ? MotionSpec.quick : nil, value: examFinished)
        }
        .buttonStyle(.plain)
        .disabled(isExam ? locked : (selected != nil && selected == correct))
    }

    private func optionRow(index: Int, text: AttributedString, isEmpty: Bool) -> some View {
        let answered = selected != nil
        let isSelected = selected == index
        let isCorrect = index == correct
        var background = Color.softFill
        var iconName: String?
        if isExam, !examFinished {
            if isSelected { background = Color.optionSelected.opacity(0.16) }
        } else if answered || examFinished {
            if isCorrect {
                background = Color.doneGreen.opacity(0.18)
                iconName = "checkmark.circle.fill"
            } else if isSelected {
                background = Color.brandAccent.opacity(0.16)
                iconName = "xmark.circle.fill"
            }
        }
        return Button {
            onChoose(index)
        } label: {
            HStack(spacing: 12) {
                Text("\(index + 1)")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 16, alignment: .leading)
                Text(isEmpty ? AttributedString("—") : text)
                    .font(.system(size: 16))
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            // 始终预留图标位置，正误图标出现时文本宽度不变、不会重排。
            .padding(.leading, 12)
            .padding(.trailing, 40)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(background))
            .contentShape(Rectangle())
            .overlay(alignment: .trailing) {
                if let iconName {
                    optionIcon(iconName, isCorrect: isCorrect, size: 16)
                        .padding(.trailing, 14)
                        .transition(motionAllowed ? .scale(scale: 0.7).combined(with: .opacity) : .identity)
                }
            }
            .animation(motionAllowed ? MotionSpec.quick : nil, value: selected)
            .animation(motionAllowed ? MotionSpec.quick : nil, value: examFinished)
        }
        .buttonStyle(.plain)
        .disabled(isExam ? locked : (selected != nil && selected == correct))
    }

    /// 正误图标：插入时轻微放大淡入并跳动一次；减弱动态效果或关闭界面动画时静态出现。
    private func optionIcon(_ name: String, isCorrect: Bool, size: CGFloat = 14) -> some View {
        FeedbackSymbol(
            name: name,
            color: isCorrect ? Color.doneGreen : Color.brandAccent,
            font: .system(size: size, weight: .semibold)
        )
    }
}

// MARK: - 答题卡辅助

private enum ExamQuestionMapStatus {
    case unanswered
    case answered
    case correct
    case wrong
}

// MARK: - 评卷筛选

/// 倒计时子视图把当前剩余秒数回传给父视图的轻量引用；不参与 SwiftUI 观察，避免每秒重算整页。
private final class ExamTimerReference {
    var remaining: Int = 0
}

/// 一次程序跳题请求：由父视图在解锁滚动后发出，内部 ScrollViewReader 在布局稳定窗口内重试。
private struct ExamScrollJumpRequest: Equatable {
    let id: UUID
    let rowID: String
    let token: UUID

    init(rowID: String, token: UUID) {
        self.id = UUID()
        self.rowID = rowID
        self.token = token
    }
}

/// 真题滚动状态：由 ExamPaperScrollView 单独观察；父视图不订阅，滚动时不会带动整页重算。
@MainActor
private final class ExamScrollState: ObservableObject {
    @Published var scrolledRowID: String?
    @Published var jumpRequest: ExamScrollJumpRequest?
    /// 程序跳转期间暂停按滚动位置回写题号，避免底部题目无法置顶时被上方行覆盖。
    var ignoreScrollTracking = false
    var scrollHoldToken = UUID()
    var scrollHoldTask: Task<Void, Never>?
    var scrollJumpTask: Task<Void, Never>?
    var scrollRetryTask: Task<Void, Never>?
}

/// 把 ScrollView 与滚动位置状态隔离在子视图里：
/// 逐行滚动只刷新这个子视图，父视图的页头、题号导航与弹层状态不参与重算。
private struct ExamPaperScrollView<Content: View>: View {
    @ObservedObject var scrollState: ExamScrollState
    let isScrollDisabled: Bool
    let paper: ExamPaper
    let navigable: [ExamQuestion]
    let navigableIDs: Set<String>
    @Binding var currentQuestionID: String?
    let onJumpFinished: (UUID) -> Void
    let content: Content

    init(
        scrollState: ExamScrollState,
        isScrollDisabled: Bool,
        paper: ExamPaper,
        navigable: [ExamQuestion],
        navigableIDs: Set<String>,
        currentQuestionID: Binding<String?>,
        onJumpFinished: @escaping (UUID) -> Void,
        @ViewBuilder content: () -> Content
    ) {
        _scrollState = ObservedObject(wrappedValue: scrollState)
        self.isScrollDisabled = isScrollDisabled
        self.paper = paper
        self.navigable = navigable
        self.navigableIDs = navigableIDs
        _currentQuestionID = currentQuestionID
        self.onJumpFinished = onJumpFinished
        self.content = content()
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    content
                }
                .scrollTargetLayout()
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .scrollPosition(id: $scrollState.scrolledRowID, anchor: .top)
            .scrollDisabled(isScrollDisabled)
            .onAppear {
                if currentQuestionID == nil, let first = navigable.first {
                    currentQuestionID = first.id
                }
            }
            .onChange(of: scrollState.scrolledRowID) { _, rowID in
                guard !scrollState.ignoreScrollTracking, let rowID else { return }
                syncCurrentQuestion(forRowID: rowID)
            }
            .onChange(of: scrollState.jumpRequest) { _, request in
                guard let request else { return }
                performJump(request, proxy: proxy)
            }
        }
    }

    /// 目标行可能刚因展开分类 / 增加 loadedRowLimit 插入，第一次 scrollTo 时 LazyVStack 还没实例化；
    /// 在短窗口内重复定位并同步 `.scrollPosition(id:)` 绑定，同时覆盖弹层关闭后的惯性残余。
    private func performJump(_ request: ExamScrollJumpRequest, proxy: ScrollViewProxy) {
        let state = scrollState
        let finishJump = onJumpFinished
        state.scrollRetryTask?.cancel()
        state.scrollRetryTask = Task { @MainActor in
            defer { finishJump(request.token) }
            let retryDelays: [UInt64] = [0, 60, 80, 110, 150, 200]
            for delay in retryDelays {
                if delay > 0 {
                    do {
                        try await Task.sleep(nanoseconds: delay * 1_000_000)
                    } catch {
                        return
                    }
                }
                guard !Task.isCancelled, state.scrollHoldToken == request.token else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    if state.scrolledRowID != request.rowID {
                        state.scrolledRowID = request.rowID
                    }
                    proxy.scrollTo(request.rowID, anchor: .top)
                }
                await Task.yield()
            }
        }
    }

    /// 把滚动顶部所在行映射到当前可导航题目中的首题。
    /// `exam-top` 取筛选后的首题；听力组 / 阅读材料只在其包含的题目里找，避免评卷筛选下命中被过滤掉的题。
    private func syncCurrentQuestion(forRowID rowID: String) {
        let targetID: String?
        if rowID == "exam-top" {
            targetID = navigable.first?.id
        } else if let candidateIDs = paper.questionIDsByRowID[rowID] {
            targetID = candidateIDs.first { navigableIDs.contains($0) }
        } else {
            targetID = nil
        }
        guard let targetID else { return }
        if let currentQuestionID,
           paper.locationByQuestionID[currentQuestionID]?.rowID == rowID {
            return
        }
        if currentQuestionID != targetID {
            currentQuestionID = targetID
        }
    }
}

/// 试卷行模型缓存：body 每次因滚动行号 / 展开状态等重新求值时，只在影响行内容的状态变化时重建。
private final class ExamRowCache {
    struct Key: Equatable {
        let examID: String
        let paperVersion: Int
        let filter: ExamReviewFilter?
        let expandedCategories: Set<ExamCategory>
        let answers: [String: Int]
        let isExam: Bool
    }

    private var key: Key?
    private var cachedRows: [ExamRow] = []

    func rows(for paper: ExamPaper, key: Key, build: () -> [ExamRow]) -> [ExamRow] {
        if self.key == key { return cachedRows }
        let built = build()
        self.key = key
        cachedRows = built
        return built
    }
}

private enum ExamReviewFilter: String, CaseIterable, Identifiable {
    case all
    case wrong
    case unanswered
    case correct

    var id: String { rawValue }
}

// MARK: - 扁平列表行

private enum ExamRow: Identifiable {
    case header(ExamCategory, answered: Int, total: Int)
    case sectionTitle(id: String, title: String)
    case audio
    case material(ExamMaterial)
    case listeningGroup(ExamMaterial, [ExamQuestion])
    case question(ExamQuestion, selected: Int?, correct: Int, text: ExamBlockText?, material: String?)

    var id: String {
        switch self {
        case .header(let c, _, _): return "h-\(c.rawValue)"
        case .sectionTitle(let id, _): return "st-\(id)"
        case .audio: return "audio"
        case .material(let m): return "m-\(m.id)"
        case .listeningGroup(let m, _): return "lg-\(m.id)"
        case .question(let q, _, _, _, _): return "q-\(q.id)"
        }
    }
}

// MARK: - 文本格式化

private func examTimeText(_ time: TimeInterval) -> String {
    guard time.isFinite, time > 0 else { return "0:00" }
    let total = Int(time.rounded(.down))
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    if h > 0 {
        return String(format: "%d:%02d:%02d", h, m, s)
    }
    return String(format: "%d:%02d", m, s)
}

private func examRateText(_ value: Double) -> String {
    if abs(value.rounded() - value) < 0.001 {
        return "\(Int(value.rounded()))×"
    }
    return String(format: "%g×", value)
}

// MARK: - 考试倒计时

private struct ExamCountdownView: View {
    let unanswered: Int
    let onExpire: () -> Void
    let onSubmit: (Int) -> Void
    let onRestart: () -> Void
    @Binding var isPaused: Bool
    let timer: ExamTimerReference
    @State private var remaining: Int
    @State private var showSubmitConfirm = false
    @State private var showRestartConfirm = false

    init(initialRemaining: Int, unanswered: Int, onExpire: @escaping () -> Void, onSubmit: @escaping (Int) -> Void, onRestart: @escaping () -> Void, isPaused: Binding<Bool>, timer: ExamTimerReference) {
        self.unanswered = unanswered
        self.onExpire = onExpire
        self.onSubmit = onSubmit
        self.onRestart = onRestart
        self._isPaused = isPaused
        self.timer = timer
        self._remaining = State(initialValue: initialRemaining)
    }

    private var expired: Bool { remaining <= 0 }
    private var canSubmit: Bool { unanswered == 0 }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: expired ? "clock.badge.exclamationmark" : "timer")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(expired ? .brandAccent : .primary)
            Text(examTimeText(TimeInterval(max(remaining, 0))))
                .font(.system(size: 20, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(expired ? .brandAccent : .primary)
            Text(expired ? "时间到" : (isPaused ? "已暂停" : "剩余时间"))
                .font(.system(size: 14))
                .foregroundColor(.secondary)
            Spacer(minLength: 0)
            if !expired {
                Button {
                    showSubmitConfirm = true
                } label: {
                    Text("交卷")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(canSubmit ? Color.brandAccent : .secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule(style: .continuous).fill(canSubmit ? Color.brandAccent.opacity(0.12) : Color.softFill))
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
                .accessibilityHint(Text(canSubmit ? "确认后进入评卷模式" : "还有 \(unanswered) 题未作答"))
                Button {
                    isPaused.toggle()
                } label: {
                    Image(systemName: isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.primary)
                        .frame(width: 34, height: 30)
                        .background(Circle().fill(Color.softFill))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPaused ? "继续考试" : "暂停考试")
            }
            Button {
                showRestartConfirm = true
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.softFill))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("重新开始考试")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
        .alert("交卷", isPresented: $showSubmitConfirm) {
            Button("交卷", role: .destructive) { onSubmit(remaining) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("交卷后将停表并进入评卷模式，可查看全部题目的答案与解析。")
        }
        .alert("重新开始考试", isPresented: $showRestartConfirm) {
            Button("重新开始", role: .destructive) { onRestart() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清空已作答题目并重新开始计时。")
        }
        .onAppear {
            timer.remaining = remaining
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            guard !expired, !isPaused, remaining > 0 else { return }
            remaining -= 1
            timer.remaining = remaining
            if remaining == 0 {
                onExpire()
            }
        }
    }
}
