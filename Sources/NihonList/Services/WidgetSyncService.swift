import Foundation
import WidgetKit
import NihonListShared

/// 把今日学习快照写入 App Group 并通知 WidgetKit 刷新。
enum WidgetSyncService {
    static func update(_ snapshot: StudyWidgetSnapshot) {
        SharedStudyStore.save(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind: SharedStudyStore.widgetKind)
    }
}