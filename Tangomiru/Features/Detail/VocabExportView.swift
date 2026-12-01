import SwiftUI
import UniformTypeIdentifiers

/// 単語帳の書き出し画面。形式を選んで中身を確かめ、ファイルに保存するか共有する
struct VocabExportView: View {
    let title: String
    let rows: [VocabExportRow]
    let onClose: () -> Void

    @AppStorage("vocabExportFormat") private var formatRaw = VocabExportFormat.csv.rawValue
    @State private var isSaving = false
    @State private var saveMessage: SaveMessage?

    private enum SaveMessage: Equatable {
        case saved(String)
        case failed
    }

    private static let previewLineCount = 6

    private var format: Binding<VocabExportFormat> {
        Binding(
            get: { VocabExportFormat(rawValue: formatRaw) ?? .csv },
            set: {
                formatRaw = $0.rawValue
                saveMessage = nil
            }
        )
    }

    private var file: VocabExportFile {
        VocabExportFile(title: title, rows: rows, format: format.wrappedValue)
    }

    /// 先頭の数行（Anki の設定行は除く）
    private var previewLines: [String] {
        let content = VocabExporter.content(rows, title: title, format: format.wrappedValue)
            .replacingOccurrences(of: "\u{FEFF}", with: "")
        return content.components(separatedBy: .newlines)
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .prefix(Self.previewLineCount)
            .map { $0.replacingOccurrences(of: "\t", with: "  →  ") }
    }

    var body: some View {
        Form {
            Section {
                Picker("形式", selection: format) {
                    ForEach(VocabExportFormat.allCases) { format in
                        Text(format.shortLabel).tag(format)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                Text(format.wrappedValue.summary)
            }

            Section {
                LabeledContent("ファイル名", value: file.fileName)
                LabeledContent("単語数", value: "\(rows.count)語（出題ONの語）")
            }

            Section("中身（先頭\(Self.previewLineCount)行）") {
                ScrollView(.horizontal) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(previewLines.enumerated()), id: \.offset) { _, line in
                            Text(line).lineLimit(1)
                        }
                    }
                    .font(.caption.monospaced())
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
            }

            Section {
                Button("ファイルに保存", systemImage: "folder") { isSaving = true }
                ShareLink(item: file, preview: SharePreview(file.fileName)) {
                    Label("共有（AirDrop・メール・ほかのアプリ）", systemImage: "square.and.arrow.up")
                }
            } footer: {
                switch saveMessage {
                case .saved(let name):
                    Text("「\(name)」に保存しました。保存したファイルも下の「共有」から送れます")
                case .failed:
                    Text("保存できませんでした。もう一度お試しください").foregroundStyle(.red)
                case nil:
                    EmptyView()
                }
            }
            .disabled(rows.isEmpty)
        }
        .navigationTitle("単語帳を書き出す")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("閉じる", action: onClose)
            }
        }
        .fileExporter(
            isPresented: $isSaving,
            item: file,
            contentTypes: [format.wrappedValue.contentType],
            defaultFilename: file.fileName
        ) { result in
            switch result {
            case .success(let url): saveMessage = .saved(url.deletingLastPathComponent().lastPathComponent)
            case .failure: saveMessage = .failed
            }
        }
    }
}

extension VocabExportFormat {
    var shortLabel: String {
        switch self {
        case .csv: "CSV"
        case .anki: "Anki"
        }
    }

    var summary: String {
        switch self {
        case .csv: "Excel・Numbers・Google スプレッドシートで開けます。列は英語・意味・例文・習得度です"
        case .anki: "Anki の「ファイルを読み込む」で取り込めます。表が英語、裏が意味と例文になり、デッキ「Tangomiru::タイトル」に入ります"
        }
    }

    var contentType: UTType {
        switch self {
        case .csv: .commaSeparatedText
        case .anki: .tabSeparatedText
        }
    }
}

#Preview {
    NavigationStack {
        VocabExportView(title: "City news", rows: [
            VocabExportRow(term: "approve", meaning: "を承認する", contextSentence: "The council approved the plan.", highlight: "approved", state: .mastered),
            VocabExportRow(term: "fare", meaning: "運賃", contextSentence: "Bus fares will rise.", highlight: "fares", state: .unseen),
        ]) {}
    }
}
