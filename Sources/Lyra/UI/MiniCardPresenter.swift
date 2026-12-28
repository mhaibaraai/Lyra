import Foundation

@MainActor
final class MiniCardPresenter {
    let model = MiniCardModel()
    private let source: PlayerSource
    private let loader: ArtworkLoader
    private let remoteLookup: @Sendable (TrackInfo) async -> URL?
    private var artworkTask: Task<Void, Never>?
    private var allowRemote: Bool

    init(
        source: PlayerSource,
        loader: ArtworkLoader,
        allowRemote: Bool,
        remoteLookup: @escaping @Sendable (TrackInfo) async -> URL? = { await ITunesArtwork.lookup(for: $0) }
    ) {
        self.source = source
        self.loader = loader
        self.allowRemote = allowRemote
        self.remoteLookup = remoteLookup
    }

    func setRemoteAccess(_ enabled: Bool) {
        guard enabled != allowRemote else { return }
        allowRemote = enabled
        artworkTask?.cancel()
        if model.isVisible, model.artwork == nil { loadArtwork() }
    }

    func hide() {
        model.isVisible = false
        artworkTask?.cancel()
        artworkTask = nil
        model.track = nil
        model.artwork = nil
        model.artworkTrackKey = nil
        model.lines = []
    }

    func setLyrics(_ lyrics: Lyrics?) {
        guard model.isVisible else { return }
        model.lines = lyrics?.lines.filter { !$0.isBlank } ?? []
        model.lyricsSource = lyrics?.origin
        model.isWordSynced = lyrics?.isWordSynced ?? false
    }

    func update(_ state: PlaybackState, timeline: LyricTimeline, style: DesktopStyle, status: String) {
        guard model.isVisible else { return }
        if model.track != state.track {
            model.track = state.track
            model.resumeAutoScroll()
            model.hoveredLineIndex = nil
            loadArtwork()
        }
        if model.status != state.status { model.status = state.status }
        if model.clock != state.clock { model.clock = state.clock }
        if model.timeline != timeline { model.timeline = timeline }
        if model.script != style.script { model.script = style.script }
        if model.karaoke != style.karaoke { model.karaoke = style.karaoke }
        if model.lyricsStatus != status { model.lyricsStatus = status }
        let index = MiniCardLogic.activeLineIndex(at: model.lyricPosition(), in: model.lines)
        if model.activeIndex != index { model.activeIndex = index }
    }

    private func loadArtwork() {
        artworkTask?.cancel()
        model.artwork = nil
        model.artworkTrackKey = nil
        guard let track = model.track else { return }
        let key = track.cacheKey
        artworkTask = Task { [weak self, source, loader, allowRemote, remoteLookup] in
            let loaded = await loader.load(
                for: key,
                allowRemote: allowRemote,
                fetch: { @MainActor in
                    guard !Task.isCancelled else { return nil }
                    return await source.fetchArtwork()
                },
                fallback: {
                    guard !Task.isCancelled else { return nil }
                    return await remoteLookup(track)
                }
            )
            guard let self, !Task.isCancelled, model.isVisible, model.track?.cacheKey == key else { return }
            model.artworkTrackKey = key
            model.artwork = loaded
        }
    }
}
