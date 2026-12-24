import SwiftUI

/// 全词库浏览与搜索：默认展示全部单词，可按级别 / 掌握状态 / 生词本筛选并搜索；
/// 点词发音、加入生词本、查词典、跳到计划中的词单。
struct SearchView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    static let allTag = "全部"

    @State private var selectedLevel = SearchView.allTag
    @State private var filter: WordSearchFilter = .all
    @State private var showSearch = true
    @State private var query = ""
    @State private var showCollections = false
    @State private var detailWord: VocabWord?
    @State private var searchTab: SearchTab = .words

    private enum SearchTab: String, CaseIterable, Identifiable {
        case words
        case examples
        case examQuestions

        var id: String { rawValue }
        var title: String {
            switch self {
            case .words: return "单词"
            case .examples: return "例句"
            case .examQuestions: return "真题"
            }
        }
    }

    private var levelOptions: [String] { [Self.allTag] + VocabStore.shared.levels.map(\.title) }

    private var selectedLevelValue: String? {
        VocabStore.shared.levels.first { $0.title == selectedLevel }?.rawValue
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var scopeWords: [VocabWord] {
        if selectedLevel == Self.allTag { return VocabStore.shared.words }
        guard let value = selectedLevelValue else { return [] }
        return VocabStore.shared.words.filter { $0.l == value }
    }

    private var masteredInScope: Int {
        let known = store.knownWordIDs()
        guard !known.isEmpty else { return 0 }
        return scopeWords.reduce(0) { $0 + (known.contains($1.id) ? 1 : 0) }
    }

    private var groups: [(level: JLPTLevel, items: [VocabWord])] {
        let known = store.knownWordIDs()
        let tokens = trimmedQuery.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        let matched = scopeWords.filter { word in
            switch filter {
            case .all:
                break
            case .unmastered:
                if known.contains(word.id) { return false }
            case .mastered:
                if !known.contains(word.id) { return false }
            case .starred:
                if !store.isStarred(word.id) { return false }
            }
            guard !tokens.isEmpty else { return true }
            let text = "\(word.w) \(word.k) \(word.m)".lowercased()
            return tokens.allSatisfy { text.contains($0) }
        }
        return VocabStore.shared.levels.compactMap { level in
            if selectedLevel != Self.allTag && level.title != selectedLevel { return nil }
            let items = matched.filter { $0.l == level.rawValue }
            return items.isEmpty ? nil : (level, items)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("搜索范围", selection: $searchTab) {
                    ForEach(SearchTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 6)

                if searchTab == .examples {
                    ExampleSearchView()
                } else if searchTab == .examQuestions {
                    ExamQuestionSearchView()
                } else {
                    wordSearchContent
                }
            }
            .navigationTitle("搜索")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $detailWord) { word in
                DictionarySheet(word: word)
            }
            .sheet(isPresented: $showCollections) {
                NavigationStack {
                    VocabCollectionsView(onPlanStarted: {
                        showCollections = false
                        dismiss()
                    })
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("完成") { showCollections = false }
                            }
                        }
                }
                .presentationDragIndicator(.visible)
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var wordSearchContent: some View {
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
                            Section("\(group.level.title) · \(group.items.count) 词") {
                                ForEach(group.items) { word in
                                    row(word)
                                }
                            }
                        }
                    }
                }
            .listStyle(.insetGrouped)
            .scrollDismissesKeyboard(.interactively)
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                levelMenu
                VStack(alignment: .leading, spacing: 3) {
                    Text("已掌握 \(masteredInScope) / \(scopeWords.count)")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    ProgressView(value: Double(masteredInScope), total: Double(max(scopeWords.count, 1)))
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
                    .accessibilityLabel(showSearch ? "关闭搜索" : "搜索单词")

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
            TextField("搜索单词或释义", text: $query)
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
            ForEach(WordSearchFilter.allCases) { item in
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
        if !trimmedQuery.isEmpty { return "没有找到匹配的单词" }
        switch filter {
        case .all: return "暂无单词"
        case .unmastered: return "这一范围内都已经掌握"
        case .mastered: return "还没有已掌握的单词"
        case .starred: return "生词本还是空的"
        }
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

enum WordSearchFilter: String, CaseIterable, Identifiable {
    case all
    case unmastered
    case mastered
    case starred

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部单词"
        case .unmastered: return "未掌握"
        case .mastered: return "已掌握"
        case .starred: return "生词本"
        }
    }
}
