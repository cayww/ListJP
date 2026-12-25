import SwiftUI

/// 语法本：星标加入语法本的全部语法；点击查看详情，右滑移出。
struct GrammarBookView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var detailPoint: GrammarPoint?
    @State private var pendingRemove: GrammarPoint?
    @State private var query = ""
    @State private var settledQuery = ""

    private var points: [GrammarPoint] { store.starredGrammarPoints() }

    private var tokens: [String] { SearchIndex.tokens(from: settledQuery) }

    /// 在语法本里按句型、读音、释义与说明过滤；搜索词为空时返回完整列表。
    /// 没有精确结果时，再按句型与读音做编辑距离兜底。
    private var filterResult: (items: [GrammarPoint], isFuzzy: Bool) {
        let base = points
        guard !tokens.isEmpty else { return (base, false) }
        let exact = base.filter { point in
            tokens.allSatisfy { point.searchText.contains($0) }
        }
        guard exact.isEmpty, SearchFuzzyMatcher.shouldFallback(exactCount: 0, tokens: tokens) else {
            return (exact, false)
        }
        let fuzzy = base.compactMap { point -> (point: GrammarPoint, distance: Int)? in
            guard let distance = SearchFuzzyMatcher.distance(tokens: tokens, in: point.fuzzySearchText) else { return nil }
            return (point, distance)
        }
        .sorted { $0.distance < $1.distance }
        .prefix(SearchFuzzyMatcher.maxResults)
        .map { $0.point }
        return (Array(fuzzy), !fuzzy.isEmpty)
    }

    private var filteredPoints: [GrammarPoint] { filterResult.items }

    private var searchSummary: String {
        if tokens.isEmpty { return "共 \(points.count) 条语法" }
        let result = filterResult
        return result.isFuzzy
            ? "找到 \(result.items.count) 条相近语法"
            : "找到 \(result.items.count) 条语法"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !points.isEmpty {
                    searchHeader
                }
                Group {
                    if points.isEmpty {
                        emptyState
                    } else if filteredPoints.isEmpty {
                        noMatchState
                    } else {
                        List {
                            Section {
                                ForEach(filteredPoints) { point in
                                Button {
                                    detailPoint = point
                                } label: {
                                    HStack(spacing: 6) {
                                        GrammarRow(point: point, showsLevel: true)
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(Color.secondary.opacity(0.5))
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) {
                                            pendingRemove = point
                                        } label: {
                                            Label("移出", systemImage: "star.slash")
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
            .onDebouncedSearch(query) { value in settledQuery = value }
            .navigationTitle("语法本（\(points.count)）")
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
                store.toggleGrammarStarred(point.id)
                ToolHaptic.tap()
                pendingRemove = nil
            }
            Button("取消", role: .cancel) { pendingRemove = nil }
        } message: { point in
            Text("「\(point.pattern)」将从语法本移除。")
        }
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
            Image(systemName: "star")
                .font(.system(size: 38))
                .foregroundColor(.secondary)
            Text("语法本为空")
                .font(.system(size: 17, weight: .medium))
            Text("在语法详情或记语法左滑可加入语法本")
                .font(.system(size: 15))
                .foregroundColor(.secondary)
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
            Text("可以换中文或日文关键词再试；多个关键词用空格分隔。")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

}
