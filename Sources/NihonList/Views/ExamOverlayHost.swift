import SwiftUI

/// 已打开试卷的信息页 / 做题页常驻层：用 opacity / allowsHitTesting 切换，保留滚动位置与答题状态。
/// iPhone 由 RootView 全屏覆盖；iPad 分栏时放进真题页右侧分栏。
struct ExamOverlayHost: View {
    @EnvironmentObject private var examPresenter: ExamDetailPresenter

    var body: some View {
        ZStack {
            ForEach(examPresenter.openedExams) { exam in
                let active = examPresenter.activeID == "overview:\(exam.id)"
                NavigationStack {
                    ExamOverviewView(exam: exam)
                }
                .opacity(active ? 1 : 0)
                .allowsHitTesting(active)
            }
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
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                            .accessibilityLabel("返回试卷信息")
                            .disabled(active && examPresenter.examRunning)
                        }
                    }
                }
                .opacity(active ? 1 : 0)
                .allowsHitTesting(active)
            }
        }
    }
}
