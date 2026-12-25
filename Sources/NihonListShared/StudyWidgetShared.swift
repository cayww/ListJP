import Foundation

/// 桌面小组件展示的单个今日计划模块。
public struct WidgetModuleSnapshot: Codable, Equatable, Sendable {
    public var title: String
    public var detail: String
    public var doneTasks: Int
    public var totalTasks: Int
    public var isDone: Bool

    public init(title: String, detail: String, doneTasks: Int, totalTasks: Int, isDone: Bool) {
        self.title = title
        self.detail = detail
        self.doneTasks = doneTasks
        self.totalTasks = totalTasks
        self.isDone = isDone
    }
}

/// 主 App 与桌面小组件共享的轻量快照。
public struct StudyWidgetSnapshot: Codable, Equatable, Sendable {
    public var updatedAt: Date
    /// 生成快照当天的 yyyy-MM-dd；用于小组件判断是否跨天。
    public var dayKey: String
    public var hasPlan: Bool
    public var checkedInToday: Bool
    public var deferredNotice: String?
    public var word: WidgetModuleSnapshot?
    public var grammar: WidgetModuleSnapshot?
    /// 最近 60 天里已完成整体打卡的日期键，倒序无需保证，查询用 Set。
    public var checkedDayKeys: [String]

    public init(
        updatedAt: Date = Date(),
        dayKey: String,
        hasPlan: Bool,
        checkedInToday: Bool,
        deferredNotice: String? = nil,
        word: WidgetModuleSnapshot? = nil,
        grammar: WidgetModuleSnapshot? = nil,
        checkedDayKeys: [String] = []
    ) {
        self.updatedAt = updatedAt
        self.dayKey = dayKey
        self.hasPlan = hasPlan
        self.checkedInToday = checkedInToday
        self.deferredNotice = deferredNotice
        self.word = word
        self.grammar = grammar
        self.checkedDayKeys = checkedDayKeys
    }

    public static let placeholder = StudyWidgetSnapshot(
        dayKey: StudyDayKey.string(from: Date()),
        hasPlan: true,
        checkedInToday: true,
        word: WidgetModuleSnapshot(title: "单词", detail: "新学 20 词 · 复习 8 词", doneTasks: 2, totalTasks: 2, isDone: true),
        grammar: WidgetModuleSnapshot(title: "语法", detail: "新学 6 条", doneTasks: 2, totalTasks: 2, isDone: true),
        checkedDayKeys: []
    )
}

/// 与 AppStore.dayKey 一致的本地日期键工具。
public enum StudyDayKey {
    public static func string(from date: Date = Date(), calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 1970
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }
}

public enum SharedStudyStore {
    public static let snapshotKey = "nihonlist.widget.snapshot.v1"
    public static let widgetKind = "NihonListStampWidget"

    private static var groupCandidates: [String] {
        var candidates: [String] = []
        if let bundleID = Bundle.main.bundleIdentifier,
           let range = bundleID.range(of: ".com.cay.nihonlist") {
            let teamPrefix = String(bundleID[..<range.lowerBound])
            if !teamPrefix.isEmpty {
                candidates.append("group.\(teamPrefix).com.cay.nihonlist")
            }
        }
        candidates.append("group.com.cay.nihonlist")
        return candidates
    }

    /// 读取系统实际授予的 App Group。
    /// xtool 会用签名身份前缀改写 Bundle ID 与 App Group（如 `XTL-XXXX.com.cay.nihonlist`
    /// / `group.XTL-XXXX.com.cay.nihonlist`），这里从运行时的 Bundle ID 推导并验证容器可用性。
    public static let appGroupIdentifier: String? = {
        let candidates = groupCandidates
        if let valid = candidates.first(where: {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        }) {
            return valid
        }
        return candidates.first
    }()

    public static var containerURL: URL? {
        guard let group = appGroupIdentifier else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    public static var sharedDefaults: UserDefaults {
        if let group = appGroupIdentifier, let defaults = UserDefaults(suiteName: group) {
            return defaults
        }
        return .standard
    }

    private static var snapshotFileURL: URL? {
        containerURL?.appendingPathComponent("study-widget-snapshot.json")
    }

    public static func save(_ snapshot: StudyWidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        // 文件写入是原子的，能避免 UserDefaults 异步落盘与立即刷新小组件之间的竞态。
        if let url = snapshotFileURL {
            try? data.write(to: url, options: .atomic)
        }
        let defaults = sharedDefaults
        defaults.set(data, forKey: snapshotKey)
        defaults.synchronize()
    }

    public static func load() -> StudyWidgetSnapshot? {
        let decoder = JSONDecoder()
        if let url = snapshotFileURL,
           let data = try? Data(contentsOf: url),
           let snapshot = try? decoder.decode(StudyWidgetSnapshot.self, from: data) {
            return snapshot
        }
        guard let data = sharedDefaults.data(forKey: snapshotKey) else { return nil }
        return try? decoder.decode(StudyWidgetSnapshot.self, from: data)
    }
}