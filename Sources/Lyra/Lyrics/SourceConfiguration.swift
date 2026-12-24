import Foundation

/// Shared by all tasks created for one source configuration, including mirror requests.
final class QueryScope: @unchecked Sendable {
    @TaskLocal static var current: QueryScope?
    let providers: [LyricsProvider]

    init(_ providers: [LyricsProvider]) { self.providers = providers }
    private let lock = NSLock()
    private var invalidated = false

    func invalidate() { lock.withLock { invalidated = true } }

    func check() throws {
        try Task.checkCancellation()
        if lock.withLock({ invalidated }) { throw CancellationError() }
    }
}

final class SourceConfiguration: @unchecked Sendable {
    private let lock = NSLock()
    private var scope: QueryScope

    private let breaker: SourceCircuitBreaker

    init(_ providers: [LyricsProvider], breaker: SourceCircuitBreaker) {
        scope = QueryScope(providers)
        self.breaker = breaker
    }

    func snapshot() -> QueryScope { lock.withLock { scope } }

    func replace(with providers: [LyricsProvider]) {
        lock.withLock {
            scope.invalidate()
            scope = QueryScope(providers)
        }
    }
    struct CollectionOutcome: Sendable {
        var ranked: [LyricCandidate]
        var best: LyricCandidate?
        var anySucceeded: Bool
        var lastError: Error?
    }

    /// Queries enabled providers concurrently, ranks candidates by synced progress,
    /// foreign-language Chinese translation, and cross-source consensus, then borrows
    /// Chinese translations onto a word-synced foreign winner when missing.
    func collectRanked(
        for track: TrackInfo,
        perProviderLimit: Int,
        earlySettle: Bool = false,
        useCircuitBreaker: Bool = false,
        relaxed: Bool = false,
        configuration: QueryScope? = nil
    ) async throws -> CollectionOutcome {
        let scope = configuration ?? snapshot()
        try scope.check()
        guard (0...TimedText.maxSeconds).contains(track.duration) else { throw CocoaError(.fileReadCorruptFile) }
        let providers = scope.providers
        guard !providers.isEmpty else {
            return CollectionOutcome(ranked: [], best: nil, anySucceeded: true, lastError: nil)
        }

        var activeProviders: [(order: Int, provider: LyricsProvider)] = []
        for (order, provider) in providers.enumerated() {
            if useCircuitBreaker, await breaker.isOpen(for: provider.name) { continue }
            activeProviders.append((order, provider))
        }
        // If every provider is currently cooled down, still probe all of them so connectivity recovery works.
        if activeProviders.isEmpty {
            activeProviders = providers.enumerated().map { ($0.offset, $0.element) }
        }

        enum ProviderOutcome: Sendable {
            case success(String, [LyricCandidate])
            case failure(String, Error)
            case settleTick
        }

        var rawCandidates: [LyricCandidate] = []
        var anySucceeded = false
        var lastError: Error?
        var pendingProviders = activeProviders.count
        var settleWindowOpen = false

        await withTaskGroup(of: ProviderOutcome.self) { group in
            for entry in activeProviders {
                let order = entry.order
                let provider = entry.provider
                group.addTask {
                    do {
                        let found = try await QueryScope.$current.withValue(scope) {
                            try await TrackMatch.$relaxedSearch.withValue(relaxed) {
                                try scope.check()
                                return try await provider.search(track, limit: perProviderLimit)
                            }
                        }
                        let tagged = found.map { item -> LyricCandidate in
                            var copy = item
                            copy.providerOrder = order
                            return copy
                        }
                        return .success(provider.name, tagged)
                    } catch {
                        return .failure(provider.name, error)
                    }
                }
            }

            if earlySettle, activeProviders.count > 2 {
                group.addTask {
                    try? await Task.sleep(nanoseconds: 1_800_000_000)
                    return .settleTick
                }
            }

            for await result in group {
                switch result {
                case .success(let name, let items):
                    pendingProviders -= 1
                    anySucceeded = true
                    rawCandidates.append(contentsOf: items)
                    await breaker.recordSuccess(for: name)
                case .failure(let name, let error):
                    pendingProviders -= 1
                    if !isCancellationError(error) {
                        lastError = error
                        await breaker.recordFailure(for: name)
                        NSLog("Lyra: %@ 请求失败 (%ld)", name, (error as NSError).code)
                    }
                case .settleTick:
                    settleWindowOpen = true
                }

                if pendingProviders == 0 {
                    group.cancelAll()
                    break
                }
                if earlySettle, settleWindowOpen, hasStrongWinner(in: rawCandidates, for: track) {
                    group.cancelAll()
                    break
                }
            }
        }
        try scope.check()

        let ranked = TrackMatch.$relaxedSearch.withValue(relaxed) {
            LyricRanking.rank(rawCandidates, for: track)
        }
        guard let top = ranked.first else {
            return CollectionOutcome(ranked: [], best: nil, anySucceeded: anySucceeded, lastError: lastError)
        }
        let enhanced = LyricRanking.borrowTranslation(into: top, from: Array(ranked.dropFirst()))
        try scope.check()
        return CollectionOutcome(ranked: ranked, best: enhanced, anySucceeded: anySucceeded, lastError: lastError)
    }

    private func hasStrongWinner(in candidates: [LyricCandidate], for track: TrackInfo) -> Bool {
        let ranked = LyricRanking.rank(candidates, for: track)
        guard let top = ranked.first, LyricRanking.hasGenuineWordTiming(top.lyrics.lines) else { return false }
        let distinctProviders = Set(ranked.map(\.lyrics.source)).count
        guard distinctProviders >= 2 || top.isDirectIDMatch else { return false }
        if !LyricRanking.isForeignLyric(top.lyrics.lines) { return true }
        if LyricRanking.hasUsableChineseTranslation(top.lyrics.lines) { return true }
        let borrowed = LyricRanking.borrowTranslation(into: top, from: Array(ranked.dropFirst()))
        return LyricRanking.hasUsableChineseTranslation(borrowed.lyrics.lines)
    }
}
