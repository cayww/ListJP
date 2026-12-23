import SwiftUI

struct PronunciationSettingsView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var audioCache = AudioCache.shared

    @State private var cachedAudioCount: Int = AudioCache.shared.cachedCount
    @State private var offlineCachedCount: Int = AudioCache.shared.cachedCount(for: AudioCache.shared.selectedSourceID)
    @State private var confirmClearCache = false
    @State private var confirmDownloadAll = false

    private var settings: AppSettings { store.settings }

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    AudioSourcesView()
                } label: {
                    HStack {
                        Text("当前音源")
                        Spacer()
                        Text(audioCache.selectedSource.name)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                HStack {
                    Text("已缓存音频")
                    Spacer()
                    Text("\(cachedAudioCount) 个")
                        .foregroundColor(.secondary)
                    Button("清除") {
                        confirmClearCache = true
                    }
                    .font(.system(size: 15))
                    .buttonStyle(.borderless)
                    .disabled(cachedAudioCount == 0 || audioCache.isDownloadingAll)
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("离线下载")
                        Spacer()
                        if audioCache.isDownloadingAll {
                            Text(audioCache.downloadAllPhase ?? "\(audioCache.downloadAllCompleted) / \(audioCache.downloadAllTotal)")
                                .font(.system(size: 15))
                                .monospacedDigit()
                                .foregroundColor(.secondary)
                            Button(audioCache.isCancellingDownload ? "取消中" : "取消") {
                                audioCache.cancelDownloadAll()
                            }
                            .font(.system(size: 15))
                            .buttonStyle(.borderless)
                            .disabled(audioCache.isCancellingDownload)
                        } else {
                            Text("\(offlineCachedCount) / \(VocabStore.shared.words.count)")
                                .font(.system(size: 15))
                                .monospacedDigit()
                                .foregroundColor(.secondary)
                            Button("下载全部") {
                                confirmDownloadAll = true
                            }
                            .font(.system(size: 15))
                            .buttonStyle(.borderless)
                            .disabled(offlineCachedCount >= VocabStore.shared.words.count)
                        }
                    }
                    if audioCache.isDownloadingAll && audioCache.downloadAllTotal > 0 {
                        ProgressView(
                            value: Double(audioCache.downloadAllCompleted),
                            total: Double(audioCache.downloadAllTotal)
                        )
                        .tint(.brandAccent)
                    }
                }
            } header: {
                Text("真人发音")
            }

            Section {
                HStack {
                    Text("语速")
                    Slider(value: Binding(
                        get: { settings.speechRate },
                        set: { v in store.updateSettings { $0.speechRate = v } }
                    ), in: 0.25...0.65)
                    Text(String(format: "%.2f", settings.speechRate))
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .frame(width: 38, alignment: .trailing)
                        .monospacedDigit()
                }
                Button {
                    SpeechService.shared.speak("こんにちは", language: "ja-JP", rate: Float(settings.speechRate))
                } label: {
                    Label("试听系统发音（こんにちは）", systemImage: "speaker.wave.2.fill")
                }
            } header: {
                Text("系统发音")
            }
        }
        .navigationTitle("发音")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "清除已缓存音频？",
            isPresented: $confirmClearCache,
            titleVisibility: .visible
        ) {
            Button("清除", role: .destructive) {
                AudioCache.shared.clearCache()
                cachedAudioCount = 0
                offlineCachedCount = 0
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将删除本机已缓存的 \(cachedAudioCount) 个音频文件。")
        }
        .confirmationDialog(
            "下载全部音频？",
            isPresented: $confirmDownloadAll,
            titleVisibility: .visible
        ) {
            Button("下载") {
                audioCache.downloadAll(ids: VocabStore.shared.words.map(\.id))
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将下载当前「\(audioCache.selectedSource.name)」的全部音频，建议使用 Wi-Fi。")
        }
        .onAppear {
            cachedAudioCount = AudioCache.shared.cachedCount
            offlineCachedCount = AudioCache.shared.cachedCount(for: audioCache.selectedSourceID)
        }
        .onChange(of: audioCache.selectedSourceID) { _, _ in
            offlineCachedCount = AudioCache.shared.cachedCount(for: audioCache.selectedSourceID)
        }
        .onChange(of: audioCache.isDownloadingAll) { _, _ in
            offlineCachedCount = AudioCache.shared.cachedCount(for: audioCache.selectedSourceID)
            cachedAudioCount = AudioCache.shared.cachedCount
        }
    }
}
