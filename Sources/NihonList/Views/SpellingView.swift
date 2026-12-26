import SwiftUI

private struct SpellTile: Identifiable, Equatable {
    let id: String
    let ch: String
}

private struct SavedSpellState {
    let tiles: [SpellTile]
    let picked: [String]
    let pickedTileIDs: [String]
    let solved: Bool
    let showHint: Bool
}

/// 拼词模式：给出释义与单词，用假名卡片按顺序拼出读音（从打乱的假名卡片中依次点选正确的下一个假名）。
struct SpellingView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tileNamespace

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    @State private var scope: QuizScope = .current
    @State private var queue: [VocabWord] = []
    @State private var index = 0
    @State private var tiles: [SpellTile] = []
    @State private var picked: [String] = []
    @State private var pickedTileIDs: [String] = []
    @State private var wrongTileID: String?
    @State private var shakeCounts: [String: Int] = [:]
    @State private var solved = false
    @State private var correctCount = 0
    @State private var wrongCount = 0
    @State private var showHint = false
    @State private var savedStates: [Int: SavedSpellState] = [:]
    @State private var detailWord: VocabWord?
    @State private var started = false
    @State private var showEmptyAlert = false

    private static let kanaPool = Array("あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわをんがぎぐげござじずぜぞだでどばびぶべぼぱぴぷぺぽっゃゅょーアイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワヲン")

    private var wideLayout: Bool { horizontalSizeClass == .regular }
    private var contentMaxWidth: CGFloat { wideLayout ? 720 : .infinity }
    private var tileColumns: Int { wideLayout ? 8 : 5 }

    private var scopeWords: [VocabWord] {
        scope.words(in: store)
    }

    private var current: VocabWord? {
        index >= 0 && index < queue.count ? queue[index] : nil
    }

    private var target: [String] {
        guard let w = current else { return [] }
        return w.k.filter { !$0.isWhitespace }.map { String($0) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if !started {
                    setupView
                } else if let w = current {
                    questionView(w)
                } else {
                    summaryView
                }
            }
            .navigationTitle("拼词模式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .alert("没有可用的单词", isPresented: $showEmptyAlert) {
                Button("好", role: .cancel) {}
            } message: {
                Text(emptyHint)
            }
            .sheet(item: $detailWord) { word in
                DictionarySheet(word: word)
            }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: Setup

    private var setupView: some View {
        Form {
            Section("范围") {
                Picker("范围", selection: $scope) {
                    ForEach(QuizScope.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                Text("可用单词：\(scopeWords.count) 个")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            }

            Section {
                Button {
                    startSpelling()
                } label: {
                    Text("开始拼词")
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
        switch scope {
        case .weak: return "先在单词行多点几次，把不会程度提到 2 以上。"
        case .starred: return "生词本还是空的。"
        case .current: return "当前词单暂无单词。"
        }
    }

    private func questionView(_ w: VocabWord) -> some View {
        let chars = target
        return VStack(spacing: 0) {
            VStack(spacing: 8) {
                Text("第 \(index + 1) / \(queue.count) 题")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                Text(store.meaning(for: w))
                    .font(.system(size: 24, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 26)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 24)
            .frame(maxWidth: .infinity)

            // 假名槽位
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(chars.enumerated()), id: \.offset) { i, _ in
                        let isPicked = i < picked.count
                        let hint = showHint && i == picked.count
                        let hintChar = hint ? chars[i] : ""
                        let matchedID: String? = (isPicked && i < pickedTileIDs.count)
                            ? "spell-\(pickedTileIDs[i])"
                            : nil
                        slotCell(
                            text: isPicked ? picked[i] : (hintChar.isEmpty ? " " : hintChar),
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
                solvedAnswerView(w)
                    .padding(.top, 14)
            } else {
                Text("点选假名拼出读音")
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
                            .font(.system(size: 24, weight: .medium))
                            .foregroundColor(.primary)
                            .frame(maxWidth: .infinity, minHeight: 52)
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
                    Button {
                        detailWord = w
                    } label: {
                        Label("查看详情", systemImage: "text.magnifyingglass")
                    }
                    .buttonStyle(.bordered)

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
                    .disabled(picked.count >= chars.count)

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
            .font(.system(size: 26, weight: .medium))
            .foregroundColor(isPicked ? .brandBlue : (isHint ? .secondary : .clear))
            .frame(minWidth: 36, minHeight: 48)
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

    /// 拼写完成后同时展示书写形（汉字/混合）与假名形，并附音调。
    private func solvedAnswerView(_ w: VocabWord) -> some View {
        let hasKanjiForm = w.w != w.k
        let accent = w.a?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return VStack(spacing: 6) {
            Text("✓ 正确")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.doneGreen)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if hasKanjiForm {
                    Text(w.w)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundColor(.primary)
                    Text(w.k)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(.secondary)
                } else {
                    Text(w.k)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundColor(.primary)
                }
                if !accent.isEmpty {
                    Text(accent)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.brandAccent)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
        }
    }

    private var summaryView: some View {
        VStack(spacing: 16) {
            CompletionSeal()
            Text("拼词练习完成")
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
        guard !scopeWords.isEmpty else {
            showEmptyAlert = true
            return
        }
        started = true
        restart()
    }

    private func restart() {
        queue = scopeWords.shuffled()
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
        var items: [SpellTile] = chars.enumerated().map { SpellTile(id: "t\($0.offset)", ch: String($0.element)) }
        let extraCount = max(2, min(4, 10 - chars.count))
        for i in 0..<extraCount {
            let ch = String(Self.kanaPool.randomElement() ?? "あ")
            items.append(SpellTile(id: "x\(i)", ch: ch))
        }
        tiles = items.shuffled()
    }

    private func saveCurrent() {
        guard current != nil else { return }
        savedStates[index] = SavedSpellState(
            tiles: tiles,
            picked: picked,
            pickedTileIDs: pickedTileIDs,
            solved: solved,
            showHint: showHint
        )
    }

    private func handleTap(_ tile: SpellTile) {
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
