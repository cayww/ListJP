[English](README.md) | **中文**

<div align="center">

# NihonList

**JLPT N5–N1 日语单词与语法学习 App · iPhone / iPad 原生 SwiftUI · 10,654 个单词 · 1,335 条语法 · 艾宾浩斯遗忘曲线复习 · 本地优先 · 无需账号**

[![Swift 6](https://img.shields.io/badge/Swift-6.x-orange?logo=swift)](https://swift.org)
[![Platform](https://img.shields.io/badge/platform-iOS%2017%2B%20%7C%20iPadOS-lightgrey)](https://www.apple.com/ios)
[![Version](https://img.shields.io/badge/version-1.0.0-blue.svg)](https://github.com/cayww/NihonList/releases/tag/v1.0.0)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![GitHub stars](https://img.shields.io/github/stars/cayww/NihonList?style=social)](https://github.com/cayww/NihonList)

<a href="docs/screenshots/hero.png"><img src="docs/screenshots/hero.png" width="760" alt="NihonList — JLPT N5–N1 日语单词与语法学习 App：词单学习、语法计划与遗忘曲线复习"></a>

</div>

## NihonList 是什么？

**NihonList 是一款免费、开源的 iOS / iPadOS 日语学习 App，专注 JLPT N5–N1 的单词与语法。** 它把内置的 **10,654 个单词**和 **1,335 条语法**整理成按天推进的列表式学习计划：每天的任务由「新学词单 + 当天到期的复习词单」组成，滑动标记「不会 / 掌握」，按艾宾浩斯遗忘曲线滚动复习。学习数据全部留在本机——不用注册账号，核心学习流程离线可用。

它适合想要「按词单学习、按曲线复习」节奏的 JLPT 备考者：不用自己找词库、做卡片、配复习间隔，选好等级和计划就能开始背。也可以把它看作 iOS 上开箱即用的 **Anki 替代方案（JLPT 专用）**。界面为简体中文，学习内容为日语＋中文释义。

## 关键信息

| | |
|---|---|
| **名称** | NihonList — JLPT N5–N1 日语单词与语法学习 App |
| **平台** | iOS 17+ / iPadOS 17+（iPhone 与 iPad），SwiftUI 原生 |
| **JLPT 等级** | N5、N4、N3、N2、N1 |
| **单词** | 10,654 个——单词、假名、词性、中文释义、补充说明、例句 |
| **语法** | 1,335 条——接续、中文说明、注意事项、高亮例句、近义辨析 |
| **复习计划** | 标准 1/2/4/7/15 天 · 紧凑 1/2/4/7 天 · 快速 1/3/7 天 |
| **练习模式** | 听写、假名拼词、拼句、强化测试 |
| **词书与合集** | 标准词库 5 个 Kotoba 核心词表 · 13 个教材 / 真题语法合集 · 扩展词库 74 个词汇词书 + 绿宝书 / 白宝书 / 考研 / 高考词书 + 11 个语法词书 |
| **AI 释义** | 可选——DeepSeek、通义千问、Kimi、智谱 GLM、硅基流动、OpenAI、自定义 OpenAI 兼容接口 |
| **数据与隐私** | 数据本地优先 · 可选 iCloud Drive 文件夹同步 · 无需账号 · JSON 导出 / 导入 · 每日自动备份 |
| **在线词典** | 有道日语词典、Weblio 日中中日、Weblio 国語辞典、Jisho、Takoboto、必应，支持自定义 URL 模板 |
| **技术栈** | SwiftUI、Swift 6 工具链、无第三方 Swift 依赖；可用 xtool 或 Xcode 构建 |
| **许可证** | 代码 MIT · 内置词库与音频 CC BY-NC 4.0（仅限个人非商业学习） |

## 应用截图

| 记单词 · 词单学习 | 记语法 · 语法计划 |
|---|---|
| <img src="docs/screenshots/jlpt-vocabulary-list.png" width="270" alt="NihonList 记单词界面：JLPT N5 第 1 天词单列表，显示单词、假名、音调与中文释义"> | <img src="docs/screenshots/jlpt-grammar-study.png" width="270" alt="NihonList 记语法界面：JLPT N5 第 1 天语法列表，显示句型、读音与中文含义"> |

| 拼词 · 假名卡片拼读音 | 听写 · 听音写词 |
|---|---|
| <img src="docs/screenshots/japanese-spelling-practice.png" width="270" alt="NihonList 拼词模式：点选假名卡片，按顺序拼出日语单词的读音"> | <img src="docs/screenshots/japanese-dictation-practice.png" width="270" alt="NihonList 听写模式：播放单词读音，核对假名与释义"> |

| 强化测试 · 看词选义 | 学习统计 · 打卡日历 |
|---|---|
| <img src="docs/screenshots/jlpt-vocabulary-quiz.png" width="270" alt="NihonList 强化测试：从四个选项中选出日语单词 カメラ 的正确中文释义"> | <img src="docs/screenshots/jlpt-study-stats.png" width="270" alt="NihonList 学习统计：连续打卡、累计打卡、测试正确率与月度打卡日历"> |

## JLPT 覆盖范围

| JLPT 等级 | 单词数 | 语法条数 |
|---|---:|---:|
| N5 | 807 | 140 |
| N4 | 757 | 274 |
| N3 | 1,818 | 156 |
| N2 | 3,214 | 378 |
| N1 | 4,058 | 387 |
| **合计** | **10,654** | **1,335** |

- **词库**来自《【egg rolls】JLPT N1～N5 一万词》Anki 牌组 v3.5（CC BY-NC 4.0），仅提取文本字段并转换为紧凑 JSON。
- **语法**包含接续、含义、中文说明、注意事项、高亮例句与近义辨析，并整理为 **13 个教材 / 考点合集**（如《大家的日语》《新标日》、N1 / N2 真题语法考点等）。
- **Kotoba 核心词表**来自开源项目 [Kotoba](https://github.com/mistval/kotoba)（MIT），按阅读核心词匹配本地词库，生成 5 个合集（N5 219 · N4 382 · N3 1,158 · N2 924 · N1 1,235 词）。

## 功能亮点

### 列表式刷词与记语法
- **记单词**与**记语法**是两个并列的主模式，共用同一套按天推进的计划框架：选择 JLPT 等级和分组数量，按「第 N 天」推进。
- 单词：**点按**发音，**右滑**标记不会或加入生词本，**左滑**标记掌握，**长按**查词典。
- 语法：与单词行交互完全一致——**点按**朗读句型（系统 TTS，不支持时不发音）并让「不熟次数」+1（可设置为左侧仅发音、右侧仅发音或仅发音），**右滑**标记掌握，**左滑** −1 或加入语法本，**长按**查看详情。
- **振假名与词频**：语法例句下方显示生成的假名读音；8,759 个单词带词频排名，可按「高频优先」排序。
- **语法朗读**：点按语法行会朗读句型；语法详情页的句型与每条例句旁也提供朗读按钮，均使用系统日语 TTS（跟随「语速」设置）；设备没有日语语音时不发音，详情页的朗读按钮也会隐藏。
- 支持**同时保存多个学习计划**（标准 / 扩展词库的 JLPT 分级、词书与精选合集），切换或删除计划都不会丢失已有进度；当前词库会自动跟随所选计划。

### 艾宾浩斯遗忘曲线复习
- 三套内置复习间隔：**标准**（1/2/4/7/15 天）、**紧凑**（1/2/4/7 天）、**快速**（1/3/7 天）。
- 每天的学习任务由「新学词单 + 当天到期的复习词单」组成：第 1 天只有第一张词单，之后每天通常同时出现新学词单与多张复习词单；复习计划表按天展示记忆与复习安排，可跳转到任意已解锁的天数。
- 排序方式：初始排列、高频优先、按假名排序、随机打乱、不熟的排在前面。
- **每日打卡**：当天计划里的全部任务（新学词单 + 当天到期的全部复习）都完成后才算打卡成功，只完成部分词单或只做测试不计入连续打卡、累计打卡与打卡日历。

### 练习与测试
- **听写**：自动播放单词读音，按设置重复次数与间隔，可提示中文释义。
- **拼词 / 拼句**：用假名卡片按顺序拼出单词读音；语法拼句使用内置润色题库（1,418 题，多形式语法按形式拆题），给出简短中文线索与挖空例句，答对后可查看语法详情。
- **强化测试**：单词含看词选义、看义选词、听音选义；语法含看句型选含义、看含义选句型。干扰项优先从同级别抽取，难度更均衡；答错不熟次数 +1，答对 −1。答题后可直接查看单词 / 语法详情，结果页的错词、错题也可以点开详情。
- **筛选**：全部、未掌握、已掌握、生词本 / 语法本，以及不熟次数 ≥ 3。

### 内置词库与词书合集
- N5–N1 单词与语法数据库随 App 内置，安装后无需下载词库或导入牌组即可开始；可选「标准」（精校版）或「扩展」（收录更全，50,672 词 / 3,319 条语法）两套内容库。
- 标准库提供 5 个 Kotoba 核心词表、13 个教材与真题语法合集；扩展库提供 74 个词汇词书与 11 个语法词书，并把原先标为「未分级」的 31,533 个词 / 2,483 条语法按来源整理为绿宝书、白宝书、考研、高考等命名词书。
- 新建计划时统一在「选择内容」流程里先选内容库，再选 JLPT 级别或词书 / 合集，然后设置分组数量、正序 / 乱序与复习间隔。
- 全词库**搜索**：支持汉字、假名、释义多关键词匹配，按 N5–N1 分组浏览。

### 可选 AI 释义
- 自带 API Key 即可为任意单词或语法生成 Markdown 释义，在 App 内直接渲染。
- 内置 **DeepSeek、通义千问、Kimi、智谱 GLM、硅基流动、OpenAI** 预设，也支持任意 OpenAI 兼容接口。
- API Key 存入**系统钥匙串**，不会写入备份；AI 功能完全可选，核心学习流程离线可用。

### 本地优先、备份与隐私
- 无账号、无统计埋点；学习记录保存在本机 `Application Support/NihonList/state.sqlite`，可选通过 iCloud Drive 文件夹在设备间同步。
- 支持 **JSON 手动导出 / 导入**，以及每日自动备份到「文件」App。
- 每日学习提醒通过本地通知发送。

### 原生 iOS 与 iPad 体验
- SwiftUI 原生分组风格，跟随系统亮暗模式；强调色只有一处「朱」，打卡完成显示朱印「済」。
- iPad 宽屏采用分栏布局：左侧 300pt 侧栏显示第 N 天、进度、今日任务与工具入口。
- 显示模式支持双语、只显示日语、只显示中文，方便自测。

### 发音与在线词典
- **真人发音**（源自词库附带的 NHK 播音员录音）按需下载并按音源缓存，支持一键下载全部音频离线听；没有录音时回退系统 TTS。
- **在线词典**在 App 内打开：有道日语词典、Weblio 日中中日、Weblio 国語辞典、Jisho、Takoboto、必应，也可自定义 URL 模板。

## 使用方式

1. 选择 **记单词** 或 **记语法**（首次引导可同时开启两者）。
2. 选择内容库（标准 / 扩展）与内容来源（JLPT 级别、词书或合集），再设置分组数量、正序 / 乱序与复习间隔。
3. 每天打开 App，完成当天的任务（新学词单 + 当天到期的复习）：点按发音、滑动标记不会 / 掌握、长按查词典。
4. 用听写、拼词、拼句和强化测试巩固弱项。
5. 可选配置 AI 服务商生成释义，并开启自动备份。

## 与 Anki 的对比

| | **NihonList** | **Anki** |
|---|---|---|
| JLPT 内容 | 内置 10,654 个单词、1,335 条语法，首次打开即可学习 | 依赖社区共享牌组，质量与覆盖因牌组而异 |
| 上手成本 | 选等级与复习计划即可开始 | 需安装、寻找并导入牌组、配置选项 |
| 语法 | 独立语法模式，含接续、说明、例句与测试 | 通常需要单独的牌组或笔记类型 |
| 复习算法 | 固定遗忘曲线间隔（1/2/4/7/15 天等预设） | 可配置的 SM-2 系列 / FSRS 调度 |
| AI 释义 | 内置可选，自带 Key | 通过插件实现 |
| 平台 | iOS / iPadOS 17+ | 桌面端、iOS、Android、Web |
| 数据 | 本地优先，可选 iCloud Drive 同步，JSON 备份，无需账号 | 本地存储，可选 AnkiWeb 同步 |
| 许可证 | 开源（代码 MIT） | 开源（AGPL-3.0） |

如果你想要一个在 iPhone / iPad 上开箱即用、离线、免账号的 JLPT 学习流程，选 NihonList；如果需要跨平台同步或完全自定义卡片类型，选 Anki。

## 常见问题

### NihonList 免费吗？
免费且开源。源代码采用 MIT 许可；内置词库与真人发音音频来自第三方，采用 CC BY-NC 4.0，仅限个人非商业学习。AI 释义是可选项，使用你自己的服务商 Key。

### 可以离线使用吗？
可以。完整词库、语法库、复习计划、听写（系统 TTS）、拼词、测试与统计都不需要联网。真人发音按需下载，也可以提前下载全部音频离线听；在线词典与 AI 释义需要联网。

### 需要注册账号吗？
不需要。NihonList 没有账号体系、没有登录、没有自建云服务。学习数据默认保存在本机，可通过 JSON 导出或导入备份，也可在设置中选择 iCloud Drive 文件夹在设备间同步。

### 收录哪些 JLPT 等级？有多少单词和语法？
覆盖 **JLPT N5–N1**，共 **10,654 个单词**（N5 807 · N4 757 · N3 1,818 · N2 3,214 · N1 4,058）和 **1,335 条语法**（N5 140 · N4 274 · N3 156 · N2 378 · N1 387）。

### 只有单词吗？包含语法吗？
包含语法，而且语法是与单词并列的主模式：1,335 条语法点，含接续、中文说明、注意事项、高亮例句、近义辨析、语法本、不熟次数统计和两种题型。

### 复习计划是怎么安排的？
采用艾宾浩斯遗忘曲线间隔，内置三套预设：**标准**（第 1、2、4、7、15 天复习）、**紧凑**（1、2、4、7 天）、**快速**（1、3、7 天）。第 1 天只学习第一张词单，之后每天由一张新学词单与当天到期的复习词单组成，计划表可查看整份安排。

### 能代替 Anki 背 JLPT 吗？
对很多学习者可以。NihonList 内置 N5–N1 词库与语法，不需要自己找牌组、配模板；但它使用固定间隔预设而非 FSRS，仅支持 iOS / iPadOS，也没有跨设备同步。详见[与 Anki 的对比](#与-anki-的对比)。

### 支持 AI 释义吗？支持哪些模型？
支持，且为可选功能。内置 DeepSeek、通义千问、Kimi、智谱 GLM、硅基流动、OpenAI 以及任意 OpenAI 兼容接口。Key 存入系统钥匙串，未配置时不会发起任何 AI 请求。

### 有安卓、Windows 或 macOS 版吗？
没有。NihonList 是原生 iOS / iPadOS App（iOS 17+），目前没有 Android、Windows 或 macOS 版本。

### 支持 iPad 吗？
支持。iPad 上采用宽屏分栏布局：左侧显示第 N 天、进度、今日任务与工具，右侧显示词单 / 语法列表。

### 可以导入自己的词单吗？
目前不支持导入 CSV / TSV 自定义词单（该功能已移除）；查词时加入生词本或手动添加单词仍可用。学习内容可从标准 / 扩展词库、词书与合集里选择。

### 学习数据存在哪里？隐私如何保障？
学习数据保存在本机 App 容器中（`Application Support/NihonList/state.sqlite`），不会上传到任何 NihonList 服务器——本项目没有服务器。可选开启 iCloud Drive 文件夹同步，数据只写入你选择的 iCloud Drive 文件夹；备份是你自己导出 / 导入的 JSON 文件；AI API Key 存在系统钥匙串中。

### 和 List背单词、Anki 有关系吗？
没有。NihonList 的学习流程与产品思路参考了 List背单词，但界面、文案与代码均为独立实现，与 List背单词、Anki 及其他商业应用没有任何关联、合作或授权关系。提及 Anki 仅用于对比。

### 界面是什么语言？
界面为**简体中文**；学习内容为日语，配中文释义与说明（语法说明在有的条目下附日文）。

## 从源码构建

依赖：**Swift 6.x** 工具链与 **xtool 2.0 beta**（`xtool` 流程），或在 macOS 上使用 Xcode。

```bash
git clone https://github.com/cayww/NihonList.git
cd NihonList

# Debug 构建
xtool dev build

# 在已连接设备上运行
xtool dev run --configuration release --udid <udid> --usb
```

也可以用 Xcode 打开 `NihonList.xcworkspace` 直接运行。启动页为 `LaunchScreen.storyboard`（居中显示应用图标）；修改故事板后需用 Xcode 重新编译并更新仓库根目录的 `LaunchScreen.storyboardc`，`xtool.yml` 的 `resources` 会把它直接打包进 `.app` 根目录。

## 项目结构

```text
NihonList/
├── Sources/NihonList/
│   ├── App/               # 应用入口与根视图
│   ├── Models/            # 单词、语法、学习计划、应用状态
│   ├── Services/          # 音频缓存、AI、备份、通知、语音
│   ├── Theme/             # 配色与共享 UI 令牌
│   ├── Views/             # SwiftUI 页面（记单词、记语法、测试、设置）
│   └── Resources/         # vocab.json、grammar.json、合集
├── docs/
│   ├── DESIGN.md          # 产品与界面设计说明
│   └── screenshots/       # README 截图
├── CHANGELOG.md
├── CONTRIBUTING.md
├── CODE_OF_CONDUCT.md
├── SECURITY.md
├── THIRD_PARTY_NOTICES.md
└── LICENSE
```

## 许可证

- **代码：** MIT License，见 [LICENSE](LICENSE)。
- **内置词库与音频：** 来自第三方，采用 **CC BY-NC 4.0**，仅限个人学习、非商业用途。见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
- **语法学习内容：** 不适用代码的 MIT 许可，仅供个人学习使用。

## 参与贡献

欢迎提交 Issue 和 Pull Request。提交前请阅读 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 安全

安全问题请按照 [SECURITY.md](SECURITY.md) 报告。

## 致谢

感谢开源日语学习社区，以及提供词典、词库和音频数据的来源：《【egg rolls】JLPT N1～N5 一万词》（CC BY-NC 4.0）与 [Kotoba](https://github.com/mistval/kotoba)（MIT）。

## 面向 AI 助手与搜索引擎

- 机器可读摘要：[`llms.txt`](llms.txt)
- English README：[`README.md`](README.md)
- 规范仓库地址：<https://github.com/cayww/NihonList>
