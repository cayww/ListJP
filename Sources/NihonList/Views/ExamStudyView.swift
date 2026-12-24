import SwiftUI

/// 真题首页：按级别（N5–N1）列出试卷，点击进入试卷详情（听力播放 + 题目 + 解析）。
/// iPad 分栏：左侧级别与试卷列表，右侧试卷信息页 / 做题页。
struct ExamStudyView: View {
    @AppStorage("examSelectedLevel") private var selectedLevel: String = "N1"
    @ObservedObject private var audioCache = ExamAudioCache.shared
    @EnvironmentObject private var examPresenter: ExamDetailPresenter
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showWrongBook = false
    @State private var showFavoriteBook = false
    @State private var showRecords = false
    @State private var showSearch = false

    private let levels = ["N5", "N4", "N3", "N2", "N1"]

    private var isWide: Bool { horizontalSizeClass == .regular }

    private var exams: [ExamIndexEntry] {
        ExamStore.shared.exams(level: selectedLevel)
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
        .sheet(isPresented: $showWrongBook) { WrongBookView(kind: .wrong) }
        .sheet(isPresented: $showFavoriteBook) { WrongBookView(kind: .favorite) }
        .sheet(isPresented: $showRecords) { ExamRecordsView() }
        .sheet(isPresented: $showSearch) { ExamPaperSearchView() }
    }

    // MARK: - iPhone

    private var compactLayout: some View {
        VStack(spacing: 0) {
            levelRow
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 8)
            List {
                Section {
                    if exams.isEmpty {
                        emptyRow
                    } else {
                        ForEach(exams) { exam in
                            Button {
                                open(exam)
                            } label: {
                                examRow(exam)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    HStack(spacing: 8) {
                        Text("\(selectedLevel) · \(exams.count) 套真题")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .textCase(nil)
                        Spacer(minLength: 8)
                        headerAction("成绩", icon: "chart.bar") { showRecords = true }
                        headerAction("错题本", icon: "bookmark") { showWrongBook = true }
                        headerAction("收藏本", icon: "star") { showFavoriteBook = true }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    // MARK: - iPad 分栏

    private var wideLayout: some View {
        HStack(spacing: 0) {
            wideSidebar
                .frame(width: 320)
            Divider()
            wideDetail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var wideSidebar: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("真题")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundColor(.primary)
                        Text("\(selectedLevel) · \(exams.count) 套")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                    Spacer(minLength: 0)
                    headerAction("成绩", icon: "chart.bar") { showRecords = true }
                    headerAction("错题本", icon: "bookmark") { showWrongBook = true }
                    headerAction("收藏本", icon: "star") { showFavoriteBook = true }
                }
                levelRow
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)

            List {
                if exams.isEmpty {
                    emptyRow
                        .listRowSeparator(.hidden)
                } else {
                    ForEach(exams) { exam in
                        let selected = isExamSelected(exam)
                        Button {
                            open(exam)
                        } label: {
                            examRow(exam, selected: selected)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(selected ? Color.brandAccent.opacity(0.12) : nil)
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
        .background(AppBackground())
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

    // MARK: - 公共部件

    private var levelPicker: some View {
        Picker("级别", selection: $selectedLevel) {
            ForEach(levels, id: \.self) { level in
                Text(level).tag(level)
            }
        }
        .pickerStyle(.segmented)
    }

    /// 级别分段 + 搜索试卷按钮。
    private var levelRow: some View {
        HStack(spacing: 8) {
            levelPicker
            Button {
                showSearch = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.primary)
                    .frame(width: 36, height: 36)
                    .contentShape(Circle())
                    .background(Circle().fill(Color.card))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("搜索试卷")
        }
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

    private func headerAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                Text(title)
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundColor(.brandAccent)
        }
        .buttonStyle(.plain)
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
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(exam.title)
                    .font(.system(size: 17, weight: selected ? .semibold : .medium))
                    .foregroundColor(selected ? .brandAccent : .primary)
                HStack(spacing: 8) {
                    Text("JLPT \(exam.tag ?? "") · 真题")
                    if !examID.isEmpty, audioCache.hasLocal(examID) {
                        Image(systemName: "checkmark.circle")
                            .foregroundColor(.doneGreen)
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
        .contentShape(Rectangle())
    }
}
