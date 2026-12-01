import Foundation
import Testing
@testable import Tangomiru

@MainActor
struct ArticleFetcherTests {
    private let baseURL = URL(string: "https://example.com/news/article")!

    @Test func extractsArticleParagraphsWithoutNavigation() async throws {
        let paragraph = "The city council approved a new plan to expand public transport over the next decade, officials said on Monday."
        let html = """
        <html><head><title>Council approves transport plan | Example News</title></head>
        <body>
          <nav><ul><li><a href="/">Home</a></li><li><a href="/world">World</a></li></ul></nav>
          <article>
            <h1>Council approves transport plan</h1>
            \((1...6).map { "<p>\($0). \(paragraph)</p>" }.joined())
            <figure><img src="bus.jpg"><figcaption>A bus in the city centre. Photo credit: Example</figcaption></figure>
            <ul><li><a href="/related">Related: Bus fares to rise next year</a></li></ul>
          </article>
          <footer><p>Copyright Example News</p></footer>
        </body></html>
        """
        let article = try await ArticleFetcher().fetch(html: html, baseURL: baseURL)
        #expect(article.title.contains("Council approves transport plan"))
        #expect(article.body.hasPrefix("1. The city council"))
        #expect(article.body.contains("\n\n6. The city council"))
        #expect(!article.body.contains("Home"))
        #expect(!article.body.contains("Copyright"))
        #expect(!article.body.contains("Related"))
        #expect(!article.body.contains("Photo credit"))
        #expect(!article.isTruncated)
    }

    @Test func throwsWhenPageHasNoText() async {
        await #expect(throws: ArticleFetchError.noArticle) {
            try await ArticleFetcher().fetch(html: "<html><body></body></html>", baseURL: baseURL)
        }
    }

    @Test func readabilityScriptIsBundled() {
        #expect(Bundle.main.url(forResource: "Readability", withExtension: "js") != nil)
    }
}
