import AppKit
import QuartzCore
import UniformTypeIdentifiers

/// 把 播放状态 + 歌词 + 时钟 连起来。
/// 没有逐帧定时器：只在 状态变化 / 下一行开始 这两种时刻醒来。
@MainActor
final class Engine {
    let overlay = OverlayController()
    private let card: MiniCardPresenter
    var miniCardModel: MiniCardModel { card.model }
    var onStatus: ((String, String?) -> Void)?
    var onMenuBarVisibilityChange: ((Bool) -> Void)?
    var onStyleChange: ((DesktopStyle) -> Void)?

    let output = OutputMonitor()
    let desktop = DesktopModel()
    var track: TrackInfo? { state.track }
    private var noticeEnd = Date.distantPast
    private let source: PlayerSource
    private var resolution: Task<Void, Never>?
    private var pending: PlaybackState?
    private var searchTask: Task<Void, Never>?
    let store: LyricsStore
    private let prefs = Preferences()
    private enum LyricsStatusState: Equatable {
        case idle
        case identifying
        case loading
        case loaded(isWordSynced: Bool, source: LyricOrigin)
        case notFound
        case failed(pinned: Bool)

        var localizedText: String {
            switch self {
            case .idle:
                return L10n.string("status.waiting")
            case .identifying:
                return L10n.string("status.identifying")
            case .loading:
                return L10n.string("status.fetching")
            case .loaded(let isWordSynced, let source):
                let key = isWordSynced ? "status.wordSynced" : "status.lineSynced"
                return L10n.format(key, L10n.localizedSource(source))
            case .notFound:
                return L10n.string("status.notFound")
            case .failed(let pinned):
                return L10n.string(pinned ? "status.localReadFailed" : "status.fetchFailed")
            }
        }
    }

    private var state = PlaybackState()
    private var deferredLookup = false
    private(set) var lyrics: Lyrics? { didSet { card.setLyrics(lyrics) } }
    private var lyricsStatusState: LyricsStatusState = .idle
    private var loadTask: Task<Void, Never>?
    private var timer: Timer?
    private nonisolated(unsafe) var languageObserver: NSObjectProtocol?

    var isMiniCardVisible: Bool {
        get { card.model.isVisible }
        set {
            guard newValue != isMiniCardVisible else { return }
            guard newValue else {
                card.hide()
                return
            }
            card.model.isVisible = true
            card.setLyrics(lyrics)
            syncMiniCard()
            if state.status != .playing { source.syncIfNeeded() }
        }
    }

    init(source: PlayerSource, artworkLoader: ArtworkLoader = .shared, store: LyricsStore? = nil) {
        self.source = source
        self.store = store ?? LyricsStore(providers: LibrarySource.ordered.filter(\.enabled).map(\.provider))
        card = MiniCardPresenter(
            source: source, loader: artworkLoader, allowRemote: !self.store.sources.snapshot().providers.isEmpty)
        output.changed = { [weak self] in self?.refresh() }
        var initialOverlayEnabled = prefs.overlayEnabled
        if !desktop.style.showMenuBarIcon && !initialOverlayEnabled {
            initialOverlayEnabled = true
            prefs.overlayEnabled = true
        }
        overlay.enabled = initialOverlayEnabled
        miniCardModel.overlayEnabled = initialOverlayEnabled
        miniCardModel.pinned = prefs.miniCardPinned
        miniCardModel.showTranslation = prefs.miniCardShowTranslation
        miniCardModel.script = desktop.style.script
        miniCardModel.karaoke = desktop.style.karaoke
        overlay.onScreenMove = { [weak self] in self?.desktop.objectWillChange.send() }
        overlay.onEnvironmentChange = { [weak self] in
            guard let self else { return }
            self.onStyleChange?(self.desktop.style)
            self.refresh()
        }
        desktop.changed = { [weak self] style in
            guard let self else { return }
            self.overlay.style = style
            self.onMenuBarVisibilityChange?(style.showMenuBarIcon)
            self.onStyleChange?(style)
            if !style.showMenuBarIcon && !self.overlayEnabled && !self.isMiniCardVisible {
                self.overlayEnabled = true
                return
            }
            self.refresh()
        }
        desktop.sourcesChanged = { [weak self] in self?.sourcesChanged() }
        source.onChange = { [weak self] new in self?.handle(new) }
        languageObserver = NotificationCenter.default.addObserver(
            forName: .lyraLanguageDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshLocalization() }
        }
    }

    deinit {
        if let languageObserver { NotificationCenter.default.removeObserver(languageObserver) }
    }

    func refreshLocalization() {
        publishStatus()
        refresh()
    }

    func start() {
        source.start()
        publishStatus()
        refresh()
    }

    // MARK: - 菜单用的接口

    var overlayEnabled: Bool {
        get { prefs.overlayEnabled }
        set {
            prefs.overlayEnabled = newValue
            overlay.enabled = newValue
            miniCardModel.overlayEnabled = newValue
            refresh()
        }
    }

    var miniCardPinned: Bool {
        get { prefs.miniCardPinned }
        set {
            prefs.miniCardPinned = newValue
            miniCardModel.pinned = newValue
        }
    }

    var miniCardShowTranslation: Bool {
        get { prefs.miniCardShowTranslation }
        set {
            prefs.miniCardShowTranslation = newValue
            miniCardModel.showTranslation = newValue
        }
    }

    func togglePlayPause() {
        Task { [source] in await source.perform(.togglePlayPause) }
    }

    func nextTrack() {
        Task { [source] in await source.perform(.nextTrack) }
    }

    func previousTrack() {
        Task { [source] in await source.perform(.previousTrack) }
    }

    func seek(to seconds: TimeInterval) {
        guard let clamped = PlayerCommand.clampedSeek(seconds) else { return }
        Task { [source] in await source.perform(.seek(clamped)) }
    }

    var currentOffset: TimeInterval {
        guard let key = state.track?.cacheKey else { return 0 }
        return prefs.offset(for: key)
    }

    func adjustOffset(by delta: TimeInterval) {
        guard let key = state.track?.cacheKey else { return }
        prefs.setOffset((prefs.offset(for: key) + delta).rounded(toPlaces: 1), for: key)
        refresh()
    }

    func resetOffset() {
        guard let key = state.track?.cacheKey else { return }
        prefs.setOffset(0, for: key)
        refresh()
    }

    var hasTrack: Bool { state.track != nil }
    private(set) var pinned = false

    func sourcesChanged() {
        searchTask?.cancel()
        desktop.operation?.cancel()
        store.sources.replace(with: LibrarySource.ordered.filter(\.enabled).map(\.provider))
        card.setRemoteAccess(!store.sources.snapshot().providers.isEmpty)
        if !pinned, let track, !editing { load(track, force: false, cachedOnly: state.status == .paused) }
    }

    func search(
        _ track: TrackInfo, relaxed: Bool = false, receive: @escaping (Result<[Lyrics], Error>) -> Void
    ) -> Task<Void, Never> {
        searchTask?.cancel()
        let job = Task { [store] in
            do {
                try Task.checkCancellation()
                let matches = try await store.search(track, relaxed: relaxed)
                try Task.checkCancellation()
                receive(.success(matches))
            } catch { receive(.failure(error)) }
        }
        searchTask = job
        return job
    }

    enum SelectionError: Error { case trackChanged, busy }
    private(set) var editing = false

    func select(_ result: Lyrics, for song: TrackInfo) async throws {
        guard song == track else { throw SelectionError.trackChanged }
        guard !editing else { throw SelectionError.busy }
        editing = true
        defer { editing = false }
        loadTask?.cancel()
        do {
            try await store.lock(result, for: song)
        } catch {
            if song == track { load(song, force: false) }
            throw error
        }
        if song == track {
            pinned = true
            display(result)
        }
    }

    func loadCached() {
        guard let track, lyrics == nil, !pinned, !editing else { return }
        load(track, force: false, cachedOnly: true)
    }

    func reloadLyrics() {
        guard let track, !editing else { return }
        loadTask?.cancel()
        editing = true
        loadTask = Task {
            defer { editing = false }
            do {
                try await store.unlock(for: track)
                guard !Task.isCancelled, state.track == track else { return }
                pinned = false
                load(track, force: true)
            } catch {
                guard !Task.isCancelled else { return }
                showError(L10n.string("alert.unlockFailed"))
                if state.track == track { load(track, force: false) }
            }
        }
    }

    func importLyrics() {
        guard let track = state.track, !editing else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["lrc", "yrc", "krc", "ttml"].compactMap { UTType(filenameExtension: $0) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard state.track == track else {
            showError(L10n.string("alert.trackChanged"))
            return
        }
        loadTask?.cancel()
        editing = true
        loadTask = Task {
            defer { editing = false }
            do {
                let local = try await store.pin(url, track: track)
                guard !Task.isCancelled, state.track == track else { return }
                pinned = true
                display(local)
            } catch {
                guard !Task.isCancelled else { return }
                showError(L10n.string("alert.importFailed"))
                if state.track == track { load(track, force: false) }
            }
        }
    }

    private func showError(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        alert.runModal()
    }

    // MARK: - 状态流转

    private func handle(_ new: PlaybackState) {
        if var song = new.track {
            song.sharedKey = state.track?.sharedKey
            if song == state.track {
                state = new
                state.track = song
                if deferredLookup, new.status == .playing, !editing, !pinned, lyrics == nil {
                    load(song, force: false)
                }
                refresh()
                return
            }
            if new.track == pending?.track {
                pending = new
                return
            }
        }
        resolution?.cancel()
        pending = nil
        loadTask?.cancel()
        deferredLookup = false
        state = PlaybackState()
        pinned = false
        lyrics = nil
        lyricsStatusState = .idle
        guard let song = new.track else {
            state.message = new.message
            state.notice = new.notice
            refresh()
            publishStatus()
            return
        }
        pending = new
        lyricsStatusState = .identifying
        publishStatus()
        refresh()
        resolution = Task { [weak self, store] in
            let resolved = await store.resolve(song)
            guard let self, !Task.isCancelled, let latest = pending else { return }
            pending = nil
            state = latest
            state.track = resolved
            if desktop.style.announce { noticeEnd = Date().addingTimeInterval(LyricSchedule.announceDuration) }
            load(resolved, force: false, cachedOnly: latest.status == .paused)
            refresh()
        }
    }

    private func load(_ track: TrackInfo, force: Bool, cachedOnly: Bool = false) {
        loadTask?.cancel()
        deferredLookup = cachedOnly
        lyricsStatusState = .loading
        publishStatus()
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let locked = await store.isLocked(track)
                guard !Task.isCancelled, state.track == track else { return }
                pinned = locked
                let result =
                    cachedOnly && !locked
                    ? await store.cachedLyrics(for: track)
                    : try await store.lyrics(for: track, forceRefresh: force, pinned: locked)
                guard !Task.isCancelled, state.track == track else { return }
                display(result)
            } catch {
                guard !Task.isCancelled else { return }
                lyricsStatusState = .failed(pinned: pinned)
                publishStatus()
                refresh()
            }
        }
    }

    private func display(_ result: Lyrics?) {
        lyrics = result
        if let result {
            lyricsStatusState = .loaded(isWordSynced: result.isWordSynced, source: result.origin)
        } else {
            lyricsStatusState = .notFound
        }
        publishStatus()
        refresh()
    }

    private func publishStatus() {
        guard let t = state.track else {
            let text =
                pending != nil
                ? lyricsStatusState.localizedText
                : (state.displayMessage ?? L10n.string("status.waiting"))
            onStatus?(text, nil)
            syncMiniCard()
            return
        }
        onStatus?(trackHeader(for: t), lyricsStatusState.localizedText)
        syncMiniCard()
    }

    var timeline: LyricTimeline {
        LyricTimeline(songOffset: currentOffset, outputDelay: output.delay)
    }

    private func syncMiniCard() {
        guard isMiniCardVisible else { return }
        let status =
            track == nil && pending == nil
            ? (state.displayMessage ?? L10n.string("status.waiting")) : lyricsStatusState.localizedText
        card.update(state, timeline: timeline, style: desktop.style, status: status)
    }

    // MARK: - 渲染调度

    private func trackHeader(for track: TrackInfo) -> String {
        [track.title, track.artist].filter { !$0.isEmpty }.joined(separator: " — ")
    }

    private func missingLyricsText(for track: TrackInfo) -> String {
        let header = desktop.style.convert(trackHeader(for: track))
        let suffix: String
        switch lyricsStatusState {
        case .identifying, .loading, .failed:
            suffix = lyricsStatusState.localizedText
        case .idle, .loaded, .notFound:
            suffix = L10n.string("status.notFound")
        }
        return header.isEmpty ? suffix : "\(header) · \(suffix)"
    }

    private func refresh() {
        timer?.invalidate()
        timer = nil
        syncMiniCard()

        guard let track else {
            overlay.hasTrack = false
            if let pending {
                let text =
                    pending.track.map {
                        let header = desktop.style.convert(trackHeader(for: $0))
                        let suffix = lyricsStatusState.localizedText
                        return header.isEmpty ? suffix : "\(header) · \(suffix)"
                    } ?? lyricsStatusState.localizedText
                overlay.showStatus(text, paused: pending.status == .paused)
            } else {
                overlay.showStatus(state.displayMessage ?? L10n.string("status.waiting"), paused: false)
            }
            return
        }

        if state.status == .stopped {
            overlay.hasTrack = false
            overlay.showStatus(state.displayMessage ?? L10n.string("status.waiting"), paused: false)
            return
        }

        overlay.hasTrack = true
        let pos = timeline.lyricTime(at: state.clock.position())

        if state.status == .paused {
            guard let lyrics, !lyrics.lines.isEmpty else {
                overlay.showStatus(missingLyricsText(for: track), paused: true)
                return
            }
            switch LyricSchedule.decidePaused(at: pos, in: lyrics.lines) {
            case .lyric(let index, let nextIndex, let elapsed):
                overlay.show(
                    current: lyrics.lines[index],
                    next: nextIndex.map { lyrics.lines[$0] },
                    elapsed: elapsed,
                    paused: true
                )
            case .hidden, .cue:
                let header = desktop.style.convert(trackHeader(for: track))
                overlay.showStatus(header.isEmpty ? L10n.string("status.waiting") : header, paused: true)
            }
            return
        }

        guard let lyrics, !lyrics.lines.isEmpty else {
            overlay.showStatus(missingLyricsText(for: track), paused: false)
            return
        }

        let remaining = noticeEnd.timeIntervalSinceNow
        if desktop.style.announce, LyricSchedule.shouldShowAnnounce(remaining: remaining, at: pos, in: lyrics.lines) {
            let text = trackHeader(for: track)
            schedule(after: LyricSchedule.announceWakeDelay(remaining: remaining, at: pos, in: lyrics.lines))
            overlay.show(
                current: Line(start: 0, end: 2, words: [Word(start: 0, end: 2, text: text)]),
                next: nil, elapsed: 0, paused: false
            )
            return
        }

        let lines = lyrics.lines
        let decision = LyricSchedule.decide(at: pos, in: lines)
        // Arm the next boundary before drawing. Layout time must not shift the next line.
        if let nextWake = decision.nextWake {
            let rate = max(state.clock.rate, 0.1)
            schedule(after: (nextWake - pos) / rate)
        }
        switch decision.presentation {
        case .hidden:
            overlay.hide()
        case .lyric(let index, let nextIndex, let elapsed):
            overlay.show(current: lines[index], next: nextIndex.map { lines[$0] }, elapsed: elapsed, paused: false)
        case .cue(let total, let remaining):
            overlay.showCue(total: total, remaining: remaining)
        }
    }

    private func schedule(after delay: TimeInterval) {
        timer = scheduleTimer(after: max(delay, 0.001), tolerance: 0) { [weak self] in
            self?.refresh()
        }
    }

    /// 二分查找：最后一个 start <= t 的行；t 在第一行之前返回 -1。
    nonisolated static func index(of t: TimeInterval, in lines: [Line]) -> Int {
        LyricSchedule.index(of: t, in: lines)
    }
}

extension Double {
    fileprivate func rounded(toPlaces n: Int) -> Double {
        let f = pow(10.0, Double(n))
        return (self * f).rounded() / f
    }
}
