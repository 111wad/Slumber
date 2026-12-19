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
nonisolated final class HIDBatteryMonitor: @unchecked Sendable {
    private static let vendorID8BitDo = 0x2DC8
    private static let reportBufferSize = 64

    private let onBatteryUpdate: @Sendable (String, ControllerBatteryStatus?) -> Void
    private let onTransportUpdate: @Sendable (String, Bool?) -> Void
    private let onExtraButtonsUpdate: @Sendable (String, HIDExtraButtonsState) -> Void
    private let onGyroUpdate: @Sendable (String, HIDGyroMotionSample?) -> Void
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
        let productName: String
        let productID: Int
        let buffer: UnsafeMutablePointer<UInt8>
        var lastRawBattery: UInt8?
        var lastStatus: ControllerBatteryStatus?
        var lastExtras = HIDExtraButtonsState()
        var lastGyroUpdateUptime: TimeInterval = 0

        init(productName: String, productID: Int) {
            self.productName = productName
            self.productID = productID
            self.buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: HIDBatteryMonitor.reportBufferSize)
            self.buffer.initialize(repeating: 0, count: HIDBatteryMonitor.reportBufferSize)
        }

        deinit {
            buffer.deallocate()
        }
    }

    init(
        onBatteryUpdate: @escaping @Sendable (String, ControllerBatteryStatus?) -> Void,
        onTransportUpdate: @escaping @Sendable (String, Bool?) -> Void = { _, _ in },
        onExtraButtonsUpdate: @escaping @Sendable (String, HIDExtraButtonsState) -> Void = { _, _ in },
        onGyroUpdate: @escaping @Sendable (String, HIDGyroMotionSample?) -> Void = { _, _ in }
    ) {
        self.onBatteryUpdate = onBatteryUpdate
        self.onTransportUpdate = onTransportUpdate
        self.onExtraButtonsUpdate = onExtraButtonsUpdate
        self.onGyroUpdate = onGyroUpdate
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
        let vendorID = intProperty(device, key: kIOHIDVendorIDKey) ?? 0
        let rawProduct = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String
        let productName = rawProduct?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Gamepad"
        if let transport = (IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !transport.isEmpty {
            let isWired = transport.localizedCaseInsensitiveContains("usb")
            onTransportUpdate(productName, isWired)
        }

        // 1. Standard BatteryPercent property in IORegistry (e.g. generic BLE/GameSir controllers)
        if let percent = readIORegistryBatteryPercent(for: device) {
            let status = ControllerBatteryStatus(
                level: Float(percent) / 100.0,
                isCharging: false,
                isFull: percent >= 100
            )
            onBatteryUpdate(productName, status)
        }

        // 2. 8BitDo controllers (VID 0x2DC8): passive subscription to the extended report (>= 34 bytes)
        guard vendorID == Self.vendorID8BitDo else { return }

        let maxInput = intProperty(device, key: kIOHIDMaxInputReportSizeKey) ?? 0
        guard maxInput >= 34 else { return }

        let productID = intProperty(device, key: kIOHIDProductIDKey) ?? 0
        let key = Unmanaged.passUnretained(device).toOpaque()
        guard trackedDevices[key] == nil else { return }

        let tracked = TrackedDevice(productName: productName, productID: productID)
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
        let key = Unmanaged.passUnretained(device).toOpaque()
        if let tracked = trackedDevices.removeValue(forKey: key) {
            onBatteryUpdate(tracked.productName, nil)
            onTransportUpdate(tracked.productName, nil)
            onExtraButtonsUpdate(tracked.productName, HIDExtraButtonsState())
            if tracked.productID == 0x6012, isGyroReportingEnabled {
                onGyroUpdate(tracked.productName, nil)
            }
        } else if let productName = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String {
            let trimmed = productName.trimmingCharacters(in: .whitespacesAndNewlines)
            onBatteryUpdate(trimmed, nil)
            onTransportUpdate(trimmed, nil)
            onExtraButtonsUpdate(trimmed, HIDExtraButtonsState())
        }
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
                    tracked.productName,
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
        let isUltimate2C = tracked.productID == 0x301B || tracked.productID == 0x301C || tracked.productID == 0x310A
        let extras: HIDExtraButtonsState
        if isUltimate2C {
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
            onExtraButtonsUpdate(tracked.productName, extras)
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
                    onBatteryUpdate(tracked.productName, status)
                }
            }
        }
    }

    private func intProperty(_ device: IOHIDDevice, key: String) -> Int? {
        (IOHIDDeviceGetProperty(device, key as CFString) as? NSNumber)?.intValue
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
