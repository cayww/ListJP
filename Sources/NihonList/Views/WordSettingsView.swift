import SwiftUI

/// 单词设置：只保留显示与点击偏好。学习计划与学习数据分别收在「学习计划」与「学习数据」页面。
struct WordSettingsView: View {
    @EnvironmentObject var store: AppStore
    let onClose: () -> Void

    private var settings: AppSettings { store.settings }

    var body: some View {
        Form {
            Section {
                Picker("显示模式", selection: Binding(
                    get: { settings.displayMode },
                    set: { v in store.updateSettings { $0.displayMode = v } }
                )) {
                    ForEach(DisplayMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                if settings.displayMode != .bilingual {
                    Picker("单语样式", selection: Binding(
                        get: { settings.singleStyle },
                        set: { v in store.updateSettings { $0.singleStyle = v } }
                    )) {
                        ForEach(SingleStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                }
            } header: {
                Text("显示")
            }

            Section {
                Picker("点击单词行", selection: Binding(
                    get: { settings.tapBehavior },
                    set: { v in store.updateSettings { $0.tapBehavior = v } }
                )) {
                    ForEach(TapBehavior.allCases) { b in
                        Text(b.title).tag(b)
                    }
                }
            } header: {
                Text("单词行点击")
            } footer: {
                Text(settings.tapBehavior.detail)
            }
        }
        .navigationTitle("单词设置")
        .navigationBarTitleDisplayMode(.inline)
    }
}
