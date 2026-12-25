import Foundation

/// 搜索文本归一化：统一转小写，并把繁体中文转成简体。
/// 这样用简体中文搜索，也能命中词库 / 语法 / 真题中原本是繁体、或简繁混用的中文内容。
///
/// 繁简映射来自 OpenCC 的 `TSPhrases` / `TSCharacters` 词表（Apache-2.0，见 `OpenCC-LICENSE.txt`），
/// 只打包「繁 → 简」所需的最小数据。转换结果与原文的 Unicode 标量一一对应，
/// 因此搜索结果片段可以在归一化文本上定位命中位置，再映射回原文做高亮。
enum SearchTextNormalizer {
    private struct Table: Decodable {
        let characters: [String: String]
        let phrases: [String: String]
    }

    private struct Phrase {
        let key: [Unicode.Scalar]
        let value: String
    }

    private struct Loaded {
        let characters: [Unicode.Scalar: Unicode.Scalar]
        let phrasesByFirst: [Unicode.Scalar: [Phrase]]
    }

    private static let loaded: Loaded = loadTable()

    private static func loadTable() -> Loaded {
        guard let url = Bundle.module.url(forResource: "opencc_t2s", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let table = try? JSONDecoder().decode(Table.self, from: data) else {
            return Loaded(characters: [:], phrasesByFirst: [:])
        }

        var characters: [Unicode.Scalar: Unicode.Scalar] = [:]
        characters.reserveCapacity(table.characters.count)
        for (key, value) in table.characters {
            guard let k = key.unicodeScalars.first, key.unicodeScalars.count == 1,
                  let v = value.unicodeScalars.first, value.unicodeScalars.count == 1 else { continue }
            characters[k] = v
        }

        var phrasesByFirst: [Unicode.Scalar: [Phrase]] = [:]
        for (key, value) in table.phrases {
            let scalars = Array(key.unicodeScalars)
            guard let first = scalars.first, scalars.count > 1, scalars.count == value.unicodeScalars.count else { continue }
            phrasesByFirst[first, default: []].append(Phrase(key: scalars, value: value))
        }
        for first in phrasesByFirst.keys {
            phrasesByFirst[first]?.sort { $0.key.count > $1.key.count }
        }
        return Loaded(characters: characters, phrasesByFirst: phrasesByFirst)
    }

    /// 繁体转简体，保留原文大小写；结果与输入的 Unicode 标量数量一致。
    static func convert(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        guard !scalars.isEmpty else { return text }
        let table = loaded
        var out = String()
        out.reserveCapacity(text.utf8.count)
        var i = 0
        while i < scalars.count {
            let scalar = scalars[i]
            var matchedPhrase: Phrase?
            if let candidates = table.phrasesByFirst[scalar] {
                for phrase in candidates {
                    let length = phrase.key.count
                    guard i + length <= scalars.count else { continue }
                    var equal = true
                    for offset in 0..<length where scalars[i + offset] != phrase.key[offset] {
                        equal = false
                        break
                    }
                    if equal {
                        matchedPhrase = phrase
                        break
                    }
                }
            }
            if let phrase = matchedPhrase {
                out += phrase.value
                i += phrase.key.count
            } else {
                if let mapped = table.characters[scalar] {
                    out.unicodeScalars.append(mapped)
                } else {
                    out.unicodeScalars.append(scalar)
                }
                i += 1
            }
        }
        return out
    }

    /// 检索用归一化：繁体转简体 + 小写。
    static func normalize(_ text: String) -> String {
        convert(text).lowercased()
    }
}