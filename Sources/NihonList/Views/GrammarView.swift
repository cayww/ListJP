import SwiftUI

/// 全部语法浏览：按级别筛选 / 搜索、掌握与语法本筛选、精选合集。
struct GrammarLibraryView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let startSearch: Bool
    let initialFilter: GrammarFilter
    let initialLevel: String?
    var onPlanStarted: (() -> Void)? = nil

    init(startSearch: Bool = false, initialFilter: GrammarFilter = .all, initialLevel: String? = nil, onPlanStarted: (() -> Void)? = nil) {
        self.startSearch = startSearch
        self.initialFilter = initialFilter
        self.initialLevel = initialLevel
        self.onPlanStarted = onPlanStarted
        _selectedLevel = State(initialValue: initialLevel ?? GrammarLibraryView.allTag)
        _filter = State(initialValue: initialFilter)
    }

    @State private var selectedLevel: String
    @State private var query = ""
    @State private var filter: GrammarFilter
    @State private var showSearch = false
    @State private var showCollections = false
    @State private var detailPoint: GrammarPoint?

    static let allTag = GrammarStore.allLevelTag
    private var levelOptions: [String] { [Self.allTag] + GrammarStore.levels }

    private var scopePoints: [GrammarPoint] {
        if selectedLevel == Self.allTag { return GrammarStore.shared.items }
        return GrammarStore.shared.points(level: selectedLevel)
    }

    private var masteredInScope: Int {
        if selectedLevel == Self.allTag { return store.masteredGrammarCount() }
        return store.masteredGrammarCount(level: selectedLevel)
    }

    private var groups: [(level: String, items: [GrammarPoint])] {
        let tokens = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        let matched = scopePoints.filter { point in
            let state = store.grammarState(point.id)
            switch filter {
            case .all: break
            case .unmastered: if state.mastered { return false }
            case .mastered: if !state.mastered { return false }
            case .starred: if !state.starred { return false }
            }
            guard !tokens.isEmpty else { return true }
            let text = point.searchText
            return tokens.allSatisfy { text.contains($0) }
        }
        return GrammarStore.levels.compactMap { level in
            if selectedLevel != Self.allTag && level != selectedLevel { return nil }
            let items = matched.filter { $0.level == level }
            return items.isEmpty ? nil : (level, items)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                List {
                    if groups.isEmpty {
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
                        ForEach(groups, id: \.level) { group in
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
            .navigationTitle("全部语法")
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
            .sheet(isPresented: $showCollections) {
                NavigationStack {
                    GrammarCollectionsView(onPlanStarted: {
                        showCollections = false
                        if let onPlanStarted { onPlanStarted() } else { dismiss() }
                    })
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("完成") { showCollections = false }
                            }
                        }
                }
                .presentationDragIndicator(.visible)
            }
            .onAppear {
                selectedLevel = initialLevel ?? store.settings.grammarDefaultLevel
                filter = initialFilter
                if startSearch { showSearch = true }
            }
            .onChange(of: store.settings.grammarDefaultLevel) { _, newValue in
                if initialLevel == nil { selectedLevel = newValue }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                levelMenu
                VStack(alignment: .leading, spacing: 3) {
                    Text("已掌握 \(masteredInScope) / \(scopePoints.count)")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    ProgressView(value: Double(masteredInScope), total: Double(max(scopePoints.count, 1)))
                        .tint(.brandAccent)
                }
                HStack(spacing: 0) {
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

                    filterMenu

                    Button {
                        showCollections = true
                    } label: {
                        Image(systemName: "square.stack.3d.up")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundColor(.primary)
                            .frame(width: 36, height: 38)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("精选合集")
                }
            }
            if showSearch {
                searchField
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 8)
    }

    private var levelMenu: some View {
        Menu {
            ForEach(levelOptions, id: \.self) { level in
                Button {
                    selectedLevel = level
                } label: {
                    HStack {
                        Text(level)
                        if selectedLevel == level { Image(systemName: "checkmark") }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(selectedLevel)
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
        .accessibilityLabel("选择级别：\(selectedLevel)")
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

    private var filterMenu: some View {
        Menu {
            ForEach(GrammarFilter.allCases) { item in
                Button {
                    filter = item
                } label: {
                    HStack {
                        Text(item.title)
                        if filter == item { Image(systemName: "checkmark") }
                    }
                }
            }
        } label: {
            Image(systemName: filter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: 36, height: 38)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("筛选")
    }

    private var emptyMessage: String {
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "没有找到匹配的语法" }
        switch filter {
        case .all: return "暂无语法"
        case .unmastered: return "这一范围内都已经掌握"
        case .mastered: return "还没有标记已掌握的语法"
        case .starred: return "语法本还是空的"
        }
    }
}

enum GrammarFilter: String, CaseIterable, Identifiable {
    case all
    case unmastered
    case mastered
    case starred

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部语法"
        case .unmastered: return "未掌握"
        case .mastered: return "已掌握"
        case .starred: return "语法本"
        }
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

/// 精选合集列表（教材 / 考点专题）。
struct GrammarCollectionsView: View {
    var onPlanStarted: (() -> Void)? = nil
    private let collections = GrammarStore.shared.collections

    var body: some View {
        List {
            ForEach(collections) { collection in
                NavigationLink {
                    GrammarCollectionDetailView(collection: collection, onPlanStarted: onPlanStarted)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(collection.name)
                            .font(.system(size: 16))
                        Text("\(collection.ids.count) 条语法")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .navigationTitle("精选合集")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 单个合集内的语法列表。
struct GrammarCollectionDetailView: View {
    @EnvironmentObject var store: AppStore
    let collection: GrammarCollection
    var onPlanStarted: (() -> Void)? = nil

    @State private var showPlanSetup = false

    private var points: [GrammarPoint] {
        var seen = Set<String>()
        return collection.ids.compactMap { id -> GrammarPoint? in
            guard seen.insert(id).inserted else { return nil }
            return GrammarStore.shared.point(id: id)
        }
    }

    private var plan: GrammarPlanProgress? { store.grammarPlan(forCollection: collection.id) }

    private var isActivePlan: Bool {
        plan != nil && store.grammarActiveKey == AppStore.collectionPlanKey(collectionID: collection.id)
    }

    private var studyTitle: String {
        guard let plan else { return "用这个合集记语法" }
        return isActivePlan ? "当前语法计划 · 第 \(plan.currentDay) 天" : "继续记语法 · 第 \(plan.currentDay) 天"
    }

    var body: some View {
        List {
            Section {
                Button {
                    studyAction()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: plan == nil ? "character.book.closed" : "character.book.closed.fill")
                            .font(.system(size: 17))
                            .foregroundColor(.brandAccent)
                        Text(studyTitle)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.primary)
                        Spacer(minLength: 6)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Color.secondary.opacity(0.5))
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if !collection.note.isEmpty {
                Section {
                    Text(collection.note)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Section("\(points.count) 条语法") {
                ForEach(points) { point in
                    NavigationLink {
                        GrammarDetailView(point: point)
                    } label: {
                        GrammarRow(point: point, showsLevel: true)
                    }
                }
            }
        }
        .navigationTitle(collection.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showPlanSetup) {
            CollectionPlanSetupSheet(
                kind: .grammar,
                collectionName: collection.name,
                total: points.count
            ) { listCount, sequential, preset in
                store.updateSettings { $0.studyModeRaw = StudyMode.grammar.rawValue }
                _ = store.startGrammarCollectionPlan(
                    collectionID: collection.id,
                    totalLists: listCount,
                    sequential: sequential,
                    reviewOffsets: preset.offsets
                )
                onPlanStarted?()
            }
        }
    }

    private func studyAction() {
        if plan != nil {
            let key = AppStore.collectionPlanKey(collectionID: collection.id)
            store.updateSettings { $0.studyModeRaw = StudyMode.grammar.rawValue }
            store.switchGrammarPlan(key: key)
            onPlanStarted?()
        } else {
            showPlanSetup = true
        }
    }
}
