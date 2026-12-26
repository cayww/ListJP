import SwiftUI

enum QuizScope: String, CaseIterable, Identifiable {
    case weak
    case starred
    case current

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weak: return "弱项词"
        case .starred: return "生词本"
        case .current: return "当前词单"
        }
    }
}

extension QuizScope {
    /// 各入口共用的范围取词，保证拼词与强化测试抽到同一批单词。
    @MainActor func words(in store: AppStore) -> [VocabWord] {
        switch self {
        case .weak:
            return store.state.wordStates.compactMap { id, state in
                guard state.hardness >= 2 else { return nil }
                return store.word(id)
            }
        case .starred:
            return store.starredWords()
        case .current:
            guard let t = store.currentTask else { return [] }
            return store.visibleWords(forList: t.listIndex)
        }
    }
}

enum QuizMode: String, CaseIterable, Identifiable {
    case wordToMeaning
    case meaningToWord
    case listening

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wordToMeaning: return "看词选义"
        case .meaningToWord: return "看义选词"
        case .listening: return "听音选义"
        }
    }
}

private struct QuizQuestion: Identifiable {
    let id = UUID()
    let word: VocabWord
    let mode: QuizMode
    let options: [String]
    let answerIndex: Int
}

/// 强化测试：从弱项词、生词本或当前词单抽题；答错提高「不会程度」，答对降低。
struct QuizView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    @State private var scope: QuizScope = .weak
    @State private var mode: QuizMode = .wordToMeaning
    @State private var questions: [QuizQuestion] = []
    @State private var index = 0
    @State private var selected: Int?
    @State private var correctCount = 0
    @State private var wrongWords: [VocabWord] = []
    @State private var finished = false
    @State private var showEmptyAlert = false
    @State private var detailWord: VocabWord?

    private var scopeWords: [VocabWord] {
        scope.words(in: store)
    }

    var body: some View {
        NavigationStack {
            Group {
                if questions.isEmpty {
                    setupView
                } else if finished {
                    resultView
                } else {
                    questionView
                }
            }
            .navigationTitle("强化测试")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
        .sheet(item: $detailWord) { word in
            DictionarySheet(word: word)
        }
    }

    // MARK: Setup

    private var setupView: some View {
        Form {
            Section("范围") {
                Picker("范围", selection: $scope) {
                    ForEach(QuizScope.allCases) { s in
                        Text(s.title).tag(s)
                    }
                }
                .pickerStyle(.segmented)
                Text("可用单词：\(scopeWords.count)")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            }

            Section("题型") {
                Picker("题型", selection: $mode) {
                    ForEach(QuizMode.allCases) { m in
                        Text(m.title).tag(m)
                    }
                }
            }

            Section {
                Button {
                    startQuiz()
                } label: {
                    Text("开始测试")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.accentFill)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            }
        }
        .alert("没有可用的单词", isPresented: $showEmptyAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text(emptyHint)
        }
    }

    private var emptyHint: String {
        switch scope {
        case .weak: return "先在单词行多点几次，把不会程度提到 2 以上。"
        case .starred: return "生词本还是空的。"
        case .current: return "当前词单暂无单词。"
        }
    }

    // MARK: Question

    private var questionView: some View {
        let q = questions[index]
        return VStack(spacing: 18) {
            VStack(spacing: 8) {
                HStack {
                    Text("第 \(index + 1) / \(questions.count) 题")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("正确 \(correctCount)")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.secondary)
                }
                ProgressView(value: Double(index + 1), total: Double(questions.count))
                    .tint(.brandAccent)
            }

            Spacer(minLength: 8)

            promptView(q)

            VStack(spacing: 10) {
                ForEach(Array(q.options.enumerated()), id: \.offset) { offset, option in
                    optionButton(offset: offset, text: option, question: q)
                }
            }

            Spacer(minLength: 8)

            if selected != nil {
                VStack(spacing: 10) {
                    Button {
                        detailWord = q.word
                    } label: {
                        Label("查看详情", systemImage: "text.magnifyingglass")
                            .font(.system(size: 16, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        advance()
                    } label: {
                        Text(index + 1 == questions.count ? "查看结果" : "下一题")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.accentFill)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
        .background(Color(.systemGroupedBackground))
        .onAppear { playIfNeeded(q) }
        .onChange(of: index) { _, _ in
            selected = nil
            if index < questions.count { playIfNeeded(questions[index]) }
        }
    }

    @ViewBuilder
    private func promptView(_ q: QuizQuestion) -> some View {
        switch q.mode {
        case .wordToMeaning:
            VStack(spacing: 6) {
                Text(q.word.w)
                    .font(.system(size: 34, weight: .semibold))
                    .multilineTextAlignment(.center)
                if q.word.k != q.word.w {
                    Text(q.word.k)
                        .font(.system(size: 16))
                        .foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)

        case .meaningToWord:
            Text(store.meaning(for: q.word))
                .font(.system(size: 20, weight: .medium))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 10)
                .padding(.vertical, 16)

        case .listening:
            VStack(spacing: 10) {
                Button {
                    play(q.word)
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 30))
                        .foregroundColor(.brandAccent)
                        .frame(width: 72, height: 72)
                        .background(Circle().fill(Color.card))
                }
                .buttonStyle(.plain)
                Text("轻点播放发音")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }

    private func optionButton(offset: Int, text: String, question q: QuizQuestion) -> some View {
        let answered = selected != nil
        let isCorrect = offset == q.answerIndex
        let isPicked = selected == offset
        var borderColor: Color = .clear
        var fillColor: Color = Color.card
        var textColor: Color = .primary
        var symbol: String? = nil

        if answered {
            if isCorrect {
                borderColor = .doneGreen
                fillColor = Color.doneGreen.opacity(0.10)
                textColor = .primary
                symbol = "checkmark.circle.fill"
            } else if isPicked {
                borderColor = .red
                fillColor = Color.red.opacity(0.10)
                textColor = .primary
                symbol = "xmark.circle.fill"
            } else {
                textColor = .secondary
            }
        }

        return Button {
            choose(offset, question: q)
        } label: {
            HStack(spacing: 10) {
                Text(text)
                    .font(.system(size: 16))
                    .foregroundColor(textColor)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let symbol {
                    optionSymbol(symbol, isCorrect: isCorrect)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(fillColor))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(borderColor, lineWidth: 1.2)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(answered)
    }

    /// 对错图标插入时轻微放大淡入并跳动一次；减弱动态效果或关闭界面动画时直接出现。
    @ViewBuilder
    private func optionSymbol(_ name: String, isCorrect: Bool) -> some View {
        let symbol = FeedbackSymbol(
            name: name,
            color: isCorrect ? .doneGreen : .red
        )
        if motionAllowed {
            symbol
                .transition(.scale(scale: 0.7).combined(with: .opacity))
        } else {
            symbol
        }
    }

    // MARK: Result

    private var resultView: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 6) {
                    Text("\(correctCount) / \(questions.count)")
                        .font(.system(size: 40, weight: .bold))
                        .monospacedDigit()
                    Text("答对 \(correctCount) 题")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                }
                .padding(.top, 16)

                if !wrongWords.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("错词")
                            .font(.system(size: 16, weight: .semibold))
                        ForEach(wrongWords) { word in
                            Button {
                                detailWord = word
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(word.w)
                                        .font(.system(size: 17, weight: .semibold))
                                    if word.k != word.w {
                                        Text(word.k)
                                            .font(.system(size: 13))
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer(minLength: 8)
                                    Text(store.meaning(for: word))
                                        .font(.system(size: 14))
                                        .foregroundColor(.secondary)
                                        .multilineTextAlignment(.trailing)
                                        .lineLimit(2)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(.secondary.opacity(0.6))
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
                }

                Button {
                    startQuiz()
                } label: {
                    Text("再来一组")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(.accentFill)

                Button("完成") { dismiss() }
                    .font(.system(size: 16))
            }
            .padding(20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: Logic

    private func startQuiz() {
        let candidates = scopeWords
        guard !candidates.isEmpty else {
            showEmptyAlert = true
            return
        }
        let picked = Array(candidates.shuffled().prefix(10))
        questions = picked.map { makeQuestion(for: $0) }
        index = 0
        selected = nil
        correctCount = 0
        wrongWords = []
        finished = false
    }

    private func makeQuestion(for word: VocabWord) -> QuizQuestion {
        let correctMeaning = store.meaning(for: word)
        let allWords = VocabStore.shared.words
        // 干扰项优先级：同级别 + 同词性 → 同级别 → 同词性 → 生词本 → 全词库。
        // 每层内部随机，凑够 3 个不同选项即停，通常不需要打乱整个词库。
        let tiers: [[VocabWord]] = [
            allWords.filter { $0.l == word.l && $0.p == word.p && $0.id != word.id },
            allWords.filter { $0.l == word.l && $0.id != word.id },
            allWords.filter { $0.p == word.p && $0.id != word.id },
            store.starredWords().filter { $0.id != word.id },
            allWords
        ]

        let correct: String
        let transform: (VocabWord) -> String
        switch mode {
        case .wordToMeaning, .listening:
            correct = correctMeaning
            transform = { store.meaning(for: $0) }
        case .meaningToWord:
            correct = word.w
            transform = { $0.w }
        }

        let wrong = collectDistractors(from: tiers, exclude: correct, transform: transform)
        var options = [correct] + wrong
        options.shuffle()
        let answerIndex = options.firstIndex(of: correct) ?? 0
        return QuizQuestion(word: word, mode: mode, options: options, answerIndex: answerIndex)
    }

    private func collectDistractors(
        from tiers: [[VocabWord]],
        exclude correct: String,
        transform: (VocabWord) -> String
    ) -> [String] {
        var wrong: [String] = []
        for tier in tiers {
            for candidate in tier.shuffled() {
                let value = transform(candidate)
                guard !value.isEmpty, value != correct, !wrong.contains(value) else { continue }
                wrong.append(value)
                if wrong.count == 3 { return wrong }
            }
        }
        return wrong
    }

    private func choose(_ offset: Int, question q: QuizQuestion) {
        guard selected == nil else { return }
        withAnimation(motionAllowed ? MotionSpec.quick : nil) {
            selected = offset
        }
        let correct = offset == q.answerIndex
        if correct {
            correctCount += 1
            ToolHaptic.success()
        } else {
            if !wrongWords.contains(where: { $0.id == q.word.id }) {
                wrongWords.append(q.word)
            }
            ToolHaptic.tap()
        }
        store.recordQuizAnswer(wordID: q.word.id, correct: correct)
    }

    private func advance() {
        if index + 1 < questions.count {
            index += 1
            selected = nil
        } else {
            finished = true
        }
    }

    private func playIfNeeded(_ q: QuizQuestion) {
        guard q.mode == .listening else { return }
        play(q.word)
    }

    private func play(_ word: VocabWord) {
        SpeechService.shared.speak(word: word, rate: store.settings.speechRate)
    }
}
