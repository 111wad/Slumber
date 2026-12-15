import AudioToolbox
import CoreAudio
import Foundation
import Observation

struct AudioOutputDevice: Identifiable, Equatable, Hashable, Sendable {
    let id: AudioDeviceID
    let name: String
    let transportType: UInt32

    var systemImage: String {
        switch transportType {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return name.localizedCaseInsensitiveContains("airpods") ? "airpodspro" : "hifispeaker.fill"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort:
            return "tv.fill"
        case kAudioDeviceTransportTypeAirPlay:
            return "airplayaudio"
        case kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypePCI:
            return "headphones"
        default:
            return "speaker.wave.2.fill"
        }
    }
}

/// Lista y cambia la salida de audio predeterminada de macOS mediante CoreAudio nativo
/// (altavoces del MacBook, HDMI/TV, AirPods, barras de sonido Bluetooth, AirPlay, USB).
@MainActor
@Observable
final class AudioOutputService {
    var outputDevices: [AudioOutputDevice] = []
    var activeDeviceID: AudioDeviceID = 0
    var currentVolume: Float = 0.5
    var isMuted: Bool = false
    var canControlVolume: Bool = false
    var canControlMute: Bool = false

    var volumePercent: Int {
        Int((currentVolume * 100).rounded())
    }

    var activeDevice: AudioOutputDevice? {
        outputDevices.first(where: { $0.id == activeDeviceID }) ?? outputDevices.first
    }

    init() {
        refreshDevices()
    }

    func refreshDevices() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize
        ) == noErr, dataSize > 0 else {
            return
        }

        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = Array(repeating: AudioDeviceID(0), count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize,
            &deviceIDs
        ) == noErr else {
            return
        }

        var outputs: [AudioOutputDevice] = []
        for id in deviceIDs where Self.hasOutputChannels(deviceID: id) {
            let name = Self.deviceName(deviceID: id) ?? "Salida \(id)"
            let transport = Self.transportType(deviceID: id)
            outputs.append(AudioOutputDevice(id: id, name: name, transportType: transport))
        }

        outputDevices = outputs
        activeDeviceID = Self.currentDefaultOutputDeviceID()
        refreshVolume()
    }

    func refreshVolume() {
        let deviceID = activeDeviceID != 0 ? activeDeviceID : Self.currentDefaultOutputDeviceID()
        guard deviceID != 0 else {
            canControlVolume = false
            canControlMute = false
            isMuted = false
            return
        }

        if let (volume, settable) = Self.readVolume(deviceID: deviceID) {
            currentVolume = max(0, min(1, volume))
            canControlVolume = settable
        } else {
            canControlVolume = false
        }

        if let (muted, settable) = Self.readMute(deviceID: deviceID) {
            isMuted = muted
            canControlMute = settable
        } else {
            isMuted = false
            canControlMute = false
        }
    }

    func setVolume(_ value: Float) {
        let deviceID = activeDeviceID != 0 ? activeDeviceID : Self.currentDefaultOutputDeviceID()
        guard deviceID != 0 else { return }

        let clamped = max(0, min(1, value))
        if Self.writeVolume(clamped, deviceID: deviceID) {
            currentVolume = clamped
            if clamped > 0.001 && isMuted {
                _ = Self.writeMute(false, deviceID: deviceID)
            }
        }
        refreshVolume()
    }

    @discardableResult
    func adjustVolume(by delta: Float) -> Bool {
        refreshVolume()
        guard canControlVolume else { return false }
        setVolume(currentVolume + delta)
        return true
    }

    @discardableResult
    func toggleMute() -> Bool {
        refreshVolume()
        let deviceID = activeDeviceID != 0 ? activeDeviceID : Self.currentDefaultOutputDeviceID()
        guard deviceID != 0, canControlMute else { return false }
        let ok = Self.writeMute(!isMuted, deviceID: deviceID)
        refreshVolume()
        return ok
    }

    @discardableResult
    func selectDevice(_ device: AudioOutputDevice) -> Bool {
        var deviceID = device.id
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            UInt32(MemoryLayout<AudioDeviceID>.size),
            &deviceID
        )
        refreshDevices()
        return status == noErr
    }

    @discardableResult
    func cycleOutputDevice(forward: Bool = true) -> AudioOutputDevice? {
        refreshDevices()
        guard outputDevices.count > 1 else { return activeDevice }
        let currentIndex = outputDevices.firstIndex(where: { $0.id == activeDeviceID }) ?? 0
        let nextIndex = forward
            ? (currentIndex + 1) % outputDevices.count
            : (currentIndex - 1 + outputDevices.count) % outputDevices.count
        let target = outputDevices[nextIndex]
        if selectDevice(target) {
            return target
        }
        return activeDevice
    }

    private static func currentDefaultOutputDeviceID() -> AudioDeviceID {
        var deviceID: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return deviceID
    }

    private static func hasOutputChannels(deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr, size > 0 else {
            return false
        }
        let rawBuffer = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawBuffer.deallocate() }

        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, rawBuffer) == noErr else {
            return false
        }
        let bufferList = UnsafeMutableAudioBufferListPointer(rawBuffer.assumingMemoryBound(to: AudioBufferList.self))
        return bufferList.contains(where: { $0.mNumberChannels > 0 })
    }

    private static func deviceName(deviceID: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfName: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &cfName) == noErr,
              let resolved = cfName?.takeRetainedValue() as String? else {
            return nil
        }
        return resolved.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func transportType(deviceID: AudioDeviceID) -> UInt32 {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &transport) == noErr else {
            return 0
        }
        return transport
    }

    private static func readVolume(deviceID: AudioDeviceID) -> (Float, Bool)? {
        let candidates: [(AudioObjectPropertySelector, AudioObjectPropertyElement)] = [
            (kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyElementMain),
            (kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyElementMain),
            (kAudioDevicePropertyVolumeScalar, 1),
        ]
        for (selector, element) in candidates {
            var address = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            guard AudioObjectHasProperty(deviceID, &address) else { continue }
            var volume: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &volume) == noErr else { continue }
            var settable: DarwinBoolean = false
            _ = AudioObjectIsPropertySettable(deviceID, &address, &settable)
            return (volume, settable.boolValue)
        }
        return nil
    }

    private static func writeVolume(_ value: Float, deviceID: AudioDeviceID) -> Bool {
        var volume = Float32(value)
        let size = UInt32(MemoryLayout<Float32>.size)

        var virtualAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &virtualAddress) {
            var settable: DarwinBoolean = false
            if AudioObjectIsPropertySettable(deviceID, &virtualAddress, &settable) == noErr, settable.boolValue {
                return AudioObjectSetPropertyData(deviceID, &virtualAddress, 0, nil, size, &volume) == noErr
            }
        }

        var wroteAny = false
        for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1, 2] {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            guard AudioObjectHasProperty(deviceID, &address) else { continue }
            var settable: DarwinBoolean = false
            guard AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr, settable.boolValue else { continue }
            if AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &volume) == noErr {
                wroteAny = true
                if element == kAudioObjectPropertyElementMain { break }
            }
        }
        return wroteAny
    }

    private static func readMute(deviceID: AudioDeviceID) -> (Bool, Bool)? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted) == noErr else { return nil }
        var settable: DarwinBoolean = false
        _ = AudioObjectIsPropertySettable(deviceID, &address, &settable)
        return (muted != 0, settable.boolValue)
    }

    private static func writeMute(_ muted: Bool, deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var raw: UInt32 = muted ? 1 : 0
        return AudioObjectSetPropertyData(
            deviceID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<UInt32>.size),
            &raw
        ) == noErr
    }
}
