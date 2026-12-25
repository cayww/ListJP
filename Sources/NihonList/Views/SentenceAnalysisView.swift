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
    @State private var showClearHistory = false
    /// 请求令牌：换句子或重新发起时递增，避免旧请求回写覆盖新结果。
    @State private var requestToken = 0

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 HH:mm"
        return f
    }()

    init(initialSentence: String? = nil, initialReference: String? = nil) {
        _sentence = State(initialValue: initialSentence ?? "")
        _reference = State(initialValue: initialReference ?? "")
    }

    private var cacheKey: String {
        sentence.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var configured: Bool { AIService.isConfigured(store.settings) }

    var body: some View {
        let history = store.sentenceAnalyses()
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

                    if !history.isEmpty {
                        historySection(history)
                    }
                }
                .padding(16)
            }
            .background(AppBackground())
            .navigationTitle("句子结构")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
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
            .alert("清空历史记录", isPresented: $showClearHistory) {
                Button("清空", role: .destructive) {
                    store.clearSentenceAnalyses()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将删除全部句子结构解析历史记录，无法恢复。")
            }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: - 历史记录

    private func historySection(_ history: [SentenceAnalysisRecord]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("历史记录")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                Text("\(history.count)")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
                Spacer(minLength: 8)
                Button("清空") {
                    showClearHistory = true
                }
                .font(.system(size: 13))
                .foregroundColor(.brandAccent)
            }
            VStack(spacing: 0) {
                ForEach(Array(history.enumerated()), id: \.element.id) { index, record in
                    if index > 0 {
                        Divider()
                    }
                    historyRow(record)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
        }
    }

    private func historyRow(_ record: SentenceAnalysisRecord) -> some View {
        let isCurrent = record.sentence == cacheKey && result == record.result
        return HStack(alignment: .top, spacing: 8) {
            Button {
                selectHistory(record)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(record.sentence)
                        .font(.system(size: 15))
                        .foregroundColor(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Text(Self.dateFormatter.string(from: record.updatedAt))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                        if !record.reference.isEmpty {
                            Text("含参考译文")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        if isCurrent {
                            Text("当前")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.brandAccent)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                store.deleteSentenceAnalysis(sentence: record.sentence)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundColor(Color.secondary.opacity(0.55))
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("删除这条记录")
        }
        .padding(.vertical, 8)
    }

    private func selectHistory(_ record: SentenceAnalysisRecord) {
        requestToken += 1
        loading = false
        errorText = nil
        reference = record.reference
        if sentence != record.sentence {
            // 赋值后 onChange 会从历史记录 / 缓存同步 result。
            sentence = record.sentence
        }
        result = record.result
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
