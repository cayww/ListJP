import SwiftUI

/// 五十音图：平假名 / 片假名切换，点按任意假名朗读，附带浊音 / 半浊音 / 拗音。
struct KanaTableView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var script: KanaScript = .hiragana
    @State private var activeKana: String? = nil
    @State private var strokeItem: KanaStrokeItem? = nil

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

    /// 假名（平假名写法）→ 罗马音。拗音为两字组合，键与上面的假名列表一致。
    private static let romaji: [String: String] = [
        // 清音
        "あ": "a", "い": "i", "う": "u", "え": "e", "お": "o",
        "か": "ka", "き": "ki", "く": "ku", "け": "ke", "こ": "ko",
        "さ": "sa", "し": "shi", "す": "su", "せ": "se", "そ": "so",
        "た": "ta", "ち": "chi", "つ": "tsu", "て": "te", "と": "to",
        "な": "na", "に": "ni", "ぬ": "nu", "ね": "ne", "の": "no",
        "は": "ha", "ひ": "hi", "ふ": "fu", "へ": "he", "ほ": "ho",
        "ま": "ma", "み": "mi", "む": "mu", "め": "me", "も": "mo",
        "や": "ya", "ゆ": "yu", "よ": "yo",
        "ら": "ra", "り": "ri", "る": "ru", "れ": "re", "ろ": "ro",
        "わ": "wa", "を": "wo", "ん": "n",
        // 浊音 / 半浊音
        "が": "ga", "ぎ": "gi", "ぐ": "gu", "げ": "ge", "ご": "go",
        "ざ": "za", "じ": "ji", "ず": "zu", "ぜ": "ze", "ぞ": "zo",
        "だ": "da", "ぢ": "ji", "づ": "zu", "で": "de", "ど": "do",
        "ば": "ba", "び": "bi", "ぶ": "bu", "べ": "be", "ぼ": "bo",
        "ぱ": "pa", "ぴ": "pi", "ぷ": "pu", "ぺ": "pe", "ぽ": "po",
        // 拗音
        "きゃ": "kya", "きゅ": "kyu", "きょ": "kyo",
        "しゃ": "sha", "しゅ": "shu", "しょ": "sho",
        "ちゃ": "cha", "ちゅ": "chu", "ちょ": "cho",
        "にゃ": "nya", "にゅ": "nyu", "にょ": "nyo",
        "ひゃ": "hya", "ひゅ": "hyu", "ひょ": "hyo",
        "みゃ": "mya", "みゅ": "myu", "みょ": "myo",
        "りゃ": "rya", "りゅ": "ryu", "りょ": "ryo",
        "ぎゃ": "gya", "ぎゅ": "gyu", "ぎょ": "gyo",
        "じゃ": "ja", "じゅ": "ju", "じょ": "jo",
        "びゃ": "bya", "びゅ": "byu", "びょ": "byo",
        "ぴゃ": "pya", "ぴゅ": "pyu", "ぴょ": "pyo",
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

    /// 少数假名的录音文件名沿用原录音的训令式拼写（与界面显示的罗马音不同）。
    private static let clipOverrides: [String: String] = [
        "ぢ": "di", "づ": "du",
        "しゃ": "sya", "しゅ": "syu", "しょ": "syo",
        "ちゃ": "cya", "ちゅ": "cyu", "ちょ": "cyo",
        "じゃ": "zya", "じゅ": "zyu", "じょ": "zyo",
    ]

    /// 假名 → 内置真人录音文件名（`kana-<clip>.mp3`）。
    private static func clipKey(for hira: String) -> String? {
        guard let roman = romaji[hira] else { return nil }
        return clipOverrides[hira] ?? roman
    }

    private func speak(_ hira: String, display text: String) {
        guard !text.isEmpty else { return }
        activeKana = text
        let rate = Float(store.settings.speechRate)
        if let clip = Self.clipKey(for: hira) {
            // 优先播随包附带的真人录音，缺失时由 speakKana 内部回退系统 TTS
            SpeechService.shared.speakKana(clip: clip, text: text, rate: rate)
        } else {
            SpeechService.shared.speak(text, language: "ja-JP", rate: rate)
        }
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

                    Text("点按任意假名查看笔顺与发音")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)

                    // 清音
                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle("清音")
                        ForEach(Array(Self.baseRows.enumerated()), id: \.offset) { _, row in
                            HStack(spacing: 4) {
                                ForEach(0..<Self.colCount, id: \.self) { c in
                                    kanaCell(row[c])
                                        .frame(maxWidth: .infinity)
                                }
                            }
                        }
                        // ん 与お列对齐
                        HStack(spacing: 4) {
                            ForEach(0..<Self.colCount, id: \.self) { c in
                                kanaCell(c == Self.colCount - 1 ? "ん" : "")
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
                                            kanaCell(row.voiced[c])
                                            kanaCell(semi[c])
                                        }
                                        .frame(maxWidth: .infinity)
                                    } else {
                                        kanaCell(row.voiced[c])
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
                                kanaCell(y)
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
            .sheet(item: $strokeItem, onDismiss: { activeKana = nil }) { item in
                KanaStrokeSheet(item: item) {
                    speak(item.hira, display: item.display)
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.primary)
    }

    /// 传入平假名写法（空串表示空位），内部按当前假名种类显示并附带罗马音。
    private func kanaCell(_ hira: String) -> some View {
        Group {
            if hira.isEmpty {
                Color.clear.frame(height: 46)
            } else {
                let text = kana(hira)
                let roman = Self.romaji[hira] ?? ""
                let isActive = activeKana == text
                Button {
                    activeKana = text
                    strokeItem = KanaStrokeItem(hira: hira, display: text, romaji: roman)
                } label: {
                    VStack(spacing: 2) {
                        Text(text)
                            .font(.system(size: 20))
                            .foregroundColor(isActive ? .white : .primary)
                        Text(roman)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(isActive ? Color.white.opacity(0.85) : .secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isActive ? Color.brandAccent : Color.card)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }
}
