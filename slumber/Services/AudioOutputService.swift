import AudioToolbox
import CoreAudio
import Foundation
import IOKit
import IOKit.ps
import Observation

nonisolated struct BluetoothAudioBattery: Equatable, Hashable, Sendable {
    let single: Int?
    let left: Int?
    let right: Int?
    let casePercent: Int?

    var summaryPercent: Int? {
        if let left, let right { return min(left, right) }
        return single ?? left ?? right
    }

    var isLow: Bool {
        (summaryPercent ?? 100) <= 20
    }

    var pillLabel: String {
        summaryPercent.map { "\($0)%" } ?? ""
    }

    var detailLabel: String {
        var parts: [String] = []
        if let left, let right {
            parts.append(tr("L \(left)% · R \(right)%", "I \(left)% · D \(right)%"))
        } else if let s = single ?? left ?? right {
            parts.append("\(s)%")
        }
        if let casePercent, casePercent > 0 {
            parts.append(tr("Case \(casePercent)%", "Caja \(casePercent)%"))
        }
        return parts.joined(separator: " · ")
    }

    var symbolName: String {
        switch summaryPercent ?? 0 {
        case 0...12: "battery.0percent"
        case 13...37: "battery.25percent"
        case 38...62: "battery.50percent"
        case 63...87: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

struct AudioOutputDevice: Identifiable, Equatable, Hashable, Sendable {
    let id: AudioDeviceID
    let name: String
    let transportType: UInt32
    var battery: BluetoothAudioBattery? = nil
    var isJackConnected: Bool = true

    var isBluetooth: Bool {
        transportType == kAudioDeviceTransportTypeBluetooth
            || transportType == kAudioDeviceTransportTypeBluetoothLE
            || name.localizedCaseInsensitiveContains("airpods")
    }

    var isWired: Bool {
        !isBluetooth && (
            transportType == kAudioDeviceTransportTypeUSB
                || transportType == kAudioDeviceTransportTypePCI
                || transportType == kAudioDeviceTransportTypeBuiltIn
        )
    }

    var isPersonalAudio: Bool {
        if isBluetooth { return true }
        let lower = name.lowercased()
        if lower.contains("headphone") || lower.contains("headset") || lower.contains("auricular")
            || lower.contains("earbud") || lower.contains("buds") || lower.contains("earpod") {
            return transportType == kAudioDeviceTransportTypeBuiltIn ? isJackConnected : isWired
        }
        return false
    }

    var shortLabel: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 16 { return trimmed }
        if trimmed.localizedCaseInsensitiveContains("airpods") { return "AirPods" }
        if trimmed.localizedCaseInsensitiveContains("external headphones") { return tr("Headphones", "Auriculares") }
        return "\(trimmed.prefix(14))…"
    }

    var systemImage: String {
        let lower = name.lowercased()
        if lower.contains("airpods") { return "airpodspro" }
        if lower.contains("buds") || lower.contains("headphone") || lower.contains("headset")
            || lower.contains("auricular") || lower.contains("beats") || lower.contains("sony")
            || lower.contains("bose") || lower.contains("pod") || lower.contains("wh-")
            || lower.contains("wf-") || lower.contains("ear") {
            return "headphones"
        }
        switch transportType {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return "hifispeaker.fill"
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

    @ObservationIgnored private var cachedProfilerBatteries: [BluetoothBatteryEntry] = []
    @ObservationIgnored private var lastProfilerFetch: Date = .distantPast
    @ObservationIgnored private var profilerTask: Task<Void, Never>?
    @ObservationIgnored private var periodicRefreshTask: Task<Void, Never>?
    @ObservationIgnored nonisolated(unsafe) private var defaultOutputListener: AudioObjectPropertyListenerBlock?
    @ObservationIgnored nonisolated(unsafe) private var devicesListener: AudioObjectPropertyListenerBlock?

    var volumePercent: Int {
        Int((currentVolume * 100).rounded())
    }

    var activeDevice: AudioOutputDevice? {
        outputDevices.first(where: { $0.id == activeDeviceID }) ?? outputDevices.first
    }

    /// Solo la salida de audio activa si es audio personal (AirPods, Bluetooth o auriculares con cable).
    var activePersonalAudioDevice: AudioOutputDevice? {
        guard let active = activeDevice, active.isPersonalAudio else { return nil }
        return active
    }

    /// Todos los auriculares/AirPods/audio Bluetooth conectados (priorizando la salida activa; excluye altavoces internos y dispositivos virtuales).
    var connectedPersonalAudioDevices: [AudioOutputDevice] {
        let filtered = outputDevices.filter(\.isPersonalAudio)
        return filtered.sorted { lhs, rhs in
            let lActive = lhs.id == activeDeviceID
            let rActive = rhs.id == activeDeviceID
            if lActive != rActive { return lActive }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    /// Primeros auriculares Bluetooth/AirPods conectados con lectura de batería disponible (prioriza la salida activa).
    var primaryWirelessAudioBattery: (name: String, systemImage: String, battery: BluetoothAudioBattery)? {
        if let active = activeDevice, let battery = active.battery {
            return (active.name, active.systemImage, battery)
        }
        if let airpods = outputDevices.first(where: { $0.name.localizedCaseInsensitiveContains("airpods") && $0.battery != nil }),
           let battery = airpods.battery {
            return (airpods.name, airpods.systemImage, battery)
        }
        if let any = outputDevices.first(where: { $0.battery != nil }),
           let battery = any.battery {
            return (any.name, any.systemImage, battery)
        }
        return nil
    }

    init() {
        refreshDevices(forceBatteryRefresh: true)
        installCoreAudioListeners()
    }

    deinit {
        let systemObject = AudioObjectID(kAudioObjectSystemObject)
        if let block = defaultOutputListener {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(systemObject, &address, DispatchQueue.main, block)
        }
        if let block = devicesListener {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDevices,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(systemObject, &address, DispatchQueue.main, block)
        }
    }

    private func installCoreAudioListeners() {
        let systemObject = AudioObjectID(kAudioObjectSystemObject)
        let onDefaultChanged: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.refreshDevices(forceBatteryRefresh: false)
            }
        }
        var defaultAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectAddPropertyListenerBlock(systemObject, &defaultAddress, DispatchQueue.main, onDefaultChanged) == noErr {
            defaultOutputListener = onDefaultChanged
        }

        let onDevicesChanged: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.refreshDevices(forceBatteryRefresh: false)
            }
        }
        var devicesAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectAddPropertyListenerBlock(systemObject, &devicesAddress, DispatchQueue.main, onDevicesChanged) == noErr {
            devicesListener = onDevicesChanged
        }
    }

    func startPeriodicRefresh() {
        guard periodicRefreshTask == nil else { return }
        periodicRefreshTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(90))
                guard !Task.isCancelled, let self else { break }
                self.refreshDevices(forceBatteryRefresh: true)
            }
        }
    }

    func stopPeriodicRefresh() {
        periodicRefreshTask?.cancel()
        periodicRefreshTask = nil
    }

    func refreshDevices(forceBatteryRefresh: Bool = false) {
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

        let combinedBatteries = Self.readBluetoothBatteries() + cachedProfilerBatteries
        var outputs: [AudioOutputDevice] = []
        var hasBluetoothOutput = false
        for id in deviceIDs where Self.hasOutputChannels(deviceID: id) {
            let name = Self.deviceName(deviceID: id) ?? "Salida \(id)"
            let transport = Self.transportType(deviceID: id)
            let isBT = transport == kAudioDeviceTransportTypeBluetooth
                || transport == kAudioDeviceTransportTypeBluetoothLE
                || name.localizedCaseInsensitiveContains("airpods")
            if isBT { hasBluetoothOutput = true }
            let uid = isBT ? Self.deviceUID(deviceID: id) : nil
            let battery = isBT ? Self.matchBattery(forDeviceName: name, deviceUID: uid, in: combinedBatteries) : nil
            let jackConnected = transport == kAudioDeviceTransportTypeBuiltIn ? Self.isJackConnected(deviceID: id) : true
            outputs.append(AudioOutputDevice(id: id, name: name, transportType: transport, battery: battery, isJackConnected: jackConnected))
        }

        if outputDevices != outputs {
            outputDevices = outputs
        }
        let defaultID = Self.currentDefaultOutputDeviceID()
        if activeDeviceID != defaultID {
            activeDeviceID = defaultID
        }
        refreshVolume()

        if hasBluetoothOutput {
            let needsFetch = forceBatteryRefresh
                || cachedProfilerBatteries.isEmpty
                || Date().timeIntervalSince(lastProfilerFetch) >= 15
            if needsFetch {
                scheduleProfilerBatteryRefresh()
            }
        } else {
            cachedProfilerBatteries = []
            profilerTask?.cancel()
            profilerTask = nil
        }
    }

    private func scheduleProfilerBatteryRefresh() {
        guard profilerTask == nil else { return }
        lastProfilerFetch = Date()
        profilerTask = Task { @MainActor [weak self] in
            let fetched = await Task.detached(priority: .utility) {
                Self.readSystemProfilerBluetoothBatteries()
            }.value
            guard let self else { return }
            self.profilerTask = nil
            guard !Task.isCancelled else { return }
            self.lastProfilerFetch = Date()
            if self.cachedProfilerBatteries != fetched {
                self.cachedProfilerBatteries = fetched
                self.applyCachedBatteries()
            }
        }
    }

    private func applyCachedBatteries() {
        let combined = Self.readBluetoothBatteries() + cachedProfilerBatteries
        var updated = outputDevices
        var changed = false
        for idx in updated.indices {
            let device = updated[idx]
            let isBT = device.transportType == kAudioDeviceTransportTypeBluetooth
                || device.transportType == kAudioDeviceTransportTypeBluetoothLE
                || device.name.localizedCaseInsensitiveContains("airpods")
            let uid = isBT ? Self.deviceUID(deviceID: device.id) : nil
            let newBattery = isBT ? Self.matchBattery(forDeviceName: device.name, deviceUID: uid, in: combined) : nil
            if updated[idx].battery != newBattery {
                updated[idx].battery = newBattery
                changed = true
            }
        }
        if changed {
            outputDevices = updated
        }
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

    private static func isJackConnected(deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyJackIsConnected,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return true }
        var connected: UInt32 = 1
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &connected) == noErr else {
            return true
        }
        return connected != 0
    }

    private static func deviceUID(deviceID: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfUID: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &cfUID) == noErr,
              let resolved = cfUID?.takeRetainedValue() as String? else {
            return nil
        }
        return resolved.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Batería Bluetooth / AirPods (IOKit + system_profiler SPBluetoothDataType asíncrono)

    private nonisolated struct BluetoothBatteryEntry: Equatable, Sendable {
        let normalizedName: String
        let normalizedAddress: String
        let battery: BluetoothAudioBattery
    }

    private nonisolated static func normalizeDeviceName(_ raw: String) -> String {
        raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
            .map(String.init)
            .joined()
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func normalizeHexAddress(_ raw: String?) -> String {
        guard let raw else { return "" }
        return String(raw.lowercased().unicodeScalars.filter {
            ("0"..."9").contains($0) || ("a"..."f").contains($0)
        }.map(Character.init))
    }

    private nonisolated static func validPercent(_ value: Any?) -> Int? {
        if let num = value as? NSNumber {
            let pct = num.intValue
            return (0...100).contains(pct) ? pct : nil
        }
        if let str = value as? String {
            let digits = str.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "%", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let pct = Int(digits), (0...100).contains(pct) {
                return pct
            }
        }
        return nil
    }

    /// Lee la batería de dispositivos Bluetooth **conectados** desde `system_profiler SPBluetoothDataType -json`
    /// (en macOS recientes `bluetoothd` expone ahí AirPods/Beats/auriculares BT con I/D/Caja y sin diálogo TCC).
    private nonisolated static func readSystemProfilerBluetoothBatteries() -> [BluetoothBatteryEntry] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return []
        }

        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              !data.isEmpty,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else {
            return []
        }

        let ignoredMinorTypes: Set<String> = ["gamepad", "joystick", "keyboard", "mouse", "trackpad"]
        var entries: [BluetoothBatteryEntry] = []

        for section in sections {
            guard let connected = section["device_connected"] as? [[String: Any]] else { continue }
            for wrapper in connected {
                for (rawName, rawInfo) in wrapper {
                    guard let info = rawInfo as? [String: Any] else { continue }
                    let minor = (info["device_minorType"] as? String)?.lowercased() ?? ""
                    if ignoredMinorTypes.contains(minor) { continue }

                    let single = validPercent(info["device_batteryLevelMain"])
                        ?? validPercent(info["device_batteryLevelSingle"])
                        ?? validPercent(info["device_batteryLevelCombined"])
                        ?? validPercent(info["device_batteryLevel"])
                    let left = validPercent(info["device_batteryLevelLeft"])
                    let right = validPercent(info["device_batteryLevelRight"])
                    let casePct = validPercent(info["device_batteryLevelCase"])

                    let battery = BluetoothAudioBattery(single: single, left: left, right: right, casePercent: casePct)
                    guard battery.summaryPercent != nil || (casePct ?? 0) > 0 else { continue }

                    let normalizedName = normalizeDeviceName(rawName)
                    let normalizedAddress = normalizeHexAddress(info["device_address"] as? String)
                    guard !normalizedName.isEmpty || normalizedAddress.count == 12 else { continue }
                    entries.append(
                        BluetoothBatteryEntry(
                            normalizedName: normalizedName,
                            normalizedAddress: normalizedAddress,
                            battery: battery
                        )
                    )
                }
            }
        }
        return entries
    }

    private nonisolated static func readBluetoothBatteries() -> [BluetoothBatteryEntry] {
        var entries: [BluetoothBatteryEntry] = []

        // 1. IORegistry: AppleDeviceManagementHIDEventService e IOBluetoothDevice (AirPods / Beats / BT)
        for serviceName in ["AppleDeviceManagementHIDEventService", "IOBluetoothDevice"] {
            guard let matching = IOServiceMatching(serviceName) else { continue }
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
                continue
            }
            defer { IOObjectRelease(iterator) }

            var service = IOIteratorNext(iterator)
            while service != 0 {
                defer {
                    IOObjectRelease(service)
                    service = IOIteratorNext(iterator)
                }
                var unmanagedProps: Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(service, &unmanagedProps, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                      let dict = unmanagedProps?.takeRetainedValue() as? [String: Any] else {
                    continue
                }
                let rawName = (dict["Product"] as? String) ?? (dict["Name"] as? String) ?? ""
                let normalized = normalizeDeviceName(rawName)
                guard !normalized.isEmpty else { continue }

                let single = validPercent(dict["BatteryPercentSingle"])
                    ?? validPercent(dict["BatteryPercentCombined"])
                    ?? validPercent(dict["BatteryPercent"])
                let left = validPercent(dict["BatteryPercentLeft"])
                let right = validPercent(dict["BatteryPercentRight"])
                let casePct = validPercent(dict["BatteryPercentCase"])
                let battery = BluetoothAudioBattery(single: single, left: left, right: right, casePercent: casePct)
                let addressHex = normalizeHexAddress(dict["DeviceAddress"] as? String)
                if battery.summaryPercent != nil || (casePct ?? 0) > 0 {
                    entries.append(BluetoothBatteryEntry(normalizedName: normalized, normalizedAddress: addressHex, battery: battery))
                }
            }
        }

        // 2. Respaldo IOKit Power Sources (excluyendo la batería interna del Mac y SAI/UPS)
        if let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] {
            for source in list {
                guard let desc = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any] else {
                    continue
                }
                let transport = (desc[kIOPSTransportTypeKey as String] as? String) ?? ""
                if transport == (kIOPSInternalType as String) { continue }
                let rawName = (desc[kIOPSNameKey as String] as? String) ?? ""
                let normalized = normalizeDeviceName(rawName)
                guard !normalized.isEmpty else { continue }

                let current = (desc[kIOPSCurrentCapacityKey as String] as? NSNumber)?.intValue
                let maxCap = (desc[kIOPSMaxCapacityKey as String] as? NSNumber)?.intValue ?? 100
                guard let current, maxCap > 0 else { continue }
                let pct = max(0, min(100, Int((Double(current) / Double(maxCap) * 100.0).rounded())))

                let left = normalized.contains("left") || normalized.contains("izquierdo") ? pct : nil
                let right = normalized.contains("right") || normalized.contains("derecho") ? pct : nil
                let casePct = normalized.contains("case") || normalized.contains("estuche") || normalized.contains("caja") ? pct : nil
                let single = (left == nil && right == nil && casePct == nil) ? pct : nil
                entries.append(
                    BluetoothBatteryEntry(
                        normalizedName: normalized,
                        normalizedAddress: "",
                        battery: BluetoothAudioBattery(single: single, left: left, right: right, casePercent: casePct)
                    )
                )
            }
        }

        return entries
    }

    private nonisolated static func matchBattery(
        forDeviceName name: String,
        deviceUID: String?,
        in entries: [BluetoothBatteryEntry]
    ) -> BluetoothAudioBattery? {
        guard !entries.isEmpty else { return nil }
        let target = normalizeDeviceName(name)
        let uidHex = normalizeHexAddress(deviceUID)
        guard !target.isEmpty || !uidHex.isEmpty else { return nil }

        let matching = entries.filter { entry in
            if !entry.normalizedAddress.isEmpty && entry.normalizedAddress.count == 12 && uidHex.contains(entry.normalizedAddress) {
                return true
            }
            guard !target.isEmpty && entry.normalizedName.count >= 3 else { return false }
            return entry.normalizedName == target
                || entry.normalizedName.contains(target)
                || target.contains(entry.normalizedName)
        }
        guard !matching.isEmpty else { return nil }

        var single: Int?
        var left: Int?
        var right: Int?
        var casePct: Int?
        for item in matching {
            if single == nil { single = item.battery.single }
            if left == nil { left = item.battery.left }
            if right == nil { right = item.battery.right }
            if casePct == nil { casePct = item.battery.casePercent }
        }
        let merged = BluetoothAudioBattery(single: single, left: left, right: right, casePercent: casePct)
        return merged.summaryPercent != nil ? merged : nil
    }
}
