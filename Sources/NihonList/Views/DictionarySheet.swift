import SwiftUI

/// 长按单词行打开的「词典查询」：本地词条信息 + 例句 + AI 释义 + 已启用的在线词典。
struct DictionarySheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    let word: VocabWord
    /// 来自当前词单时传入，用于显示「掌握」图标并写入已掌握列表。
    var listIndex: Int? = nil

    @State private var showEditor = false
    @State private var showNote = false

    @State private var aiText: String?
    @State private var aiError: String?
    @State private var aiLoading = false

    /// 系统提供日语 TTS 语音时才显示例句朗读按钮。
    private var ttsAvailable: Bool { SpeechService.japaneseTTSAvailable }

    private func speakExample(_ sentence: Sentence) {
        SpeechService.shared.speakExample(
            rawText: sentence.j,
            fallbackSpeech: exampleSpeech(sentence),
            rate: Float(store.settings.speechRate)
        )
    }

    /// 例句朗读文本：优先用日文原句；纯汉字词条则取读音字段里的假名标注。
    private func exampleSpeech(_ sentence: Sentence) -> String? {
        if let text = GrammarSpeech.exampleText(sentence.j) { return text }
        guard let r = sentence.r else { return nil }
        let regex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]"#)
        let ns = r as NSString
        let matches = regex?.matches(in: r, range: NSRange(location: 0, length: ns.length)) ?? []
        let kana = matches.compactMap { match -> String? in
            guard match.numberOfRanges > 1 else { return nil }
            return ns.substring(with: match.range(at: 1))
        }.joined(separator: " ")
        return kana.isEmpty ? nil : kana
    }

    var body: some View {
        NavigationStack {
            List {
                localSections
                aiSection
                onlineDictionariesSection
            }
            .listStyle(.insetGrouped)
            .background(AppBackground())
            .navigationTitle("词典查询")
            .navigationBarTitleDisplayMode(.inline)
            .onDisappear {
                SpeechService.shared.stop()
            }
            .onAppear {
                if aiText == nil {
                    aiText = store.cachedAIExplanation(kind: .word, id: word.id)
                }
            }
            .sheet(isPresented: $showEditor) {
                MeaningEditor(word: word)
            }
            .sheet(isPresented: $showNote) {
                NoteEditorView(
                    noteKey: "word:\(word.id)",
                    title: word.w,
                    subtitle: word.m,
                    initialText: store.note(for: "word:\(word.id)"),
                    initialInkData: store.noteInk(for: "word:\(word.id)")
                )
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showNote = true
                    } label: {
                        Image(systemName: store.hasNote(for: "word:\(word.id)") ? "note.text.badge.plus" : "note.text")
                    }
                    .accessibilityLabel("笔记")

                    Button {
                        showEditor = true
                    } label: {
                        Image(systemName: "pencil")
                    }
                    .accessibilityLabel("编辑释义")

                    Button {
                        withAnimation(motionAllowed ? MotionSpec.state : nil) {
                            if store.isStarred(word.id) {
                                store.unstar(word)
                            } else {
                                store.star(word)
                            }
                        }
                        ToolHaptic.tap()
                    } label: {
                        Image(systemName: store.isStarred(word.id) ? "character.book.closed.fill" : "character.book.closed")
                            .foregroundColor(store.isStarred(word.id) ? .orange : .primary)
                            .contentTransition(motionAllowed ? .symbolEffect(.replace) : .identity)
                    }
                    .accessibilityLabel(store.isStarred(word.id) ? "移出生词本" : "加入生词本")

                    if let listIndex = masteryListIndex {
                        Button {
                            withAnimation(motionAllowed ? MotionSpec.state : nil) {
                                if isKnown {
                                    store.restoreKnown(wordID: word.id, listIndex: listIndex)
                                } else {
                                    store.markKnown(wordID: word.id, listIndex: listIndex)
                                }
                            }
                            ToolHaptic.success()
                        } label: {
                            Image(systemName: isKnown ? "checkmark.circle.fill" : "checkmark.circle")
                                .foregroundColor(isKnown ? .doneGreen : .primary)
                                .contentTransition(motionAllowed ? .symbolEffect(.replace) : .identity)
                        }
                        .accessibilityLabel(isKnown ? "取消掌握" : "掌握")
                    }

                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private var masteryListIndex: Int? {
        listIndex ?? store.knownListIndex(for: word.id)
    }

    private var isKnown: Bool {
        guard let listIndex = masteryListIndex else { return false }
        return store.plan?.known[String(listIndex)]?.contains(word.id) ?? false
    }

    private var localSections: some View {
        Group {
            Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(word.w)
                                .font(.system(size: 30, weight: .semibold))
                            if let accent = word.a, !accent.isEmpty {
                                Text(accent)
                                    .font(.system(size: 14))
                                    .foregroundColor(.secondary)
                            }
                        }
                        if word.k != word.w {
                            Text(word.k)
                                .font(.system(size: 16))
                                .foregroundColor(.secondary)
                        }
                        HStack(spacing: 8) {
                            Button {
                                SpeechService.shared.speak(word: word, rate: store.settings.speechRate)
                            } label: {
                                Label("发音", systemImage: "speaker.wave.2.fill")
                                    .font(.system(size: 14, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            if let p = word.p, !p.isEmpty {
                                Text(p)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            if let f = word.f, !f.isEmpty {
                                Text(f)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            if let fr = word.fr {
                                Text("词频 #\(fr)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.top, 2)
                    }
                    .padding(.vertical, 4)
                }

                Section("中文释义") {
                    Text(store.meaning(for: word))
                        .font(.system(size: 16))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let note = word.n, !note.isEmpty {
                    Section("补充") {
                        Text(note)
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let tags = word.t, !tags.isEmpty {
                    Section("标签") {
                        Text(tags.joined(separator: " · "))
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                }

                if let sentences = word.s, !sentences.isEmpty {
                    Section("例句 / 关联词") {
                        ForEach(Array(sentences.enumerated()), id: \.offset) { _, sentence in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .center, spacing: 6) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                                            if let t = sentence.t, !t.isEmpty {
                                                Text(t == "関" ? "关联" : t)
                                                    .font(.system(size: 13, weight: .medium))
                                                    .foregroundColor(.secondary)
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 1)
                                                    .background(Capsule().fill(Color.softFill))
                                            }
                                            Text(sentence.j)
                                                .font(.system(size: 15))
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        if let r = sentence.r, !r.isEmpty, r != sentence.j {
                                            Text(r)
                                                .font(.system(size: 13))
                                                .foregroundColor(.secondary)
                                        }
                                        Text(sentence.z)
                                            .font(.system(size: 14))
                                            .foregroundColor(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 0)
                                    if ttsAvailable || ExampleAudioCache.shared.hasAudio(for: sentence.j) {
                                        Button {
                                            speakExample(sentence)
                                        } label: {
                                            Image(systemName: "speaker.wave.2.fill")
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundColor(.brandAccent)
                                                .frame(width: 32, height: 32)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("朗读例句")
                                    }
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
        }
    }

    private var aiSection: some View {
        Section("AI 释义") {
            if let aiText {
                VStack(alignment: .leading, spacing: 6) {
                    MarkdownContentView(source: aiText)
                        .textSelection(.enabled)
                    Text("AI 生成，仅供参考")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 2)
                .transition(appAnimationsEnabled ? .opacity : .identity)
            }
            if let aiError {
                Text(aiError)
                    .font(.system(size: 14))
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !AIService.isConfigured(store.settings) {
                NavigationLink {
                    AISettingsView()
                } label: {
                    Label("配置 AI 释义", systemImage: "key")
                }
            } else {
                Button {
                    generateAIExplanation()
                } label: {
                    HStack(spacing: 8) {
                        Text(aiText == nil ? "生成 AI 释义" : "重新生成")
                        Spacer(minLength: 8)
                        ZStack {
                            if aiLoading {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                        .frame(width: 18, height: 18)
                    }
                }
                .disabled(aiLoading)
            }
        }
    }

    private func generateAIExplanation() {
        aiLoading = true
        aiError = nil
        let word = self.word
        let meaning = store.meaning(for: word)
        let settings = store.settings
        Task {
            do {
                let result = try await AIService.explain(word: word, meaning: meaning, settings: settings)
                store.saveAIExplanation(kind: .word, id: word.id, content: result)
                withAnimation(motionAllowed ? MotionSpec.state : nil) {
                    aiText = result
                    aiLoading = false
                }
            } catch {
                aiError = error.localizedDescription
                aiLoading = false
            }
        }
    }

    private var onlineDictionariesSection: some View {
        let enabled = store.settings.dictionaries.filter { $0.enabled }
        return Section("在线词典") {
            if enabled.isEmpty {
                Text("未启用在线词典")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
            } else {
                ForEach(enabled) { dict in
                    NavigationLink {
                        OnlineDictionaryWebView(title: dict.name, url: url(for: dict))
                    } label: {
                        HStack {
                            Text(dict.name)
                            Spacer()
                            Image(systemName: "globe")
                                .foregroundColor(.brandBlue)
                        }
                    }
                }
            }
        }
    }

    private func url(for dict: OnlineDictionary) -> URL? {
        let encoded = word.w.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? word.w
        let link = dict.url.replacingOccurrences(of: "@word@", with: encoded)
        return URL(string: link)
    }
}
