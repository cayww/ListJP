import SwiftUI

/// 主界面顶层容器：两页常驻于 ZStack，用 opacity / allowsHitTesting 切换，
/// 保留各自的滚动位置与界面状态；不使用 PageTabViewStyle，避免其破坏底部 safeAreaInsets。
struct MainStudyView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject private var examPresenter: ExamDetailPresenter
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var mode: StudyMode = .words
    @State private var showSettings = false
    @State private var showTools = false
    @State private var showTodayPlan = false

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
            VStack(spacing: 0) {
                topBar
                if horizontalSizeClass != .regular {
                    compactTodayPlanBar
                }
            }
        }
        .background(AppBackground())
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showTools) { StudyToolsView() }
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
            NewPlanFlowView(subject: .words, showsCancel: false)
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
            .frame(width: 170)

            HStack(spacing: 8) {
                LiquidGlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            showTools = true
                        } label: {
                            Image(systemName: "books.vertical")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundColor(.primary)
                                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                                .contentShape(Circle())
                                .liquidGlassCircle()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("学习工具")

                        if horizontalSizeClass == .regular {
                            todayPlanButton
                        }
                    }
                }
                Spacer(minLength: 0)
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

    /// iPad 顶栏：紧邻学习工具按钮的今日学习计划状态胶囊。
    private var todayPlanButton: some View {
        let plan = store.todayPlanSummary()
        return Button {
            showTodayPlan = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: plan.allDone ? "checkmark.circle.fill" : "checklist")
                    .font(.system(size: 14, weight: .medium))
                Text(plan.shortText)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .monospacedDigit()
            }
            .foregroundColor(plan.allDone ? .doneGreen : .primary)
            .padding(.horizontal, 12)
            .frame(height: StudyTopBarMetrics.glassButtonSize)
            .contentShape(Capsule())
            .liquidGlassCapsule()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("今日学习计划")
        .popover(isPresented: $showTodayPlan) {
            TodayPlanPopoverView()
                .presentationCompactAdaptation(.popover)
        }
    }

    /// iPhone 顶栏下方的一条今日学习计划状态条。
    private var compactTodayPlanBar: some View {
        let plan = store.todayPlanSummary()
        return Button {
            showTodayPlan = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: plan.allDone ? "checkmark.circle.fill" : "checklist")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(plan.allDone ? .doneGreen : .brandAccent)
                Text(plan.shortText)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .monospacedDigit()
                Spacer(minLength: 8)
                if let word = plan.word {
                    Text("单词 \(word.doneTasks)/\(word.totalTasks)")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                }
                if let grammar = plan.grammar {
                    Text("语法 \(grammar.doneTasks)/\(grammar.totalTasks)")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color.secondary.opacity(0.5))
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.card))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
        .popover(isPresented: $showTodayPlan) {
            TodayPlanPopoverView()
                .presentationCompactAdaptation(.popover)
        }
    }
}
