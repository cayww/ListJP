# 参与贡献

感谢你愿意改进 NihonList。项目规模不大，提交前请先读一遍下面的约定。

## 开发环境

- iOS 17+，Swift 5 语言模式（`Package.swift` 中声明 `swiftLanguageModes: [.v5]`）
- 构建工具：Linux / WSL 上使用 [xtool](https://github.com/xtool-org/xtool) 2.0 beta，macOS 上也可以直接用 Xcode 打开 `NihonList.xcworkspace`
- 不需要第三方 Swift 包；界面基于 SwiftUI，音频播放使用 AVFoundation

```bash
# 编译
xtool dev build

# 安装到已连接设备（需要先完成 xtool 的签名配置）
xtool dev run --udid <UDID> --usb
```

## 可以贡献什么

- 日语词条勘误、例句补充：先确认数据来源许可允许修改与再分发（CC BY-NC 4.0）
- 新的音源种类：在音频仓库按 `audio/` 的约定新增语义化文件夹与 `source.json`，不需要改 App 代码
- 界面细节、可访问性（Dynamic Type、VoiceOver）、性能改进
- 文档、构建脚本、Issue 模板等工程化改进

## 代码约定

- 保持 SwiftUI 原生组件与系统字体，避免自定义过度装饰；界面以系统分组、留白与层级为主
- 文案直接说明功能，不使用空洞口号；界面字号尽量使用 15pt 及以上，避免堆叠小号说明文字
- 新文件按职责放入 `Sources/NihonList/` 下的 `App/`、`Models/`、`Services/`、`Views/`、`Theme/`
- 不提交构建产物、签名文件、个人设备信息或任何凭据（见 `.gitignore`）
- 提交前至少运行 `xtool dev build` 确认编译通过

## 资源与许可

- 向仓库提交代码即表示你同意以 MIT 许可发布你的贡献
- **不要**提交无权使用的图片、字体、词典数据、音频或受版权保护的界面素材
- 词库与音频受 CC BY-NC 4.0 约束，不得用于商业目的；新增内容需在 `THIRD_PARTY_NOTICES.md` 中注明来源

## 提交 Pull Request

1. 从 `main` 拉出分支，保持改动聚焦
2. 说明改动内容、验证方式和关联 Issue
3. 确认没有混入无关文件或格式化噪声
4. 界面改动最好附上截图（亮色/暗色各一张更佳）

提交 Issue 前请先搜索是否已有相同问题；安全问题请按 `SECURITY.md` 私下报告。
