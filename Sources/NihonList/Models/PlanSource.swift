import Foundation

/// 学习计划科目：记单词 / 记语法。新建计划、计划配置与计划库共用同一套来源模型。
enum PlanSubject: String, Hashable, CaseIterable, Identifiable {
    case words
    case grammar

    var id: String { rawValue }

    var unit: String { self == .words ? "词" : "条" }
    var title: String { self == .words ? "单词" : "语法" }
    var newPlanTitle: String { self == .words ? "新建单词计划" : "新建语法计划" }
    var collectionSectionTitle: String { "词书与合集" }
    var countLabel: String { self == .words ? "词单数量" : "分组数量" }
    var perListTitle: String { self == .words ? "每个词单" : "每组约" }
    var timesTitle: String { self == .words ? "每词单学" : "每组学" }
    var groupHeader: String { self == .words ? "词单划分" : "语法分组" }
    var totalTitle: String { self == .words ? "词库共" : "语法共" }
    var groupUnit: String { self == .words ? "个词单" : "组" }
}

/// 新建计划时可选的一个内容来源：标准/扩展库的 JLPT 级别，或某本词书 / 精选合集。
struct PlanSourceOption: Identifiable, Hashable {
    enum Kind: Hashable {
        case level(String)
        case collection(String)
    }

    let subject: PlanSubject
    let libraryRaw: String
    let kind: Kind
    let title: String
    /// 来源说明，如「扩展词库 · 词书」「标准词库 · 精选合集」。
    let note: String
    /// 补充说明，如级别副标题或合集原始备注。
    let summary: String
    let total: Int
    let unit: String

    var id: String {
        let kindID: String
        switch kind {
        case .level(let raw): kindID = "level:\(raw)"
        case .collection(let id): kindID = "collection:\(id)"
        }
        return "\(subject.rawValue)|\(libraryRaw)|\(kindID)"
    }

    var extended: Bool { libraryRaw == "extended" }

    var libraryTitle: String {
        switch subject {
        case .words:
            return (VocabLibrary(rawValue: libraryRaw) ?? .standard).title
        case .grammar:
            return (GrammarLibrary(rawValue: libraryRaw) ?? .standard).title
        }
    }

    var countText: String { "\(total) \(unit)" }
}

/// 根据两套内置词库实时列出可选来源，供「新建计划」选择页使用。
enum PlanSourceCatalog {
    static let vocabPlanLevels: [JLPTLevel] = [.n5, .n4, .n3, .n2, .n1]
    static let grammarPlanLevels: [String] = ["N5", "N4", "N3", "N2", "N1"]

    static func sources(for subject: PlanSubject, extended: Bool) -> [PlanSourceOption] {
        switch subject {
        case .words:
            return wordSources(extended: extended)
        case .grammar:
            return grammarSources(extended: extended)
        }
    }

    static func wordSource(for level: JLPTLevel, library: VocabLibrary) -> PlanSourceOption {
        let count = VocabStore.shared.wordCount(for: level, library: library)
        return PlanSourceOption(
            subject: .words,
            libraryRaw: library.rawValue,
            kind: .level(level.rawValue),
            title: level.title,
            note: "\(library.title) · JLPT 分级",
            summary: level.subtitle,
            total: count,
            unit: "词"
        )
    }

    static func wordSource(for collection: VocabCollection, library: VocabLibrary) -> PlanSourceOption {
        let count = VocabStore.shared.wordCount(in: collection, library: library)
        let kind = collection.id.hasPrefix("book:") ? "扩展词书" : (library == .standard ? "精选合集" : "词书")
        return PlanSourceOption(
            subject: .words,
            libraryRaw: library.rawValue,
            kind: .collection(collection.id),
            title: collection.name,
            note: "\(library.title) · \(kind)",
            summary: collection.note,
            total: count,
            unit: "词"
        )
    }

    static func grammarSource(level: String, library: GrammarLibrary) -> PlanSourceOption {
        let count = GrammarStore.shared.pointCount(level: level, library: library)
        return PlanSourceOption(
            subject: .grammar,
            libraryRaw: library.rawValue,
            kind: .level(level),
            title: GrammarStore.levelTitle(level),
            note: "\(library.title) · JLPT 分级",
            summary: "按 JLPT 级别划分的语法条目",
            total: count,
            unit: "条"
        )
    }

    static func grammarSource(for collection: GrammarCollection, library: GrammarLibrary) -> PlanSourceOption {
        let count = GrammarStore.shared.pointCount(in: collection, library: library)
        let kind = collection.id.hasPrefix("book:") ? "扩展词书" : (library == .standard ? "精选合集" : "词书")
        return PlanSourceOption(
            subject: .grammar,
            libraryRaw: library.rawValue,
            kind: .collection(collection.id),
            title: collection.name,
            note: "\(library.title) · \(kind)",
            summary: collection.note,
            total: count,
            unit: "条"
        )
    }

    private static func wordSources(extended: Bool) -> [PlanSourceOption] {
        let library: VocabLibrary = extended ? .extended : .standard
        let levelSources = vocabPlanLevels.map { wordSource(for: $0, library: library) }
        let collectionSources = VocabStore.shared.collections(for: library).map {
            wordSource(for: $0, library: library)
        }
        return levelSources + collectionSources
    }

    private static func grammarSources(extended: Bool) -> [PlanSourceOption] {
        let library: GrammarLibrary = extended ? .extended : .standard
        let levelSources = grammarPlanLevels.map { grammarSource(level: $0, library: library) }
        let collectionSources = GrammarStore.shared.collections(for: library).map {
            grammarSource(for: $0, library: library)
        }
        return levelSources + collectionSources
    }
}
