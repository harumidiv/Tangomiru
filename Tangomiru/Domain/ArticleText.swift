import Foundation

/// Web ページから取り出した本文（段落の並び）を、英文欄に入れる文字列に整える
nonisolated enum ArticleText {
    struct Result: Equatable {
        let body: String
        /// 長すぎて末尾を切り落としたか
        let isTruncated: Bool
    }

    /// 段落ごとに空白を詰め、空行1つで区切って並べる。maxLength を超える分は段落か文の切れ目で切り落とす
    static func body(fromBlocks blocks: [String], maxLength: Int = PassageInput.maxLength) -> Result {
        var paragraphs: [String] = []
        for block in blocks {
            let paragraph = normalized(block)
            // 見出しと本文の重複など、同じ段落が続いたら1つにする
            guard !paragraph.isEmpty, paragraph != paragraphs.last else { continue }
            paragraphs.append(paragraph)
        }

        let separator = "\n\n"
        var body = ""
        for paragraph in paragraphs {
            let candidate = body.isEmpty ? paragraph : body + separator + paragraph
            if candidate.count <= maxLength {
                body = candidate
                continue
            }
            // 最初の段落だけで上限を超えるときは、段落の途中を文の切れ目で切る
            if body.isEmpty { body = truncated(paragraph, to: maxLength) }
            return Result(body: body, isTruncated: true)
        }
        return Result(body: body, isTruncated: false)
    }

    /// 改行・タブ・ノーブレークスペースを含む連続した空白を1つの半角スペースにする
    static func normalized(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    /// limit 文字以内で、最後の文末（. ! ?）まで残す。文末が無ければ最後の単語の切れ目まで
    static func truncated(_ text: String, to limit: Int) -> String {
        guard text.count > limit else { return text }
        let prefix = text.prefix(limit)
        if let end = prefix.lastIndex(where: { ".!?".contains($0) }) {
            return String(prefix[...end])
        }
        if let space = prefix.lastIndex(of: " ") {
            return String(prefix[..<space])
        }
        return String(prefix)
    }
}
