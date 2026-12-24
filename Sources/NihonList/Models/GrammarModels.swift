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
        }
        return parts.joined(separator: "\n").lowercased()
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
    /// 可选：语法精选合集 ID；为 nil 表示 JLPT 语法库。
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
    /// 「不熟次数」，可选以兼容旧 state.json。
    var hardness: Int? = nil
}

/// 语法数据：同时加载「标准语法库」与「扩展语法库」，按当前选中的版本提供查询。
/// 标准库使用 grammar.json，扩展库使用 grammar_ext.json（空级别归一为「未分级」）。
final class GrammarStore {
    static let shared = GrammarStore()

    /// 未标注级别的通用语法（扩展语法库中 `level == ""`）。
    static let unleveledTag = "未分级"
    static let allLevelTag = "全部"

    struct LibraryData {
        let items: [GrammarPoint]
        let collections: [GrammarCollection]
        let byID: [String: GrammarPoint]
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
        data[library] ?? LibraryData(items: [], collections: [], byID: [:])
    }

    /// 级别显示名：JLPT 级别加前缀，未分级保持原样。
    static func levelTitle(_ level: String) -> String {
        level == unleveledTag ? unleveledTag : "JLPT \(level)"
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
        // 把空级别统一归入「未分级」，供级别筛选与学习计划使用。
        let normalized = file.items.map { item -> GrammarPoint in
            var p = item
            if p.level.isEmpty { p.level = GrammarStore.unleveledTag }
            return p
        }
        var index: [String: GrammarPoint] = [:]
        for item in normalized {
            index[item.id] = item
        }
        return LibraryData(items: normalized, collections: file.collections, byID: index)
    }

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
}
