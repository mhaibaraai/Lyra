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
