import SwiftUI

/// 主界面顶层容器：两页常驻于 ZStack，用 opacity / allowsHitTesting 切换，
/// 保留各自的滚动位置与界面状态；不使用 PageTabViewStyle，避免其破坏底部 safeAreaInsets。
struct MainStudyView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject private var examPresenter: ExamDetailPresenter
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var mode: StudyMode = .words
    @State private var showSettings = false

    var body: some View {
        ZStack {
            wordsPage
                .opacity(mode == .words ? 1 : 0)
                .allowsHitTesting(mode == .words)

            grammarPage
                .opacity(mode == .grammar ? 1 : 0)
                .allowsHitTesting(mode == .grammar)

            examPage
                .opacity(mode == .exam ? 1 : 0)
                .allowsHitTesting(mode == .exam)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .top, spacing: 0) {
            topBar
        }
        .background(AppBackground())
        .sheet(isPresented: $showSettings) { SettingsView() }
        .onAppear {
            if let raw = store.settings.studyModeRaw, let saved = StudyMode(rawValue: raw) {
                mode = saved
            }
        }
        .onChange(of: mode) { _, newValue in
            store.updateSettings { $0.studyModeRaw = newValue.rawValue }
            // iPad 分栏时，考试进行中不允许切走 tab，避免计时在不可见时继续跑
            if horizontalSizeClass == .regular, newValue != .exam,
               examPresenter.activeID != nil, examPresenter.examRunning {
                mode = .exam
            }
        }
        .onChange(of: store.settings.studyModeRaw) { _, raw in
            guard let raw, let saved = StudyMode(rawValue: raw), saved != mode else { return }
            mode = saved
        }
        .onChange(of: examPresenter.activeID) { _, newValue in
            // iPad：从搜索打开真题时切到真题 tab，让分栏右侧显示详情
            if horizontalSizeClass == .regular, newValue != nil, mode != .exam {
                mode = .exam
            }
        }
    }

    @ViewBuilder
    private var wordsPage: some View {
        if store.plan == nil {
            WordSetupView()
        } else {
            StudyView()
        }
    }

    private var grammarPage: some View {
        GrammarStudyView()
    }

    private var examPage: some View {
        ExamStudyView()
    }

    private var topBar: some View {
        ZStack {
            Picker("学习内容", selection: $mode) {
                ForEach(StudyMode.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: mode == .exam ? 214 : 170)

            HStack {
                if horizontalSizeClass != .regular {
                    Text(daySubtitle)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .frame(width: mode == .exam ? 62 : StudyTopBarMetrics.firstRowTitleWidth, alignment: .leading)
                }
                Spacer()
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(.primary)
                        .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                        .contentShape(Circle())
                        .liquidGlassCircle()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("设置")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 4)
        .background(AppBackground())
    }

    /// 左上角大字：当前计划标题（天数已移入第二行中间的天数胶囊；进度由底部打卡印章与计划表体现）。
    private var daySubtitle: String {
        switch mode {
        case .words:
            return store.activeTitle
        case .grammar:
            return store.grammarPlan.map { store.grammarPlanTitle(for: $0.config) } ?? ""
        case .exam:
            return "真题"
        }
    }
}
