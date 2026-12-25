import SwiftUI

/// 试卷做题页：模式在试卷信息页选定后固定（练习 / 考试），本页不再切换；
/// 听力播放器放在「聴解」模块内，按需下载并离线缓存。
struct ExamDetailView: View {
    let exam: ExamIndexEntry
    let mode: ExamMode
    /// 是否为当前展示的试卷：常驻层中离开本页时清空考试作答状态，再次进入重新开始。
    let isActive: Bool
    /// 供外层返回按钮判断考试是否正在进行（进行中需先暂停才能退出）。
    @Binding var examRunning: Bool

    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var loader = ExamPaperLoader()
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
    /// 每次开始/重新开始考试都会换新 ID，让倒计时子视图以初始时间重建，把每秒 tick 留在子视图内部。
    @State private var examRunID = UUID()
    @State private var examPaused = false
    @State private var examTimeUp = false
    @State private var examWasPlaying = false
    @State private var loadedRowLimit = 60
    private var audioCache: ExamAudioCache { ExamAudioCache.shared }
    // 片段缓存只在叶子视图（ExamClipPlayerView）里观察，父视图只传引用，
    // 避免 1% 下载进度带动整页重算。
    private var clipCache: ExamClipCache { ExamClipCache.shared }
    @ObservedObject private var progress = ExamProgressStore.shared

    private var examID: String { exam.examID ?? "" }
    private var isExam: Bool { mode == .exam }
    private var player: ExamAudioPlayer { isExam ? examPlayer : practicePlayer }
    /// 考试进行中（已开始、未暂停、未交卷/到时）：此时禁止退出，需先暂停。
    private var isExamRunning: Bool { isExam && examStarted && !examTimeUp && !examPaused }

    private var examDurationSeconds: TimeInterval {
        ExamStore.durationSeconds(tag: exam.tag)
    }

    var body: some View {
        Group {
            if let paper = loader.paper {
                paperView(paper)
            } else if loader.isLoading {
                loadingView
            } else {
                errorView
            }
        }
        .background(AppBackground())
        .navigationTitle(exam.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            loader.load(exam: exam)
            if isActive { examRunning = isExamRunning }
        }
        .onDisappear {
            resetExamState()
            if isActive { examRunning = false }
            practicePlayer.stop()
            examPlayer.stop()
            clipPlayer.stop()
        }
        .onChange(of: isActive) { _, active in
            if !active {
                // 离开本页即清空考试作答，再次进入重新开始，不保留之前的进度。
                resetExamState()
                practicePlayer.pause()
                examPlayer.pause()
                clipPlayer.pause()
            } else {
                examRunning = isExamRunning
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background || phase == .inactive, isExamRunning {
                examPaused = true
            }
        }
        .onChange(of: isExamRunning) { _, running in
            if isActive { examRunning = running }
        }
    }

    // MARK: - 页面

    private func paperView(_ paper: ExamPaper) -> some View {
        let total = paper.totalQuestions
        let answered = isExam ? examAnswers.count : progress.answeredCount(examID: examID)
        let allRows = buildRows(paper)
        let visibleRows = Array(allRows.prefix(loadedRowLimit))
        return VStack(spacing: 0) {
            if isExam {
                if examStarted {
                    ExamCountdownView(
                        initialRemaining: Int(examDurationSeconds),
                        unanswered: max(0, (loader.paper?.totalQuestions ?? 0) - examAnswers.count),
                        onExpire: { finishExam(remaining: 0) },
                        onSubmit: { remaining in finishExam(remaining: remaining) },
                        onRestart: { restartExam() },
                        isPaused: audioPauseBinding
                    )
                    .id(examRunID)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                } else {
                    startExamBar
                }
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    examHeader(total: total, answered: answered)
                    ForEach(visibleRows) { row in
                        rowView(row, paper: paper)
                    }
                    if loadedRowLimit < allRows.count {
                        HStack {
                            Spacer()
                            ProgressView()
                                .padding(.vertical, 12)
                            Spacer()
                        }
                        .onAppear {
                            loadedRowLimit += 60
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
        }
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
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var examDurationLabel: String {
        let m = Int(examDurationSeconds) / 60
        return "\(m) 分钟"
    }

    private func startExam() {
        examAnswers = [:]
        examRunID = UUID()
        examTimeUp = false
        examPaused = false
        examWasPlaying = false
        examStarted = true
        examPlayer.stop()
        loadedRowLimit = max(loadedRowLimit, 120)
    }

    private func restartExam() {
        startExam()
    }

    /// 清空考试作答状态（仅本页有效，离开即重置）。
    private func resetExamState() {
        examAnswers = [:]
        examStarted = false
        examPaused = false
        examTimeUp = false
        examWasPlaying = false
    }

    /// 交卷或时间到：锁定答案并记录成绩；错题不自动收录，可在题目上手动加入错题本。
    private func finishExam(remaining: Int) {
        guard !examTimeUp else { return }
        examTimeUp = true
        examPaused = false
        examWasPlaying = false
        examPlayer.stop()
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
            store.addExamRecord(ExamRecord(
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
                categoryStats: catStats
            ))
        }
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
                    if examPlayer.isPlaying {
                        examWasPlaying = true
                        examPlayer.pause()
                    }
                } else if examWasPlaying {
                    examPlayer.play()
                    examWasPlaying = false
                }
            }
        )
    }

    /// 把展开后的所有内容拍平为单一列表，让 LazyVStack 能真正按行懒加载。
    private func buildRows(_ paper: ExamPaper) -> [ExamRow] {
        var rows: [ExamRow] = []
        let outline = paper.outline
        for category in ExamCategory.allCases {
            let catSections = outline.filter { $0.category == category }
            guard !catSections.isEmpty else { continue }
            let stat = categoryStats(catSections, category: category)
            rows.append(.header(category, answered: stat.answered, total: stat.total))
            guard expandedCategories.contains(category) else { continue }
            if category == .listening {
                rows.append(.audio)
            }
            for section in catSections {
                if !section.title.isEmpty {
                    rows.append(.sectionTitle(id: section.id, title: section.title))
                }
                var currentMaterial: String? = nil
                // 听力：原文/译文与所属全部题目合并为一张卡片，一份原文只展开一次、多题共享。
                var listeningGroup: (material: ExamMaterial, questions: [ExamQuestion])? = nil
                func flushListeningGroup() {
                    guard let group = listeningGroup else { return }
                    rows.append(.listeningGroup(group.material, group.questions))
                    listeningGroup = nil
                }
                for item in section.items {
                    switch item {
                    case .material(let material):
                        let text = paper.texts[material.id]
                        currentMaterial = [text?.plainTitle, text?.plainSubtitle]
                            .compactMap { $0 }.filter { !$0.isEmpty }
                            .joined(separator: "\n")
                        if category == .listening {
                            flushListeningGroup()
                            listeningGroup = (material, [])
                        } else {
                            rows.append(.material(material))
                        }
                    case .question(let question):
                        if category == .listening, var group = listeningGroup {
                            group.questions.append(question)
                            listeningGroup = group
                        } else {
                            let selected = isExam ? examAnswers[question.id] : progress.answer(examID: examID, questionID: question.id)
                            let correct = Int(question.block.rightAnswer ?? "") ?? -1
                            rows.append(.question(question, selected: selected, correct: correct, text: paper.texts[question.id], material: currentMaterial))
                        }
                    }
                }
                flushListeningGroup()
            }
        }
        return rows
    }

    @ViewBuilder
    private func rowView(_ row: ExamRow, paper: ExamPaper) -> some View {
        switch row {
        case .header(let category, let answered, let total):
            categoryHeader(category: category, answered: answered, total: total)
        case .sectionTitle(_, let title):
            Text(title)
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
                onChoose: { index in choose(index, for: question) }
            )
        }
    }

    private func categoryHeader(category: ExamCategory, answered: Int, total: Int) -> some View {
        let isExpanded = expandedCategories.contains(category)
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) {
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
        if isExam {
            guard examStarted, !examTimeUp, !examPaused else { return }
            examAnswers[question.id] = index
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
        progress.setAnswer(examID: examID, questionID: question.id, option: index)
    }

    private func examHeader(total: Int, answered: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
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
                Text("已答 \(answered) / \(total)")
                    .font(.system(size: 14, weight: .medium))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }
            if !isExam {
                ProgressView(value: total > 0 ? Double(answered) / Double(total) : 0)
                    .tint(.brandAccent)
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 4)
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
    let material: ExamMaterial
    let text: ExamBlockText?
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
                            showScript.toggle()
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
            if !translation.isEmpty {
                Button(showTranslation ? "收起译文" : "查看译文") {
                    showTranslation.toggle()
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
    let exam: ExamIndexEntry
    let paper: ExamPaper
    let material: ExamMaterial
    let questions: [ExamQuestion]
    let isExam: Bool
    let examFinished: Bool
    let locked: Bool
    let selectedFor: (String) -> Int?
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
                allowsScript: !isExam,
                showScript: $showScript
            )
            if let pictureID = material.block.imageId, !pictureID.isEmpty,
               ExamPictureStore.shared.hasPicture(for: pictureID) {
                ExamPictureView(imageId: pictureID)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            // 考试模式不提供听力原文与译文，只在练习模式显示。
            if !isExam && !translation.isEmpty {
                HStack(spacing: 16) {
                    Spacer(minLength: 0)
                    Button(showTranslation ? "收起译文" : "查看译文") {
                        withAnimation(.easeInOut(duration: 0.2)) { showTranslation.toggle() }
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
    let onChoose: (Int) -> Void

    @State private var aiText: String?
    @State private var aiError: String?
    @State private var aiLoading = false
    @State private var aiExpanded = false
    @State private var showNote = false

    private var examID: String { exam.examID ?? exam.key }
    private var aiCacheID: String { "\(examID):\(question.id)" }
    private var showAnswers: Bool { !isExam || examFinished }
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
                        showNote = true
                    } label: {
                        let hasNote = store.hasNote(for: wrongBookEntry.id)
                        Label(hasNote ? "已写笔记" : "笔记", systemImage: hasNote ? "note.text.badge.plus" : "note.text")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(hasNote ? Color.brandAccent : .secondary)
                    }
                    .buttonStyle(.plain)
                    Button {
                        store.toggleFavorite(wrongBookEntry)
                    } label: {
                        let fav = store.isFavorite(wrongBookEntry.id)
                        Label(fav ? "已收藏" : "收藏题目", systemImage: fav ? "star.fill" : "star")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(fav ? Color.brandAccent : .secondary)
                    }
                    .buttonStyle(.plain)
                    Button {
                        store.toggleWrongBook(wrongBookEntry)
                    } label: {
                        let added = store.isInWrongBook(wrongBookEntry.id)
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
            if showAnswers, selected != nil, !analysis.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("解析")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.secondary)
                    Text(analysis)
                        .font(.system(size: 15))
                        .lineSpacing(4)
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 4)
            }
            if showAnswers {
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
        .sheet(isPresented: $showNote) {
            NoteEditorView(
                noteKey: wrongBookEntry.id,
                title: "第 \(question.number) 题 · \(exam.title)",
                subtitle: [question.category.title, wrongBookEntry.stem]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty }
                    .joined(separator: " · "),
                initialText: store.note(for: wrongBookEntry.id),
                initialInkData: store.noteInk(for: wrongBookEntry.id),
                selectedOverride: selected
            )
        }
    }

    /// AI 解析默认收起，点按展开后再生成 / 查看内容。
    private var aiSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !AIService.isConfigured(store.settings) {
                NavigationLink {
                    AISettingsView()
                } label: {
                    Label("配置 AI 解析", systemImage: "key")
                        .font(.system(size: 14))
                }
            } else {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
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
                aiText = result
                aiLoading = false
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
        if isExam {
            if isSelected { background = Color.brandAccent.opacity(0.16) }
        } else if answered {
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
            HStack(spacing: 6) {
                Text("\(index + 1)")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.primary)
                if let iconName {
                    Image(systemName: iconName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(isCorrect ? Color.doneGreen : Color.brandAccent)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(background))
            .contentShape(Rectangle())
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
        if isExam {
            if isSelected { background = Color.brandAccent.opacity(0.16) }
        } else if answered {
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
                if let iconName {
                    Image(systemName: iconName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(isCorrect ? Color.doneGreen : Color.brandAccent)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(background))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isExam ? locked : (selected != nil && selected == correct))
    }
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
    @State private var remaining: Int
    @State private var showSubmitConfirm = false
    @State private var showRestartConfirm = false

    init(initialRemaining: Int, unanswered: Int, onExpire: @escaping () -> Void, onSubmit: @escaping (Int) -> Void, onRestart: @escaping () -> Void, isPaused: Binding<Bool>) {
        self.unanswered = unanswered
        self.onExpire = onExpire
        self.onSubmit = onSubmit
        self.onRestart = onRestart
        self._isPaused = isPaused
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
                    Text(canSubmit ? "交卷" : "还剩 \(unanswered) 题")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(canSubmit ? Color.brandAccent : .secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule(style: .continuous).fill(canSubmit ? Color.brandAccent.opacity(0.12) : Color.softFill))
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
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
            Text("交卷后将锁定答案，错题可在题目上手动加入错题本。")
        }
        .alert("重新开始考试", isPresented: $showRestartConfirm) {
            Button("重新开始", role: .destructive) { onRestart() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清空本次作答与剩余时间并重新开始，现有作答不会保留。")
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            guard !expired, !isPaused, remaining > 0 else { return }
            remaining -= 1
            if remaining == 0 {
                onExpire()
            }
        }
    }
}
