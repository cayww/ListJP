# GitHub 搜索与 AI 搜索优化指南（SEO / GEO）

本文档记录 NihonList 仓库为提升 **GitHub 站内搜索**、**通用搜索引擎** 与 **AI 搜索 / AI 问答（ChatGPT、Perplexity、DeepSeek、Kimi、豆包、元宝等）** 可见性所做的配置与维护约定。

## 1. 已完成的内容改动

| 文件 | 改动 | 作用 |
|---|---|---|
| `README.md` | 重写为 SEO / GEO 结构：定义段、关键信息表、JLPT 覆盖表、截图区、功能分节、与 Anki 对比、14 条 FAQ、AI 助手入口 | GitHub 搜索索引 README 全文；AI 问答偏好「定义 + 数据表 + 问答」结构 |
| `README.zh-CN.md` | 同步重写为中文结构，覆盖「日语背单词 / 日语语法 / 艾宾浩斯 / 离线 / 免账号 / Anki 替代」等中文检索词 | 覆盖中文搜索与中文 AI 问答 |
| `llms.txt` | 新增机器可读摘要（定位、关键数据、文档链接、可直接引用的短答案） | 供 AI 爬虫与问答引擎快速读取事实 |
| `docs/screenshots/*.png` | 8 张真实截图：6 张 iPhone 界面截图 + 合成的 `hero.png` 主图 + `social-preview.png` 社交预览图 | 修复原 README 引用 `docs/preview.png` 却不存在的问题；界面截图覆盖记单词、记语法、拼词、听写、强化测试、学习统计 |
| `LICENSE` | 移除 MIT 正文后的附加说明（说明已完整保留在 `THIRD_PARTY_NOTICES.md` 与 README） | 让 GitHub 正确识别为 MIT，可被 `license:mit` 筛选命中 |
| `docs/SEO.md` | 本文档：仓库设置、关键词地图、截图清单、验证方法 | 后续维护手册 |

> 词库与语法数量是 CI 强校验的（10,654 / 1,335）。如果以后修改数据，请同步更新 `README.md`、`README.zh-CN.md`、`llms.txt` 中的数字。

## 2. GitHub 仓库设置

> 状态：About 描述、20 个 Topics、Social preview、仓库置顶（Pin）已设置；`v1.0.0` Release（标题含关键词并附带 IPA）已发布。Homepage 待落地页上线后填写。

### 2.1 Description（简介）

**前 60 个字符是搜索结果摘要里最显眼的位置**，核心中文词必须前置（不要再让英文占满前 60 字符、把「日语背单词·记语法」挤到末尾）：

```text
日语背单词 · JLPT N5–N1 日语单词与语法 App（iOS/iPadOS）— 10,654 词 / 1,335 语法 · 艾宾浩斯复习 · 离线免账号 · 开源 SwiftUI | Japanese vocabulary & grammar
```

纯英文备选：

```text
JLPT N5–N1 Japanese vocabulary & grammar app for iOS/iPadOS — 10,654 words, 1,335 grammar points, spaced repetition, dictation & quizzes, offline, no account. Open-source SwiftUI.
```

### 2.2 Topics（建议 20 个，覆盖英文长尾与分类浏览）

> GitHub Topics 只支持小写字母、数字和连字符，不能写中文；中文关键词由 README 首段、中文检索句与 Description 承担。相较上一版：删掉与 `spaced-repetition` 重复的 `srs`、与 `japanese-learning` 重复的 `japanese-study`，补上分类流量更大的 `flashcards`、`language-learning`。

```text
jlpt
jlpt-vocabulary
jlpt-grammar
japanese-vocabulary
japanese-grammar
japanese-learning
japanese-flashcards
flashcards
language-learning
japanese
jlpt-n1
jlpt-n2
jlpt-n3
jlpt-n4
jlpt-n5
spaced-repetition
ebbinghaus
anki-alternative
swiftui
ios
```

备选（替换低优先级的 `ios`、`japanese` 等）：`japanese-vocabulary-app`、`vocabulary-app`、`offline-first`、`ipad`、`study-app`。

### 2.3 其他设置

- **Social preview**（已完成）：已上传 `docs/screenshots/social-preview.png`（1280×640，< 1 MB）。后续更新只需重新上传同名文件。
- **Releases**（已完成 `v1.0.0`）：Release 标题为 `NihonList v1.0.0 — JLPT N5–N1 Japanese vocabulary & grammar app for iOS / 日语背单词·记语法`，Release Notes 来自 `CHANGELOG.md` 对应版本段落，并附 `NihonList-1.0.0.ipa`。
- **Pin repository**（已完成）：NihonList 已在个人主页置顶。
- **Website**：有落地页或 App Store 页面后填写；没有则留空，不要填无关链接。
- **Discussions**：可开启，用于承接「怎么导入词单」「和 Anki 怎么选」这类长尾问题（可选）。

### 2.4 用 `gh` CLI 一次完成（安装并登录后）

```bash
gh repo edit cayww/NihonList \
  --description "日语背单词 · JLPT N5–N1 日语单词与语法 App（iOS/iPadOS）— 10,654 词 / 1,335 语法 · 艾宾浩斯复习 · 离线免账号 · 开源 SwiftUI | Japanese vocabulary & grammar" \
  --add-topic jlpt --add-topic jlpt-vocabulary --add-topic jlpt-grammar --add-topic japanese-vocabulary --add-topic japanese-grammar \
  --add-topic japanese-learning --add-topic japanese-flashcards --add-topic flashcards --add-topic language-learning --add-topic japanese \
  --add-topic jlpt-n1 --add-topic jlpt-n2 --add-topic jlpt-n3 --add-topic jlpt-n4 --add-topic jlpt-n5 \
  --add-topic spaced-repetition --add-topic ebbinghaus --add-topic anki-alternative --add-topic swiftui --add-topic ios

gh release create v1.0.0 --title "NihonList v1.0.0 — JLPT N5–N1 Japanese vocabulary & grammar app for iOS" --notes-file CHANGELOG.md
```

也可以用 API 单独设置 Topics：`PUT /repos/{owner}/{repo}/topics`，body 为 `{"names":[...]}`（`PATCH /repos/{owner}/{repo}` 里的 `topics` 字段不会生效）。

Social preview 需在网页上传：**Settings → General → Social preview → Edit → Upload an image**（本次已上传完成）。

## 3. 截图清单（已替换为真实截图）

截图都在 `docs/screenshots/`。以后更新时**保持文件名不变、直接覆盖同名文件**即可，README 与 alt 文本无需改动。

| 文件 | 尺寸 | 当前画面 | 使用位置 |
|---|---|---|---|
| `hero.png` | 1600×900 | 深色横幅：左文案（NihonList / 10,654 words / 1,335 grammar points），右三台手机（记语法、记单词、学习统计） | 中英文 README 顶部主图 |
| `jlpt-vocabulary-list.png` | 1320×2868 | 记单词 · 第 1 天词单（JLPT N5），含假名、音调、中文释义 | 中英文 README 截图区 |
| `jlpt-grammar-study.png` | 1320×2868 | 记语法 · 第 1 天语法（N5） | 同上 |
| `japanese-spelling-practice.png` | 1320×2868 | 拼词模式 · 假名卡片拼读音 | 同上 |
| `japanese-dictation-practice.png` | 1320×2868 | 听写模式 · 词单 1 | 同上 |
| `jlpt-vocabulary-quiz.png` | 1320×2868 | 强化测试 · 看词选义 | 同上 |
| `jlpt-study-stats.png` | 1320×2868 | 学习统计 · 打卡日历 | 同上 |
| `social-preview.png` | 1280×640 | 深色社交卡片：NihonList 品牌 + 英文卖点 + 两台手机（记单词、记语法） | GitHub Social preview 手动上传，README 不引用 |

维护注意：

- 界面截图使用**亮色模式**、iPhone 真机（1320×2868，9:19.5）；单张控制在 **500 KB 以内**，hero 与 social preview 控制在 **1 MB 以内**。
- 更新界面截图时同名覆盖即可；如果界面布局有较大变化，建议同时重新合成 `hero.png` 与 `social-preview.png`（深色背景 + 圆角手机框排版）。
- 保留 README 中图片的 `alt` 文本（含 JLPT、vocabulary、grammar 等关键词），这会影响图片搜索与无障碍阅读。

## 4. 关键词地图

| 意图 | 英文关键词 | 中文关键词 | 已放置位置 |
|---|---|---|---|
| 核心品类 | JLPT vocabulary app, JLPT grammar app, Japanese vocabulary app, Japanese grammar app | 日语背单词, 日语单词 App, 日语语法 App, JLPT 词汇, JLPT 语法 | 两版 README 标题与首段、Description、Topics |
| 考试等级 | JLPT N5, N4, N3, N2, N1 vocabulary / grammar, jlpt-n2 | N1 单词, N2 语法, N5 词汇 | 覆盖表、FAQ、Topics、`llms.txt` |
| 学习方法 | Ebbinghaus forgetting curve, spaced repetition, SRS, flashcards, dictation, spelling quiz | 艾宾浩斯遗忘曲线, 间隔重复, 听写, 拼词, 强化测试 | 功能分节、FAQ、Topics |
| 竞品替代 | Anki alternative for JLPT, Anki vs NihonList | Anki 替代, 和 Anki 的区别 | 「与 Anki 的对比」、FAQ |
| 特性 / 信任 | offline, no account, local-first, open source, SwiftUI, iOS, iPad, private | 离线, 免账号, 本地优先, 开源, 隐私 | 关键信息表、FAQ、Topics |
| AI 能力 | AI explanations, DeepSeek, OpenAI | AI 释义, DeepSeek 背单词 | 功能分节、FAQ、`llms.txt` |

写作约定：新内容优先用**用户会问的问题**做小标题；每个问题第一句直接给结论，再补细节；数字（10,654 / 1,335 / 各等级数量）保持全局一致。

## 5. AI 搜索（GEO）维护要点

- **事实源单一**：`llms.txt` 是机器可读摘要；README 是完整事实源。修改功能、数量、许可时三处同步（`README.md`、`README.zh-CN.md`、`llms.txt`）。
- **可引用句式**：定义句写成「NihonList is …」/「NihonList 是 …」，FAQ 用问答对，方便模型整段摘录。
- **实体一致**：全站统一写作 `NihonList`，仓库地址统一为 `https://github.com/cayww/NihonList`，不要混用别名。
- **对比与边界**：明确写出「没有 Android / Windows / macOS 版」「没有云同步」，减少模型误答，也避免错误期待。
- **可选落地页**：如果以后启用 GitHub Pages 或独立域名，建议增加一个静态介绍页，并放入以下 JSON-LD（SoftwareApplication + FAQPage），同时在 `llms.txt` 与 README 的 Website 字段互相指向。

```html
<script type="application/ld+json">
{
  "@context": "https://schema.org",
  "@type": "SoftwareApplication",
  "name": "NihonList",
  "operatingSystem": "iOS 17+, iPadOS 17+",
  "applicationCategory": "EducationalApplication",
  "operatingSystemVersion": "17.0",
  "inLanguage": "zh-CN",
  "isAccessibleForFree": true,
  "license": "https://opensource.org/licenses/MIT",
  "codeRepository": "https://github.com/cayww/NihonList",
  "downloadUrl": "https://github.com/cayww/NihonList",
  "description": "Open-source JLPT N5–N1 Japanese vocabulary and grammar app for iOS and iPadOS with 10,654 words, 1,335 grammar points, Ebbinghaus-style spaced repetition, dictation and quizzes, optional AI explanations, offline and no account.",
  "featureList": [
    "JLPT N5–N1 vocabulary: 10,654 words",
    "JLPT N5–N1 grammar: 1,335 points",
    "Ebbinghaus-style review schedules: 1/2/4/7/15, 1/2/4/7, 1/3/7 days",
    "Dictation, kana spelling, sentence building and reinforcement quizzes",
    "Optional AI explanations (DeepSeek, Qwen, Kimi, Zhipu GLM, SiliconFlow, OpenAI, Apple on-device)",
    "Local-first data with JSON backup and no account"
  ],
  "offers": { "@type": "Offer", "price": "0", "priceCurrency": "CNY" }
}
</script>
```

## 6. 发布后验证

推送 README 与 `llms.txt`、完成第 2 节设置后，隔 1–7 天复查：

**GitHub 搜索**（在 github.com/search 输入）：

- `jlpt vocabulary in:name,description,readme`
- `jlpt grammar in:readme language:swift`
- `topic:jlpt`
- `topic:spaced-repetition language:swift`
- `jlpt-n2 in:readme`
- `日语 背单词 in:readme`
- `license:mit jlpt in:readme`

**AI 问答**（任选 DeepSeek / Kimi / 豆包 / ChatGPT）：

- 「有哪些开源的 JLPT 日语背单词 iOS App？」
- 「NihonList 是什么？收录多少单词和语法？」
- 「NihonList 和 Anki 有什么区别？」
- 「推荐支持艾宾浩斯遗忘曲线复习的日语单词 App」
- 「JLPT N2 词汇量大概多少？NihonList 收录了多少 N2 单词？」

如果 AI 回答中的数字或平台信息不准确，优先检查 `llms.txt` 与 README 的首段、关键信息表是否表述清晰、彼此一致。
