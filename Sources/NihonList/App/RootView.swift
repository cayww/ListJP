import SwiftUI

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = AppStore()

    var body: some View {
        Group {
            if store.plan == nil && store.grammarPlan == nil {
                SetupView()
            } else {
                MainStudyView()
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
