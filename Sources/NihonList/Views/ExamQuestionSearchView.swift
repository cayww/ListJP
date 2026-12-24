import SwiftUI

/// 真题题目搜索：对本地已缓存的试卷题干 / 选项 / 解析做全文检索。
/// 点结果可跳转到对应试卷详情并定位到该题。
struct ExamQuestionSearchView: View {
    @EnvironmentObject private var presenter: ExamDetailPresenter
    @State private var query = ""
    @State private var levelFilter: String = "全部"

    private let levels = ["全部", "N5", "N4", "N3", "N2", "N1"]

    private var results: [ExamQuestionHit] {
        guard !SearchIndex.tokens(from: query).isEmpty else { return [] }
        let hits = SearchIndex.searchExamQuestions(query, limit: 300)
        if levelFilter == "全部" { return hits }
        return hits.filter { ($0.examTag ?? "") == levelFilter }
    }

    private var cachedPaperCount: Int {
        Set(SearchIndex.allExamQuestions().map(\.examID)).count
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                        TextField("搜真题：题干、选项或解析", text: $query)
                            .font(.system(size: 16))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if !query.isEmpty {
                            Button { query = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.card))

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
                    Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                         ? "已缓存 \(cachedPaperCount) 套试卷 · \(SearchIndex.allExamQuestions().count) 道题"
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
                if results.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 30))
                            .foregroundColor(.secondary)
                        Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                             ? "输入关键词搜索真题题目"
                             : "没有匹配的题目")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                        if cachedPaperCount == 0 {
                            Text("真题试卷首次打开时会按需下载，下载后即可在此搜索。")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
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
                                    Text(examAttributedText(hit.stem, singleLine: false))
                                        .font(.system(size: 15))
                                        .foregroundColor(.primary)
                                        .lineLimit(3)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if !hit.analysis.isEmpty {
                                    Text("解析：\(examPlainText(hit.analysis).replacingOccurrences(of: "\n", with: " "))")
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
    }

    private func open(_ hit: ExamQuestionHit) {
        guard let exam = ExamStore.shared.allExams.first(where: { ($0.examID ?? "") == hit.examID }) else { return }
        presenter.openOverview(exam)
    }
}
