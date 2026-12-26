import SwiftUI

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var store = AppStore()
    @StateObject private var examPresenter = ExamDetailPresenter()
    /// 首次引导点了「跳过」后不再强制回到引导页（仍可在主界面里创建计划）。
    @AppStorage(SetupView.skippedKey) private var setupSkipped = false
    /// 设置里的「界面动画」开关；默认开启，关闭后所有界面动效直接完成。
    @AppStorage(MotionDefaults.animationsEnabledKey) private var animationsEnabled = true

    var body: some View {
        ZStack {
            Group {
                if !store.isReady {
                    LaunchPlaceholderView()
                        .transition(animationsEnabled ? .opacity : .identity)
                } else if store.plan == nil && store.grammarPlan == nil && !setupSkipped {
                    SetupView()
                        .transition(animationsEnabled ? .opacity : .identity)
                } else {
                    MainStudyView()
                        .transition(animationsEnabled ? .opacity : .identity)
                }
            }
            // 试卷信息页 / 做题页常驻层：iPhone 全屏覆盖；iPad 由真题页右侧分栏承载。
            if horizontalSizeClass != .regular {
                ExamOverlayHost()
            }
        }
        .tint(.brandBlue)
        .onAppear { bootstrapIfReady() }
        .onChange(of: store.isReady) { _, ready in
            if ready { bootstrapIfReady() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard store.isReady else { return }
            switch phase {
            case .active:
                SyncService.shared.handleForeground()
                store.syncAppBadge()
                store.beginStudySession()
            case .background, .inactive:
                store.endStudySession()
                SyncService.shared.handleBackground()
            @unknown default:
                break
            }
        }
        .overlay(alignment: .bottom) { ToastOverlay() }
        .animation(animationsEnabled && !reduceMotion ? MotionSpec.state : nil, value: store.toast)
        .animation(animationsEnabled ? .easeInOut(duration: 0.2) : nil, value: store.isReady)
        .environmentObject(store)
        .environmentObject(examPresenter)
        .appAnimationsEnabled(animationsEnabled)
    }

    /// 启动加载完成后再触发提醒 / 同步 / 打卡，避免用空的初始状态执行副作用。
    private func bootstrapIfReady() {
        guard store.isReady else { return }
        let s = store.settings
        if s.reminderEnabled {
            NotificationService.shared.sync(
                enabled: true,
                hour: s.reminderHour,
                minute: s.reminderMinute
            )
        }
        SyncService.shared.handleForeground()
        store.syncAppBadge()
        store.beginStudySession()
    }
}

/// 后台加载 SQLite / 内置词库期间显示与启动页一致的静态背景，避免闪现空数据的设置页。
private struct LaunchPlaceholderView: View {
    var body: some View {
        ZStack {
            Color(red: 0.9608, green: 0.9608, blue: 0.9490)
                .ignoresSafeArea()
            Image("AppIcon")
                .resizable()
                .scaledToFit()
                .frame(width: 220, height: 220)
        }
    }
}

struct ToastOverlay: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        if let toast = store.toast {
            Text(toast)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Capsule(style: .continuous).fill(Color.black.opacity(0.82)))
                .padding(.horizontal, 24)
                .padding(.bottom, 64)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .task(id: toast) {
                    let shown = toast
                    try? await Task.sleep(nanoseconds: 2_400_000_000)
                    guard !Task.isCancelled else { return }
                    if store.toast == shown { store.toast = nil }
                }
        }
    }
}
