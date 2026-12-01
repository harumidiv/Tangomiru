import Testing
@testable import Tangomiru

struct ArticleTextTests {
    @Test func joinsParagraphsWithBlankLines() {
        let result = ArticleText.body(fromBlocks: ["  First\n  paragraph. ", "", "Second\u{00A0}one.\t"])
        #expect(result == .init(body: "First paragraph.\n\nSecond one.", isTruncated: false))
    }

    @Test func dropsConsecutiveDuplicates() {
        let result = ArticleText.body(fromBlocks: ["Title", "Title", "Body.", "Title"])
        #expect(result.body == "Title\n\nBody.\n\nTitle")
    }

    @Test func stopsAtParagraphBoundaryWhenTooLong() {
        let result = ArticleText.body(fromBlocks: ["aaaa.", "bbbb.", "cccc."], maxLength: 13)
        #expect(result == .init(body: "aaaa.\n\nbbbb.", isTruncated: true))
    }

    @Test func cutsFirstParagraphAtSentenceEnd() {
        let result = ArticleText.body(fromBlocks: ["One two. Three four five six."], maxLength: 15)
        #expect(result == .init(body: "One two.", isTruncated: true))
    }

    @Test func cutsAtWordBoundaryWithoutSentenceEnd() {
        #expect(ArticleText.truncated("alpha beta gamma", to: 12) == "alpha beta")
        #expect(ArticleText.truncated("abcdefghij", to: 4) == "abcd")
        #expect(ArticleText.truncated("short", to: 10) == "short")
    }

    @Test func emptyBlocksGiveEmptyBody() {
        #expect(ArticleText.body(fromBlocks: [" ", "\n"]) == .init(body: "", isTruncated: false))
    }
}
