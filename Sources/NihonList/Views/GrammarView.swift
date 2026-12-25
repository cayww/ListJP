import SwiftUI

/// 全部语法浏览：按内容库（标准 / 扩展）筛选并搜索；「查看已掌握」入口会带入已掌握范围。
struct GrammarLibraryView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let startSearch: Bool
    let masteredOnly: Bool

    init(startSearch: Bool = false, masteredOnly: Bool = false) {
        self.startSearch = startSearch
        self.masteredOnly = masteredOnly
        _scope = State(initialValue: .all)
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
    @State private var showSearch = false
    @State private var detailPoint: GrammarPoint?

    static let allTag = GrammarStore.allLevelTag

    /// 「全部」范围的并集：标准语法库在前，扩展语法库补上不重复的条目；只算一次。
    private static let allLibraryPoints: [GrammarPoint] = {
        var seen = Set<String>()
        var out: [GrammarPoint] = []
        for lib in [GrammarLibrary.standard, GrammarLibrary.extended] {
            for point in GrammarStore.shared.allItems(in: lib) where seen.insert(point.id).inserted {
                out.append(point)
            }
        }
        return out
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
    }

    private func makeSnapshot() -> Snapshot {
        let scopePoints = self.scopePoints
        let tokens = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        let matched: [GrammarPoint]
        if tokens.isEmpty {
            matched = scopePoints
        } else {
            matched = scopePoints.filter { point in
                let text = point.searchText
                return tokens.allSatisfy { text.contains($0) }
            }
        }
        var buckets: [String: [GrammarPoint]] = [:]
        for point in matched {
            buckets[point.level, default: []].append(point)
        }
        let groups = sectionLevels.compactMap { level -> (level: String, items: [GrammarPoint])? in
            guard let items = buckets[level], !items.isEmpty else { return nil }
            return (level, items)
        }
        let countText: String
        if tokens.isEmpty {
            countText = masteredOnly ? "已掌握 \(matched.count) 条" : "共 \(scopePoints.count) 条"
        } else {
            countText = "找到 \(matched.count) 条"
        }
        return Snapshot(countText: countText, groups: groups)
    }

    var body: some View {
        let snapshot = makeSnapshot()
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
                    }
                }
                .listStyle(.insetGrouped)
                .scrollDismissesKeyboard(.interactively)
            }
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
                if startSearch { showSearch = true }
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
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15))
                .foregroundColor(.secondary)
            TextField("搜索语法或释义", text: $query)
                .font(.system(size: 16))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.card)
        )
    }

    private var emptyMessage: String {
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "没有找到匹配的语法" }
        return masteredOnly ? "还没有已掌握的语法" : "暂无语法"
    }
}

/// 语法列表行：句型 + 简短释义 + 语法本 / 已掌握标记。
struct GrammarRow: View {
    @EnvironmentObject var store: AppStore
    let point: GrammarPoint
    var showsLevel: Bool = false

    var body: some View {
        let state = store.grammarState(point.id)
        let mode = store.settings.grammarDisplayMode
        let meaning = point.displayMeaning.isEmpty ? point.category : point.displayMeaning
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if mode != .chineseOnly {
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
                if mode != .japaneseOnly {
                    Text(meaning)
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if state.starred {
                Image(systemName: "star.fill")
                    .font(.system(size: 12))
                    .foregroundColor(.yellow)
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
