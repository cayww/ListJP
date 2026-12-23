import SwiftUI
import UniformTypeIdentifiers

/// 自定义词单列表 + CSV/TSV 导入入口，供计划设置页与设置页复用。
struct CustomDeckSection: View {
    @EnvironmentObject var store: AppStore
    var selectedDeckID: String? = nil
    var onSelect: (CustomDeck) -> Void

    @State private var showImporter = false
    @State private var importError: String?

    var body: some View {
        Section("自定义词单") {
            ForEach(store.state.customDecks) { deck in
                Button {
                    onSelect(deck)
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(deck.name)
                                .font(.system(size: 17))
                                .foregroundColor(.primary)
                            Text("\(deck.words.count) 词")
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                        }
                        Spacer(minLength: 8)
                        if selectedDeckID == deck.id {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 20))
                                .foregroundColor(.brandAccent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button {
                showImporter = true
            } label: {
                Label("导入 CSV / TSV 词表", systemImage: "square.and.arrow.down")
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText],
            allowsMultipleSelection: false
        ) { result in
            handleImport(result)
        }
        .alert("导入词表", isPresented: Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            importError = error.localizedDescription
        case .success(let urls):
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let parsed = try DeckCSVParser.parseFile(at: url, defaultName: "自定义词单")
                guard !parsed.rows.isEmpty else {
                    importError = "没有读取到有效词条，请检查格式（单词,假名,释义）。"
                    return
                }
                if let deck = store.addCustomDeck(name: parsed.name, rows: parsed.rows) {
                    onSelect(deck)
                } else {
                    importError = "没有读取到有效词条。"
                }
            } catch {
                importError = error.localizedDescription
            }
        }
    }
}
