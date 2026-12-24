import SwiftUI

/// 五十音图：平假名 / 片假名切换，点按任意假名朗读，附带浊音 / 半浊音 / 拗音。
struct KanaTableView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var script: KanaScript = .hiragana
    @State private var activeKana: String? = nil

    private enum KanaScript: String, CaseIterable, Identifiable {
        case hiragana
        case katakana
        var id: String { rawValue }
        var title: String { self == .hiragana ? "平假名" : "片假名" }
    }

    private static let colCount = 5

    /// 清音十行，每行五列；空缺位置为空串。
    private static let baseRows: [[String]] = [
        ["あ", "い", "う", "え", "お"],
        ["か", "き", "く", "け", "こ"],
        ["さ", "し", "す", "せ", "そ"],
        ["た", "ち", "つ", "て", "と"],
        ["な", "に", "ぬ", "ね", "の"],
        ["は", "ひ", "ふ", "へ", "ほ"],
        ["ま", "み", "む", "め", "も"],
        ["や", "", "ゆ", "", "よ"],
        ["ら", "り", "る", "れ", "ろ"],
        ["わ", "", "", "", "を"],
    ]

    private struct VoicedRow {
        let voiced: [String]
        let semi: [String]?
    }

    /// 浊音四行与半浊音一行，与清音列对齐。
    private static let voicedRows: [VoicedRow] = [
        VoicedRow(voiced: ["が", "ぎ", "ぐ", "げ", "ご"], semi: nil),
        VoicedRow(voiced: ["ざ", "じ", "ず", "ぜ", "ぞ"], semi: nil),
        VoicedRow(voiced: ["だ", "ぢ", "づ", "で", "ど"], semi: nil),
        VoicedRow(voiced: ["ば", "び", "ぶ", "べ", "ぼ"], semi: ["ぱ", "ぴ", "ぷ", "ぺ", "ぽ"]),
    ]

    private static let youon: [String] = [
        "きゃ", "きゅ", "きょ", "しゃ", "しゅ", "しょ", "ちゃ", "ちゅ", "ちょ",
        "にゃ", "にゅ", "にょ", "ひゃ", "ひゅ", "ひょ", "みゃ", "みゅ", "みょ",
        "りゃ", "りゅ", "りょ", "ぎゃ", "ぎゅ", "ぎょ", "じゃ", "じゅ", "じょ",
        "びゃ", "びゅ", "びょ", "ぴゃ", "ぴゅ", "ぴょ",
    ]

    private static let katakanaSmall: [String: String] = [
        "ゃ": "ャ", "ゅ": "ュ", "ょ": "ョ", "っ": "ッ",
    ]

    private static let katakanaMain: [String: String] = [
        "あ": "ア", "い": "イ", "う": "ウ", "え": "エ", "お": "オ",
        "か": "カ", "き": "キ", "く": "ク", "け": "ケ", "こ": "コ",
        "さ": "サ", "し": "シ", "す": "ス", "せ": "セ", "そ": "ソ",
        "た": "タ", "ち": "チ", "つ": "ツ", "て": "テ", "と": "ト",
        "な": "ナ", "に": "ニ", "ぬ": "ヌ", "ね": "ネ", "の": "ノ",
        "は": "ハ", "ひ": "ヒ", "ふ": "フ", "へ": "ヘ", "ほ": "ホ",
        "ま": "マ", "み": "ミ", "む": "ム", "め": "メ", "も": "モ",
        "や": "ヤ", "ゆ": "ユ", "よ": "ヨ",
        "ら": "ラ", "り": "リ", "る": "ル", "れ": "レ", "ろ": "ロ",
        "わ": "ワ", "を": "ヲ", "ん": "ン",
        "が": "ガ", "ぎ": "ギ", "ぐ": "グ", "げ": "ゲ", "ご": "ゴ",
        "ざ": "ザ", "じ": "ジ", "ず": "ズ", "ぜ": "ゼ", "ぞ": "ゾ",
        "だ": "ダ", "ぢ": "ヂ", "づ": "ヅ", "で": "デ", "ど": "ド",
        "ば": "バ", "び": "ビ", "ぶ": "ブ", "べ": "ベ", "ぼ": "ボ",
        "ぱ": "パ", "ぴ": "ピ", "ぷ": "プ", "ぺ": "ペ", "ぽ": "ポ",
    ]

    private var contentMaxWidth: CGFloat { horizontalSizeClass == .regular ? 720 : .infinity }

    private func kana(_ hira: String) -> String {
        guard script == .katakana else { return hira }
        var out = ""
        let chars = Array(hira)
        var i = 0
        while i < chars.count {
            let c = String(chars[i])
            if i + 1 < chars.count, let s = Self.katakanaSmall[String(chars[i + 1])], let m = Self.katakanaMain[c] {
                out += m + s
                i += 2
            } else {
                out += Self.katakanaMain[c] ?? c
                i += 1
            }
        }
        return out
    }

    private func speak(_ text: String) {
        guard !text.isEmpty else { return }
        activeKana = text
        SpeechService.shared.speak(text, language: "ja-JP", rate: Float(store.settings.speechRate))
        ToolHaptic.tap()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Picker("假名", selection: $script) {
                        ForEach(KanaScript.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Text("点按任意假名朗读")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)

                    // 清音
                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle("清音")
                        ForEach(Array(Self.baseRows.enumerated()), id: \.offset) { _, row in
                            HStack(spacing: 4) {
                                ForEach(0..<Self.colCount, id: \.self) { c in
                                    kanaCell(kana(row[c]))
                                        .frame(maxWidth: .infinity)
                                }
                            }
                        }
                        // ん 与お列对齐
                        HStack(spacing: 4) {
                            ForEach(0..<Self.colCount, id: \.self) { c in
                                kanaCell(c == Self.colCount - 1 ? kana("ん") : "")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }

                    // 浊音 / 半浊音
                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle("浊音 · 半浊音")
                        ForEach(Array(Self.voicedRows.enumerated()), id: \.offset) { _, row in
                            HStack(spacing: 4) {
                                ForEach(0..<Self.colCount, id: \.self) { c in
                                    if let semi = row.semi {
                                        VStack(spacing: 4) {
                                            kanaCell(kana(row.voiced[c]))
                                            kanaCell(kana(semi[c]))
                                        }
                                        .frame(maxWidth: .infinity)
                                    } else {
                                        kanaCell(kana(row.voiced[c]))
                                            .frame(maxWidth: .infinity)
                                    }
                                }
                            }
                        }
                    }

                    // 拗音
                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle("拗音")
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3),
                            spacing: 4
                        ) {
                            ForEach(Self.youon, id: \.self) { y in
                                kanaCell(kana(y))
                            }
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: contentMaxWidth)
            }
            .background(AppBackground())
            .navigationTitle("五十音表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onDisappear { SpeechService.shared.stop() }
        }
        .presentationDragIndicator(.visible)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.primary)
    }

    private func kanaCell(_ text: String) -> some View {
        Group {
            if text.isEmpty {
                Color.clear.frame(height: 40)
            } else {
                Button {
                    speak(text)
                } label: {
                    Text(text)
                        .font(.system(size: 20))
                        .foregroundColor(activeKana == text ? .white : .primary)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(activeKana == text ? Color.brandAccent : Color.card)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}
