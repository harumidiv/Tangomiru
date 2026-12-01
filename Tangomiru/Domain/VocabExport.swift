import Foundation

/// 単語帳の書き出し形式
nonisolated enum VocabExportFormat: String, CaseIterable, Identifiable, Sendable {
    /// Excel・Numbers・Google スプレッドシートで開ける CSV
    case csv
    /// Anki の「ファイルを読み込む」でそのまま取り込めるタブ区切りテキスト
    case anki

    var id: String { rawValue }

    var label: String {
        switch self {
        case .csv: "CSV で書き出す"
        case .anki: "Anki 用に書き出す"
        }
    }
}

/// 書き出す1語分
nonisolated struct VocabExportRow: Equatable, Sendable {
    let term: String
    let meaning: String
    let contextSentence: String
    /// 例文の中で強調する語（本文中の形。活用形のこともある）
    let highlight: String
    let state: MasteryState

    init(term: String, meaning: String, contextSentence: String, highlight: String, state: MasteryState) {
        self.term = term
        self.meaning = meaning
        self.contextSentence = contextSentence
        self.highlight = highlight
        self.state = state
    }

    init(card: QuizCard) {
        self.init(
            term: card.term, meaning: card.meaning, contextSentence: card.contextSentence,
            highlight: card.highlight, state: MasteryState(score: card.score)
        )
    }
}

nonisolated enum VocabExporter {
    static func content(_ rows: [VocabExportRow], title: String, format: VocabExportFormat) -> String {
        switch format {
        case .csv: csv(rows)
        case .anki: anki(rows, title: title)
        }
    }

    /// 1行目が見出し。日本語版 Excel で文字化けしないよう BOM を付け、改行は CRLF にする
    static func csv(_ rows: [VocabExportRow]) -> String {
        let header = ["英語", "意味", "例文", "習得度"]
        let lines = [header] + rows.map { [$0.term, $0.meaning, $0.contextSentence, $0.state.label] }
        return "\u{FEFF}" + lines.map { $0.map(csvField).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    /// 表: 英語、裏: 意味と例文（該当語は太字）。タグに Tangomiru と習得度を付ける。
    /// 先頭の # 行は Anki 2.1.55 以降が読む設定で、区切り文字・HTML・デッキ・タグの列を指定する
    static func anki(_ rows: [VocabExportRow], title: String) -> String {
        var lines = [
            "#separator:tab",
            "#html:true",
            "#deck:\(deckName(title))",
            "#tags column:3",
        ]
        for row in rows {
            var back = html(row.meaning)
            if !row.contextSentence.isEmpty {
                back += "<br><br>" + emphasized(row.highlight, in: row.contextSentence)
            }
            let tags = ["Tangomiru", "Tangomiru::\(row.state.label)"].joined(separator: " ")
            lines.append([html(row.term), back, tags].joined(separator: "\t"))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// 共有シートに出るファイル名。ファイル名に使えない文字を除き、長いタイトルは切り詰める
    static func fileName(title: String, format: VocabExportFormat) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.newlines).union(.controlCharacters)
        var base = title.components(separatedBy: invalid).joined()
            .trimmingCharacters(in: .whitespaces)
        if base.count > 40 { base = String(base.prefix(40)).trimmingCharacters(in: .whitespaces) }
        if base.isEmpty || base.hasPrefix(".") { base = "Tangomiru" + base }
        switch format {
        case .csv: return base + ".csv"
        case .anki: return base + "_Anki.txt"
        }
    }

    // MARK: - CSV

    private static func csvField(_ value: String) -> String {
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: - Anki

    /// "Tangomiru::タイトル"。タイトル中の :: は階層の区切りと解釈されるので : 1つにする
    static func deckName(_ title: String) -> String {
        var name = ArticleText.normalized(title)
        while name.contains("::") { name = name.replacingOccurrences(of: "::", with: ":") }
        return name.isEmpty ? "Tangomiru" : "Tangomiru::\(name)"
    }

    /// HTML として安全な文字列にする。" も実体参照にするので、Anki が引用符で囲まれた列と誤解することもない。
    /// タブ・改行は列や行の区切りになってしまうので、空白か <br> にする
    static func html(_ text: String) -> String {
        var result = ""
        for character in text {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "\t": result += " "
            case _ where character.isNewline: result += "<br>"
            default: result.append(character)
            }
        }
        return result
    }

    /// 例文の中の最初の該当語（大文字・小文字は区別しない）を <b> で囲む
    static func emphasized(_ word: String, in sentence: String) -> String {
        guard !word.isEmpty, let range = sentence.range(of: word, options: .caseInsensitive) else { return html(sentence) }
        return html(String(sentence[..<range.lowerBound]))
            + "<b>" + html(String(sentence[range])) + "</b>"
            + html(String(sentence[range.upperBound...]))
    }
}
