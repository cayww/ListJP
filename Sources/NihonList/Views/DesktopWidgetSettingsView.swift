import SwiftUI

/// 桌面小组件说明与图标角标开关。
struct DesktopWidgetSettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showDenied = false

    private var previewSnapshot: StudyWidgetSnapshotPreview {
        let summary = store.todayPlanSummary()
        return StudyWidgetSnapshotPreview(
            checkedInToday: summary.todayCheckedIn,
            hasTasks: summary.hasTasks,
            remaining: max(0, summary.totalTasks - summary.completedTasks),
            streak: store.overallStreakDays()
        )
    }

    var body: some View {
        Form {
            Section {
                HStack(alignment: .center, spacing: 18) {
                    widgetPreview
                    VStack(alignment: .leading, spacing: 6) {
                        Text("朱印学习卡")
                            .font(.system(size: 17, weight: .semibold))
                        Text("把今日计划、连续打卡和近 7 天朱印放到桌面，一眼知道今天还差多少。")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("支持小号、中号与锁屏小组件")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.brandAccent)
                    }
                }
                .padding(.vertical, 6)

                VStack(alignment: .leading, spacing: 8) {
                    stepRow(1, "长按桌面空白处，点左上角「编辑」")
                    stepRow(2, "选择「添加小组件」，搜索 NihonList")
                    stepRow(3, "选小号或中号；锁屏小组件在锁屏编辑中添加")
                }
                .padding(.vertical, 4)
            } header: {
                Text("桌面小组件")
            } footer: {
                Text("小组件会随今日学习进度自动刷新，点击可直接回到首页或对应学习模块。")
            }

            Section {
                Toggle("显示今日剩余任务角标", isOn: Binding(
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
                Text("角标数字为今日剩余学习任务组数，今日计划完成后自动清零。首次开启需要在系统提示中允许通知权限。")
            }
        }
        .background(AppBackground())
        .navigationTitle("小组件与角标")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            store.syncAppBadge(requestPermission: false)
        }
        .alert("无法显示桌面角标", isPresented: $showDenied) {
            Button("好", role: .cancel) {}
        } message: {
            Text("请在 iPhone 或 iPad 的「设置 → 通知 → NihonList」中允许通知，再回来开启角标。")
        }
    }

    private var widgetPreview: some View {
        let snapshot = previewSnapshot
        return VStack(spacing: 4) {
            HStack {
                Text("今日学習")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(Color(red: 0.35, green: 0.30, blue: 0.25))
                Spacer()
                Text("NihonList")
                    .font(.system(size: 8, weight: .medium))
                    .foregroundColor(Color(red: 0.45, green: 0.40, blue: 0.35))
            }
            Spacer(minLength: 0)
            Text(snapshot.checkedInToday ? "済" : "学")
                .font(.system(size: 27, weight: .bold))
                .foregroundColor(snapshot.checkedInToday ? .white : .brandAccent)
                .frame(width: 52, height: 52)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(snapshot.checkedInToday ? Color.accentFill : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(Color.brandAccent, lineWidth: 2)
                )
            Spacer(minLength: 0)
            Text(snapshot.checkedInToday ? "连续 \(max(1, snapshot.streak)) 天" : (snapshot.hasTasks ? "还剩 \(snapshot.remaining) 组" : "待更新"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(Color(red: 0.35, green: 0.30, blue: 0.25))
        }
        .padding(10)
        .frame(width: 104, height: 104)
        .background(
            LinearGradient(
                colors: [Color(red: 0.98, green: 0.96, blue: 0.92), Color(red: 0.95, green: 0.92, blue: 0.86)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 0.6)
        )
        .shadow(color: Color.black.opacity(0.10), radius: 8, y: 3)
    }

    private func stepRow(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(number)")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.accentFill))
            Text(text)
                .font(.system(size: 14))
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct StudyWidgetSnapshotPreview {
    let checkedInToday: Bool
    let hasTasks: Bool
    let remaining: Int
    let streak: Int
}