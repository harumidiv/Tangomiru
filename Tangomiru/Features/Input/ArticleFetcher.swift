import Foundation
import WebKit

/// Web ページから取り出した記事
nonisolated struct FetchedArticle: Equatable, Sendable {
    let title: String
    let body: String
    /// 長すぎて末尾を切り落としたか
    let isTruncated: Bool
}

nonisolated enum ArticleFetchError: LocalizedError, Equatable {
    case loadFailed
    case timedOut
    case noArticle

    var errorDescription: String? {
        switch self {
        case .loadFailed: "ページを開けませんでした。URL と通信状況を確認してください"
        case .timedOut: "ページの読み込みに時間がかかりすぎたため中止しました"
        case .noArticle: "このページからは本文を取り出せませんでした。本文をコピーして貼り付けてください"
        }
    }
}

/// 画面に出さない Web ビューでページを開き、Readability.js（Firefox のリーダー表示と同じ仕組み）で本文を取り出す。
/// JavaScript で本文を組み立てるサイトにも対応できるよう、HTML を取得するだけでなく実際にページを読み込む
@MainActor
final class ArticleFetcher {
    private let timeout: Duration
    /// HTML の解析が終わってから、JavaScript で本文が組み立てられるのを待つ時間
    private let settleDelay: Duration

    init(timeout: Duration = .seconds(30), settleDelay: Duration = .seconds(2)) {
        self.timeout = timeout
        self.settleDelay = settleDelay
    }

    /// 読み込み先のページ（about:blank ではない）で document.readyState が loading を抜けるまで待つ
    private static func waitUntilParsed(_ page: WebPage) async throws {
        while true {
            try await Task.sleep(for: .milliseconds(300))
            let state = try? await page.callJavaScript(
                "return location.href === 'about:blank' ? 'loading' : document.readyState",
                contentWorld: .defaultClient
            )
            if let state = state as? String, state != "loading" { return }
        }
    }

    func fetch(_ url: URL) async throws -> FetchedArticle {
        try await run { $0.load(URLRequest(url: url)) }
    }

    /// テスト用: 用意した HTML から取り出す
    func fetch(html: String, baseURL: URL) async throws -> FetchedArticle {
        try await run { $0.load(html: html, baseURL: baseURL) }
    }

    private func run<Events: AsyncSequence>(
        _ load: @escaping @MainActor @Sendable (WebPage) -> Events
    ) async throws -> FetchedArticle where Events.Element == WebPage.NavigationEvent {
        guard let source = Self.readabilitySource else { throw ArticleFetchError.noArticle }

        // Cookie などを残さないよう、使い捨てのデータ領域で開く
        var configuration = WebPage.Configuration()
        configuration.websiteDataStore = .nonPersistent()
        let page = WebPage(configuration: configuration)
        defer { page.stopLoading() }

        try await withThrowingTaskGroup(of: Void.self) { group in
            // 読み込み完了（広告なども含めた全リソース）まで待つ
            group.addTask { @MainActor in
                do {
                    for try await event in load(page) {
                        if case .finished = event { return }
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    throw ArticleFetchError.loadFailed
                }
            }
            // 広告などが読み込まれ続けて完了しないページもあるため、HTML の解析が終わって少し待ったら先に進む
            group.addTask { @MainActor [settleDelay] in
                try await Self.waitUntilParsed(page)
                try await Task.sleep(for: settleDelay)
            }
            group.addTask { [timeout] in
                try await Task.sleep(for: timeout)
                throw ArticleFetchError.timedOut
            }
            try await group.next()
            group.cancelAll()
        }
        try Task.checkCancellation()

        // ページ自身のスクリプトと混ざらないよう、別の実行環境（content world）で動かす
        let value = try? await page.callJavaScript(source + "\n" + Self.extractionScript, contentWorld: .defaultClient)
        guard let dictionary = value as? [String: Any],
              let blocks = dictionary["blocks"] as? [String] else { throw ArticleFetchError.noArticle }
        let text = ArticleText.body(fromBlocks: blocks)
        guard !text.body.isEmpty else { throw ArticleFetchError.noArticle }
        let title = ArticleText.normalized(dictionary["title"] as? String ?? "")
        return FetchedArticle(title: title, body: text.body, isTruncated: text.isTruncated)
    }

    private static let readabilitySource: String? = Bundle.main.url(forResource: "Readability", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    /// Readability の結果（HTML）を、段落・見出し・箇条書きごとのテキストに分けて返す。
    /// 写真のキャプションや動画プレーヤーの表示は先に取り除き、文字のほとんどがリンクのブロック（メニューや関連記事の見出し）も除く。
    /// DOMParser で作った文書は画像などを読み込まない
    private static let extractionScript = """
    const page = document.cloneNode(true);
    const noise = [
        "figure", "figcaption", "button", "video", "audio", "form", "[aria-hidden='true']", "[hidden]",
        "[class*='caption' i]", "[class*='credit' i]", "[class*='player' i]",
        // 動画プレーヤー（Video.js）とダウンロード欄
        "[class*='videojs' i]", "[class*='vjs-' i]", "[class*='download' i]",
    ].join(", ");
    page.querySelectorAll(noise).forEach((element) => element.remove());
    const article = new Readability(page).parse();
    if (!article) { return null; }
    const content = new DOMParser().parseFromString(article.content || "", "text/html");
    const selector = "p, h1, h2, h3, h4, h5, h6, li, blockquote, pre";
    const textLength = (node) => (node.textContent || "").replace(/\\s+/g, "").length;
    const isMostlyLinks = (element) => {
        const total = textLength(element);
        const linked = Array.from(element.querySelectorAll("a")).reduce((sum, a) => sum + textLength(a), 0);
        return total > 0 && linked / total > 0.8;
    };
    const leaves = Array.from(content.body.querySelectorAll(selector))
        .filter((element) => !element.querySelector(selector));
    const blocks = leaves.length > 0
        ? leaves.filter((element) => !isMostlyLinks(element)).map((element) => element.textContent || "")
        : [article.textContent || ""];
    return { title: article.title || "", blocks };
    """
}
