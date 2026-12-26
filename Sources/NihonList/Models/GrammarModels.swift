import Foundation

struct GrammarExample: Codable, Hashable {
    var jp: String
    var zh: String
    /// 振假名读音（格式同单词例句，如「専門[せんもん] 家[か]」），可选以兼容旧数据。
    var r: String? = nil
}

struct GrammarSense: Codable, Hashable {
    var meaning: String
    var jpMeaning: String
    var connection: String
    var category: String
    var explainCN: String
    var explainJP: String
    var attentionCN: String
    var attentionJP: String
    var examples: [GrammarExample]
}

struct GrammarComparison: Codable, Hashable {
    var names: [String]
    var text: String
}

struct GrammarPoint: Codable, Identifiable, Hashable {
    var id: String
    var pattern: String
    var level: String
    var kana: String
    var category: String
    var meaning: String
    var basis: String
    var similar: [String]
    var senses: [GrammarSense]
    var comparisons: [GrammarComparison]
    /// 来源词书分类（扩展语法库中如 `lvbaoshu` 表示绿宝书），可选以兼容旧数据。
    var t: [String]? = nil

    var displayMeaning: String {
        let trimmed = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        guard let first = senses.first else { return "" }
        let fallback = first.explainCN.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let sentence = fallback.split(separator: "。").first else { return "" }
        let text = String(sentence)
        return text.count <= 30 ? text : String(text.prefix(30)) + "…"
    }

    var searchText: String {
        var parts = [pattern, meaning, category, kana]
        for sense in senses {
            parts.append(sense.meaning)
            parts.append(sense.jpMeaning)
            parts.append(sense.connection)
            parts.append(sense.explainCN)
            parts.append(sense.attentionCN)
        }
        return SearchTextNormalizer.normalize(parts.joined(separator: "\n"))
    }

    /// 仅句型与读音，用于精确结果很少时的编辑距离兜底。
    var fuzzySearchText: String {
        SearchTextNormalizer.normalize("\(pattern) \(kana)")
    }
}

struct GrammarCollection: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var note: String
    var ids: [String]
}

struct GrammarFile: Codable {
    var version: Int
    var levels: [String]
    var count: Int
    var items: [GrammarPoint]
    var collections: [GrammarCollection]
}

/// 语法学习计划配置（遗忘曲线：按天记忆新分组 + 间隔复习）。
struct GrammarPlanConfig: Codable, Equatable {
    var level: String
    var totalLists: Int
    var sequential: Bool
    var seed: UInt64
    var createdAt: Date
    var customReviewOffsets: [Int]? = nil
    /// 可选：语法合集 ID；为 nil 表示 JLPT 语法库分级。
    var collectionID: String? = nil
    /// 可选：内置语法库版本（nil 表示标准库，兼容旧数据）。
    var libraryRaw: String? = nil

    var effectiveReviewOffsets: [Int] {
        let list = (customReviewOffsets ?? PlanConfig.defaultReviewOffsets).filter { $0 > 0 }
        return list.isEmpty ? PlanConfig.defaultReviewOffsets : list
    }
}

struct GrammarPlanProgress: Codable, Equatable {
    var config: GrammarPlanConfig
    var lists: [[String]]
    var dayDone: [String: [String]]
    var currentDay: Int
    /// 可选字段：兼容已保存的旧语法计划。
    var sortMode: SortMode? = nil
    var shuffleSeed: UInt64? = nil
    /// 可选：计划开始日期（yyyy-MM-dd）；晚于今天时表示计划延后到该日开始显示。
    var startDate: String? = nil
}

struct GrammarTask: Identifiable, Hashable {
    var id: String
    var kind: TaskKind
    var listIndex: Int
    var done: Bool

    var listNumber: Int { listIndex + 1 }

    var displayName: String { "语法\(listNumber)" }

    var actionTitle: String { "完成\(displayName)的\(kind.title)打卡" }
}

/// 单个语法点的学习状态（存入 PersistedState）。
struct GrammarState: Codable, Hashable {
    var mastered: Bool = false
    var starred: Bool = false
    /// 加入语法本的时间，用于「从新到旧 / 从旧到新」排序；旧数据为空。
    var starredAt: Date? = nil
    /// 「不熟次数」，可选以兼容旧 state.json。
    var hardness: Int? = nil
}

/// 语法数据：同时加载「标准语法库」与「扩展语法库」，按当前选中的版本提供查询。
/// 标准库使用 grammar.json，扩展库使用 grammar_ext.json（空级别归一为「未分级」）。
final class GrammarStore {
    static let shared = GrammarStore()

    /// 旧数据中未标注级别的通用语法（扩展语法库中 `level == ""`，实际主要来自绿宝书）。
    static let unleveledTag = "未分级"
    static let allLevelTag = "全部"

    struct LibraryData {
        let items: [GrammarPoint]
        let collections: [GrammarCollection]
        let byID: [String: GrammarPoint]
        /// 合集 → 有效语法条数（去重、可解析）。
        let collectionCounts: [String: Int]
    }

    private let data: [GrammarLibrary: LibraryData]
    private(set) var library: GrammarLibrary = .standard

    var items: [GrammarPoint] { current.items }
    var collections: [GrammarCollection] { current.collections }
    /// 两套内置语法库的全部条目（语法本等跨库场景使用）。
    var allItemsAcrossLibraries: [GrammarPoint] {
        GrammarLibrary.allCases.flatMap { data[$0]?.items ?? [] }
    }
    /// 当前语法库包含的级别（扩展库多一个「未分级」）。
    var levels: [String] { library.levels }

    private var current: LibraryData {
        data[library] ?? LibraryData(items: [], collections: [], byID: [:], collectionCounts: [:])
    }

    /// 级别显示名：JLPT 级别加前缀，未标级的旧条目归入「其他语法」。
    static func levelTitle(_ level: String) -> String {
        level == unleveledTag ? "其他语法" : "JLPT \(level)"
    }

    private init() {
        var loaded: [GrammarLibrary: LibraryData] = [:]
        for lib in GrammarLibrary.allCases {
            loaded[lib] = Self.load(lib)
        }
        self.data = loaded
    }

    func selectLibrary(_ newLibrary: GrammarLibrary) {
        library = newLibrary
    }

    private static func load(_ library: GrammarLibrary) -> LibraryData {
        let file: GrammarFile
        if let url = Bundle.module.url(forResource: library.grammarResource, withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(GrammarFile.self, from: data) {
            file = decoded
        } else {
            file = GrammarFile(version: 1, levels: library.levels, count: 0, items: [], collections: [])
        }
        // 把空级别统一归入「未分级」，供级别筛选、旧计划与统计使用。
        let normalized = file.items.map { item -> GrammarPoint in
            var p = item
            if p.level.isEmpty { p.level = GrammarStore.unleveledTag }
            return p
        }
        var index: [String: GrammarPoint] = [:]
        for item in normalized {
            index[item.id] = item
        }
        var collections = file.collections
        if library == .extended {
            collections = derivedBookCollections(from: normalized) + collections
        }
        var counts: [String: Int] = [:]
        for collection in collections {
            var seen = Set<String>()
            var count = 0
            for id in collection.ids where index[id] != nil {
                if seen.insert(id).inserted { count += 1 }
            }
            counts[collection.id] = count
        }
        return LibraryData(items: normalized, collections: collections, byID: index, collectionCounts: counts)
    }

    /// 扩展语法库中未标级别、带 `lvbaoshu` 来源的条目归入「绿宝书语法」，其余未归类条目并入「其他扩展语法」。
    private static func derivedBookCollections(from items: [GrammarPoint]) -> [GrammarCollection] {
        let greenIDs = items.filter { ($0.t ?? []).contains("lvbaoshu") }.map(\.id)
        let otherIDs = items.filter { $0.level == unleveledTag && ($0.t ?? []).isEmpty }.map(\.id)
        let books: [GrammarCollection] = [
            GrammarCollection(id: "book:lvbaoshu", name: "绿宝书语法", note: "扩展词书 · 绿宝书", ids: greenIDs),
            GrammarCollection(id: "book:other", name: "其他扩展语法", note: "扩展词书 · 未归类", ids: otherIDs),
        ]
        return books.filter { !$0.ids.isEmpty }
    }

    // MARK: - Queries (current library)

    func point(id: String) -> GrammarPoint? {
        current.byID[id]
    }

    func points(ids: [String]) -> [GrammarPoint] {
        ids.compactMap { current.byID[$0] }
    }

    func points(level: String) -> [GrammarPoint] {
        current.items.filter { $0.level == level }
    }

    func collection(id: String) -> GrammarCollection? {
        current.collections.first { $0.id == id }
    }

    func pointCount(in collection: GrammarCollection) -> Int {
        current.collectionCounts[collection.id] ?? 0
    }

    // MARK: - Queries (explicit library)

    /// 指定语法库的全部条目（跨库浏览与全局搜索使用）。
    func allItems(in lib: GrammarLibrary) -> [GrammarPoint] {
        data[lib]?.items ?? []
    }

    func points(level: String, library lib: GrammarLibrary) -> [GrammarPoint] {
        data[lib]?.items.filter { $0.level == level } ?? []
    }

    func pointCount(level: String, library lib: GrammarLibrary) -> Int {
        data[lib]?.items.filter { $0.level == level }.count ?? 0
    }

    func collections(for lib: GrammarLibrary) -> [GrammarCollection] {
        data[lib]?.collections ?? []
    }

    func collection(id: String, library lib: GrammarLibrary) -> GrammarCollection? {
        data[lib]?.collections.first { $0.id == id }
    }

    func points(ids: [String], library lib: GrammarLibrary) -> [GrammarPoint] {
        guard let byID = data[lib]?.byID else { return [] }
        var seen = Set<String>()
        return ids.compactMap { id in
            guard seen.insert(id).inserted else { return nil }
            return byID[id]
        }
    }

    func pointCount(in collection: GrammarCollection, library lib: GrammarLibrary) -> Int {
        data[lib]?.collectionCounts[collection.id] ?? 0
    }
}
