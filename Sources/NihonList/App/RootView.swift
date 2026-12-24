import SwiftUI

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = AppStore()
    @StateObject private var examPresenter = ExamDetailPresenter()

    var body: some View {
        ZStack {
            Group {
                if store.plan == nil && store.grammarPlan == nil {
                    SetupView()
                } else {
                    MainStudyView()
                }
            }
            // 试卷信息页常驻层。
            ForEach(examPresenter.openedExams) { exam in
                let active = examPresenter.activeID == "overview:\(exam.id)"
                NavigationStack {
                    ExamOverviewView(exam: exam)
                }
                .opacity(active ? 1 : 0)
                .allowsHitTesting(active)
            }
            // 试卷做题页常驻层（按 试卷+模式 区分）：保留滚动位置与展开状态，与三页常驻同一机制。
            ForEach(examPresenter.sessions) { session in
                let active = examPresenter.activeID == "session:\(session.id)"
                NavigationStack {
                    ExamDetailView(
                        exam: session.exam,
                        mode: session.mode,
                        isActive: active,
                        examRunning: $examPresenter.examRunning
                    )
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                examPresenter.backToOverview(session.exam)
                            } label: {
                                if active && examPresenter.examRunning {
                                    Text("请先暂停")
                                } else {
                                    Label("返回", systemImage: "chevron.left")
                                        .font(.system(size: 15))
                                }
                            }
                            .disabled(active && examPresenter.examRunning)
                        }
                    }
                }
                .opacity(active ? 1 : 0)
                .allowsHitTesting(active)
            }
        }
        .tint(.brandBlue)
        .onAppear {
            let s = store.settings
            if s.reminderEnabled {
                NotificationService.shared.sync(
                    enabled: true,
                    hour: s.reminderHour,
                    minute: s.reminderMinute
                )
            }
            SyncService.shared.handleForeground()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                SyncService.shared.handleForeground()
            case .background, .inactive:
                SyncService.shared.handleBackground()
            @unknown default:
                break
            }
        }
        .overlay(alignment: .bottom) { ToastOverlay() }
        .animation(.easeInOut(duration: 0.2), value: store.toast)
        .environmentObject(store)
        .environmentObject(examPresenter)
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
