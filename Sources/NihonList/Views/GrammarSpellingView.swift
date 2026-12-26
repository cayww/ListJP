import SwiftUI

private struct GrammarSpellTile: Identifiable, Equatable {
    let id: String
    let ch: String
}

private struct SavedGrammarSpellState {
    let tiles: [GrammarSpellTile]
    let picked: [String]
    let pickedTileIDs: [String]
    let solved: Bool
    let showHint: Bool
}

/// 拼句模式：使用内置润色题库，给出简短中文线索（有例句时显示挖空例句），
/// 从打乱的假名卡片中按顺序拼出答案（与单词拼词模式一致）。
struct GrammarSpellingView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tileNamespace

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    @State private var scope: GrammarQuizScope = .current
    @State private var queue: [GrammarSpellingItem] = []
    @State private var index = 0
    @State private var tiles: [GrammarSpellTile] = []
    @State private var picked: [String] = []
    @State private var pickedTileIDs: [String] = []
    @State private var wrongTileID: String?
    @State private var shakeCounts: [String: Int] = [:]
    @State private var solved = false
    @State private var correctCount = 0
    @State private var wrongCount = 0
    @State private var showHint = false
    @State private var savedStates: [Int: SavedGrammarSpellState] = [:]
    @State private var detailPoint: GrammarPoint?
    @State private var started = false
    @State private var showEmptyAlert = false

    private var wideLayout: Bool { horizontalSizeClass == .regular }
    private var contentMaxWidth: CGFloat { wideLayout ? 720 : .infinity }
    private var tileColumns: Int { wideLayout ? 8 : 5 }

    /// 干扰项字符池：取自题库全部答案的假名，保证候选字符贴近语法读音。
    private static let kanaPool: [String] = Array(Set(
        GrammarSpellingBank.shared.items.flatMap { $0.answerKana.map(String.init) }
    ))

    private var scopePoints: [GrammarPoint] {
        scope.points(in: store)
    }

    /// 当前范围在拼句题库中实际可练的题目（同读音去重，题目数与实际轮次一致）。
    private var scopeItems: [GrammarSpellingItem] {
        var seen = Set<String>()
        var list: [GrammarSpellingItem] = []
        for item in GrammarSpellingBank.shared.items(for: scopePoints) where !item.answerKana.isEmpty {
            if seen.insert(item.answerKana).inserted {
                list.append(item)
            }
        }
        return list
    }

    private var current: GrammarSpellingItem? {
        index >= 0 && index < queue.count ? queue[index] : nil
    }

    /// 需要用户拼出的假名序列（题库答案均为纯假名读音）。
    private var target: [String] {
        guard let item = current else { return [] }
        return item.answerKana.map(String.init)
    }

    var body: some View {
        NavigationStack {
            Group {
                if !started {
                    setupView
                } else if let item = current {
                    questionView(item)
                } else if queue.isEmpty {
                    emptyView
                } else {
                    summaryView
                }
            }
            .navigationTitle("拼句模式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .alert("没有可用的题目", isPresented: $showEmptyAlert) {
                Button("好", role: .cancel) {}
            } message: {
                Text(emptyHint)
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
        .presentationDragIndicator(.visible)
    }

    // MARK: Setup

    private var setupView: some View {
        Form {
            Section("范围") {
                Picker("范围", selection: $scope) {
                    ForEach(GrammarQuizScope.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                Text("可拼句：\(scopeItems.count) 题")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            }

            Section {
                Button {
                    startSpelling()
                } label: {
                    Text("开始拼句")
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
    }

    private var emptyHint: String {
        if scopePoints.isEmpty {
            switch scope {
            case .weak: return "先在语法行多点几次，把不熟次数提到 2 以上。"
            case .starred: return "语法本还是空的。"
            case .current: return "当前语法任务暂无可用语法。"
            }
        }
        return "当前范围的语法暂未收录拼句题目。"
    }

    private var emptyView: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.grid.3x3")
                .font(.system(size: 44))
                .foregroundColor(.secondary)
            Text("当前范围没有可拼句的题目")
                .font(.system(size: 16, weight: .medium))
            Button("返回列表") { dismiss() }
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func questionView(_ item: GrammarSpellingItem) -> some View {
        let target = self.target
        let userCount = target.count
        let answerText = item.answer == item.answerKana ? item.answer : "\(item.answer)（\(item.answerKana)）"
        return VStack(spacing: 0) {
            VStack(spacing: 10) {
                Text("第 \(index + 1) / \(queue.count) 题")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                Text(item.question)
                    .font(.system(size: 21, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .fixedSize(horizontal: false, vertical: true)
                if let patternPrompt = item.patternPrompt, !patternPrompt.isEmpty {
                    contextText(patternPrompt)
                        .font(.system(size: 17, weight: .medium))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.softFill)
                        )
                        .padding(.horizontal, 20)
                        .padding(.top, 2)
                }
                HStack(spacing: 6) {
                    Text(item.level)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.brandAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.brandAccent.opacity(0.12)))
                    if !item.category.isEmpty {
                        Text(item.category)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                }

                if let context = item.context, !context.isEmpty {
                    VStack(spacing: 4) {
                        contextText(context)
                            .font(.system(size: 16))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        if solved, let zh = item.contextZh, !zh.isEmpty {
                            Text(zh)
                                .font(.system(size: 14))
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.softFill)
                    )
                    .padding(.horizontal, 20)
                    .padding(.top, 2)
                }
            }
            .padding(.top, 22)

            // 假名槽位
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(target.enumerated()), id: \.offset) { ordinal, ch in
                        let isPicked = ordinal < picked.count
                        let hint = showHint && ordinal == picked.count
                        let hintChar = hint ? ch : ""
                        let matchedID: String? = (isPicked && ordinal < pickedTileIDs.count)
                            ? "spell-\(pickedTileIDs[ordinal])"
                            : nil
                        slotCell(
                            text: isPicked ? picked[ordinal] : (hintChar.isEmpty ? " " : hintChar),
                            isPicked: isPicked,
                            isHint: hint,
                            matchedID: matchedID
                        )
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.top, 24)

            if solved {
                VStack(spacing: 8) {
                    Text("✓ 正确：\(answerText)")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.doneGreen)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)

                    if let point = GrammarStore.shared.point(id: item.id) {
                        let connections = grammarConnections(for: point)
                        if !connections.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("接续")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.secondary)
                                ForEach(connections, id: \.self) { conn in
                                    Text(conn)
                                        .font(.system(size: 15))
                                        .foregroundColor(.primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.softFill)
                            )
                            .padding(.horizontal, 20)
                        }
                    }
                }
                .padding(.top, 14)
            } else {
                Text("点选假名拼出答案")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .padding(.top, 14)
            }

            Spacer(minLength: 10)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: tileColumns), spacing: 10) {
                ForEach(tiles) { tile in
                    Button {
                        handleTap(tile)
                    } label: {
                        Text(tile.ch)
                            .font(.system(size: 22, weight: .medium))
                            .foregroundColor(.primary)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(wrongTileID == tile.id ? Color.red.opacity(0.22) : Color.softFill)
                            )
                            .matchedGeometryEffect(id: "spell-\(tile.id)", in: tileNamespace)
                            .modifier(ShakeEffect(animatableData: CGFloat(shakeCounts[tile.id] ?? 0)))
                    }
                    .buttonStyle(.plain)
                    .disabled(solved)
                }
            }
            .padding(.horizontal, 16)
            .animation(motionAllowed ? MotionSpec.state : nil, value: tiles.count)

            HStack(spacing: 10) {
                Button {
                    goPrevious()
                } label: {
                    Label("上一题", systemImage: "chevron.left")
                }
                .buttonStyle(.bordered)
                .disabled(index == 0)

                if solved {
                    if GrammarStore.shared.point(id: item.id) != nil {
                        Button {
                            detailPoint = GrammarStore.shared.point(id: item.id)
                        } label: {
                            Label("查看详情", systemImage: "text.magnifyingglass")
                        }
                        .buttonStyle(.bordered)
                    }

                    Button {
                        advance()
                    } label: {
                        Label(index + 1 < queue.count ? "下一个" : "完成", systemImage: "chevron.right")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.accentFill)
                } else {
                    Button {
                        showHint = true
                    } label: {
                        Label("提示", systemImage: "lightbulb")
                    }
                    .buttonStyle(.bordered)
                    .disabled(picked.count >= userCount)

                    Button {
                        advance()
                    } label: {
                        Label(index + 1 < queue.count ? "跳过" : "结束", systemImage: "forward.end")
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.top, 14)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: contentMaxWidth)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func slotCell(
        text: String,
        isPicked: Bool,
        isHint: Bool,
        matchedID: String?
    ) -> some View {
        let base = Text(text)
            .font(.system(size: 24, weight: .medium))
            .foregroundColor(isPicked ? .brandBlue : (isHint ? .secondary : .clear))
            .frame(minWidth: 34, minHeight: 46)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHint ? Color.brandBlue.opacity(0.07) : Color.softFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isHint ? Color.brandBlue.opacity(0.4) : Color.clear, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            )
        if let matchedID {
            base.matchedGeometryEffect(id: matchedID, in: tileNamespace)
        } else {
            base
        }
    }

    /// 语法的接续列表（按义项去重，保持原顺序）。
    private func grammarConnections(for point: GrammarPoint) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for sense in point.senses {
            let text = sense.connection.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty, seen.insert(text).inserted {
                result.append(text)
            }
        }
        return result
    }

    /// 把例句中的挖空（＿＿＿）渲染成朱色，其余保持正文样式。
    private func contextText(_ raw: String) -> Text {
        let parts = raw.components(separatedBy: "＿＿＿")
        guard parts.count > 1 else { return Text(raw) }
        var result = Text("")
        for (i, part) in parts.enumerated() {
            if i > 0 {
                result = result + Text("＿＿＿").foregroundStyle(Color.brandAccent)
            }
            result = result + Text(part)
        }
        return result
    }

    private var summaryView: some View {
        VStack(spacing: 16) {
            CompletionSeal()
            Text("拼句练习完成")
                .font(.system(size: 22, weight: .bold))
            Text("正确 \(correctCount) 题 · 错误 \(wrongCount) 次")
                .font(.system(size: 15))
                .foregroundColor(.secondary)
            HStack(spacing: 12) {
                if !queue.isEmpty {
                    Button("上一题") { goPrevious() }
                        .buttonStyle(.bordered)
                }
                Button("再来一轮") { restart() }
                    .buttonStyle(.borderedProminent)
                Button("返回列表") { dismiss() }
                    .buttonStyle(.bordered)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func startSpelling() {
        guard !scopeItems.isEmpty else {
            showEmptyAlert = true
            return
        }
        started = true
        restart()
    }

    private func restart() {
        // 只取所选范围、题库已收录的条目；同一读音只保留一题，避免一轮里出现重复答案。
        queue = scopeItems.shuffled()
        index = 0
        correctCount = 0
        wrongCount = 0
        savedStates = [:]
        loadCurrent()
    }

    /// 载入当前题：优先恢复该题已保存的作答进度，否则生成新卡片。
    private func loadCurrent() {
        wrongTileID = nil
        shakeCounts = [:]
        guard current != nil else {
            tiles = []
            picked = []
            pickedTileIDs = []
            solved = false
            showHint = false
            return
        }
        if let saved = savedStates[index] {
            tiles = saved.tiles
            picked = saved.picked
            pickedTileIDs = saved.pickedTileIDs
            solved = saved.solved
            showHint = saved.showHint
            return
        }
        picked = []
        pickedTileIDs = []
        solved = false
        showHint = false
        let chars = target
        guard !chars.isEmpty else {
            tiles = []
            return
        }
        var items: [GrammarSpellTile] = chars.enumerated().map { GrammarSpellTile(id: "t\($0.offset)", ch: $0.element) }
        let extraCount = max(2, min(4, 10 - chars.count))
        for i in 0..<extraCount {
            let ch = Self.kanaPool.randomElement() ?? "あ"
            items.append(GrammarSpellTile(id: "x\(i)", ch: ch))
        }
        tiles = items.shuffled()
    }

    private func saveCurrent() {
        guard current != nil else { return }
        savedStates[index] = SavedGrammarSpellState(
            tiles: tiles,
            picked: picked,
            pickedTileIDs: pickedTileIDs,
            solved: solved,
            showHint: showHint
        )
    }

    private func handleTap(_ tile: GrammarSpellTile) {
        guard !solved, current != nil else { return }
        let chars = target
        guard picked.count < chars.count else { return }
        let expected = chars[picked.count]
        if tile.ch == expected {
            withAnimation(motionAllowed ? MotionSpec.selection : nil) {
                picked.append(tile.ch)
                pickedTileIDs.append(tile.id)
                tiles.removeAll { $0.id == tile.id }
                if picked.count == chars.count {
                    solved = true
                    correctCount += 1
                }
            }
            ToolHaptic.tap()
            if picked.count == chars.count {
                ToolHaptic.success()
            }
        } else {
            wrongCount += 1
            ToolHaptic.warning()
            if motionAllowed {
                withAnimation(MotionSpec.quick) { wrongTileID = tile.id }
                withAnimation(.linear(duration: 0.28)) {
                    shakeCounts[tile.id, default: 0] += 1
                }
            } else {
                wrongTileID = tile.id
            }
            let tid = tile.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                if wrongTileID == tid { wrongTileID = nil }
            }
        }
    }

    private func advance() {
        saveCurrent()
        index += 1
        loadCurrent()
    }

    private func goPrevious() {
        if index >= queue.count {
            guard !queue.isEmpty else { return }
            index = queue.count - 1
            loadCurrent()
            return
        }
        guard index > 0 else { return }
        saveCurrent()
        index -= 1
        loadCurrent()
    }
}
