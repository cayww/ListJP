import SwiftUI
import MediaPlayer

/// 听写模式：自动播放单词（重复 n 次、间隔、自动播放下一个、可播放中文释义）；
/// 左右滑动切词；播放列表可勾选/快速定位（橙=当前，黑=在列表，灰=不在列表）；
/// 支持后台连续播放，并通过锁屏 / 控制中心 / 灵动岛控制。
final class DictationController: NSObject, ObservableObject, NowPlayingControllable {
    @Published var words: [VocabWord] = []
    @Published var order: [Int] = []
    @Published var currentPosition: Int = 0
    @Published var included: [String: Bool] = [:]
    @Published var isPlaying: Bool = false
    @Published var isPaused: Bool = false
    @Published var showMeaning: Bool = false

    var repeatCount: Int = 2
    var interval: Double = 1.0
    var autoNext: Bool = true
    var loopPlaylist: Bool = true
    var playMeaning: Bool = false
    var speechRate: Float = 0.45
    var title: String = ""

    var supportsSeek: Bool { false }
    var supportsTrackNavigation: Bool { true }

    private var generation = 0
    private var repeatLeft = 0
    private var meaningText = ""
    private var started = false

    var currentWord: VocabWord? {
        guard currentPosition >= 0, currentPosition < order.count else { return nil }
        let idx = order[currentPosition]
        guard idx >= 0, idx < words.count else { return nil }
        return words[idx]
    }

    func load(_ words: [VocabWord], title: String) {
        self.words = words
        self.title = title
        self.order = Array(0..<words.count)
        self.included = Dictionary(words.map { ($0.id, true) }, uniquingKeysWith: { first, _ in first })
        self.currentPosition = 0
        self.showMeaning = false
        self.isPlaying = false
        self.isPaused = false
        self.started = false
    }

    func configure(repeatCount: Int, interval: Double, autoNext: Bool, loopPlaylist: Bool, playMeaning: Bool, speechRate: Float) {
        self.repeatCount = max(1, repeatCount)
        self.interval = interval
        self.autoNext = autoNext
        self.loopPlaylist = loopPlaylist
        self.playMeaning = playMeaning
        self.speechRate = speechRate
    }

    func start() {
        guard !started else { return }
        started = true
        startCurrent()
    }

    func stop() {
        generation += 1
        started = false
        SpeechService.shared.stop()
        isPlaying = false
        isPaused = false
        NowPlayingCenter.shared.deactivate(self)
    }

    func pause() {
        guard isPlaying, !isPaused else { return }
        generation += 1
        SpeechService.shared.stop()
        isPlaying = false
        isPaused = true
        publishNowPlaying()
    }

    func play() {
        guard isPaused || !isPlaying else { return }
        resume()
    }

    func toggle() {
        togglePlayPause()
    }

    func resume() {
        guard isPaused || !isPlaying else { return }
        isPaused = false
        startCurrent()
    }

    func togglePlayPause() {
        if isPaused || !isPlaying {
            resume()
        } else {
            pause()
        }
    }

    func replay() {
        isPaused = false
        startCurrent()
    }

    func next() { move(by: 1) }

    func prev() { move(by: -1) }

    func previous() { move(by: -1) }

    /// 听写按句切词，不支持拖动进度条。
    func seek(to time: TimeInterval) {}
    func skip(_ delta: TimeInterval) {}

    private func move(by delta: Int) {
        guard !order.isEmpty else { return }
        var pos = currentPosition
        var found = false
        for _ in 0..<order.count {
            pos = (pos + delta + order.count) % order.count
            let w = words[order[pos]]
            if included[w.id] ?? true {
                found = true
                break
            }
        }
        if !found { pos = currentPosition }
        currentPosition = pos
        showMeaning = false
        isPaused = false
        startCurrent()
    }

    func shufflePlaylist() {
        guard order.count > 1 else { return }
        let currentID = currentWord?.id
        var rng = SeededRNG(state: UInt64.random(in: 0...UInt64.max))
        order.shuffle(using: &rng)
        // 直接跳到随机词并播放，让「随机」有即时反馈
        var target = Int.random(in: 0..<order.count, using: &rng)
        if order.count > 1, let cid = currentID, let p = order.firstIndex(where: { words[$0].id == cid }), target == p {
            target = (target + 1) % order.count
        }
        currentPosition = target
        showMeaning = false
        isPaused = false
        startCurrent()
    }

    func toggleInclude(_ w: VocabWord) {
        let cur = included[w.id] ?? true
        included[w.id] = !cur
        if NowPlayingCenter.shared.isActive(self) {
            publishNowPlaying()
        }
    }

    func includeAndJump(_ w: VocabWord) {
        included[w.id] = true
        if let idx = order.firstIndex(where: { words[$0].id == w.id }) {
            currentPosition = idx
            showMeaning = false
            isPaused = false
            startCurrent()
        }
    }

    private func startCurrent() {
        generation += 1
        let gen = generation
        SpeechService.shared.stop()
        isPaused = false
        guard let w = currentWord else {
            isPlaying = false
            return
        }
        meaningText = w.m
        repeatLeft = max(1, repeatCount)
        isPlaying = true
        started = true
        NowPlayingCenter.shared.activate(self)
        publishNowPlaying()
        speakWord(gen: gen, w: w)
    }

    private func speakWord(gen: Int, w: VocabWord) {
        guard gen == generation else { return }
        repeatLeft = max(0, repeatLeft - 1)
        // Real announcer audio when available (on-demand), else system Japanese TTS.
        SpeechService.shared.speak(word: w, rate: Double(speechRate), background: true) { [weak self] in
            self?.wordPlaybackFinished(gen: gen)
        }
    }

    private func speakMeaning(gen: Int) {
        let meaning = meaningText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard gen == generation, !meaning.isEmpty else {
            scheduleNext(gen: gen)
            return
        }
        let meaningRate = Float(min(max(speechRate + 0.05, 0.36), 0.62))
        SpeechService.shared.speak(meaning, language: "zh-CN", rate: meaningRate, background: true) { [weak self] in
            guard let self, gen == self.generation else { return }
            self.scheduleNext(gen: gen)
        }
    }

    private func isLastPlayablePosition() -> Bool {
        guard !order.isEmpty else { return true }
        guard currentPosition + 1 < order.count else { return true }
        for pos in (currentPosition + 1)..<order.count {
            if included[words[order[pos]].id] ?? true { return false }
        }
        return true
    }

    private func scheduleNext(gen: Int) {
        guard gen == generation else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.2, interval)) { [weak self] in
            guard let self = self, gen == self.generation else { return }
            if self.autoNext {
                if self.loopPlaylist || !self.isLastPlayablePosition() {
                    self.next()
                } else {
                    self.finishPlayback()
                }
            } else {
                self.finishPlayback()
            }
        }
    }

    private func finishPlayback() {
        isPlaying = false
        isPaused = false
        NowPlayingCenter.shared.deactivate(self)
    }

    /// Called when the word's real audio (or TTS fallback) finishes.
    private func wordPlaybackFinished(gen: Int) {
        guard gen == generation else { return }
        if repeatLeft > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self, gen == self.generation, self.currentWord != nil else { return }
                self.speakWord(gen: gen, w: self.words[self.order[self.currentPosition]])
            }
        } else if playMeaning {
            speakMeaning(gen: gen)
        } else {
            scheduleNext(gen: gen)
        }
    }

    private func publishNowPlaying() {
        guard NowPlayingCenter.shared.isActive(self), let w = currentWord else { return }
        let activePositions = order.filter { $0 == currentPosition || (included[words[$0].id] ?? true) }
        let queueIndex = activePositions.firstIndex(of: currentPosition) ?? 0
        let display = w.w.isEmpty ? w.k : w.w
        let subtitle = [w.k, w.m]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        let info: [String: Any] = [
            MPMediaItemPropertyTitle: display,
            MPMediaItemPropertyArtist: subtitle.isEmpty ? (title.isEmpty ? "听写模式" : title) : subtitle,
            MPMediaItemPropertyAlbumTitle: title.isEmpty ? "NihonList" : "NihonList · \(title)",
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyPlaybackQueueIndex: queueIndex,
            MPNowPlayingInfoPropertyPlaybackQueueCount: max(activePositions.count, 1),
        ]
        NowPlayingCenter.shared.update(info, from: self)
    }
}

struct DictationView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }
    private var fadeAnimation: Animation? { appAnimationsEnabled ? MotionSpec.quick : nil }
    private var wordChangeAnimation: Animation? {
        appAnimationsEnabled ? (reduceMotion ? MotionSpec.quick : MotionSpec.state) : nil
    }
    private var wordTransition: AnyTransition {
        .appMotionSlide(edge: .trailing, distance: 10, reduceMotion: reduceMotion, enabled: appAnimationsEnabled)
    }

    let words: [VocabWord]
    let title: String

    @StateObject private var controller = DictationController()
    @State private var loaded = false
    @State private var showSettings = false
    @State private var showPlaylist = false
    @State private var immersive = false
    @State private var dragOffset: CGFloat = 0

    private var wideLayout: Bool { horizontalSizeClass == .regular }
    private var contentMaxWidth: CGFloat { wideLayout ? 720 : .infinity }

    // 听写设置直接读写 AppSettings，改动即持久化。
    private var repeatCount: Int { store.settings.dictationRepeatCountValue }
    private var interval: Double { store.settings.dictationIntervalValue }
    private var autoNext: Bool { store.settings.dictationAutoNextValue }
    private var loopPlaylist: Bool { store.settings.dictationLoopPlaylistValue }
    private var playMeaning: Bool { store.settings.playMeaningInDictation }
    private var contentMode: DisplayMode { store.settings.dictationContentMode }

    private func setRepeatCount(_ v: Int) {
        store.updateSettings { $0.dictationRepeatCount = v }
        applySettings()
    }
    private func setInterval(_ v: Double) {
        store.updateSettings { $0.dictationInterval = v }
        applySettings()
    }
    private func setAutoNext(_ v: Bool) {
        store.updateSettings { $0.dictationAutoNext = v }
        applySettings()
    }
    private func setLoopPlaylist(_ v: Bool) {
        store.updateSettings { $0.dictationLoopPlaylist = v }
        applySettings()
    }
    private func setPlayMeaning(_ v: Bool) {
        store.updateSettings { $0.playMeaningInDictation = v }
        applySettings()
    }
    private func setContentMode(_ v: DisplayMode) {
        store.updateSettings { $0.dictationContentModeRaw = v.rawValue }
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color(.systemBackground).ignoresSafeArea()
            VStack(spacing: 0) {
                if !immersive {
                    topBar
                        .frame(maxWidth: contentMaxWidth)
                        .padding(.horizontal, 16)
                        .padding(.top, 14)
                }
                Spacer(minLength: 0)
                centerArea
                Spacer(minLength: 0)
                if !immersive {
                    bottomBar
                        .frame(maxWidth: wideLayout ? 540 : .infinity)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 6)
                }
            }
            if immersive {
                Button {
                    withAnimation(fadeAnimation) { immersive = false }
                } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.primary)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                }
                .buttonStyle(DictationGlassButtonStyle())
                .accessibilityLabel("显示控件")
                .padding(.trailing, 16)
                .padding(.top, 14)
            }
        }
        .sheet(isPresented: $showSettings) { settingsSheet }
        .sheet(isPresented: $showPlaylist) { playlistSheet }
        .onAppear { setupIfNeeded() }
        .onDisappear { controller.stop() }
    }

    private var topBar: some View {
        DictationGlassGroup(spacing: 8) {
            HStack(spacing: 8) {
                glassTextButton("完成") { dismiss() }
                // 与右侧「设置 + 沉浸」等宽，保证中间标题真正居中。
                Color.clear
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Text("\(title) · 听写")
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .dictationGlassCapsule()
                Spacer(minLength: 0)
                glassTextButton("设置") { showSettings = true }
                glassIconButton(immersive ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                    withAnimation(fadeAnimation) { immersive.toggle() }
                }
            }
        }
        .frame(height: 46)
    }

    private func glassTextButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button {
            ToolHaptic.tap()
            action()
        } label: {
            Text(label)
                .font(.system(size: 16))
                .foregroundColor(.primary)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(DictationGlassButtonStyle())
    }

    private func glassIconButton(_ name: String, action: @escaping () -> Void) -> some View {
        Button {
            ToolHaptic.tap()
            action()
        } label: {
            Image(systemName: name)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: 40, height: 40)
                .contentShape(Circle())
        }
        .buttonStyle(DictationGlassButtonStyle())
    }

    @ViewBuilder
    private var centerArea: some View {
        if let w = controller.currentWord {
            let wordVisible = contentMode != .chineseOnly || controller.showMeaning
            let meaningVisible = contentMode != .japaneseOnly || controller.showMeaning
            VStack(spacing: 14) {
                // 玻璃卡片保持稳定，只在拖拽时跟手；切词仅让内部文字淡入 / 轻移。
                ZStack {
                    VStack(spacing: 16) {
                        if wordVisible {
                            VStack(spacing: 8) {
                                Text(w.w)
                                    .font(.system(size: 56, weight: .medium))
                                    .minimumScaleFactor(0.45)
                                    .lineLimit(1)
                                    .padding(.horizontal, 12)
                                if w.k != w.w {
                                    Text(w.k)
                                        .font(.system(size: 20))
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        if meaningVisible {
                            Text(store.meaning(for: w))
                                .font(.system(size: 20))
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 12)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if !wordVisible {
                            Text("轻点显示单词")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                        }
                        if !meaningVisible {
                            Text("轻点显示释义")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                        }
                    }
                    .id(w.id)
                    .transition(wordTransition)
                }
                .animation(wordChangeAnimation, value: controller.currentWord?.id)
                .padding(.horizontal, 20)
                .padding(.vertical, 28)
                .frame(maxWidth: wideLayout ? 620 : .infinity)
                .frame(minHeight: 220)
                .dictationGlassRounded(28)
                .offset(x: dragOffset)

                Text("\(controller.currentPosition + 1) / \(max(controller.order.count, 1))")
                    .font(.system(size: 14, weight: .medium))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .dictationGlassCapsule()
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: contentMaxWidth)
            .frame(minHeight: 300)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(fadeAnimation) { controller.showMeaning.toggle() }
            }
            .gesture(
                DragGesture(minimumDistance: 30)
                    .onChanged { value in
                        guard motionAllowed else { return }
                        let raw = value.translation.width * 0.35
                        dragOffset = max(-40, min(40, raw))
                    }
                    .onEnded { value in
                        if motionAllowed {
                            withAnimation(MotionSpec.quick) { dragOffset = 0 }
                        } else {
                            dragOffset = 0
                        }
                        if value.translation.width < -50 {
                            controller.next()
                        } else if value.translation.width > 50 {
                            controller.prev()
                        }
                    }
            )
        } else {
            Text("当前词单没有可播放的单词")
                .foregroundColor(.secondary)
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 12) {
            // 主播放控制
            DictationGlassGroup(spacing: 16) {
                HStack(spacing: 16) {
                    bottomIconButton("chevron.left", label: "上一个") {
                        controller.prev()
                    }
                    bottomIconButton(
                        controller.isPaused || !controller.isPlaying ? "play.fill" : "pause.fill",
                        label: controller.isPaused || !controller.isPlaying ? "播放" : "暂停",
                        size: 48
                    ) {
                        controller.togglePlayPause()
                    }
                    bottomIconButton("chevron.right", label: "下一个") {
                        controller.next()
                    }
                }
            }
            // 辅助操作
            DictationGlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    bottomTextButton("随机", icon: "shuffle", accessibility: "随机切词") {
                        controller.shufflePlaylist()
                    }
                    bottomTextButton("播放列表", icon: "list.bullet", accessibility: "播放列表") {
                        showPlaylist = true
                    }
                    bottomTextButton("重播", icon: "arrow.clockwise", accessibility: "重播当前词") {
                        controller.replay()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func bottomTextButton(_ label: String, icon: String, accessibility: String, action: @escaping () -> Void) -> some View {
        Button {
            ToolHaptic.tap()
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                Text(label)
                    .font(.system(size: 15))
            }
            .foregroundColor(.brandBlue)
            .padding(.horizontal, 14)
            .frame(height: 42)
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(DictationGlassButtonStyle())
        .accessibilityLabel(accessibility)
    }

    private func bottomIconButton(_ icon: String, label: String, size: CGFloat = 44, action: @escaping () -> Void) -> some View {
        Button {
            ToolHaptic.tap()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: size >= 48 ? 20 : 17, weight: .medium))
                .foregroundColor(.brandBlue)
                .frame(width: size, height: size)
                .contentShape(Circle())
                .contentTransition(motionAllowed ? .symbolEffect(.replace) : .identity)
                .animation(motionAllowed ? MotionSpec.quick : nil, value: icon)
        }
        .buttonStyle(DictationGlassButtonStyle())
        .accessibilityLabel(label)
    }

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("单词重复次数：\(repeatCount)", value: Binding(get: { repeatCount }, set: setRepeatCount), in: 1...8)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("单词间隔：\(Int(interval)) 秒")
                        Slider(value: Binding(get: { interval }, set: setInterval), in: 1...8, step: 1)
                    }
                    Toggle("自动播放下一个", isOn: Binding(get: { autoNext }, set: setAutoNext))
                    Toggle("循环播放", isOn: Binding(get: { loopPlaylist }, set: setLoopPlaylist))
                    Toggle("播放中文释义", isOn: Binding(get: { playMeaning }, set: setPlayMeaning))
                } header: {
                    Text("播放设置")
                } footer: {
                    Text("切到桌面或锁屏后继续播放")
                }
                Section("显示内容") {
                    Picker("单语显示", selection: Binding(get: { contentMode }, set: setContentMode)) {
                        ForEach(DisplayMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                }
            }
            .navigationTitle("听写设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { showSettings = false }
                }
            }
        }
        .presentationDragIndicator(.visible)
        .presentationDetents([.medium, .large])
    }

    private var playlistSheet: some View {
        NavigationStack {
            List {
                ForEach(controller.words) { w in
                    playlistRow(w)
                }
            }
            .listStyle(.plain)
            .navigationTitle("播放列表（\(controller.words.count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { showPlaylist = false }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func playlistRow(_ w: VocabWord) -> some View {
        let isCurrent = controller.currentWord?.id == w.id
        let included = controller.included[w.id] ?? true
        return Button {
            controller.toggleInclude(w)
        } label: {
            HStack(spacing: 8) {
                Text(w.w)
                    .font(.system(size: 17, weight: isCurrent ? .semibold : .regular))
                    .foregroundColor(isCurrent ? .brandOrange : (included ? .primary : Color.secondary.opacity(0.55)))
                if w.k != w.w {
                    Text(w.k)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 6)
                Text(store.meaning(for: w))
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Image(systemName: included ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(included ? .brandBlue : Color.secondary.opacity(0.4))
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                controller.includeAndJump(w)
            }
        )
    }

    private func setupIfNeeded() {
        guard !loaded else { return }
        loaded = true
        controller.load(words, title: title)
        applySettings()
    }

    private func applySettings() {
        controller.configure(
            repeatCount: repeatCount,
            interval: interval,
            autoNext: autoNext,
            loopPlaylist: loopPlaylist,
            playMeaning: playMeaning,
            speechRate: Float(store.settings.speechRate)
        )
    }
}

/// iOS 26+ 使用 Liquid Glass 容器，低版本直接平铺内容。
private struct DictationGlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

/// 听写模式按钮样式：iOS 26+ 使用可交互 Liquid Glass，低版本回退超薄材质。
private struct DictationGlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        DictationGlassButtonBody(configuration: configuration)
    }
}

private struct DictationGlassButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var canScale: Bool {
        appAnimationsEnabled && !reduceMotion
    }

    @ViewBuilder
    var body: some View {
        if #available(iOS 26.0, *) {
            configuration.label
                .glassEffect(.regular.interactive(), in: Capsule(style: .continuous))
                .scaleEffect(canScale && configuration.isPressed ? 0.94 : 1)
                .opacity(configuration.isPressed ? 0.85 : 1)
                .animation(canScale ? MotionSpec.press : nil, value: configuration.isPressed)
        } else {
            configuration.label
                .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                .overlay(Capsule(style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
                .opacity(configuration.isPressed ? 0.7 : 1)
        }
    }
}

private extension View {
    @ViewBuilder
    func dictationGlassCapsule() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: Capsule(style: .continuous))
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                .overlay(Capsule(style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
        }
    }

    @ViewBuilder
    func dictationGlassRounded(_ radius: CGFloat) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            self
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
        }
    }
}
