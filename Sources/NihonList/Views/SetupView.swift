import SwiftUI

/// 首次进入引导：默认启用记单词，记语法可按需开启；右上角「开始」一次创建所选计划。
struct SetupView: View {
    @EnvironmentObject var store: AppStore

    @State private var wordEnabled = true
    @State private var grammarEnabled = false

    @State private var wordLevel: JLPTLevel = .n5
    @State private var selectedDeckID: String? = nil
    @State private var wordCollectionID: String? = nil
    @State private var wordListCount: Int = 15
    @State private var wordSequential: Bool = false
    @State private var wordReviewPreset: ReviewPreset = .standard

    @State private var grammarLevel: String = GrammarStore.shared.levels.first ?? "N5"
    @State private var grammarCollectionID: String? = nil
    @State private var grammarListCount: Int = 15
    @State private var grammarSequential: Bool = false
    @State private var grammarReviewPreset: ReviewPreset = .standard

    @State private var wordExpanded = false
    @State private var grammarExpanded = false

    @State private var didInit = false

    private var canStart: Bool { wordEnabled || grammarEnabled }

    private var selectedDeck: CustomDeck? {
        guard let selectedDeckID else { return nil }
        return store.state.customDecks.first(where: { $0.id == selectedDeckID })
    }

    private var selectedWordCollection: VocabCollection? {
        guard let wordCollectionID else { return nil }
        return VocabStore.shared.collection(id: wordCollectionID)
    }

    private var selectedGrammarCollection: GrammarCollection? {
        guard let grammarCollectionID else { return nil }
        return GrammarStore.shared.collection(id: grammarCollectionID)
    }

    private var wordTotal: Int {
        if let selectedWordCollection { return VocabStore.shared.words(in: selectedWordCollection).count }
        return selectedDeck?.words.count ?? wordLevel.wordCount
    }
    private var wordPerList: Int { max(1, Int(ceil(Double(wordTotal) / Double(max(1, wordListCount))))) }
    private var wordActualLists: Int { wordTotal == 0 ? 0 : Int(ceil(Double(wordTotal) / Double(wordPerList))) }
    private var wordReviewOffsets: [Int] { wordReviewPreset.offsets }
    private var wordTotalDays: Int { wordActualLists + (wordReviewOffsets.max() ?? 15) }
    private var wordSummaryTitle: String {
        selectedWordCollection?.name ?? selectedDeck?.name ?? wordLevel.title
    }
    private var wordSummaryDetail: String {
        "\(wordTotal) 词 · \(wordActualLists) 个词单 · \(wordReviewPreset.shortTitle)间隔 · 计划 \(wordTotalDays) 天"
    }

    private var grammarTotal: Int {
        if let selectedGrammarCollection { return GrammarStore.shared.points(ids: selectedGrammarCollection.ids).count }
        return GrammarStore.shared.points(level: grammarLevel).count
    }
    private var grammarPerList: Int { max(1, Int(ceil(Double(grammarTotal) / Double(max(1, grammarListCount))))) }
    private var grammarActualLists: Int { grammarTotal == 0 ? 0 : Int(ceil(Double(grammarTotal) / Double(grammarPerList))) }
    private var grammarReviewOffsets: [Int] { grammarReviewPreset.offsets }
    private var grammarTotalDays: Int { grammarActualLists + (grammarReviewOffsets.max() ?? 15) }
    private var grammarSummaryDetail: String {
        "\(grammarTotal) 条 · \(grammarActualLists) 组 · \(grammarReviewPreset.shortTitle)间隔 · 计划 \(grammarTotalDays) 天"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("记单词", isOn: $wordEnabled)
                    Toggle("记语法", isOn: $grammarEnabled)
                } header: {
                    Text("学习内容")
                } footer: {
                    if !canStart {
                        Text("请至少开启一项。")
                    }
                }

                if wordEnabled {
                    Section {
                        summaryButton(
                            title: wordSummaryTitle,
                            detail: wordSummaryDetail,
                            expanded: wordExpanded
                        ) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                wordExpanded.toggle()
                            }
                        }
                    } header: {
                        Text("记单词设置")
                    }

                    if wordExpanded {
                        WordPlanSections(
                            level: $wordLevel,
                            selectedDeckID: $selectedDeckID,
                            selectedCollectionID: $wordCollectionID,
                            listCount: $wordListCount,
                            sequential: $wordSequential,
                            reviewPreset: $wordReviewPreset,
                            reviewHeader: grammarEnabled ? "单词复习间隔" : "复习间隔"
                        )
                    }
                }

                if grammarEnabled {
                    Section {
                        summaryButton(
                            title: selectedGrammarCollection?.name ?? GrammarStore.levelTitle(grammarLevel),
                            detail: grammarSummaryDetail,
                            expanded: grammarExpanded
                        ) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                grammarExpanded.toggle()
                            }
                        }
                    } header: {
                        Text("记语法设置")
                    }

                    if grammarExpanded {
                        GrammarPlanSections(
                            level: $grammarLevel,
                            selectedCollectionID: $grammarCollectionID,
                            listCount: $grammarListCount,
                            sequential: $grammarSequential,
                            reviewPreset: $grammarReviewPreset,
                            reviewHeader: wordEnabled ? "语法复习间隔" : "复习间隔"
                        )
                    }
                }
            }
            .readableFormWidth()
            .navigationTitle("NihonList")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("开始") { start() }
                        .font(.system(size: 17, weight: .semibold))
                        .disabled(!canStart || (wordEnabled && wordTotal == 0) || (grammarEnabled && grammarTotal == 0))
                }
            }
        }
        .onAppear {
            guard !didInit else { return }
            didInit = true
            if let deckID = store.activeDeckID {
                selectedDeckID = deckID
            } else if let lv = store.activeLevel {
                wordLevel = lv
            }
            let preferred = store.settings.grammarDefaultLevel
            if GrammarStore.shared.levels.contains(preferred) {
                grammarLevel = preferred
            }
        }
        .onChange(of: wordEnabled) { _, isOn in
            if !isOn { wordExpanded = false }
        }
        .onChange(of: grammarEnabled) { _, isOn in
            if !isOn { grammarExpanded = false }
        }
    }

    private func summaryButton(
        title: String,
        detail: String,
        expanded: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(detail)
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }
                Spacer(minLength: 6)
                HStack(spacing: 4) {
                    Text(expanded ? "收起" : "展开")
                        .font(.system(size: 15))
                        .foregroundColor(.brandAccent)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                }
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func start() {
        let wordOn = wordEnabled
        let grammarOn = grammarEnabled
        guard wordOn || grammarOn else { return }

        store.updateSettings {
            $0.studyModeRaw = (wordOn ? StudyMode.words : .grammar).rawValue
        }
        withAnimation {
            if wordOn {
                if let collection = selectedWordCollection {
                    _ = store.startCollectionPlan(
                        collectionID: collection.id,
                        totalLists: wordListCount,
                        sequential: wordSequential,
                        reviewOffsets: wordReviewPreset.offsets
                    )
                } else if let deck = selectedDeck {
                    _ = store.startCustomDeckPlan(
                        deckID: deck.id,
                        totalLists: wordListCount,
                        sequential: wordSequential,
                        reviewOffsets: wordReviewPreset.offsets
                    )
                } else {
                    _ = store.startPlan(
                        level: wordLevel,
                        totalLists: wordListCount,
                        sequential: wordSequential,
                        reviewOffsets: wordReviewPreset.offsets
                    )
                }
            }
            if grammarOn {
                if let collection = selectedGrammarCollection {
                    _ = store.startGrammarCollectionPlan(
                        collectionID: collection.id,
                        totalLists: grammarListCount,
                        sequential: grammarSequential,
                        reviewOffsets: grammarReviewPreset.offsets
                    )
                } else {
                    _ = store.startGrammarPlan(
                        level: grammarLevel,
                        totalLists: grammarListCount,
                        sequential: grammarSequential,
                        reviewOffsets: grammarReviewPreset.offsets
                    )
                }
            }
        }
    }
}

/// 独立的单词计划设置页（仅创建语法计划后切到记单词且尚无单词计划时使用）。
struct WordSetupView: View {
    @EnvironmentObject var store: AppStore

    @State private var level: JLPTLevel = .n5
    @State private var selectedDeckID: String? = nil
    @State private var selectedCollectionID: String? = nil
    @State private var listCount: Int = 15
    @State private var sequential: Bool = false
    @State private var reviewPreset: ReviewPreset = .standard
    @State private var didInit = false

    private var selectedDeck: CustomDeck? {
        guard let selectedDeckID else { return nil }
        return store.state.customDecks.first(where: { $0.id == selectedDeckID })
    }
    private var selectedCollection: VocabCollection? {
        guard let selectedCollectionID else { return nil }
        return VocabStore.shared.collection(id: selectedCollectionID)
    }
    private var total: Int {
        if let selectedCollection { return VocabStore.shared.words(in: selectedCollection).count }
        return selectedDeck?.words.count ?? level.wordCount
    }

    var body: some View {
        Form {
            WordPlanSections(
                level: $level,
                selectedDeckID: $selectedDeckID,
                selectedCollectionID: $selectedCollectionID,
                listCount: $listCount,
                sequential: $sequential,
                reviewPreset: $reviewPreset
            )
        }
        .readableFormWidth()
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(alignment: .center) {
                Text("单词学习计划")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer(minLength: 8)
                Button("开始") { start() }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(total == 0 ? .secondary : .brandAccent)
                    .disabled(total == 0)
                    .accessibilityLabel("开始单词学习计划")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
        .onAppear {
            guard !didInit else { return }
            didInit = true
            if let collectionID = store.activeCollectionID {
                selectedCollectionID = collectionID
            } else if let deckID = store.activeDeckID {
                selectedDeckID = deckID
            } else if let lv = store.activeLevel {
                level = lv
            }
        }
    }

    private func start() {
        guard total > 0 else { return }
        store.updateSettings { $0.studyModeRaw = StudyMode.words.rawValue }
        withAnimation {
            if let collection = selectedCollection {
                _ = store.startCollectionPlan(
                    collectionID: collection.id,
                    totalLists: listCount,
                    sequential: sequential,
                    reviewOffsets: reviewPreset.offsets
                )
            } else if let deck = selectedDeck {
                _ = store.startCustomDeckPlan(
                    deckID: deck.id,
                    totalLists: listCount,
                    sequential: sequential,
                    reviewOffsets: reviewPreset.offsets
                )
            } else {
                _ = store.startPlan(
                    level: level,
                    totalLists: listCount,
                    sequential: sequential,
                    reviewOffsets: reviewPreset.offsets
                )
            }
        }
    }
}

/// 可嵌入 Form 的单词计划设置分组：词库、自定义词单、词单划分与复习间隔。
struct WordPlanSections: View {
    @EnvironmentObject var store: AppStore

    @Binding var level: JLPTLevel
    @Binding var selectedDeckID: String?
    @Binding var selectedCollectionID: String?
    @Binding var listCount: Int
    @Binding var sequential: Bool
    @Binding var reviewPreset: ReviewPreset
    var reviewHeader: String = "复习间隔"

    private var selectedDeck: CustomDeck? {
        guard let selectedDeckID else { return nil }
        return store.state.customDecks.first(where: { $0.id == selectedDeckID })
    }
    private var selectedCollection: VocabCollection? {
        guard let selectedCollectionID else { return nil }
        return VocabStore.shared.collection(id: selectedCollectionID)
    }
    private var total: Int {
        if let selectedCollection { return VocabStore.shared.words(in: selectedCollection).count }
        return selectedDeck?.words.count ?? level.wordCount
    }
    private var perList: Int { max(1, Int(ceil(Double(total) / Double(max(1, listCount))))) }
    private var actualLists: Int { total == 0 ? 0 : Int(ceil(Double(total) / Double(perList))) }
    private var reviewOffsets: [Int] { reviewPreset.offsets }
    private var totalDays: Int { actualLists + (reviewOffsets.max() ?? 15) }

    var body: some View {
        Section {
            ForEach(VocabLibrary.allCases) { lib in
                Button {
                    guard lib != store.vocabLibrary else { return }
                    store.selectVocabLibrary(lib)
                    if !lib.levels.contains(level) { level = lib.levels.first ?? .n5 }
                    selectedDeckID = nil
                    selectedCollectionID = nil
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lib.title)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundColor(.primary)
                            Text(lib.detail)
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: store.vocabLibrary == lib ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20))
                            .foregroundColor(store.vocabLibrary == lib ? .brandAccent : Color.secondary.opacity(0.35))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("词库版本")
        }

        Section {
            ForEach(store.vocabLibrary.levels) { lv in
                Button {
                    level = lv
                    selectedDeckID = nil
                    selectedCollectionID = nil
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lv.title)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundColor(.primary)
                            Text(lv.subtitle)
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                        }
                        Spacer(minLength: 8)
                        Text("\(lv.wordCount) 词")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                        Image(systemName: (selectedCollectionID == nil && selectedDeckID == nil && level == lv) ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20))
                            .foregroundColor((selectedCollectionID == nil && selectedDeckID == nil && level == lv) ? .brandAccent : Color.secondary.opacity(0.35))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("词库")
        }

        CustomDeckSection(selectedDeckID: selectedDeckID) { deck in
            selectedDeckID = deck.id
            selectedCollectionID = nil
        }

        Section("精选合集") {
            ForEach(VocabStore.shared.collections) { collection in
                Button {
                    selectedCollectionID = collection.id
                    selectedDeckID = nil
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(collection.name)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundColor(.primary)
                            Text("\(VocabStore.shared.words(in: collection).count) 词")
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: selectedCollectionID == collection.id ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20))
                            .foregroundColor(selectedCollectionID == collection.id ? .brandAccent : Color.secondary.opacity(0.35))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }

        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 16) {
                    Picker("词单数量", selection: $listCount) {
                        ForEach(Array(10...40), id: \.self) { n in
                            Text("\(n)").tag(n)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(width: 92, height: 110)
                    .clipped()

                    VStack(alignment: .leading, spacing: 6) {
                        summaryLine("词库共", "\(total) 词")
                        summaryLine("每个词单", "约 \(perList) 词")
                        summaryLine("实际分为", "\(actualLists) 个词单")
                        summaryLine("每词单学", "\(1 + reviewOffsets.count) 次")
                        summaryLine("计划天数", "\(totalDays) 天")
                    }
                    Spacer(minLength: 0)
                }

                Divider()

                Picker("排序版本", selection: $sequential) {
                    Text("乱序版").tag(false)
                    Text("正序版").tag(true)
                }
                .pickerStyle(.segmented)
            }
            .padding(.vertical, 4)
        } header: {
            Text("词单划分")
        }

        Section {
            Picker("复习间隔", selection: $reviewPreset) {
                ForEach(ReviewPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }
        } header: {
            Text(reviewHeader)
        }
    }

    private func summaryLine(_ title: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 15))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.primary)
        }
    }
}

enum ReviewPreset: Int, CaseIterable, Identifiable {
    case standard
    case compact
    case fast

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .standard: return "标准（1/2/4/7/15 天）"
        case .compact: return "紧凑（1/2/4/7 天）"
        case .fast: return "快速（1/3/7 天）"
        }
    }

    var shortTitle: String {
        switch self {
        case .standard: return "标准"
        case .compact: return "紧凑"
        case .fast: return "快速"
        }
    }

    /// 相对初次记忆的天数（倒序，复习列按此顺序显示）。
    var offsets: [Int] {
        switch self {
        case .standard: return [15, 7, 4, 2, 1]
        case .compact: return [7, 4, 2, 1]
        case .fast: return [7, 3, 1]
        }
    }
}
