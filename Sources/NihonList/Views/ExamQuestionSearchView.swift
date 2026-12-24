import SwiftUI

/// 真题题目搜索：对本地已缓存的试卷题干 / 选项 / 解析做全文检索。
/// 点结果关闭搜索并打开对应试卷详情。
struct ExamQuestionSearchView: View {
    @EnvironmentObject private var presenter: ExamDetailPresenter
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var indexStore = SearchIndexStore.shared
    @State private var query = ""
    @State private var levelFilter: String = "全部"

    private let levels = ["全部", "N5", "N4", "N3", "N2", "N1"]

    var body: some View {
        let index = indexStore.examIndex
        let loaded = index != nil
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let results = SearchIndex.filterExamQuestions(
            query,
            in: index?.questions ?? [],
            level: levelFilter == "全部" ? nil : levelFilter,
            limit: 300
        )

        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    SearchField(placeholder: "搜真题：题干、选项或解析", text: $query)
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
                }
                HStack {
                    Text(trimmed.isEmpty
                         ? (loaded ? "已缓存 \(index?.cachedPaperCount ?? 0) 套试卷 · \(index?.questions.count ?? 0) 道题" : "正在读取已缓存试卷…")
                         : "找到 \(results.count) 道题目")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .padding(.bottom, 8)

            List {
                if !loaded {
                    VStack(spacing: 10) {
                        if indexStore.examIndexLoading {
                            ProgressView()
                            Text("正在检索本地已缓存试卷")
                                .font(.system(size: 14))
                                .foregroundColor(.secondary)
                        } else {
                            Image(systemName: "doc.text.magnifyingglass")
                                .font(.system(size: 30))
                                .foregroundColor(.secondary)
                            Text("暂无可检索的试卷")
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                            Text("真题试卷首次打开时会按需下载，下载后即可在此搜索。")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .listRowSeparator(.hidden)
                } else if results.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 30))
                            .foregroundColor(.secondary)
                        Text(trimmed.isEmpty ? "输入关键词搜索真题题目" : "没有匹配的题目")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(results) { hit in
                        Button {
                            open(hit)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    if let tag = hit.examTag, !tag.isEmpty {
                                        Text(tag)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(.brandAccent)
                                    }
                                    Text(hit.examTitle)
                                        .font(.system(size: 13))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                    Spacer(minLength: 8)
                                    Text("第 \(hit.questionNumber) 题")
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                }
                                if !hit.stem.isEmpty {
                                    Text(hit.stem)
                                        .font(.system(size: 15))
                                        .foregroundColor(.primary)
                                        .lineLimit(3)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if !hit.analysis.isEmpty {
                                    Text("解析：\(hit.analysis.replacingOccurrences(of: "\n", with: " "))")
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollDismissesKeyboard(.interactively)
        }
        .task(id: indexStore.examIndexVersion) {
            await indexStore.loadExamIndex()
        }
    }

    private func open(_ hit: ExamQuestionHit) {
        guard let exam = ExamStore.shared.allExams.first(where: { ($0.examID ?? "") == hit.examID }) else { return }
        // 先收起搜索 sheet，否则试卷详情会被盖在下面看不到
        dismiss()
        presenter.openOverview(exam)
    }
}
