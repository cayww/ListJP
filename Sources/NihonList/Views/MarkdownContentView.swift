import SwiftUI

/// AI 释义的 Markdown 展示：支持标题、段落、无序 / 有序列表、引用、代码块与分隔线。
/// 解析失败（不支持的语法、未闭合代码块等）时自动回退显示模型原文。
struct MarkdownContentView: View {
    let source: String
    var baseSize: CGFloat = 15

    var body: some View {
        if let blocks = try? MarkdownBlockParser.parse(source) {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    blockView(block)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(source)
                .font(.system(size: baseSize))
                .foregroundColor(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(text)
                .font(.system(size: headingSize(level), weight: .semibold))
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, level <= 2 ? 2 : 0)

        case .paragraph(let text):
            Text(text)
                .font(.system(size: baseSize))
                .foregroundColor(.primary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)

        case .bullet(let depth, let text):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(depth == 0 ? "•" : "◦")
                    .font(.system(size: baseSize, weight: .semibold))
                    .foregroundColor(.brandAccent)
                Text(text)
                    .font(.system(size: baseSize))
                    .foregroundColor(.primary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(depth) * 14)

        case .ordered(let number, let depth, let text):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(number).")
                    .font(.system(size: baseSize, weight: .medium))
                    .foregroundColor(.brandAccent)
                    .monospacedDigit()
                Text(text)
                    .font(.system(size: baseSize))
                    .foregroundColor(.primary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(depth) * 14)

        case .quote(let text):
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Color.brandAccent.opacity(0.55))
                    .frame(width: 3)
                Text(text)
                    .font(.system(size: baseSize))
                    .foregroundColor(.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .fixedSize(horizontal: false, vertical: true)

        case .code(let content):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(content)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundColor(.primary)
                    .padding(10)
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(.tertiarySystemFill))
            )

        case .rule:
            Divider()
        }
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return baseSize + 6
        case 2: return baseSize + 4
        case 3: return baseSize + 2
        default: return baseSize + 1
        }
    }
}

enum MarkdownParseError: Error {
    case invalidSyntax
    case unclosedCodeFence
    case empty
}

enum MarkdownBlock {
    case heading(level: Int, text: AttributedString)
    case paragraph(AttributedString)
    case bullet(depth: Int, text: AttributedString)
    case ordered(number: String, depth: Int, text: AttributedString)
    case quote(AttributedString)
    case code(String)
    case rule
}

enum MarkdownBlockParser {
    static func parse(_ raw: String) throws -> [MarkdownBlock] {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let trimmedAll = normalized.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAll.isEmpty else { throw MarkdownParseError.empty }

        let source = unwrapOuterFence(trimmedAll)
        let lines = source.components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var paragraphLines: [String] = []
        var index = 0

        func flushParagraph() throws {
            guard !paragraphLines.isEmpty else { return }
            let joined = paragraphLines.joined(separator: "\n")
            blocks.append(.paragraph(try inline(joined)))
            paragraphLines.removeAll()
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                try flushParagraph()
                index += 1
                continue
            }

            // 代码块
            if trimmed.hasPrefix("```") {
                try flushParagraph()
                index += 1
                var codeLines: [String] = []
                var closed = false
                while index < lines.count {
                    let candidate = lines[index]
                    if candidate.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                        closed = true
                        index += 1
                        break
                    }
                    codeLines.append(candidate)
                    index += 1
                }
                guard closed else { throw MarkdownParseError.unclosedCodeFence }
                blocks.append(.code(codeLines.joined(separator: "\n")))
                continue
            }

            // 分隔线
            if isRule(trimmed) {
                try flushParagraph()
                blocks.append(.rule)
                index += 1
                continue
            }

            // 标题
            if let heading = headingMatch(trimmed) {
                try flushParagraph()
                blocks.append(.heading(level: heading.level, text: try inline(heading.text)))
                index += 1
                continue
            }

            // 引用（合并连续引用行）
            if trimmed.hasPrefix(">") {
                try flushParagraph()
                var quoteLines: [String] = []
                while index < lines.count {
                    let next = lines[index].trimmingCharacters(in: .whitespaces)
                    guard next.hasPrefix(">") else { break }
                    let content = String(next.dropFirst()).trimmingCharacters(in: .whitespaces)
                    quoteLines.append(content)
                    index += 1
                }
                blocks.append(.quote(try inline(quoteLines.joined(separator: "\n"))))
                continue
            }

            // 无序列表
            if let bullet = bulletMatch(line) {
                try flushParagraph()
                blocks.append(.bullet(depth: bullet.depth, text: try inline(bullet.text)))
                index += 1
                continue
            }

            // 有序列表
            if let ordered = orderedMatch(line) {
                try flushParagraph()
                blocks.append(.ordered(
                    number: ordered.number,
                    depth: ordered.depth,
                    text: try inline(ordered.text)
                ))
                index += 1
                continue
            }

            paragraphLines.append(line)
            index += 1
        }

        try flushParagraph()
        guard !blocks.isEmpty else { throw MarkdownParseError.empty }
        return blocks
    }

    /// 如果模型把整段内容包在单个 ``` 围栏内，剥掉外层围栏再解析。
    private static func unwrapOuterFence(_ text: String) -> String {
        guard text.hasPrefix("```"), text.hasSuffix("```"), text.count > 6 else { return text }
        let lines = text.components(separatedBy: "\n")
        guard lines.count >= 2,
              lines.first?.trimmingCharacters(in: .whitespaces).hasPrefix("```") == true,
              lines.last?.trimmingCharacters(in: .whitespaces) == "```" else { return text }
        let inner = lines.dropFirst().dropLast().joined(separator: "\n")
        guard !inner.contains("```") else { return text }
        return inner.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func headingMatch(_ trimmed: String) -> (level: Int, text: String)? {
        let hashes = trimmed.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(hashes) else { return nil }
        var rest = String(trimmed.dropFirst(hashes)).trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return nil }
        while rest.hasSuffix("#") && rest.count > 1 {
            rest.removeLast()
        }
        let text = rest.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return (hashes, text)
    }

    private static func isRule(_ trimmed: String) -> Bool {
        let compact = trimmed.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3 else { return false }
        let chars = Set(compact)
        return chars.count == 1 && (chars.first == "-" || chars.first == "*" || chars.first == "_")
    }

    private static func leadingDepth(_ line: String) -> Int {
        var spaces = 0
        for ch in line {
            if ch == " " { spaces += 1 }
            else if ch == "\t" { spaces += 2 }
            else { break }
        }
        return min(spaces / 2, 3)
    }

    private static func bulletMatch(_ line: String) -> (depth: Int, text: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let first = trimmed.first, "-*+".contains(first) else { return nil }
        let after = trimmed.dropFirst()
        guard after.first == " " || after.first == "\t" else { return nil }
        let text = after.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return (leadingDepth(line), text)
    }

    private static func orderedMatch(_ line: String) -> (number: String, depth: Int, text: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let digits = trimmed.prefix(while: { $0.isNumber })
        guard !digits.isEmpty, digits.count <= 3 else { return nil }
        let afterDigits = trimmed.dropFirst(digits.count)
        guard let marker = afterDigits.first, marker == "." || marker == ")" else { return nil }
        let afterMarker = afterDigits.dropFirst()
        guard afterMarker.first == " " else { return nil }
        let text = afterMarker.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return (String(digits), leadingDepth(line), text)
    }

    private static func inline(_ text: String) throws -> AttributedString {
        do {
            var attr = try AttributedString(
                markdown: text,
                options: .init(
                    allowsExtendedAttributes: false,
                    interpretedSyntax: .inlineOnlyPreservingWhitespace,
                    failurePolicy: .throwError
                )
            )
            for run in attr.runs {
                if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                    attr[run.range].font = .system(size: 14, design: .monospaced)
                }
            }
            return attr
        } catch {
            throw MarkdownParseError.invalidSyntax
        }
    }
}
