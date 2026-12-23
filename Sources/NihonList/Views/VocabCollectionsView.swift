import SwiftUI

/// 词汇精选合集（社区开源 Kotoba JLPT 核心词）：列表入口。
struct VocabCollectionsView: View {
    var onPlanStarted: (() -> Void)? = nil
    private let collections = VocabStore.shared.collections

    var body: some View {
        List {
            ForEach(collections) { collection in
                NavigationLink {
                    VocabCollectionDetailView(collection: collection, onPlanStarted: onPlanStarted)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(collection.name)
                            .font(.system(size: 16))
                        Text("\(collection.ids.count) 词")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .navigationTitle("精选合集")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 单个词汇合集：发音 / 查词 / 生词本星标，与全词库搜索行操作一致。
struct VocabCollectionDetailView: View {
    @EnvironmentObject var store: AppStore
    let collection: VocabCollection
    var onPlanStarted: (() -> Void)? = nil

    @State private var detailWord: VocabWord?
    @State private var showPlanSetup = false

    private var words: [VocabWord] {
        collection.ids.compactMap { VocabStore.shared.word($0) }
    }

    private var plan: PlanProgress? { store.plan(forCollection: collection.id) }
    private var isActivePlan: Bool { store.activeCollectionID == collection.id && plan != nil }

    private var studyTitle: String {
        guard let plan else { return "用这个合集记单词" }
        return isActivePlan ? "当前单词计划 · 第 \(plan.currentDay) 天" : "继续记单词 · 第 \(plan.currentDay) 天"
    }

    var body: some View {
        List {
            Section {
                Button {
                    studyAction()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: plan == nil ? "book" : "book.fill")
                            .font(.system(size: 17))
                            .foregroundColor(.brandAccent)
                        Text(studyTitle)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.primary)
                        Spacer(minLength: 6)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Color.secondary.opacity(0.5))
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if !collection.note.isEmpty {
                Section {
                    Text(collection.note)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Section("\(words.count) 词") {
                ForEach(words) { word in
                    HStack(spacing: 10) {
                        Button {
                            detailWord = word
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(word.w)
                                        .font(.system(size: 17, weight: .medium))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                    if word.k != word.w {
                                        Text(word.k)
                                            .font(.system(size: 12))
                                            .foregroundColor(.secondary)
                                    }
                                    if let p = word.p, !p.isEmpty {
                                        Text(p)
                                            .font(.system(size: 12))
                                            .foregroundColor(.secondary)
                                    }
                                }
                                Text(store.meaning(for: word))
                                    .font(.system(size: 14))
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            if store.isStarred(word.id) {
                                store.unstar(word)
                            } else {
                                store.star(word)
                            }
                            ToolHaptic.tap()
                        } label: {
                            Image(systemName: store.isStarred(word.id) ? "star.fill" : "star")
                                .font(.system(size: 17))
                                .foregroundColor(store.isStarred(word.id) ? .orange : .secondary)
                                .frame(width: 36, height: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(store.isStarred(word.id) ? "移出生词本" : "加入生词本")
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .navigationTitle(collection.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $detailWord) { word in
            DictionarySheet(word: word)
        }
        .sheet(isPresented: $showPlanSetup) {
            CollectionPlanSetupSheet(
                kind: .words,
                collectionName: collection.name,
                total: words.count
            ) { listCount, sequential, preset in
                store.updateSettings { $0.studyModeRaw = StudyMode.words.rawValue }
                _ = store.startCollectionPlan(
                    collectionID: collection.id,
                    totalLists: listCount,
                    sequential: sequential,
                    reviewOffsets: preset.offsets
                )
                onPlanStarted?()
            }
        }
    }

    private func studyAction() {
        if plan != nil {
            store.updateSettings { $0.studyModeRaw = StudyMode.words.rawValue }
            store.switchCollection(collection.id)
            onPlanStarted?()
        } else {
            showPlanSetup = true
        }
    }
}
