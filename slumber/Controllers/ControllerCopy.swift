import Foundation

/// Which settings of a controller are copied to another one.
enum ControllerCopyScope: Hashable {
    /// The Hub, every app, the deadzone and the pointer speed.
    case everything
    /// The Hub (`ControllerBindingScope.globalKey`) or one app.
    case scope(String)
}

/// What copying the settings of a controller to another one does, worked out before touching anything.
///
/// Only the buttons both controllers have are copied. The target keeps what it had on the others, and the combos that use them.
struct ControllerCopyPlan {
    /// An assignment of the target that changes, or one of the source that cannot be copied.
    struct Change: Equatable {
        /// `nil` for the deadzone and the pointer.
        var scopeKey: String?
        let label: String
        /// `nil`: it had nothing assigned.
        var old: String?
        /// `nil`: it is left with nothing assigned.
        var new: String?
    }

    /// Buttons of the source that the target does not have.
    let missing: [MappableControllerButton]
    /// Buttons of the target that the source does not have.
    let extra: [MappableControllerButton]
    /// What the source does with buttons that are not in both.
    private(set) var notCopied: [Change] = []
    private(set) var changes: [Change] = []
    /// The target with the settings copied.
    private(set) var result: ControllerProfile

    var removed: [Change] { changes.filter { $0.old != nil && $0.new == nil } }
    var replaced: [Change] { changes.filter { $0.old != nil && $0.new != nil } }
    /// The buttons do not match, or the target loses something it had.
    var needsWarning: Bool {
        !missing.isEmpty || !extra.isEmpty || !notCopied.isEmpty || changes.contains { $0.old != nil }
    }

    private let source: ControllerProfile
    private let target: ControllerProfile
    private let shared: Set<MappableControllerButton>

    init(from source: ControllerProfile, to target: ControllerProfile, scope: ControllerCopyScope) {
        self.source = source
        self.target = target
        result = target

        let all = MappableControllerButton.allCases
        let sourceButtons = Set(source.device?.buttons ?? all)
        let targetButtons = Set(target.device?.buttons ?? all)
        shared = sourceButtons.intersection(targetButtons)
        missing = all.filter { sourceButtons.contains($0) && !targetButtons.contains($0) }
        extra = all.filter { targetButtons.contains($0) && !sourceButtons.contains($0) }

        switch scope {
        case .scope(let key):
            copyAssignments(scopeKey: key)
        case .everything:
            copyGeneralSettings()
            copyAssignments(scopeKey: ControllerBindingScope.globalKey)
            let apps = Set([source, target].flatMap { Array($0.perAppBindings.keys) + $0.customMacros.map(\.scopeKey) })
            for key in apps.subtracting([ControllerBindingScope.globalKey]).sorted() { copyAssignments(scopeKey: key) }
        }
    }

    private mutating func copyGeneralSettings() {
        result.deadzone = source.deadzone
        result.rescueCursorSpeed = source.rescueCursorSpeed
        result.repeatIntervalMs = source.repeatIntervalMs
        let settings = [
            (tr("Deadzone", "Zona muerta"), target.deadzone.displayName, source.deadzone.displayName),
            (tr("Pointer", "Puntero"), target.rescueCursorSpeed.displayName, source.rescueCursorSpeed.displayName),
            (tr("Repeat", "Repetición"), "\(target.repeatIntervalMs) ms", "\(source.repeatIntervalMs) ms"),
        ]
        changes += settings.filter { $0.1 != $0.2 }.map { Change(label: $0.0, old: $0.1, new: $0.2) }
    }

    private mutating func copyAssignments(scopeKey: String) {
        for button in MappableControllerButton.allCases {
            let old = target.assignment(for: button, scopeKey: scopeKey)
            let new = source.assignment(for: button, scopeKey: scopeKey)
            guard old != new else { continue }
            let change = Change(
                scopeKey: scopeKey,
                label: button.badge,
                old: old.map { Self.title(of: $0) },
                new: new.map { Self.title(of: $0) }
            )
            if shared.contains(button) {
                result.setAssignment(new, for: button, scopeKey: scopeKey)
                changes.append(change)
            } else if missing.contains(button), new != nil {
                notCopied.append(change)
            }
        }
        copyMacros(scopeKey: scopeKey)
    }

    private mutating func copyMacros(scopeKey: String) {
        let old = target.customMacros.filter { $0.scopeKey == scopeKey }
        let new = source.customMacros.filter { $0.scopeKey == scopeKey }
        let copied = new.filter { $0.uses(only: shared) }
        let skipped = new.filter { !$0.uses(only: shared) }
        let kept = old.filter { macro in
            // One that cannot be copied leaves the target's version of it, such as each of Infuse's own combos.
            !macro.uses(only: shared)
                || (skipped.contains { $0.id == macro.id } && !copied.contains { $0.hasSameKeys(as: macro) })
        }

        result.customMacros.removeAll { macro in macro.scopeKey == scopeKey && !kept.contains(macro) }
        for var macro in copied {
            if result.customMacros.contains(where: { $0.id == macro.id }) {
                macro.id = old.first { $0.hasSameKeys(as: macro) }?.id ?? UUID()
            }
            result.customMacros.append(macro)
        }

        func change(_ macro: ControllerMacro, old: ControllerMacro?, new: ControllerMacro?) -> Change {
            Change(scopeKey: scopeKey, label: macro.comboLabel, old: old.map { Self.title(of: $0) }, new: new.map { Self.title(of: $0) })
        }
        let lost = old.filter { macro in !kept.contains(macro) && !copied.contains { $0.doesTheSame(as: macro) } }
        changes += lost.map { macro in change(macro, old: macro, new: copied.first { $0.hasSameKeys(as: macro) }) }
        changes += copied
            .filter { macro in !old.contains { $0.doesTheSame(as: macro) } && !lost.contains { $0.hasSameKeys(as: macro) } }
            .map { change($0, old: nil, new: $0) }
        notCopied += skipped
            .filter { macro in !old.contains { $0.doesTheSame(as: macro) } }
            .map { change($0, old: nil, new: $0) }
    }

    /// An app can turn off a button that does something in the Hub.
    private static func title(of action: SystemControlAction) -> String {
        action == .none ? tr("Disabled", "Desactivado") : action.displayName
    }

    private static func title(of macro: ControllerMacro) -> String {
        macro.action.displayName + (macro.requiresHold ? tr(" (hold 0.5 s)", " (mantener 0,5 s)") : "")
    }
}

private extension ControllerProfile {
    /// What this controller itself sets. `nil`: nothing or, in an app, the same as in the Hub.
    func assignment(for button: MappableControllerButton, scopeKey: String) -> SystemControlAction? {
        guard scopeKey == ControllerBindingScope.globalKey else { return perAppBindings[scopeKey]?[button.rawValue] }
        return buttonBindings[button.rawValue].flatMap { $0 == .none ? nil : $0 }
    }

    mutating func setAssignment(_ action: SystemControlAction?, for button: MappableControllerButton, scopeKey: String) {
        guard scopeKey != ControllerBindingScope.globalKey else {
            buttonBindings[button.rawValue] = action
            return
        }
        var overrides = perAppBindings[scopeKey] ?? [:]
        overrides[button.rawValue] = action
        perAppBindings[scopeKey] = overrides.isEmpty ? nil : overrides
    }
}

private extension ControllerMacro {
    /// Every controller has a D-pad.
    func uses(only buttons: Set<MappableControllerButton>) -> Bool {
        keys.allSatisfy { key in key.mappableButton.map(buttons.contains) ?? true }
    }

    func hasSameKeys(as other: ControllerMacro) -> Bool { Set(keys) == Set(other.keys) }

    func doesTheSame(as other: ControllerMacro) -> Bool {
        hasSameKeys(as: other) && action == other.action && requiresHold == other.requiresHold
    }
}
