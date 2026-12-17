import AppKit
import QuartzCore
import UniformTypeIdentifiers

/// 把 播放状态 + 歌词 + 时钟 连起来。
/// 没有逐帧定时器：只在 状态变化 / 下一行开始 这两种时刻醒来。
@MainActor
final class Engine {
    let overlay = OverlayController()
    var onStatus: ((String) -> Void)?
    var onMenuBarVisibilityChange: ((Bool) -> Void)?

    let output = OutputMonitor()
    let desktop = DesktopModel()
    var track: TrackInfo? { state.track }
    private var noticeEnd = Date.distantPast
    private let source: PlayerSource
    private var resolution: Task<Void, Never>?
    private var pending: PlaybackState?
    private var searchTask: Task<Void, Never>?
    let store = LyricsStore(providers: LibrarySource.ordered.filter(\.enabled).map(\.provider))
    private let prefs = Preferences()
    private var state = PlaybackState()
    private(set) var lyrics: Lyrics?
    private var lyricsStatus = ""
    private var loadTask: Task<Void, Never>?
    private var timer: Timer?

    init(source: PlayerSource) {
        self.source = source
        output.changed = { [weak self] in self?.refresh() }
        overlay.enabled = prefs.overlayEnabled
        overlay.onScreenMove = { [weak self] in self?.desktop.objectWillChange.send() }
        overlay.onEnvironmentChange = { [weak self] in self?.refresh() }
        desktop.changed = { [weak self] style in
            self?.overlay.style = style
            self?.onMenuBarVisibilityChange?(style.showMenuBarIcon)
            self?.refresh()
        }
        desktop.sourcesChanged = { [weak self] in self?.sourcesChanged() }
        source.onChange = { [weak self] new in self?.handle(new) }
    }

    func start() { source.start() }

    // MARK: - 菜单用的接口

    var overlayEnabled: Bool {
        get { prefs.overlayEnabled }
        set {
            prefs.overlayEnabled = newValue
            overlay.enabled = newValue
            refresh()
        }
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
        if !pinned, let track, !editing { load(track, force: false) }
    }

    func search(_ track: TrackInfo, receive: @escaping (Result<[Lyrics], Error>) -> Void) -> Task<Void, Never> {
        searchTask?.cancel()
        let job = Task { [store] in
            do {
                try Task.checkCancellation()
                let matches = try await store.search(track)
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
                showError("无法解除锁定，请检查本地歌词文件的访问权限。")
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
            showError("歌曲已切换，请重新选择歌词。")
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
                showError("无法导入，请检查文件是否包含有效的同步歌词，且不超过 2 MB。")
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
        state = PlaybackState()
        pinned = false
        lyrics = nil
        lyricsStatus = ""
        refresh()
        guard let song = new.track else {
            onStatus?(new.message ?? "等待播放…")
            return
        }
        pending = new
        onStatus?("正在识别歌曲…")
        resolution = Task { [weak self, store] in
            let resolved = await store.resolve(song)
            guard let self, !Task.isCancelled, let latest = pending else { return }
            pending = nil
            state = latest
            state.track = resolved
            if desktop.style.announce { noticeEnd = Date().addingTimeInterval(LyricSchedule.announceDuration) }
            load(resolved, force: false)
            refresh()
        }
    }

    private func load(_ track: TrackInfo, force: Bool, cachedOnly: Bool = false) {
        loadTask?.cancel()
        lyricsStatus = "获取歌词中…"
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
                lyricsStatus = pinned ? "本地歌词无法读取，请重新导入" : "获取失败，请重新获取歌词"
                publishStatus()
            }
        }
    }

    private func display(_ result: Lyrics?) {
        lyrics = result
        if let result {
            lyricsStatus = (result.isWordSynced ? "逐字歌词 · " : "行级歌词 · ") + result.source
        } else {
            lyricsStatus = "未找到同步歌词，可导入本地文件"
        }
        publishStatus()
        refresh()
    }

    private func publishStatus() {
        guard let t = state.track else {
            onStatus?("等待播放…")
            return
        }
        onStatus?("\(t.title) — \(t.artist) · \(lyricsStatus)")
    }

    // MARK: - 渲染调度

    private func refresh() {
        timer?.invalidate()
        timer = nil

        guard state.status == .playing, let track else {
            overlay.hasTrack = state.track != nil
            overlay.hide()
            return
        }
        overlay.hasTrack = true

        let key = track.cacheKey
        let pos = state.clock.position() + prefs.offset(for: key) - output.delay
        let remaining = noticeEnd.timeIntervalSinceNow
        if desktop.style.announce, LyricSchedule.shouldShowAnnounce(remaining: remaining, at: pos, in: lyrics?.lines) {
            let text = [track.title, track.artist].filter { !$0.isEmpty }.joined(separator: " — ")
            schedule(after: LyricSchedule.announceWakeDelay(remaining: remaining, at: pos, in: lyrics?.lines))
            overlay.show(
                current: Line(start: 0, end: 2, words: [Word(start: 0, end: 2, text: text)]), next: nil, elapsed: 0)
            return
        }

        guard let lyrics, !lyrics.lines.isEmpty else {
            overlay.hide()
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
            overlay.show(current: lines[index], next: nextIndex.map { lines[$0] }, elapsed: elapsed)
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
