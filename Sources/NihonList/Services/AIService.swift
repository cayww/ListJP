import Foundation

/// 可选 AI 释义：支持 OpenAI 兼容 Chat Completions 接口。
enum AIService {
    private static let systemPrompt = """
    你是日语词典助手。请用简体中文简洁解释用户给出的日语单词。只返回 Markdown 正文（可用 ## 小标题、无序列表、加粗），不要用代码块围栏包裹，不要输出 Markdown 之外的任何开场白或结语。内容包含：读音、词性、核心含义、1-2 个常用搭配或例句、容易混淆的点。控制在 200 字以内，不确定的内容请明说，不要编造。
    """

    private static let grammarSystemPrompt = """
    你是日语语法助手。请用简体中文简洁解释用户给出的日语语法。只返回 Markdown 正文（可用 ## 小标题、无序列表、加粗），不要用代码块围栏包裹，不要输出 Markdown 之外的任何开场白或结语。内容包含：核心含义、接续方式、使用条件与注意点、1-2 个简短例句（附中文翻译）、容易混淆的相近语法。控制在 300 字以内，不确定的内容请明说，不要编造。
    """

    private static let examSystemPrompt = """
    你是 JLPT 真题解析助手。请用简体中文简洁解析用户给出的日语考试题目。只返回 Markdown 正文（可用 ## 小标题、无序列表、加粗），不要用代码块围栏包裹，不要输出 Markdown 之外的任何开场白或结语。内容包含：正确答案与中文意思、解题思路、涉及的重点词汇或语法、容易出错的地方；若题目附有材料或听力原文，请结合内容说明。控制在 300 字以内，不确定的内容请明说，不要编造。
    """

    private static let sentenceSystemPrompt = """
    你是日语句子结构分析助手。请用简体中文拆解用户给出的日语句子（尤其是长难句）。只返回 Markdown 正文（可用 ## 小标题、无序列表、加粗），不要用代码块围栏包裹，不要输出 Markdown 之外的任何开场白或结语。内容包含：整句中文翻译、主干结构（主语 / 谓语 / 宾语等）、修饰成分与从句关系、逗号或助词切分、关键语法与易混点。控制在 400 字以内，不确定的内容请明说，不要编造。
    """

    static func isConfigured(_ settings: AppSettings) -> Bool {
        let endpoint = settings.aiEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = settings.aiModel.trimmingCharacters(in: .whitespacesAndNewlines)
        return !endpoint.isEmpty && !model.isEmpty && KeychainStore.hasAIKey()
    }

    /// 设置项列表中的简短状态。
    static func summary(_ settings: AppSettings) -> String {
        isConfigured(settings) ? "已配置" : "未配置"
    }

    static func normalizedEndpoint(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") { value.removeLast() }
        if value.hasSuffix("/chat/completions") { return value }
        if let url = URL(string: value), let path = Optional(url.path), path.isEmpty || path == "/" {
            return value + "/v1/chat/completions"
        }
        return value + "/chat/completions"
    }

    static func explain(word: VocabWord, meaning: String, settings: AppSettings) async throws -> String {
        var userParts = ["单词：\(word.w)", "假名：\(word.k)"]
        if !meaning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            userParts.append("现有释义：\(meaning)")
        }
        if let p = word.p, !p.isEmpty { userParts.append("词性：\(p)") }
        let prompt = userParts.joined(separator: "\n")
        return try await chatCompletion(instructions: systemPrompt, prompt: prompt, settings: settings)
    }

    /// 针对语法条目的 AI 释义（长按语法打开详情后使用）。
    static func explain(grammar: GrammarPoint, settings: AppSettings) async throws -> String {
        var parts = ["语法：\(grammar.pattern)", "级别：\(grammar.level)"]
        if !grammar.category.isEmpty { parts.append("分类：\(grammar.category)") }
        if !grammar.displayMeaning.isEmpty { parts.append("现有释义：\(grammar.displayMeaning)") }
        for (index, sense) in grammar.senses.prefix(3).enumerated() {
            var items: [String] = []
            if !sense.meaning.isEmpty { items.append("含义：\(sense.meaning)") }
            if !sense.connection.isEmpty { items.append("接续：\(sense.connection)") }
            if !sense.explainCN.isEmpty { items.append("说明：\(sense.explainCN)") }
            if !sense.attentionCN.isEmpty { items.append("注意：\(sense.attentionCN)") }
            if let example = sense.examples.first, !example.jp.isEmpty {
                items.append("例句：\(example.jp)（\(example.zh)）")
            }
            if !items.isEmpty {
                parts.append("用法\(index + 1)：" + items.joined(separator: "；"))
            }
        }
        let prompt = parts.joined(separator: "\n")
        return try await chatCompletion(instructions: grammarSystemPrompt, prompt: prompt, settings: settings)
    }

    /// 针对 JLPT 真题单题的 AI 解析（练习模式或考试交卷后使用）。
    static func explain(
        exam: ExamIndexEntry,
        question: ExamQuestion,
        material: String? = nil,
        selected: Int? = nil,
        correct: Int,
        settings: AppSettings
    ) async throws -> String {
        var parts = [
            "试卷：\(exam.title)",
            "级别：JLPT \(exam.tag ?? "")",
            "板块：\(question.category.title)",
            "题号：\(question.number)",
        ]
        let text = examPlainText(question.block.title ?? "")
        if !text.isEmpty { parts.append("题干：\(text)") }
        let options = (question.block.options ?? []).map { examSingleLine($0) }
        for (idx, option) in options.enumerated() {
            parts.append("选项 \(idx + 1)：\(option)")
        }
        if let material, !material.isEmpty {
            parts.append("相关材料/原文：\(String(material.prefix(1200)))")
        }
        if let selected, selected >= 0, selected < options.count {
            parts.append("用户选择：选项 \(selected + 1)")
        }
        if correct >= 0, correct < options.count {
            parts.append("正确答案：选项 \(correct + 1)（\(options[correct])）")
        }
        let analysis = examPlainText(question.block.analysis ?? "")
        if !analysis.isEmpty {
            parts.append("现有解析：\(String(analysis.prefix(600)))")
        }
        let prompt = parts.joined(separator: "\n")
        return try await chatCompletion(instructions: examSystemPrompt, prompt: prompt, settings: settings)
    }

    /// 基于错题本条目保存的题干 / 选项 / 材料上下文生成解析，无需重新下载试卷。
    static func explain(entry: WrongBookEntry, settings: AppSettings) async throws -> String {
        var parts: [String] = []
        if let title = entry.examTitle, !title.isEmpty { parts.append("试卷：\(title)") }
        if let tag = entry.examTag, !tag.isEmpty { parts.append("级别：JLPT \(tag)") }
        if let category = entry.categoryTitle, !category.isEmpty { parts.append("板块：\(category)") }
        if let number = entry.questionNumber { parts.append("题号：\(number)") }
        if let stem = entry.stem, !stem.isEmpty { parts.append("题干：\(examPlainText(stem))") }
        let options = (entry.options ?? []).map { examSingleLine($0) }
        for (idx, option) in options.enumerated() {
            parts.append("选项 \(idx + 1)：\(option)")
        }
        if let material = entry.material, !material.isEmpty {
            parts.append("相关材料/原文：\(String(material.prefix(1200)))")
        }
        if let selected = entry.selectedIndex, selected >= 0, selected < options.count {
            parts.append("用户选择：选项 \(selected + 1)")
        }
        if let correct = entry.correctIndex, correct >= 0, correct < options.count {
            parts.append("正确答案：选项 \(correct + 1)（\(options[correct])）")
        }
        if let analysis = entry.analysis, !analysis.isEmpty {
            parts.append("现有解析：\(String(examPlainText(analysis).prefix(600)))")
        }
        return try await chatCompletion(instructions: examSystemPrompt, prompt: parts.joined(separator: "\n"), settings: settings)
    }

    /// 阅读精读：用 AI 概览文章主旨、段落大意与重点表达。
    static func analyzeReading(_ passage: ReadingPassage, settings: AppSettings) async throws -> String {
        let instructions = """
        你是日语阅读精读助手。请用简体中文帮助用户精读一篇 JLPT 阅读文章。只返回 Markdown 正文（可用 ## 小标题、无序列表、加粗），不要用代码块围栏包裹，不要输出 Markdown 之外的任何开场白或结语。内容包含：文章主旨、分段大意、重点词汇与语法、长难句提示。控制在 450 字以内，不确定的内容请明说，不要编造。
        """
        var parts = ["文章：\(passage.content.prefix(2500))"]
        if !passage.translation.isEmpty {
            parts.append("参考译文：\(passage.translation.prefix(1200))")
        }
        return try await chatCompletion(instructions: instructions, prompt: parts.joined(separator: "\n"), settings: settings)
    }

    /// 日语句子结构 / 长难句拆解（句子结构解析页使用）。
    static func analyzeSentence(_ sentence: String, reference: String? = nil, settings: AppSettings) async throws -> String {
        var parts = ["日语句子：\(sentence.trimmingCharacters(in: .whitespacesAndNewlines))"]
        if let reference, !reference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append("参考译文：\(reference.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        return try await chatCompletion(instructions: sentenceSystemPrompt, prompt: parts.joined(separator: "\n"), settings: settings)
    }

    /// 设置页「测试连接」：用最小请求验证地址、模型与 Key。
    static func testConnection(settings: AppSettings) async throws -> String {
        let instructions = "你是连接测试助手，只回复用户要求的内容。"
        let prompt = "请只回复：OK"
        return try await chatCompletion(instructions: instructions, prompt: prompt, settings: settings)
    }

    // MARK: - Account balance

    /// 该服务商是否提供公开的余额查询接口。
    static func supportsBalance(_ provider: AIProvider) -> Bool {
        switch provider {
        case .deepseek, .kimi, .siliconflow: return true
        default: return false
        }
    }

    /// 查询服务商账户余额（仅支持已提供查询接口的服务商）。
    static func fetchBalance(provider: AIProvider, apiKey: String) async throws -> AIBalance {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw AIError("请先填写并保存 API Key") }

        switch provider {
        case .deepseek:
            let data = try await getJSON(urlString: "https://api.deepseek.com/user/balance", apiKey: key)
            let decoded = try decodeBalance(DeepSeekBalance.self, from: data)
            guard let info = decoded.balance_infos?.first(where: { $0.currency.uppercased() == "CNY" })
                    ?? decoded.balance_infos?.first,
                  let total = info.totalBalanceValue else {
                throw AIError("未找到余额信息")
            }
            var details: [String] = []
            if let granted = info.grantedBalanceValue, granted > 0 {
                details.append("赠金 \(formatCurrency(granted, currency: info.currency))")
            }
            if let topped = info.toppedUpBalanceValue, topped > 0 {
                details.append("充值 \(formatCurrency(topped, currency: info.currency))")
            }
            if decoded.is_available == false { details.append("余额不足") }
            return AIBalance(amount: total, currency: info.currency, detail: details.isEmpty ? nil : details.joined(separator: " · "))

        case .kimi:
            let data = try await getJSON(urlString: "https://api.moonshot.cn/v1/users/me/balance", apiKey: key)
            let decoded = try decodeBalance(KimiBalance.self, from: data)
            if let message = decoded.error?.message, !message.isEmpty { throw AIError(message) }
            guard decoded.status != false, let info = decoded.data, let available = info.available_balance else {
                throw AIError("未找到余额信息")
            }
            var details: [String] = []
            if let cash = info.cash_balance {
                details.append("现金 \(formatCurrency(cash, currency: "CNY"))")
            }
            if let voucher = info.voucher_balance, voucher > 0 {
                details.append("代金券 \(formatCurrency(voucher, currency: "CNY"))")
            }
            return AIBalance(amount: available, currency: "CNY", detail: details.isEmpty ? nil : details.joined(separator: " · "))

        case .siliconflow:
            let data = try await getJSON(urlString: "https://api.siliconflow.cn/v1/user/info", apiKey: key)
            let decoded = try decodeBalance(SiliconFlowBalance.self, from: data)
            if let code = decoded.code, code != 20000 {
                throw AIError(decoded.message?.isEmpty == false ? decoded.message! : "查询失败（\(code)）")
            }
            guard let info = decoded.data else { throw AIError("未找到余额信息") }
            guard let total = info.totalBalanceValue ?? info.chargeBalanceValue ?? info.balanceValue else {
                throw AIError("未找到余额信息")
            }
            var details: [String] = []
            if let charge = info.chargeBalanceValue, charge != total {
                details.append("充值 \(formatCurrency(charge, currency: "CNY"))")
            }
            if let gift = info.balanceValue, gift > 0, gift != total {
                details.append("赠金 \(formatCurrency(gift, currency: "CNY"))")
            }
            return AIBalance(amount: total, currency: "CNY", detail: details.isEmpty ? nil : details.joined(separator: " · "))

        default:
            throw AIError("当前服务商暂不支持查询余额")
        }
    }

    private static func formatCurrency(_ amount: Double, currency: String) -> String {
        let symbol: String
        switch currency.uppercased() {
        case "CNY": symbol = "¥"
        case "USD": symbol = "$"
        default: symbol = currency.uppercased() + " "
        }
        return symbol + String(format: "%.2f", amount)
    }

    private static func getJSON(urlString: String, apiKey: String) async throws -> Data {
        guard let url = URL(string: urlString) else { throw AIError("接口地址无效") }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError {
            switch error.code {
            case .timedOut: throw AIError("请求超时")
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost:
                throw AIError("网络连接失败")
            default: throw AIError("网络请求失败：\(error.localizedDescription)")
            }
        }
        guard let http = response as? HTTPURLResponse else { throw AIError("接口无响应") }
        guard (200..<300).contains(http.statusCode) else {
            if let apiError = try? JSONDecoder().decode(APIErrorResponse.self, from: data),
               let message = apiError.error?.message, !message.isEmpty {
                throw AIError(message)
            }
            if let flat = try? JSONDecoder().decode(FlatErrorResponse.self, from: data), !flat.message.isEmpty {
                throw AIError(flat.message)
            }
            switch http.statusCode {
            case 401, 403: throw AIError("API Key 无效或无权限")
            default: throw AIError("请求失败（HTTP \(http.statusCode)）")
            }
        }
        return data
    }

    private static func decodeBalance<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw AIError("余额数据解析失败")
        }
    }

    private static func chatCompletion(instructions: String, prompt: String, settings: AppSettings) async throws -> String {
        guard let key = KeychainStore.readAIKey()?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            throw AIError("请先填写 API Key")
        }
        let endpoint = normalizedEndpoint(settings.aiEndpoint)
        guard let url = URL(string: endpoint), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            throw AIError("接口地址无效")
        }
        let model = settings.aiModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { throw AIError("请填写模型名称") }

        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": instructions],
                ["role": "user", "content": prompt],
            ],
            "stream": false,
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError {
            switch error.code {
            case .timedOut: throw AIError("请求超时")
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost:
                throw AIError("网络连接失败")
            default: throw AIError("网络请求失败：\(error.localizedDescription)")
            }
        }

        guard let http = response as? HTTPURLResponse else {
            throw AIError("接口无响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            if let apiError = try? JSONDecoder().decode(APIErrorResponse.self, from: data),
               let message = apiError.error?.message, !message.isEmpty {
                throw AIError(message)
            }
            if let apiError = try? JSONDecoder().decode(FlatErrorResponse.self, from: data), !apiError.message.isEmpty {
                throw AIError(apiError.message)
            }
            throw AIError("请求失败（HTTP \(http.statusCode)）")
        }
        let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        let content = decoded.choices.first?.message.content.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !content.isEmpty else { throw AIError("AI 没有返回内容") }
        return content
    }
}

struct AIError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// 服务商账户余额展示信息。
struct AIBalance {
    let amount: Double
    let currency: String
    var detail: String? = nil

    var formattedAmount: String {
        let symbol: String
        switch currency.uppercased() {
        case "CNY": symbol = "¥"
        case "USD": symbol = "$"
        default: symbol = currency.uppercased() + " "
        }
        return symbol + String(format: "%.2f", amount)
    }
}

private struct DeepSeekBalance: Decodable {
    struct Info: Decodable {
        let currency: String
        let total_balance: String?
        let granted_balance: String?
        let topped_up_balance: String?

        var totalBalanceValue: Double? { total_balance.flatMap(Double.init) }
        var grantedBalanceValue: Double? { granted_balance.flatMap(Double.init) }
        var toppedUpBalanceValue: Double? { topped_up_balance.flatMap(Double.init) }
    }

    let is_available: Bool?
    let balance_infos: [Info]?
}

private struct KimiBalance: Decodable {
    struct Info: Decodable {
        let available_balance: Double?
        let voucher_balance: Double?
        let cash_balance: Double?
    }

    struct ErrorInfo: Decodable {
        let message: String?
    }

    let code: Int?
    let status: Bool?
    let data: Info?
    let error: ErrorInfo?
}

private struct SiliconFlowBalance: Decodable {
    struct Info: Decodable {
        let balance: String?
        let chargeBalance: String?
        let totalBalance: String?

        var balanceValue: Double? { balance.flatMap(Double.init) }
        var chargeBalanceValue: Double? { chargeBalance.flatMap(Double.init) }
        var totalBalanceValue: Double? { totalBalance.flatMap(Double.init) }
    }

    let code: Int?
    let message: String?
    let status: Bool?
    let data: Info?
}

private struct ChatResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String
        }
        let message: Message
    }
    let choices: [Choice]
}

private struct APIErrorResponse: Decodable {
    struct Detail: Decodable {
        let message: String?
    }
    let error: Detail?
}

private struct FlatErrorResponse: Decodable {
    let message: String
}
