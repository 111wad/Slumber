import Foundation
import IOKit
import IOKit.hid

nonisolated struct HIDExtraButtonsState: Equatable, Sendable {
    var l4 = false
    var r4 = false
    var pl = false
    var pr = false
    var share = false
    var home = false
}

nonisolated struct HIDGyroMotionSample: Equatable, Sendable {
    let gyroXDegreesPerSecond: Double
    let gyroYDegreesPerSecond: Double
    let gyroZDegreesPerSecond: Double
}

/// Passive, read-only (`kIOHIDOptionsTypeNone`) reader for controller battery, extra buttons, and gyro data
/// that macOS does not fully expose through `GCController`, such as the 8BitDo Ultimate 2 Wireless (`VID 0x2DC8`,
/// `PID 0x6012`), following the HID format documented by SDL3 (`SDL_hidapi_8bitdo.c`).
///
/// Runs on its own low-priority thread with a `CFRunLoop` so reports do not wake the main thread:
/// gyro data is delivered at up to 60 Hz, while battery/buttons are delivered on change.
///
/// Every callback says which device it is about with its `ControllerHardware.registryID`.
nonisolated final class HIDBatteryMonitor: @unchecked Sendable {
    private static let reportBufferSize = 64

    private let onBatteryUpdate: @Sendable (UInt64, ControllerBatteryStatus?) -> Void
    private let onExtraButtonsUpdate: @Sendable (UInt64, HIDExtraButtonsState) -> Void
    private let onGyroUpdate: @Sendable (UInt64, HIDGyroMotionSample?) -> Void
    private let onAddressRead: (@Sendable (UInt64, String?) -> Void)?
    private let onDevicesChanged: @Sendable () -> Void
    private let stateLock = NSLock()

    private var workerThread: Thread?
    private var workerRunLoop: CFRunLoop?
    private var manager: IOHIDManager?
    private var trackedDevices: [UnsafeMutableRawPointer: TrackedDevice] = [:]
    private var gyroReportingEnabled = false
    private var isRunningRequested = false

    func setGyroReportingEnabled(_ enabled: Bool) {
        stateLock.lock()
        gyroReportingEnabled = enabled
        stateLock.unlock()
    }

    private var isGyroReportingEnabled: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return gyroReportingEnabled
    }

    private final class TrackedDevice {
        let registryID: UInt64
        let productID: Int
        let buffer: UnsafeMutablePointer<UInt8>
        var lastRawBattery: UInt8?
        var lastStatus: ControllerBatteryStatus?
        var lastExtras = HIDExtraButtonsState()
        var lastGyroUpdateUptime: TimeInterval = 0

        init(registryID: UInt64, productID: Int) {
            self.registryID = registryID
            self.productID = productID
            self.buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: HIDBatteryMonitor.reportBufferSize)
            self.buffer.initialize(repeating: 0, count: HIDBatteryMonitor.reportBufferSize)
        }

        deinit {
            buffer.deallocate()
        }
    }

    /// `onAddressRead`: the answer to `ControllerHardware.addressReportID`. Without it nothing is asked, so the reader stays passive.
    init(
        onBatteryUpdate: @escaping @Sendable (UInt64, ControllerBatteryStatus?) -> Void = { _, _ in },
        onExtraButtonsUpdate: @escaping @Sendable (UInt64, HIDExtraButtonsState) -> Void = { _, _ in },
        onGyroUpdate: @escaping @Sendable (UInt64, HIDGyroMotionSample?) -> Void = { _, _ in },
        onAddressRead: (@Sendable (UInt64, String?) -> Void)? = nil,
        onDevicesChanged: @escaping @Sendable () -> Void = {}
    ) {
        self.onBatteryUpdate = onBatteryUpdate
        self.onExtraButtonsUpdate = onExtraButtonsUpdate
        self.onGyroUpdate = onGyroUpdate
        self.onAddressRead = onAddressRead
        self.onDevicesChanged = onDevicesChanged
    }

    func start() {
        stateLock.lock()
        guard workerThread == nil else {
            isRunningRequested = true
            stateLock.unlock()
            return
        }
        isRunningRequested = true
        let thread = makeWorkerThread()
        workerThread = thread
        stateLock.unlock()
        thread.start()
    }

    func stop() {
        stateLock.lock()
        isRunningRequested = false
        let runLoop = workerRunLoop
        stateLock.unlock()

        if let runLoop {
            // Stop on the HID thread itself. Scheduling a block also handles the race where
            // stop() arrives after the run loop is published but just before CFRunLoopRun().
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue) {
                CFRunLoopStop(runLoop)
            }
            CFRunLoopWakeUp(runLoop)
        }
    }

    deinit {
        stop()
    }

    private func makeWorkerThread() -> Thread {
        let thread = Thread { [weak self] in
            self?.runLoopEntry()
        }
        thread.name = "com.alvarowadpersonalteam.slumber.hid-battery"
        thread.qualityOfService = .utility
        return thread
    }

    private func runLoopEntry() {
        autoreleasepool {
            guard let runLoop = CFRunLoopGetCurrent() else { return }
            let hidManager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

            // Only gamepads/joysticks (Page 0x01, Usage 0x05 / 0x04), leaving keyboards and mice untouched
            let matching: [[String: Any]] = [
                [
                    kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
                    kIOHIDDeviceUsageKey as String: kHIDUsage_GD_GamePad,
                ],
                [
                    kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
                    kIOHIDDeviceUsageKey as String: kHIDUsage_GD_Joystick,
                ],
            ]
            IOHIDManagerSetDeviceMatchingMultiple(hidManager, matching as CFArray)

            let context = Unmanaged.passUnretained(self).toOpaque()

            IOHIDManagerRegisterDeviceMatchingCallback(hidManager, { context, _, _, device in
                guard let context else { return }
                let monitor = Unmanaged<HIDBatteryMonitor>.fromOpaque(context).takeUnretainedValue()
                monitor.handleDeviceMatched(device)
            }, context)

            IOHIDManagerRegisterDeviceRemovalCallback(hidManager, { context, _, _, device in
                guard let context else { return }
                let monitor = Unmanaged<HIDBatteryMonitor>.fromOpaque(context).takeUnretainedValue()
                monitor.handleDeviceRemoved(device)
            }, context)

            let openResult = IOHIDManagerOpen(hidManager, IOOptionBits(kIOHIDOptionsTypeNone))
            guard openResult == kIOReturnSuccess else {
                finishWorker(restartIfRequested: false)
                return
            }

            IOHIDManagerScheduleWithRunLoop(hidManager, runLoop, CFRunLoopMode.defaultMode.rawValue)

            stateLock.lock()
            let shouldRun = isRunningRequested && workerThread != nil
            if shouldRun {
                self.manager = hidManager
                self.workerRunLoop = runLoop
            }
            stateLock.unlock()

            guard shouldRun else {
                IOHIDManagerUnscheduleFromRunLoop(hidManager, runLoop, CFRunLoopMode.defaultMode.rawValue)
                IOHIDManagerClose(hidManager, IOOptionBits(kIOHIDOptionsTypeNone))
                trackedDevices.removeAll()
                finishWorker()
                return
            }

            CFRunLoopRun()

        // Clean up in order when stopping the monitor
            IOHIDManagerUnscheduleFromRunLoop(hidManager, runLoop, CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(hidManager, IOOptionBits(kIOHIDOptionsTypeNone))
            trackedDevices.removeAll()
            finishWorker()
        }
    }

    private func finishWorker(restartIfRequested: Bool = true) {
        stateLock.lock()
        manager = nil
        workerRunLoop = nil
        workerThread = nil
        let restart = restartIfRequested && isRunningRequested
        let thread = restart ? makeWorkerThread() : nil
        workerThread = thread
        stateLock.unlock()

        thread?.start()
    }

    private func handleDeviceMatched(_ device: IOHIDDevice) {
        guard let hardware = ControllerHardware(service: IOHIDDeviceGetService(device)) else { return }
        onDevicesChanged()
        if let onAddressRead, let reportID = hardware.addressReportID {
            onAddressRead(hardware.registryID, readAddress(from: device, reportID: reportID))
        }

        // 1. Standard BatteryPercent property in IORegistry (e.g. generic BLE/GameSir controllers)
        if let percent = readIORegistryBatteryPercent(for: device) {
            let status = ControllerBatteryStatus(
                level: Float(percent) / 100.0,
                isCharging: false,
                isFull: percent >= 100
            )
            onBatteryUpdate(hardware.registryID, status)
        }

        // 2. 8BitDo controllers (VID 0x2DC8): passive subscription to the extended report (>= 34 bytes)
        guard !hardware.rawReportButtons.isEmpty else { return }

        let key = Unmanaged.passUnretained(device).toOpaque()
        guard trackedDevices[key] == nil else { return }

        let tracked = TrackedDevice(registryID: hardware.registryID, productID: hardware.productID)
        trackedDevices[key] = tracked

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(
            device,
            tracked.buffer,
            Self.reportBufferSize,
            { context, _, sender, _, _, report, reportLength in
                guard let context, let sender else { return }
                let monitor = Unmanaged<HIDBatteryMonitor>.fromOpaque(context).takeUnretainedValue()
                monitor.handle8BitDoReport(deviceKey: sender, report: report, length: reportLength)
            },
            context
        )
    }

    private func handleDeviceRemoved(_ device: IOHIDDevice) {
        let tracked = trackedDevices.removeValue(forKey: Unmanaged.passUnretained(device).toOpaque())
        if let registryID = tracked?.registryID ?? ControllerHardware.registryID(of: IOHIDDeviceGetService(device)) {
            onBatteryUpdate(registryID, nil)
            onExtraButtonsUpdate(registryID, HIDExtraButtonsState())
            if tracked?.productID == 0x6012, isGyroReportingEnabled {
                onGyroUpdate(registryID, nil)
            }
        }
        onDevicesChanged()
    }

    /// Bytes 1–6 of the answer are the address, last byte first.
    private func readAddress(from device: IOHIDDevice, reportID: Int) -> String? {
        var report = [UInt8](repeating: 0, count: Self.reportBufferSize)
        var length = report.count
        guard IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, reportID, &report, &length) == kIOReturnSuccess, length >= 7 else {
            return nil
        }
        return ControllerHardware.address(from: report[1...6].reversed().map { String(format: "%02x", $0) }.joined())
    }

    private func handle8BitDoReport(deviceKey: UnsafeMutableRawPointer, report: UnsafeMutablePointer<UInt8>, length: CFIndex) {
        // SDL_hidapi_8bitdo.c: extended reports v1.03+ (>= 34 bytes), ID 0x01 (BLE), 0x03 or 0x04 (USB)
        guard length >= 34 else { return }
        let reportID = report[0]
        guard reportID == 0x01 || reportID == 0x03 || reportID == 0x04 else { return }

        guard let tracked = trackedDevices[deviceKey] else { return }

        if tracked.productID == 0x6012, isGyroReportingEnabled {
            // Ultimate 2 Wireless Bluetooth input report: gyro X/Y/Z are signed LE int16
            // at offsets 21...26, scaled at 16.384 counts per degree/second.
            let now = ProcessInfo.processInfo.systemUptime
            if now - tracked.lastGyroUpdateUptime >= (1.0 / 60.0) {
                tracked.lastGyroUpdateUptime = now

                func signedLE16(_ lowOffset: Int) -> Int16 {
                    let raw = UInt16(report[lowOffset]) | (UInt16(report[lowOffset + 1]) << 8)
                    return Int16(bitPattern: raw)
                }
                onGyroUpdate(
                    tracked.registryID,
                    HIDGyroMotionSample(
                        gyroXDegreesPerSecond: Double(signedLE16(21)) / 16.384,
                        gyroYDegreesPerSecond: Double(signedLE16(23)) / 16.384,
                        gyroZDegreesPerSecond: Double(signedLE16(25)) / 16.384
                    )
                )
            }
        }

        // 1. Extra buttons (SDL_hidapi_8bitdo.c lines 590–615)
        // Ultimate 2 Wireless / BT / Pro 2 / Pro 3: PL = b8&0x20, PR = b8&0x04, L4 = b10&0x01, R4 = b10&0x02
        let b8 = report[8]
        let b9 = report[9]
        let b10 = report[10]
        let extras: HIDExtraButtonsState
        if ControllerHardware.isUltimate2C(tracked.productID) {
            extras = HIDExtraButtonsState(
                l4: (b8 & 0x04) != 0,
                r4: (b8 & 0x20) != 0,
                pl: false,
                pr: false,
                share: (b9 & 0x80) != 0,
                home: (b9 & 0x10) != 0
            )
        } else {
            extras = HIDExtraButtonsState(
                l4: (b10 & 0x01) != 0,
                r4: (b10 & 0x02) != 0,
                pl: (b8 & 0x20) != 0,
                pr: (b8 & 0x04) != 0,
                share: (b9 & 0x80) != 0,
                home: (b9 & 0x10) != 0
            )
        }

        if tracked.lastExtras != extras {
            tracked.lastExtras = extras
            onExtraButtonsUpdate(tracked.registryID, extras)
        }

        // 2. Battery (byte 14: bit 7 = charging, bits 0..6 = percentage 0..100)
        let rawBattery = report[14]
        if tracked.lastRawBattery != rawBattery {
            tracked.lastRawBattery = rawBattery
            let level = Int(rawBattery & 0x7F)
            if level <= 100 {
                let isFull = level == 100
                let isCharging = !isFull && ((rawBattery >> 7) == 1)
                let status = ControllerBatteryStatus(
                    level: Float(level) / 100.0,
                    isCharging: isCharging,
                    isFull: isFull
                )
                if tracked.lastStatus != status {
                    tracked.lastStatus = status
                    onBatteryUpdate(tracked.registryID, status)
                }
            }
        }
    }

    private func readIORegistryBatteryPercent(for device: IOHIDDevice) -> Int? {
        if let direct = (IOHIDDeviceGetProperty(device, "BatteryPercent" as CFString) as? NSNumber)?.intValue,
           (0...100).contains(direct) {
            return direct
        }
        let service = IOHIDDeviceGetService(device)
        guard service != 0 else { return nil }
        if let value = IORegistryEntrySearchCFProperty(
            service,
            kIOServicePlane,
            "BatteryPercent" as CFString,
            kCFAllocatorDefault,
            IOOptionBits(kIORegistryIterateRecursively)
        ) as? NSNumber, (0...100).contains(value.intValue) {
            return value.intValue
        }
        return nil
    }
}
