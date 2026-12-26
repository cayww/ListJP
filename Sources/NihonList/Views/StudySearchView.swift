import SwiftUI

/// 全部搜索：一次检索完整单词库、语法库、错题本、收藏本、笔记本与已缓存试卷题目。
/// 中文、日文都能搜；结果可按单词、语法、错题与收藏、笔记、真题分类筛选。
struct StudySearchView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var searchStore = SearchIndexStore.shared

    @State private var query = ""
    @State private var settledQuery = ""
    @State private var results = StudySearchResults()
    @State private var target: SearchTarget?
    @State private var searchTask: Task<Void, Never>?
    @State private var filter: ResultFilter = .all

    private enum ResultFilter: String, CaseIterable, Identifiable {
        case all
        case words
        case grammar
        case entries
        case notes
        case exam

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return "全部"
            case .words: return "单词"
            case .grammar: return "语法"
            case .entries: return "错题与收藏"
            case .notes: return "笔记"
            case .exam: return "真题"
            }
        }
    }

    private enum SearchTarget: Identifiable {
        case word(VocabWord)
        case grammar(GrammarPoint)
        case entry(WrongBookEntry)
        case note(String)
        case exam(ExamQuestionHit)

        var id: String {
            switch self {
            case .word(let w): return "word:\(w.id)"
            case .grammar(let g): return "grammar:\(g.id)"
            case .entry(let e): return "entry:\(e.id)"
            case .note(let k): return "note:\(k)"
            case .exam(let h): return "exam:\(h.id)"
            }
        }
    }

    private var tokens: [String] { SearchIndex.tokens(from: settledQuery) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header(results)
                List {
                    listContent(results)
                }
                .listStyle(.insetGrouped)
                .listSectionSpacing(8)
                .scrollDismissesKeyboard(.interactively)
            }
            .background(AppBackground())
            .navigationTitle("全部搜索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .task {
                await searchStore.loadExamIndex()
            }
            .onDebouncedSearch(query) { value in
                settledQuery = value
                scheduleSearch(value)
            }
            .task(id: searchStore.examIndex?.questions.count ?? 0) {
                guard !settledQuery.isEmpty else { return }
                scheduleSearch(settledQuery)
            }
            .onDisappear {
                searchTask?.cancel()
            }
            .sheet(item: $target) { item in
                destination(for: item)
            }
        }
        .presentationDragIndicator(.visible)
    }

    /// 主线程只取一份轻量快照；完整词库遍历、归一化与模糊匹配在后台线程执行，结果回主线程发布。
    private func scheduleSearch(_ value: String) {
        searchTask?.cancel()
        let input = StudySearchInput(store: store, examHits: searchStore.examIndex?.questions ?? [])
        searchTask = Task {
            let built = await Task.detached(priority: .userInitiated) {
                StudySearchEngine.build(query: value, input: input)
            }.value
            guard !Task.isCancelled else { return }
            results = built
        }
    }

    private func hasVisibleResults(_ results: StudySearchResults) -> Bool {
        switch filter {
        case .all: return !results.isEmpty
        case .words: return !results.words.isEmpty
        case .grammar: return !results.grammars.isEmpty
        case .entries: return !results.entries.isEmpty
        case .notes: return !results.notes.isEmpty
        case .exam: return !results.examQuestions.isEmpty
        }
    }

    @ViewBuilder
    private func listContent(_ results: StudySearchResults) -> some View {
        if tokens.isEmpty {
            emptyHintSection
        } else if !hasVisibleResults(results) {
            noResultSection
        } else {
            if (filter == .all || filter == .words), !results.words.isEmpty {
                Section("单词 · \(results.words.count)") {
                    ForEach(results.words) { hit in wordRow(hit) }
                }
            }
            if (filter == .all || filter == .grammar), !results.grammars.isEmpty {
                Section("语法 · \(results.grammars.count)") {
                    ForEach(results.grammars) { hit in grammarRow(hit) }
                }
            }
            if (filter == .all || filter == .entries), !results.entries.isEmpty {
                Section("错题本与收藏本 · \(results.entries.count)") {
                    ForEach(results.entries) { hit in entryRow(hit) }
                }
            }
            if (filter == .all || filter == .notes), !results.notes.isEmpty {
                Section("笔记本 · \(results.notes.count)") {
                    ForEach(results.notes) { hit in noteRow(hit) }
                }
            }
            if (filter == .all || filter == .exam), !results.examQuestions.isEmpty {
                Section("试卷题目 · \(results.examQuestions.count)") {
                    ForEach(results.examQuestions) { hit in examRow(hit) }
                }
            }
        }
    }

    // MARK: - Header

    private func header(_ results: StudySearchResults) -> some View {
        VStack(spacing: 8) {
            SearchField(placeholder: "搜索单词、语法、生词本、笔记、真题…", text: $query)
            filterChips
            HStack {
                Text(headerText(results))
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ResultFilter.allCases) { item in
                    let selected = filter == item
                    Button {
                        filter = item
                    } label: {
                        Text(item.title)
                            .font(.system(size: 14, weight: selected ? .semibold : .regular))
                            .foregroundColor(selected ? .brandAccent : .primary)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(selected ? Color.brandAccent.opacity(0.14) : Color.card)
                            )
                            .contentShape(Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func headerText(_ results: StudySearchResults) -> String {
        if tokens.isEmpty { return "覆盖完整单词库、语法库与全部学习本" }
        if !hasVisibleResults(results) { return "没有找到匹配的内容" }
        let prefix = results.isFuzzy ? "找到相近结果：" : "找到 "
        switch filter {
        case .all:
            var parts: [String] = []
            if !results.words.isEmpty { parts.append("单词 \(results.words.count)") }
            if !results.grammars.isEmpty { parts.append("语法 \(results.grammars.count)") }
            if !results.entries.isEmpty { parts.append("错题 / 收藏 \(results.entries.count)") }
            if !results.notes.isEmpty { parts.append("笔记 \(results.notes.count)") }
            if !results.examQuestions.isEmpty { parts.append("试卷题 \(results.examQuestions.count)") }
            return prefix + parts.joined(separator: " · ")
        case .words: return "\(prefix)\(results.words.count) 个单词"
        case .grammar: return "\(prefix)\(results.grammars.count) 条语法"
        case .entries: return "\(prefix)\(results.entries.count) 条错题 / 收藏"
        case .notes: return "\(prefix)\(results.notes.count) 篇笔记"
        case .exam: return "\(prefix)\(results.examQuestions.count) 道真题"
        }
    }

    // MARK: - Empty states

    private var emptyHintSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Text("一次搜遍单词库、语法库与全部学习本")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                hintLine("book", .blue, "完整单词库与语法库：搜单词、假名、释义、句型与语法说明")
                hintLine("character.book.closed", .orange, "生词本 \(store.starredWords().count) 个词 · 语法本 \(store.starredGrammarCount()) 条语法会优先展示并标记来源")
                hintLine("bookmark.fill", .red, "错题本与收藏本 \(store.wrongBookEntries().count) 道题：题干、原文、选项、答案、解析都会命中")
                hintLine("note.text", .purple, "笔记本 \(store.allNotes().count) 篇：打字内容、标题与所属题目上下文")
                if let index = searchStore.examIndex {
                    hintLine("doc.text", .blue, "含本机已缓存试卷题目 \(index.questions.count) 道及其答案、解析")
                } else {
                    hintLine("doc.text", .blue, "正在索引本机已缓存的试卷题目…")
                }
            }
            .padding(.vertical, 8)
        }
    }

    private func hintLine(_ icon: String, _ color: Color, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 18, height: 18)
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var noResultSection: some View {
        Section {
            VStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 30))
                    .foregroundColor(.secondary)
                Text("没有找到匹配的内容")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
            .listRowSeparator(.hidden)
        }
    }

    // MARK: - Rows

    private func sourceTag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.softFill))
    }

    @ViewBuilder
    private func snippetView(_ snippet: AttributedString?) -> some View {
        if let snippet, !snippet.characters.isEmpty {
            Text(snippet)
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func wordRow(_ hit: StudyWordHit) -> some View {
        Button {
            target = .word(hit.word)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(hit.word.w)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(.primary)
                    if hit.word.k != hit.word.w, !hit.word.k.isEmpty {
                        Text(hit.word.k)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                    Spacer(minLength: 8)
                    if hit.isStarred {
                        sourceTag("生词本")
                    } else if !hit.word.l.isEmpty {
                        sourceTag(hit.word.l)
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color.secondary.opacity(0.5))
                }
                if !hit.meaning.isEmpty {
                    Text(hit.meaning)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                snippetView(hit.snippet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }

    private func grammarRow(_ hit: StudyGrammarHit) -> some View {
        Button {
            target = .grammar(hit.point)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(hit.point.pattern)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if hit.isStarred {
                        sourceTag("语法本")
                    } else if !hit.point.level.isEmpty {
                        sourceTag(hit.point.level)
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color.secondary.opacity(0.5))
                }
                if !hit.meaning.isEmpty {
                    Text(hit.meaning)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                snippetView(hit.snippet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }

    private func entryRow(_ hit: StudyEntryHit) -> some View {
        Button {
            target = .entry(hit.entry)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(hit.title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    sourceTag(hit.badge)
                }
                if !hit.answerText.isEmpty {
                    Text("答案：\(hit.answerText)")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                snippetView(hit.snippet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }

    private func noteRow(_ hit: StudyNoteHit) -> some View {
        Button {
            target = .note(hit.key)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    sourceTag(hit.kindLabel)
                    Text(hit.title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    if hit.hasInk {
                        Image(systemName: "pencil.tip")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .accessibilityLabel("含手写")
                    }
                    Spacer(minLength: 0)
                }
                if !hit.subtitle.isEmpty {
                    Text(hit.subtitle)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                snippetView(hit.snippet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }

    private func examRow(_ hit: StudyExamHit) -> some View {
        Button {
            target = .exam(hit.hit)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(hit.title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    sourceTag("试卷")
                }
                if !hit.answerText.isEmpty {
                    Text("答案：\(hit.answerText)")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                snippetView(hit.snippet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }

    // MARK: - Destinations

    @ViewBuilder
    private func destination(for item: SearchTarget) -> some View {
        switch item {
        case .word(let word):
            DictionarySheet(word: word)
        case .grammar(let point):
            NavigationStack {
                GrammarDetailView(point: point)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { target = nil }
                        }
                    }
            }
            .presentationDragIndicator(.visible)
        case .entry(let entry):
            NavigationStack {
                WrongBookDetailView(entry: entry, kind: entry.source == "收藏" ? .favorite : .wrong)
            }
            .presentationDragIndicator(.visible)
        case .note(let key):
            let info = StudySearchEngine.noteInfo(for: key, store: store)
            NoteEditorView(
                noteKey: key,
                title: info.title.isEmpty ? "笔记" : info.title,
                subtitle: info.subtitle.isEmpty ? nil : info.subtitle,
                initialText: store.note(for: key),
                initialInkData: store.noteInk(for: key)
            )
        case .exam(let hit):
            StudyExamQuestionSheet(hit: hit)
        }
    }
}

// MARK: - 搜索结果模型

struct StudyWordHit: Identifiable {
    let word: VocabWord
    let meaning: String
    let snippet: AttributedString?
    let isStarred: Bool
    var id: String { word.id }
}

struct StudyGrammarHit: Identifiable {
    let point: GrammarPoint
    let meaning: String
    let snippet: AttributedString?
    let isStarred: Bool
    var id: String { point.id }
}

struct StudyEntryHit: Identifiable {
    let entry: WrongBookEntry
    let badge: String
    let title: String
    let answerText: String
    let snippet: AttributedString?
    var id: String { entry.id }
}

struct StudyNoteHit: Identifiable {
    let key: String
    let kindLabel: String
    let title: String
    let subtitle: String
    let hasInk: Bool
    let snippet: AttributedString?
    var id: String { key }
}

struct StudyExamHit: Identifiable {
    let hit: ExamQuestionHit
    let title: String
    let answerText: String
    let snippet: AttributedString?
    var id: String { hit.id }
}

struct StudySearchResults {
    var words: [StudyWordHit] = []
    var grammars: [StudyGrammarHit] = []
    var entries: [StudyEntryHit] = []
    var notes: [StudyNoteHit] = []
    var examQuestions: [StudyExamHit] = []
    /// 本次结果是否来自编辑距离兜底（仅在没有精确结果时出现）。
    var isFuzzy = false

    var isEmpty: Bool {
        words.isEmpty && grammars.isEmpty && entries.isEmpty && notes.isEmpty && examQuestions.isEmpty
    }
}

// MARK: - 检索引擎

/// 检索所需数据的只读快照：在主线程一次性取好，之后可安全传给后台线程做检索。
struct StudySearchInput {
    struct NoteItem {
        let key: String
        let note: UserNote
        let kind: String
        let title: String
        let subtitle: String
    }

    let starredWords: [(word: VocabWord, meaning: String)]
    let overrides: [String: String]
    let starredWordIDs: Set<String>
    let starredGrammarPoints: [GrammarPoint]
    let starredGrammarIDs: Set<String>
    let wrongBookEntries: [WrongBookEntry]
    let notes: [NoteItem]
    let examHits: [ExamQuestionHit]
    let wordRows: [SearchView.SearchRow]
    let grammarPoints: [GrammarPoint]
    let grammarSearchText: [String: String]
    let grammarFuzzyText: [String: String]

    @MainActor
    init(store: AppStore, examHits: [ExamQuestionHit]) {
        var overrides: [String: String] = [:]
        for (id, ws) in store.state.wordStates {
            if let override = ws.meaningOverride, !override.isEmpty { overrides[id] = override }
        }
        self.overrides = overrides
        let starred = store.starredWords()
        self.starredWords = starred.map { ($0, overrides[$0.id] ?? $0.m) }
        self.starredWordIDs = Set(starred.map(\.id))
        let starredGrammar = store.starredGrammarPoints()
        self.starredGrammarPoints = starredGrammar
        let grammarStates = store.state.grammarStates ?? [:]
        self.starredGrammarIDs = Set(grammarStates.compactMap { $0.value.starred ? $0.key : nil })
        self.wrongBookEntries = store.wrongBookEntries()
        self.notes = store.allNotes().map { entry in
            let info = StudySearchEngine.noteInfo(for: entry.key, store: store)
            return NoteItem(key: entry.key, note: entry.note, kind: info.kind, title: info.title, subtitle: info.subtitle)
        }
        self.examHits = examHits
        self.wordRows = SearchView.allRows
        self.grammarPoints = GrammarLibraryView.allLibraryPoints
        self.grammarSearchText = GrammarLibraryView.searchTextCache
        self.grammarFuzzyText = GrammarLibraryView.fuzzyTextCache
    }

    func meaning(for word: VocabWord) -> String {
        overrides[word.id] ?? word.m
    }

    func isStarred(_ id: String) -> Bool {
        starredWordIDs.contains(id)
    }
}

enum StudySearchEngine {
    static let maxWordHits = 100
    static let maxGrammarHits = 100
    static let maxEntryHits = 120
    static let maxNoteHits = 100
    static let maxExamHits = 80

    nonisolated static func build(query: String, input: StudySearchInput) -> StudySearchResults {
        let tokens = SearchIndex.tokens(from: query)
        guard !tokens.isEmpty else { return StudySearchResults() }
        var results = StudySearchResults()

        // 1. 单词：优先匹配生词本（含例句），再检索完整单词库；生词本结果排在最前。
        var seenWordIDs = Set<String>()
        for item in input.starredWords {
            let word = item.word
            let meaning = item.meaning
            let fields = wordFields(word, meaning: meaning)
            guard MatchText.matches(fields, tokens: tokens) else { continue }
            results.words.append(StudyWordHit(
                word: word,
                meaning: meaning,
                snippet: MatchText.snippet(fields: fields, tokens: tokens),
                isStarred: true
            ))
            seenWordIDs.insert(word.id)
            if results.words.count >= maxWordHits { break }
        }
        if results.words.count < maxWordHits {
            for row in input.wordRows {
                guard results.words.count < maxWordHits else { break }
                guard !seenWordIDs.contains(row.word.id),
                      tokens.allSatisfy({ row.text.contains($0) }) else { continue }
                let word = row.word
                let meaning = input.meaning(for: word)
                let fields = wordFields(word, meaning: meaning)
                results.words.append(StudyWordHit(
                    word: word,
                    meaning: meaning,
                    snippet: MatchText.snippet(fields: fields, tokens: tokens),
                    isStarred: false
                ))
                seenWordIDs.insert(word.id)
            }
        }

        // 2. 语法：优先匹配语法本，再检索完整语法库；语法本结果排在最前。
        var seenGrammarIDs = Set<String>()
        for point in input.starredGrammarPoints {
            let meaning = point.displayMeaning
            let fields = grammarFields(point)
            guard MatchText.matches(fields, tokens: tokens) else { continue }
            results.grammars.append(StudyGrammarHit(
                point: point,
                meaning: meaning,
                snippet: MatchText.snippet(fields: fields, tokens: tokens),
                isStarred: true
            ))
            seenGrammarIDs.insert(point.id)
            if results.grammars.count >= maxGrammarHits { break }
        }
        if results.grammars.count < maxGrammarHits {
            for point in input.grammarPoints {
                guard results.grammars.count < maxGrammarHits else { break }
                guard !seenGrammarIDs.contains(point.id) else { continue }
                let text = input.grammarSearchText[point.id] ?? point.searchText
                guard tokens.allSatisfy({ text.contains($0) }) else { continue }
                let meaning = point.displayMeaning
                let fields = grammarFields(point)
                results.grammars.append(StudyGrammarHit(
                    point: point,
                    meaning: meaning,
                    snippet: MatchText.snippet(fields: fields, tokens: tokens),
                    isStarred: false
                ))
                seenGrammarIDs.insert(point.id)
            }
        }

        // 3. 错题本 / 收藏本：题干、听力原文、选项、答案、解析、译文
        for entry in input.wrongBookEntries {
            let optionList = entry.options ?? []
            let answerText: String = {
                guard let ci = entry.correctIndex, ci >= 0, ci < optionList.count else { return "" }
                return optionList[ci]
            }()
            let stem = entry.stem ?? ""
            let material = entry.material ?? ""
            var fields: [String] = []
            if entry.isListening {
                if !material.isEmpty { fields.append(material) }
                if !stem.isEmpty { fields.append(stem) }
            } else {
                if !stem.isEmpty { fields.append(stem) }
                if !material.isEmpty { fields.append(material) }
            }
            if !answerText.isEmpty { fields.append("答案：\(answerText)") }
            fields.append(contentsOf: optionList.filter { !$0.isEmpty })
            if !(entry.analysis ?? "").isEmpty { fields.append(entry.analysis ?? "") }
            if !(entry.materialTranslation ?? "").isEmpty { fields.append(entry.materialTranslation ?? "") }
            if let title = entry.examTitle, !title.isEmpty { fields.append(title) }
            if let section = entry.sectionTitle, !section.isEmpty { fields.append(section) }
            guard MatchText.matches(fields, tokens: tokens) else { continue }
            let isFavorite = entry.isFavorite ?? false
            let badge: String
            if entry.source == "收藏" {
                badge = "收藏本"
            } else if isFavorite {
                badge = "错题本 · 已收藏"
            } else {
                badge = "错题本"
            }
            var titleParts: [String] = [entry.examTitle ?? "真题题目"]
            if let num = entry.questionNumber { titleParts.append("第 \(num) 题") }
            if let category = entry.categoryTitle, !category.isEmpty { titleParts.append(category) }
            results.entries.append(StudyEntryHit(
                entry: entry,
                badge: badge,
                title: titleParts.joined(separator: " · "),
                answerText: answerText,
                snippet: MatchText.snippet(fields: fields, tokens: tokens)
            ))
            if results.entries.count >= maxEntryHits { break }
        }

        // 4. 笔记本：打字内容 + 所属单词 / 语法 / 题目上下文
        for entry in input.notes {
            let info = (kind: entry.kind, title: entry.title, subtitle: entry.subtitle)
            let content = entry.note.content.trimmingCharacters(in: .whitespacesAndNewlines)
            var fields: [String] = []
            if !content.isEmpty { fields.append(content) }
            if !info.title.isEmpty { fields.append(info.title) }
            if !info.subtitle.isEmpty { fields.append(info.subtitle) }
            fields.append(info.kind)
            if entry.note.hasInk { fields.append("手写") }
            guard MatchText.matches(fields, tokens: tokens) else { continue }
            results.notes.append(StudyNoteHit(
                key: entry.key,
                kindLabel: "笔记 · \(info.kind)",
                title: info.title.isEmpty ? "笔记" : info.title,
                subtitle: info.subtitle,
                hasInk: entry.note.hasInk,
                snippet: MatchText.snippet(fields: fields, tokens: tokens)
            ))
            if results.notes.count >= maxNoteHits { break }
        }

        // 5. 已缓存试卷题目：题干、选项、答案、解析
        for hit in input.examHits {
            var answerText = ""
            if let ci = hit.correctIndex, ci >= 0, ci < hit.options.count {
                answerText = hit.options[ci]
            }
            var fields: [String] = []
            if !hit.stem.isEmpty { fields.append(hit.stem) }
            if !answerText.isEmpty { fields.append("答案：\(answerText)") }
            fields.append(contentsOf: hit.options.filter { !$0.isEmpty })
            if !hit.analysis.isEmpty { fields.append(hit.analysis) }
            if !hit.examTitle.isEmpty { fields.append(hit.examTitle) }
            fields.append(hit.categoryTitle)
            guard MatchText.matches(fields, tokens: tokens) else { continue }
            results.examQuestions.append(StudyExamHit(
                hit: hit,
                title: "\(hit.examTitle) · 第 \(hit.questionNumber) 题 · \(hit.categoryTitle)",
                answerText: answerText,
                snippet: MatchText.snippet(fields: fields, tokens: tokens)
            ))
            if results.examQuestions.count >= maxExamHits { break }
        }

        // 完全没有精确结果时，再对完整单词库 / 语法库做编辑距离兜底；
        // 条目、笔记与试卷文本较长，不做模糊匹配，避免噪声。
        if results.isEmpty {
            let fuzzy = buildFuzzy(tokens: tokens, input: input)
            if !fuzzy.isEmpty { results = fuzzy }
        }
        return results
    }

    private static func wordFields(_ word: VocabWord, meaning: String) -> [String] {
        var fields: [String] = [word.w]
        if word.k != word.w { fields.append(word.k) }
        if !meaning.isEmpty { fields.append(meaning) }
        if let accent = word.a, !accent.isEmpty { fields.append(accent) }
        for sentence in word.s ?? [] {
            if !sentence.j.isEmpty { fields.append(sentence.j) }
            if !sentence.z.isEmpty { fields.append(sentence.z) }
        }
        return fields
    }

    nonisolated static func grammarFields(_ point: GrammarPoint) -> [String] {
        let meaning = point.displayMeaning
        var fields: [String] = [point.pattern]
        if !point.kana.isEmpty, point.kana != point.pattern { fields.append(point.kana) }
        if !meaning.isEmpty { fields.append(meaning) }
        if !point.meaning.isEmpty { fields.append(point.meaning) }
        for sense in point.senses {
            if !sense.meaning.isEmpty { fields.append(sense.meaning) }
            if !sense.jpMeaning.isEmpty { fields.append(sense.jpMeaning) }
            if !sense.connection.isEmpty { fields.append(sense.connection) }
            if !sense.explainCN.isEmpty { fields.append(sense.explainCN) }
            if !sense.attentionCN.isEmpty { fields.append(sense.attentionCN) }
            for example in sense.examples {
                if !example.jp.isEmpty { fields.append(example.jp) }
                if !example.zh.isEmpty { fields.append(example.zh) }
            }
        }
        return fields
    }

    /// 无精确结果时的相近结果：匹配完整单词库与语法库，按编辑距离排序。
    private static func buildFuzzy(tokens: [String], input: StudySearchInput) -> StudySearchResults {
        guard SearchFuzzyMatcher.shouldFallback(exactCount: 0, tokens: tokens) else { return StudySearchResults() }
        var results = StudySearchResults()
        let words = input.wordRows.compactMap { row -> (word: VocabWord, distance: Int)? in
            guard let distance = SearchFuzzyMatcher.distance(
                tokens: tokens,
                in: row.fuzzyWord,
                row.fuzzyKana
            ) else { return nil }
            return (row.word, distance)
        }
        .sorted { $0.distance < $1.distance }
        .prefix(SearchFuzzyMatcher.maxResults)
        for item in words {
            results.words.append(StudyWordHit(
                word: item.word,
                meaning: input.meaning(for: item.word),
                snippet: nil,
                isStarred: input.isStarred(item.word.id)
            ))
        }

        let grammars = input.grammarPoints.compactMap { point -> (point: GrammarPoint, distance: Int)? in
            let text = input.grammarFuzzyText[point.id] ?? point.fuzzySearchText
            guard let distance = SearchFuzzyMatcher.distance(tokens: tokens, in: text) else { return nil }
            return (point, distance)
        }
        .sorted { $0.distance < $1.distance }
        .prefix(SearchFuzzyMatcher.maxResults)
        for item in grammars {
            results.grammars.append(StudyGrammarHit(
                point: item.point,
                meaning: item.point.displayMeaning,
                snippet: nil,
                isStarred: input.starredGrammarIDs.contains(item.point.id)
            ))
        }
        if !results.isEmpty { results.isFuzzy = true }
        return results
    }

    /// 笔记键对应的来源标签、标题与副标题（与笔记本列表保持一致）。
    @MainActor
    static func noteInfo(for key: String, store: AppStore) -> (kind: String, title: String, subtitle: String) {
        let parts = key.split(separator: ":", maxSplits: 1).map(String.init)
        let kind = parts.first ?? ""
        let id = parts.count > 1 ? parts[1] : ""
        switch kind {
        case "word":
            let w = VocabStore.shared.wordInAnyLibrary(id)
            return ("单词", w?.w ?? id, w.map { store.meaning(for: $0) } ?? "")
        case "grammar":
            let g = GrammarStore.shared.allItemsAcrossLibraries.first { $0.id == id }
            return ("语法", g?.pattern ?? id, g?.displayMeaning ?? "")
        case "exam":
            if let info = ExamNoteResolver.resolve(noteKey: key, store: store) {
                let title = info.questionNumber.map { "第 \($0) 题 · \(info.examTitle)" } ?? info.examTitle
                let subtitle = [info.categoryTitle, info.stem]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                return ("真题", title, subtitle)
            }
            return ("真题", "真题题目", "")
        default:
            return ("笔记", id, "")
        }
    }
}

// MARK: - 关键词匹配与高亮

enum MatchText {
    /// 所有关键词都出现（不区分大小写，繁简等价）才算命中。
    static func matches(_ fields: [String], tokens: [String]) -> Bool {
        let text = SearchTextNormalizer.normalize(fields.joined(separator: " "))
        return tokens.allSatisfy { !$0.isEmpty && text.contains($0) }
    }

    /// 找到第一个命中的字段，截取关键词附近的片段并高亮所有关键词。未命中返回 nil。
    static func snippet(fields: [String], tokens: [String], before: Int = 14, after: Int = 70) -> AttributedString? {
        for field in fields {
            let compact = field
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !compact.isEmpty else { continue }
            let mapped = SearchTextNormalizer.mapped(compact)
            var first: Range<String.Index>?
            for token in tokens where !token.isEmpty {
                if let r = compact.range(of: token, options: [.caseInsensitive]) {
                    if let current = first {
                        if r.lowerBound < current.lowerBound { first = r }
                    } else {
                        first = r
                    }
                }
                if let r = mapped.text.range(of: token, options: [.caseInsensitive]),
                   let original = mapped.originalRange(for: r, in: compact) {
                    if let current = first {
                        if original.lowerBound < current.lowerBound { first = original }
                    } else {
                        first = original
                    }
                }
            }
            guard let hit = first else { continue }
            let start = compact.index(hit.lowerBound, offsetBy: -before, limitedBy: compact.startIndex) ?? compact.startIndex
            let end = compact.index(hit.upperBound, offsetBy: after, limitedBy: compact.endIndex) ?? compact.endIndex
            var text = String(compact[start..<end])
            if start > compact.startIndex { text = "…" + text }
            if end < compact.endIndex { text += "…" }
            return highlighted(text, tokens: tokens)
        }
        return nil
    }

    /// 把文本里所有命中的关键词标成品牌色加粗。
    static func highlighted(_ text: String, tokens: [String]) -> AttributedString {
        let mapped = SearchTextNormalizer.mapped(text)
        var ranges: [Range<String.Index>] = []
        for token in tokens where !token.isEmpty {
            var searchStart = mapped.text.startIndex
            while searchStart < mapped.text.endIndex,
                  let r = mapped.text.range(
                    of: token,
                    options: [.caseInsensitive],
                    range: searchStart..<mapped.text.endIndex
                  ),
                  let original = mapped.originalRange(for: r, in: text) {
                ranges.append(original)
                searchStart = r.upperBound
            }
        }
        guard !ranges.isEmpty else { return AttributedString(text) }
        ranges.sort { $0.lowerBound < $1.lowerBound }
        var merged: [Range<String.Index>] = []
        for r in ranges {
            if let last = merged.last, r.lowerBound < last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, r.upperBound)
            } else {
                merged.append(r)
            }
        }
        var out = AttributedString()
        var cursor = text.startIndex
        for r in merged {
            if cursor < r.lowerBound {
                out.append(AttributedString(String(text[cursor..<r.lowerBound])))
            }
            var part = AttributedString(String(text[r]))
            part.foregroundColor = .brandAccent
            part.font = .system(size: 13, weight: .semibold)
            out.append(part)
            cursor = r.upperBound
        }
        if cursor < text.endIndex {
            out.append(AttributedString(String(text[cursor...])))
        }
        return out
    }

}

// MARK: - 试卷题目速览弹层

private struct StudyExamQuestionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let hit: ExamQuestionHit

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(hit.examTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.primary)
                        Text([hit.examTag.map { "JLPT \($0)" }, hit.categoryTitle, "第 \(hit.questionNumber) 题"]
                            .compactMap { $0 }
                            .joined(separator: " · "))
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                    if !hit.stem.isEmpty {
                        card {
                            Text(examAttributedText(hit.stemMarkup ?? hit.stem))
                                .font(.system(size: 16))
                                .lineSpacing(4)
                                .foregroundColor(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if !hit.options.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(hit.options.indices, id: \.self) { idx in
                                let isCorrect = idx == hit.correctIndex
                                let markupSource = hit.optionsMarkup ?? hit.options
                                let markup = idx < markupSource.count ? markupSource[idx] : hit.options[idx]
                                HStack(alignment: .top, spacing: 8) {
                                    Text("\(idx + 1)")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundColor(.secondary)
                                        .frame(width: 16, alignment: .leading)
                                    Text(hit.options[idx].isEmpty ? AttributedString("—") : examAttributedText(markup, singleLine: true))
                                        .font(.system(size: 15))
                                        .foregroundColor(.primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                    if isCorrect {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(.doneGreen)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isCorrect ? Color.doneGreen.opacity(0.12) : Color.softFill))
                            }
                        }
                    }
                    if !hit.analysis.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("解析")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.secondary)
                            card {
                                Text(hit.analysis)
                                    .font(.system(size: 15))
                                    .lineSpacing(6)
                                    .foregroundColor(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(AppBackground())
            .navigationTitle("试卷题目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }
}
