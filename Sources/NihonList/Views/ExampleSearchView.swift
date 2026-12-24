import SwiftUI

/// 例句搜索：在词库例句与语法例句中按日文 / 中文 / 读音关键词检索。
struct ExampleSearchView: View {
    @State private var query = ""
    @State private var sourceFilter: String = "全部"
    @State private var analysisTarget: ExampleHit? = nil

    private let sources = ["全部", "单词", "语法"]

    private var results: [ExampleHit] {
        guard !SearchIndex.tokens(from: query).isEmpty else { return [] }
        let hits = SearchIndex.searchExamples(query, limit: 300)
        if sourceFilter == "全部" { return hits }
        return hits.filter { $0.source == sourceFilter }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                        TextField("搜例句：日文、中文或读音", text: $query)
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
                        ForEach(sources, id: \.self) { s in
                            Button {
                                sourceFilter = s
                            } label: {
                                HStack {
                                    Text(s)
                                    if sourceFilter == s { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    } label: {
                        Text(sourceFilter)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.brandAccent)
                            .padding(.horizontal, 10)
                            .frame(height: 36)
                            .background(Capsule(style: .continuous).fill(Color.card))
                    }
                }
                HStack {
                    Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                         ? "本地收录 \(SearchIndex.allExamples().count) 条例句"
                         : "找到 \(results.count) 条例句")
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
                        Image(systemName: "text.quote")
                            .font(.system(size: 30))
                            .foregroundColor(.secondary)
                        Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                             ? "输入关键词搜索例句"
                             : "没有匹配的例句")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(results) { hit in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text(hit.source)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.brandAccent)
                                Text(hit.title)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text(hit.level)
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary)
                            }
                            Text(hit.jp)
                                .font(.system(size: 15))
                                .foregroundColor(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                            if !hit.zh.isEmpty {
                                Text(hit.zh)
                                    .font(.system(size: 14))
                                    .foregroundColor(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let r = hit.reading, !r.isEmpty {
                                Text(r)
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if !hit.jp.isEmpty {
                                Button {
                                    analysisTarget = hit
                                } label: {
                                    Label("分析句子结构", systemImage: "text.book.closed")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(.brandAccent)
                                }
                                .buttonStyle(.plain)
                                .padding(.top, 2)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollDismissesKeyboard(.interactively)
        }
        .sheet(item: $analysisTarget) { hit in
            SentenceAnalysisView(initialSentence: hit.jp, initialReference: hit.zh)
        }
    }
}
