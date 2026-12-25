import SwiftUI

/// 生词本：星标加入的单词；支持排序、修改释义、移出。
/// 列表数据在状态 / 搜索词 / 排序变化时一次性生成轻量行模型，避免 body 重复计算与拼接搜索文本。
struct WordbookView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var sort: BookSort = .newest
    @State private var query = ""
    @State private var settledQuery = ""
    @State private var editing: VocabWord?
    @State private var detailWord: VocabWord?
    @State private var pendingRemove: VocabWord?

    @State private var items: [WordbookItem] = []
    @State private var totalCount = 0
    @State private var isFuzzy = false
    @State private var hasActiveQuery = false

    fileprivate struct WordbookItem: Identifiable {
        let word: VocabWord
        let meaning: String
        let level: String
        let searchText: String
        let fuzzyWord: String
        let fuzzyKana: String
        var id: String { word.id }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if totalCount > 0 {
                    searchHeader
                }
                Group {
                    if totalCount == 0 {
                        emptyState
                    } else if items.isEmpty {
                        noMatchState
                    } else {
                        List {
                            Section {
                                ForEach(items) { item in
                                    Button {
                                        detailWord = item.word
                                    } label: {
                                        HStack(spacing: 6) {
                                            WordbookRow(item: item)
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundColor(Color.secondary.opacity(0.5))
                                                .accessibilityHidden(true)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                        Button {
                                            editing = item.word
                                        } label: {
                                            Label("修改", systemImage: "pencil")
                                        }
                                        .tint(.brandBlue)
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) {
                                            pendingRemove = item.word
                                        } label: {
                                            Label("移出", systemImage: "minus.circle")
                                        }
                                        .tint(.red)
                                    }
                                }
                            }
                        }
                        .listStyle(.insetGrouped)
                        .listSectionSpacing(8)
                    }
                }
            }
            .background(AppBackground())
            .navigationTitle("生词本（\(totalCount)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        ForEach(BookSort.allCases) { mode in
                            Button {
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
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear { rebuild() }
            .onChange(of: store.state.wordStates) { _, _ in rebuild() }
            .onChange(of: store.state.customWords) { _, _ in rebuild() }
            .onChange(of: settledQuery) { _, _ in rebuild() }
            .onChange(of: sort) { _, _ in rebuild() }
            .onDebouncedSearch(query) { value in settledQuery = value }
            .sheet(item: $editing) { word in MeaningEditor(word: word) }
            .sheet(item: $detailWord) { word in DictionarySheet(word: word) }
            .confirmationDialog(
                "移出生词本？",
                isPresented: Binding(
                    get: { pendingRemove != nil },
                    set: { if !$0 { pendingRemove = nil } }
                ),
                titleVisibility: .visible,
                presenting: pendingRemove
            ) { word in
                Button("移出", role: .destructive) {
                    store.unstar(word)
                    ToolHaptic.tap()
                    pendingRemove = nil
                }
                Button("取消", role: .cancel) { pendingRemove = nil }
            } message: { word in
                Text("「\(word.w)」将从生词本移出。")
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var searchSummary: String {
        if !hasActiveQuery { return "共 \(totalCount) 个生词" }
        return isFuzzy ? "找到 \(items.count) 个相近生词" : "找到 \(items.count) 个生词"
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
            Image(systemName: "character.book.closed")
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

    private func rebuild() {
        let base = sortedWords(store.starredWords())
        totalCount = base.count
        let allItems = base.map { word -> WordbookItem in
            let meaning = store.meaning(for: word)
            var fields: [String] = [word.w, word.k, meaning]
            if let a = word.a, !a.isEmpty { fields.append(a) }
            if let sentences = word.s {
                for sentence in sentences {
                    if !sentence.j.isEmpty { fields.append(sentence.j) }
                    if !sentence.z.isEmpty { fields.append(sentence.z) }
                }
            }
            let level = word.isCustom
                ? "自定义"
                : (word.l.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未分级" : word.l)
            return WordbookItem(
                word: word,
                meaning: meaning,
                level: level,
                searchText: SearchTextNormalizer.normalize(fields.joined(separator: " ")),
                fuzzyWord: SearchTextNormalizer.normalize(word.w),
                fuzzyKana: SearchTextNormalizer.normalize(word.k)
            )
        }
        let toks = SearchIndex.tokens(from: settledQuery)
        hasActiveQuery = !toks.isEmpty
        guard !toks.isEmpty else {
            items = allItems
            isFuzzy = false
            return
        }
        let exact = allItems.filter { item in
            toks.allSatisfy { item.searchText.contains($0) }
        }
        guard exact.isEmpty, SearchFuzzyMatcher.shouldFallback(exactCount: 0, tokens: toks) else {
            items = exact
            isFuzzy = false
            return
        }
        let fuzzy = allItems.compactMap { item -> (item: WordbookItem, distance: Int)? in
            guard let distance = SearchFuzzyMatcher.distance(tokens: toks, in: item.fuzzyWord, item.fuzzyKana) else { return nil }
            return (item, distance)
        }
        .sorted { $0.distance < $1.distance }
        .prefix(SearchFuzzyMatcher.maxResults)
        .map { $0.item }
        items = Array(fuzzy)
        isFuzzy = !fuzzy.isEmpty
    }

    private func sortedWords(_ base: [VocabWord]) -> [VocabWord] {
        var arr = base
        switch sort {
        case .newest:
            break
        case .oldest:
            arr.reverse()
        case .kanaAsc:
            arr.sort { $0.k.localizedStandardCompare($1.k) == .orderedAscending }
        case .kanaDesc:
            arr.sort { $0.k.localizedStandardCompare($1.k) == .orderedDescending }
        }
        return arr
    }
}

/// 生词本单行：单词 + 分级 + 假名/声调 + 释义；去掉发音按钮，保持列表干净。
private struct WordbookRow: View {
    let item: WordbookView.WordbookItem

    var body: some View {
        let word = item.word
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(word.w)
                    .font(.system(size: 18))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(item.level)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.brandAccent)
                    .fixedSize()
                if word.k != word.w {
                    Text(word.k)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                if let a = word.a, !a.isEmpty {
                    Text(a)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            Text(item.meaning)
                .font(.system(size: 14))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 修改中文释义：生词本/词库里的释义会同步改变；移出生词本后恢复原始释义。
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
