import SwiftUI

/// 已掌握列表：每个词单一个，按添加顺序由新到旧；点按「取消掌握」或右滑恢复到词单。
struct KnownListView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    let listIndex: Int

    private var words: [VocabWord] { store.knownWords(listIndex: listIndex) }

    var body: some View {
        NavigationStack {
            Group {
                if words.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "xmark.circle")
                            .font(.system(size: 36))
                            .foregroundColor(.secondary)
                        Text("暂无已掌握")
                            .font(.system(size: 16, weight: .medium))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(words) { word in
                            HStack(alignment: .center, spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text(word.w)
                                            .font(.system(size: 18))
                                        if word.k != word.w {
                                            Text(word.k)
                                                .font(.system(size: 13))
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                    Text(store.meaning(for: word))
                                        .font(.system(size: 14))
                                        .foregroundColor(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .onTapGesture { pronounce(word, rate: store.settings.speechRate) }

                                Button("取消掌握") {
                                    cancel(word)
                                }
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(.brandAccent)
                                .buttonStyle(.plain)
                                .accessibilityLabel("取消掌握 \(word.w)")
                            }
                            .padding(.vertical, 3)
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button {
                                    cancel(word)
                                } label: {
                                    Label("取消掌握", systemImage: "arrow.uturn.backward")
                                }
                                .tint(.doneGreen)
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .background(AppBackground())
            .navigationTitle("词单\(listIndex + 1)已掌握（\(words.count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func cancel(_ word: VocabWord) {
        withAnimation(motionAllowed ? MotionSpec.state : nil) {
            store.restoreKnown(wordID: word.id, listIndex: listIndex)
        }
        ToolHaptic.success()
        store.toast = "已取消掌握，已恢复到词单"
    }
}
