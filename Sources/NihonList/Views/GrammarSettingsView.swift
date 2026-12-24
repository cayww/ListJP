import SwiftUI

/// 语法设置：只保留显示与点击偏好。学习计划与学习数据分别收在「学习计划」与「学习数据」页面。
struct GrammarSettingsView: View {
    @EnvironmentObject var store: AppStore
    var onClose: (() -> Void)? = nil

    private var settings: AppSettings { store.settings }

    var body: some View {
        Form {
            Section {
                Picker("显示模式", selection: Binding(
                    get: { settings.grammarDisplayMode },
                    set: { value in
                        store.updateSettings { $0.grammarDisplayModeRaw = value.rawValue }
                    }
                )) {
                    ForEach(DisplayMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            } header: {
                Text("显示")
            }

            Section {
                Picker("点击语法行", selection: Binding(
                    get: { settings.grammarTapBehavior },
                    set: { value in
                        store.updateSettings { $0.grammarTapBehaviorRaw = value.rawValue }
                    }
                )) {
                    ForEach(GrammarTapBehavior.allCases) { behavior in
                        Text(behavior.title).tag(behavior)
                    }
                }
            } header: {
                Text("语法行点击")
            } footer: {
                Text(settings.grammarTapBehavior.detail)
            }
        }
        .navigationTitle("语法设置")
        .navigationBarTitleDisplayMode(.inline)
    }
}
