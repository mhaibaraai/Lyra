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
}

/// Runs AppleScript IPC off the main actor on a dedicated serial actor so player stalls
/// or Automation permission prompts never freeze UI animations or hover controls.
actor AppleScriptRunner: PlayerIPC {
    private let player: Player
    private var permissionDenied = false
    private var positionScript: NSAppleScript?
    private var driftScript: NSAppleScript?
    private var snapshotScript: NSAppleScript?

    init(player: Player) {
        self.player = player
    }

    nonisolated func isRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: player.rawValue).isEmpty
    }

    func fetchSnapshot() throws -> PlayerSnapshot? {
        guard isRunning() else { return nil }
        if snapshotScript == nil {
            snapshotScript = NSAppleScript(
                source: player.script(
                    """
                    if player state is playing then
                        set t to current track
                        set extraInfo to ""
                        try
                            set extraInfo to \(player == .music ? "lyrics" : "id") of t
                        end try
                        set kindInfo to extraInfo
                        \(player == .music ? "set kindInfo to \"\"\ntry\nset kindInfo to genre of t\nend try" : "")
                        return {name of t, artist of t, album of t, duration of t, player position, extraInfo, kindInfo}
                    end if
                    return {}
                    """))
        }
        guard let desc = execute(snapshotScript) else {
            throw permissionDenied ? PlayerReadError.permission : PlayerReadError.unavailable
        }
        if desc.numberOfItems == 0 { return nil }
        guard desc.numberOfItems == 7,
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
            kindInfo: desc.atIndex(7)?.stringValue ?? ""
        )
    }

    func fetchDriftSample() -> PlayerDriftSample {
        guard isRunning() else { return .notPlaying(position: nil) }
        if driftScript == nil {
            driftScript = NSAppleScript(
                source: player.script(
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
                    """))
        }
        guard let desc = execute(driftScript) else { return .unavailable }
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

    func fetchPosition() -> TimeInterval? {
        guard isRunning() else { return nil }
        if positionScript == nil {
            positionScript = NSAppleScript(source: player.script("get player position"))
        }
        guard let value = execute(positionScript)?.doubleValue, value.isFinite, value >= 0 else { return nil }
        return value
    }

    private func execute(_ script: NSAppleScript?) -> NSAppleEventDescriptor? {
        guard isRunning() else { return nil }
        var error: NSDictionary?
        let result = script?.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int
            permissionDenied = code == -1743
            return nil
        }
        permissionDenied = false
        return result
    }
}

@MainActor
final class ScriptPlayerSource: PlayerSource {
    var onChange: ((PlaybackState) -> Void)?
    private let player: Player
    private let ipc: PlayerIPC

    init(_ player: Player, ipc: PlayerIPC? = nil) {
        self.player = player
        self.ipc = ipc ?? AppleScriptRunner(player: player)
    }

    private var state = PlaybackState()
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

    // MARK: - 事件处理

    private func handleTermination() {
        cancelQuery()
        if state.status != .stopped || state.track != nil || state.message != nil {
            publish(.stopped, track: nil, position: 0)
        }
    }

    private func handle(playerState: String?) {
        guard let playerState else { return }
        switch playerState {
        case "Playing":
            syncFromSnapshot()
        case "Paused":
            cancelQuery()
            let token = generation
            let currentTrack = state.track
            let estimated = state.clock.position()
            publish(.paused, track: currentTrack, position: estimated)
            guard ipc.isRunning(), currentTrack != nil else { return }
            let ipc = self.ipc
            queryTask = Task { [weak self] in
                let actual = await ipc.fetchPosition()
                guard let self, !Task.isCancelled, self.generation == token, self.state.status == .paused else {
                    return
                }
                if let actual, abs(actual - estimated) > 0.05 {
                    self.publish(.paused, track: currentTrack, position: actual)
                }
            }
        default:
            cancelQuery()
            publish(.stopped, track: nil, position: 0)
        }
    }

    private func syncFromSnapshot() {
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
            guard let snapshot else {
                if self.state.status == .playing || self.state.message != nil {
                    self.publish(.stopped, track: nil, position: 0)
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
            self.publish(.playing, track: track, position: snapshot.position)
        }
    }

    private func handleReadFailure(_ error: Error) {
        let denied = error as? PlayerReadError == .permission
        let app = player == .music ? "音乐" : "Spotify"
        let message =
            denied
            ? "请在系统设置 → 隐私与安全性 → 自动化中允许 Lyra 访问\(app)"
            : "暂时无法读取\(app)，正在重试…"
        publish(.stopped, track: nil, position: 0, message: message)
        if !denied, ipc.isRunning() {
            driftTimer = scheduleTimer(after: 1) { [weak self] in self?.syncFromSnapshot() }
        }
    }

    private func publish(_ status: PlayStatus, track: TrackInfo?, position: TimeInterval, message: String? = nil) {
        state = PlaybackState(
            status: status,
            track: track,
            clock: PlaybackClock(
                anchorPosition: position,
                anchorHost: CACurrentMediaTime(),
                rate: status == .playing ? 1 : 0
            ), message: message
        )
        onChange?(state)
        updateDriftTimer()
    }

    // MARK: - 漂移校正

    private func updateDriftTimer() {
        driftTimer?.invalidate()
        driftTimer = nil
        guard state.status == .playing else { return }
        driftTimer = scheduleTimer(after: state.clock.sampleInterval()) { [weak self] in
            self?.checkDrift()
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
