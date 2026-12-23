import Combine
import CoreAudio
import CryptoKit
import Foundation

struct DeviceTiming {
    let key: String
    nonisolated(unsafe) var defaults: UserDefaults = .standard
    var automatic: Bool {
        get { defaults.object(forKey: key + ".automatic") as? Bool ?? defaults.bool(forKey: "compensateOutputLatency") }
        nonmutating set { defaults.set(newValue, forKey: key + ".automatic") }
    }
    var adjustment: Int {
        get { defaults.integer(forKey: key + ".adjustment") }
        nonmutating set { defaults.set(newValue, forKey: key + ".adjustment") }
    }

    func total(detected: Double) -> Double {
        (automatic ? detected : 0) + Double(adjustment) / 1000
    }
}

@MainActor
final class OutputMonitor: ObservableObject {
    @Published private(set) var name = L10n.string("audio.defaultOutput")
    private var hardwareName: String?
    private var profile: DeviceTiming?
    private var cachedHardwareLatency: Double = 0
    private nonisolated(unsafe) var listener: AudioObjectPropertyListenerBlock?
    private nonisolated(unsafe) var deviceListener: AudioObjectPropertyListenerBlock?
    private nonisolated(unsafe) var languageObserver: NSObjectProtocol?
    private nonisolated(unsafe) var observedDevice: AudioDeviceID = 0
    private nonisolated(unsafe) var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    private nonisolated(unsafe) var rateAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyNominalSampleRate,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    private nonisolated(unsafe) var bufferAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyBufferFrameSize,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    var changed: (() -> Void)?
    var available: Bool { profile != nil }
    var automatic: Bool {
        get { profile?.automatic ?? false }
        set {
            objectWillChange.send()
            profile?.automatic = newValue
            if newValue { cachedHardwareLatency = OutputLatency.current() }
            changed?()
        }
    }
    var adjustment: Int {
        get { profile?.adjustment ?? 0 }
        set {
            objectWillChange.send()
            profile?.adjustment = newValue
            changed?()
        }
    }
    var delay: Double { profile?.total(detected: automatic ? cachedHardwareLatency : 0) ?? 0 }

    init() {
        update()
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.update() }
        }
        let result = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &address, .main, block)
        if result == noErr { listener = block } else { NSLog("Lyra: 无法监听音频设备变化 (%d)", result) }
        languageObserver = NotificationCenter.default.addObserver(
            forName: .lyraLanguageDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshLocalizedName() }
        }
    }

    deinit {
        if let languageObserver { NotificationCenter.default.removeObserver(languageObserver) }
        if let listener {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        }
        if let deviceListener, observedDevice != 0 {
            AudioObjectRemovePropertyListenerBlock(observedDevice, &rateAddress, .main, deviceListener)
            AudioObjectRemovePropertyListenerBlock(observedDevice, &bufferAddress, .main, deviceListener)
        }
    }

    private func installDevicePropertyListeners(for device: AudioDeviceID) {
        guard device != observedDevice else { return }
        if let deviceListener, observedDevice != 0 {
            AudioObjectRemovePropertyListenerBlock(observedDevice, &rateAddress, .main, deviceListener)
            AudioObjectRemovePropertyListenerBlock(observedDevice, &bufferAddress, .main, deviceListener)
        }
        observedDevice = device
        guard device != 0 else {
            deviceListener = nil
            return
        }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.refreshHardwareLatency() }
        }
        _ = AudioObjectAddPropertyListenerBlock(device, &rateAddress, .main, block)
        _ = AudioObjectAddPropertyListenerBlock(device, &bufferAddress, .main, block)
        deviceListener = block
    }

    private func refreshHardwareLatency() {
        guard profile?.automatic == true else { return }
        let updated = OutputLatency.current()
        if abs(updated - cachedHardwareLatency) > 0.0005 {
            objectWillChange.send()
            cachedHardwareLatency = updated
            changed?()
        }
    }

    private func update() {
        defer { changed?() }
        guard let device = OutputLatency.defaultOutputDevice(),
            let uid = string(device, kAudioDevicePropertyDeviceUID)
        else {
            installDevicePropertyListeners(for: 0)
            profile = nil
            hardwareName = nil
            cachedHardwareLatency = 0
            refreshLocalizedName()
            return
        }
        installDevicePropertyListeners(for: device)
        let digest = SHA256.hash(data: Data(uid.utf8)).map { String(format: "%02x", $0) }.joined()
        profile = DeviceTiming(key: "audio." + digest)
        cachedHardwareLatency = profile?.automatic == true ? OutputLatency.current() : 0
        hardwareName = string(device, kAudioObjectPropertyName)
        refreshLocalizedName()
    }

    private func refreshLocalizedName() {
        if profile == nil {
            name = L10n.string("audio.noOutput")
        } else {
            name = hardwareName ?? L10n.string("audio.defaultOutput")
        }
    }

    private func string(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var property = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(device, &property, 0, nil, &size, &value) == noErr, let value else {
            return nil
        }
        return value.takeRetainedValue() as String
    }
}
