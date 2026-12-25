import WidgetKit
import SwiftUI
import NihonListShared

@main
struct NihonListWidgetBundle: WidgetBundle {
    var body: some Widget {
        NihonListStampWidget()
    }
}

struct NihonListStampWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedStudyStore.widgetKind, provider: NihonListWidgetProvider()) { entry in
            NihonListWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("NihonList 朱印")
        .description("今日学习进度与近 7 天打卡")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
        .contentMarginsDisabled()
    }
}

// MARK: - Timeline

struct NihonListWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: StudyWidgetSnapshot?
}

struct NihonListWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> NihonListWidgetEntry {
        NihonListWidgetEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (NihonListWidgetEntry) -> Void) {
        let snapshot = context.isPreview ? StudyWidgetSnapshot.placeholder : SharedStudyStore.load()
        completion(NihonListWidgetEntry(date: Date(), snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NihonListWidgetEntry>) -> Void) {
        let now = Date()
        let snapshot = SharedStudyStore.load()
        var entries = [NihonListWidgetEntry(date: now, snapshot: snapshot)]
        let calendar = Calendar.current
        if snapshot == nil {
            // 若首帧早于主 App 写入，短间隔自愈一次，避免空状态挂到跨天。
            entries.append(NihonListWidgetEntry(date: now.addingTimeInterval(300), snapshot: nil))
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(300))))
        } else if let midnight = calendar.nextDate(
            after: now,
            matching: DateComponents(hour: 0, minute: 0, second: 0),
            matchingPolicy: .nextTime
        ) {
            let rollover = midnight.addingTimeInterval(1)
            entries.append(NihonListWidgetEntry(date: rollover, snapshot: snapshot))
            completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(1800))))
        } else {
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(3600))))
        }
    }
}

// MARK: - Display state

struct WidgetDayMark: Identifiable {
    let id: Int
    let weekday: String
    let day: Int
    let checked: Bool
    let isToday: Bool
}

struct WidgetDisplayState {
    let dayKey: String
    let isStale: Bool
    let checkedInToday: Bool
    let streak: Int
    let marks: [WidgetDayMark]
    let word: WidgetModuleSnapshot?
    let grammar: WidgetModuleSnapshot?
    let deferredNotice: String?
    let hasTasks: Bool
    let remaining: Int
    let doneTasks: Int
    let totalTasks: Int

    init(entry: NihonListWidgetEntry) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: entry.date)
        let todayKey = StudyDayKey.string(from: entry.date, calendar: calendar)
        let snapshot = entry.snapshot
        let keys = Set(snapshot?.checkedDayKeys ?? [])
        let stale = snapshot?.dayKey != todayKey
        self.dayKey = todayKey
        self.isStale = stale
        self.checkedInToday = keys.contains(todayKey)

        var streak = 0
        var cursor = today
        if !keys.contains(StudyDayKey.string(from: cursor, calendar: calendar)) {
            if let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) {
                cursor = yesterday
            }
        }
        while keys.contains(StudyDayKey.string(from: cursor, calendar: calendar)) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        self.streak = streak

        let labels = ["日", "一", "二", "三", "四", "五", "六"]
        var marks: [WidgetDayMark] = []
        for offset in stride(from: 6, through: 0, by: -1) {
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let key = StudyDayKey.string(from: date, calendar: calendar)
            let comps = calendar.dateComponents([.weekday, .day], from: date)
            let weekday = comps.weekday.map { labels[max(0, min(6, $0 - 1))] } ?? ""
            marks.append(
                WidgetDayMark(
                    id: 6 - offset,
                    weekday: weekday,
                    day: comps.day ?? 0,
                    checked: keys.contains(key),
                    isToday: offset == 0
                )
            )
        }
        self.marks = marks

        let wordModule = stale ? nil : snapshot?.word
        let grammarModule = stale ? nil : snapshot?.grammar
        self.word = wordModule
        self.grammar = grammarModule
        self.hasTasks = wordModule != nil || grammarModule != nil
        self.deferredNotice = stale ? nil : snapshot?.deferredNotice
        let modules = [wordModule, grammarModule].compactMap { $0 }
        self.totalTasks = modules.reduce(0) { $0 + $1.totalTasks }
        let done = modules.reduce(0) { $0 + $1.doneTasks }
        self.doneTasks = done
        self.remaining = max(0, totalTasks - done)
    }
}

// MARK: - Entry view

struct NihonListWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NihonListWidgetEntry

    private var state: WidgetDisplayState { WidgetDisplayState(entry: entry) }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                circularView(state)
            case .accessoryRectangular:
                rectangularView(state)
            case .systemMedium:
                mediumView(state)
            default:
                smallView(state)
            }
        }
        .containerBackground(for: .widget) {
            if family == .systemSmall || family == .systemMedium {
                WashiPaperBackground()
            } else {
                Color.clear
            }
        }
    }

    private func headline(_ state: WidgetDisplayState) -> String {
        if state.isStale { return "待同步" }
        if state.checkedInToday { return "已打卡" }
        if state.hasTasks { return "还剩 \(state.remaining) 组" }
        if state.deferredNotice != nil { return "明天开始" }
        return "今日无任务"
    }

    private func subline(_ state: WidgetDisplayState) -> String? {
        if state.isStale { return "打开 App" }
        if state.checkedInToday || state.hasTasks {
            return state.streak > 0 ? "连续 \(state.streak) 天" : nil
        }
        return nil
    }

    private func sealText(_ state: WidgetDisplayState) -> String {
        if state.isStale { return "更" }
        if state.checkedInToday { return "済" }
        if state.hasTasks { return "学" }
        return "休"
    }

    private func dateText(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(comps.month ?? 1).\(comps.day ?? 1)"
    }

    private func statusLabel(_ state: WidgetDisplayState) -> String {
        if state.isStale { return "待同步，打开 App" }
        if state.checkedInToday {
            return state.streak > 0 ? "今日已打卡，连续 \(state.streak) 天" : "今日已打卡"
        }
        if state.hasTasks { return "还剩 \(state.remaining) 组" }
        if let notice = state.deferredNotice { return notice }
        return "今日无任务"
    }

    // MARK: Small

    private func smallView(_ state: WidgetDisplayState) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("今日学習")
                    .font(.system(size: 12, weight: .semibold, design: .serif))
                    .foregroundColor(.stampInk)
                Spacer(minLength: 4)
                Text(dateText(entry.date))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundColor(.stampMuted)
            }
            Spacer(minLength: 8)
            HStack(spacing: 10) {
                SealBadge(text: sealText(state), filled: state.checkedInToday, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline(state))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.stampInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if let subline = subline(state) {
                        Text(subline)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.stampMuted)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 8)
            if !state.isStale {
                WeekStampRow(marks: state.marks, stampSize: 16)
            }
        }
        .padding(14)
        .widgetURL(URL(string: "nihonlist://today"))
    }

    // MARK: Medium

    private func mediumView(_ state: WidgetDisplayState) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text("今日学習")
                        .font(.system(size: 12, weight: .semibold, design: .serif))
                        .foregroundColor(.stampInk)
                    Spacer(minLength: 0)
                    Text(dateText(entry.date))
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundColor(.stampMuted)
                }
                Spacer(minLength: 8)
                HStack(spacing: 10) {
                    SealBadge(text: sealText(state), filled: state.checkedInToday, size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(headline(state))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.stampInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if let subline = subline(state) {
                            Text(subline)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.stampMuted)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 8)
                if !state.isStale {
                    WeekStampRow(marks: state.marks, stampSize: 16)
                }
            }
            .frame(width: 132, alignment: .leading)

            Rectangle()
                .fill(Color.stampInk.opacity(0.08))
                .frame(width: 0.6)
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 8) {
                if state.isStale {
                    stalePanel
                } else if state.hasTasks {
                    if let word = state.word {
                        Link(destination: URL(string: "nihonlist://words")!) {
                            ModuleWidgetRow(module: word)
                        }
                    }
                    if let grammar = state.grammar {
                        Link(destination: URL(string: "nihonlist://grammar")!) {
                            ModuleWidgetRow(module: grammar)
                        }
                    }
                    if let notice = state.deferredNotice {
                        Label(notice, systemImage: "calendar.badge.clock")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.stampMuted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                } else {
                    emptyPanel(state)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(14)
        .widgetURL(URL(string: "nihonlist://today"))
    }

    private var stalePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Spacer(minLength: 0)
            Image(systemName: "arrow.clockwise.circle")
                .font(.system(size: 24, weight: .medium))
                .foregroundColor(.stampVermilion)
            Text("点按同步")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.stampInk)
            Spacer(minLength: 0)
        }
    }

    private func emptyPanel(_ state: WidgetDisplayState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Spacer(minLength: 0)
            if state.checkedInToday {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 22))
                    .foregroundColor(.stampVermilion)
                Text("今日计划已完成")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.stampInk)
                if let notice = state.deferredNotice {
                    Text(notice)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.stampMuted)
                        .lineLimit(1)
                }
            } else if let notice = state.deferredNotice {
                Image(systemName: "moon.stars")
                    .font(.system(size: 22))
                    .foregroundColor(.stampVermilion)
                Text(notice)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.stampInk)
                    .lineLimit(2)
            } else {
                Image(systemName: "book.closed")
                    .font(.system(size: 22))
                    .foregroundColor(.stampVermilion)
                Text("今日无任务")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.stampInk)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Lock screen

    private func circularView(_ state: WidgetDisplayState) -> some View {
        let progress: Double = {
            if state.checkedInToday { return 1 }
            guard state.totalTasks > 0 else { return 0 }
            return min(max(Double(state.doneTasks) / Double(state.totalTasks), 0), 1)
        }()
        return ZStack {
            Circle()
                .stroke(style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .opacity(0.22)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if state.checkedInToday {
                Text("済")
                    .font(.system(size: 21, weight: .bold, design: .serif))
            } else if state.hasTasks {
                Text("\(state.remaining)")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .monospacedDigit()
            } else {
                Text("休")
                    .font(.system(size: 20, weight: .bold, design: .serif))
            }
        }
        .padding(3)
        .widgetURL(URL(string: "nihonlist://today"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(statusLabel(state))
    }

    private func rectangularView(_ state: WidgetDisplayState) -> some View {
        HStack(spacing: 8) {
            SealBadge(text: sealText(state), filled: state.checkedInToday, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(rectangularTitle(state))
                    .font(.system(size: 14, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                if let detail = rectangularDetail(state) {
                    Text(detail)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 1)
        .widgetURL(URL(string: "nihonlist://today"))
    }

    private func rectangularTitle(_ state: WidgetDisplayState) -> String {
        if state.isStale { return "待同步" }
        if state.checkedInToday { return "已打卡" }
        if state.hasTasks { return "还剩 \(state.remaining) 组" }
        if let notice = state.deferredNotice { return notice }
        return "今日无任务"
    }

    private func rectangularDetail(_ state: WidgetDisplayState) -> String? {
        if state.isStale { return "打开 App" }
        if state.hasTasks {
            var parts: [String] = []
            if let word = state.word { parts.append("单词 \(word.doneTasks)/\(word.totalTasks)") }
            if let grammar = state.grammar { parts.append("语法 \(grammar.doneTasks)/\(grammar.totalTasks)") }
            if !parts.isEmpty { return parts.joined(separator: " · ") }
        }
        if state.checkedInToday, state.streak > 0 { return "连续 \(state.streak) 天" }
        return nil
    }
}

// MARK: - Components

private struct SealBadge: View {
    let text: String
    let filled: Bool
    let size: CGFloat

    var body: some View {
        Text(text)
            .font(.system(size: size * 0.48, weight: .bold, design: .serif))
            .foregroundColor(filled ? .white : .stampVermilion)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.2, style: .continuous)
                    .fill(filled ? Color.stampVermilion : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.2, style: .continuous)
                    .stroke(Color.stampVermilion, lineWidth: max(1.4, size * 0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.15, style: .continuous)
                    .stroke(Color.stampVermilion.opacity(0.45), lineWidth: 0.7)
                    .padding(size * 0.09)
            )
            .accessibilityHidden(true)
    }
}

private struct ModuleWidgetRow: View {
    let module: WidgetModuleSnapshot

    private var accessibilityText: String {
        if module.isDone { return "\(module.title)，已完成" }
        return "\(module.title)，已完成 \(module.doneTasks) 组，共 \(module.totalTasks) 组"
    }

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(module.isDone ? Color.stampVermilion : Color.stampVermilion.opacity(0.12))
                    .frame(width: 28, height: 28)
                if module.isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                } else {
                    Text(String(module.title.prefix(1)))
                        .font(.system(size: 12, weight: .bold, design: .serif))
                        .foregroundColor(.stampVermilion)
                }
            }
            Text(module.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.stampInk)
            Spacer(minLength: 4)
            Text(module.isDone ? "完成" : "\(module.doneTasks)/\(module.totalTasks)")
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(module.isDone ? .stampDoneGreen : .stampMuted)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.white.opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Color.stampInk.opacity(0.07), lineWidth: 0.6)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }
}

private struct WeekStampRow: View {
    let marks: [WidgetDayMark]
    let stampSize: CGFloat

    private var checkedCount: Int {
        marks.filter { $0.checked }.count
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(marks) { mark in
                ZStack {
                    RoundedRectangle(cornerRadius: stampSize * 0.24, style: .continuous)
                        .fill(mark.checked ? Color.stampVermilion : Color.clear)
                        .frame(width: stampSize, height: stampSize)
                    RoundedRectangle(cornerRadius: stampSize * 0.24, style: .continuous)
                        .stroke(
                            mark.checked ? Color.clear : Color.stampInk.opacity(mark.isToday ? 0.42 : 0.16),
                            lineWidth: mark.isToday ? 1 : 0.7
                        )
                        .frame(width: stampSize, height: stampSize)
                    if mark.checked {
                        Text("済")
                            .font(.system(size: max(11, stampSize * 0.68), weight: .bold, design: .serif))
                            .foregroundColor(.white)
                    } else if mark.isToday {
                        Text("今")
                            .font(.system(size: max(11, stampSize * 0.68), weight: .bold))
                            .foregroundColor(.stampVermilion)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("近 7 天已打卡 \(checkedCount) 天")
    }
}

private struct WashiPaperBackground: View {
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topTrailing) {
                LinearGradient(
                    colors: [Color.stampPaper, Color.stampPaperDeep],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Circle()
                    .fill(Color.stampVermilion.opacity(0.055))
                    .frame(width: geo.size.width * 0.62, height: geo.size.width * 0.62)
                    .offset(x: geo.size.width * 0.23, y: -geo.size.width * 0.18)
                VStack(spacing: 0) {
                    ForEach(0..<8, id: \.self) { _ in
                        Spacer(minLength: 0)
                        Rectangle()
                            .fill(Color.stampInk.opacity(0.035))
                            .frame(height: 0.5)
                    }
                }
            }
        }
    }
}

private extension Color {
    static let stampVermilion = Color(red: 0.698, green: 0.227, blue: 0.153)
    static let stampDoneGreen = Color(red: 0.184, green: 0.490, blue: 0.310)
    static let stampInk = Color(red: 0.255, green: 0.215, blue: 0.175)
    /// 次级文字：纸色上 6.15:1、深纸色上 5.37:1，满足小字 4.5:1。
    static let stampMuted = Color(red: 0.40, green: 0.35, blue: 0.29)
    static let stampPaper = Color(red: 0.973, green: 0.955, blue: 0.918)
    static let stampPaperDeep = Color(red: 0.929, green: 0.894, blue: 0.835)
}