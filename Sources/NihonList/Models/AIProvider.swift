import Foundation

/// AI 释义服务商预设：选定后自动带出接口地址与常用模型，避免手填兼容地址。
enum AIProvider: String, CaseIterable, Identifiable {
    case deepseek
    case qwen
    case kimi
    case zhipu
    case siliconflow
    case openai
    case custom

    var id: String { rawValue }

    static let selectable: [AIProvider] = [.deepseek, .qwen, .kimi, .zhipu, .siliconflow, .openai, .custom]

    var title: String {
        switch self {
        case .deepseek: return "DeepSeek"
        case .qwen: return "通义千问"
        case .kimi: return "Kimi"
        case .zhipu: return "智谱 GLM"
        case .siliconflow: return "硅基流动"
        case .openai: return "OpenAI"
        case .custom: return "自定义接口"
        }
    }

    /// 用于从已保存的接口地址反推服务商（自定义代理不匹配预设域名）。
    var host: String? {
        switch self {
        case .deepseek: return "api.deepseek.com"
        case .qwen: return "dashscope.aliyuncs.com"
        case .kimi: return "api.moonshot.cn"
        case .zhipu: return "open.bigmodel.cn"
        case .siliconflow: return "api.siliconflow.cn"
        case .openai: return "api.openai.com"
        case .custom: return nil
        }
    }

    var defaultEndpoint: String? {
        guard let host else { return nil }
        switch self {
        case .deepseek: return "https://\(host)/chat/completions"
        case .qwen: return "https://\(host)/compatible-mode/v1/chat/completions"
        case .kimi: return "https://\(host)/v1/chat/completions"
        case .zhipu: return "https://\(host)/api/paas/v4/chat/completions"
        case .siliconflow: return "https://\(host)/v1/chat/completions"
        case .openai: return "https://\(host)/v1/chat/completions"
        case .custom: return nil
        }
    }

    var models: [String] {
        switch self {
        case .deepseek: return ["deepseek-chat", "deepseek-reasoner"]
        case .qwen: return ["qwen-plus", "qwen-max", "qwen-flash", "qwen3.8-max"]
        case .kimi: return ["kimi-k3.1-pro", "kimi-k3", "kimi-k3.1-pro-highspeed"]
        case .zhipu: return ["glm-5.3", "glm-4.6", "glm-4.7"]
        case .siliconflow: return ["deepseek-ai/DeepSeek-V4.1-Flash", "deepseek-ai/DeepSeek-V4-Pro", "zai-org/GLM-5.3"]
        case .openai: return ["gpt-5.4-mini", "gpt-5.4", "gpt-4.1-mini"]
        case .custom: return []
        }
    }

    var defaultModel: String? { models.first }

    var keyPageURL: URL? {
        switch self {
        case .deepseek: return URL(string: "https://platform.deepseek.com/api_keys")
        case .qwen: return URL(string: "https://bailian.console.aliyun.com/")
        case .kimi: return URL(string: "https://platform.moonshot.cn/console/api-keys")
        case .zhipu: return URL(string: "https://open.bigmodel.cn/usercenter/apikeys")
        case .siliconflow: return URL(string: "https://cloud.siliconflow.cn/account/ak")
        case .openai: return URL(string: "https://platform.openai.com/api-keys")
        case .custom: return nil
        }
    }

    /// 按接口域名匹配预设服务商。
    static func matching(endpoint: String) -> AIProvider? {
        guard let host = URL(string: endpoint.trimmingCharacters(in: .whitespacesAndNewlines))?.host?.lowercased() else {
            return nil
        }
        return selectable.first { provider in
            guard let presetHost = provider.host else { return false }
            return host == presetHost || host.hasSuffix("." + presetHost)
        }
    }
}
