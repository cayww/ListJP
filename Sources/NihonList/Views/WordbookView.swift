import SwiftUI

/// 生词本：所有星标加入的单词 + 手动添加的生词；支持排序、修改释义、删除。
struct WordbookView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var sort: BookSort = .newest
    @State private var randomSeed: UInt64 = 0x51A7E3
    @State private var query = ""
    @State private var settledQuery = ""
    @State private var editing: VocabWord?
    @State private var detailWord: VocabWord?
    @State private var showAdd = false
    @State private var pendingDelete: VocabWord?
    @State private var confirmDelete = false

    enum BookSort: String, CaseIterable, Identifiable {
        case newest
        case oldest
        case kanaAsc
        case kanaDesc
        case random

        var id: String { rawValue }

        var title: String {
            switch self {
            case .newest: return "从新到旧"
            case .oldest: return "从旧到新"
            case .kanaAsc: return "假名 A → Z"
            case .kanaDesc: return "假名 Z → A"
            case .random: return "随机乱序"
            }
        }
    }

    private var words: [VocabWord] {
        var arr = store.starredWords()
        switch sort {
        case .newest:
            break
        case .oldest:
            arr.reverse()
        case .kanaAsc:
            arr.sort { $0.k.localizedStandardCompare($1.k) == .orderedAscending }
        case .kanaDesc:
            arr.sort { $0.k.localizedStandardCompare($1.k) == .orderedDescending }
        case .random:
            var rng = SeededRNG(state: randomSeed)
            arr = arr.shuffled(using: &rng)
        }
        return arr
    }

    private var tokens: [String] { SearchIndex.tokens(from: settledQuery) }

    /// 在当前排序结果里按单词、假名、释义与例句过滤；搜索词为空时返回完整列表。
    /// 没有精确结果时，再按单词 / 假名做整词编辑距离兜底。
    private var filterResult: (items: [VocabWord], isFuzzy: Bool) {
        let base = words
        guard !tokens.isEmpty else { return (base, false) }
        let exact = base.filter { word in
            var fields: [String] = [word.w, word.k, store.meaning(for: word)]
            if let a = word.a, !a.isEmpty { fields.append(a) }
            for sentence in word.s ?? [] {
                if !sentence.j.isEmpty { fields.append(sentence.j) }
                if !sentence.z.isEmpty { fields.append(sentence.z) }
            }
            let text = SearchTextNormalizer.normalize(fields.joined(separator: " "))
            return tokens.allSatisfy { text.contains($0) }
        }
        guard exact.isEmpty, SearchFuzzyMatcher.shouldFallback(exactCount: 0, tokens: tokens) else {
            return (exact, false)
        }
        let fuzzy = base.compactMap { word -> (word: VocabWord, distance: Int)? in
            let w = SearchTextNormalizer.normalize(word.w)
            let k = SearchTextNormalizer.normalize(word.k)
            guard let distance = SearchFuzzyMatcher.distance(tokens: tokens, in: w, k) else { return nil }
            return (word, distance)
        }
        .sorted { $0.distance < $1.distance }
        .prefix(SearchFuzzyMatcher.maxResults)
        .map { $0.word }
        return (Array(fuzzy), !fuzzy.isEmpty)
    }

    private var filteredWords: [VocabWord] { filterResult.items }

    private var searchSummary: String {
        if tokens.isEmpty { return "共 \(words.count) 个生词" }
        let result = filterResult
        return result.isFuzzy
            ? "找到 \(result.items.count) 个相近生词"
            : "找到 \(result.items.count) 个生词"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !words.isEmpty {
                    searchHeader
                }
                Group {
                    if words.isEmpty {
                        emptyState
                    } else if filteredWords.isEmpty {
                        noMatchState
                    } else {
                        List {
                            Section {
                                ForEach(filteredWords) { word in
                                    row(word)
                                }
                            }
                        }
                        .listStyle(.insetGrouped)
                        .listSectionSpacing(8)
                    }
                }
            }
            .background(AppBackground())
            .navigationTitle("生词本（\(store.starredWords().count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        ForEach(BookSort.allCases) { mode in
                            Button {
                                if mode == .random { randomSeed = randomSeed &+ 0x9E3779B97F4A7C15 }
                                sort = mode
                            } label: {
                                HStack {
                                    Text(mode.title)
                                    if sort == mode { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    } label: {
                        Text("排序")
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    Button("完成") { dismiss() }
                }
            }
            .onDebouncedSearch(query) { value in settledQuery = value }
            .sheet(item: $editing) { word in MeaningEditor(word: word) }
            .sheet(item: $detailWord) { word in DictionarySheet(word: word) }
            .sheet(isPresented: $showAdd) { AddWordView() }
            .confirmationDialog(
                pendingDelete?.isCustom == true ? "删除这个单词？" : "移出生词本？",
                isPresented: $confirmDelete,
                titleVisibility: .visible
            ) {
                if let word = pendingDelete {
                    Button("删除", role: .destructive) {
                        store.unstar(word)
                        ToolHaptic.tap()
                        pendingDelete = nil
                    }
                }
                Button("取消", role: .cancel) { pendingDelete = nil }
            } message: {
                if let word = pendingDelete {
                    Text(word.isCustom ? "手动添加的「\(word.w)」将被永久删除。" : "「\(word.w)」将从生词本移出。")
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var searchHeader: some View {
        VStack(spacing: 8) {
            SearchField(placeholder: "搜索生词本：单词、假名或释义", text: $query)
            HStack {
                Text(searchSummary)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "star")
                .font(.system(size: 38))
                .foregroundColor(.secondary)
            Text("生词本为空")
                .font(.system(size: 17, weight: .medium))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var noMatchState: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 30))
                .foregroundColor(.secondary)
            Text("没有匹配的生词")
                .font(.system(size: 15))
                .foregroundColor(.secondary)
            Text("可以换中文或日文关键词再试；多个关键词用空格分隔。")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(_ word: VocabWord) -> some View {
        HStack(alignment: .center, spacing: 6) {
            Button {
                detailWord = word
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(word.w)
                            .font(.system(size: 18))
                        if word.k != word.w {
                            Text(word.k)
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                        }
                        if word.isCustom {
                            Text("手动添加")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.brandOrange)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.brandOrange.opacity(0.12)))
                        }
                        if let a = word.a, !a.isEmpty {
                            Text(a)
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                        }
                    }
                    Text(store.meaning(for: word))
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                pronounce(word, rate: store.settings.speechRate)
            } label: {
                Image(systemName: "speaker.wave.2")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.secondary)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("朗读 \(word.w)")

            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color.secondary.opacity(0.5))
                .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button {
                editing = word
            } label: {
                Label("修改", systemImage: "pencil")
            }
            .tint(.brandBlue)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                pendingDelete = word
                confirmDelete = true
            } label: {
                Label("删除", systemImage: "trash")
            }
            .tint(.red)
        }
    }
}

/// 修改中文释义：生词本/词库里的释义会同步改变；删除生词本单词后恢复原始释义。
struct MeaningEditor: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let word: VocabWord

    @State private var text: String = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section("单词") {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(word.w)
                            .font(.system(size: 22, weight: .medium))
                        if word.k != word.w {
                            Text(word.k)
                                .font(.system(size: 14))
                                .foregroundColor(.secondary)
                        }
                    }
                }
                Section("中文释义") {
                    TextEditor(text: $text)
                        .font(.system(size: 16))
                        .frame(minHeight: 140)
                }
                if !word.isCustom {
                    Section {
                        Button("恢复默认释义") {
                            text = VocabStore.shared.word(word.id)?.m ?? word.m
                        }
                    }
                }
            }
            .navigationTitle("编辑释义")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.setMeaning(for: word, text: text)
                        dismiss()
                    }
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                text = store.meaning(for: word)
            }
        }
    }
}

/// 手动添加生词（进入生词本）。
struct AddWordView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var wordText = ""
    @State private var kanaText = ""
    @State private var meaningText = ""

    private var canSave: Bool {
        !wordText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !meaningText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("单词") {
                    TextField("日语单词（汉字或假名）", text: $wordText)
                    TextField("假名读音（可留空）", text: $kanaText)
                }
                Section("中文释义") {
                    TextField("例如：n. 苹果", text: $meaningText, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle("添加生词")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.addCustomWord(w: wordText, k: kanaText, m: meaningText)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}
