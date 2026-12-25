import SwiftUI

/// 真题首页：按级别（N5–N1）列出试卷，点击进入试卷详情（听力播放 + 题目 + 解析）。
/// 布局与记单词 / 记语法保持一致：iPhone 为液态玻璃顶栏 + 列表；iPad 为 300pt 左侧栏 + 右侧详情。
struct ExamStudyView: View {
    @AppStorage("examSelectedLevel") private var selectedLevel: String = "N1"
    @AppStorage("examSortNewestFirst") private var sortNewestFirst: Bool = true
    @ObservedObject private var audioCache = ExamAudioCache.shared
    @ObservedObject private var progress = ExamProgressStore.shared
    @EnvironmentObject private var examPresenter: ExamDetailPresenter
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showSearch = false

    private let levels = ["N5", "N4", "N3", "N2", "N1"]

    private var isWide: Bool { horizontalSizeClass == .regular }

    private var exams: [ExamIndexEntry] {
        let list = ExamStore.shared.exams(level: selectedLevel)
        return sortNewestFirst ? list : Array(list.reversed())
    }

    private var levelIndex: Int {
        levels.firstIndex(of: selectedLevel) ?? 0
    }

    private var practicedCount: Int {
        exams.reduce(into: 0) { count, exam in
            guard let examID = exam.examID, !examID.isEmpty else { return }
            if progress.answeredCount(examID: examID) > 0 { count += 1 }
        }
    }

    private var levelProgressTitle: String {
        if exams.isEmpty { return "该级别暂无试卷" }
        if practicedCount == 0 { return "尚未开始练习" }
        return "已练 \(practicedCount) / \(exams.count) 套"
    }

    private var levelProgressFraction: Double {
        guard !exams.isEmpty else { return 0 }
        return Double(practicedCount) / Double(exams.count)
    }

    var body: some View {
        Group {
            if isWide {
                wideLayout
            } else {
                compactLayout
            }
        }
        .background(AppBackground())
        .sheet(isPresented: $showSearch) { ExamPaperSearchView() }
    }

    // MARK: - iPhone

    private var compactLayout: some View {
        VStack(spacing: 0) {
            topBar
            examList
        }
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 8) {
            LiquidGlassGroup(spacing: 8) {
                searchGlassButton
            }

            Spacer(minLength: 0)

            levelStepper

            Spacer(minLength: 0)

            LiquidGlassGroup(spacing: 8) {
                sortGlassMenu
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 8)
    }

    private var searchGlassButton: some View {
        Button {
            showSearch = true
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("搜索试卷")
    }

    private var sortGlassMenu: some View {
        Menu {
            sortMenuContent
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .accessibilityLabel("试卷排序")
    }

    @ViewBuilder
    private var sortMenuContent: some View {
        Button {
            sortNewestFirst = true
        } label: {
            HStack {
                Text("最新优先")
                if sortNewestFirst { Image(systemName: "checkmark") }
            }
        }
        Button {
            sortNewestFirst = false
        } label: {
            HStack {
                Text("最早优先")
                if !sortNewestFirst { Image(systemName: "checkmark") }
            }
        }
    }

    /// 级别切换：与单词 / 语法页的「第 N 天」胶囊保持一致，左右箭头切换相邻级别。
    private var levelStepper: some View {
        HStack(spacing: 0) {
            Button {
                moveLevel(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(levelIndex <= 0 ? Color.secondary.opacity(0.35) : .primary)
                    .frame(width: 32, height: StudyTopBarMetrics.glassButtonSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(levelIndex <= 0)
            .accessibilityLabel("前一个级别")

            Text(selectedLevel)
                .font(.system(size: 15, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(.primary)
                .lineLimit(1)
                .fixedSize()

            Button {
                moveLevel(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(levelIndex >= levels.count - 1 ? Color.secondary.opacity(0.35) : .primary)
                    .frame(width: 32, height: StudyTopBarMetrics.glassButtonSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(levelIndex >= levels.count - 1)
            .accessibilityLabel("后一个级别")
        }
        .liquidGlassCapsule()
    }

    private func moveLevel(_ offset: Int) {
        let next = levelIndex + offset
        guard levels.indices.contains(next) else { return }
        selectedLevel = levels[next]
    }

    // MARK: - iPad 分栏

    private var wideLayout: some View {
        HStack(spacing: 0) {
            wideSidebar
                .frame(width: 300)
            Divider()
            wideDetail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var wideSidebar: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 4) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("真题")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundColor(.primary)
                        Text("JLPT \(selectedLevel) · \(exams.count) 套")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 0) {
                        sidebarIcon("magnifyingglass") { showSearch = true }
                        sidebarSortMenu
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        moveLevel(-1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(levelIndex <= 0 ? Color.secondary.opacity(0.35) : .primary)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(levelIndex <= 0)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(levelProgressTitle)
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                        ProgressView(value: levelProgressFraction)
                            .tint(.brandAccent)
                            .animation(.easeInOut(duration: 0.25), value: levelProgressFraction)
                            .accessibilityLabel("本级别练习进度")
                            .accessibilityValue("\(Int((levelProgressFraction * 100).rounded()))%")
                    }

                    Button {
                        moveLevel(1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(levelIndex >= levels.count - 1 ? Color.secondary.opacity(0.35) : .primary)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(levelIndex >= levels.count - 1)
                }
            }
            .padding(16)

            Divider()

            examList
        }
        .background(Color(.secondarySystemGroupedBackground))
    }

    private func sidebarIcon(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: 36, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var sidebarSortMenu: some View {
        Menu {
            sortMenuContent
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: 36, height: 40)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("试卷排序")
    }

    private var wideDetail: some View {
        ZStack {
            if examPresenter.activeID == nil {
                VStack(spacing: 10) {
                    Image(systemName: "book.closed")
                        .font(.system(size: 30))
                        .foregroundColor(.secondary)
                    Text("从左侧选择一套真题")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(AppBackground())
            }
            ExamOverlayHost()
        }
    }

    // MARK: - 列表

    private var examList: some View {
        List {
            Section {
                if exams.isEmpty {
                    emptyRow
                } else {
                    ForEach(exams) { exam in
                        let selected = isWide && isExamSelected(exam)
                        Button {
                            open(exam)
                        } label: {
                            examRow(exam, selected: selected)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(selected ? Color.brandAccent.opacity(0.12) : nil)
                    }
                }
            } header: {
                Text("\(selectedLevel) · \(exams.count) 套真题")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .textCase(nil)
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, 8, for: .scrollContent)
        .environment(\.defaultMinListRowHeight, 10)
    }

    private var emptyRow: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 28))
                .foregroundColor(.secondary)
            Text("该级别暂无试卷")
                .font(.system(size: 15))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .listRowSeparator(.hidden)
    }

    private func open(_ exam: ExamIndexEntry) {
        examPresenter.openOverview(exam)
    }

    private func isExamSelected(_ exam: ExamIndexEntry) -> Bool {
        guard let active = examPresenter.activeID else { return false }
        if active == "overview:\(exam.id)" { return true }
        return active.hasPrefix("session:\(exam.id):")
    }

    private func examRow(_ exam: ExamIndexEntry, selected: Bool = false) -> some View {
        let examID = exam.examID ?? ""
        let answered = examID.isEmpty ? 0 : progress.answeredCount(examID: examID)
        let downloaded = !examID.isEmpty && audioCache.hasLocal(examID)
        return HStack(spacing: 12) {
            Text(exam.tag ?? "JLPT")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.brandAccent)
                .frame(width: 42, height: 42)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(Color.brandAccent.opacity(selected ? 0.9 : 0.45), lineWidth: 1.2)
                )

            VStack(alignment: .leading, spacing: 4) {
                Text(exam.title)
                    .font(.system(size: 17, weight: selected ? .semibold : .medium))
                    .foregroundColor(selected ? .brandAccent : .primary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text("JLPT \(exam.tag ?? "") · \(answered > 0 ? "已答 \(answered) 题" : "未开始")")
                    if downloaded {
                        Image(systemName: "checkmark.circle")
                            .foregroundColor(.doneGreen)
                            .accessibilityLabel("听力已下载")
                    }
                }
                .font(.system(size: 14))
                .foregroundColor(.secondary)
            }

            Spacer(minLength: 8)
            if isWide {
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.brandAccent)
                }
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Color.secondary.opacity(0.5))
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}