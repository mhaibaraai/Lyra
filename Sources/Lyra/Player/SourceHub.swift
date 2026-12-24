import Foundation

/// 合并多个播放器：谁最近开始播放，就以谁为准。
/// 后台播放器的暂停/停止事件不会覆盖当前正在听的那个。
@MainActor
final class SourceHub: PlayerSource {
    var onChange: ((PlaybackState) -> Void)?

    private let sources: [PlayerSource]
    private var playing: [Int] = []
    private var latest: [Int: PlaybackState] = [:]
    private var selected: Int?

    init(_ sources: [PlayerSource]) {
        self.sources = sources
        for (i, source) in sources.enumerated() {
            source.onChange = { [weak self] state in self?.receive(i, state) }
        }
    }

    func start() {
        for source in sources { source.start() }
    }
    func stop() {
        for source in sources { source.stop() }
        playing.removeAll()
        latest.removeAll()
        selected = nil
    }

    func syncIfNeeded() {
        for source in sources { source.syncIfNeeded() }
    }

    func fetchArtwork() async -> PlayerArtwork? {
        guard let source = activeSource() else { return nil }
        return await source.fetchArtwork()
    }

    func perform(_ command: PlayerCommand) async {
        guard let source = activeSource() else { return }
        await source.perform(command)
    }

    private func activeSource() -> PlayerSource? {
        selected.map { sources[$0] }
    }

    private func receive(_ index: Int, _ state: PlaybackState) {
        let previous = latest.updateValue(state, forKey: index)
        let priorSelection = selected
        if state.status != .playing || previous?.status != .playing || previous?.track != state.track {
            playing.removeAll { $0 == index }
            if state.status == .playing { playing.append(index) }
        }

        // Background corrections must never move the controls away from the displayed song.
        if let active = playing.last {
            selected = active
        } else if selected.flatMap({ latest[$0]?.track }) == nil {
            selected = sources.indices.first { latest[$0]?.track != nil }
        }
        if let selected {
            if selected == index || selected != priorSelection, let current = latest[selected] {
                onChange?(current)
            }
        } else if priorSelection == index || state.message != nil || previous?.message != nil {
            onChange?(state)
        }
    }
}
