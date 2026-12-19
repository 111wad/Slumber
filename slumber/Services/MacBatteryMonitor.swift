import AppKit
import CoreFoundation
import Foundation
import IOKit
import IOKit.ps
import Observation

nonisolated enum MacBatteryState: Equatable, Sendable {
    /// Normal battery use (discharging).
    case discharging
    /// Connected to power, with charging paused or limited (e.g. 80% with AlDente or macOS Optimized Battery Charging).
    case pausedOrLimited
    /// Actively charging.
    case charging
    /// Connected to power and charged to 100%.
    case full
}

nonisolated struct MacBatteryReading: Equatable, Sendable {
    let percentage: Int
    let state: MacBatteryState
    let isPluggedIn: Bool
    let isChargeInhibited: Bool

    var isLow: Bool {
        state == .discharging && percentage <= 20
    }

    var levelSymbolName: String {
        switch percentage {
        case 85...100: "battery.100percent"
        case 60..<85: "battery.75percent"
        case 35..<60: "battery.50percent"
        case 15..<35: "battery.25percent"
        default: "battery.0percent"
        }
    }

    var symbolName: String {
        switch state {
        case .charging:
            "battery.100percent.bolt"
        case .full:
            "battery.100percent"
        case .pausedOrLimited, .discharging:
            levelSymbolName
        }
    }

    var helpText: String {
        switch state {
        case .discharging:
            tr(
                "MacBook Battery: \(percentage)% (on battery)",
                "Batería del MacBook: \(percentage)% (usando batería)"
            )
        case .pausedOrLimited:
            tr(
                "MacBook Battery: \(percentage)% · Charging paused or limited (e.g. AlDente / Optimized Battery Charging)",
                "Batería del MacBook: \(percentage)% · Carga en pausa o limitada (p. ej. AlDente / Carga optimizada)"
            )
        case .charging:
            tr(
                "MacBook Battery: \(percentage)% · Charging",
                "Batería del MacBook: \(percentage)% · Cargando"
            )
        case .full:
            tr(
                "MacBook Battery: \(percentage)% · Fully charged (plugged in)",
                "Batería del MacBook: \(percentage)% · Carga completa (conectado)"
            )
        }
    }
}

/// Lightweight, event-driven monitor (`IOPSNotificationCreateRunLoopSource`, no polling)
/// for the MacBook's internal battery. Distinguishes normal discharge, active charging, full charge,
/// and paused/limited charging (AlDente or macOS Optimized Battery Charging). On desktop Macs without
/// an internal battery, `reading` is `nil` and the indicator is hidden.
@MainActor
@Observable
final class MacBatteryMonitor {
    var reading: MacBatteryReading?

    var isAvailable: Bool {
        reading != nil
    }

    @ObservationIgnored private nonisolated(unsafe) var runLoopSource: CFRunLoopSource?
    @ObservationIgnored private nonisolated(unsafe) var callbackBox: CallbackBox?

    private nonisolated final class CallbackBox {
        nonisolated(unsafe) weak var monitor: MacBatteryMonitor?

        init(monitor: MacBatteryMonitor) {
            self.monitor = monitor
        }
    }

    private nonisolated static let powerSourceCallback: IOPowerSourceCallbackType = { context in
        guard let context else { return }
        let box = Unmanaged<CallbackBox>.fromOpaque(context).takeUnretainedValue()
        let monitor = box.monitor
        Task { @MainActor [weak monitor] in
            monitor?.refresh()
        }
    }

    init() {
        refresh()
        registerNotifications()
    }

    deinit {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = nil
        }
        callbackBox?.monitor = nil
        callbackBox = nil
    }

    func refresh() {
        let updated = Self.readCurrentBattery()
        if updated != reading {
            reading = updated
        }
    }

    private func registerNotifications() {
        let box = CallbackBox(monitor: self)
        self.callbackBox = box
        let context = Unmanaged.passUnretained(box).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource(Self.powerSourceCallback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = source
        }
    }

    private nonisolated struct SmartBatterySnapshot {
        let batteryInstalled: Bool
        let externalConnected: Bool
        let isCharging: Bool
        let fullyCharged: Bool
        let currentCapacity: Int?
        let maxCapacity: Int?
        let notChargingReason: Int
    }

    private nonisolated static func readCurrentBattery() -> MacBatteryReading? {
        let smart = readSmartBatteryRegistry()
        var psPercentage: Int?
        var psIsOnAC: Bool?
        var psIsCharging: Bool?
        var psIsCharged: Bool?
        var foundInternalInPS = false

        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for source in list {
                guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any] else {
                    continue
                }
                let type = desc[kIOPSTypeKey as String] as? String
                guard type == kIOPSInternalBatteryType as String else { continue }
                if let isPresent = desc[kIOPSIsPresentKey as String] as? Bool, !isPresent {
                    continue
                }

                foundInternalInPS = true
                if let current = desc[kIOPSCurrentCapacityKey as String] as? Int,
                   let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int,
                   maxCap > 0 {
                    psPercentage = max(0, min(100, Int((Double(current) / Double(maxCap) * 100.0).rounded())))
                }
                if let stateString = desc[kIOPSPowerSourceStateKey as String] as? String {
                    psIsOnAC = (stateString == kIOPSACPowerValue as String)
                }
                if let charging = desc[kIOPSIsChargingKey as String] as? Bool {
                    psIsCharging = charging
                }
                if let charged = desc[kIOPSIsChargedKey as String] as? Bool {
                    psIsCharged = charged
                }
                break
            }
        }

        let smartHasBattery = smart?.batteryInstalled == true
        guard foundInternalInPS || smartHasBattery else {
            return nil
        }

        let smartPercentage: Int? = {
            guard let smart, let current = smart.currentCapacity else { return nil }
            if let maxCap = smart.maxCapacity, maxCap > 0 {
                return max(0, min(100, Int((Double(current) / Double(maxCap) * 100.0).rounded())))
            }
            return max(0, min(100, current))
        }()

        guard let percentage = psPercentage ?? smartPercentage else {
            return nil
        }

        let isCharging = (psIsCharging == true) || (smart?.isCharging == true)
        let isPluggedIn = (psIsOnAC ?? smart?.externalConnected) ?? false
        let isFullyCharged = (psIsCharged == true) || (smart?.fullyCharged == true)
        let isChargeInhibited = (smart?.notChargingReason ?? 0) != 0

        let state: MacBatteryState
        if isCharging {
            state = .charging
        } else if isPluggedIn {
            if (isFullyCharged || !isChargeInhibited) && percentage >= 99 {
                state = .full
            } else {
                state = .pausedOrLimited
            }
        } else {
            state = .discharging
        }

        return MacBatteryReading(
            percentage: percentage,
            state: state,
            isPluggedIn: isPluggedIn,
            isChargeInhibited: isChargeInhibited
        )
    }

    private nonisolated static func readSmartBatteryRegistry() -> SmartBatterySnapshot? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }

        var propertiesRef: Unmanaged<CFMutableDictionary>?
        let status = IORegistryEntryCreateCFProperties(service, &propertiesRef, kCFAllocatorDefault, 0)
        guard status == KERN_SUCCESS,
              let props = propertiesRef?.takeRetainedValue() as? [String: Any] else {
            return nil
        }

        let chargerData = props["ChargerData"] as? [String: Any]
        let notChargingReason = (chargerData?["NotChargingReason"] as? NSNumber)?.intValue
            ?? (props["NotChargingReason"] as? NSNumber)?.intValue
            ?? 0

        return SmartBatterySnapshot(
            batteryInstalled: (props["BatteryInstalled"] as? Bool) ?? false,
            externalConnected: (props["ExternalConnected"] as? Bool) ?? false,
            isCharging: (props["IsCharging"] as? Bool) ?? false,
            fullyCharged: (props["FullyCharged"] as? Bool) ?? false,
            currentCapacity: (props["CurrentCapacity"] as? NSNumber)?.intValue,
            maxCapacity: (props["MaxCapacity"] as? NSNumber)?.intValue,
            notChargingReason: notChargingReason
        )
    }
}
