import SwiftUI
import UIKit

/// 桌面小组件添加说明与图标角标开关。
struct DesktopWidgetSettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.openURL) private var openURL
    @State private var showDenied = false

    private let sealRed = Color(red: 0.698, green: 0.227, blue: 0.153)
    private let sealPaper = Color(red: 0.973, green: 0.955, blue: 0.918)

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    sealMark
                    VStack(alignment: .leading, spacing: 3) {
                        Text("NihonList 朱印")
                            .font(.system(size: 17, weight: .semibold))
                        Text("桌面查看今日进度")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: 10) {
                    stepRow(1, "长按桌面空白处 → 添加小组件")
                    stepRow(2, "搜索 NihonList，选小号或中号")
                }
                .padding(.vertical, 4)
            } header: {
                Text("桌面小组件")
            } footer: {
                Text("锁屏：长按锁屏 → 自定 → 添加小组件")
            }

            Section {
                Toggle("显示剩余任务数", isOn: Binding(
                    get: { store.settings.widgetBadgeEnabledValue },
                    set: { newValue in
                        if newValue {
                            store.setWidgetBadgeEnabled(true) { granted in
                                if !granted {
                                    store.setWidgetBadgeEnabled(false)
                                    showDenied = true
                                }
                            }
                        } else {
                            store.setWidgetBadgeEnabled(false)
                        }
                    }
                ))
            } header: {
                Text("桌面角标")
            } footer: {
                Text("完成后自动清零，首次开启需允许通知")
            }
        }
        .background(AppBackground())
        .navigationTitle("小组件与角标")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard store.settings.widgetBadgeEnabledValue else { return }
            store.syncAppBadge(requestPermission: true) { granted in
                if !granted {
                    store.setWidgetBadgeEnabled(false)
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

    private var sealMark: some View {
        Text("学")
            .font(.system(size: 24, weight: .bold, design: .serif))
            .foregroundColor(sealRed)
            .frame(width: 52, height: 52)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(sealPaper)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(sealRed, lineWidth: 2.5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(sealRed.opacity(0.45), lineWidth: 1)
                    .padding(5)
            )
            .accessibilityHidden(true)
    }

    private func stepRow(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.accentFill))
            Text(text)
                .font(.system(size: 15))
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}