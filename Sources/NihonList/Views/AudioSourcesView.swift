import SwiftUI

/// 音源列表：展示从 Gitee 仓库自动发现的音源文件夹，可切换当前使用的音源。
struct AudioSourcesView: View {
    @ObservedObject private var cache = AudioCache.shared

    var body: some View {
        List {
            Section {
                ForEach(cache.sources) { source in
                    Button {
                        cache.selectSource(id: source.id)
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(source.name)
                                    .foregroundColor(.primary)
                                if let detail = source.detail, !detail.isEmpty {
                                    Text(detail)
                                        .font(.footnote)
                                        .foregroundColor(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            Spacer()
                            if source.id == cache.selectedSourceID {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundColor(.brandBlue)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("可用音源")
            } footer: {
                if let error = cache.lastRefreshError {
                    Text(error)
                        .foregroundColor(.red)
                }
            }

            Section {
                Button {
                    cache.refreshSources()
                } label: {
                    HStack(spacing: 8) {
                        Label("重新检查音源", systemImage: "arrow.clockwise")
                        Spacer(minLength: 8)
                        ZStack {
                            if cache.isRefreshing {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                        .frame(width: 18, height: 18)
                    }
                }
                .disabled(cache.isRefreshing)
            }
        }
        .navigationTitle("音源")
        .navigationBarTitleDisplayMode(.inline)
    }
}
