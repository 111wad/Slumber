import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

enum StickDeadzonePreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case low = "low"
    case balanced = "balanced"
    case high = "high"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .low: "Baja (38%)"
        case .balanced: "Equilibrada (52%)"
        case .high: "Alta (66%)"
        }
    }

    var engageThreshold: Float {
        switch self {
        case .low: 0.38
        case .balanced: 0.52
        case .high: 0.66
        }
    }

    var releaseThreshold: Float {
        switch self {
        case .low: 0.22
        case .balanced: 0.30
        case .high: 0.40
        }
    }

    var next: StickDeadzonePreset {
        switch self {
        case .low: .balanced
        case .balanced: .high
        case .high: .low
        }
    }
}

enum RescueCursorSpeedPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case slow = "slow"
    case normal = "normal"
    case fast = "fast"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .slow: "Preciso (Suave)"
        case .normal: "Normal"
        case .fast: "Ágil (TV grande)"
        }
    }

    var pixelsPerTick: Double {
        switch self {
        case .slow: 12.0
        case .normal: 17.5
        case .fast: 24.5
        }
    }

    var next: RescueCursorSpeedPreset {
        switch self {
        case .slow: .normal
        case .normal: .fast
        case .fast: .slow
        }
    }
}

struct ControllerProfile: Identifiable, Codable, Equatable, Sendable {
    let id: String
    var modelName: String
    var deadzone: StickDeadzonePreset
    var rescueCursorSpeed: RescueCursorSpeedPreset
    var repeatIntervalMs: Int
    var notes: String

    static func defaultTemplate(for modelName: String) -> ControllerProfile {
        let normalized = Self.normalizeID(modelName)
        let is8BitDo = normalized.contains("8bitdo") || normalized.contains("ultimate")
        return ControllerProfile(
            id: normalized,
            modelName: modelName,
            deadzone: .balanced,
            rescueCursorSpeed: .normal,
            repeatIntervalMs: 145,
            notes: is8BitDo
                ? "Plantilla 8BitDo Ultimate 2 · View sin delay · Star = LEDs · Profile = perfiles HW"
                : "Perfil automático creado para \(modelName)"
        )
    }

    static let fallbackProfile = ControllerProfile(
        id: "generic-default",
        modelName: "Perfil general",
        deadzone: .balanced,
        rescueCursorSpeed: .normal,
        repeatIntervalMs: 145,
        notes: "Perfil base aplicado cuando no hay un mando específico conectado"
    )

    static func normalizeID(_ name: String) -> String {
        let lowered = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = lowered.map { ch -> Character in
            ch.isLetter || ch.isNumber ? ch : "-"
        }
        let collapsed = String(allowed)
            .split(separator: "-")
            .joined(separator: "-")
        return collapsed.isEmpty ? "generic-default" : collapsed
    }
}

struct SlumberCloudConfigDocument: Codable, Sendable {
    var schemaVersion: Int = 1
    var updatedAt: Date
    var selectedPalette: String
    var launchInFullScreen: Bool
    var displayModePreference: String
    var forceExternalAppsFullScreen: Bool
    var captureHomeButton: Bool
    var youtubeEnginePreference: String
    var youtubeAdBlockerEnabled: Bool
    var customApps: [CustomHubApp]
    var controllerProfiles: [ControllerProfile]
}

@MainActor
@Observable
final class ControllerProfileStore {
    private static let profilesKey = "slumber.controllerProfiles.v1"
    private static let autoSyncKey = "slumber.autoSyncICloudDrive"

    var profiles: [ControllerProfile] = []
    var activeProfileID: String = ControllerProfile.fallbackProfile.id
    var isICloudDriveAvailable: Bool = false
    var autoSyncICloud: Bool {
        didSet {
            UserDefaults.standard.set(autoSyncICloud, forKey: Self.autoSyncKey)
        }
    }
    var lastSyncSummary: String = "Sin sincronizar aún"

    @ObservationIgnored var onActiveProfileChanged: ((ControllerProfile) -> Void)?

    var activeProfile: ControllerProfile {
        profiles.first(where: { $0.id == activeProfileID }) ?? ControllerProfile.fallbackProfile
    }

    var iCloudFolderURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
            .appendingPathComponent("Slumber", isDirectory: true)
    }

    var iCloudConfigFileURL: URL {
        iCloudFolderURL.appendingPathComponent("slumber-config.json")
    }

    init() {
        if UserDefaults.standard.object(forKey: Self.autoSyncKey) != nil {
            self.autoSyncICloud = UserDefaults.standard.bool(forKey: Self.autoSyncKey)
        } else {
            self.autoSyncICloud = true
        }
        loadProfiles()
        refreshICloudStatus()
    }

    func refreshICloudStatus() {
        let cloudDocsRoot = iCloudFolderURL.deletingLastPathComponent()
        isICloudDriveAvailable = FileManager.default.fileExists(atPath: cloudDocsRoot.path)

        if FileManager.default.fileExists(atPath: iCloudConfigFileURL.path),
           let attrs = try? FileManager.default.attributesOfItem(atPath: iCloudConfigFileURL.path),
           let modDate = attrs[.modificationDate] as? Date {
            let formatted = modDate.formatted(date: .abbreviated, time: .shortened)
            lastSyncSummary = "Última copia en iCloud Drive: \(formatted)"
        } else if isICloudDriveAvailable {
            lastSyncSummary = "iCloud Drive disponible · Aún sin archivo exportado"
        } else {
            lastSyncSummary = "iCloud Drive no detectado en este Mac (puedes usar JSON local)"
        }
    }

    /// Selecciona (o crea automáticamente) el perfil correspondiente al mando conectado.
    func selectProfile(forControllerName name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "Ninguno" else {
            activeProfileID = profiles.first?.id ?? ControllerProfile.fallbackProfile.id
            onActiveProfileChanged?(activeProfile)
            return
        }

        let id = ControllerProfile.normalizeID(trimmed)
        if !profiles.contains(where: { $0.id == id }) {
            let newProfile = ControllerProfile.defaultTemplate(for: trimmed)
            profiles.append(newProfile)
            saveProfiles()
        }

        activeProfileID = id
        onActiveProfileChanged?(activeProfile)
    }

    func cycleActiveDeadzone() {
        updateActiveProfile { profile in
            profile.deadzone = profile.deadzone.next
        }
    }

    func cycleActiveRescueCursorSpeed() {
        updateActiveProfile { profile in
            profile.rescueCursorSpeed = profile.rescueCursorSpeed.next
        }
    }

    private func updateActiveProfile(_ mutate: (inout ControllerProfile) -> Void) {
        if let idx = profiles.firstIndex(where: { $0.id == activeProfileID }) {
            mutate(&profiles[idx])
        } else {
            var created = activeProfile
            mutate(&created)
            profiles.append(created)
            activeProfileID = created.id
        }
        saveProfiles()
        onActiveProfileChanged?(activeProfile)
    }

    // MARK: - iCloud Drive & Manual JSON Export / Import

    @discardableResult
    func exportToICloudDrive(
        settings: AppSettingsStore,
        customApps: [CustomHubApp]
    ) -> String {
        refreshICloudStatus()
        guard isICloudDriveAvailable else {
            lastSyncSummary = "iCloud Drive no está disponible en este Mac."
            return lastSyncSummary
        }

        do {
            try FileManager.default.createDirectory(at: iCloudFolderURL, withIntermediateDirectories: true)
            let data = try encodeDocument(settings: settings, customApps: customApps)
            try data.write(to: iCloudConfigFileURL, options: .atomic)
            let formatted = Date().formatted(date: .abbreviated, time: .shortened)
            lastSyncSummary = "Sincronizado en iCloud Drive/Slumber (\(formatted))"
            return "Configuración y perfiles guardados en iCloud Drive/Slumber/slumber-config.json"
        } catch {
            lastSyncSummary = "Error al guardar en iCloud Drive: \(error.localizedDescription)"
            return lastSyncSummary
        }
    }

    func importFromICloudDrive(
        into settings: AppSettingsStore,
        packageManager: PackageManagerService
    ) -> String {
        refreshICloudStatus()
        guard FileManager.default.fileExists(atPath: iCloudConfigFileURL.path) else {
            return "No existe todavía ningún archivo slumber-config.json en iCloud Drive/Slumber."
        }
        return importDocument(from: iCloudConfigFileURL, into: settings, packageManager: packageManager)
    }

    func exportJSONWithSavePanel(
        settings: AppSettingsStore,
        customApps: [CustomHubApp]
    ) -> String? {
        let panel = NSSavePanel()
        panel.title = "Exportar configuración y perfiles de Slumber"
        panel.nameFieldStringValue = "slumber-config.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let destination = panel.url else { return nil }
        do {
            let data = try encodeDocument(settings: settings, customApps: customApps)
            try data.write(to: destination, options: .atomic)
            return "Backup JSON exportado en \(destination.lastPathComponent)"
        } catch {
            return "Error exportando JSON: \(error.localizedDescription)"
        }
    }

    func importJSONWithOpenPanel(
        into settings: AppSettingsStore,
        packageManager: PackageManagerService
    ) -> String? {
        let panel = NSOpenPanel()
        panel.title = "Importar configuración y perfiles de Slumber"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        guard panel.runModal() == .OK, let source = panel.url else { return nil }
        return importDocument(from: source, into: settings, packageManager: packageManager)
    }

    func revealICloudFolderInFinder() {
        try? FileManager.default.createDirectory(at: iCloudFolderURL, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: iCloudConfigFileURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([iCloudConfigFileURL])
        } else {
            NSWorkspace.shared.open(iCloudFolderURL)
        }
    }

    // MARK: - Private Persistence

    private func encodeDocument(
        settings: AppSettingsStore,
        customApps: [CustomHubApp]
    ) throws -> Data {
        let doc = SlumberCloudConfigDocument(
            updatedAt: Date(),
            selectedPalette: settings.selectedPalette.rawValue,
            launchInFullScreen: settings.launchInFullScreen,
            displayModePreference: settings.displayModePreference.rawValue,
            forceExternalAppsFullScreen: settings.forceExternalAppsFullScreen,
            captureHomeButton: settings.captureHomeButton,
            youtubeEnginePreference: settings.youtubeEnginePreference.rawValue,
            youtubeAdBlockerEnabled: settings.youtubeAdBlockerEnabled,
            customApps: customApps,
            controllerProfiles: profiles
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(doc)
    }

    private func importDocument(
        from url: URL,
        into settings: AppSettingsStore,
        packageManager: PackageManagerService
    ) -> String {
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let doc = try decoder.decode(SlumberCloudConfigDocument.self, from: data)

            if let palette = SlumberPalette(rawValue: doc.selectedPalette) {
                settings.selectedPalette = palette
            }
            settings.launchInFullScreen = doc.launchInFullScreen
            if let mode = DisplayModePreference(rawValue: doc.displayModePreference) {
                settings.displayModePreference = mode
            }
            settings.forceExternalAppsFullScreen = doc.forceExternalAppsFullScreen
            settings.captureHomeButton = doc.captureHomeButton
            if let engine = YouTubeEnginePreference(rawValue: doc.youtubeEnginePreference) {
                settings.youtubeEnginePreference = engine
            }
            settings.youtubeAdBlockerEnabled = doc.youtubeAdBlockerEnabled

            if !doc.controllerProfiles.isEmpty {
                profiles = doc.controllerProfiles
                saveProfiles()
                if !profiles.contains(where: { $0.id == activeProfileID }), let first = profiles.first {
                    activeProfileID = first.id
                }
                onActiveProfileChanged?(activeProfile)
            }

            packageManager.replaceCustomApps(doc.customApps)
            refreshICloudStatus()
            return "Importados \(doc.controllerProfiles.count) perfil(es) y ajustes desde \(url.lastPathComponent)"
        } catch {
            return "No se pudo importar el JSON: \(error.localizedDescription)"
        }
    }

    private func loadProfiles() {
        if let data = UserDefaults.standard.data(forKey: Self.profilesKey),
           let decoded = try? JSONDecoder().decode([ControllerProfile].self, from: data),
           !decoded.isEmpty {
            profiles = decoded
            activeProfileID = decoded.first?.id ?? ControllerProfile.fallbackProfile.id
        } else {
            let ultimate2 = ControllerProfile.defaultTemplate(for: "8BitDo Ultimate 2")
            profiles = [ultimate2]
            activeProfileID = ultimate2.id
            saveProfiles()
        }
    }

    private func saveProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: Self.profilesKey)
        }
    }
}
