import Foundation

/// 资源 CDN 根地址（Cloudflare R2 公开访问域名）。
/// 所有音频、试卷、逐题片段均由该域名提供，文件名统一为 ASCII。
enum ResourceHost {
    static let base = "https://pub-1500481c387a49d59a8950657081f383.r2.dev"

    /// 发音音源目录（nhk / words / word-examples / grammar 等）
    static func audio(_ path: String) -> String {
        base + "/" + path
    }

    /// 试卷缓存：<tag>/<examID>.json.gz
    static let exams = base + "/exams/"
}
