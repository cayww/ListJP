import SwiftUI

/// 根容器：四个 Tab（首页 / 单词 / 语法 / 真题）。
/// iPhone 使用系统底部 Tab 栏；iPad（regular）用 sidebarAdaptable 自动变成侧栏，各页原有左右分栏不变。
struct MainStudyView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject private var examPresenter: ExamDetailPresenter
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var router = RootTabRouter()

    var body: some View {
        tabs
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
    }

    @ViewBuilder
    private var tabs: some View {
        if #available(iOS 18.0, *) {
            tabView
                .tabViewStyle(.sidebarAdaptable)
        } else {
            tabView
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
