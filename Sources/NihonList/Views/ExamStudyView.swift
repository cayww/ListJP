import SwiftUI

/// 真题首页：按级别（N5–N1）列出试卷，点击进入试卷详情（听力播放 + 题目 + 解析）。
/// 布局对齐记单词 / 记语法：
/// - iPhone：液态玻璃顶栏（搜索 + 排序 / 真题 / 真题成绩 + 更多）+ 级别 Chips + 列表
/// - iPad：300pt 侧栏（级别分类 + 工具）+ 右侧主屏（当前级别全部试卷 / 试卷详情）
struct ExamStudyView: View {
    @AppStorage("examSelectedLevel") private var selectedLevel: String = "N1"
    @AppStorage("examSortNewestFirst") private var sortNewestFirst: Bool = true
    @EnvironmentObject private var examPresenter: ExamDetailPresenter
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sheetItem: ExamSheet?

    private var canSlide: Bool { appAnimationsEnabled && !reduceMotion }
    private var transitionAnimation: Animation? {
        appAnimationsEnabled ? (reduceMotion ? MotionSpec.quick : MotionSpec.screen) : nil
    }

    private enum ExamSheet: String, Identifiable {
        case search
        case stats
        case records
        case wrongBook
        case favoriteBook
        case notes

        var id: String { rawValue }
    }

    private let levels = ["N1", "N2", "N3", "N4", "N5"]

    private var isWide: Bool { horizontalSizeClass == .regular }

    private var exams: [ExamIndexEntry] {
        let list = ExamStore.shared.exams(level: selectedLevel)
        return sortNewestFirst ? list : Array(list.reversed())
    }

    private var allExamCount: Int {
        ExamStore.shared.allExams.count
    }

    /// 与单词 / 语法页统一的标题结构：主标题为当前级别，副标题为试卷数量。
    private var pageTitle: String { selectedLevel }
    private var pageSubtitle: String { "\(exams.count) 套真题" }
    private var listSectionTitle: String { "\(pageTitle) · \(pageSubtitle)" }

    var body: some View {
        Group {
            if isWide {
                wideLayout
            } else {
                compactLayout
            }
        }
        .background(AppBackground())
        .sheet(item: $sheetItem) { sheet in
            sheetContent(for: sheet)
        }
    }

    // MARK: - iPhone

    private var compactLayout: some View {
        VStack(spacing: 0) {
            topBar
            levelChipsRow
            examList(showsHeader: true)
        }
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 8) {
            LiquidGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    searchGlassButton
                    sortGlassMenu
                }
            }

            Spacer(minLength: 0)

            Text("真题")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.primary)
                .padding(.horizontal, 18)
                .frame(height: StudyTopBarMetrics.glassButtonSize)
                .liquidGlassCapsule()

            Spacer(minLength: 0)

            LiquidGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    recordsGlassButton
                    moreGlassMenu
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 8)
    }

    private var searchGlassButton: some View {
        Button {
            sheetItem = .search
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
            Image(systemName: StudyTopBarMetrics.sortSymbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .accessibilityLabel("试卷排序")
    }

    private var recordsGlassButton: some View {
        Button {
            sheetItem = .records
        } label: {
            Image(systemName: "checkmark.seal")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("真题成绩")
    }

    private var moreGlassMenu: some View {
        Menu {
            moreMenuContent
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .accessibilityLabel("更多")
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

    @ViewBuilder
    private var moreMenuContent: some View {
        Button {
            sheetItem = .stats
        } label: {
            Label("学习统计", systemImage: "chart.bar")
        }
        Button {
            sheetItem = .wrongBook
        } label: {
            Label("错题本", systemImage: "bookmark")
        }
        Button {
            sheetItem = .favoriteBook
        } label: {
            Label("收藏本", systemImage: "heart")
        }
        Button {
            sheetItem = .notes
        } label: {
            Label("笔记本", systemImage: "note.text")
        }
    }

    /// 级别 Chips：与单词 / 语法页的任务 Chips 同一套样式。
    private var levelChipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(levels, id: \.self) { level in
                    let selected = level == selectedLevel
                    Button {
                        selectLevel(level)
                    } label: {
                        Text(level)
                            .font(.system(size: 14, weight: selected ? .semibold : .regular))
                            .foregroundColor(selected ? .brandAccent : .primary)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(selected ? Color.brandAccent.opacity(0.14) : Color.card)
                            )
                            .contentShape(Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    // MARK: - iPad 分栏

    private var wideLayout: some View {
        // 显式顶部对齐并让两栏各自填满高度，避免右侧详情层的安全区变化把整页往上拽。
        HStack(alignment: .top, spacing: 0) {
            wideSidebar
                .frame(width: 300)
                .frame(maxHeight: .infinity, alignment: .top)
            Divider()
            wideDetail
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
                        Text("JLPT N1–N5 · \(allExamCount) 套")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                    Spacer(minLength: 0)
                    sidebarIcon("magnifyingglass") { sheetItem = .search }
                }

                Text("笔下见真章，分数不撒谎。")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
            }
            .padding(16)

            Divider()

            List {
                Section("级别") {
                    ForEach(levels, id: \.self) { level in
                        let selected = level == selectedLevel
                        Button {
                            selectLevel(level)
                        } label: {
                            levelSidebarRow(level, selected: selected)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(selected ? Color.brandAccent.opacity(0.12) : nil)
                    }
                }

                Section("工具") {
                    Button {
                        sheetItem = .wrongBook
                    } label: {
                        Label("错题本", systemImage: "bookmark")
                    }
                    Button {
                        sheetItem = .favoriteBook
                    } label: {
                        Label("收藏本", systemImage: "heart")
                    }
                    Button {
                        sheetItem = .notes
                    } label: {
                        Label("笔记本", systemImage: "note.text")
                    }
                    Button {
                        sheetItem = .records
                    } label: {
                        Label("真题成绩", systemImage: "checkmark.seal")
                    }
                    Button {
                        sheetItem = .stats
                    } label: {
                        Label("学习统计", systemImage: "chart.bar")
                    }
                }
            }
            .listStyle(.insetGrouped)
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

    private func levelSidebarRow(_ level: String, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Text(level)
                .font(.system(size: 17, weight: selected ? .semibold : .regular))
                .foregroundColor(selected ? .brandAccent : .primary)
            Spacer(minLength: 8)
            if selected {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.brandAccent)
            }
        }
        .contentShape(Rectangle())
    }

    private var wideDetail: some View {
        let isShowingExam = examPresenter.activeID != nil
        // 列表与试卷详情层不能作为 ZStack 兄弟一起参与定尺寸：详情层里的 NavigationStack
        // 会忽略顶部安全区，作为兄弟会把 ZStack / HStack 撑高，导致列表和侧栏整体上移。
        // 改用 overlay，让详情层只覆盖在上面、不改变列表所在页面的布局尺寸；关闭后仍保留各试卷状态。
        return VStack(spacing: 0) {
            mainHeader
            examList(showsHeader: false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(isShowingExam ? 0 : 1)
        .offset(x: isShowingExam && canSlide ? -14 : 0)
        .allowsHitTesting(!isShowingExam)
        .accessibilityHidden(isShowingExam)
        .overlay {
            ExamOverlayHost(usesNavigationChrome: false)
                .opacity(isShowingExam ? 1 : 0)
                .offset(x: isShowingExam ? 0 : (canSlide ? 14 : 0))
                .allowsHitTesting(isShowingExam)
                .accessibilityHidden(!isShowingExam)
        }
        .animation(transitionAnimation, value: isShowingExam)
    }

    private var mainHeader: some View {
        GeometryReader { geo in
            let showsText = geo.size.width >= StudyTopBarMetrics.wideHeaderLabelMinWidth
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(pageTitle)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(pageSubtitle)
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Menu {
                    sortMenuContent
                } label: {
                    StudyHeaderMenuLabel(
                        title: "排序",
                        systemImage: StudyTopBarMetrics.sortSymbol,
                        showsText: showsText
                    )
                }
            }
            .padding(.horizontal, 20)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(height: 56)
        .background(.bar)
    }

    // MARK: - 列表

    @ViewBuilder
    private var examRows: some View {
        if exams.isEmpty {
            emptyRow
        } else {
            ForEach(exams) { exam in
                let selected = isWide && examPresenter.activeID == nil && isExamSelected(exam)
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

    @ViewBuilder
    private func examList(showsHeader: Bool) -> some View {
        List {
            if showsHeader {
                Section {
                    examRows
                } header: {
                    Text(listSectionTitle)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .textCase(nil)
                }
            } else {
                Section {
                    examRows
                }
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

    private func selectLevel(_ level: String) {
        selectedLevel = level
        // iPad 上切级别时先退出当前试卷详情，回到该级别的试卷列表。
        if examPresenter.activeID != nil {
            examPresenter.close()
        }
    }

    private func isExamSelected(_ exam: ExamIndexEntry) -> Bool {
        guard let active = examPresenter.activeID else { return false }
        if active == "overview:\(exam.id)" { return true }
        return active.hasPrefix("session:\(exam.id):")
    }

    private func examRow(_ exam: ExamIndexEntry, selected: Bool = false) -> some View {
        let examID = exam.examID ?? ""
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
                    Text("JLPT \(exam.tag ?? "")")
                    ExamAudioDownloadedBadge(examID: examID)
                    ExamPausedSessionBadge(examID: examID)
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

    @ViewBuilder
    private func sheetContent(for sheet: ExamSheet) -> some View {
        switch sheet {
        case .search:
            ExamPaperSearchView()
        case .stats:
            StatsView(initialScope: .exam)
        case .records:
            ExamRecordsView()
        case .wrongBook:
            WrongBookView(kind: .wrong)
        case .favoriteBook:
            WrongBookView(kind: .favorite)
        case .notes:
            NotesListView(scope: .exam)
        }
    }
}

// MARK: - 暂停考试状态徽标

/// 只订阅考试会话集合的小徽标：有暂停中的考试时在试卷列表显示图标 + 文案。
struct ExamPausedSessionBadge: View {
    let examID: String
    @State private var isPaused = false

    var body: some View {
        Group {
            if isPaused {
                HStack(spacing: 3) {
                    Image(systemName: "pause.circle.fill")
                    Text("考试暂停")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.brandAccent)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule(style: .continuous).fill(Color.brandAccent.opacity(0.12)))
                .accessibilityLabel("考试暂停中")
            }
        }
        .onAppear { refresh() }
        .onReceive(ExamSessionStore.shared.$sessions) { _ in refresh() }
    }

    private func refresh() {
        let value = !examID.isEmpty && ExamSessionStore.shared.session(for: examID) != nil
        if value != isPaused {
            isPaused = value
        }
    }
}

// MARK: - 听力下载状态叶子视图

/// 只跟随「下载集合」变化（不订阅 1% 进度）的小徽标：
/// 让真题列表不因批量预下载的进度刷新而整页重绘。
struct ExamAudioDownloadedBadge: View {
    let examID: String
    @State private var downloaded = false

    var body: some View {
        Group {
            if downloaded {
                Image(systemName: "checkmark.circle")
                    .foregroundColor(.doneGreen)
                    .accessibilityLabel("听力已下载")
            }
        }
        .onAppear { refresh() }
        .onReceive(ExamAudioCache.shared.$downloading) { _ in refresh() }
        .onReceive(ExamAudioCache.shared.$cachedBytes) { _ in refresh() }
    }

    private func refresh() {
        let value = !examID.isEmpty && ExamAudioCache.shared.hasLocal(examID)
        if value != downloaded { downloaded = value }
    }
}

/// 试卷信息页的听力状态文字（已下载 / 按需下载 / 暂无），同样只跟随下载集合变化。
struct ExamAudioAvailabilityText: View {
    let examID: String
    let hasAudio: Bool
    @State private var downloaded = false

    var body: some View {
        Text(hasAudio ? (downloaded ? "已下载" : "按需下载") : "暂无")
            .onAppear { refresh() }
            .onReceive(ExamAudioCache.shared.$downloading) { _ in refresh() }
            .onReceive(ExamAudioCache.shared.$cachedBytes) { _ in refresh() }
    }

    private func refresh() {
        let value = !examID.isEmpty && ExamAudioCache.shared.hasLocal(examID)
        if value != downloaded { downloaded = value }
    }
}
