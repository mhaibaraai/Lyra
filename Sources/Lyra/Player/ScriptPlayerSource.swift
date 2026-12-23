import AppKit
import QuartzCore

enum Player: String, CaseIterable, Sendable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"

    var notification: String {
        switch self {
        case .music: return "\(rawValue).playerInfo"
        case .spotify: return "\(rawValue).PlaybackStateChanged"
        }
    }

    func seconds(_ duration: Double) -> TimeInterval {
        self == .spotify ? duration / 1000 : duration
    }

    func script(_ body: String) -> String {
        """
        with timeout of 2 seconds
            if application id "\(rawValue)" is running then
                tell application id "\(rawValue)"
                    \(body)
                end tell
            end if
        end timeout
        """
    }
}

struct PlayerSnapshot: Sendable, Equatable {
    let title: String
    let artist: String
    let album: String
    let duration: Double
    let position: Double
    let extraInfo: String
    let kindInfo: String
    var status: PlayStatus = .playing
}

enum PlayerDriftSample: Sendable, Equatable {
    case playing(position: TimeInterval, title: String, artist: String? = nil, album: String? = nil, id: String? = nil)
    case notPlaying(position: TimeInterval?)
    case unavailable
}

enum PlayerReadError: Error { case permission, unavailable }

protocol PlayerIPC: Sendable {
    func isRunning() -> Bool
    func fetchSnapshot() async throws -> PlayerSnapshot?
    func fetchDriftSample() async -> PlayerDriftSample
    func fetchPosition() async -> TimeInterval?
    func fetchArtwork() async -> PlayerArtwork?
    func perform(_ command: PlayerCommand) async -> Bool
}

extension PlayerIPC {
    func fetchArtwork() async -> PlayerArtwork? { nil }
    func perform(_ command: PlayerCommand) async -> Bool { false }
}

/// Process-wide serialized executor for `NSAppleScript`.
/// OpenScripting/OSA components are not thread-safe: compiling or executing scripts for Apple Music
/// and Spotify concurrently across Swift actors corrupts script IDs (`-1751`) and causes cross-talk.
/// Using a single dedicated serial queue also keeps blocking IPC off Swift's cooperative thread pool.
final class AppleScriptExecutor: @unchecked Sendable {
    static let shared = AppleScriptExecutor()

    private let queue = DispatchQueue(label: "app.lyra.applescript", qos: .userInitiated)
    private var cache: [String: NSAppleScript] = [:]

    func run(
        cacheKey: String? = nil,
        source: String
    ) async -> (descriptor: NSAppleEventDescriptor?, errorCode: Int?) {
        await withCheckedContinuation { continuation in
            queue.async {
                let script: NSAppleScript?
                if let cacheKey {
                    if let cached = self.cache[cacheKey] {
                        script = cached
                    } else if let created = NSAppleScript(source: source) {
                        self.cache[cacheKey] = created
                        script = created
                    } else {
                        script = nil
                    }
                } else {
                    script = NSAppleScript(source: source)
                }

                guard let script else {
                    continuation.resume(returning: (nil, nil))
                    return
                }
                var error: NSDictionary?
                let result = script.executeAndReturnError(&error)
                if let error {
                    let code = error[NSAppleScript.errorNumber] as? Int
                    if let cacheKey, code != -1743 {
                        self.cache.removeValue(forKey: cacheKey)
                    }
                    continuation.resume(returning: (nil, code))
                    return
                }
                continuation.resume(returning: (result, nil))
            }
        }
    }
}

/// Runs AppleScript IPC off the main actor via the process-wide serialized `AppleScriptExecutor`
/// so player stalls never freeze UI animations and concurrent Music/Spotify queries never cross-talk.
actor AppleScriptRunner: PlayerIPC {
    private let player: Player
    private let executor: AppleScriptExecutor
    private var permissionDenied = false

    init(player: Player, executor: AppleScriptExecutor = .shared) {
        self.player = player
        self.executor = executor
    }

    nonisolated func isRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: player.rawValue).isEmpty
    }

    func fetchSnapshot() async throws -> PlayerSnapshot? {
        guard isRunning() else { return nil }
        let source = player.script(
            """
            set playbackState to player state
            if playbackState is playing or playbackState is paused then
                set t to current track
                set extraInfo to ""
                try
                    set extraInfo to \(player == .music ? "lyrics" : "id") of t
                end try
                set kindInfo to extraInfo
                \(player == .music ? "set kindInfo to \"\"\ntry\nset kindInfo to genre of t\nend try" : "")
                return {name of t, artist of t, album of t, duration of t, player position, extraInfo, kindInfo, (playbackState is playing)}
            end if
            return {}
            """)
        guard let desc = await execute(cacheKey: "\(player.rawValue).snapshot", source: source) else {
            throw permissionDenied ? PlayerReadError.permission : PlayerReadError.unavailable
        }
        if desc.numberOfItems == 0 { return nil }
        guard desc.numberOfItems == 8, let playing = desc.atIndex(8)?.booleanValue,
            let title = desc.atIndex(1)?.stringValue, !title.isEmpty,
            let duration = desc.atIndex(4)?.doubleValue, duration.isFinite,
            (0...TimedText.maxSeconds).contains(player.seconds(duration)),
            let position = desc.atIndex(5)?.doubleValue, position.isFinite, position >= 0
        else { throw PlayerReadError.unavailable }
        return PlayerSnapshot(
            title: title,
            artist: desc.atIndex(2)?.stringValue ?? "",
            album: desc.atIndex(3)?.stringValue ?? "",
            duration: player.seconds(duration),
            position: position,
            extraInfo: desc.atIndex(6)?.stringValue ?? "",
            kindInfo: desc.atIndex(7)?.stringValue ?? "",
            status: playing ? .playing : .paused
        )
    }

    func fetchDriftSample() async -> PlayerDriftSample {
        guard isRunning() else { return .notPlaying(position: nil) }
        let source = player.script(
            """
            if player state is playing then
                set t to current track
                set trackID to \(player == .spotify ? "id of t" : "\"\"")
                set trackName to name of t
                set trackArtist to artist of t
                set trackAlbum to album of t
                return {1, player position, trackName, trackArtist, trackAlbum, trackID}
            else if player state is paused then
                return {2, player position, ""}
            end if
            return {0, 0.0, ""}
            """)
        guard let desc = await execute(cacheKey: "\(player.rawValue).drift", source: source) else {
            return .unavailable
        }
        guard desc.numberOfItems >= 3, let tag = desc.atIndex(1)?.int32Value else {
            return isRunning() ? .notPlaying(position: nil) : .unavailable
        }
        let rawPos = desc.atIndex(2)?.doubleValue
        let validPos = (rawPos?.isFinite == true && (rawPos ?? -1) >= 0) ? rawPos : nil
        switch tag {
        case 1:
            guard let validPos else { return .unavailable }
            return .playing(
                position: validPos, title: desc.atIndex(3)?.stringValue ?? "",
                artist: desc.atIndex(4)?.stringValue, album: desc.atIndex(5)?.stringValue,
                id: player == .spotify ? desc.atIndex(6)?.stringValue?.components(separatedBy: ":").last : nil)
        case 2:
            return .notPlaying(position: validPos)
        default:
            return .notPlaying(position: nil)
        }
    }

    func fetchPosition() async -> TimeInterval? {
        guard isRunning() else { return nil }
        let source = player.script("get player position")
        guard let desc = await execute(cacheKey: "\(player.rawValue).position", source: source),
            desc.doubleValue.isFinite, desc.doubleValue >= 0
        else { return nil }
        return desc.doubleValue
    }

    func fetchArtwork() async -> PlayerArtwork? {
        guard isRunning() else { return nil }
        let body: String
        switch player {
        case .music:
            body = """
                if player state is not stopped then
                    set t to current track
                    if (count of artworks of t) > 0 then
                        return raw data of artwork 1 of t
                    end if
                end if
                return ""
                """
        case .spotify:
            body = """
                if player state is not stopped then
                    return artwork url of current track
                end if
                return ""
                """
        }
        guard let desc = await execute(cacheKey: "\(player.rawValue).artwork", source: player.script(body)) else {
            return nil
        }
        switch player {
        case .music:
            let data = desc.data
            guard (1...ArtworkLoader.maxLocalBytes).contains(data.count), desc.stringValue == nil else {
                return nil
            }
            return .data(data)
        case .spotify:
            guard let raw = desc.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                !raw.isEmpty,
                let url = URL(string: raw)
            else { return nil }
            return .url(url)
        }
    }

    func perform(_ command: PlayerCommand) async -> Bool {
        guard isRunning() else { return false }
        let cacheKey: String?
        let body: String
        switch command {
        case .togglePlayPause:
            cacheKey = "\(player.rawValue).playpause"
            body = "playpause"
        case .nextTrack:
            cacheKey = "\(player.rawValue).next"
            body = "next track"
        case .previousTrack:
            cacheKey = "\(player.rawValue).previous"
            body = "previous track"
        case .seek(let raw):
            guard let clamped = PlayerCommand.clampedSeek(raw) else { return false }
            cacheKey = nil
            body = "set player position to \(String(format: "%.3f", clamped))"
        }
        return await execute(cacheKey: cacheKey, source: player.script(body)) != nil
    }

    private func execute(cacheKey: String?, source: String) async -> NSAppleEventDescriptor? {
        guard isRunning() else { return nil }
        let outcome = await executor.run(cacheKey: cacheKey, source: source)
        if let code = outcome.errorCode {
            permissionDenied = code == -1743
            return nil
        }
        permissionDenied = false
        return outcome.descriptor
    }
}

@MainActor
final class ScriptPlayerSource: PlayerSource {
    var onChange: ((PlaybackState) -> Void)?
    private let player: Player
    private let ipc: PlayerIPC
    private let idleProbeInterval: TimeInterval

    init(_ player: Player, ipc: PlayerIPC? = nil, idleProbeInterval: TimeInterval = 2.0) {
        self.player = player
        self.ipc = ipc ?? AppleScriptRunner(player: player)
        self.idleProbeInterval = idleProbeInterval
    }

    private var state = PlaybackState()
    private var permissionDenied = false
    private nonisolated(unsafe) var distributedObserver: NSObjectProtocol?
    private nonisolated(unsafe) var workspaceObservers: [NSObjectProtocol] = []
    private nonisolated(unsafe) var driftTimer: Timer?
    private nonisolated(unsafe) var queryTask: Task<Void, Never>?
    private var generation = 0

    deinit {
        if let distributedObserver {
            DistributedNotificationCenter.default().removeObserver(distributedObserver)
        }
        let ws = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers { ws.removeObserver(obs) }
        driftTimer?.invalidate()
        queryTask?.cancel()
    }

    func start() {
        stop()
        let bundleID = player.rawValue
        distributedObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(player.notification),
            object: nil,
            queue: .main
        ) { [weak self] note in
            let playerState = note.userInfo?["Player State"] as? String
            MainActor.assumeIsolated { self?.handle(playerState: playerState) }
        }

        let ws = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.syncFromSnapshot() }
            }
        )
        for name in [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
        ] {
            workspaceObservers.append(
                ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    guard app?.bundleIdentifier == bundleID else { return }
                    MainActor.assumeIsolated { self?.syncIfNeeded() }
                }
            )
        }
        workspaceObservers.append(
            ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) {
                [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == bundleID else { return }
                MainActor.assumeIsolated { self?.handleTermination() }
            }
        )
        syncFromSnapshot()
    }

    func stop() {
        if let distributedObserver {
            DistributedNotificationCenter.default().removeObserver(distributedObserver)
        }
        distributedObserver = nil
        let ws = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers { ws.removeObserver(obs) }
        workspaceObservers.removeAll()
        cancelQuery()
    }

    private func cancelQuery() {
        driftTimer?.invalidate()
        driftTimer = nil
        queryTask?.cancel()
        queryTask = nil
        generation += 1
    }

    func triggerNotification(playerState: String) {
        handle(playerState: playerState)
    }

    func triggerDriftCheck() {
        checkDrift()
    }

    func syncIfNeeded() {
        guard state.status != .playing, ipc.isRunning() else { return }
        permissionDenied = false
        syncFromSnapshot()
    }

    func fetchArtwork() async -> PlayerArtwork? {
        guard ipc.isRunning() else { return nil }
        return await ipc.fetchArtwork()
    }

    func perform(_ command: PlayerCommand) async {
        guard ipc.isRunning() else { return }
        let originalTrack = state.track
        guard await ipc.perform(command) else { return }
        if case .seek(let raw) = command, let clamped = PlayerCommand.clampedSeek(raw),
            let originalTrack, originalTrack == state.track
        {
            publish(state.status, track: originalTrack, position: clamped)
        }
        // Read the actual state after the command, even when no notification was delivered.
        syncFromSnapshot()
    }

    // MARK: - 事件处理

    private func handleTermination() {
        permissionDenied = false
        cancelQuery()
        if state.status != .stopped || state.track != nil || state.message != nil {
            publish(.stopped, track: nil, position: 0)
        }
    }

    private func handle(playerState: String?) {
        let normalized = playerState?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case nil, "playing":
            permissionDenied = false
            syncFromSnapshot(emptyRetries: 2)
        case "paused":
            syncFromSnapshot()
        default:
            cancelQuery()
            publish(.stopped, track: nil, position: 0)
        }
    }

    private func syncFromSnapshot(emptyRetries: Int = 0) {
        // Must disarm driftTimer immediately so an in-flight drift fire cannot cancel this snapshot fetch.
        cancelQuery()
        let token = generation
        guard ipc.isRunning() else {
            if state.status != .stopped || state.track != nil || state.message != nil {
                publish(.stopped, track: nil, position: 0)
            }
            return
        }
        let ipc = self.ipc
        let player = self.player
        queryTask = Task { [weak self] in
            let snapshot: PlayerSnapshot?
            do {
                snapshot = try await ipc.fetchSnapshot()
            } catch {
                guard let self, !Task.isCancelled, self.generation == token else { return }
                self.handleReadFailure(error)
                return
            }
            guard let self, !Task.isCancelled, self.generation == token else { return }
            self.permissionDenied = false
            guard let snapshot else {
                if self.state.track != nil || self.state.message != nil {
                    self.publish(.stopped, track: nil, position: 0)
                }
                if emptyRetries > 0, ipc.isRunning() {
                    self.driftTimer = scheduleTimer(after: 0.35) { [weak self] in
                        self?.syncFromSnapshot(emptyRetries: emptyRetries - 1)
                    }
                } else {
                    self.updateDriftTimer()
                }
                return
            }
            if MediaFilter.skip(title: snapshot.title, artist: snapshot.artist, info: snapshot.kindInfo) {
                self.publish(.stopped, track: nil, position: 0)
                return
            }
            let track = TrackInfo(
                title: snapshot.title,
                artist: snapshot.artist,
                album: snapshot.album,
                duration: snapshot.duration,
                embedded: player == .music ? (snapshot.extraInfo.isEmpty ? nil : snapshot.extraInfo) : nil,
                spotifyID: player == .spotify ? snapshot.extraInfo.components(separatedBy: ":").last : nil
            )
            self.publish(snapshot.status, track: track, position: snapshot.position)
        }
    }

    private func handleReadFailure(_ error: Error) {
        let denied = error as? PlayerReadError == .permission
        permissionDenied = denied
        let notice: PlaybackNotice = denied ? .permissionDenied(player) : .retrying(player)
        publish(.stopped, track: nil, position: 0, message: notice.localizedMessage, notice: notice)
        if !denied, ipc.isRunning() {
            driftTimer = scheduleTimer(after: 1) { [weak self] in self?.syncFromSnapshot() }
        }
    }

    private func publish(
        _ status: PlayStatus,
        track: TrackInfo?,
        position: TimeInterval,
        message: String? = nil,
        notice: PlaybackNotice? = nil
    ) {
        state = PlaybackState(
            status: status,
            track: track,
            clock: PlaybackClock(
                anchorPosition: position,
                anchorHost: CACurrentMediaTime(),
                rate: status == .playing ? 1 : 0
            ),
            message: message,
            notice: notice,
            player: track != nil ? player : nil
        )
        onChange?(state)
        updateDriftTimer()
    }

    // MARK: - 漂移校正与空闲兜底

    private func updateDriftTimer() {
        driftTimer?.invalidate()
        driftTimer = nil
        if state.status == .playing {
            driftTimer = scheduleTimer(after: state.clock.sampleInterval()) { [weak self] in
                self?.checkDrift()
            }
        } else if !permissionDenied, ipc.isRunning() {
            driftTimer = scheduleTimer(after: idleProbeInterval) { [weak self] in
                self?.probeIdlePlayback()
            }
        }
    }

    private func probeIdlePlayback() {
        driftTimer?.invalidate()
        driftTimer = nil
        guard state.status != .playing, !permissionDenied else { return }
        guard ipc.isRunning() else {
            if state.track != nil || state.message != nil {
                publish(.stopped, track: nil, position: 0)
            }
            return
        }
        queryTask?.cancel()
        generation += 1
        let token = generation
        let ipc = self.ipc
        queryTask = Task { [weak self] in
            let sample = await ipc.fetchDriftSample()
            guard let self, !Task.isCancelled, self.generation == token, self.state.status != .playing else { return }
            switch sample {
            case .playing:
                self.syncFromSnapshot()
            case .notPlaying(let position):
                if position == nil, self.state.track != nil {
                    self.publish(.stopped, track: nil, position: 0)
                } else {
                    self.updateDriftTimer()
                }
            case .unavailable:
                if ipc.isRunning() {
                    self.syncFromSnapshot()
                }
            }
        }
    }

    private func checkDrift() {
        driftTimer?.invalidate()
        driftTimer = nil
        guard state.status == .playing else { return }
        guard ipc.isRunning() else {
            publish(.stopped, track: nil, position: 0)
            return
        }
        queryTask?.cancel()
        generation += 1
        let token = generation
        let ipc = self.ipc
        queryTask = Task { [weak self] in
            let sample = await ipc.fetchDriftSample()
            guard let self, !Task.isCancelled, self.generation == token, self.state.status == .playing else { return }
            switch sample {
            case .playing(let actual, let title, let artist, let album, let id):
                let current = self.state.track
                if (!title.isEmpty && title != current?.title)
                    || (artist != nil && artist != current?.artist)
                    || (album != nil && album != current?.album)
                    || (id != nil && id != current?.spotifyID)
                {
                    self.syncFromSnapshot()
                } else if self.state.clock.needsCorrection(position: actual) {
                    self.publish(.playing, track: self.state.track, position: actual)
                } else {
                    self.updateDriftTimer()
                }
            case .notPlaying(let position):
                if let position, let currentTrack = self.state.track, ipc.isRunning() {
                    self.publish(.paused, track: currentTrack, position: position)
                } else {
                    self.publish(.stopped, track: nil, position: 0)
                }
            case .unavailable:
                if !ipc.isRunning() {
                    self.publish(.stopped, track: nil, position: 0)
                } else {
                    self.syncFromSnapshot()
                }
            }
        }
    }
}
