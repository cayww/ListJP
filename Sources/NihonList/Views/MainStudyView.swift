import SwiftUI

/// 根容器：四个 Tab（首页 / 单词 / 语法 / 真题）。
/// 统一使用系统 Tab 栏：iPad 各页已有自己的左右分栏，不再启用 sidebarAdaptable，
/// 避免竖屏时多出「切换成侧栏」按钮，侧栏停靠还会遮住内容。
struct MainStudyView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject private var examPresenter: ExamDetailPresenter
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var router = RootTabRouter()

    var body: some View {
        tabView
            .environmentObject(router)
            .onChange(of: router.selection) { _, newValue in
                switch newValue {
                case .words:
                    store.updateSettings { $0.studyModeRaw = StudyMode.words.rawValue }
                case .grammar:
                    store.updateSettings { $0.studyModeRaw = StudyMode.grammar.rawValue }
                case .exam:
                    store.updateSettings { $0.studyModeRaw = StudyMode.exam.rawValue }
                case .home:
                    break
                }
                // iPad 分栏时，考试进行中不允许切走 tab，避免计时在不可见时继续跑
                if horizontalSizeClass == .regular, newValue != .exam,
                   examPresenter.activeID != nil, examPresenter.examRunning {
                    router.selection = .exam
                }
            }
            .onChange(of: examPresenter.activeID) { _, newValue in
                // iPad：从搜索打开真题时切到真题 tab，让分栏右侧显示详情
                if horizontalSizeClass == .regular, newValue != nil, router.selection != .exam {
                    router.selection = .exam
                }
            }
            .onOpenURL { url in
                guard url.scheme?.lowercased() == "nihonlist" else { return }
                switch url.host?.lowercased() {
                case "words": router.selection = .words
                case "grammar": router.selection = .grammar
                case "exam": router.selection = .exam
                default: router.selection = .home
                }
            }
    }

    private var tabView: some View {
        TabView(selection: $router.selection) {
            HomeView()
                .tabItem { Label(RootTab.home.title, systemImage: RootTab.home.icon) }
                .tag(RootTab.home)

            wordsTab
                .tabItem { Label(RootTab.words.title, systemImage: RootTab.words.icon) }
                .tag(RootTab.words)

            grammarTab
                .tabItem { Label(RootTab.grammar.title, systemImage: RootTab.grammar.icon) }
                .tag(RootTab.grammar)

            examTab
                .tabItem { Label(RootTab.exam.title, systemImage: RootTab.exam.icon) }
                .tag(RootTab.exam)
        }
        .tint(.brandAccent)
    }

    @ViewBuilder
    private var wordsTab: some View {
        if store.plan == nil {
            NewPlanFlowView(subject: .words, showsCancel: false)
        } else {
            StudyView()
        }
    }

    private var grammarTab: some View {
        GrammarStudyView()
    }

    private var examTab: some View {
        ExamStudyView()
    }
}
