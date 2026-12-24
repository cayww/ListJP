import SwiftUI

/// 试卷详情页常驻容器：与 MainStudyView 三页常驻一致，用 opacity / allowsHitTesting
/// 切换，保留每份试卷的滚动位置、展开分类、听力播放与答题状态。
final class ExamDetailPresenter: ObservableObject {
    @Published private(set) var openedExams: [ExamIndexEntry] = []
    @Published var activeExamID: String? = nil
    /// 当前激活试卷是否正在计时（进行中时禁止点「完成」退出）。
    @Published var examRunning: Bool = false

    func open(_ exam: ExamIndexEntry) {
        if !openedExams.contains(where: { $0.id == exam.id }) {
            openedExams.append(exam)
        }
        activeExamID = exam.id
    }

    func close() {
        activeExamID = nil
        examRunning = false
    }
}
