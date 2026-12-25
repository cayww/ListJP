import SwiftUI

/// 全词库浏览与搜索：默认展示全部内容库的单词，可按内容库（标准 / 扩展）筛选并搜索；
/// 点词发音、加入生词本、查词典、跳到计划中的词单。
struct SearchView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    static let allTag = "全部"

    /// 内容库筛选：全部 / 标准词库 / 扩展词库。
    enum LibraryScope: String, CaseIterable, Identifiable {
        case all
        case standard
        case extended

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return SearchView.allTag
            case .standard: return VocabLibrary.standard.title
            case .extended: return VocabLibrary.extended.title
            }
        }
    }

    @State private var scope: LibraryScope = .all
    @State private var showSearch = true
    @State private var query = ""
    @State private var settledQuery = ""
    @State private var detailWord: VocabWord?
    @State private var snapshot = SearchView.emptySnapshot

    /// 单次最多渲染的条数：关键词过于宽泛时也保持列表轻量，不卡顿。
    private static let maxVisible = 120

    /// 预计算的归一化检索串：五万词级别的全词库搜索在每次按键时不再重复拼字符串。
    private struct SearchRow {
        let word: VocabWord
        /// 单词 + 假名 + 释义，用于精确匹配。
        let text: String
        /// 仅单词与假名，用于精确结果很少时的整词编辑距离兜底，避免长释义产生噪声。
        let fuzzyWord: String
        let fuzzyKana: String
    }

    private static func makeRows(_ words: [VocabWord]) -> [SearchRow] {
        words.map { word in
            let w = SearchTextNormalizer.normalize(word.w)
            let k = SearchTextNormalizer.normalize(word.k)
            let m = SearchTextNormalizer.normalize(word.m)
            return SearchRow(
                word: word,
                text: "\(w) \(k) \(m)",
                fuzzyWord: w,
                fuzzyKana: k
            )
        }
    }

    private static let standardRows: [SearchRow] = makeRows(VocabStore.shared.allWords(in: .standard))
    private static let extendedRows: [SearchRow] = makeRows(VocabStore.shared.allWords(in: .extended))

    /// 「全部」范围的并集：标准词库在前，扩展词库补上不重复的词条；只算一次。
    private static let allRows: [SearchRow] = {
        var seen = Set<String>()
        var out: [SearchRow] = []
        for row in standardRows + extendedRows where seen.insert(row.word.id).inserted {
            out.append(row)
        }
        return out
    }()

    private var scopeRows: [SearchRow] {
        switch scope {
        case .all: return Self.allRows
        case .standard: return Self.standardRows
        case .extended: return Self.extendedRows
        }
    }

    private var sectionLevels: [JLPTLevel] {
        switch scope {
        case .all, .extended: return [.n5, .n4, .n3, .n2, .n1, .unleveled]
        case .standard: return [.n5, .n4, .n3, .n2, .n1]
        }
    }

    private struct Snapshot {
        let countText: String
        let groups: [(level: JLPTLevel, items: [VocabWord])]
        let isTruncated: Bool
        let isEmptyQuery: Bool
    }

    private static let emptySnapshot = Snapshot(
        countText: "输入关键词搜索",
        groups: [],
        isTruncated: false,
        isEmptyQuery: true
    )

    private func makeSnapshot(query: String) -> Snapshot {
        let rows = scopeRows
        let tokens = SearchIndex.tokens(from: query)
        guard !tokens.isEmpty else { return Self.emptySnapshot }
        let exact = rows.filter { row in
            tokens.allSatisfy { row.text.contains($0) }
        }
        var matched = exact
        var fuzzyCount = 0
        if SearchFuzzyMatcher.shouldFallback(exactCount: exact.count, tokens: tokens) {
            let exactIDs = Set(exact.map { $0.word.id })
            let fuzzy = rows.compactMap { row -> (row: SearchRow, distance: Int)? in
                guard !exactIDs.contains(row.word.id),
                      let distance = SearchFuzzyMatcher.distance(
                        tokens: tokens,
                        in: row.fuzzyWord,
                        row.fuzzyKana
                      ) else {
                    return nil
                }
                return (row, distance)
            }
            .sorted { $0.distance < $1.distance }
            .prefix(SearchFuzzyMatcher.maxResults)
            fuzzyCount = fuzzy.count
            matched.append(contentsOf: fuzzy.map { $0.row })
        }
        let total = matched.count
        let shown = matched.prefix(Self.maxVisible)
        var buckets: [String: [VocabWord]] = [:]
        for row in shown {
            buckets[row.word.l, default: []].append(row.word)
        }
        let groups = sectionLevels.compactMap { level -> (level: JLPTLevel, items: [VocabWord])? in
            guard let items = buckets[level.rawValue], !items.isEmpty else { return nil }
            return (level, items)
        }
        var countText = total > shown.count
            ? "找到 \(total) 词 · 显示前 \(Self.maxVisible) 条"
            : "找到 \(total) 词"
        if fuzzyCount > 0 { countText += "（含相近结果）" }
        return Snapshot(
            countText: countText,
            groups: groups,
            isTruncated: total > shown.count,
            isEmptyQuery: false
        )
    }

    var body: some View {
        NavigationStack {
            wordSearchContent(snapshot)
                .navigationTitle("搜索单词")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("完成") { dismiss() }
                    }
                }
                .sheet(item: $detailWord) { word in
                    DictionarySheet(word: word)
                }
                .onDebouncedSearch(query) { value in
                    settledQuery = value
                    snapshot = makeSnapshot(query: value)
                }
                .task(id: scope) {
                    snapshot = makeSnapshot(query: settledQuery)
                }
        }
        .presentationDragIndicator(.visible)
    }

    private func wordSearchContent(_ snapshot: Snapshot) -> some View {
        VStack(spacing: 0) {
            header(snapshot)
            List {
                if snapshot.groups.isEmpty {
                    Section {
                        VStack(spacing: 10) {
                            Image(systemName: "text.magnifyingglass")
                                .font(.system(size: 32))
                                .foregroundColor(.secondary)
                            Text(emptyMessage)
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                        .listRowSeparator(.hidden)
                    }
                } else {
                    ForEach(snapshot.groups, id: \.level) { group in
                        Section("\(group.level.title) · \(group.items.count) 词") {
                            ForEach(group.items) { word in
                                row(word)
                            }
                        }
                    }
                    if snapshot.isTruncated {
                        Section {
                            Text("匹配结果较多，仅显示前 \(Self.maxVisible) 条，输入更具体的关键词可缩小范围。")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                                .listRowSeparator(.hidden)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(AppBackground())
    }

    // MARK: - Header

    private func header(_ snapshot: Snapshot) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                libraryMenu
                Text(snapshot.countText)
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showSearch.toggle()
                        if !showSearch { query = "" }
                    }
                } label: {
                    Image(systemName: showSearch ? "xmark" : "magnifyingglass")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(.primary)
                        .frame(width: 36, height: 38)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(showSearch ? "关闭搜索" : "搜索单词")
            }
            if showSearch {
                searchField
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 8)
    }

    private var libraryMenu: some View {
        Menu {
            ForEach(LibraryScope.allCases) { item in
                Button {
                    scope = item
                } label: {
                    HStack {
                        Text(item.title)
                        if scope == item { Image(systemName: "checkmark") }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(scope.title)
                    .font(.system(size: 16, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .foregroundColor(.primary)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Capsule(style: .continuous).fill(Color.card))
        }
        .accessibilityLabel("选择内容库：\(scope.title)")
    }

    private var searchField: some View {
        SearchField(placeholder: "搜索单词或释义", text: $query)
    }

    private var emptyMessage: String {
        if !showSearch { return "点击右上角放大镜搜索单词" }
        if snapshot.isEmptyQuery { return "输入关键词搜索单词、假名或释义" }
        return "没有找到匹配的单词"
    }

    // MARK: - Row

    private func row(_ word: VocabWord) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(word.w)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.primary)
                    if word.k != word.w {
                        Text(word.k)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                    if let p = word.p, !p.isEmpty {
                        Text(p)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                }
                Text(store.meaning(for: word))
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                SpeechService.shared.speak(word: word, rate: store.settings.speechRate)
            }

            Button {
                if store.isStarred(word.id) {
                    store.unstar(word)
                } else {
                    store.star(word)
                }
            } label: {
                Image(systemName: store.isStarred(word.id) ? "star.fill" : "star")
                    .font(.system(size: 17))
                    .foregroundColor(store.isStarred(word.id) ? .orange : .secondary)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.isStarred(word.id) ? "移出生词本" : "加入生词本")

            Menu {
                Button {
                    detailWord = word
                } label: {
                    Label("查看词典", systemImage: "book")
                }
                if store.knownListIndex(for: word.id) != nil {
                    Button(role: .destructive) {
                        store.cancelKnown(wordID: word.id)
                        ToolHaptic.success()
                        store.toast = "已取消掌握，已恢复到词单"
                    } label: {
                        Label("取消掌握", systemImage: "xmark.circle")
                    }
                }
                Button {
                    locateInPlan(word)
                } label: {
                    Label("在计划中的位置", systemImage: "calendar")
                }
                Button {
                    if store.isStarred(word.id) {
                        store.unstar(word)
                    } else {
                        store.star(word)
                    }
                } label: {
                    Label(store.isStarred(word.id) ? "移出生词本" : "加入生词本", systemImage: store.isStarred(word.id) ? "star.slash" : "star")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.secondary)
                    .frame(width: 32, height: 36)
                    .contentShape(Rectangle())
            }
        }
        .padding(.vertical, 2)
    }

    private func locateInPlan(_ word: VocabWord) {
        if let p = store.plan, let idx = p.lists.firstIndex(where: { $0.contains(word.id) }) {
            let day = idx + 1
            dismiss()
            if store.canJump(to: day) {
                store.jump(to: day)
            } else {
                store.toast = "在词单\(idx + 1)，第 \(day) 天学习"
            }
        } else {
            dismiss()
            store.toast = "当前词库没有这个词"
        }
    }
}
