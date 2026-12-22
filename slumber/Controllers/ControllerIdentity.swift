import Foundation
import IOKit
import IOKit.hid

// Which physical controller is each one: brand, model, buttons, and an ID that never changes (Bluetooth address or serial number).
//
// GameController does not say it: `vendorName` is only the model, so two identical controllers look the same. macOS's HID registry does
// have the address and the serial number (`ControllerHardware`), so `ControllerMatcher` pairs both lists.

/// Controllers that can be recognized both in GameController and in the HID registry, even if their names differ.
nonisolated enum ControllerFamily: Sendable {
    case dualSense, dualShock4, xbox, other
}

/// A connected controller as macOS's HID registry describes it.
nonisolated struct ControllerHardware: Equatable, Sendable {
    /// Registry entry of the device. macOS never repeats one while the Mac is on.
    let registryID: UInt64
    let vendorID: Int
    let productID: Int
    let product: String
    let isUSB: Bool
    /// Where it is plugged in: the same USB port always gives the same number.
    let locationID: Int
    /// Bluetooth address, as 12 lowercase hex digits.
    var address: String?
    var serialNumber: String?
    /// Longest report it sends. 8BitDo controllers only send their extra buttons in the long ones.
    var maxInputReportSize = 0

    static let sony = 0x054C
    static let microsoft = 0x045E
    static let eightBitDo = 0x2DC8

    /// The same every time this controller connects. `nil` when it has neither an address nor a serial number.
    var permanentID: String? {
        if let address { return "mac-\(address)" }
        return serialNumber.map { String(format: "sn-%04x-", vendorID) + $0.lowercased() }
    }

    /// For controllers without a permanent ID: this model, on this USB port.
    var modelID: String {
        String(format: "model-%04x-%04x", vendorID, productID) + (isUSB ? String(format: "-port-%08x", locationID) : "")
    }

    var family: ControllerFamily {
        switch (vendorID, productID) {
        case (Self.sony, 0x0CE6), (Self.sony, 0x0DF2): .dualSense
        case (Self.sony, 0x05C4), (Self.sony, 0x09CC), (Self.sony, 0x0BA0): .dualShock4
        case (Self.microsoft, _): .xbox
        default: .other
        }
    }

    /// Sony controllers give no serial number over USB, but they tell their Bluetooth address when asked for this report.
    /// It is the address they have over Bluetooth, so both connections are the same controller.
    var addressReportID: Int? {
        guard isUSB, vendorID == Self.sony else { return nil }
        return switch productID {
        case 0x0CE6, 0x0DF2: 0x09
        case 0x05C4, 0x09CC: 0x12
        default: nil
        }
    }

    /// Buttons that only arrive in the raw reports `HIDBatteryMonitor` reads.
    var rawReportButtons: Set<MappableControllerButton> {
        guard vendorID == Self.eightBitDo, maxInputReportSize >= 34 else { return [] }
        let buttons: Set<MappableControllerButton> = [.l4, .r4, .square, .home]
        return Self.isUltimate2C(productID) ? buttons : buttons.union([.pl, .pr])
    }

    /// The 8BitDo Ultimate 2C has no back paddles, and sends its extra buttons in other bits.
    static func isUltimate2C(_ productID: Int) -> Bool {
        [0x301B, 0x301C, 0x310A].contains(productID)
    }

    // MARK: Reading the registry

    /// Controllers connected now, oldest first. `addresses` are the ones read from the controllers themselves (`addressReportID`).
    static func connected(addresses: [UInt64: String] = [:]) -> [ControllerHardware] {
        var found: [UInt64: ControllerHardware] = [:]
        for usage in [kHIDUsage_GD_GamePad, kHIDUsage_GD_Joystick] {
            guard let matching = IOServiceMatching(kIOHIDDeviceKey) as NSMutableDictionary? else { continue }
            matching[kIOHIDDeviceUsagePageKey] = kHIDPage_GenericDesktop
            matching[kIOHIDDeviceUsageKey] = usage
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(iterator) }
            while case let service = IOIteratorNext(iterator), service != 0 {
                defer { IOObjectRelease(service) }
                guard var hardware = ControllerHardware(service: service) else { continue }
                if let address = addresses[hardware.registryID] { hardware.address = address }
                found[hardware.registryID] = hardware
            }
        }
        return withoutRepeatedSerials(found.values.sorted { $0.registryID < $1.registryID })
    }

    /// `nil` for the copies of a controller that GameController makes for older games.
    init?(service: io_service_t) {
        func property(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        func number(_ key: String) -> Int { (property(key) as? NSNumber)?.intValue ?? 0 }
        func propertyBelow(_ key: String) -> Any? {
            IORegistryEntrySearchCFProperty(service, kIOServicePlane, key as CFString, kCFAllocatorDefault, IOOptionBits(kIORegistryIterateRecursively))
        }

        if (property("GCSyntheticDevice") as? Bool) == true { return nil }
        guard let registryID = Self.registryID(of: service) else { return nil }

        let transport = property(kIOHIDTransportKey) as? String ?? ""
        let isUSB = transport.localizedCaseInsensitiveContains("usb")
        let isBluetooth = transport.localizedCaseInsensitiveContains("bluetooth")
        var serial = property(kIOHIDSerialNumberKey) as? String
        if isUSB, serial?.isEmpty != false {
            // Some drivers leave it only on the USB device above.
            serial = IORegistryEntrySearchCFProperty(
                service, kIOServicePlane, "USB Serial Number" as CFString, kCFAllocatorDefault,
                IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
            ) as? String
        }

        self.init(
            registryID: registryID,
            vendorID: number(kIOHIDVendorIDKey),
            productID: number(kIOHIDProductIDKey),
            product: (property(kIOHIDProductKey) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            isUSB: isUSB,
            locationID: number(kIOHIDLocationIDKey),
            address: isBluetooth
                ? Self.address(from: propertyBelow("DeviceAddress") as? String) ?? Self.address(from: serial)
                : Self.eightBitDoAddress(from: serial),
            serialNumber: Self.usableSerial(serial),
            maxInputReportSize: number(kIOHIDMaxInputReportSizeKey)
        )
    }

    init(
        registryID: UInt64, vendorID: Int, productID: Int, product: String, isUSB: Bool, locationID: Int,
        address: String? = nil, serialNumber: String? = nil, maxInputReportSize: Int = 0
    ) {
        self.registryID = registryID
        self.vendorID = vendorID
        self.productID = productID
        self.product = product
        self.isUSB = isUSB
        self.locationID = locationID
        self.address = address
        self.serialNumber = serialNumber
        self.maxInputReportSize = maxInputReportSize
    }

    static func registryID(of service: io_service_t) -> UInt64? {
        var id: UInt64 = 0
        return IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS ? id : nil
    }

    /// The HID device a registry entry hangs from, such as the event service GameController reads.
    static func deviceID(above entryID: UInt64) -> UInt64? {
        var entry = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(entryID))
        while entry != 0 {
            defer { IOObjectRelease(entry) }
            if IOObjectConformsTo(entry, kIOHIDDeviceKey) != 0 { return registryID(of: entry) }
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) == KERN_SUCCESS else { return nil }
            entry = parent
        }
        return nil
    }

    /// "E4-17-D8-01-02-03" → "e417d8010203".
    static func address(from text: String?) -> String? {
        let digits = (text ?? "").lowercased().filter { $0 != "-" && $0 != ":" }
        guard digits.count == 12, digits.allSatisfy(\.isHexDigit), Set(digits).count > 1 else { return nil }
        return digits
    }

    /// Over USB, some 8BitDo devices give a Bluetooth address (E4:17:D8 is 8BitDo's range) as their serial number. If it is the
    /// controller's own, it is the same controller by cable and by Bluetooth.
    static func eightBitDoAddress(from serial: String?) -> String? {
        address(from: serial).flatMap { $0.hasPrefix("e417d8") ? $0 : nil }
    }

    /// Some models answer with a filler that is the same in every unit: a Switch Pro says "000000000001".
    static func usableSerial(_ text: String?) -> String? {
        let serial = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard serial.count >= 4, Set(serial).count > 2,
              !"0123456789abcdef0123456789".contains(serial.lowercased()) else { return nil }
        return serial
    }

    /// Two connected controllers with the same serial number: it is a filler, so only the first one keeps it. By cable and by
    /// Bluetooth at once it is the same controller.
    static func withoutRepeatedSerials(_ hardware: [ControllerHardware]) -> [ControllerHardware] {
        var seen: Set<String> = []
        return hardware.map { item in
            guard item.isUSB || item.address == nil, let id = item.permanentID, !seen.insert(id).inserted else { return item }
            var item = item
            (item.address, item.serialNumber) = (nil, nil)
            return item
        }
    }

    // MARK: Brand and model

    private static let brands: [Int: String] = [
        eightBitDo: "8BitDo", sony: "Sony", microsoft: "Microsoft", 0x057E: "Nintendo", 0x3537: "GameSir", 0x28DE: "Valve",
        0x0F0D: "HORI", 0x1532: "Razer", 0x046D: "Logitech", 0x24C6: "PowerA", 0x20D6: "PowerA", 0x0E6F: "PDP", 0x146B: "Nacon",
        0x3285: "Nacon", 0x044F: "Thrustmaster", 0x10F5: "Turtle Beach", 0x0738: "Mad Catz", 0x0955: "NVIDIA", 0x18D1: "Google",
        0x1949: "Amazon", 0x0171: "Amazon", 0x0B05: "ASUS", 0x358A: "Backbone", 0x37D7: "Flydigi", 0x2E24: "Hyperkin",
    ]

    /// Models whose own name says little ("Wireless Controller", "Controller").
    private static let models: [Int: [Int: String]] = [
        sony: [
            0x0CE6: "DualSense", 0x0DF2: "DualSense Edge", 0x05C4: "DualShock 4", 0x09CC: "DualShock 4", 0x0BA0: "DualShock 4",
            0x0E5F: "Access Controller",
        ],
        microsoft: [
            0x028E: "Xbox 360", 0x02E3: "Xbox Elite", 0x02EA: "Xbox One S", 0x02E0: "Xbox One S", 0x02FD: "Xbox One S",
            0x0B20: "Xbox One S", 0x0B12: "Xbox Series X|S", 0x0B13: "Xbox Series X|S", 0x0B00: "Xbox Elite Series 2",
            0x0B05: "Xbox Elite Series 2", 0x0B22: "Xbox Elite Series 2", 0x0B0A: "Xbox Adaptive", 0x0B0C: "Xbox Adaptive",
            0x0B21: "Xbox Adaptive",
        ],
        0x057E: [
            0x2009: "Switch Pro", 0x2006: "Joy-Con (L)", 0x2007: "Joy-Con (R)", 0x200E: "Joy-Con Grip", 0x2017: "SNES", 0x2019: "N64",
            0x2069: "Switch 2 Pro",
        ],
    ]

    /// Brand and model of a controller. `hardware` is `nil` when macOS only lists it in GameController.
    static func describe(name: String, family: ControllerFamily, hardware: ControllerHardware?) -> (brand: String?, model: String) {
        let brand: String? = hardware.flatMap { brands[$0.vendorID] } ?? {
            switch family {
            case .dualSense, .dualShock4: "Sony"
            case .xbox: "Microsoft"
            case .other: Set(brands.values).first { name.localizedCaseInsensitiveContains($0) }
            }
        }()
        if let hardware, let model = models[hardware.vendorID]?[hardware.productID] { return (brand, model) }
        // "8BitDo Ultimate 2 Wireless" → "Ultimate 2 Wireless".
        guard let brand, let range = name.range(of: brand, options: .caseInsensitive) else { return (brand, name) }
        let model = name.replacingCharacters(in: range, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        return (brand, model.isEmpty ? name : model)
    }
}

/// Pairs each controller GameController lists with its device in the HID registry.
nonisolated enum ControllerMatcher {
    struct Session: Sendable {
        let id: String
        let name: String
        let family: ControllerFamily
        /// Registry entry of its device, when GameController tells it.
        var registryID: UInt64? = nil
    }

    struct Match: Equatable, Sendable {
        let hardware: ControllerHardware
        /// `false` with several identical controllers when macOS does not say which is which.
        let isCertain: Bool
    }

    /// `known`: pairs already certain (session → registry entry). They are kept, so a new controller is the one left over.
    static func match(_ sessions: [Session], with hardware: [ControllerHardware], known: [String: UInt64] = [:]) -> [String: Match] {
        var matches: [String: Match] = [:]
        var sessionsLeft = sessions
        var hardwareLeft = hardware

        func pair(_ session: Session, _ item: ControllerHardware, isCertain: Bool) {
            matches[session.id] = Match(hardware: item, isCertain: isCertain)
            sessionsLeft.removeAll { $0.id == session.id }
            hardwareLeft.removeAll { $0.registryID == item.registryID }
        }

        for session in sessions {
            guard let id = session.registryID, let item = hardwareLeft.first(where: { $0.registryID == id }) else { continue }
            pair(session, item, isCertain: true)
        }
        for session in sessionsLeft {
            guard let id = known[session.id], let item = hardwareLeft.first(where: { $0.registryID == id }) else { continue }
            pair(session, item, isCertain: true)
        }

        let rules: [(Session, ControllerHardware) -> Bool] = [
            { normalized($0.name) == normalized($1.product) },
            { $0.family == $1.family && $0.family != .other },
            { ($0.family == .other || $1.family == .other) && haveSimilarNames($0.name, $1.product) },
        ]
        for rule in rules {
            for session in sessionsLeft where matches[session.id] == nil {
                let options = hardwareLeft.filter { rule(session, $0) }
                guard !options.isEmpty else { continue }
                let rivals = sessionsLeft.filter { rival in options.contains { rule(rival, $0) } }
                // A controller can show up as several devices on the same USB port.
                let isOneDevice = options.count == 1 || (options[0].isUSB && Set(options.map(\.locationID)).count == 1)
                let isCertain = rivals.count == 1 && isOneDevice
                for (rival, item) in zip(rivals, options) { pair(rival, item, isCertain: isCertain) }
            }
        }
        if sessionsLeft.count == 1, hardwareLeft.count == 1 { pair(sessionsLeft[0], hardwareLeft[0], isCertain: true) }
        return matches
    }

    private static func haveSimilarNames(_ first: String, _ second: String) -> Bool {
        let (a, b) = (normalized(first), normalized(second))
        return min(a.count, b.count) >= 3 && (a.contains(b) || b.contains(a))
    }

    private static func normalized(_ name: String) -> String {
        name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
    }
}

/// How Slumber knows which controller a connected one is.
nonisolated enum ControllerRecognition: Sendable {
    /// By its Bluetooth address or serial number.
    case permanent
    /// It has neither: by its model and USB port.
    case model
    /// Identical to another connected one, and macOS does not say which is which.
    case ambiguous
    /// Still asking the controller for its address.
    case pending
}

/// What Slumber knows about a connected controller.
nonisolated struct ControllerIdentity: Equatable, Sendable {
    /// `mac-…`, `sn-…` or, without them, `model-…`.
    let id: String
    let recognition: ControllerRecognition
    /// Names GameController gives it, best first. The older profiles, one per model, were saved with them.
    let names: [String]
    let brand: String?
    let model: String
    let buttons: [MappableControllerButton]

    static func isPermanent(_ id: String) -> Bool {
        id.hasPrefix("mac-") || id.hasPrefix("sn-")
    }
}

/// The physical controller a profile belongs to, saved with it.
nonisolated struct ControllerDevice: Codable, Equatable, Sendable {
    /// Every `ControllerIdentity.id` that opens this profile. More than one when it connects in several ways (cable, Bluetooth, dongle).
    var ids: [String]
    /// Name given by the user.
    var customName: String?
    /// 2, 3… when there was already another one with the same name.
    var number = 1
    var brand: String?
    var model: String
    var buttons: [MappableControllerButton]

    var hasPermanentID: Bool { ids.contains(where: ControllerIdentity.isPermanent) }

    /// Its model and USB port, when it connects without a permanent ID. There is at most one.
    var temporaryID: String? {
        get { ids.first { !ControllerIdentity.isPermanent($0) } }
        set { ids = ids.filter(ControllerIdentity.isPermanent) + [newValue].compactMap { $0 } }
    }
}
