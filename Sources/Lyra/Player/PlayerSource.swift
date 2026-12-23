import Foundation

enum PlayerCommand: Equatable, Sendable {
    case togglePlayPause
    case nextTrack
    case previousTrack
    case seek(TimeInterval)

    /// Clamps a seek target to a valid, finite playback position in seconds.
    static func clampedSeek(_ raw: TimeInterval) -> TimeInterval? {
        guard raw.isFinite else { return nil }
        return min(max(0, raw), TimedText.maxSeconds)
    }
}

@MainActor
protocol PlayerSource: AnyObject {
    var onChange: ((PlaybackState) -> Void)? { get set }
    func start()
    func stop()
    func syncIfNeeded()
    func fetchArtwork() async -> PlayerArtwork?
    func perform(_ command: PlayerCommand) async
}

extension PlayerSource {
    func syncIfNeeded() {}
    func fetchArtwork() async -> PlayerArtwork? { nil }
    func perform(_ command: PlayerCommand) async {}
}
