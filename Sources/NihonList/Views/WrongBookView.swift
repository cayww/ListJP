import SwiftUI

/// 错题本：汇总真题（练习 / 考试）、单词与语法测试、拼词拼句答错的题目，支持手动增删与跳转复习。
struct WrongBookView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var filter: WrongBookKind? = nil
    @State private var selectedExam: ExamIndexEntry?
    @State private var detailWord: VocabWord?
    @State private var detailPoint: GrammarPoint?
    @State private var showAddSheet = false

    private var allEntries: [WrongBookEntry] { store.wrongBookEntries() }

    private var visibleEntries: [WrongBookEntry] {
        guard let filter else { return allEntries }
        return allEntries.filter { $0.kind == filter }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                filterBar
                List {
                    if visibleEntries.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "bookmark.slash")
                                .font(.system(size: 30))
                                .foregroundColor(.secondary)
                            Text(allEntries.isEmpty ? "错题本还是空的" : "该分类暂无错题")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundColor(.primary)
                            Text("考试交卷、真题练习答错，或单词/语法测试、拼词拼句答错时会自动收录；也可点右上角手动添加。")
                                .font(.system(size: 14))
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                        .listRowSeparator(.hidden)
                    } else {
                        ForEach(visibleEntries) { entry in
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
                .listStyle(.insetGrouped)
            }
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
            .sheet(item: $selectedExam) { exam in
                NavigationStack {
                    ExamDetailView(exam: exam)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("完成") { selectedExam = nil }
                            }
                        }
                }
                .interactiveDismissDisabled(true)
            }
            .sheet(item: $detailWord) { word in
                DictionarySheet(word: word)
            }
            .sheet(item: $detailPoint) { point in
                NavigationStack {
                    GrammarDetailView(point: point)
                }
            }
        }
    }

    private var filterBar: some View {
        let items: [(WrongBookKind?, String, Int)] = [
            (nil, "全部", allEntries.count),
            (.examQuestion, "真题", allEntries.filter { $0.kind == .examQuestion }.count),
            (.word, "单词", allEntries.filter { $0.kind == .word }.count),
            (.grammar, "语法", allEntries.filter { $0.kind == .grammar }.count),
        ]
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.1) { kind, title, count in
                    let active = filter == kind
                    Button {
                        filter = kind
                    } label: {
                        HStack(spacing: 5) {
                            Text(title)
                            Text("\(count)")
                                .font(.system(size: 12, weight: .medium))
                                .opacity(0.75)
                        }
                        .font(.system(size: 14, weight: active ? .semibold : .regular))
                        .foregroundColor(active ? .white : .primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule(style: .continuous).fill(active ? Color.accentFill : Color.softFill))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private func entryRow(_ entry: WrongBookEntry) -> some View {
        let title: String
        let subtitle: String?
        switch entry.kind {
        case .examQuestion:
            title = "\(entry.examTitle ?? "真题") · 第 \(entry.questionNumber ?? 0) 题"
            subtitle = entry.stem
        case .word:
            if let w = store.word(entry.wordID ?? "") {
                title = w.w
                subtitle = "\(w.k) · \(store.meaning(for: w))"
            } else {
                title = "已删除的单词"
                subtitle = nil
            }
        case .grammar:
            if let p = GrammarStore.shared.point(id: entry.grammarID ?? "") {
                title = p.pattern
                subtitle = p.displayMeaning
            } else {
                title = "已删除的语法"
                subtitle = nil
            }
        }
        return HStack(spacing: 10) {
            Button {
                open(entry)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(entry.kind.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.brandAccent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule(style: .continuous).fill(Color.brandAccent.opacity(0.12)))
                        Text(entry.source)
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                store.removeWrongBook(id: entry.id)
            } label: {
                Image(systemName: "bookmark.slash")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("移出错题本")
        }
        .padding(.vertical, 2)
    }

    private func open(_ entry: WrongBookEntry) {
        switch entry.kind {
        case .examQuestion:
            guard let exam = ExamStore.shared.allExams.first(where: {
                ($0.key == entry.examKey) || ($0.examID == entry.examID && !(entry.examID ?? "").isEmpty)
            }) else {
                store.toast = "未找到该试卷"
                return
            }
            selectedExam = exam
        case .word:
            guard let w = store.word(entry.wordID ?? "") else {
                store.toast = "未找到该单词"
                return
            }
            detailWord = w
        case .grammar:
            guard let p = GrammarStore.shared.point(id: entry.grammarID ?? "") else {
                store.toast = "未找到该语法"
                return
            }
            detailPoint = p
        }
    }
}

// MARK: - 手动添加错题

private struct WrongBookAddSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    private enum Tab: String, CaseIterable, Identifiable {
        case word, grammar, exam
        var id: String { rawValue }
        var title: String {
            switch self {
            case .word: return "单词"
            case .grammar: return "语法"
            case .exam: return "真题"
            }
        }
    }

    @State private var tab: Tab = .word
    @State private var query = ""
    @State private var examLevel = "N1"
    @StateObject private var loader = ExamPaperLoader()

    private let levels = ["N5", "N4", "N3", "N2", "N1"]

    private var tokens: [String] {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private var words: [VocabWord] {
        let all = VocabStore.shared.words
        guard !tokens.isEmpty else { return Array(all.prefix(50)) }
        return all.filter { w in
            let text = "\(w.w) \(w.k) \(w.m)".lowercased()
            return tokens.allSatisfy { text.contains($0) }
        }.prefix(50).map { $0 }
    }

    private var points: [GrammarPoint] {
        let all = GrammarStore.shared.allItemsAcrossLibraries
        guard !tokens.isEmpty else { return Array(all.prefix(50)) }
        return all.filter { p in
            let text = "\(p.pattern) \(p.displayMeaning)".lowercased()
            return tokens.allSatisfy { text.contains($0) }
        }.prefix(50).map { $0 }
    }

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
                Picker("类别", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                if tab == .exam {
                    Picker("级别", selection: $examLevel) {
                        ForEach(levels, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(.secondary)
                        TextField(tab == .word ? "搜索单词、假名或释义" : "搜索句型或含义", text: $query)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    .font(.system(size: 15))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.softFill))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }

                List {
                    switch tab {
                    case .word:
                        ForEach(words) { w in
                            addRow(title: w.w, subtitle: "\(w.k) · \(store.meaning(for: w))", added: store.isInWrongBook("word:\(w.id)")) {
                                store.addWrongBook(.word(id: w.id, source: "手动添加"))
                            }
                        }
                    case .grammar:
                        ForEach(points) { p in
                            addRow(title: p.pattern, subtitle: p.displayMeaning, added: store.isInWrongBook("grammar:\(p.id)")) {
                                store.addWrongBook(.grammar(id: p.id, source: "手动添加"))
                            }
                        }
                    case .exam:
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
                            if loader.paper != nil, exam.examID == lastExamID {
                                ForEach(examQuestions, id: \.0.id) { q, stem in
                                    let entry = WrongBookEntry.exam(exam: exam, question: q, stem: stem, source: "手动添加")
                                    addRow(title: "第 \(q.number) 题", subtitle: stem.isEmpty ? nil : stem, added: store.isInWrongBook(entry.id)) {
                                        store.addWrongBook(entry)
                                    }
                                }
                            }
                        }
                        if loader.isLoading {
                            HStack { Spacer(); ProgressView(); Spacer() }
                        } else if let err = loader.errorText {
                            Text(err).font(.system(size: 14)).foregroundColor(.red)
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
            .background(AppBackground())
            .navigationTitle("添加错题")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    @State private var lastExamID: String?

    private func addRow(title: String, subtitle: String?, added: Bool, onAdd: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            Button {
                onAdd()
            } label: {
                Image(systemName: added ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 20))
                    .foregroundColor(added ? Color.doneGreen : Color.brandAccent)
            }
            .buttonStyle(.plain)
            .disabled(added)
            .accessibilityLabel(added ? "已收录" : "加入错题本")
        }
        .padding(.vertical, 2)
    }
}
