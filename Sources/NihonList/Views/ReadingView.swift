import SwiftUI

/// 阅读精读：浏览本地已缓存试卷中的阅读文章，支持原文 / 译文对照、逐句结构分析与 AI 全文精读。
struct ReadingView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var levelFilter: String = "全部"

    private let levels = ["全部", "N5", "N4", "N3", "N2", "N1"]
    private var passages: [ReadingPassage] { SearchIndex.allReadingPassages() }

    private var filtered: [ReadingPassage] {
        let toks = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        return passages.filter { p in
            if levelFilter != "全部" && (p.examTag ?? "") != levelFilter { return false }
            guard !toks.isEmpty else { return true }
            let text = "\(p.title) \(p.body) \(p.translation) \(p.examTitle)".lowercased()
            return toks.allSatisfy { text.contains($0) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                            TextField("筛选阅读文章", text: $query)
                                .font(.system(size: 15))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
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
                                .frame(height: 34)
                                .background(Capsule(style: .continuous).fill(Color.card))
                        }
                    }
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

                if filtered.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "book.pages")
                            .font(.system(size: 30))
                            .foregroundColor(.secondary)
                        Text(passages.isEmpty ? "暂无已缓存的阅读文章" : "没有匹配的文章")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                        if passages.isEmpty {
                            Text("打开任意一套真题试卷后，阅读文章会缓存到本机，即可在这里精读。")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .listRowSeparator(.hidden)
                } else {
                    Section("\(filtered.count) 篇阅读文章") {
                        ForEach(filtered) { passage in
                            NavigationLink {
                                ReadingDetailView(passage: passage)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        if let tag = passage.examTag, !tag.isEmpty {
                                            Text(tag)
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(.brandAccent)
                                        }
                                        Text(passage.examTitle)
                                            .font(.system(size: 12))
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                    Text(passage.title)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    Text(String(passage.content.prefix(60)).replacingOccurrences(of: "\n", with: " "))
                                        .font(.system(size: 13))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .background(AppBackground())
            .navigationTitle("阅读精读")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }
}

private struct ReadingDetailView: View {
    @EnvironmentObject private var store: AppStore
    let passage: ReadingPassage

    @State private var showTranslation = false
    @State private var analysisSentence: String? = nil
    @State private var analysisReference: String? = nil
    @State private var aiOverview: String? = nil
    @State private var aiLoading = false
    @State private var aiError: String? = nil

    private var cacheKey: String { "reading:\(passage.id)" }
    private var configured: Bool { AIService.isConfigured(store.settings) }

    /// 按句号 / 换行切句，供逐句点选分析。
    private var sentences: [String] {
        let pattern = "[^。！？\\n]+[。！？]?|\\n+"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [passage.content] }
        let ns = passage.content as NSString
        return regex.matches(in: passage.content, range: NSRange(location: 0, length: ns.length))
            .compactMap { ns.substring(with: $0.range).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 4 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if let tag = passage.examTag, !tag.isEmpty {
                            Text("JLPT \(tag)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.brandAccent)
                        }
                        Text(passage.examTitle)
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                    Text(passage.title)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundColor(.primary)
                }

                HStack(spacing: 10) {
                    Button {
                        showTranslation.toggle()
                    } label: {
                        Label(showTranslation ? "隐藏译文" : "查看译文", systemImage: "text.justify")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.brandAccent)
                    .disabled(passage.translation.isEmpty)

                    Button {
                        analyzeFull()
                    } label: {
                        Label(aiLoading ? "精读中…" : (aiOverview == nil ? "AI 全文精读" : "重新精读"), systemImage: "sparkles")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.brandAccent)
                    .disabled(aiLoading || !configured)
                }

                if !configured {
                    Text("AI 全文精读需先在「设置 → AI 释义」中完成配置。")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }

                if let aiError {
                    Text("精读失败：\(aiError)")
                        .font(.system(size: 13))
                        .foregroundColor(.red)
                }

                if let aiOverview {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("精读笔记")
                            .font(.system(size: 14, weight: .semibold))
                        MarkdownContentView(source: aiOverview, baseSize: 14)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("原文 · 点句分析结构")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                    ForEach(Array(sentences.enumerated()), id: \.offset) { _, s in
                        Button {
                            analysisSentence = s
                            analysisReference = nil
                        } label: {
                            Text(s)
                                .font(.system(size: 16))
                                .foregroundColor(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))

                if showTranslation && !passage.translation.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("参考译文")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                        Text(passage.translation)
                            .font(.system(size: 15))
                            .foregroundColor(.primary)
                            .lineSpacing(4)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
                }
            }
            .padding(16)
        }
        .background(AppBackground())
        .navigationTitle("文章精读")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { aiOverview = store.cachedAIExplanation(kind: .sentence, id: cacheKey) }
        .sheet(isPresented: Binding(
            get: { analysisSentence != nil },
            set: { if !$0 { analysisSentence = nil } }
        )) {
            SentenceAnalysisView(initialSentence: analysisSentence, initialReference: analysisReference)
        }
    }

    private func analyzeFull() {
        guard configured, !aiLoading else { return }
        if let cached = store.cachedAIExplanation(kind: .sentence, id: cacheKey) {
            aiOverview = cached
            return
        }
        aiLoading = true
        aiError = nil
        let p = passage
        let settings = store.settings
        let key = cacheKey
        Task {
            do {
                let out = try await AIService.analyzeReading(p, settings: settings)
                store.saveAIExplanation(kind: .sentence, id: key, content: out)
                aiOverview = out
            } catch {
                aiError = error.localizedDescription
            }
            aiLoading = false
        }
    }
}
