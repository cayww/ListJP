import Foundation

/// 拼句题库条目（由 `grammar_spelling_bank.json` 加载；`id` 对应 grammar.json / grammar_ext.json 的语法条目）。
struct GrammarSpellingItem: Codable, Identifiable, Hashable {
    let id: String
    let level: String
    let category: String
    /// 正确答案的书写形式（可能是汉字，如「場合」）
    let answer: String
    /// 正确答案的假名读音，拼句卡片按它来拼
    let answerKana: String
    /// 简短中文线索
    let question: String
    let hint: String
    /// 可选：挖空例句（挖空处为 ＿＿＿）
    let context: String?
    /// 可选：例句中文翻译
    let contextZh: String?
    /// 可选：多形式语法的挖空形式提示（如「＿＿＿ / それ / あれ / どれ」），用于区分同一条目拆出的各个形式
    let patternPrompt: String?
}

/// 拼句题库：使用润色后的中文线索与答案，不再实时从语法数据拼装题干。
final class GrammarSpellingBank {
    static let shared = GrammarSpellingBank()

    let items: [GrammarSpellingItem]
    /// 一条语法可能对应多道题（多形式语法按形式拆分），因此按 id 存数组。
    private let byID: [String: [GrammarSpellingItem]]

    private struct BankFile: Codable {
        let version: Int
        let source: String
        let count: Int
        let items: [GrammarSpellingItem]
    }

    private init() {
        let decoded: BankFile?
        if let url = Bundle.module.url(forResource: "grammar_spelling_bank", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let file = try? JSONDecoder().decode(BankFile.self, from: data) {
            decoded = file
        } else {
            decoded = nil
        }
        let list = decoded?.items ?? []
        items = list
        var index: [String: [GrammarSpellingItem]] = [:]
        for item in list { index[item.id, default: []].append(item) }
        byID = index
    }

    func item(id: String) -> GrammarSpellingItem? {
        byID[id]?.first
    }

    /// 按给定语法条目顺序取出题库中对应的题目（多形式语法会展开为多题；题库未收录的条目会被跳过）。
    func items(for points: [GrammarPoint]) -> [GrammarSpellingItem] {
        points.flatMap { byID[$0.id] ?? [] }
    }
}
