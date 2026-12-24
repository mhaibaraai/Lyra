import Foundation

enum LyricPresentation: Equatable, Sendable {
    case hidden
    case lyric(index: Int, nextIndex: Int?, elapsed: TimeInterval)
    case cue(total: TimeInterval, remaining: TimeInterval)
}

struct LyricDecision: Equatable, Sendable {
    let presentation: LyricPresentation
    let nextWake: TimeInterval?
}

enum LyricSchedule {
    static let announceDuration: TimeInterval = 2.5
    static let shortGapHoldThreshold: TimeInterval = 3.0
    static let leadInDuration: TimeInterval = 2.5

    /// Binary search: returns index of the last line with `start <= t`, or `-1` before the first line.
    static func index(of t: TimeInterval, in lines: [Line]) -> Int {
        var lo = 0
        var hi = lines.count - 1
        var ans = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].start <= t {
                ans = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return ans
    }

    /// Computes what the overlay should display at `position` and when the engine should wake next.
    static func decide(at position: TimeInterval, in lines: [Line]) -> LyricDecision {
        guard !lines.isEmpty else { return LyricDecision(presentation: .hidden, nextWake: nil) }

        let idx = index(of: position, in: lines)
        if idx < 0 {
            guard let firstIndex = nextNonBlank(from: 0, in: lines) else {
                return LyricDecision(presentation: .hidden, nextWake: nil)
            }
            let first = lines[firstIndex]
            let wait = first.start - position
            if wait <= leadInDuration {
                let total = max(0.01, min(first.start, leadInDuration))
                return LyricDecision(
                    presentation: .cue(total: total, remaining: max(0, wait)),
                    nextWake: first.start
                )
            }
            return LyricDecision(presentation: .hidden, nextWake: first.start - leadInDuration)
        }

        if lines[idx].isBlank,
            let prior = lines[..<idx].lastIndex(where: { !$0.isBlank }),
            let next = nextNonBlank(from: idx + 1, in: lines),
            lines[next].start - lines[prior].end <= shortGapHoldThreshold
        {
            return LyricDecision(
                presentation: .lyric(
                    index: prior, nextIndex: next, elapsed: max(0, lines[prior].end - lines[prior].start)),
                nextWake: lines[next].start)
        }
        let line = lines[idx]
        let upcomingIndex = nextNonBlank(from: idx + 1, in: lines)

        if !line.isBlank && position < line.end {
            let wake: TimeInterval
            if let upcomingIndex {
                wake = min(lines[upcomingIndex].start, line.end)
            } else {
                wake = line.end
            }
            return LyricDecision(
                presentation: .lyric(index: idx, nextIndex: upcomingIndex, elapsed: max(0, position - line.start)),
                nextWake: wake
            )
        }

        guard let upcomingIndex else {
            return LyricDecision(presentation: .hidden, nextWake: nil)
        }

        let upcoming = lines[upcomingIndex]
        let wait = upcoming.start - position

        if !line.isBlank {
            let gap = upcoming.start - line.end
            if gap <= shortGapHoldThreshold {
                return LyricDecision(
                    presentation: .lyric(
                        index: idx,
                        nextIndex: upcomingIndex,
                        elapsed: max(0, line.end - line.start)
                    ),
                    nextWake: upcoming.start
                )
            }
        }

        if wait <= leadInDuration {
            let prevEnd = lastNonBlankEnd(upTo: idx, in: lines) ?? 0
            let gap = max(0.01, upcoming.start - prevEnd)
            let total = max(0.01, min(gap, leadInDuration))
            return LyricDecision(
                presentation: .cue(total: total, remaining: max(0, wait)),
                nextWake: upcoming.start
            )
        }

        return LyricDecision(presentation: .hidden, nextWake: upcoming.start - leadInDuration)
    }

    /// Resolves what the overlay should hold while paused: keep the active lyric line at its paused
    /// progress, fall back to the most recent spoken line during an interlude/outro, or `.hidden`
    /// before the first line so the engine can display the track title.
    static func decidePaused(at position: TimeInterval, in lines: [Line]) -> LyricPresentation {
        guard !lines.isEmpty else { return .hidden }
        let active = decide(at: position, in: lines).presentation
        if case .lyric = active {
            return active
        }
        let idx = index(of: position, in: lines)
        guard idx >= 0, let prior = lines[...idx].lastIndex(where: { !$0.isBlank }) else {
            return .hidden
        }
        return .lyric(
            index: prior,
            nextIndex: nextNonBlank(from: prior + 1, in: lines),
            elapsed: max(0, lines[prior].end - lines[prior].start)
        )
    }

    static func shouldShowAnnounce(
        remaining: TimeInterval,
        at position: TimeInterval,
        in lines: [Line]?
    ) -> Bool {
        guard remaining > 0 else { return false }
        guard let lines, !lines.isEmpty else { return true }
        let idx = index(of: position, in: lines)
        if idx >= 0 && !lines[idx].isBlank && position < lines[idx].end {
            return false
        }
        return true
    }

    static func announceWakeDelay(
        remaining: TimeInterval,
        at position: TimeInterval,
        in lines: [Line]?
    ) -> TimeInterval {
        guard let nextStart = lines?.first(where: { !$0.isBlank && $0.start > position })?.start else {
            return remaining
        }
        return min(remaining, nextStart - position)
    }

    private static func nextNonBlank(from start: Int, in lines: [Line]) -> Int? {
        guard start < lines.count else { return nil }
        for i in start..<lines.count where !lines[i].isBlank {
            return i
        }
        return nil
    }

    private static func lastNonBlankEnd(upTo index: Int, in lines: [Line]) -> TimeInterval? {
        guard index >= 0 else { return nil }
        for i in stride(from: min(index, lines.count - 1), through: 0, by: -1) where !lines[i].isBlank {
            return lines[i].end
        }
        return nil
    }
}
