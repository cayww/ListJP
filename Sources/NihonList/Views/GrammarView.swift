import SwiftUI

/// 全部语法浏览：按内容库（标准 / 扩展）筛选并搜索；「查看已掌握」入口会带入已掌握范围。
struct GrammarLibraryView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    let startSearch: Bool
    let masteredOnly: Bool

    init(startSearch: Bool = false, masteredOnly: Bool = false) {
        self.startSearch = startSearch
        self.masteredOnly = masteredOnly
        _scope = State(initialValue: .all)
        _showSearch = State(initialValue: startSearch)
    }

    /// 内容库筛选：全部 / 标准语法库 / 扩展语法库。
    enum LibraryScope: String, CaseIterable, Identifiable {
        case all
        case standard
        case extended

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return "全部"
            case .standard: return GrammarLibrary.standard.title
            case .extended: return GrammarLibrary.extended.title
            }
        }
    }

    @State private var scope: LibraryScope
    @State private var query = ""
    @State private var settledQuery = ""
    @State private var showSearch = false
    @State private var detailPoint: GrammarPoint?
    @State private var snapshot = GrammarLibraryView.emptySnapshot

    /// 单次最多渲染的条数：关键词过宽时列表仍然轻量。
    private static let maxVisible = 120

    static let allTag = GrammarStore.allLevelTag

    /// 「全部」范围的并集：标准语法库在前，扩展语法库补上不重复的条目；只算一次。
    nonisolated static let allLibraryPoints: [GrammarPoint] = {
        var seen = Set<String>()
        var out: [GrammarPoint] = []
        for lib in [GrammarLibrary.standard, GrammarLibrary.extended] {
            for point in GrammarStore.shared.allItems(in: lib) where seen.insert(point.id).inserted {
                out.append(point)
            }
        }
        return out
    }()

    /// 预计算的检索串：搜索时不再反复拼接语法条目的全部字段。
    nonisolated static let searchTextCache: [String: String] = {
        var map: [String: String] = [:]
        for point in allLibraryPoints {
            map[point.id] = point.searchText
        }
        return map
    }()

    /// 预计算的句型 + 读音检索串，用于精确结果很少时的编辑距离兜底。
    nonisolated static let fuzzyTextCache: [String: String] = {
        var map: [String: String] = [:]
        for point in allLibraryPoints {
            map[point.id] = point.fuzzySearchText
        }
        return map
    }()

    private var scopePoints: [GrammarPoint] {
        let base: [GrammarPoint]
        switch scope {
        case .all: base = Self.allLibraryPoints
        case .standard: base = GrammarStore.shared.allItems(in: .standard)
        case .extended: base = GrammarStore.shared.allItems(in: .extended)
        }
        guard masteredOnly else { return base }
        return base.filter { store.grammarState($0.id).mastered }
    }

    private var sectionLevels: [String] {
        switch scope {
        case .all, .extended: return ["N5", "N4", "N3", "N2", "N1", GrammarStore.unleveledTag]
        case .standard: return ["N5", "N4", "N3", "N2", "N1"]
        }
    }

    private struct Snapshot {
        let countText: String
        let groups: [(level: String, items: [GrammarPoint])]
        let isTruncated: Bool
        let isEmptyQuery: Bool
    }

    private static let emptySnapshot = Snapshot(
        countText: "",
        groups: [],
        isTruncated: false,
        isEmptyQuery: true
    )

    private func makeSnapshot(query: String, searching: Bool) -> Snapshot {
        let scopePoints = self.scopePoints
        let tokens = SearchIndex.tokens(from: query)
        // 搜索模式且还没输入关键词：不列出全部语法，只给输入提示。
        if searching, tokens.isEmpty {
            return Snapshot(
                countText: "输入关键词搜索",
                groups: [],
                isTruncated: false,
                isEmptyQuery: true
            )
        }
        var matched: [GrammarPoint]
        var fuzzyCount = 0
        if tokens.isEmpty {
            matched = scopePoints
        } else {
            let exact = scopePoints.filter { point in
                let text = Self.searchTextCache[point.id] ?? point.searchText
                return tokens.allSatisfy { text.contains($0) }
            }
            matched = exact
            if SearchFuzzyMatcher.shouldFallback(exactCount: exact.count, tokens: tokens) {
                let exactIDs = Set(exact.map { $0.id })
                let fuzzy = scopePoints.compactMap { point -> (point: GrammarPoint, distance: Int)? in
                    guard !exactIDs.contains(point.id),
                          let distance = SearchFuzzyMatcher.distance(
                            tokens: tokens,
                            in: Self.fuzzyTextCache[point.id] ?? point.fuzzySearchText
                          ) else { return nil }
                    return (point, distance)
                }
                .sorted { $0.distance < $1.distance }
                .prefix(SearchFuzzyMatcher.maxResults)
                fuzzyCount = fuzzy.count
                matched.append(contentsOf: fuzzy.map { $0.point })
            }
        }
        let total = matched.count
        let shown = matched.prefix(Self.maxVisible)
        var buckets: [String: [GrammarPoint]] = [:]
        for point in shown {
            buckets[point.level, default: []].append(point)
        }
        let groups = sectionLevels.compactMap { level -> (level: String, items: [GrammarPoint])? in
            guard let items = buckets[level], !items.isEmpty else { return nil }
            return (level, items)
        }
        var countText: String
        if tokens.isEmpty {
            countText = masteredOnly ? "已掌握 \(total) 条" : "共 \(scopePoints.count) 条"
        } else {
            countText = total > shown.count
                ? "找到 \(total) 条 · 显示前 \(Self.maxVisible) 条"
                : "找到 \(total) 条"
            if fuzzyCount > 0 { countText += "（含相近结果）" }
        }
        return Snapshot(
            countText: countText,
            groups: groups,
            isTruncated: total > shown.count,
            isEmptyQuery: false
        )
    }

    var body: some View {
        NavigationStack {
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
                            Section("\(group.level) · \(group.items.count) 条") {
                                ForEach(group.items) { point in
                                    Button {
                                        detailPoint = point
                                    } label: {
                                        HStack(spacing: 6) {
                                            GrammarRow(point: point)
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundColor(Color.secondary.opacity(0.5))
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        if store.grammarState(point.id).mastered {
                                            Button {
                                                store.toggleGrammarMastered(point.id)
                                                ToolHaptic.success()
                                                store.toast = "已取消掌握"
                                            } label: {
                                                Label("取消掌握", systemImage: "checkmark.slash")
                                            }
                                            .tint(.doneGreen)
                                        }
                                    }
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
            .navigationTitle(masteredOnly ? "已掌握语法" : "全部语法")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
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
            .onAppear {
                if startSearch && !showSearch { showSearch = true }
            }
            .onDebouncedSearch(query) { value in
                settledQuery = value
                snapshot = makeSnapshot(query: value, searching: showSearch)
            }
            .task(id: "\(scope.rawValue)|\(showSearch)|\(masteredOnly)") {
                snapshot = makeSnapshot(query: settledQuery, searching: showSearch)
            }
        }
    }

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
                    withAnimation(motionAllowed ? MotionSpec.quick : nil) {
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
                .accessibilityLabel(showSearch ? "关闭搜索" : "搜索语法")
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
        SearchField(placeholder: "搜索语法或释义", text: $query)
    }

    private var emptyMessage: String {
        if showSearch && snapshot.isEmptyQuery { return "输入关键词搜索语法或释义" }
        if !settledQuery.isEmpty { return "没有找到匹配的语法" }
        return masteredOnly ? "还没有已掌握的语法" : "暂无语法"
    }
}

/// 语法列表行：句型 + 简短释义 + 语法本 / 已掌握标记。
struct GrammarRow: View {
    @EnvironmentObject var store: AppStore
    let point: GrammarPoint
    var showsLevel: Bool = false
    /// 单语显示时临时展开被隐藏的句型或释义（记语法页侧滑「显示」）。
    var revealed: Bool = false

    var body: some View {
        let state = store.grammarState(point.id)
        let mode = store.settings.grammarDisplayMode
        let meaning = point.displayMeaning.isEmpty ? point.category : point.displayMeaning
        let showPattern = mode != .chineseOnly || revealed
        let showMeaning = mode != .japaneseOnly || revealed
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                if showPattern || showsLevel {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if showPattern {
                            Text(point.pattern)
                                .font(.system(size: 17, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        if showsLevel {
                            Text(point.level)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.brandAccent)
                        }
                    }
                }
                if showMeaning {
                    Text(meaning)
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if state.starred {
                Image(systemName: "text.book.closed.fill")
                    .font(.system(size: 13))
                    .foregroundColor(.brandAccent)
            }
            if state.mastered {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 17))
                    .foregroundColor(.doneGreen)
            }
        }
        .padding(.vertical, 2)
    }
}
