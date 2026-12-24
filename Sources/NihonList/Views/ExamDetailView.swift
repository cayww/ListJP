import SwiftUI

private enum ExamMode: String {
    case practice
    case exam
}

/// 试卷详情：支持「练习」（即时对答案与解析）与「考试」（倒计时、不显示答案）两种模式；
/// 听力播放器放在「聴解」模块内，按需下载并离线缓存。
struct ExamDetailView: View {
    let exam: ExamIndexEntry

    @StateObject private var loader = ExamPaperLoader()
    @State private var expandedCategories: Set<ExamCategory> = []
    @State private var mode: ExamMode = .practice
    @State private var examAnswers: [String: Int] = [:]
    @State private var examTimeUp = false
    @State private var examSession = UUID()
    @ObservedObject private var audioCache = ExamAudioCache.shared
    private var player: ExamAudioPlayer { ExamAudioPlayer.shared }
    @ObservedObject private var progress = ExamProgressStore.shared

    private var examID: String { exam.examID ?? "" }
    private var isExam: Bool { mode == .exam }

    private var estimatedAudioDuration: TimeInterval {
        if player.examID == examID, player.duration > 0 { return player.duration }
        if let bytes = ExamStore.shared.audio(for: exam)?.bytes, bytes > 0 {
            return TimeInterval(bytes) / 8000.0 // 64kbps ≈ 8000 B/s
        }
        return 41 * 60
    }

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
        }
        .onDisappear {
            player.stop()
        }
    }

    // MARK: - 页面

    private func paperView(_ paper: ExamPaper) -> some View {
        let sections = paper.outline
        let total = paper.totalQuestions
        let answered = isExam ? examAnswers.count : progress.answeredCount(examID: examID)
        let listeningStarts = paper.listeningStartTimes(audioDuration: estimatedAudioDuration)
        return VStack(spacing: 0) {
            modeBar
            if isExam {
                ExamCountdownView(
                    duration: examDurationSeconds,
                    onExpire: { examTimeUp = true }
                )
                .id(examSession)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    examHeader(total: total, answered: answered)
                    ForEach(ExamCategory.allCases) { category in
                        let catSections = sections.filter { $0.category == category }
                        if !catSections.isEmpty {
                            let stat = categoryStats(catSections, category: category)
                            let isExpanded = expandedCategories.contains(category)
                            VStack(alignment: .leading, spacing: 10) {
                                Button {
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
                                            Text("\(stat.answered) / \(stat.total) 题")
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
                                if isExpanded {
                                    if category == .listening {
                                        ExamAudioCardView(
                                            exam: exam,
                                            audioEntry: ExamStore.shared.audio(for: exam),
                                            cache: audioCache,
                                            player: ExamAudioPlayer.shared,
                                            onPlayPause: { handlePlayPause() }
                                        )
                                    }
                                    ForEach(catSections) { section in
                                        sectionView(section, listeningStarts: listeningStarts)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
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
            if newMode == .exam {
                examAnswers = [:]
                examTimeUp = false
                examSession = UUID()
                expandedCategories = Set(ExamCategory.allCases)
            }
        }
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
                Text(isExam ? "已答 \(answered) / \(total)" : "已答 \(answered) / \(total)")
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

    @ViewBuilder
    private func sectionView(_ section: ExamOutlineSection, listeningStarts: [String: TimeInterval]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !section.title.isEmpty {
                Text(section.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(section.items) { item in
                switch item {
                case .material(let material):
                    ExamMaterialCard(material: material, playFrom: listeningStarts[material.id], onPlayFrom: { time in
                        play(from: time)
                    })
                case .question(let question):
                    ExamQuestionCard(
                        examID: examID,
                        question: question,
                        progress: progress,
                        isExam: isExam,
                        examSelection: examAnswers[question.id],
                        examLocked: examTimeUp,
                        onExamSelect: { index in examAnswers[question.id] = index }
                    )
                }
            }
        }
    }

    private func summaryText(paper: ExamPaper, total: Int, answered: Int) -> String {
        var parts: [String] = ["JLPT \(exam.tag ?? "")", "共 \(total) 题"]
        if answered > 0 { parts.append("已答 \(answered) 题") }
        return parts.joined(separator: " · ")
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

    private func play(from time: TimeInterval) {
        guard let entry = ExamStore.shared.audio(for: exam), let url = URL(string: entry.url) else { return }
        let start: (URL) -> Void = { local in
            if player.examID != examID {
                player.load(examID: examID, url: local)
            }
            player.seek(to: time)
            player.play()
        }
        if let local = audioCache.localURL(for: examID) {
            start(local)
        } else {
            ToolHaptic.tap()
            audioCache.ensureLocal(examID: examID, url: url, expectedBytes: Int64(entry.bytes ?? 0)) { result in
                if case .success(let local) = result {
                    start(local)
                }
            }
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

    private var examID: String { exam.examID ?? "" }

    var body: some View {
        let local = cache.hasLocal(examID)
        let isDownloading = cache.downloading.contains(examID)
        let progressValue = cache.progress[examID] ?? 0
        let isCurrent = player.examID == examID
        let failed = cache.failed.contains(examID) && !local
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
                    Text(examTimeText(isCurrent ? player.currentTime : 0) + " / " + examTimeText(isCurrent ? player.duration : 0))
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
                Slider(
                    value: Binding(
                        get: { min(player.currentTime, max(player.duration, 0.1)) },
                        set: { player.seek(to: $0) }
                    ),
                    in: 0...max(player.duration, 0.1)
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
    let playFrom: TimeInterval?
    let onPlayFrom: (TimeInterval) -> Void

    @State private var showScript = false
    @State private var showTranslation = false

    var body: some View {
        let block = material.block
        let isListening = material.category == .listening
        let title = examPlainText(block.title ?? "")
        let script = examPlainText(block.subtitle ?? "")
        let translation = examPlainText(block.translation ?? "")
        let passage = isListening ? title : (title.isEmpty ? script : title)
        return VStack(alignment: .leading, spacing: 10) {
            if isListening {
                HStack(spacing: 10) {
                    if let start = playFrom ?? material.startTime {
                        Button {
                            onPlayFrom(start)
                        } label: {
                            Label("播放本段", systemImage: "play.circle.fill")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(.brandAccent)
                    }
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
                    Text(script)
                        .font(.system(size: 15))
                        .lineSpacing(4)
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if !passage.isEmpty {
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
    let examID: String
    let question: ExamQuestion
    @ObservedObject var progress: ExamProgressStore
    let isExam: Bool
    let examSelection: Int?
    let examLocked: Bool
    let onExamSelect: (Int) -> Void

    var body: some View {
        let block = question.block
        let stem = examSingleLine(block.title ?? "")
        let options = (block.options ?? []).map { examSingleLine($0) }
        let correct = Int(block.rightAnswer ?? "") ?? -1
        let selected = isExam ? examSelection : progress.answer(examID: examID, questionID: question.id)
        let analysis = examPlainText(block.analysis ?? "")
        return VStack(alignment: .leading, spacing: 10) {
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
                    Text(stem)
                        .font(.system(size: 16))
                        .lineSpacing(3)
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !options.isEmpty {
                VStack(spacing: 8) {
                    ForEach(options.indices, id: \.self) { index in
                        optionRow(index: index, text: options[index], correct: correct, selected: selected, isExam: isExam, locked: examLocked)
                    }
                }
            }
            if !isExam, selected != nil, !analysis.isEmpty {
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
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }

    private func optionRow(index: Int, text: String, correct: Int, selected: Int?, isExam: Bool, locked: Bool) -> some View {
        let answered = selected != nil
        let isSelected = selected == index
        let isCorrect = index == correct
        var background = Color.softFill
        var iconName: String?
        if isExam {
            if isSelected {
                background = Color.brandAccent.opacity(0.16)
            }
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
            choose(index)
        } label: {
            HStack(spacing: 10) {
                Text("\(index + 1)")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 16, alignment: .leading)
                Text(text.isEmpty ? "—" : text)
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

    private func choose(_ index: Int) {
        if isExam {
            if examLocked { return }
            onExamSelect(index)
            return
        }
        guard progress.answer(examID: examID, questionID: question.id) == nil else { return }
        let correct = Int(question.block.rightAnswer ?? "") ?? -1
        if index == correct {
            ToolHaptic.success()
        } else {
            ToolHaptic.warning()
        }
        progress.setAnswer(examID: examID, questionID: question.id, option: index)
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
    let duration: TimeInterval
    let onExpire: () -> Void
    @State private var remaining: Int
    @State private var expired = false

    init(duration: TimeInterval, onExpire: @escaping () -> Void) {
        self.duration = duration
        self.onExpire = onExpire
        _remaining = State(initialValue: Int(duration))
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: expired ? "clock.badge.exclamationmark" : "timer")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(expired ? .brandAccent : .primary)
            Text(examTimeText(TimeInterval(max(remaining, 0))))
                .font(.system(size: 20, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(expired ? .brandAccent : .primary)
            Spacer(minLength: 0)
            Text(expired ? "时间到" : "剩余时间")
                .font(.system(size: 14))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            guard !expired, remaining > 0 else { return }
            remaining -= 1
            if remaining == 0 {
                expired = true
                onExpire()
            }
        }
    }
}
