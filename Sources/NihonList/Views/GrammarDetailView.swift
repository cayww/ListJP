import SwiftUI

/// 语法详情：含义、接续、说明、注意、例句与辨析。
struct GrammarDetailView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let point: GrammarPoint

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    @State private var expandedJP: Set<Int> = []
    @State private var aiText: String?
    @State private var aiError: String?
    @State private var aiLoading = false
    @State private var showNote = false

    private var state: GrammarState { store.grammarState(point.id) }

    /// 系统提供日语 TTS 语音时才显示朗读按钮；没有对应语音时不发音也不显示入口。
    private var ttsAvailable: Bool { SpeechService.japaneseTTSAvailable }

    private func speak(raw: String, speech: String) {
        SpeechService.shared.speakExample(
            rawText: raw,
            fallbackSpeech: speech,
            rate: Float(store.settings.speechRate)
        )
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 10) {
                        Text(point.pattern)
                            .font(.system(size: 26, weight: .bold))
                            .fixedSize(horizontal: false, vertical: true)
                        if ttsAvailable || ExampleAudioCache.shared.hasAudio(for: point.pattern),
                           let speech = GrammarSpeech.patternText(point.pattern) {
                            Button {
                                speak(raw: point.pattern, speech: speech)
                            } label: {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(.brandAccent)
                                    .frame(width: 34, height: 34)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("朗读句型")
                        }
                    }
                    HStack(spacing: 6) {
                        tag(point.level, color: .brandAccent)
                        if !point.category.isEmpty {
                            tag(point.category, color: .secondary)
                        }
                        if point.basis == "基准外" {
                            tag("基准外", color: .brandOrange)
                        }
                    }
                    if !point.displayMeaning.isEmpty {
                        Text(point.displayMeaning)
                            .font(.system(size: 17))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 4)
            }

            aiSection

            ForEach(Array(point.senses.enumerated()), id: \.offset) { index, sense in
                Section {
                    if !sense.meaning.isEmpty {
                        field("含义", sense.meaning, emphasized: true)
                    }
                    if !sense.jpMeaning.isEmpty {
                        field("日文释义", sense.jpMeaning)
                    }
                    if !sense.connection.isEmpty {
                        field("接续", sense.connection)
                    }
                    if !sense.explainCN.isEmpty {
                        field("说明", sense.explainCN)
                    }
                    if !sense.attentionCN.isEmpty {
                        field("注意", sense.attentionCN)
                    }
                    if !sense.explainJP.isEmpty || !sense.attentionJP.isEmpty {
                        DisclosureGroup("日文说明", isExpanded: Binding(
                            get: { expandedJP.contains(index) },
                            set: { isOn in
                                if isOn { expandedJP.insert(index) } else { expandedJP.remove(index) }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 8) {
                                if !sense.explainJP.isEmpty {
                                    Text(sense.explainJP)
                                        .font(.system(size: 15))
                                        .foregroundColor(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if !sense.attentionJP.isEmpty {
                                    Text(sense.attentionJP)
                                        .font(.system(size: 15))
                                        .foregroundColor(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                        }
                    }
                    if !sense.examples.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("例句")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(.secondary)
                            ForEach(Array(sense.examples.enumerated()), id: \.offset) { _, example in
                                HStack(alignment: .top, spacing: 8) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        GrammarHighlightedText(raw: example.jp)
                                            .font(.system(size: 16))
                                            .fixedSize(horizontal: false, vertical: true)
                                        if let reading = example.r, !reading.isEmpty, reading != example.jp {
                                            Text(reading)
                                                .font(.system(size: 13))
                                                .foregroundColor(.secondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        if !example.zh.isEmpty {
                                            Text(example.zh)
                                                .font(.system(size: 15))
                                                .foregroundColor(.secondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    if ttsAvailable || ExampleAudioCache.shared.hasAudio(for: example.jp),
                                       let speech = GrammarSpeech.exampleText(example.jp) {
                                        Button {
                                            speak(raw: example.jp, speech: speech)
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
                        }
                        .padding(.vertical, 2)
                    }
                } header: {
                    Text(point.senses.count > 1 ? "用法 \(index + 1)" : "用法")
                }
            }

            if !point.comparisons.isEmpty {
                Section("辨析") {
                    ForEach(Array(point.comparisons.enumerated()), id: \.offset) { _, comparison in
                        VStack(alignment: .leading, spacing: 4) {
                            if !comparison.names.isEmpty {
                                Text(comparison.names.joined(separator: " / "))
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(.brandAccent)
                            }
                            Text(comparison.text)
                                .font(.system(size: 15))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            if !point.similar.isEmpty {
                Section("近义 / 关联") {
                    Text(point.similar.joined(separator: "、"))
                        .font(.system(size: 15))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("语法详情")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            expandedJP = Set(point.senses.indices)
            if aiText == nil {
                aiText = store.cachedAIExplanation(kind: .grammar, id: point.id)
            }
        }
        .onDisappear {
            SpeechService.shared.stop()
        }
        .sheet(isPresented: $showNote) {
            NoteEditorView(
                noteKey: "grammar:\(point.id)",
                title: point.pattern,
                subtitle: point.displayMeaning,
                initialText: store.note(for: "grammar:\(point.id)"),
                initialInkData: store.noteInk(for: "grammar:\(point.id)")
            )
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    showNote = true
                } label: {
                    Image(systemName: store.hasNote(for: "grammar:\(point.id)") ? "note.text.badge.plus" : "note.text")
                }
                .accessibilityLabel("笔记")

                Button {
                    withAnimation(motionAllowed ? MotionSpec.state : nil) {
                        store.toggleGrammarStarred(point.id)
                    }
                    ToolHaptic.tap()
                } label: {
                    Image(systemName: state.starred ? "text.book.closed.fill" : "text.book.closed")
                        .foregroundColor(state.starred ? .brandAccent : .primary)
                        .contentTransition(motionAllowed ? .symbolEffect(.replace) : .identity)
                }
                .accessibilityLabel(state.starred ? "移出语法本" : "加入语法本")

                Button {
                    let wasMastered = state.mastered
                    withAnimation(motionAllowed ? MotionSpec.state : nil) {
                        store.toggleGrammarMastered(point.id)
                    }
                    ToolHaptic.success()
                    store.toast = wasMastered ? "已取消掌握" : "已标记为掌握"
                } label: {
                    Image(systemName: state.mastered ? "checkmark.circle.fill" : "checkmark.circle")
                        .foregroundColor(state.mastered ? .doneGreen : .primary)
                        .contentTransition(motionAllowed ? .symbolEffect(.replace) : .identity)
                }
                .accessibilityLabel(state.mastered ? "取消掌握" : "掌握")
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
        let point = self.point
        let settings = store.settings
        Task {
            do {
                let result = try await AIService.explain(grammar: point, settings: settings)
                store.saveAIExplanation(kind: .grammar, id: point.id, content: result)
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

    private func tag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    private func field(_ title: String, _ content: String, emphasized: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.secondary)
            Text(content)
                .font(.system(size: emphasized ? 16 : 15, weight: emphasized ? .medium : .regular))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}

/// 把例句中的 <hi>…</hi> 渲染为朱色加粗，其余标签忽略。
struct GrammarHighlightedText: View {
    let raw: String

    var body: some View {
        GrammarHighlightBuilder.build(raw)
    }
}

enum GrammarHighlightBuilder {
    static func build(_ raw: String) -> Text {
        var result = Text("")
        var buffer = ""
        var highlighted = false
        var index = raw.startIndex

        func flush() {
            guard !buffer.isEmpty else { return }
            let piece = Text(buffer)
            if highlighted {
                result = result + piece.foregroundColor(.brandAccent).fontWeight(.semibold)
            } else {
                result = result + piece
            }
            buffer = ""
        }

        while index < raw.endIndex {
            let ch = raw[index]
            if ch == "<", let close = raw[index...].firstIndex(of: ">") {
                flush()
                let tag = String(raw[raw.index(after: index)..<close])
                if tag == "hi" {
                    highlighted = true
                } else if tag == "/hi" {
                    highlighted = false
                }
                index = raw.index(after: close)
                continue
            }
            buffer.append(ch)
            index = raw.index(after: index)
        }
        flush()
        return result
    }
}
