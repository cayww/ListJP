import Foundation

/// Loads the bundled JLPT vocabulary once and caches lookups by id / level.
final class VocabStore {
    static let shared = VocabStore()

    let words: [VocabWord]
    let byID: [String: VocabWord]
    let byLevel: [JLPTLevel: [VocabWord]]
    let collections: [VocabCollection]

    private init() {
        guard
            let url = Bundle.module.url(forResource: "vocab", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let file = try? JSONDecoder().decode(VocabFile.self, from: data)
        else {
            self.words = []
            self.byID = [:]
            self.byLevel = [:]
            self.collections = []
            return
        }
        self.words = file.words
        self.byID = Dictionary(uniqueKeysWithValues: file.words.map { ($0.id, $0) })
        var grouped: [JLPTLevel: [VocabWord]] = [:]
        for level in JLPTLevel.allCases {
            grouped[level] = file.words.filter { $0.l == level.rawValue }
        }
        self.byLevel = grouped
        if let cURL = Bundle.module.url(forResource: "vocab_collections", withExtension: "json"),
           let cData = try? Data(contentsOf: cURL),
           let cFile = try? JSONDecoder().decode(VocabCollectionFile.self, from: cData) {
            self.collections = cFile.collections
        } else {
            self.collections = []
        }
    }

    func words(for level: JLPTLevel) -> [VocabWord] { byLevel[level] ?? [] }

    func word(_ id: String) -> VocabWord? { byID[id] }

    func collection(id: String) -> VocabCollection? {
        collections.first { $0.id == id }
    }

    /// 合集内单词，按合集 id 顺序返回并去重。
    func words(in collection: VocabCollection) -> [VocabWord] {
        var seen = Set<String>()
        return collection.ids.compactMap { id in
            guard seen.insert(id).inserted else { return nil }
            return byID[id]
        }
    }

    func words(inCollectionID id: String) -> [VocabWord] {
        guard let collection = collection(id: id) else { return [] }
        return words(in: collection)
    }
}
