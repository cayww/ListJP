import SwiftUI

/// 例句搜索：在词库例句与语法例句中按日文 / 中文 / 读音关键词检索。
struct ExampleSearchView: View {
    @ObservedObject private var indexStore = SearchIndexStore.shared
    @State private var query = ""
    @State private var sourceFilter: String = "全部"
    @State private var analysisTarget: ExampleHit? = nil

    private let sources = ["全部", "单词", "语法"]

    var body: some View {
        let all = indexStore.examples
        let loaded = indexStore.examplesLoaded
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let results = SearchIndex.filterExamples(
            query,
            in: all,
            source: sourceFilter == "全部" ? nil : sourceFilter,
            limit: 300
        )

        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    SearchField(placeholder: "搜例句：日文、中文或读音", text: $query)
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
                    Text(trimmed.isEmpty
                         ? (loaded ? "本地收录 \(all.count) 条例句" : "正在整理例句…")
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
                if !loaded {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("正在整理本地例句")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .listRowSeparator(.hidden)
                } else if results.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "text.quote")
                            .font(.system(size: 30))
                            .foregroundColor(.secondary)
                        Text(trimmed.isEmpty ? "输入关键词搜索例句" : "没有匹配的例句")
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
        .task { await indexStore.loadExamples() }
        .sheet(item: $analysisTarget) { hit in
            SentenceAnalysisView(initialSentence: hit.jp, initialReference: hit.zh)
        }
    }
}
