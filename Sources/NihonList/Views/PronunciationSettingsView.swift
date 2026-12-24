import SwiftUI

struct PronunciationSettingsView: View {
    @EnvironmentObject var store: AppStore

    private var settings: AppSettings { store.settings }

    var body: some View {
        Form {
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
            } footer: {
                Text("只影响系统 TTS 朗读。单词真人发音与 TTS 合成音频的离线下载在「存储空间」中管理。")
            }
        }
        .navigationTitle("发音")
        .navigationBarTitleDisplayMode(.inline)
    }
}
