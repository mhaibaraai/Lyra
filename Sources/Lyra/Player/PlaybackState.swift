import CryptoKit
import Foundation
import QuartzCore

struct TrackInfo: Codable, Hashable, Sendable {
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval

    var embedded: String?
    var spotifyID: String?
    var sharedKey: String?

    // 不同版本可能同名，不能共享时间轴。
    var cacheKey: String {
        if let sharedKey { return sharedKey }
        let raw = "\(Self.normalize(artist))|\(Self.normalize(title))|\(Self.normalize(album))|\(duration.rounded())"
        return SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum PlayStatus: Sendable { case stopped, paused, playing }

/// 统一时钟：只存锚点，任意时刻的位置 = 锚点 + 经过的时间 × 速率。
/// 只有播放/暂停/seek/切歌时才更新锚点，平时不需要任何定时刷新。
struct PlaybackClock: Equatable, Sendable {
    var anchorPosition: TimeInterval = 0
    var anchorHost: CFTimeInterval = 0
    var rate: Double = 0

    static let driftTolerance: TimeInterval = 0.1

    // 拖动后播放器可能还在缓冲，位置稳定后再恢复每秒采样。
    func sampleInterval(at host: CFTimeInterval = CACurrentMediaTime()) -> TimeInterval {
        let settlingTime: TimeInterval = 4
        return host - anchorHost < settlingTime ? Self.driftTolerance : 1
    }

    func needsCorrection(position actual: TimeInterval, at host: CFTimeInterval = CACurrentMediaTime()) -> Bool {
        abs(actual - position(at: host)) > Self.driftTolerance
    }

    func position(at host: CFTimeInterval = CACurrentMediaTime()) -> TimeInterval {
        anchorPosition + (host - anchorHost) * rate
    }
}

enum PlaybackNotice: Equatable, Sendable {
    case permissionDenied(Player)
    case retrying(Player)

    var localizedMessage: String {
        let app: String
        switch self {
        case .permissionDenied(let player), .retrying(let player):
            app = player == .music ? L10n.string("player.music") : L10n.string("player.spotify")
        }
        switch self {
        case .permissionDenied: return L10n.format("player.permissionDenied", app)
        case .retrying: return L10n.format("player.retrying", app)
        }
    }
}

struct PlaybackState: Sendable {
    var status: PlayStatus = .stopped
    var track: TrackInfo?
    var clock = PlaybackClock()
    var message: String?
    var notice: PlaybackNotice?
    var player: Player?

    var displayMessage: String? {
        notice?.localizedMessage ?? message
    }
}

struct LyricTimeline: Equatable, Sendable {
    private let offset: TimeInterval

    init(songOffset: TimeInterval = 0, outputDelay: TimeInterval = 0) {
        offset = songOffset - outputDelay
    }

    func lyricTime(at playback: TimeInterval) -> TimeInterval { playback + offset }

    func playbackTime(at lyric: TimeInterval, duration: TimeInterval?) -> TimeInterval {
        let position = max(0, lyric - offset)
        guard let duration, duration > 0 else { return position }
        return min(duration, position)
    }
}
