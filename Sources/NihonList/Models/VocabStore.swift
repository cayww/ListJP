import Foundation

/// 内置词库：同时加载「标准词库」与「扩展词库」，按当前选中的版本提供查询。
/// 标准库沿用旧版资源（vocab.json / vocab_collections.json），扩展库使用 vocab_ext.json / vocab_collections_ext.json。
///
/// 扩展库里级别为空（原显示为「未分级」）的词条实际上来自 MOJiTest 的导入词书
/// （绿宝书 lvbaoshu、白宝书 baibaoshu、考研、高考等），加载时按来源标签派生为命名词书合集，
/// 不再作为「未分级」级别供新建计划选择。
final class VocabStore {
    static let shared = VocabStore()

    struct LibraryData {
        let words: [VocabWord]
        let byID: [String: VocabWord]
        let byLevel: [JLPTLevel: [VocabWord]]
        let collections: [VocabCollection]
        /// 合集 → 有效词条数（去重、可解析），避免列表反复计算。
        let collectionCounts: [String: Int]
    }

    private let data: [VocabLibrary: LibraryData]
    private(set) var library: VocabLibrary = .standard

    var words: [VocabWord] { current.words }
    var byID: [String: VocabWord] { current.byID }
    var byLevel: [JLPTLevel: [VocabWord]] { current.byLevel }
    var collections: [VocabCollection] { current.collections }
    /// 当前词库包含的级别（扩展库多一个未标级的「其他词汇」）。
    var levels: [JLPTLevel] { library.levels }

    private var current: LibraryData {
        data[library] ?? LibraryData(words: [], byID: [:], byLevel: [:], collections: [], collectionCounts: [:])
    }

    private init() {
        var loaded: [VocabLibrary: LibraryData] = [:]
        for lib in VocabLibrary.allCases {
            loaded[lib] = Self.load(lib)
        }
        self.data = loaded
    }

    func selectLibrary(_ newLibrary: VocabLibrary) {
        library = newLibrary
    }

    // MARK: - Loading

    private static func load(_ library: VocabLibrary) -> LibraryData {
        guard
            let url = Bundle.module.url(forResource: library.vocabResource, withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let file = try? JSONDecoder().decode(VocabFile.self, from: data)
        else {
            return LibraryData(words: [], byID: [:], byLevel: [:], collections: [], collectionCounts: [:])
        }
        let byID = Dictionary(file.words.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var grouped: [JLPTLevel: [VocabWord]] = [:]
        for level in JLPTLevel.allCases {
            grouped[level] = file.words.filter { $0.l == level.rawValue }
        }
        var collections: [VocabCollection] = []
        if let cURL = Bundle.module.url(forResource: library.collectionsResource, withExtension: "json"),
           let cData = try? Data(contentsOf: cURL),
           let cFile = try? JSONDecoder().decode(VocabCollectionFile.self, from: cData) {
            collections = cFile.collections
        }
        if library == .extended {
            collections = derivedBookCollections(from: file.words) + collections
        }
        var counts: [String: Int] = [:]
        for collection in collections {
            var seen = Set<String>()
            var count = 0
            for id in collection.ids where byID[id] != nil {
                if seen.insert(id).inserted { count += 1 }
            }
            counts[collection.id] = count
        }
        return LibraryData(
            words: file.words,
            byID: byID,
            byLevel: grouped,
            collections: collections,
            collectionCounts: counts
        )
    }

    /// 把扩展库中带来源标签的「未分级」词条归类为可选的命名词书。
    private static func derivedBookCollections(from words: [VocabWord]) -> [VocabCollection] {
        func ids(where predicate: (VocabWord) -> Bool) -> [String] {
            words.filter(predicate).map(\.id)
        }
        func hasTag(_ word: VocabWord, _ tag: String) -> Bool {
            (word.t ?? []).contains(tag)
        }
        let books: [VocabCollection] = [
            VocabCollection(
                id: "book:lvbaoshu",
                name: "绿宝书词汇",
                note: "扩展词书 · 绿宝书",
                ids: ids { hasTag($0, "lvbaoshu") }
            ),
            VocabCollection(
                id: "book:baibaoshu",
                name: "白宝书词汇",
                note: "扩展词书 · 白宝书（考研）",
                ids: ids { hasTag($0, "baibaoshu") }
            ),
            VocabCollection(
                id: "book:kaoyan",
                name: "考研词汇",
                note: "扩展词书 · 考研",
                ids: ids { hasTag($0, "考研") }
            ),
            VocabCollection(
                id: "book:gaokao",
                name: "高考词汇",
                note: "扩展词书 · 高考",
                ids: ids { hasTag($0, "高考") }
            ),
            VocabCollection(
                id: "book:other",
                name: "其他扩展词汇",
                note: "扩展词书 · 未归类",
                ids: ids { $0.l.isEmpty && ($0.t ?? []).isEmpty }
            ),
        ]
        return books.filter { !$0.ids.isEmpty }
    }

    // MARK: - Queries (current library)

    func words(for level: JLPTLevel) -> [VocabWord] { current.byLevel[level] ?? [] }

    func word(_ id: String) -> VocabWord? { current.byID[id] }

    func collection(id: String) -> VocabCollection? {
        current.collections.first { $0.id == id }
    }

    /// 合集内单词，按合集 id 顺序返回并去重。
    func words(in collection: VocabCollection) -> [VocabWord] {
        words(in: collection, library: library)
    }

    func words(inCollectionID id: String) -> [VocabWord] {
        guard let collection = collection(id: id) else { return [] }
        return words(in: collection)
    }

    func wordCount(in collection: VocabCollection) -> Int {
        current.collectionCounts[collection.id] ?? 0
    }

    // MARK: - Queries (explicit library, for cross-library plan library & source picker)

    /// 指定词库的全部单词（全词库搜索等跨库浏览场景使用）。
    func allWords(in lib: VocabLibrary) -> [VocabWord] {
        data[lib]?.words ?? []
    }

    func words(for level: JLPTLevel, library lib: VocabLibrary) -> [VocabWord] {
        data[lib]?.byLevel[level] ?? []
    }

    func collections(for lib: VocabLibrary) -> [VocabCollection] {
        data[lib]?.collections ?? []
    }

    func collection(id: String, library lib: VocabLibrary) -> VocabCollection? {
        data[lib]?.collections.first { $0.id == id }
    }

    func words(in collection: VocabCollection, library lib: VocabLibrary) -> [VocabWord] {
        guard let byID = data[lib]?.byID else { return [] }
        var seen = Set<String>()
        return collection.ids.compactMap { id in
            guard seen.insert(id).inserted else { return nil }
            return byID[id]
        }
    }

    func wordCount(in collection: VocabCollection, library lib: VocabLibrary) -> Int {
        data[lib]?.collectionCounts[collection.id] ?? 0
    }

    func wordCount(for level: JLPTLevel, library lib: VocabLibrary) -> Int {
        data[lib]?.byLevel[level]?.count ?? 0
    }

    /// 在两套内置词库中查找（生词本等跨库场景使用）。
    func wordInAnyLibrary(_ id: String) -> VocabWord? {
        if let w = current.byID[id] { return w }
        for lib in VocabLibrary.allCases where lib != library {
            if let w = data[lib]?.byID[id] { return w }
        }
        return nil
    }

    /// 判断某个词 id 属于哪套词库，用于把发音请求路由到对应目录。
    func library(for id: String) -> VocabLibrary? {
        for lib in VocabLibrary.allCases where data[lib]?.byID[id] != nil {
            return lib
        }
        return nil
    }

    /// 指定词库的全部词 id，用于按词库预下载发音。
    func wordIDs(for library: VocabLibrary) -> [String] {
        data[library]?.words.map(\.id) ?? []
    }
}
