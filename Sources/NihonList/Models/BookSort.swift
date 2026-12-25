import Foundation

/// 生词本与语法本共用的排序方式。
enum BookSort: String, CaseIterable, Identifiable {
    case newest
    case oldest
    case kanaAsc
    case kanaDesc

    var id: String { rawValue }

    var title: String {
        switch self {
        case .newest: return "从新到旧"
        case .oldest: return "从旧到新"
        case .kanaAsc: return "假名 A → Z"
        case .kanaDesc: return "假名 Z → A"
        }
    }
}
