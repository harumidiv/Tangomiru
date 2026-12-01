import CoreTransferable
import Foundation
import Testing
@testable import Tangomiru

struct VocabExportTests {
    private let rows = [
        VocabExportRow(term: "approve", meaning: "を承認する", contextSentence: "The council approved the plan.", highlight: "approved", state: .mastered),
        VocabExportRow(term: "fare", meaning: "運賃, 料金", contextSentence: "He said \"fares\" will rise.", highlight: "fares", state: .unseen),
    ]

    @Test func csvHasBOMHeaderAndQuotedFields() {
        let csv = VocabExporter.csv(rows)
        #expect(csv == "\u{FEFF}英語,意味,例文,習得度\r\n"
            + "approve,を承認する,The council approved the plan.,覚えた\r\n"
            + "fare,\"運賃, 料金\",\"He said \"\"fares\"\" will rise.\",未学習\r\n")
    }

    @Test func csvQuotesNewlines() {
        let row = VocabExportRow(term: "a", meaning: "1行目\n2行目", contextSentence: "", highlight: "a", state: .weak)
        #expect(VocabExporter.csv([row]).contains("a,\"1行目\n2行目\",,苦手\r\n"))
    }

    @Test func ankiHasHeadersAndHTMLFields() {
        let lines = VocabExporter.anki(rows, title: "City news").split(separator: "\n", omittingEmptySubsequences: false)
        #expect(Array(lines.prefix(4)) == ["#separator:tab", "#html:true", "#deck:Tangomiru::City news", "#tags column:3"])
        #expect(lines[4] == "approve\tを承認する<br><br>The council <b>approved</b> the plan.\tTangomiru Tangomiru::覚えた")
        #expect(lines[5] == "fare\t運賃, 料金<br><br>He said &quot;<b>fares</b>&quot; will rise.\tTangomiru Tangomiru::未学習")
        #expect(lines.last == "")
        #expect(lines.count == 7)
    }

    @Test func ankiEscapesTabsNewlinesAndHTML() {
        #expect(VocabExporter.html("a\tb\nc <d> & e") == "a b<br>c &lt;d&gt; &amp; e")
    }

    @Test func emphasizesCaseInsensitivelyOrLeavesSentence() {
        #expect(VocabExporter.emphasized("the", in: "The end.") == "<b>The</b> end.")
        #expect(VocabExporter.emphasized("zzz", in: "a < b") == "a &lt; b")
    }

    @Test func deckNameAvoidsExtraNesting() {
        #expect(VocabExporter.deckName("Part::One\n  two") == "Tangomiru::Part:One two")
        #expect(VocabExporter.deckName("  ") == "Tangomiru")
    }

    @Test func fileNameRemovesInvalidCharacters() {
        #expect(VocabExporter.fileName(title: "AI/News: \"today\"?", format: .csv) == "AINews today.csv")
        #expect(VocabExporter.fileName(title: "News", format: .anki) == "News_Anki.txt")
        #expect(VocabExporter.fileName(title: "///", format: .csv) == "Tangomiru.csv")
        #expect(VocabExporter.fileName(title: String(repeating: "a", count: 50), format: .csv) == String(repeating: "a", count: 40) + ".csv")
    }

    @Test func rowUsesCardHighlightAndState() {
        let card = makeCard("run", score: 0)
        #expect(VocabExportRow(card: card) == VocabExportRow(term: "run", meaning: "runのいみ", contextSentence: "This is run.", highlight: "run", state: .weak))
    }

    @Test func fileIsWrittenAsUTF8() throws {
        let file = VocabExportFile(title: "City news", rows: rows, format: .csv)
        let url = try file.writeTemporaryFile().file
        #expect(url.lastPathComponent == "City news.csv")
        // String(contentsOf:) は BOM を読み飛ばすので、バイト列で比べる
        #expect(try Data(contentsOf: url) == Data(VocabExporter.csv(rows).utf8))
        #expect(try Data(contentsOf: url).prefix(3) == Data([0xEF, 0xBB, 0xBF]))
    }
}
