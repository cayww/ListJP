import SwiftUI
import UIKit

/// 桌面图标角标：显示今日剩余学习任务组数。
struct AppBadgeSettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.openURL) private var openURL
    @State private var showDenied = false

    var body: some View {
        Form {
            Section {
                Toggle("显示剩余任务数", isOn: Binding(
                    get: { store.settings.appBadgeEnabledValue },
                    set: { newValue in
                        if newValue {
                            store.setAppBadgeEnabled(true) { granted in
                                if !granted {
                                    store.setAppBadgeEnabled(false)
                                    showDenied = true
                                }
                            }
                        } else {
                            store.setAppBadgeEnabled(false)
                        }
                    }
                ))
            } footer: {
                Text("完成后自动清零，首次开启需允许通知")
            }
        }
        .background(AppBackground())
        .navigationTitle("桌面角标")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard store.settings.appBadgeEnabledValue else { return }
            store.syncAppBadge(requestPermission: true) { granted in
                if !granted {
                    store.setAppBadgeEnabled(false)
                    showDenied = true
                }
            }
        }
        .alert("无法开启角标", isPresented: $showDenied) {
            Button("取消", role: .cancel) {}
            Button("前往设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
        } message: {
            Text("请在系统设置中允许 NihonList 通知，再开启角标。")
        }
    }
}
