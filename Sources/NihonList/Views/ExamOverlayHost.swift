import SwiftUI

/// 已打开试卷的信息页 / 做题页常驻层：用 opacity / allowsHitTesting 切换，保留滚动位置与答题状态。
/// iPhone 由 RootView 全屏覆盖，使用 NavigationStack；iPad 分栏时放进真题页右侧分栏，
/// 改用自绘顶部返回栏，避免 NavigationStack 的顶部安全区影响外层 TabView 导致真题页整体上移。
struct ExamOverlayHost: View {
    @EnvironmentObject private var examPresenter: ExamDetailPresenter
    /// iPad 右侧分栏传 false；默认 true 供 iPhone 全屏覆盖使用。
    var usesNavigationChrome: Bool = true

    var body: some View {
        ZStack {
            ForEach(examPresenter.openedExams) { exam in
                let active = examPresenter.activeID == "overview:\(exam.id)"
                overviewHost(exam: exam)
                    .opacity(active ? 1 : 0)
                    .allowsHitTesting(active)
                    .accessibilityHidden(!active)
            }
            ForEach(examPresenter.sessions) { session in
                let active = examPresenter.activeID == "session:\(session.id)"
                sessionHost(session: session, active: active)
                    .opacity(active ? 1 : 0)
                    .allowsHitTesting(active)
                    .accessibilityHidden(!active)
            }
        }
    }

    @ViewBuilder
    private func overviewHost(exam: ExamIndexEntry) -> some View {
        if usesNavigationChrome {
            NavigationStack {
                ExamOverviewView(exam: exam)
            }
        } else {
            VStack(spacing: 0) {
                inlineHeader(title: exam.title, canGoBack: true) {
                    examPresenter.close()
                }
                ExamOverviewView(exam: exam)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private func sessionHost(session: ExamDetailPresenter.Session, active: Bool) -> some View {
        if usesNavigationChrome {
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
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .accessibilityLabel("返回试卷信息")
                        .disabled(active && examPresenter.examRunning)
                    }
                }
            }
        } else {
            let canGoBack = !(active && examPresenter.examRunning)
            VStack(spacing: 0) {
                inlineHeader(title: session.exam.title, canGoBack: canGoBack) {
                    examPresenter.backToOverview(session.exam)
                }
                ExamDetailView(
                    exam: session.exam,
                    mode: session.mode,
                    isActive: active,
                    examRunning: $examPresenter.examRunning
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// iPad 分栏内自绘的顶部栏：与系统 inline 导航栏保持一致的返回按钮与居中标题。
    private func inlineHeader(
        title: String,
        canGoBack: Bool,
        onBack: @escaping () -> Void
    ) -> some View {
        ZStack {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.primary)
                .lineLimit(1)
                .padding(.horizontal, 56)
            HStack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canGoBack)
                .opacity(canGoBack ? 1 : 0.35)
                .accessibilityLabel("返回")
                Spacer(minLength: 0)
            }
        }
        .frame(height: 52)
        .padding(.horizontal, 8)
        .background(.bar)
    }
}
