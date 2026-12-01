import SwiftUI

struct PassageInputView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var bodyText = ""
    @State private var isExtracting = false
    @State private var progressMessage = "単語を抽出中…"
    @AppStorage("includeBasicWords") private var includeBasicWords = false
    @State private var result: ExtractionResult?
    @State private var extractionTask: Task<Void, Never>?
    @State private var urlText = ""
    @State private var isImporting = false
    @State private var importTask: Task<Void, Never>?
    @State private var importMessage: ImportMessage?
    @State private var isConfirmingReplace = false

    private var problem: PassageInput.Problem? { PassageInput.validate(bodyText) }
    private var importURL: URL? { CustomSource.normalizedURL(from: urlText) }
    private var isBusy: Bool { isExtracting || isImporting }

    private enum ImportMessage: Equatable {
        case truncated
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        EnglishSourcesView()
                    } label: {
                        Label("英文を探す（英語ニュースのサイト）", systemImage: "globe")
                    }
                }
                importSection
                Section {
                    Toggle("基本語も出題に含める", isOn: $includeBasicWords)
                } footer: {
                    Text("基本語は中学レベルの約2,000語（people、important など）。オンでも the や is などの機能語は含めません")
                }
                Section("タイトル（省略可）") {
                    TextField("例: ニュース記事", text: $title)
                }
                Section {
                    TextEditor(text: $bodyText)
                        .frame(minHeight: 240)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("英文")
                } footer: {
                    footer
                }
            }
            .disabled(isBusy)
            .overlay {
                if isBusy {
                    ProgressView(isImporting ? "本文を取り込み中…" : progressMessage)
                        .padding()
                        .background(.regularMaterial, in: .rect(cornerRadius: 12))
                }
            }
            .confirmationDialog("入力中の英文を置き換えますか？", isPresented: $isConfirmingReplace, titleVisibility: .visible) {
                Button("置き換える", role: .destructive, action: startImport)
            }
            .navigationTitle("英文を追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") {
                        extractionTask?.cancel()
                        importTask?.cancel()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("抽出", action: startExtraction)
                        .disabled(problem != nil || isBusy || !services.status.isReady)
                }
            }
            // 全画面広告が重なると onDisappear が呼ばれるため、そこではキャンセルしない。
            // 抽出中はスワイプで閉じられないようにし、止めるのは「キャンセル」ボタンだけにする
            .interactiveDismissDisabled(isBusy)
            .onAppear { services.extractionAd.preload() }
            .navigationDestination(item: $result) { result in
                ExtractionReviewView(
                    title: PassageInput.title(title, body: bodyText),
                    passageBody: bodyText,
                    result: result
                ) {
                    dismiss()
                }
            }
        }
    }

    private var importSection: some View {
        Section {
            TextField("https://…", text: $urlText)
                .keyboardType(.URL)
                .textContentType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.go)
                .onSubmit(requestImport)
            Button("本文を取り込む", systemImage: "square.and.arrow.down", action: requestImport)
                .disabled(importURL == nil || isBusy)
        } header: {
            Text("URL から取り込む")
        } footer: {
            switch importMessage {
            case .truncated:
                Text("記事が長いため、先頭の\(PassageInput.maxLength)文字までを取り込みました")
            case .failed(let message):
                Text(message).foregroundStyle(.red)
            case nil:
                Text("記事の本文だけを取り出して下の英文欄に入れます。取り込んだあと不要な部分は消せます")
            }
        }
    }

    private func requestImport() {
        guard importURL != nil, !isBusy else { return }
        if bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            startImport()
        } else {
            isConfirmingReplace = true
        }
    }

    private func startImport() {
        guard let url = importURL, !isBusy else { return }
        isImporting = true
        importMessage = nil
        importTask = Task {
            defer { isImporting = false }
            do {
                let article = try await ArticleFetcher().fetch(url)
                bodyText = article.body
                if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    title = article.title
                }
                importMessage = article.isTruncated ? .truncated : nil
            } catch is CancellationError {
                return
            } catch {
                importMessage = .failed((error as? ArticleFetchError ?? .loadFailed).errorDescription ?? "")
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        switch problem {
        case .empty:
            Text("英文を貼り付けてください")
        case .tooLong:
            Text("長すぎます（\(bodyText.count) / \(PassageInput.maxLength)文字）").foregroundStyle(.red)
        case nil:
            Text("\(bodyText.count) / \(PassageInput.maxLength)文字")
        }
        if case .failed(let message) = services.status {
            Text(message).foregroundStyle(.red)
        }
    }

    /// 二度押しで2回走らないよう、isExtracting はタップと同時に立てる
    private func startExtraction() {
        guard !isExtracting, let pipeline = services.makePipeline(includeBasicWords: includeBasicWords) else { return }
        isExtracting = true
        progressMessage = "単語を抽出中…"
        let body = bodyText
        extractionTask = Task {
            // 抽出の待ち時間に広告を出す（広告を閉じても抽出中なら進捗の表示が残る）
            let extracted = await ExtractionWithAd.run(ad: services.extractionAd) {
                #if DEBUG
                if let demo = ScreenshotSamples.demoExtraction(for: body) {
                    try? await Task.sleep(for: .seconds(1.5))
                    return demo
                }
                #endif
                var extracted = await pipeline.run(body)
                // Apple Intelligence 対応端末では、文章の内容を問う問題も一緒に作って保存する
                let generator = FoundationModelsComprehensionGenerator()
                if !Task.isCancelled && generator.isAvailable && !extracted.items.isEmpty {
                    progressMessage = "文章の質問を作成中…"
                    extracted.comprehension = await ComprehensionBuilder(passage: body).buildAll(using: generator)
                }
                return extracted
            }
            isExtracting = false
            guard !Task.isCancelled else { return }
            result = extracted
        }
    }
}
