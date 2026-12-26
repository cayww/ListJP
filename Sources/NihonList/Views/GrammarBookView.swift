import SwiftUI

/// 语法本：星标加入语法本的全部语法；支持与生词本一致的排序，点击查看详情，右滑移出。
/// 列表在状态 / 搜索词 / 排序变化时一次性生成轻量行模型，并为每条语法复用预计算搜索文本。
struct GrammarBookView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    @State private var sort: BookSort = .newest
    @State private var query = ""
    @State private var settledQuery = ""
    @State private var detailPoint: GrammarPoint?
    @State private var pendingRemove: GrammarPoint?

    @State private var items: [GrammarBookItem] = []
    @State private var totalCount = 0
    @State private var isFuzzy = false
    @State private var hasActiveQuery = false

    fileprivate struct GrammarBookItem: Identifiable {
        let point: GrammarPoint
        let pattern: String
        let meaning: String
        let level: String
        let mastered: Bool
        let showsJapanese: Bool
        let showsChinese: Bool
        let searchText: String
        let fuzzySearchText: String
        var id: String { point.id }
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
                                        detailPoint = item.point
                                    } label: {
                                        HStack(spacing: 6) {
                                            GrammarBookRow(item: item)
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundColor(Color.secondary.opacity(0.5))
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) {
                                            pendingRemove = item.point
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
            .navigationTitle("语法本（\(totalCount)）")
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
            .onChange(of: store.state.grammarStates) { _, _ in rebuild() }
            .onChange(of: store.state.settings.grammarDisplayMode) { _, _ in rebuild() }
            .onChange(of: settledQuery) { _, _ in rebuild() }
            .onChange(of: sort) { _, _ in rebuild() }
            .onDebouncedSearch(query) { value in settledQuery = value }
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
        .confirmationDialog(
            "移出语法本？",
            isPresented: Binding(
                get: { pendingRemove != nil },
                set: { if !$0 { pendingRemove = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingRemove
        ) { point in
            Button("移出", role: .destructive) {
                withAnimation(motionAllowed ? MotionSpec.state : nil) {
                    store.toggleGrammarStarred(point.id)
                    rebuild()
                }
                ToolHaptic.tap()
                pendingRemove = nil
            }
            Button("取消", role: .cancel) { pendingRemove = nil }
        } message: { point in
            Text("「\(point.pattern)」将从语法本移除。")
        }
    }

    private var searchSummary: String {
        if !hasActiveQuery { return "共 \(totalCount) 条语法" }
        return isFuzzy ? "找到 \(items.count) 条相近语法" : "找到 \(items.count) 条语法"
    }

    private var searchHeader: some View {
        VStack(spacing: 8) {
            SearchField(placeholder: "搜索语法本：句型或释义", text: $query)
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
            Image(systemName: "text.book.closed")
                .font(.system(size: 38))
                .foregroundColor(.secondary)
            Text("语法本为空")
                .font(.system(size: 17, weight: .medium))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var noMatchState: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 30))
                .foregroundColor(.secondary)
            Text("没有匹配的语法")
                .font(.system(size: 15))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func rebuild() {
        let base = sortedPoints(store.starredGrammarPoints())
        totalCount = base.count
        let mode = store.settings.grammarDisplayMode
        let showsJapanese = mode != .chineseOnly
        let showsChinese = mode != .japaneseOnly
        let allItems = base.map { point -> GrammarBookItem in
            let meaning = point.displayMeaning.isEmpty ? point.category : point.displayMeaning
            let level = point.level.trimmingCharacters(in: .whitespacesAndNewlines)
            return GrammarBookItem(
                point: point,
                pattern: point.pattern,
                meaning: meaning,
                level: level.isEmpty ? "未分级" : level,
                mastered: store.grammarState(point.id).mastered,
                showsJapanese: showsJapanese,
                showsChinese: showsChinese,
                searchText: point.searchText,
                fuzzySearchText: point.fuzzySearchText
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
        let fuzzy = allItems.compactMap { item -> (item: GrammarBookItem, distance: Int)? in
            guard let distance = SearchFuzzyMatcher.distance(tokens: toks, in: item.fuzzySearchText) else { return nil }
            return (item, distance)
        }
        .sorted { $0.distance < $1.distance }
        .prefix(SearchFuzzyMatcher.maxResults)
        .map { $0.item }
        items = Array(fuzzy)
        isFuzzy = !fuzzy.isEmpty
    }

    private func sortedPoints(_ base: [GrammarPoint]) -> [GrammarPoint] {
        var arr = base
        switch sort {
        case .newest:
            break
        case .oldest:
            arr.reverse()
        case .kanaAsc:
            arr.sort { sortKey($0).localizedStandardCompare(sortKey($1)) == .orderedAscending }
        case .kanaDesc:
            arr.sort { sortKey($0).localizedStandardCompare(sortKey($1)) == .orderedDescending }
        }
        return arr
    }

    private func sortKey(_ point: GrammarPoint) -> String {
        let kana = point.kana.trimmingCharacters(in: .whitespacesAndNewlines)
        return kana.isEmpty ? point.pattern : kana
    }
}

/// 语法本单行：去掉星标图标，保留句型、分级、释义与已掌握标记。
private struct GrammarBookRow: View {
    let item: GrammarBookView.GrammarBookItem

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if item.showsJapanese {
                        Text(item.pattern)
                            .font(.system(size: 17, weight: .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    Text(item.level)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.brandAccent)
                        .fixedSize()
                }
                if item.showsChinese {
                    Text(item.meaning)
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if item.mastered {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 17))
                    .foregroundColor(.doneGreen)
            }
        }
        .padding(.vertical, 2)
    }
}
