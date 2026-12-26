import SwiftUI
import UIKit

/// 图标列表行：设置页与学习工具页共用（彩色图标 + 标题 + 右侧摘要）。
struct IconRow: View {
    let icon: String
    let color: Color
    let title: String
    var detail: String? = nil
    var showsChevron: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color))
            Text(title)
                .font(.system(size: 17))
                .foregroundColor(.primary)
                .layoutPriority(1)
            Spacer(minLength: 8)
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color.secondary.opacity(0.5))
            }
        }
    }
}

/// 设置键值行：左标题 + 右等宽数字 / 摘要，供计划进度、学习记录等复用。
struct SettingsInfoRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .font(.system(size: 15))
                .foregroundColor(.secondary)
                .monospacedDigit()
        }
    }
}

/// 可折叠的设置分组标题：标题 + 数量摘要 + 展开 / 收起箭头。
struct SettingsDisclosureHeader: View {
    let title: String
    let summary: String
    @Binding var isExpanded: Bool

    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(appAnimationsEnabled && !reduceMotion ? MotionSpec.quick : nil) {
                isExpanded.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Text(title)
                Spacer(minLength: 8)
                Text(isExpanded ? "收起" : summary)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .textCase(nil)
        .accessibilityLabel(isExpanded ? "收起\(title)" : "展开\(title)")
    }
}

/// 设置页危险操作的统一确认弹窗协议。
protocol SettingsConfirmAction: Identifiable {
    var title: String { get }
    var message: String { get }
    var confirmLabel: String { get }
    var confirmRole: ButtonRole? { get }
}

extension View {
    func settingsConfirmDialog<A: SettingsConfirmAction>(
        _ action: Binding<A?>,
        perform: @escaping (A) -> Void
    ) -> some View {
        self.confirmationDialog(
            action.wrappedValue?.title ?? "",
            isPresented: Binding(
                get: { action.wrappedValue != nil },
                set: { if !$0 { action.wrappedValue = nil } }
            ),
            titleVisibility: .visible,
            presenting: action.wrappedValue
        ) { item in
            Button(item.confirmLabel, role: item.confirmRole) { perform(item) }
            Button("取消", role: .cancel) {}
        } message: { item in
            Text(item.message)
        }
    }
}

/// 每日计划提醒区块：每日定时提醒与桌面剩余任务数角标统一配置。
struct ReminderSettingsSection: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.openURL) private var openURL
    @State private var showDenied = false

    var body: some View {
        Section {
            Toggle("每日提醒", isOn: Binding(
                get: { store.settings.reminderEnabled },
                set: { enabled in
                    store.updateSettings { $0.reminderEnabled = enabled }
                    syncReminder()
                }
            ))
            if store.settings.reminderEnabled {
                DatePicker("提醒时间", selection: Binding(
                    get: { reminderDate },
                    set: { newDate in
                        let comps = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                        store.updateSettings { s in
                            s.reminderHour = comps.hour ?? 20
                            s.reminderMinute = comps.minute ?? 0
                        }
                        syncReminder()
                    }
                ), displayedComponents: .hourAndMinute)
            }
            Toggle("桌面角标", isOn: Binding(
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
        } header: {
            Text("每日计划提醒")
        } footer: {
            Text("角标显示今日剩余学习任务组数，完成后自动清零。")
        }
        .alert("无法开启提醒", isPresented: $showDenied) {
            Button("取消", role: .cancel) {}
            Button("前往设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
        } message: {
            Text("请在系统设置中允许 NihonList 发送通知，再开启每日提醒或桌面角标。")
        }
        .onAppear {
            guard store.settings.appBadgeEnabledValue else { return }
            store.syncAppBadge(requestPermission: true) { granted in
                guard !granted else { return }
                store.setAppBadgeEnabled(false)
                showDenied = true
            }
        }
    }

    private var reminderDate: Date {
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = store.settings.reminderHour
        comps.minute = store.settings.reminderMinute
        return Calendar.current.date(from: comps) ?? Date()
    }

    private func syncReminder() {
        let s = store.settings
        NotificationService.shared.sync(enabled: s.reminderEnabled, hour: s.reminderHour, minute: s.reminderMinute) { granted in
            if !granted && s.reminderEnabled {
                store.updateSettings { $0.reminderEnabled = false }
                showDenied = true
            } else if granted && s.reminderEnabled && s.appBadgeEnabledValue {
                // 刚授予通知权限（含 badge），顺手把今日剩余任务角标显示出来。
                store.syncAppBadge(requestPermission: false)
            }
        }
    }
}
