import Foundation
import Testing

@testable import Lyra

@Test func supportedPlayers() {
    #expect(Player.allCases.map(\.rawValue) == ["com.apple.Music", "com.spotify.client"])
    #expect(Player.music.notification == "com.apple.Music.playerInfo")
    #expect(Player.spotify.notification == "com.spotify.client.PlaybackStateChanged")
    #expect(Player.music.seconds(210.5) == 210.5)
    #expect(Player.spotify.seconds(210500) == 210.5)
}

@MainActor
@Test func switchingPlayers() {
    let music = ScriptPlayerSource(.music)
    let spotify = ScriptPlayerSource(.spotify)
    let hub = SourceHub([music, spotify])
    var events: [PlayStatus] = []
    hub.onChange = { events.append($0.status) }
    music.onChange?(PlaybackState(status: .playing))
    spotify.onChange?(PlaybackState(status: .playing))
    music.onChange?(PlaybackState(status: .paused))
    spotify.onChange?(PlaybackState(status: .paused))
    #expect(events == [.playing, .playing, .paused])
}

@MainActor
@Test func lyricTiming() {
    let lines = LRCParser.parse("[00:01.50]First\n[00:03.25]Next", duration: 10)
    #expect(Engine.index(of: 1, in: lines) == -1)
    #expect(Engine.index(of: 1.5, in: lines) == 0)
    #expect(Engine.index(of: 3.25, in: lines) == 1)
    #expect(lines.last?.end == 10)
}

@Test func correctDriftAfterSeek() {
    let clock = PlaybackClock(anchorPosition: 72, anchorHost: 10, rate: 1)
    #expect(clock.needsCorrection(position: 73.822, at: 12))
    #expect(clock.needsCorrection(position: 74.178, at: 12))
    #expect(!clock.needsCorrection(position: 74.020, at: 12))
}

@Test func driftSampling() {
    let clock = PlaybackClock(anchorPosition: 72, anchorHost: 10, rate: 1)
    #expect(clock.sampleInterval(at: 12) <= 0.1)
    #expect(clock.sampleInterval(at: 16) == 1)
}

@Test @MainActor func pauseAndResumeWithoutTimelyNotifications() async throws {
    actor PlayerStub: PlayerIPC {
        var status = PlayStatus.playing
        nonisolated func isRunning() -> Bool { true }
        func fetchSnapshot() -> PlayerSnapshot? {
            PlayerSnapshot(
                title: "One", artist: "Artist", album: "", duration: 240, position: 10, extraInfo: "", kindInfo: "",
                status: status)
        }
        func fetchPosition() -> TimeInterval? { 10 }
        func fetchDriftSample() -> PlayerDriftSample {
            status == .playing ? .playing(position: 10, title: "One") : .notPlaying(position: 10)
        }
        func perform(_ command: PlayerCommand) -> Bool {
            status = status == .playing ? .paused : .playing
            return true
        }
    }
    let source = ScriptPlayerSource(.music, ipc: PlayerStub())
    let hub = SourceHub([source])
    var latest = PlaybackState()
    hub.onChange = { latest = $0 }
    defer { hub.stop() }
    source.syncIfNeeded()
    for _ in 0..<50 where latest.track == nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(latest.status == .playing)
    await hub.perform(.togglePlayPause)
    for _ in 0..<50 where latest.status != .paused { try await Task.sleep(for: .milliseconds(10)) }
    #expect(latest.status == .paused)
    #expect(latest.track?.title == "One")
    #expect(latest.clock.rate == 0)
    source.triggerNotification(playerState: "Paused")
    await hub.perform(.togglePlayPause)
    for _ in 0..<50 where latest.status != .playing { try await Task.sleep(for: .milliseconds(10)) }
    #expect(latest.status == .playing)
    #expect(latest.track?.title == "One")
}

@Test @MainActor func pausedPlayerCanSeekAndStopWithoutLosingControl() async throws {
    actor Paused: PlayerIPC {
        var position = 3.0
        var stopped = false
        nonisolated func isRunning() -> Bool { true }
        func fetchSnapshot() -> PlayerSnapshot? {
            guard !stopped else { return nil }
            return PlayerSnapshot(
                title: "Paused", artist: "Artist", album: "", duration: 180, position: position,
                extraInfo: "", kindInfo: "", status: .paused)
        }
        func fetchDriftSample() -> PlayerDriftSample { .notPlaying(position: stopped ? nil : position) }
        func fetchPosition() -> TimeInterval? { position }
        func perform(_ command: PlayerCommand) -> Bool {
            guard case .seek(let next) = command else { return false }
            position = next
            return true
        }
        func finish() { stopped = true }
    }
    let ipc = Paused()
    let source = ScriptPlayerSource(.music, ipc: ipc, idleProbeInterval: 0.05)
    let hub = SourceHub([source])
    var latest = PlaybackState()
    hub.onChange = { latest = $0 }
    defer { hub.stop() }
    hub.syncIfNeeded()
    for _ in 0..<50 where latest.track == nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(latest.status == .paused)
    await hub.perform(.seek(45))
    #expect(latest.clock.position() == 45)
    #expect(latest.status == .paused)
    #expect(await hub.fetchArtwork() == nil)
    await ipc.finish()
    for _ in 0..<50 where latest.track != nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(latest.status == .stopped)
    #expect(latest.track == nil)
}
