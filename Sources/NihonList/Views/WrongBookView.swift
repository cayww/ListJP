import SwiftUI

/// 错题本：仅收录真题题目，并保存题干、选项、答案与所属材料上下文，离线即可复习。
struct WrongBookView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var showAddSheet = false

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
                        Text("真题练习 / 考试答错时会自动收录，并带上题干、选项、答案与所属阅读材料；也可点右上角手动添加。")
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
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .accessibilityLabel("添加错题")
                }
            }
            .sheet(isPresented: $showAddSheet) {
                WrongBookAddSheet()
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
                Text(stem)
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
                                Text(options[idx].isEmpty ? "—" : options[idx])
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

// MARK: - 手动添加真题错题

private struct WrongBookAddSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var examLevel = "N1"
    @State private var lastExamID: String?
    @StateObject private var loader = ExamPaperLoader()

    private let levels = ["N5", "N4", "N3", "N2", "N1"]
    private var exams: [ExamIndexEntry] { ExamStore.shared.exams(level: examLevel) }

    private var examQuestions: [(ExamQuestion, String)] {
        guard let paper = loader.paper else { return [] }
        var result: [(ExamQuestion, String)] = []
        for section in paper.outline {
            for item in section.items {
                if case .question(let q) = item {
                    result.append((q, paper.texts[q.id]?.lineTitle ?? ""))
                }
            }
        }
        return result
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("级别", selection: $examLevel) {
                    ForEach(levels, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                List {
                    ForEach(exams) { exam in
                        Button {
                            lastExamID = exam.examID
                            loader.load(exam: exam)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(exam.title)
                                    .font(.system(size: 16, weight: .semibold))
                                Text("JLPT \(exam.tag ?? "") · 点击展开题目")
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        if let paper = loader.paper, exam.examID == lastExamID {
                            ForEach(examQuestions, id: \.0.id) { q, stem in
                                let entry = WrongBookEntry.exam(
                                    exam: exam, question: q, paper: paper, selected: nil, source: "手动添加"
                                )
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("第 \(q.number) 题 · \(q.category.title)")
                                            .font(.system(size: 14, weight: .semibold))
                                        if !stem.isEmpty {
                                            Text(stem)
                                                .font(.system(size: 13))
                                                .foregroundColor(.secondary)
                                                .lineLimit(2)
                                        }
                                    }
                                    Spacer(minLength: 8)
                                    let added = store.isInWrongBook(entry.id)
                                    Button {
                                        store.addWrongBook(entry)
                                    } label: {
                                        Image(systemName: added ? "checkmark.circle.fill" : "plus.circle")
                                            .font(.system(size: 20))
                                            .foregroundColor(added ? Color.doneGreen : Color.brandAccent)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(added)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                    if loader.isLoading {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    } else if let err = loader.errorText {
                        Text(err).font(.system(size: 14)).foregroundColor(.red)
                    }
                }
                .listStyle(.insetGrouped)
            }
            .background(AppBackground())
            .navigationTitle("添加真题错题")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
