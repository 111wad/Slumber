import Foundation
import Observation
import os

nonisolated enum AppLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case english = "en"
    case spanish = "es"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .english: "English"
        case .spanish: "Español"
        }
    }

    var shortBadge: String {
        switch self {
        case .english: "EN"
        case .spanish: "ES"
        }
    }

    var locale: Locale {
        Locale(identifier: rawValue)
    }

    var next: AppLanguage {
        switch self {
        case .english: .spanish
        case .spanish: .english
        }
    }
}

private nonisolated enum LocalizationAtomicState {
    static let storageKey = "slumber.appLanguage"
    static let lock: OSAllocatedUnfairLock<AppLanguage> = {
        let raw = UserDefaults.standard.string(forKey: storageKey)
        let initial = raw.flatMap(AppLanguage.init(rawValue:)) ?? .english
        return OSAllocatedUnfairLock(initialState: initial)
    }()
}

@MainActor
@Observable
final class LocalizationStore {
    static let shared = LocalizationStore()

    private(set) var language: AppLanguage

    private init() {
        let initial = LocalizationAtomicState.lock.withLock { $0 }
        self.language = initial
        Self.syncAppleLanguages(initial)
    }

    func setLanguage(_ newValue: AppLanguage) {
        let changed = LocalizationAtomicState.lock.withLock { state -> Bool in
            guard state != newValue else { return false }
            state = newValue
            return true
        }
        if language != newValue {
            language = newValue
        }
        guard changed else { return }
        UserDefaults.standard.set(newValue.rawValue, forKey: LocalizationAtomicState.storageKey)
        Self.syncAppleLanguages(newValue)
    }

    private static func syncAppleLanguages(_ lang: AppLanguage) {
        let ordered = lang == .english ? ["en", "es"] : ["es", "en"]
        UserDefaults.standard.set(ordered, forKey: "AppleLanguages")
    }
}

/// Returns `en` when English is active (default) or `es` when Spanish is active.
/// Automatically tracks `@Observable` changes in SwiftUI views when called on the main thread.
@inline(__always)
nonisolated func tr(_ en: String, _ es: String) -> String {
    if Thread.isMainThread {
        let active = MainActor.assumeIsolated {
            LocalizationStore.shared.language
        }
        return active == .english ? en : es
    }
    let active = LocalizationAtomicState.lock.withLock { $0 }
    return active == .english ? en : es
}
