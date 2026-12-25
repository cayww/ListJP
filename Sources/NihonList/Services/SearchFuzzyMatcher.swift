import Foundation

/// 搜索拼写容错：用编辑距离做「相近结果」兜底。
/// 只应在精确命中很少或没有命中时调用，并且由调用方把范围限制在单词 / 假名 / 句型等短字段，
/// 避免在长释义、例句上产生大量噪声。
enum SearchFuzzyMatcher {
    /// 精确结果少于该数量时才补充相近结果。
    static let fallbackThreshold = 3
    /// 单次最多补充的相近结果数量。
    static let maxResults = 20

    /// 按查询长度限制编辑距离；日语假名单词通常较短，3 个字符起允许 1 次编辑。
    static func maxDistance(for token: String) -> Int {
        let length = token.count
        if length <= 2 { return 0 }
        if length <= 5 { return 1 }
        return 2
    }

    /// 是否值得尝试模糊兜底。
    static func shouldFallback(exactCount: Int, tokens: [String]) -> Bool {
        exactCount < fallbackThreshold && tokens.contains { maxDistance(for: $0) > 0 }
    }

    /// 单词 / 假名场景：每个关键词分别与字段做整词近似匹配，返回最差一个关键词的编辑距离。
    /// 整词比较会按长度差预过滤，既快，也能避免长单词里随便截一段就误命中。
    static func distance(tokens: [String], in firstField: String, _ secondField: String) -> Int? {
        guard !firstField.isEmpty || !secondField.isEmpty else { return nil }
        var worst = 0
        for token in tokens where !token.isEmpty {
            let limit = maxDistance(for: token)
            guard limit > 0 else { return nil }
            var best = Int.max
            if let d = fieldDistance(token, in: firstField, maxDistance: limit) {
                best = min(best, d)
            }
            if best > 0, let d = fieldDistance(token, in: secondField, maxDistance: limit) {
                best = min(best, d)
            }
            guard best <= limit else { return nil }
            worst = max(worst, best)
        }
        return worst
    }

    private static func fieldDistance(_ token: String, in field: String, maxDistance: Int) -> Int? {
        guard !field.isEmpty else { return nil }
        if field.contains(token) { return 0 }
        guard abs(field.count - token.count) <= maxDistance else { return nil }
        return fullDistance(token, field, maxDistance: maxDistance)
    }

    /// 两个完整字符串之间的编辑距离，超过上限提前结束。
    private static func fullDistance(_ query: String, _ candidate: String, maxDistance: Int) -> Int? {
        let queryChars = Array(query)
        let candidateChars = Array(candidate)
        guard !queryChars.isEmpty, !candidateChars.isEmpty else { return nil }
        var previous = Array(0...candidateChars.count)
        var current = previous
        for i in 1...queryChars.count {
            current[0] = i
            var rowMin = i
            let queryChar = queryChars[i - 1]
            for j in 1...candidateChars.count {
                let cost = queryChar == candidateChars[j - 1] ? 0 : 1
                let value = min(
                    previous[j] + 1,
                    current[j - 1] + 1,
                    previous[j - 1] + cost
                )
                current[j] = value
                if value < rowMin { rowMin = value }
            }
            if rowMin > maxDistance { return nil }
            swap(&previous, &current)
        }
        let best = previous[candidateChars.count]
        return best <= maxDistance ? best : nil
    }

    /// 任意子串场景（如语法句型）：返回最差一个关键词的编辑距离；否则返回 nil。
    /// 已经精确包含的关键词记 0，不参与容错；这样多关键词里短词仍可精确匹配。
    static func distance(tokens: [String], in candidate: String) -> Int? {
        guard !candidate.isEmpty else { return nil }
        var worst = 0
        for token in tokens where !token.isEmpty {
            if candidate.contains(token) { continue }
            let limit = maxDistance(for: token)
            guard limit > 0,
                  let distance = substringDistance(token, candidateText: candidate, maxDistance: limit) else {
                return nil
            }
            worst = max(worst, distance)
        }
        return worst
    }

    /// 查询词与候选文本任意子串之间的最小编辑距离（半全局 Levenshtein），超过上限返回 nil。
    /// 例如查询「たべろ」能在「食べる たべる」中匹配到「たべる」，距离为 1。
    private static func substringDistance(_ query: String, candidateText: String, maxDistance: Int) -> Int? {
        let queryChars = Array(query)
        let candidateChars = Array(candidateText)
        guard !queryChars.isEmpty, !candidateChars.isEmpty else { return nil }

        var previous = Array(repeating: 0, count: candidateChars.count + 1)
        var current = previous
        for i in 1...queryChars.count {
            current[0] = i
            var rowMin = i
            let queryChar = queryChars[i - 1]
            for j in 1...candidateChars.count {
                let cost = queryChar == candidateChars[j - 1] ? 0 : 1
                let value = min(
                    previous[j] + 1,
                    current[j - 1] + 1,
                    previous[j - 1] + cost
                )
                current[j] = value
                if value < rowMin { rowMin = value }
            }
            // 半全局匹配的行最小值随查询前缀单调不降，超过上限即可提前结束。
            if rowMin > maxDistance { return nil }
            swap(&previous, &current)
        }
        let best = previous.min() ?? Int.max
        return best <= maxDistance ? best : nil
    }
}