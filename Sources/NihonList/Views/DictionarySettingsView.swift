import SwiftUI

/// 在线词典设置：点按行切换启用，编辑模式下拖动排序或删除自定义词典。
struct DictionarySettingsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.editMode) private var editMode

    @State private var showAdd = false
    @State private var newName = ""
    @State private var newURL = ""
    @State private var errorText: String?

    private var isEditing: Bool { editMode?.wrappedValue.isEditing == true }

    var body: some View {
        List {
            Section {
                ForEach(store.settings.dictionaries) { dict in
                    Button {
                        guard !isEditing else { return }
                        toggle(dict)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: dict.enabled ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 21))
                                .foregroundColor(dict.enabled ? .brandAccent : Color.secondary.opacity(0.45))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(dict.name)
                                    .font(.system(size: 16))
                                    .foregroundColor(.primary)
                                Text(dict.url)
                                    .font(.system(size: 14))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .deleteDisabled(dict.builtin)
                    .padding(.vertical, 2)
                }
                .onMove { from, to in
                    store.updateSettings { $0.dictionaries.move(fromOffsets: from, toOffset: to) }
                }
                .onDelete { offsets in
                    let current = store.settings.dictionaries
                    let deletable = offsets.filter { idx in
                        idx < current.count && !current[idx].builtin
                    }
                    store.updateSettings { s in
                        for idx in deletable.sorted(by: >) {
                            s.dictionaries.remove(at: idx)
                        }
                    }
                }
            } header: {
                Text("已启用 \(store.settings.dictionaries.filter(\.enabled).count) 个")
            }

            Section {
                Button {
                    newName = ""
                    newURL = ""
                    errorText = nil
                    showAdd = true
                } label: {
                    Label("添加在线词典", systemImage: "plus.circle")
                }
            }
        }
        .navigationTitle("在线词典")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
        }
        .alert("添加在线词典", isPresented: $showAdd) {
            TextField("名称", text: $newName)
            TextField("链接（用 @word@ 代替单词）", text: $newURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("添加") { addDictionary() }
            Button("取消", role: .cancel) {}
        } message: {
            Text(errorText ?? "例如：https://www.google.com/search?q=@word@")
        }
    }

    private func toggle(_ dict: OnlineDictionary) {
        store.updateSettings { s in
            guard let idx = s.dictionaries.firstIndex(where: { $0.id == dict.id }) else { return }
            s.dictionaries[idx].enabled.toggle()
        }
    }

    private func addDictionary() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = newURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            errorText = "名称不能为空，请重新添加。"
            showAdd = true
            return
        }
        guard url.contains("@word@"), URL(string: url.replacingOccurrences(of: "@word@", with: "test")) != nil else {
            errorText = "链接需包含 @word@ 且为合法 URL，请重新添加。"
            showAdd = true
            return
        }
        store.updateSettings { s in
            s.dictionaries.append(OnlineDictionary(id: UUID().uuidString, name: name, url: url, enabled: true, builtin: false))
        }
    }
}
