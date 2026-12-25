import SwiftUI

/// 句子结构 / 长难句解析：输入或粘贴日语句子，交给已配置的 AI 拆解主干、修饰关系与关键语法。
/// 结果按句子缓存并保留历史记录，避免重复消耗请求，也可随时回看之前的解析。
struct SentenceAnalysisView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var sentence: String
    @State private var reference: String
    @State private var result: String? = nil
    @State private var loading = false
    @State private var errorText: String? = nil
    @State private var showHistory = false
    /// 请求令牌：换句子或重新发起时递增，避免旧请求回写覆盖新结果。
    @State private var requestToken = 0

    init(initialSentence: String? = nil, initialReference: String? = nil) {
        _sentence = State(initialValue: initialSentence ?? "")
        _reference = State(initialValue: initialReference ?? "")
    }

    private var cacheKey: String {
        sentence.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var configured: Bool { AIService.isConfigured(store.settings) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("日语句子")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                        TextEditor(text: $sentence)
                            .font(.system(size: 16))
                            .frame(minHeight: 96)
                            .padding(8)
                            .scrollContentBackground(.hidden)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.card))
                            .accessibilityLabel("日语句子")
                        Text("参考译文（可选）")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                        TextField("有中文译文时填入，帮助 AI 更准确判断", text: $reference)
                            .font(.system(size: 15))
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.card))
                    }

                    Button {
                        analyze(force: result != nil)
                    } label: {
                        HStack {
                            if loading { ProgressView().controlSize(.small) }
                            Text(loading ? "解析中…" : (result == nil ? "分析句子结构" : "重新分析"))
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.accentFill))
                        .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(loading || cacheKey.isEmpty || !configured)

                    if !configured {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("请先在「设置 → AI 释义」中配置接口、模型与 API Key 后使用。")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                            NavigationLink {
                                AISettingsView()
                            } label: {
                                Label("配置 AI 释义", systemImage: "key")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(.brandAccent)
                            }
                        }
                    }

                    if let errorText {
                        Text("解析失败：\(errorText)")
                            .font(.system(size: 14))
                            .foregroundColor(.red)
                    }

                    if let result {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("结构解析")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.primary)
                            MarkdownContentView(source: result)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
                    }
                }
                .padding(16)
            }
            .background(AppBackground())
            .navigationTitle("句法解析")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showHistory = true
                    } label: {
                        Label("历史记录", systemImage: "clock.arrow.circlepath")
                    }
                    .accessibilityLabel("历史记录")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                let initial = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
                if !initial.isEmpty, result == nil {
                    result = store.sentenceAnalysis(for: initial)?.result
                        ?? store.cachedAIExplanation(kind: .sentence, id: initial)
                }
            }
            .onChange(of: sentence) { _, newValue in
                requestToken += 1
                loading = false
                errorText = nil
                let key = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if key.isEmpty {
                    result = nil
                } else {
                    result = store.sentenceAnalysis(for: key)?.result
                        ?? store.cachedAIExplanation(kind: .sentence, id: key)
                }
            }
        }
        .sheet(isPresented: $showHistory) {
            SentenceHistoryView()
        }
        .presentationDragIndicator(.visible)
    }

    private func analyze(force: Bool) {
        guard !cacheKey.isEmpty, configured, !loading else { return }
        if !force, let cached = store.cachedAIExplanation(kind: .sentence, id: cacheKey) {
            result = cached
            store.saveSentenceAnalysis(sentence: cacheKey, reference: reference, result: cached)
            return
        }
        loading = true
        errorText = nil
        requestToken += 1
        let token = requestToken
        let text = cacheKey
        let ref = reference
        let settings = store.settings
        Task {
            do {
                let out = try await AIService.analyzeSentence(text, reference: ref, settings: settings)
                store.saveAIExplanation(kind: .sentence, id: text, content: out)
                store.saveSentenceAnalysis(sentence: text, reference: ref, result: out)
                guard token == requestToken else { return }
                result = out
            } catch {
                guard token == requestToken else { return }
                errorText = error.localizedDescription
            }
            if token == requestToken {
                loading = false
            }
        }
    }
}


// MARK: - 历史记录页

/// 句法解析历史：独立页面查看与搜索，详情只用于阅读，不会回填到解析页。
struct SentenceHistoryView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var settledQuery = ""
    @State private var showClearConfirm = false

    private var records: [SentenceAnalysisRecord] { store.sentenceAnalyses() }

    private var filtered: [SentenceAnalysisRecord] {
        let key = SearchTextNormalizer.normalize(settledQuery.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !key.isEmpty else { return records }
        return records.filter {
            SearchTextNormalizer.normalize($0.sentence).contains(key)
                || SearchTextNormalizer.normalize($0.reference).contains(key)
                || SearchTextNormalizer.normalize($0.result).contains(key)
        }
    }

    var body: some View {
        NavigationStack {
            content
                .background(AppBackground())
                .navigationTitle("句法解析历史")
                .navigationBarTitleDisplayMode(.inline)
                .searchable(
                    text: $query,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "搜索句子或译文"
                )
                .onDebouncedSearch(query) { settledQuery = $0 }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if !records.isEmpty {
                            Button("清空", role: .destructive) {
                                showClearConfirm = true
                            }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("完成") { dismiss() }
                    }
                }
                .alert("清空历史记录", isPresented: $showClearConfirm) {
                    Button("清空", role: .destructive) {
                        store.clearSentenceAnalyses()
                    }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("将删除全部句法解析历史记录，无法恢复。")
                }
        }
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var content: some View {
        if records.isEmpty {
            ContentUnavailableView(
                "还没有历史记录",
                systemImage: "clock.arrow.circlepath",
                description: Text("完成一次句法解析后，记录会保存在这里。")
            )
        } else if filtered.isEmpty {
            ContentUnavailableView.search(text: settledQuery)
        } else {
            List {
                ForEach(filtered) { record in
                    NavigationLink {
                        SentenceHistoryDetailView(record: record)
                    } label: {
                        historyRow(record)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            store.deleteSentenceAnalysis(sentence: record.sentence)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
    }

    private func historyRow(_ record: SentenceAnalysisRecord) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(record.sentence)
                .font(.system(size: 15))
                .foregroundColor(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text(SentenceHistoryDate.text(record.updatedAt))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                if !record.reference.isEmpty {
                    Text("含参考译文")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.vertical, 3)
    }
}

/// 单条解析记录详情：只读查看原句、参考译文与完整解析，不回填到解析输入框。
struct SentenceHistoryDetailView: View {
    let record: SentenceAnalysisRecord

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                detailCard(title: "原句") {
                    Text(record.sentence)
                        .font(.system(size: 16))
                        .foregroundColor(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !record.reference.isEmpty {
                    detailCard(title: "参考译文") {
                        Text(record.reference)
                            .font(.system(size: 15))
                            .foregroundColor(.primary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                detailCard(title: "结构解析") {
                    MarkdownContentView(source: record.result)
                }
                Text("更新于 \(SentenceHistoryDate.text(record.updatedAt))")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
        }
        .background(AppBackground())
        .navigationTitle("解析详情")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func detailCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.primary)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }
}

private enum SentenceHistoryDate {
    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 HH:mm"
        return f
    }()

    static func text(_ date: Date) -> String {
        formatter.string(from: date)
    }
}
