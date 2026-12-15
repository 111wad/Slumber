import Foundation
import IOKit
import IOKit.hid

/// Lector pasivo (solo lectura, `kIOHIDOptionsTypeNone`) de batería para mandos que macOS
/// no expone en `GCController.battery`, como el 8BitDo Ultimate 2 Wireless en Bluetooth LE
/// (`VID 0x2DC8`, `PID 0x6012`), siguiendo el formato verificado de SDL3 (`SDL_hidapi_8bitdo.c`).
///
/// Se ejecuta en un hilo propio de baja prioridad con su `CFRunLoop` para no despertar el hilo
/// principal con los reportes de 125 Hz: solo notifica cuando cambia el % o el estado de carga.
nonisolated final class HIDBatteryMonitor: @unchecked Sendable {
    private static let vendorID8BitDo = 0x2DC8
    private static let reportBufferSize = 64

    private let onUpdate: @Sendable (String, ControllerBatteryStatus?) -> Void
    private let stateLock = NSLock()

    private var workerThread: Thread?
    private var workerRunLoop: CFRunLoop?
    private var manager: IOHIDManager?
    private var trackedDevices: [UnsafeMutableRawPointer: TrackedDevice] = [:]

    private final class TrackedDevice {
        let productName: String
        let buffer: UnsafeMutablePointer<UInt8>
        var lastRawByte: UInt8?
        var lastStatus: ControllerBatteryStatus?

        init(productName: String) {
            self.productName = productName
            self.buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: HIDBatteryMonitor.reportBufferSize)
            self.buffer.initialize(repeating: 0, count: HIDBatteryMonitor.reportBufferSize)
        }

        deinit {
            buffer.deallocate()
        }
    }

    init(onUpdate: @escaping @Sendable (String, ControllerBatteryStatus?) -> Void) {
        self.onUpdate = onUpdate
    }

    func start() {
        stateLock.lock()
        guard workerThread == nil else {
            stateLock.unlock()
            return
        }
        let thread = Thread { [weak self] in
            self?.runLoopEntry()
        }
        thread.name = "com.alvarowadpersonalteam.slumber.hid-battery"
        thread.qualityOfService = .utility
        workerThread = thread
        stateLock.unlock()
        thread.start()
    }

    func stop() {
        stateLock.lock()
        let runLoop = workerRunLoop
        workerThread = nil
        workerRunLoop = nil
        stateLock.unlock()

        if let runLoop {
            CFRunLoopStop(runLoop)
        }
    }

    deinit {
        stop()
    }

    private func runLoopEntry() {
        autoreleasepool {
            guard let runLoop = CFRunLoopGetCurrent() else { return }
            let hidManager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

            // Solo gamepads/joysticks (Page 0x01, Usage 0x05 / 0x04) para no tocar teclado ni ratón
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
            guard openResult == kIOReturnSuccess else { return }

            IOHIDManagerScheduleWithRunLoop(hidManager, runLoop, CFRunLoopMode.defaultMode.rawValue)

            stateLock.lock()
            self.manager = hidManager
            self.workerRunLoop = runLoop
            stateLock.unlock()

            CFRunLoopRun()

            // Limpieza ordenada al detener el monitor
            IOHIDManagerUnscheduleFromRunLoop(hidManager, runLoop, CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(hidManager, IOOptionBits(kIOHIDOptionsTypeNone))
            trackedDevices.removeAll()
        }
    }

    private func handleDeviceMatched(_ device: IOHIDDevice) {
        let vendorID = intProperty(device, key: kIOHIDVendorIDKey) ?? 0
        let rawProduct = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String
        let productName = rawProduct?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Gamepad"

        // 1. Propiedad BatteryPercent estándar en IORegistry (p. ej. mandos BLE genéricos/GameSir)
        if let percent = readIORegistryBatteryPercent(for: device) {
            let status = ControllerBatteryStatus(
                level: Float(percent) / 100.0,
                isCharging: false,
                isFull: percent >= 100
            )
            onUpdate(productName, status)
        }

        // 2. Mandos 8BitDo (VID 0x2DC8): suscripción pasiva al reporte extendido (>= 34 bytes)
        guard vendorID == Self.vendorID8BitDo else { return }

        let maxInput = intProperty(device, key: kIOHIDMaxInputReportSizeKey) ?? 0
        guard maxInput >= 34 else { return }

        let key = Unmanaged.passUnretained(device).toOpaque()
        guard trackedDevices[key] == nil else { return }

        let tracked = TrackedDevice(productName: productName)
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
            onUpdate(tracked.productName, nil)
        } else if let productName = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String {
            onUpdate(productName.trimmingCharacters(in: .whitespacesAndNewlines), nil)
        }
    }

    private func handle8BitDoReport(deviceKey: UnsafeMutableRawPointer, report: UnsafeMutablePointer<UInt8>, length: CFIndex) {
        // SDL_hidapi_8bitdo.c: reportes extendidos v1.03+ (>= 34 bytes), ID 0x01 (BLE), 0x03 o 0x04 (USB)
        guard length >= 34 else { return }
        let reportID = report[0]
        guard reportID == 0x01 || reportID == 0x03 || reportID == 0x04 else { return }

        guard let tracked = trackedDevices[deviceKey] else { return }

        let rawBattery = report[14]
        if tracked.lastRawByte == rawBattery {
            return
        }
        tracked.lastRawByte = rawBattery

        let level = Int(rawBattery & 0x7F)
        guard level <= 100 else { return }

        let isFull = level == 100
        let isCharging = !isFull && ((rawBattery >> 7) == 1)

        let status = ControllerBatteryStatus(
            level: Float(level) / 100.0,
            isCharging: isCharging,
            isFull: isFull
        )

        if tracked.lastStatus != status {
            tracked.lastStatus = status
            onUpdate(tracked.productName, status)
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
