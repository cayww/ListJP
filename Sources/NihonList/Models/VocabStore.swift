import Foundation

/// 内置词库：同时加载「标准词库」与「扩展词库」，按当前选中的版本提供查询。
/// 标准库沿用旧版资源（vocab.json / vocab_collections.json），扩展库使用 vocab_ext.json / vocab_collections_ext.json。
final class VocabStore {
    static let shared = VocabStore()

    struct LibraryData {
        let words: [VocabWord]
        let byID: [String: VocabWord]
        let byLevel: [JLPTLevel: [VocabWord]]
        let collections: [VocabCollection]
    }

    private let data: [VocabLibrary: LibraryData]
    private(set) var library: VocabLibrary = .standard

    var words: [VocabWord] { current.words }
    var byID: [String: VocabWord] { current.byID }
    var byLevel: [JLPTLevel: [VocabWord]] { current.byLevel }
    var collections: [VocabCollection] { current.collections }
    /// 当前词库包含的级别（扩展库多一个「未分级」）。
    var levels: [JLPTLevel] { library.levels }

    private var current: LibraryData {
        data[library] ?? LibraryData(words: [], byID: [:], byLevel: [:], collections: [])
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

    private static func load(_ library: VocabLibrary) -> LibraryData {
        guard
            let url = Bundle.module.url(forResource: library.vocabResource, withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let file = try? JSONDecoder().decode(VocabFile.self, from: data)
        else {
            return LibraryData(words: [], byID: [:], byLevel: [:], collections: [])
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
        return LibraryData(words: file.words, byID: byID, byLevel: grouped, collections: collections)
    }

    func words(for level: JLPTLevel) -> [VocabWord] { current.byLevel[level] ?? [] }

    func word(_ id: String) -> VocabWord? { current.byID[id] }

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

    func collection(id: String) -> VocabCollection? {
        current.collections.first { $0.id == id }
    }

    /// 合集内单词，按合集 id 顺序返回并去重。
    func words(in collection: VocabCollection) -> [VocabWord] {
        var seen = Set<String>()
        return collection.ids.compactMap { id in
            guard seen.insert(id).inserted else { return nil }
            return current.byID[id]
        }
    }

    func words(inCollectionID id: String) -> [VocabWord] {
        guard let collection = collection(id: id) else { return [] }
        return words(in: collection)
    }
}
