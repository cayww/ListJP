import SwiftUI

/// 试卷详情：顶部听力播放器（按需下载 + 离线缓存），下方按「文字・語彙 / 文法 / 読解 / 聴解」展示
/// 材料与题目；作答后显示解析，答题记录保存在本机。
struct ExamDetailView: View {
    let exam: ExamIndexEntry

    @StateObject private var loader = ExamPaperLoader()
    @State private var expandedCategories: Set<ExamCategory> = []
    @ObservedObject private var audioCache = ExamAudioCache.shared
    private var player: ExamAudioPlayer { ExamAudioPlayer.shared }
    @ObservedObject private var progress = ExamProgressStore.shared

    private var examID: String { exam.examID ?? "" }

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
        let answered = progress.answeredCount(examID: examID)
        return VStack(spacing: 0) {
            ExamAudioCardView(
                exam: exam,
                audioEntry: ExamStore.shared.audio(for: exam),
                cache: audioCache,
                player: ExamAudioPlayer.shared,
                onPlayPause: { handlePlayPause() }
            )
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 8)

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
                                    ForEach(catSections) { section in
                                        sectionView(section)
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
            ProgressView(value: total > 0 ? Double(answered) / Double(total) : 0)
                .tint(.brandAccent)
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
                    if progress.answer(examID: examID, questionID: q.id) != nil { answered += 1 }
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
    private func sectionView(_ section: ExamOutlineSection) -> some View {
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
                    ExamMaterialCard(material: material, onPlayFrom: { time in
                        play(from: time)
                    })
                case .question(let question):
                    ExamQuestionCard(examID: examID, question: question, progress: progress)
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
                    if let start = material.startTime {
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

    var body: some View {
        let block = question.block
        let stem = examSingleLine(block.title ?? "")
        let options = (block.options ?? []).map { examSingleLine($0) }
        let correct = Int(block.rightAnswer ?? "") ?? -1
        let selected = progress.answer(examID: examID, questionID: question.id)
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
                        optionRow(index: index, text: options[index], correct: correct, selected: selected)
                    }
                }
            }
            if selected != nil && !analysis.isEmpty {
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

    private func optionRow(index: Int, text: String, correct: Int, selected: Int?) -> some View {
        let answered = selected != nil
        let isSelected = selected == index
        let isCorrect = index == correct
        var background = Color.softFill
        var iconName: String?
        if answered {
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
        .disabled(answered)
    }

    private func choose(_ index: Int) {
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
