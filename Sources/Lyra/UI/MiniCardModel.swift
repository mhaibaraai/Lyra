import CoreGraphics
import Foundation
import QuartzCore

enum MiniCardLayout: Equatable, Sendable {
    case coverOnly
    case verticalSplit(coverSide: CGFloat)
    case horizontalSplit(coverSide: CGFloat)

    var showsLyrics: Bool {
        switch self {
        case .coverOnly: return false
        case .verticalSplit, .horizontalSplit: return true
        }
    }

    /// Resolves the dynamic card layout from the current window content size.
    static func resolve(for size: CGSize) -> MiniCardLayout {
        let w = max(1, size.width)
        let h = max(1, size.height)
        if w >= h * 1.35 && w >= 420 {
            let side = floor(max(180, min(h, w - 200)))
            return .horizontalSplit(coverSide: side)
        }
        if h > w + 72 {
            let side = floor(max(180, min(w, h - 120)))
            return .verticalSplit(coverSide: side)
        }
        return .coverOnly
    }
}

enum MiniCardLogic {
    static let manualScrollCooldown: TimeInterval = 4.0

    /// Returns the index in `lines` (assumed non-blank, sorted by start) that should be highlighted at `position`.
    static func activeLineIndex(at position: TimeInterval, in lines: [Line]) -> Int? {
        guard !lines.isEmpty, position.isFinite else { return nil }
        let idx = LyricSchedule.index(of: position, in: lines)
        return idx >= 0 ? idx : nil
    }

    /// Returns the sung progress in `[0, 1]` for a single line at `position`.
    static func wordProgress(for line: Line, at position: TimeInterval) -> Double {
        guard position.isFinite else { return 0 }
        if position <= line.start { return 0 }
        if position >= line.end { return 1 }
        guard line.words.count > 1 else {
            let duration = max(line.end - line.start, 0.01)
            return min(max((position - line.start) / duration, 0), 1)
        }
        let totalChars = max(1, line.words.reduce(0) { $0 + $1.text.count })
        var completed = 0.0
        for word in line.words {
            let len = Double(word.text.count)
            if position >= word.end {
                completed += len
            } else if position > word.start {
                let dur = max(word.end - word.start, 0.001)
                completed += len * min(max((position - word.start) / dur, 0), 1)
                break
            } else {
                break
            }
        }
        return min(max(completed / Double(totalChars), 0), 1)
    }

    static func shouldAutoScroll(
        now: Date = Date(),
        lastManualScroll: Date?,
        cooldown: TimeInterval = manualScrollCooldown
    ) -> Bool {
        guard let lastManualScroll else { return true }
        return now.timeIntervalSince(lastManualScroll) >= cooldown
    }

    static func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func formatRemaining(_ elapsed: TimeInterval, duration: TimeInterval) -> String {
        guard elapsed.isFinite, duration.isFinite, duration > 0 else { return "-0:00" }
        let remaining = max(0, Int((duration - elapsed).rounded(.up)))
        return String(format: "-%d:%02d", remaining / 60, remaining % 60)
    }
}

@MainActor
final class MiniCardModel: ObservableObject {
    @Published var track: TrackInfo?
    @Published var status: PlayStatus = .stopped
    @Published var clock = PlaybackClock()
    @Published var timeline = LyricTimeline()
    @Published var lines: [Line] = []
    @Published var lyricsStatus: String = L10n.string("status.waiting")
    @Published var lyricsSource: LyricOrigin?
    @Published var isWordSynced = false
    @Published var artwork: ProcessedArtwork?
    @Published var script: DesktopStyle.Script = .simplified
    @Published var karaoke = true
    @Published var overlayEnabled = true
    @Published var pinned = true
    @Published var showTranslation = true
    @Published var isVisible = false
    @Published var manualScrollAt: Date?
    @Published var activeIndex: Int?
    @Published var hoveredLineIndex: Int?

    var artworkTrackKey: String?

    var palette: ArtworkPalette {
        artwork?.palette ?? .fallback
    }

    var hasTranslation: Bool {
        lines.contains { $0.cleanTranslation != nil }
    }

    func playbackPosition(at host: CFTimeInterval = CACurrentMediaTime()) -> TimeInterval {
        let raw = clock.position(at: host)
        guard raw.isFinite else { return 0 }
        let upper = track?.duration ?? 0
        if upper > 0 { return min(max(0, raw), upper) }
        return max(0, raw)
    }

    func lyricPosition(at host: CFTimeInterval = CACurrentMediaTime()) -> TimeInterval {
        timeline.lyricTime(at: clock.position(at: host))
    }

    func seekPosition(forLyric time: TimeInterval) -> TimeInterval {
        timeline.playbackTime(at: time, duration: track?.duration)
    }

    func displayText(_ text: String) -> String {
        var style = DesktopStyle()
        style.script = script
        return style.convert(text)
    }

    func noteManualScroll(now: Date = Date()) {
        manualScrollAt = now
    }

    func resumeAutoScroll() {
        manualScrollAt = nil
    }

    func shouldAutoScroll(now: Date = Date()) -> Bool {
        MiniCardLogic.shouldAutoScroll(now: now, lastManualScroll: manualScrollAt)
    }
}
