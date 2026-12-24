import SwiftUI

private enum ExamMode: String {
    case practice
    case exam
}

/// 试卷详情：支持「练习」（即时对答案与解析）与「考试」（倒计时、不显示答案）两种模式；
/// 听力播放器放在「聴解」模块内，按需下载并离线缓存。
struct ExamDetailView: View {
    let exam: ExamIndexEntry
    /// 是否为当前展示的试卷：常驻层中非激活试卷自动暂停计时并让出 examRunning 标记。
    let isActive: Bool
    /// 供外层「完成」按钮判断考试是否正在进行（进行中需先暂停才能退出）。
    @Binding var examRunning: Bool

    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var loader = ExamPaperLoader()
    // 用 @State 持有引用（而非 @StateObject），避免播放器每 0.25 秒的进度更新带动整个试卷页重算；
    // 只有听力卡片自己 @ObservedObject 订阅播放器。
    @State private var practicePlayer = ExamAudioPlayer()
    @State private var examPlayer = ExamAudioPlayer()
    @State private var expandedCategories: Set<ExamCategory> = []
    @State private var mode: ExamMode = .practice
    @State private var examAnswers: [String: Int] = [:]
    @State private var examRemaining: Int = 0
    @State private var examStarted = false
    @State private var examPaused = false
    @State private var examTimeUp = false
    @State private var examWasPlaying = false
    @State private var examSession = UUID()
    @State private var loadedRowLimit = 60
    private var audioCache: ExamAudioCache { ExamAudioCache.shared }
    @ObservedObject private var progress = ExamProgressStore.shared

    private var examID: String { exam.examID ?? "" }
    private var isExam: Bool { mode == .exam }
    private var player: ExamAudioPlayer { isExam ? examPlayer : practicePlayer }
    /// 考试进行中（已开始、未暂停、未交卷/到时）：此时禁止退出，需先暂停。
    private var isExamRunning: Bool { isExam && examStarted && !examTimeUp && !examPaused }

    private var examDurationSeconds: TimeInterval {
        switch exam.tag {
        case "N1": return 165 * 60
        case "N2": return 155 * 60
        case "N3": return 110 * 60
        case "N4": return 85 * 60
        case "N5": return 85 * 60
        default: return 120 * 60
        }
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
            restoreExamSession()
            if isActive { examRunning = isExamRunning }
        }
        .onDisappear {
            // 兜底：即使以其它方式离开，也在暂停状态下保存，避免再次进入时自行继续计时。
            if isExamRunning { examPaused = true }
            saveExamSession()
            if isActive { examRunning = false }
            practicePlayer.stop()
            examPlayer.stop()
        }
        .onChange(of: isActive) { _, active in
            if !active {
                // 切到别的试卷或关闭时自动暂停并保存，防止后台继续计时。
                if isExamRunning { examPaused = true }
                saveExamSession()
                practicePlayer.pause()
                examPlayer.pause()
            } else {
                examRunning = isExamRunning
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background || phase == .inactive {
                if isExamRunning { examPaused = true }
                saveExamSession()
            }
        }
        .onChange(of: isExamRunning) { _, running in
            if isActive { examRunning = running }
        }
        .onChange(of: examAnswers) { _, _ in saveExamSession() }
        .onChange(of: examRemaining) { _, _ in saveExamSession() }
        .onChange(of: examPaused) { _, _ in saveExamSession() }
        .onChange(of: examTimeUp) { _, _ in saveExamSession() }
    }

    // MARK: - 页面

    private func paperView(_ paper: ExamPaper) -> some View {
        let total = paper.totalQuestions
        let answered = isExam ? examAnswers.count : progress.answeredCount(examID: examID)
        let allRows = buildRows(paper)
        let visibleRows = Array(allRows.prefix(loadedRowLimit))
        return VStack(spacing: 0) {
            modeBar
            if isExam {
                if examStarted {
                    ExamCountdownView(
                        remaining: $examRemaining,
                        unanswered: max(0, (loader.paper?.totalQuestions ?? 0) - examAnswers.count),
                        onExpire: { finishExam() },
                        onSubmit: { finishExam() },
                        onRestart: { restartExam() },
                        isPaused: $examPaused
                    )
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
            HStack(spacing: 10) {
                Image(systemName: "timer")
                    .font(.system(size: 18, weight: .semibold))
                Text("开始考试（\(examDurationLabel)）")
                    .font(.system(size: 16, weight: .semibold))
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 14)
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
        examRemaining = Int(examDurationSeconds)
        examTimeUp = false
        examPaused = false
        examWasPlaying = false
        examStarted = true
        examSession = UUID()
        examPlayer.stop()
        loadedRowLimit = max(loadedRowLimit, 120)
        saveExamSession()
    }

    private func restartExam() {
        progress.clearSession(examID: examID)
        startExam()
    }

    /// 从本机恢复考试进度（作答、剩余时间、暂停与时间到状态）。
    private func restoreExamSession() {
        examRemaining = Int(examDurationSeconds)
        guard let saved = progress.session(examID: examID) else {
            examAnswers = [:]
            examStarted = false
            examPaused = false
            examTimeUp = false
            return
        }
        examAnswers = saved.answers
        examRemaining = max(0, saved.remaining)
        examStarted = true
        examPaused = saved.paused && !saved.timeUp
        examTimeUp = saved.timeUp || saved.remaining <= 0
        examWasPlaying = false
    }

    private func saveExamSession() {
        guard examStarted, !examID.isEmpty else { return }
        progress.saveSession(ExamSession(
            examID: examID,
            answers: examAnswers,
            remaining: max(0, examRemaining),
            paused: examPaused,
            timeUp: examTimeUp,
            updatedAt: Date()
        ))
    }

    /// 交卷或时间到：锁定答案，并把本次答错的真题收入错题本。
    private func finishExam() {
        guard !examTimeUp else { return }
        examTimeUp = true
        examPaused = false
        examWasPlaying = false
        examPlayer.stop()
        var wrongCount = 0
        if let paper = loader.paper {
            for section in paper.outline {
                for item in section.items {
                    guard case .question(let q) = item,
                          let selected = examAnswers[q.id] else { continue }
                    let correct = Int(q.block.rightAnswer ?? "") ?? -1
                    guard selected != correct else { continue }
                    store.addWrongBook(.exam(
                        exam: exam,
                        question: q,
                        paper: paper,
                        selected: selected,
                        source: "考试"
                    ))
                    wrongCount += 1
                }
            }
        }
        saveExamSession()
        if wrongCount > 0 {
            store.toast = "已交卷，\(wrongCount) 道错题已收入错题本"
        } else {
            store.toast = "已交卷"
        }
    }

    private var modeBar: some View {
        Picker("模式", selection: $mode) {
            Text("练习").tag(ExamMode.practice)
            Text("考试").tag(ExamMode.exam)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .onChange(of: mode) { _, newMode in
            examWasPlaying = false
            if newMode == .exam {
                practicePlayer.pause()
                examPlayer.stop()
                restoreExamSession()
                expandedCategories = []
            } else {
                examPlayer.stop()
                // 离开考试页时自动暂停倒计时，回来后需手动继续，进度已持久化。
                if examStarted && !examTimeUp && !examPaused {
                    examPaused = true
                }
                saveExamSession()
                expandedCategories = []
            }
        }
        .onChange(of: examPaused) { _, paused in
            if paused {
                if examPlayer.isPlaying {
                    examWasPlaying = true
                    examPlayer.pause()
                }
            } else if examWasPlaying {
                examPlayer.play()
                examWasPlaying = false
            }
        }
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
                for item in section.items {
                    switch item {
                    case .material(let material):
                        let text = paper.texts[material.id]
                        currentMaterial = [text?.plainTitle, text?.plainSubtitle]
                            .compactMap { $0 }.filter { !$0.isEmpty }
                            .joined(separator: "\n")
                        rows.append(.material(material))
                    case .question(let question):
                        let selected = isExam ? examAnswers[question.id] : progress.answer(examID: examID, questionID: question.id)
                        let correct = Int(question.block.rightAnswer ?? "") ?? -1
                        rows.append(.question(question, selected: selected, correct: correct, text: paper.texts[question.id], material: currentMaterial))
                    }
                }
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
                text: paper.texts[material.id]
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
                VStack(alignment: .leading, spacing: 2) {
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
            .padding(14)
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
        guard progress.answer(examID: examID, questionID: question.id) == nil else { return }
        let correct = Int(question.block.rightAnswer ?? "") ?? -1
        if index == correct {
            ToolHaptic.success()
        } else {
            ToolHaptic.warning()
            if let paper = loader.paper {
                store.addWrongBook(.exam(
                    exam: exam,
                    question: question,
                    paper: paper,
                    selected: index,
                    source: "真题练习"
                ))
            }
        }
        progress.setAnswer(examID: examID, questionID: question.id, option: index)
    }

    private func examHeader(total: Int, answered: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(exam.title)
                    .font(.system(size: 22, weight: .bold))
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
        .padding(.top, 2)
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
            ProgressView()
            Text("正在加载试卷…")
                .font(.system(size: 15))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var errorView: some View {
        VStack(spacing: 14) {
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
        return VStack(spacing: 10) {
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

                VStack(alignment: .leading, spacing: 3) {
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
                    .font(.system(size: 15))
                    .foregroundColor(.brandAccent)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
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
                .font(.system(size: 15, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(.brandAccent)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule(style: .continuous).fill(Color.softFill))
        }
        .accessibilityLabel("播放速度")
    }
}

// MARK: - 材料卡片（阅读文章 / 听力原文）

private struct ExamMaterialCard: View {
    let material: ExamMaterial
    let text: ExamBlockText?

    @State private var showScript = false
    @State private var showTranslation = false

    var body: some View {
        let isListening = material.category == .listening
        let title = text?.plainTitle ?? ""
        let script = text?.plainSubtitle ?? ""
        let translation = text?.plainTranslation ?? ""
        let attributedTitle = text?.attributedPlainTitle ?? AttributedString(title)
        let attributedScript = text?.attributedPlainSubtitle ?? AttributedString(script)
        let passage = isListening ? attributedTitle : (title.isEmpty ? attributedScript : attributedTitle)
        return VStack(alignment: .leading, spacing: 10) {
            if isListening {
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    if !script.isEmpty {
                        Button(showScript ? "收起原文" : "查看原文") {
                            showScript.toggle()
                        }
                        .font(.system(size: 15))
                        .foregroundColor(.brandAccent)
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
            if !translation.isEmpty {
                Button(showTranslation ? "收起译文" : "查看译文") {
                    showTranslation.toggle()
                }
                .font(.system(size: 15))
                .foregroundColor(.brandAccent)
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
        .padding(14)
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
    let onChoose: (Int) -> Void

    @State private var aiText: String?
    @State private var aiError: String?
    @State private var aiLoading = false
    @State private var aiExpanded = false

    private var examID: String { exam.examID ?? exam.key }
    private var aiCacheID: String { "\(examID):\(question.id)" }
    private var showAnswers: Bool { !isExam || examFinished }
    private var wrongBookEntry: WrongBookEntry {
        .exam(exam: exam, question: question, paper: paper, selected: selected, source: "手动添加")
    }

    var body: some View {
        let stem = text?.lineTitle ?? ""
        let attributedStem = text?.attributedLineTitle ?? AttributedString(stem)
        let options = text?.optionLines ?? []
        let attributedOptions = text?.attributedOptionLines ?? options.map { AttributedString($0) }
        let analysis = text?.plainAnalysis ?? ""
        return VStack(alignment: .leading, spacing: 10) {
            if showAnswers {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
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
                    .font(.system(size: 15, weight: .bold))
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
            if !options.isEmpty {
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
                .padding(.top, 2)
            }
            if showAnswers {
                aiSection
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
        .onAppear {
            if aiText == nil {
                aiText = store.cachedAIExplanation(kind: .examQuestion, id: aiCacheID)
            }
        }
    }

    /// AI 解析默认收起，点按展开后再生成 / 查看内容。
    private var aiSection: some View {
        VStack(alignment: .leading, spacing: 6) {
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
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 13))
                        Text("AI 解析")
                            .font(.system(size: 14, weight: .medium))
                        Image(systemName: aiExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .buttonStyle(.plain)
                .foregroundColor(.brandAccent)

                if aiExpanded {
                    if let aiText {
                        VStack(alignment: .leading, spacing: 4) {
                            MarkdownContentView(source: aiText)
                                .textSelection(.enabled)
                            Text("AI 生成，仅供参考")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                        }
                        .padding(.top, 2)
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
                    .foregroundColor(.brandAccent)
                    .disabled(aiLoading)
                }
            }
        }
        .padding(.top, 2)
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
            HStack(spacing: 10) {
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
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(background))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isExam ? locked : answered)
    }
}

// MARK: - 扁平列表行

private enum ExamRow: Identifiable {
    case header(ExamCategory, answered: Int, total: Int)
    case sectionTitle(id: String, title: String)
    case audio
    case material(ExamMaterial)
    case question(ExamQuestion, selected: Int?, correct: Int, text: ExamBlockText?, material: String?)

    var id: String {
        switch self {
        case .header(let c, _, _): return "h-\(c.rawValue)"
        case .sectionTitle(let id, _): return "st-\(id)"
        case .audio: return "audio"
        case .material(let m): return "m-\(m.id)"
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

private extension ExamCategory {
    var icon: String {
        switch self {
        case .vocabulary: return "book"
        case .grammar: return "list.bullet"
        case .reading: return "doc.text"
        case .listening: return "headphones"
        }
    }
}


// MARK: - 考试倒计时

private struct ExamCountdownView: View {
    @Binding var remaining: Int
    let unanswered: Int
    let onExpire: () -> Void
    let onSubmit: () -> Void
    let onRestart: () -> Void
    @Binding var isPaused: Bool
    @State private var showSubmitConfirm = false
    @State private var showRestartConfirm = false

    private var expired: Bool { remaining <= 0 }
    private var canSubmit: Bool { unanswered == 0 }

    var body: some View {
        HStack(spacing: 10) {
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
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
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
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
        .alert("交卷", isPresented: $showSubmitConfirm) {
            Button("交卷", role: .destructive) { onSubmit() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("交卷后将锁定答案，并把答错的题目收入错题本。")
        }
        .alert("重新开始考试", isPresented: $showRestartConfirm) {
            Button("重新开始", role: .destructive) { onRestart() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清空本次作答与剩余时间并重新开始，现有作答不会收入错题本。")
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
