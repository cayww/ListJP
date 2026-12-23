import Foundation
#if canImport(CoreFoundation)
import CoreFoundation
#endif

struct DeckParseResult {
    var name: String
    var rows: [(w: String, k: String, m: String)]
    var skipped: Int
}

/// 解析 CSV / TSV 词表：支持 `单词,假名,释义`、`单词,释义`，兼容 Anki 导出的纯文本；
/// 自动处理 UTF-8 BOM、Tab/逗号分隔、引号包裹的字段与常见表头。
enum DeckCSVParser {
    static func parseFile(at url: URL, defaultName: String) throws -> DeckParseResult {
        let data = try Data(contentsOf: url)
        var text: String?
        if let utf8 = String(data: data, encoding: .utf8) {
            text = utf8
        } else if let utf16 = String(data: data, encoding: .utf16) {
            text = utf16
        } else {
            #if canImport(CoreFoundation)
            let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
            text = String(data: data, encoding: encoding)
            #endif
        }
        guard let content = text, !content.isEmpty else {
            throw NSError(domain: "NihonList", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法读取词表文件"])
        }
        var parsed = parse(text: content, defaultName: defaultName)
        let base = url.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        if !base.isEmpty { parsed.name = base }
        return parsed
    }

    static func parse(text raw: String, defaultName: String = "自定义词单") -> DeckParseResult {
        var text = raw
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let lines = text.split(whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }).map(String.init)
        guard !lines.isEmpty else { return DeckParseResult(name: defaultName, rows: [], skipped: 0) }

        let nonEmpty = lines.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let sample = nonEmpty.prefix(5).joined(separator: "\n")
        let delimiter: Character = sample.filter { $0 == "\t" }.count > sample.filter { $0 == "," }.count ? "\t" : ","

        var rows: [(w: String, k: String, m: String)] = []
        var skipped = 0
        for (index, line) in lines.enumerated() {
            let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedLine.isEmpty { continue }
            if trimmedLine.hasPrefix("#") { continue }
            let fields = parseLine(trimmedLine, delimiter: delimiter).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if fields.count < 2 { skipped += 1; continue }
            if index == 0 && isHeader(fields) { continue }
            let w = fields[0]
            var k = w
            var m = ""
            if fields.count >= 3 {
                k = fields[1].isEmpty ? w : fields[1]
                m = fields[2...].joined(separator: " ")
            } else {
                m = fields[1]
            }
            guard !w.isEmpty, !m.isEmpty else { skipped += 1; continue }
            rows.append((w, k, m))
            if rows.count >= 5000 { break }
        }
        return DeckParseResult(name: defaultName, rows: rows, skipped: skipped)
    }

    private static func isHeader(_ fields: [String]) -> Bool {
        let joined = fields.joined(separator: " ").lowercased()
        let markers = ["单词", "単語", "word", "释义", "假名", "meaning", "翻译", "读音"]
        if fields.count >= 3 {
            return markers.contains(where: { joined.contains($0) }) && fields[0].count <= 12
        }
        return joined == "word,meaning" || joined == "单词,释义"
    }

    private static func parseLine(_ line: String, delimiter: Character) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "\"" {
                if inQuotes, i + 1 < chars.count, chars[i + 1] == "\"" {
                    current.append("\"")
                    i += 1
                } else {
                    inQuotes.toggle()
                }
            } else if ch == delimiter && !inQuotes {
                result.append(current)
                current = ""
            } else {
                current.append(ch)
            }
            i += 1
        }
        result.append(current)
        return result
    }
}
