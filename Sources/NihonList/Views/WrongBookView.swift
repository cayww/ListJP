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
                    VStack(spacing: 10) {
                        Image(systemName: "bookmark.slash")
                            .font(.system(size: 30))
                            .foregroundColor(.secondary)
                        Text("错题本还是空的")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.primary)
                        Text("真题练习 / 考试答错时会自动收录，并带上题干、选项、答案与所属阅读材料。")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .listRowSeparator(.hidden)
                } else {
                    Section("\(entries.count) 道真题错题") {
                        ForEach(entries) { entry in
                            entryRow(entry)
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

    private func entryRow(_ entry: WrongBookEntry) -> some View {
        WrongBookEntryCard(entry: entry) {
            store.removeWrongBook(id: entry.id)
        }
    }
}

// MARK: - 错题卡片（带上下文，默认展示题干与答案，材料/解析可展开）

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
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if let tag = entry.examTag, !tag.isEmpty {
                    Text("JLPT \(tag)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.brandAccent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule(style: .continuous).fill(Color.brandAccent.opacity(0.12)))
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
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let stem = entry.stem, !stem.isEmpty {
                Text(examAttributedText(entry.stemMarkup ?? stem, singleLine: true))
                    .font(.system(size: 16))
                    .lineSpacing(3)
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if hasMaterial {
                Button(showMaterial ? "收起材料" : "查看材料（阅读 / 听力原文）") {
                    withAnimation(.easeInOut(duration: 0.2)) { showMaterial.toggle() }
                }
                .font(.system(size: 14))
                .foregroundColor(.brandAccent)
                .buttonStyle(.plain)
                if showMaterial, let material = entry.material {
                    Text(material)
                        .font(.system(size: 15))
                        .lineSpacing(4)
                        .foregroundColor(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.softFill))
                    if let tr = entry.materialTranslation, !tr.isEmpty {
                        Button(showTranslation ? "收起译文" : "查看译文") {
                            withAnimation(.easeInOut(duration: 0.2)) { showTranslation.toggle() }
                        }
                        .font(.system(size: 14))
                        .foregroundColor(.brandAccent)
                        .buttonStyle(.plain)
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
                Button(showOptions ? "收起选项" : "查看选项与答案") {
                    withAnimation(.easeInOut(duration: 0.2)) { showOptions.toggle() }
                }
                .font(.system(size: 14))
                .foregroundColor(.brandAccent)
                .buttonStyle(.plain)
                if showOptions, let options = entry.options {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(options.indices, id: \.self) { idx in
                            let isCorrect = idx == entry.correctIndex
                            let isSelectedWrong = idx == entry.selectedIndex && !isCorrect
                            HStack(alignment: .top, spacing: 8) {
                                Text("\(idx + 1)")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.secondary)
                                    .frame(width: 14, alignment: .leading)
                                let markupSource = entry.optionsMarkup ?? options
                                let markup = idx < markupSource.count ? markupSource[idx] : options[idx]
                                Text(options[idx].isEmpty ? AttributedString("—") : examAttributedText(markup, singleLine: true))
                                    .font(.system(size: 15))
                                    .foregroundColor(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                if isCorrect {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(Color.doneGreen)
                                } else if isSelectedWrong {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(Color.brandAccent)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isCorrect ? Color.doneGreen.opacity(0.14) : (isSelectedWrong ? Color.brandAccent.opacity(0.12) : Color.softFill)))
                        }
                    }
                }
            }

            if hasAnalysis {
                Button(showAnalysis ? "收起解析" : "查看解析") {
                    withAnimation(.easeInOut(duration: 0.2)) { showAnalysis.toggle() }
                }
                .font(.system(size: 14))
                .foregroundColor(.brandAccent)
                .buttonStyle(.plain)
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
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }
}
