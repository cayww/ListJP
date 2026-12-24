import SwiftUI

/// 错题本：仅收录真题题目，并保存题干、选项、答案与所属材料上下文，离线即可复习。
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
                            WrongBookEntryCard(entry: entry) {
                                store.removeWrongBook(id: entry.id)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    store.removeWrongBook(id: entry.id)
                                } label: {
                                    Label("移除", systemImage: "trash")
                                }
                            }
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                            .listRowBackground(Color.clear)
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

// MARK: - 错题卡片（带上下文，默认展示题干，材料 / 选项 / 解析按需展开）

private struct WrongBookEntryCard: View {
    let entry: WrongBookEntry
    let onRemove: () -> Void

    @State private var showMaterial = false
    @State private var showTranslation = false
    @State private var showOptions = false
    @State private var showAnalysis = false

    private var hasMaterial: Bool { !(entry.material ?? "").isEmpty }
    private var hasOptions: Bool { !(entry.options ?? []).isEmpty }
    private var hasAnalysis: Bool { !(entry.analysis ?? "").isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 元信息：安静的小字，不用彩色胶囊。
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

            if let title = entry.examTitle, !title.isEmpty {
                Text(title)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            if let section = entry.sectionTitle, !section.isEmpty {
                Text(section)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let stem = entry.stem, !stem.isEmpty {
                Text(examAttributedText(entry.stemMarkup ?? stem, singleLine: true))
                    .font(.system(size: 16))
                    .lineSpacing(4)
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if hasMaterial {
                disclosure("查看材料", collapsedLabel: "收起材料", expanded: showMaterial) {
                    withAnimation(.easeInOut(duration: 0.2)) { showMaterial.toggle() }
                }
                if showMaterial, let material = entry.material {
                    Text(material)
                        .font(.system(size: 15))
                        .lineSpacing(4)
                        .foregroundColor(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.softFill))
                    if let tr = entry.materialTranslation, !tr.isEmpty {
                        disclosure("查看译文", collapsedLabel: "收起译文", expanded: showTranslation) {
                            withAnimation(.easeInOut(duration: 0.2)) { showTranslation.toggle() }
                        }
                        if showTranslation {
                            Text(tr)
                                .font(.system(size: 14))
                                .lineSpacing(4)
                                .foregroundColor(.secondary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            if hasOptions {
                disclosure("查看选项与答案", collapsedLabel: "收起选项", expanded: showOptions) {
                    withAnimation(.easeInOut(duration: 0.2)) { showOptions.toggle() }
                }
                if showOptions, let options = entry.options {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(options.indices, id: \.self) { idx in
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

            if hasAnalysis {
                disclosure("查看解析", collapsedLabel: "收起解析", expanded: showAnalysis) {
                    withAnimation(.easeInOut(duration: 0.2)) { showAnalysis.toggle() }
                }
                if showAnalysis, let analysis = entry.analysis {
                    Text(analysis)
                        .font(.system(size: 14))
                        .lineSpacing(4)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack {
                Spacer(minLength: 0)
                Button {
                    onRemove()
                } label: {
                    Label("移除", systemImage: "bookmark.slash")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }

    private func disclosure(_ title: String, collapsedLabel: String, expanded: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(expanded ? collapsedLabel : title)
                    .font(.system(size: 14, weight: .medium))
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundColor(.secondary)
        }
        .buttonStyle(.plain)
    }
}
