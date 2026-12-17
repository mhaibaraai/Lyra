import CoreAudio
import Foundation

/// 默认输出设备的延迟（秒）：设备延迟 + 安全偏移 + 缓冲区 + 流延迟。
/// 蓝牙设备上报的数值不一定可靠，所以补偿开关默认关闭。
enum OutputLatency {
    static let maxReasonableLatency: TimeInterval = 2.0

    static func current() -> TimeInterval {
        guard let device = defaultOutputDevice() else { return 0 }
        let rate = nominalSampleRate(device)
        guard rate.isFinite, rate > 0 else { return 0 }
        let frames =
            UInt64(uint32(device, kAudioDevicePropertyLatency))
            + UInt64(uint32(device, kAudioDevicePropertySafetyOffset))
            + UInt64(uint32(device, kAudioDevicePropertyBufferFrameSize))
            + UInt64(streamLatency(device))
        let seconds = Double(frames) / rate
        guard seconds.isFinite, seconds >= 0 else { return 0 }
        return min(seconds, maxReasonableLatency)
    }

    static func defaultOutputDevice() -> AudioDeviceID? {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device
        )
        return status == noErr && device != 0 ? device : nil
    }

    private static func nominalSampleRate(_ device: AudioDeviceID) -> Double {
        var rate = Float64(0)
        var size = UInt32(MemoryLayout<Float64>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate) == noErr ? rate : 0
    }

    private static func uint32(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> UInt32 {
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : 0
    }

    private static func streamLatency(_ device: AudioDeviceID) -> UInt32 {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        var streams = [AudioStreamID](repeating: 0, count: Int(size) / MemoryLayout<AudioStreamID>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &streams) == noErr,
            let first = streams.first
        else { return 0 }

        var latency = UInt32(0)
        var latencySize = UInt32(MemoryLayout<UInt32>.size)
        var latencyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioStreamPropertyLatency,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return AudioObjectGetPropertyData(first, &latencyAddress, 0, nil, &latencySize, &latency) == noErr ? latency : 0
    }
}
