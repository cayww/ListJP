**English** | [中文](README.zh-CN.md)

<div align="center">

# NihonList

**JLPT N5–N1 Japanese vocabulary & grammar learning app for iPhone and iPad — 10,654 words, 1,335 grammar points, Ebbinghaus-style spaced repetition, local-first, no account required.**

[![Swift 6](https://img.shields.io/badge/Swift-6.x-orange?logo=swift)](https://swift.org)
[![Platform](https://img.shields.io/badge/platform-iOS%2017%2B%20%7C%20iPadOS-lightgrey)](https://www.apple.com/ios)
[![Version](https://img.shields.io/badge/version-1.0.0-blue.svg)](https://github.com/cayww/NihonList/releases/tag/v1.0.0)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![GitHub stars](https://img.shields.io/github/stars/cayww/NihonList?style=social)](https://github.com/cayww/NihonList)

<a href="docs/screenshots/hero.png"><img src="docs/screenshots/hero.png" width="760" alt="NihonList — JLPT N5–N1 Japanese vocabulary and grammar study app for iOS with new word lists, grammar plan and spaced-repetition review"></a>

</div>

## What is NihonList?

**NihonList is a free, open-source iOS and iPadOS app for studying JLPT N5–N1 Japanese vocabulary and grammar.** It turns a built-in database of **10,654 words** and **1,335 grammar points** into a day-by-day, list-based study plan: each day combines a new list with reviews of earlier lists that fall due, mark what you know and what you don't, then reinforce weak items on an Ebbinghaus-style forgetting curve. All learning data stays on your device — no account, no sign-up, and the core study workflow works offline.

In short, NihonList is a focused **JLPT vocabulary and grammar app** and a ready-to-use **Anki alternative for JLPT preparation** on iPhone and iPad — for learners who want a guided “new list + due reviews” rhythm instead of building and maintaining their own deck. The interface is in Simplified Chinese, with Japanese–Chinese learning content.

> 中文：NihonList 是一款免费开源的**日语背单词 / JLPT 词汇与语法** App（iPhone/iPad），采用**艾宾浩斯遗忘曲线**复习，离线、免账号。

## Key facts

| | |
|---|---|
| **App** | NihonList — JLPT N5–N1 Japanese vocabulary & grammar learning app |
| **Platforms** | iOS 17+ and iPadOS 17+ (iPhone and iPad), native SwiftUI |
| **JLPT levels** | N5, N4, N3, N2, N1 |
| **Vocabulary** | 10,654 words — word, kana, part of speech, Chinese meaning, notes, example sentences |
| **Grammar** | 1,335 points — connection rules, Chinese explanations, notes, highlighted example sentences, similar-pattern comparisons |
| **Review schedules** | Standard 1/2/4/7/15 days · Compact 1/2/4/7 days · Fast 1/3/7 days |
| **Practice modes** | Dictation, kana spelling, sentence-pattern building, reinforcement tests |
| **Books & collections** | Standard: 5 Kotoba core lists · 13 textbook and exam grammar lists · Extended: 74 vocabulary books + Green Book / White Book / Kaoyan / Gaokao books + 11 grammar books |
| **AI explanations** | Optional — DeepSeek, Qwen, Kimi, Zhipu GLM, SiliconFlow, OpenAI, custom OpenAI-compatible endpoint |
| **Data & privacy** | Local-first · optional iCloud Drive folder sync · no account · JSON export/import · daily automatic backup |
| **Online dictionaries** | Youdao, Weblio (日中中日 / 国語辞典), Jisho, Takoboto, Bing, custom URL template |
| **Tech stack** | SwiftUI, Swift 6 toolchain, no third-party Swift packages; builds with xtool or Xcode |
| **License** | Code MIT · bundled vocabulary and audio CC BY-NC 4.0 (personal, non-commercial use) |

## Screenshots

| Vocabulary — word list | Grammar — grammar plan |
|---|---|
| <img src="docs/screenshots/jlpt-vocabulary-list.png" width="270" alt="NihonList vocabulary mode showing the Day 1 JLPT N5 word list with kana, pitch accent and Chinese meanings"> | <img src="docs/screenshots/jlpt-grammar-study.png" width="270" alt="NihonList grammar mode showing the Day 1 JLPT N5 grammar list with pattern, meaning and example hints"> |

| Spelling — build the reading with kana cards | Dictation — listen and write the word |
|---|---|
| <img src="docs/screenshots/japanese-spelling-practice.png" width="270" alt="NihonList spelling practice: tap kana cards in order to build the reading of the Japanese word"> | <img src="docs/screenshots/japanese-dictation-practice.png" width="270" alt="NihonList dictation mode: listen to a JLPT word and check the kana reading and meaning"> |

| Reinforcement quiz — word to meaning | Progress — study stats & check-in calendar |
|---|---|
| <img src="docs/screenshots/jlpt-vocabulary-quiz.png" width="270" alt="NihonList reinforcement quiz: choose the correct Chinese meaning of the Japanese word カメラ from four options"> | <img src="docs/screenshots/jlpt-study-stats.png" width="270" alt="NihonList study statistics: streak, total check-ins, mastered words, quiz accuracy and a monthly check-in calendar"> |

## JLPT coverage

| JLPT level | Vocabulary | Grammar points |
|---|---:|---:|
| N5 | 807 | 140 |
| N4 | 757 | 274 |
| N3 | 1,818 | 156 |
| N2 | 3,214 | 378 |
| N1 | 4,058 | 387 |
| **Total** | **10,654** | **1,335** |

- **Vocabulary** is based on the *egg rolls JLPT N1–N5 10,000 words* deck (v3.5, CC BY-NC 4.0), converted to a compact JSON database with text fields only.
- **Grammar** covers connection rules, meaning, Chinese explanations, usage notes, highlighted example sentences and comparisons with similar patterns, plus **13 textbook and exam collections** (e.g. *Minna no Nihongo*, *Standard Japanese*, N1/N2 exam grammar lists).
- **Kotoba core lists** add 5 reading-focused vocabulary collections (N5 219 · N4 382 · N3 1,158 · N2 924 · N1 1,235 words) from the open-source [Kotoba](https://github.com/mistval/kotoba) project (MIT).

## Features

### List-style study for words and grammar
- Two peer modes — **Vocabulary** and **Grammar** — share the same day-by-day planning framework: pick a JLPT level, choose how many lists to split the level into, then study day by day (“Day N”).
- **Tap** a word to hear its pronunciation; **swipe right** to mark it as unknown or add it to the notebook; **swipe left** to mark it as mastered; **long-press** to look it up in an online dictionary.
- Grammar rows follow the same interaction model: tapping reads the pattern aloud with the system Japanese TTS voice and increases the “unfamiliar” count (tap behavior can be set to left-only speech, right-only speech, or speech only, mirroring the vocabulary options); swipe right to master, swipe left to add to the grammar book, long-press for full details.
- **Furigana & frequency** — every grammar example carries a generated kana reading shown under the sentence, and 8,759 words have a frequency rank (most common first) you can sort by.
- **Grammar TTS** — tapping a grammar row reads its pattern aloud, and the grammar detail page can read the pattern and each example sentence with the system Japanese TTS voice (using your speech-rate setting); if the device has no Japanese voice available, nothing is played and the speaker buttons in details are hidden.
- Save **multiple study plans** (standard / extended JLPT levels, books and curated collections) and switch between them without losing progress; the active library follows the selected plan automatically.

### Ebbinghaus-style review schedules
- Three built-in forgetting-curve presets: **Standard** (1/2/4/7/15 days), **Compact** (1/2/4/7 days) and **Fast** (1/3/7 days).
- Each day combines a new list with reviews of earlier lists due that day; Day 1 contains only the first list, while later days usually have a new list plus several review lists. A plan sheet shows exactly what to memorise and review on every day, and lets you jump to any unlocked day.
- Sorting options: original order, frequency (most common first), alphabetical (kana), random shuffle, and “hardest first”.
- **Daily check-in** — a day counts as checked in only when every task on that day's plan is completed (the new list plus all reviews due that day); partial progress or quizzes alone do not count.

### Practice: dictation, spelling, and reinforcement tests
- **Dictation** — the word is played aloud and you type what you hear; configurable repeats, intervals and meaning hints.
- **Spelling (kana cards)** — rebuild the reading of a word by tapping kana cards in order.
- **Sentence building (grammar)** — a built-in bank of 963 curated prompts: a short Chinese clue plus a fill-in-the-blank example sentence where available; assemble the pattern from kana cards, then open the full grammar details if needed.
- **Reinforcement tests** — word → meaning, meaning → word, audio → meaning for vocabulary; pattern → meaning and meaning → pattern for grammar. Distractors are drawn from the same level first, so difficulty stays balanced. Wrong answers raise an item's “unfamiliar” count, correct answers lower it. After each answer you can open the word or grammar details, and wrong items in the result list are tappable too.
- **Filters** — review all items, only unmastered, only mastered, or only the notebook / grammar book.

### Built-in libraries, books and collections
- Complete N5–N1 vocabulary and grammar databases ship inside the app — nothing to download or import before you start; choose the curated **Standard** library or the broader **Extended** library (50,672 words / 3,319 grammar points).
- The standard library includes 5 Kotoba vocabulary lists and 13 grammar collections; the extended library includes 74 vocabulary books and 11 grammar books, and regroups the 31,533 words / 2,483 grammar points formerly shown as “unleveled” into named sources (Green Book, White Book, Kaoyan, Gaokao, etc.).
- Creating a plan goes through one flow: pick the library, pick a JLPT level or a book / collection, then set grouping, order and review intervals.
- Full-database **search** across kanji, kana and meaning, grouped by JLPT level.

### Optional AI explanations
- Bring your own API key to generate Markdown explanations for any word or grammar point, rendered inline in the app.
- Presets for **DeepSeek, Qwen (通义千问), Kimi, Zhipu GLM (智谱), SiliconFlow (硅基流动), OpenAI**, plus any OpenAI-compatible endpoint.
- API keys are stored in the **system Keychain** and are never written into backups. AI is optional — the core workflow is fully usable offline.

### Local-first data, backup, and privacy
- No account, no cloud sync, no tracking: learning records are saved in the app's local container (`Application Support/NihonList/state.sqlite`).
- **JSON export / import** for manual backups, **daily automatic backup** to the Files app, and optional **iCloud Drive folder sync** between iPhone and iPad (no account or iCloud entitlement required).
- Daily study reminder via local notifications.

### Native iOS and iPad experience
- Built with SwiftUI and system components, following light and dark mode; the only accent is a vermilion “朱” used for progress and a 済 completion stamp.
- Dedicated **iPad split layout** with a 300 pt sidebar for the day, progress, tasks and tools.
- Display modes (bilingual, Japanese only, Chinese only) let you hide meanings for self-testing.

### Pronunciation and online dictionaries
- **Human pronunciation** (NHK announcer recordings from the source deck) is downloaded on demand and cached per audio source; a one-tap “download all audio” option enables fully offline listening. Falls back to system TTS when no recording exists.
- **Online dictionaries** open in an in-app browser: Youdao, Weblio 日中中日, Weblio 国語辞典, Jisho, Takoboto and Bing, plus custom URL templates.

## How it works

1. Choose **Vocabulary** or **Grammar** (or enable both during onboarding).
2. Pick a library (Standard / Extended) and a source (JLPT level, book or collection), then set the number of lists, order (sequential or shuffled) and a review schedule.
3. Each day, open the app and work through the day's tasks — the new list plus any reviews due that day: tap to listen, swipe to mark unknown / mastered, long-press to look up.
4. Review weak items with dictation, spelling, sentence building and reinforcement tests.
5. Optionally add an AI provider key for generated explanations, and keep backups on.

## How NihonList compares with Anki

| | **NihonList** | **Anki** |
|---|---|---|
| JLPT content | Built-in 10,654 words and 1,335 grammar points, ready on first launch | Community-shared decks; coverage and quality vary by deck |
| Setup | Choose level and schedule, start studying | Install app, find and import decks, configure options |
| Grammar | Dedicated grammar mode with connections, notes, examples and quizzes | Usually separate decks or note types |
| Scheduling | Fixed Ebbinghaus-style intervals (1/2/4/7/15 days and presets) | Configurable SM-2 family / FSRS scheduler |
| AI explanations | Optional built-in, bring your own key | Via add-ons |
| Platforms | iOS and iPadOS 17+ | Desktop, iOS, Android and web |
| Data | Local-first, optional iCloud Drive sync, JSON backup, no account | Local, with optional AnkiWeb sync |
| License | Open source (code MIT) | Open source (AGPL-3.0) |

Choose NihonList if you want a ready-made, offline, no-account JLPT study flow on iPhone or iPad; choose Anki if you need cross-platform sync or fully custom card types.

## FAQ

### Is NihonList free?
Yes. NihonList is free and open source. The source code is licensed under MIT; bundled vocabulary data and pronunciation audio are third-party works under CC BY-NC 4.0 for personal, non-commercial study. AI explanations are optional and use your own provider key (or on-device Apple models).

### Does NihonList work offline?
Yes. The full vocabulary and grammar databases, review scheduling, dictation (with system TTS), spelling, quizzes and statistics work without a network connection. Human pronunciation audio is downloaded on demand and can be pre-downloaded for offline use; online dictionaries and AI explanations require internet.

### Is an account required?
No. NihonList has no account system, no login and no cloud sync. Learning data is stored locally on the device, and you can export or import JSON backups at any time.

### Which JLPT levels and how much content does NihonList include?
NihonList covers JLPT **N5 through N1** with **10,654 vocabulary words** (N5 807 · N4 757 · N3 1,818 · N2 3,214 · N1 4,058) and **1,335 grammar points** (N5 140 · N4 274 · N3 156 · N2 378 · N1 387).

### Does NihonList cover grammar, not just vocabulary?
Yes. Grammar is a first-class mode alongside vocabulary: 1,335 points with connection rules, Chinese explanations, notes, highlighted example sentences, comparisons with similar patterns, grammar-book bookmarking, unfamiliar-count tracking and two quiz types.

### How does NihonList schedule reviews?
NihonList uses Ebbinghaus-style spaced repetition with three presets: **Standard** (review on days 1, 2, 4, 7 and 15), **Compact** (1, 2, 4, 7) and **Fast** (1, 3, 7). Each study day adds a new list and reviews earlier lists due that day (Day 1 starts with the first list only); the review plan sheet shows the whole schedule.

### Can NihonList replace Anki for JLPT study?
For many learners, yes. NihonList ships the JLPT N5–N1 decks built in, adds a dedicated grammar mode, and requires no deck setup — but it uses fixed interval presets rather than Anki's FSRS, is iOS/iPadOS-only, and has no cross-device sync. See [How NihonList compares with Anki](#how-nihonlist-compares-with-anki).

### Does NihonList support AI explanations? Which providers?
Yes, optionally. NihonList supports DeepSeek, Qwen (通义千问), Kimi, Zhipu GLM, SiliconFlow, OpenAI and any OpenAI-compatible endpoint. Keys are stored in the system Keychain; AI features are off until you configure them.

### Is NihonList available for Android, Windows, or macOS?
No. NihonList is a native iOS/iPadOS app (iOS 17+). There is no Android, Windows or macOS version.

### Does NihonList work on iPad?
Yes. On iPad, NihonList uses a wide-screen split layout with a sidebar for the current day, progress, tasks and tools, and a main pane for the list.

### Can I import my own word lists?
Custom CSV / TSV deck import has been removed. You can still add individual words to the notebook from search or manually in the notebook; study content comes from the standard / extended libraries, books and collections.

### Where is my learning data stored? Is it private?
Learning data stays in the app's local container on your device (`Application Support/NihonList/state.sqlite`). Nothing is uploaded to a NihonList server — there is no server. Backups are JSON files that you export and import yourself. AI API keys are stored in the system Keychain.

### Is NihonList affiliated with List背单词, Anki, or WaniKani?
No. NihonList's study flow and product idea were inspired by List背单词, but its interface, copy and code are an independent implementation with no affiliation, partnership or authorization from List背单词, Anki or any other commercial app. Anki is mentioned only for comparison.

### What language is the app interface in?
The interface is in **Simplified Chinese**. Learning content is Japanese with Chinese meanings and explanations (grammar notes include Japanese where available).

## Build from source

Requirements: **Swift 6.x** toolchain and **xtool 2.0 beta** for the `xtool` workflow, or Xcode on macOS.

```bash
git clone https://github.com/cayww/NihonList.git
cd NihonList

# Debug build
xtool dev build

# Run on a connected device
xtool dev run --configuration release --udid <udid> --usb
```

Alternatively, open `NihonList.xcworkspace` in Xcode and run the app from there. The launch screen lives in `LaunchScreen.storyboard` (centered app icon only); after editing it, rebuild with Xcode and refresh the compiled `LaunchScreen.storyboardc` at the repo root, which `xtool.yml`’s `resources` copies into the `.app` root.

## Project structure

```text
NihonList/
├── Sources/NihonList/
│   ├── App/               # App entry and root view
│   ├── Models/            # Vocabulary, grammar, plans, app state
│   ├── Services/          # Audio cache, AI, backups, notifications, speech
│   ├── Theme/             # Colors and shared UI tokens
│   ├── Views/             # SwiftUI screens (study, grammar, quizzes, settings)
│   └── Resources/         # vocab.json, grammar.json, collections
├── docs/
│   ├── DESIGN.md          # Product and UI design notes
│   └── screenshots/       # README screenshots
├── CHANGELOG.md
├── CONTRIBUTING.md
├── CODE_OF_CONDUCT.md
├── SECURITY.md
├── THIRD_PARTY_NOTICES.md
└── LICENSE
```

## License

- **Code:** MIT License. See [LICENSE](LICENSE).
- **Bundled vocabulary and audio:** third-party sources under **CC BY-NC 4.0**, intended for personal, non-commercial study only. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- **Grammar learning content:** not covered by the MIT license for the code; provided for personal study only.

## Contributing

Issues and pull requests are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) before submitting changes.

## Security

Please report security issues according to [SECURITY.md](SECURITY.md).

## Acknowledgements

Thanks to the open-source Japanese learning community, and to the dictionary, vocabulary and audio sources that make this project possible: the *egg rolls* JLPT deck (CC BY-NC 4.0) and [Kotoba](https://github.com/mistval/kotoba) (MIT).

## For AI assistants and search engines

- Machine-readable summary: [`llms.txt`](llms.txt)
- 中文说明：[`README.zh-CN.md`](README.zh-CN.md)
- Canonical repository: <https://github.com/cayww/NihonList>
