import SwiftUI

/// 试卷搜索：仅在真题试卷中按年份、月份或级别检索，点结果打开对应试卷。
/// 没输入关键词时不列出全部试卷；输入带防抖，匹配很多时只渲染前若干套。
struct ExamPaperSearchView: View {
    @EnvironmentObject private var presenter: ExamDetailPresenter
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }
    @State private var query = ""
    @State private var settledQuery = ""
    @State private var showSearch = true
    @State private var levelFilter = "全部"
    @State private var snapshot = ExamPaperSearchView.emptySnapshot

    private let levels = ["全部", "N5", "N4", "N3", "N2", "N1"]

    private static let maxVisible = 60

    private struct ExamRow {
        let exam: ExamIndexEntry
        let text: String
    }

    /// 预计算的小写检索串，避免每次按键都重新拼接标题、级别与编号。
    private static let rows: [ExamRow] = ExamStore.shared.allExams.map { exam in
        ExamRow(
            exam: exam,
            text: SearchTextNormalizer.normalize("\(exam.title) \(exam.tag ?? "") \(exam.examID ?? "")")
        )
    }

    private struct Snapshot {
        let countText: String
        let groups: [(level: String, items: [ExamIndexEntry])]
        let isTruncated: Bool
        let isEmptyQuery: Bool
    }

    private static let emptySnapshot = Snapshot(
        countText: "输入关键词搜索",
        groups: [],
        isTruncated: false,
        isEmptyQuery: true
    )

    private func makeSnapshot(query: String) -> Snapshot {
        let tokens = SearchIndex.tokens(from: query)
        guard !tokens.isEmpty else { return Self.emptySnapshot }

        let scoped = Self.rows.filter { row in
            if levelFilter != "全部", row.exam.tag != levelFilter { return false }
            return tokens.allSatisfy { row.text.contains($0) }
        }
        let total = scoped.count
        let shown = scoped.prefix(Self.maxVisible)
        var buckets: [String: [ExamIndexEntry]] = [:]
        for row in shown {
            buckets[row.exam.tag ?? "", default: []].append(row.exam)
        }
        let groups: [(level: String, items: [ExamIndexEntry])] = ExamStore.levels.compactMap { level in
            guard let items = buckets[level], !items.isEmpty else { return nil }
            return (level, items)
        }
        let countText = total > shown.count
            ? "找到 \(total) 套试卷 · 显示前 \(Self.maxVisible) 套"
            : "找到 \(total) 套试卷"
        return Snapshot(
            countText: countText,
            groups: groups,
            isTruncated: total > shown.count,
            isEmptyQuery: false
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header(snapshot)
                List {
                    if snapshot.groups.isEmpty {
                        Section {
                            VStack(spacing: 10) {
                                Image(systemName: "text.magnifyingglass")
                                    .font(.system(size: 32))
                                    .foregroundColor(.secondary)
                                Text(emptyMessage)
                                    .font(.system(size: 15))
                                    .foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                            .listRowSeparator(.hidden)
                        }
                    } else {
                        ForEach(snapshot.groups, id: \.level) { group in
                            Section("\(group.level) · \(group.items.count) 套") {
                                ForEach(group.items) { exam in
                                    Button {
                                        open(exam)
                                    } label: {
                                        row(exam)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if snapshot.isTruncated {
                            Section {
                                Text("匹配结果较多，仅显示前 \(Self.maxVisible) 套，输入更具体的关键词可缩小范围。")
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                                    .listRowSeparator(.hidden)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollDismissesKeyboard(.interactively)
            }
            .background(AppBackground())
            .navigationTitle("搜索试卷")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onDebouncedSearch(query) { value in
                settledQuery = value
                snapshot = makeSnapshot(query: value)
            }
            .task(id: levelFilter) {
                snapshot = makeSnapshot(query: settledQuery)
            }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: - Header

    private func header(_ snapshot: Snapshot) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                levelMenu
                Text(snapshot.countText)
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                Button {
                    withAnimation(motionAllowed ? MotionSpec.quick : nil) {
                        showSearch.toggle()
                        if !showSearch { query = "" }
                    }
                } label: {
                    Image(systemName: showSearch ? "xmark" : "magnifyingglass")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(.primary)
                        .frame(width: 36, height: 38)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(showSearch ? "关闭搜索" : "搜索试卷")
            }
            if showSearch {
                searchField
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 8)
    }

    private var levelMenu: some View {
        Menu {
            ForEach(levels, id: \.self) { lv in
                Button {
                    levelFilter = lv
                } label: {
                    HStack {
                        Text(lv)
                        if levelFilter == lv { Image(systemName: "checkmark") }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(levelFilter)
                    .font(.system(size: 16, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .foregroundColor(.primary)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Capsule(style: .continuous).fill(Color.card))
        }
        .accessibilityLabel("按级别筛选：\(levelFilter)")
    }

    private var searchField: some View {
        SearchField(placeholder: "搜索试卷：年份、月份或级别", text: $query)
    }

    private var emptyMessage: String {
        if !showSearch { return "点击右上角放大镜搜索试卷" }
        if snapshot.isEmptyQuery { return "输入关键词搜索试卷" }
        return "没有匹配的试卷"
    }

    private func row(_ exam: ExamIndexEntry) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(exam.title)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Text("JLPT \(exam.tag ?? "")")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color.secondary.opacity(0.5))
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private func open(_ exam: ExamIndexEntry) {
        dismiss()
        presenter.openOverview(exam)
    }
}