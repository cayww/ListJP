import SwiftUI

/// 句子结构 / 长难句解析：输入或粘贴日语句子，交给已配置的 AI 拆解主干、修饰关系与关键语法。
/// 结果按句子缓存，避免重复消耗请求。
struct SentenceAnalysisView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var sentence: String
    @State private var reference: String
    @State private var result: String? = nil
    @State private var loading = false
    @State private var errorText: String? = nil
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
                    result = store.cachedAIExplanation(kind: .sentence, id: initial)
                }
            }
            .onChange(of: sentence) { _, _ in
                requestToken += 1
                loading = false
                result = nil
                errorText = nil
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func analyze(force: Bool) {
        guard !cacheKey.isEmpty, configured, !loading else { return }
        if !force, let cached = store.cachedAIExplanation(kind: .sentence, id: cacheKey) {
            result = cached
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
