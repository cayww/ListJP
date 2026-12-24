import SwiftUI

/// 试卷搜索：仅在真题试卷中按年份、月份或级别检索，点结果打开对应试卷。
struct ExamPaperSearchView: View {
    @EnvironmentObject private var presenter: ExamDetailPresenter
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var levelFilter = "全部"

    private let levels = ["全部", "N5", "N4", "N3", "N2", "N1"]

    private var tokens: [String] {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
    }

    private var matched: [ExamIndexEntry] {
        ExamStore.shared.allExams.filter { exam in
            if levelFilter != "全部", exam.tag != levelFilter { return false }
            guard !tokens.isEmpty else { return true }
            let text = "\(exam.title) \(exam.tag ?? "") \(exam.examID ?? "")".lowercased()
            return tokens.allSatisfy { text.contains($0) }
        }
    }

    private var groups: [(level: String, items: [ExamIndexEntry])] {
        ExamStore.levels.compactMap { level in
            let items = matched.filter { $0.tag == level }
            return items.isEmpty ? nil : (level, items)
        }
    }

    var body: some View {
        let groups = self.groups
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        SearchField(placeholder: "搜索试卷：年份、月份或级别", text: $query)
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
                            Text(levelFilter)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(.brandAccent)
                                .padding(.horizontal, 10)
                                .frame(height: 36)
                                .background(Capsule(style: .continuous).fill(Color.card))
                        }
                        .accessibilityLabel("按级别筛选：\(levelFilter)")
                    }
                    HStack {
                        Text(tokens.isEmpty ? "共 \(matched.count) 套试卷" : "找到 \(matched.count) 套试卷")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 8)

                List {
                    if groups.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "doc.text.magnifyingglass")
                                .font(.system(size: 30))
                                .foregroundColor(.secondary)
                            Text("没有匹配的试卷")
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                        .listRowSeparator(.hidden)
                    } else {
                        ForEach(groups, id: \.level) { group in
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
                    }
                }
                .listStyle(.insetGrouped)
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("搜索试卷")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func row(_ exam: ExamIndexEntry) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(exam.title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Text("JLPT \(exam.tag ?? "") · 试卷")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Color.secondary.opacity(0.5))
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }

    private func open(_ exam: ExamIndexEntry) {
        dismiss()
        presenter.openOverview(exam)
    }
}
