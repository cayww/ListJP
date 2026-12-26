import SwiftUI

enum GrammarQuizScope: String, CaseIterable, Identifiable {
    case weak
    case starred
    case current

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weak: return "弱项语法"
        case .starred: return "语法本"
        case .current: return "当前任务"
        }
    }
}

extension GrammarQuizScope {
    /// 各入口共用的范围取语法，保证拼句与强化测试抽到同一批语法。
    @MainActor func points(in store: AppStore) -> [GrammarPoint] {
        switch self {
        case .weak:
            return GrammarStore.shared.items.filter { store.grammarHardness($0.id) >= 2 }
        case .starred:
            return store.starredGrammarPoints()
        case .current:
            guard let task = store.currentGrammarTask else { return [] }
            return store.grammarVisiblePoints(for: task).filter { !store.grammarState($0.id).mastered }
        }
    }
}

enum GrammarQuizMode: String, CaseIterable, Identifiable {
    case patternToMeaning
    case meaningToPattern

    var id: String { rawValue }

    var title: String {
        switch self {
        case .patternToMeaning: return "看句型选含义"
        case .meaningToPattern: return "看含义选句型"
        }
    }
}

private struct GrammarQuizQuestion: Identifiable {
    let id = UUID()
    let point: GrammarPoint
    let mode: GrammarQuizMode
    let options: [String]
    let answerIndex: Int
}

/// 语法强化测试：从弱项语法、语法本或当前任务抽题；答错提高「不熟次数」，答对降低。
struct GrammarQuizView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    @State private var scope: GrammarQuizScope = .weak
    @State private var mode: GrammarQuizMode = .patternToMeaning
    @State private var questions: [GrammarQuizQuestion] = []
    @State private var index = 0
    @State private var selected: Int?
    @State private var correctCount = 0
    @State private var wrongPoints: [GrammarPoint] = []
    @State private var finished = false
    @State private var showEmptyAlert = false
    @State private var detailPoint: GrammarPoint?

    private var scopePoints: [GrammarPoint] {
        scope.points(in: store)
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

    // MARK: Setup

    private var setupView: some View {
        Form {
            Section("范围") {
                Picker("范围", selection: $scope) {
                    ForEach(GrammarQuizScope.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                Text("可用语法：\(scopePoints.count) 条")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            }

            Section("题型") {
                Picker("题型", selection: $mode) {
                    ForEach(GrammarQuizMode.allCases) { item in
                        Text(item.title).tag(item)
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
        .alert("没有可用的语法", isPresented: $showEmptyAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text(emptyHint)
        }
    }

    private var emptyHint: String {
        switch scope {
        case .weak: return "先在语法行多点几次，把不熟次数提到 2 以上。"
        case .starred: return "语法本还是空的。"
        case .current: return "当前语法任务暂无可用语法。"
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
                        detailPoint = q.point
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
        .onChange(of: index) { _, _ in
            selected = nil
        }
    }

    @ViewBuilder
    private func promptView(_ q: GrammarQuizQuestion) -> some View {
        switch q.mode {
        case .patternToMeaning:
            VStack(spacing: 8) {
                Text(q.point.pattern)
                    .font(.system(size: 32, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(promptSubtitle(q.point))
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)

        case .meaningToPattern:
            Text(meaningText(q.point))
                .font(.system(size: 20, weight: .medium))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 10)
                .padding(.vertical, 16)
        }
    }

    private func optionButton(offset: Int, text: String, question q: GrammarQuizQuestion) -> some View {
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

                if !wrongPoints.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("错题")
                            .font(.system(size: 16, weight: .semibold))
                        ForEach(wrongPoints) { point in
                            Button {
                                detailPoint = point
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(point.pattern)
                                        .font(.system(size: 17, weight: .semibold))
                                    Spacer(minLength: 8)
                                    Text(meaningText(point))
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
        let candidates = scopePoints
        guard !candidates.isEmpty else {
            showEmptyAlert = true
            return
        }
        let picked = Array(candidates.shuffled().prefix(10))
        questions = picked.map { makeQuestion(for: $0) }
        index = 0
        selected = nil
        correctCount = 0
        wrongPoints = []
        finished = false
    }

    private func makeQuestion(for point: GrammarPoint) -> GrammarQuizQuestion {
        let all = GrammarStore.shared.items
        // 干扰项优先级：同级别 + 同分类 → 同级别 → 同分类 → 全语法库。
        // 每层内部随机，凑够 3 个不同选项即停，通常不需要打乱整个语法库。
        let tiers: [[GrammarPoint]] = [
            all.filter { $0.level == point.level && $0.category == point.category && $0.id != point.id },
            all.filter { $0.level == point.level && $0.id != point.id },
            all.filter { $0.category == point.category && $0.id != point.id },
            all
        ]

        let correct: String
        let transform: (GrammarPoint) -> String
        switch mode {
        case .patternToMeaning:
            correct = meaningText(point)
            transform = { meaningText($0) }
        case .meaningToPattern:
            correct = point.pattern
            transform = { $0.pattern }
        }

        let wrong = collectDistractors(from: tiers, exclude: correct, transform: transform)
        var options = [correct] + wrong
        options.shuffle()
        let answerIndex = options.firstIndex(of: correct) ?? 0
        return GrammarQuizQuestion(point: point, mode: mode, options: options, answerIndex: answerIndex)
    }

    private func collectDistractors(
        from tiers: [[GrammarPoint]],
        exclude correct: String,
        transform: (GrammarPoint) -> String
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

    private func meaningText(_ point: GrammarPoint) -> String {
        let meaning = point.displayMeaning.trimmingCharacters(in: .whitespacesAndNewlines)
        return meaning.isEmpty ? point.category : meaning
    }

    private func promptSubtitle(_ point: GrammarPoint) -> String {
        var parts = [point.level]
        if !point.category.isEmpty { parts.append(point.category) }
        if !point.kana.isEmpty && point.kana != point.pattern { parts.append(point.kana) }
        return parts.joined(separator: " · ")
    }

    private func choose(_ offset: Int, question q: GrammarQuizQuestion) {
        guard selected == nil else { return }
        withAnimation(motionAllowed ? MotionSpec.quick : nil) {
            selected = offset
        }
        let correct = offset == q.answerIndex
        if correct {
            correctCount += 1
            ToolHaptic.success()
        } else {
            if !wrongPoints.contains(where: { $0.id == q.point.id }) {
                wrongPoints.append(q.point)
            }
            ToolHaptic.tap()
        }
        store.recordGrammarQuizAnswer(pointID: q.point.id, correct: correct)
    }

    private func advance() {
        if index + 1 < questions.count {
            index += 1
            selected = nil
        } else {
            finished = true
        }
    }
}
