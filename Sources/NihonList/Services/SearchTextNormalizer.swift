import Foundation

/// 搜索文本归一化：NFKC（全半角统一等）→ 繁体转简体 → 片假名转平假名 → 小写。
/// 用简体中文、平假名或半角输入，都能命中词库 / 语法 / 真题中对应内容；
/// 归一化只用于检索与高亮定位，不改变界面上的原文显示。
///
/// 繁简映射来自 OpenCC 的 `TSPhrases` / `TSCharacters` 词表（Apache-2.0，见 `OpenCC-LICENSE.txt`），
/// 只打包「繁 → 简」所需的最小数据。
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

    /// 检索用归一化：全半角统一 + 繁转简 + 片假名转平假名 + 小写。
    static func normalize(_ text: String) -> String {
        let widthNormalized = text.precomposedStringWithCompatibilityMapping
        let simplified = toSimplified(widthNormalized)
        let hiragana = katakanaToHiragana(simplified).precomposedStringWithCanonicalMapping
        return hiragana.lowercased()
    }

    /// 归一化文本及其到原文的字符范围映射，用于在原文上截取片段、做高亮。
    struct MappedText {
        /// 归一化后的文本（保留原文大小写，方便原文展示）。
        let text: String
        /// 归一化后每个 Character 对应原文中的 Character 偏移范围。
        let originalRanges: [Range<Int>]

        /// 把归一化文本里的命中范围映射回原文范围。
        func originalRange(for range: Range<String.Index>, in original: String) -> Range<String.Index>? {
            let lower = text.distance(from: text.startIndex, to: range.lowerBound)
            let upper = text.distance(from: text.startIndex, to: range.upperBound)
            guard lower >= 0, lower < upper, upper <= originalRanges.count else { return nil }
            let start = originalRanges[lower].lowerBound
            let end = originalRanges[upper - 1].upperBound
            let originalCount = original.count
            guard start <= end, end <= originalCount else { return nil }
            let lowerIndex = original.index(original.startIndex, offsetBy: start)
            let upperIndex = original.index(original.startIndex, offsetBy: end)
            return lowerIndex..<upperIndex
        }
    }

    /// 生成归一化文本并记录每个字符来自原文的哪个字符，供片段截取与高亮使用。
    static func mapped(_ text: String) -> MappedText {
        let simplified = toSimplified(text)
        var nfkcText = ""
        var nfkcRanges: [Range<Int>] = []
        nfkcText.reserveCapacity(simplified.utf8.count)
        for (index, character) in simplified.enumerated() {
            let normalized = String(character).precomposedStringWithCompatibilityMapping
            for outputChar in normalized {
                nfkcText.append(outputChar)
                nfkcRanges.append(index..<(index + 1))
            }
        }

        let simplifiedNFKC = toSimplified(nfkcText)
        let simplifiedChars = Array(simplifiedNFKC)
        var output = ""
        var outputRanges: [Range<Int>] = []
        output.reserveCapacity(simplifiedNFKC.utf8.count)
        for (index, character) in simplifiedChars.enumerated() {
            let converted = katakanaToHiragana(String(character)).precomposedStringWithCanonicalMapping
            let sourceRange = index < nfkcRanges.count ? nfkcRanges[index] : (index..<(index + 1))
            for outputChar in converted {
                output.append(outputChar)
                outputRanges.append(sourceRange)
            }
        }
        return MappedText(text: output, originalRanges: outputRanges)
    }

    /// 繁体转简体，保留原文大小写；结果与输入的 Character 数量一致。
    private static func toSimplified(_ text: String) -> String {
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

    /// 片假名（含半角已转全角的）转平假名；长音符、浊点、促音等保持原样。
    private static func katakanaToHiragana(_ text: String) -> String {
        var out = String()
        out.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            let value = scalar.value
            let shouldConvert = (0x30A1...0x30F6).contains(value) || (0x30FD...0x30FE).contains(value)
            if shouldConvert, let mapped = Unicode.Scalar(value - 0x60) {
                out.unicodeScalars.append(mapped)
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}