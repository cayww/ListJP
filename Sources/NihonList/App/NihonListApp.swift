import SwiftUI

@main
struct NihonListApp: App {
    init() {
        // 启动时尽早触发本地网络授权弹窗，避免用户中途操作时被打断。
        LocalNetworkAuthorizer.shared.promptIfNeeded()
        // 启动时按需检查 Gitee 仓库中的音源文件夹并缓存音源列表。
        AudioCache.shared.refreshSourcesIfNeeded()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
