import SwiftUI

/// 语法本：星标加入语法本的全部语法；点击查看详情，右滑移出。
struct GrammarBookView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var detailPoint: GrammarPoint?
    @State private var pendingRemove: GrammarPoint?

    private var points: [GrammarPoint] { store.starredGrammarPoints() }

    var body: some View {
        NavigationStack {
            Group {
                if points.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "star")
                            .font(.system(size: 38))
                            .foregroundColor(.secondary)
                        Text("语法本为空")
                            .font(.system(size: 17, weight: .medium))
                        Text("在语法详情或记语法左滑可加入语法本")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        Section {
                            ForEach(points) { point in
                                Button {
                                    detailPoint = point
                                } label: {
                                    HStack(spacing: 6) {
                                        GrammarRow(point: point, showsLevel: true)
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(Color.secondary.opacity(0.5))
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        pendingRemove = point
                                    } label: {
                                        Label("移出", systemImage: "star.slash")
                                    }
                                    .tint(.red)
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .listSectionSpacing(8)
                }
            }
            .navigationTitle("语法本（\(points.count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $detailPoint) { point in
                NavigationStack {
                    GrammarDetailView(point: point)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("完成") { detailPoint = nil }
                            }
                        }
                }
                .presentationDragIndicator(.visible)
            }
        }
        .presentationDragIndicator(.visible)
        .confirmationDialog(
            "移出语法本？",
            isPresented: Binding(
                get: { pendingRemove != nil },
                set: { if !$0 { pendingRemove = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingRemove
        ) { point in
            Button("移出", role: .destructive) {
                store.toggleGrammarStarred(point.id)
                ToolHaptic.tap()
                pendingRemove = nil
            }
            Button("取消", role: .cancel) { pendingRemove = nil }
        } message: { point in
            Text("「\(point.pattern)」将从语法本移除。")
        }
    }
}
