import Foundation

/// 语法朗读文本清洗：系统 TTS 朗读句型与例句前，先去掉括号注释、占位符与 `<hi>` 高亮标签。
enum GrammarSpeech {
    /// 句型朗读文本。
    /// 例：「お(ご)〜」→「お」、「が(格助词)」→「が」、「ください/くださいませんか」→「ください、くださいませんか」。
    static func patternText(_ pattern: String) -> String? {
        var text = pattern
        // 去掉括号及其中的注释 / 可选读音
        text = text.replacingOccurrences(of: #"[（(][^）)]*[）)]"#, with: "", options: .regularExpression)
        // 备选写法用顿号分开读
        text = text.replacingOccurrences(of: "/", with: "、")
        text = text.replacingOccurrences(of: "／", with: "、")
        // 去掉占位波浪线、项目符号、加号，以及教材占位符里的字母与数字（N1 / Vて / イA 等）
        text = text.replacingOccurrences(of: #"[〜～∼~•・+＋]"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"[A-Za-zＡ-Ｚａ-ｚ0-9０-９]"#, with: "", options: .regularExpression)
        // 合并连续分隔符与空白
        text = text.replacingOccurrences(of: #"[、\s　]+"#, with: "、", options: .regularExpression)
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "、。 　"))
        return text.isEmpty ? nil : text
    }

    /// 例句朗读文本：去掉 `<hi>` 高亮标签，只保留含假名的日文行（跳过数据里混入的中文对白行），
    /// 并去掉对白说话人标签（`A：` / `Ａ：` / `A:`）。
    static func exampleText(_ raw: String) -> String? {
        let stripped = raw
            .replacingOccurrences(of: "<hi>", with: "")
            .replacingOccurrences(of: "</hi>", with: "")
        let lines = stripped
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .filter { line in
                line.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) }
            }
            .map { line in
                line.replacingOccurrences(of: #"^[A-Za-zＡ-Ｚａ-ｚ][：:]\s*"#, with: "", options: .regularExpression)
            }
            .filter { !$0.isEmpty }
        let text = lines.joined(separator: "\n")
        return text.isEmpty ? nil : text
    }
}
