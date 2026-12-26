import SwiftUI

/// 试卷常驻容器：与 MainStudyView 三页常驻一致，用 opacity / allowsHitTesting
/// 切换，保留每份试卷的滚动位置、展开分类、听力播放与答题状态。
/// 每份试卷有各自的「信息页」与按模式区分的「做题页」，均由本容器常驻。
final class ExamDetailPresenter: ObservableObject {
    struct Session: Identifiable {
        let exam: ExamIndexEntry
        let mode: ExamMode
        var id: String { "\(exam.id):\(mode.rawValue)" }
    }

    @Published private(set) var openedExams: [ExamIndexEntry] = []
    @Published private(set) var sessions: [Session] = []
    /// 当前展示的视图标识：`overview:<examID>` 或 `session:<examID>:<mode>`。
    @Published var activeID: String? = nil
    /// 当前激活试卷是否正在计时（进行中时禁止点「完成」退出）。
    @Published var examRunning: Bool = false
    /// 仅在列表 ↔ 试卷信息页切换时播放整页转场；进入 / 退出练习、考试模式直接切换，避免两页交叠。
    private(set) var animatesHostSwitch = true

    private func ensureOpened(_ exam: ExamIndexEntry) {
        if !openedExams.contains(where: { $0.id == exam.id }) {
            openedExams.append(exam)
        }
    }

    /// 打开试卷信息页。
    func openOverview(_ exam: ExamIndexEntry) {
        ensureOpened(exam)
        animatesHostSwitch = true
        activeID = "overview:\(exam.id)"
        examRunning = false
    }

    /// 从信息页选定模式进入做题页（按 试卷+模式 常驻，保留滚动与答题状态）。
    func start(_ exam: ExamIndexEntry, mode: ExamMode) {
        ensureOpened(exam)
        let session = Session(exam: exam, mode: mode)
        if !sessions.contains(where: { $0.id == session.id }) {
            sessions.append(session)
        }
        animatesHostSwitch = false
        activeID = "session:\(session.id)"
        examRunning = false
    }

    /// 返回该试卷的信息页。
    func backToOverview(_ exam: ExamIndexEntry) {
        animatesHostSwitch = false
        activeID = "overview:\(exam.id)"
        examRunning = false
    }

    /// 关闭整层，回到真题列表。
    func close() {
        animatesHostSwitch = true
        activeID = nil
        examRunning = false
    }
}
