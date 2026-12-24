import SwiftUI

@main
struct NihonListApp: App {
    init() {
        // 启动时按需从 R2 更新音源清单并缓存。
        AudioCache.shared.refreshSourcesIfNeeded()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
