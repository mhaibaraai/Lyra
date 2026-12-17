import Foundation

/// 合并多个播放器：谁最近开始播放，就以谁为准。
/// 后台播放器的暂停/停止事件不会覆盖当前正在听的那个。
@MainActor
final class SourceHub: PlayerSource {
    var onChange: ((PlaybackState) -> Void)?

    private let sources: [PlayerSource]
    private var playing: [Int] = []
    private var latest: [Int: PlaybackState] = [:]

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
    }

    private func receive(_ index: Int, _ state: PlaybackState) {
        let previous = latest[index]
        let wasActive = playing.last == index
        latest[index] = state
        if state.status == .playing {
            if previous?.status != .playing || previous?.track != state.track {
                playing.removeAll { $0 == index }
                playing.append(index)
            }
            if playing.last == index { onChange?(state) }
        } else {
            playing.removeAll { $0 == index }
            if wasActive {
                onChange?(playing.last.flatMap { latest[$0] } ?? state)
            } else if playing.isEmpty, previous?.status == .paused || state.message != nil || previous?.message != nil {
                onChange?(state)
            }
        }
    }
}
