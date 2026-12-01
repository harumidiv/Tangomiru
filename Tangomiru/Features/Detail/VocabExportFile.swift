import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// 共有シートに渡す単語帳ファイル。共有先が決まったときに一時ファイルを書き出す
nonisolated struct VocabExportFile: Transferable, Sendable {
    let title: String
    let rows: [VocabExportRow]
    let format: VocabExportFormat

    var fileName: String { VocabExporter.fileName(title: title, format: format) }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { try $0.writeTemporaryFile() }
            .exportingCondition { $0.format == .csv }
        FileRepresentation(exportedContentType: .tabSeparatedText) { try $0.writeTemporaryFile() }
            .exportingCondition { $0.format == .anki }
    }

    /// ファイル名を決めたいので、書き出すたびに専用のフォルダを作ってその中に置く
    func writeTemporaryFile() throws -> SentTransferredFile {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "VocabExport", directoryHint: .isDirectory)
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: fileName)
        try VocabExporter.content(rows, title: title, format: format)
            .write(to: url, atomically: true, encoding: .utf8)
        return SentTransferredFile(url)
    }
}
