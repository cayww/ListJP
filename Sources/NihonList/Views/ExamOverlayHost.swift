import SwiftUI

/// 已打开试卷的信息页 / 做题页常驻层：用 opacity / allowsHitTesting 切换，保留滚动位置与答题状态。
/// iPhone 由 RootView 全屏覆盖，使用 NavigationStack；iPad 分栏时放进真题页右侧分栏，
/// 改用自绘顶部返回栏，避免 NavigationStack 的顶部安全区影响外层 TabView 导致真题页整体上移。
struct ExamOverlayHost: View {
    @EnvironmentObject private var examPresenter: ExamDetailPresenter
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// iPad 右侧分栏传 false；默认 true 供 iPhone 全屏覆盖使用。
    var usesNavigationChrome: Bool = true

    private var canSlide: Bool { appAnimationsEnabled && !reduceMotion }
    private var transitionAnimation: Animation? {
        appAnimationsEnabled ? (reduceMotion ? MotionSpec.quick : MotionSpec.screen) : nil
    }
    private var hostTransition: AnyTransition {
        .appMotionSlide(
            edge: .trailing,
            distance: 14,
            reduceMotion: reduceMotion,
            enabled: appAnimationsEnabled
        )
    }

    var body: some View {
        ZStack {
            ForEach(examPresenter.openedExams) { exam in
                let active = examPresenter.activeID == "overview:\(exam.id)"
                overviewHost(exam: exam)
                    .opacity(active ? 1 : 0)
                    .offset(x: active ? 0 : (canSlide ? 14 : 0))
                    .animation(transitionAnimation, value: active)
                    .allowsHitTesting(active)
                    .accessibilityHidden(!active)
                    .transition(hostTransition)
            }
            ForEach(examPresenter.sessions) { session in
                let active = examPresenter.activeID == "session:\(session.id)"
                sessionHost(session: session, active: active)
                    .opacity(active ? 1 : 0)
                    .offset(x: active ? 0 : (canSlide ? 14 : 0))
                    .animation(transitionAnimation, value: active)
                    .allowsHitTesting(active)
                    .accessibilityHidden(!active)
                    .transition(hostTransition)
            }
        }
        .animation(transitionAnimation, value: examPresenter.openedExams.map(\.id))
        .animation(transitionAnimation, value: examPresenter.sessions.map(\.id))
    }

    @ViewBuilder
    private func overviewHost(exam: ExamIndexEntry) -> some View {
        if usesNavigationChrome {
            NavigationStack {
                ExamOverviewView(exam: exam)
                    .navigationTitle(exam.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            backButton(label: "返回试卷列表", canGoBack: true) {
                                examPresenter.close()
                            }
                        }
                    }
            }
        } else {
            VStack(spacing: 0) {
                inlineHeader(
                    title: exam.title,
                    backLabel: "返回试卷列表",
                    canGoBack: true
                ) {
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
                        backButton(
                            label: "返回试卷信息",
                            canGoBack: !(active && examPresenter.examRunning)
                        ) {
                            examPresenter.backToOverview(session.exam)
                        }
                    }
                }
            }
        } else {
            let canGoBack = !(active && examPresenter.examRunning)
            VStack(spacing: 0) {
                inlineHeader(
                    title: session.exam.title,
                    backLabel: "返回试卷信息",
                    canGoBack: canGoBack
                ) {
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

    /// 系统导航栏与 iPad 自绘顶部栏共用的返回按钮，避免两边样式或无障碍标签分叉。
    private func backButton(
        label: String,
        canGoBack: Bool,
        onBack: @escaping () -> Void
    ) -> some View {
        Button(action: onBack) {
            Image(systemName: "chevron.left")
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canGoBack)
        .opacity(canGoBack ? 1 : 0.35)
        .accessibilityLabel(label)
    }

    /// iPad 分栏内自绘的顶部栏：与系统 inline 导航栏保持一致的返回按钮与居中标题。
    private func inlineHeader(
        title: String,
        backLabel: String,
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
                backButton(label: backLabel, canGoBack: canGoBack, onBack: onBack)
                Spacer(minLength: 0)
            }
        }
        .frame(height: 52)
        .padding(.horizontal, 8)
        .background(.bar)
    }
}
