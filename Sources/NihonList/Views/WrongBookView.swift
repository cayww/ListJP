import SwiftUI

/// 错题本：列表只呈现题干摘要，点进详情查看材料、选项、解析与 AI 解析。
/// 避免在 List 行内动态展开长内容导致的行高硬切与界面错乱。
struct WrongBookView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    private var entries: [WrongBookEntry] { store.wrongBookEntries() }

    var body: some View {
        NavigationStack {
            List {
                if entries.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "bookmark")
                            .font(.system(size: 28))
                            .foregroundColor(.secondary)
                        Text("还没有错题")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.primary)
                        Text("真题练习或考试答错后会自动收录，题干、选项与所属材料一并保存。")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .listRowSeparator(.hidden)
                } else {
                    Section("\(entries.count) 道真题错题") {
                        ForEach(entries) { entry in
                            NavigationLink {
                                WrongBookDetailView(entry: entry)
                            } label: {
                                WrongBookRow(entry: entry)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    store.removeWrongBook(id: entry.id)
                                } label: {
                                    Label("移除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .background(AppBackground())
            .navigationTitle("错题本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Label("返回", systemImage: "chevron.left")
                            .font(.system(size: 15))
                    }
                }
            }
        }
    }
}

// MARK: - 列表行：题干摘要

private struct WrongBookRow: View {
    let entry: WrongBookEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let tag = entry.examTag, !tag.isEmpty {
                    Text("JLPT \(tag)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.brandAccent)
                }
                if let category = entry.categoryTitle, !category.isEmpty {
                    Text(category)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                if let num = entry.questionNumber {
                    Text("第 \(num) 题")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
                Text(entry.source)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            if let stem = entry.stem, !stem.isEmpty {
                Text(examAttributedText(entry.stemMarkup ?? stem, singleLine: true))
                    .font(.system(size: 16))
                    .lineSpacing(4)
                    .foregroundColor(.primary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let title = entry.examTitle, !title.isEmpty {
                Text(title)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - 错题详情：完整上下文与 AI 解析

private struct WrongBookDetailView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let entry: WrongBookEntry

    @State private var showMaterial = false
    @State private var showAI = false
    @State private var aiText: String?
    @State private var aiError: String?
    @State private var aiLoading = false
    @State private var showRemoveConfirm = false

    private var hasOptions: Bool { !(entry.options ?? []).isEmpty }
    private var hasAnalysis: Bool { !(entry.analysis ?? "").isEmpty }
    private var hasMaterial: Bool { !(entry.material ?? "").isEmpty }
    private var hasTranslation: Bool { !(entry.materialTranslation ?? "").isEmpty }
    /// 与练习 / 考试共用同一缓存键，三处 AI 解析结果互通。
    private var aiCacheID: String {
        "\(entry.examID ?? entry.examKey ?? ""):\(entry.questionID ?? "")"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                stemBlock
                if hasMaterial || hasTranslation {
                    materialBlock
                }
                if hasOptions {
                    optionsBlock
                }
                if hasAnalysis {
                    analysisBlock
                }
                aiSection
                removeButton
            }
            .padding(16)
        }
        .background(AppBackground())
        .navigationTitle("错题详情")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if aiText == nil {
                aiText = store.cachedAIExplanation(kind: .examQuestion, id: aiCacheID)
            }
        }
        .alert("移除错题", isPresented: $showRemoveConfirm) {
            Button("移除", role: .destructive) {
                store.removeWrongBook(id: entry.id)
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("移除后不再显示在这本错题本里。")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let tag = entry.examTag, !tag.isEmpty {
                    Text("JLPT \(tag)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.brandAccent)
                }
                if let category = entry.categoryTitle, !category.isEmpty {
                    Text(category)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                if let num = entry.questionNumber {
                    Text("第 \(num) 题")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
                Text(entry.source)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            }
            if let title = entry.examTitle, !title.isEmpty {
                Text(title)
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
            }
            if let section = entry.sectionTitle, !section.isEmpty {
                Text(section)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var stemBlock: some View {
        card {
            if let stem = entry.stem, !stem.isEmpty {
                Text(examAttributedText(entry.stemMarkup ?? stem, singleLine: true))
                    .font(.system(size: 17))
                    .lineSpacing(6)
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 材料 / 译文用系统原生 DisclosureGroup，动画平滑且不触发 List 行高硬切。
    private var materialBlock: some View {
        card {
            DisclosureGroup(isExpanded: $showMaterial) {
                if hasMaterial, let material = entry.material {
                    Text(material)
                        .font(.system(size: 15))
                        .lineSpacing(6)
                        .foregroundColor(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 12)
                }
                if hasTranslation, let tr = entry.materialTranslation {
                    Text("译文")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                        .padding(.top, 12)
                    Text(tr)
                        .font(.system(size: 14))
                        .lineSpacing(6)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }
            } label: {
                Text("材料与译文")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.primary)
            }
            .tint(.secondary)
        }
    }

    private var optionsBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("选项与答案")
            VStack(alignment: .leading, spacing: 8) {
                ForEach((entry.options ?? []).indices, id: \.self) { idx in
                    let options = entry.options ?? []
                    let isCorrect = idx == entry.correctIndex
                    let isSelectedWrong = idx == entry.selectedIndex && !isCorrect
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(idx + 1)")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.secondary)
                            .frame(width: 16, alignment: .leading)
                        let markupSource = entry.optionsMarkup ?? options
                        let markup = idx < markupSource.count ? markupSource[idx] : options[idx]
                        Text(options[idx].isEmpty ? AttributedString("—") : examAttributedText(markup, singleLine: true))
                            .font(.system(size: 15))
                            .foregroundColor(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if isCorrect {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.doneGreen)
                        } else if isSelectedWrong {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.brandAccent)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isCorrect ? Color.doneGreen.opacity(0.12) : (isSelectedWrong ? Color.brandAccent.opacity(0.10) : Color.softFill)))
                }
            }
        }
    }

    private var analysisBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("解析")
            if let analysis = entry.analysis {
                card {
                    Text(analysis)
                        .font(.system(size: 15))
                        .lineSpacing(6)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// AI 解析默认收起，展开后读取缓存或生成；结果与练习 / 考试共用缓存。
    private var aiSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("AI 解析")
            card {
                if !AIService.isConfigured(store.settings) {
                    NavigationLink {
                        AISettingsView()
                    } label: {
                        Label("配置 AI 释义", systemImage: "key")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                    }
                } else {
                    DisclosureGroup(isExpanded: $showAI) {
                        if let aiText {
                            VStack(alignment: .leading, spacing: 8) {
                                MarkdownContentView(source: aiText)
                                    .textSelection(.enabled)
                                Text("AI 生成，仅供参考")
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                            }
                            .padding(.top, 12)
                        }
                        if let aiError {
                            Text(aiError)
                                .font(.system(size: 14))
                                .foregroundColor(.red)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 8)
                        }
                        Button {
                            generateAIExplanation()
                        } label: {
                            HStack(spacing: 8) {
                                Text(aiText == nil ? "生成 AI 解析" : "重新生成")
                                    .font(.system(size: 14, weight: .medium))
                                Spacer(minLength: 8)
                                ZStack { if aiLoading { ProgressView().controlSize(.small) } }
                                    .frame(width: 18, height: 18)
                            }
                            .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                        .disabled(aiLoading)
                        .padding(.top, 12)
                    } label: {
                        Text(aiText == nil ? "展开并生成解析" : "查看已生成的解析")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.primary)
                    }
                    .tint(.secondary)
                }
            }
        }
    }

    private var removeButton: some View {
        Button {
            showRemoveConfirm = true
        } label: {
            Text("移除这道错题")
                .font(.system(size: 15))
                .foregroundColor(.brandAccent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.card))
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(.secondary)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }

    private func generateAIExplanation() {
        aiLoading = true
        aiError = nil
        let entry = self.entry
        let settings = store.settings
        let cacheID = self.aiCacheID
        Task {
            do {
                let result = try await AIService.explain(entry: entry, settings: settings)
                store.saveAIExplanation(kind: .examQuestion, id: cacheID, content: result)
                aiText = result
                aiLoading = false
            } catch {
                aiError = error.localizedDescription
                aiLoading = false
            }
        }
    }
}
