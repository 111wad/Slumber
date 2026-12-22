import Foundation

/// A connected controller: its settings and what it is holding. Each one has its own, so pressing one never cuts off the other.
@MainActor
final class ControllerSession {
    let id: String
    var name = ""
    /// Its device in macOS's HID registry, where its battery, extra buttons and gyro come from.
    var hardware: ControllerHardware?
    var profile = ControllerProfile.fallbackProfile

    /// What GameController reports, and the extra buttons that only arrive through HID.
    var input = GamepadSnapshot()
    var extras = HIDExtraButtonsState()
    var snapshot: GamepadSnapshot { input.adding(extras) }

    var direction: GamepadDirection?
    var directionRepeatTask: Task<Void, Never>?
    var repeatingButton: MappableControllerButton?
    var bindingRepeatTask: Task<Void, Never>?
    var holdingMacroID: UUID?
    var macroHoldTask: Task<Void, Never>?
    var repeatingMacroID: UUID?
    var macroRepeatTask: Task<Void, Never>?
    var confirmHoldTask: Task<Void, Never>?
    var confirmLongPressFired = false
    /// `true` only while an `A` press that started in the Hub is held. A release confirms only if its press was armed,
    /// so a press handled elsewhere (guide, modal, App Options) cannot confirm a second time on release.
    var isConfirmHoldArmed = false

    init(id: String) {
        self.id = id
    }

    /// Releases everything it was holding.
    func reset() {
        cancelConfirmHold()
        cancelDirectionRepeat()
        cancelBindingRepeat()
        input = GamepadSnapshot()
        extras = HIDExtraButtonsState()
    }

    func cancelDirectionRepeat() {
        directionRepeatTask?.cancel()
        directionRepeatTask = nil
        direction = nil
    }

    func cancelBindingRepeat() {
        bindingRepeatTask?.cancel()
        bindingRepeatTask = nil
        repeatingButton = nil
        cancelMacroHold()
        cancelMacroRepeat()
    }

    func cancelMacroHold() {
        macroHoldTask?.cancel()
        macroHoldTask = nil
        holdingMacroID = nil
    }

    func cancelMacroRepeat() {
        macroRepeatTask?.cancel()
        macroRepeatTask = nil
        repeatingMacroID = nil
    }

    func cancelConfirmHold() {
        confirmHoldTask?.cancel()
        confirmHoldTask = nil
        isConfirmHoldArmed = false
    }
}

extension GamepadSnapshot {
    func adding(_ extras: HIDExtraButtonsState) -> GamepadSnapshot {
        var result = self
        result.buttonL4 = buttonL4 || extras.l4
        result.buttonR4 = buttonR4 || extras.r4
        result.buttonPL = buttonPL || extras.pl
        result.buttonPR = buttonPR || extras.pr
        result.buttonShare = buttonShare || extras.share
        result.buttonHome = buttonHome || extras.home
        return result
    }

    /// Two controllers as one: every button pressed on either, and the stick pushed further.
    func combined(with other: GamepadSnapshot) -> GamepadSnapshot {
        var result = self
        if hypot(other.leftX, other.leftY) > hypot(leftX, leftY) { (result.leftX, result.leftY) = (other.leftX, other.leftY) }
        if hypot(other.rightX, other.rightY) > hypot(rightX, rightY) { (result.rightX, result.rightY) = (other.rightX, other.rightY) }
        result.leftTrigger = max(leftTrigger, other.leftTrigger)
        result.rightTrigger = max(rightTrigger, other.rightTrigger)
        for button in Self.buttons where other[keyPath: button] { result[keyPath: button] = true }
        return result
    }

    private static let buttons: [WritableKeyPath<GamepadSnapshot, Bool>] = [
        \.dpadUp, \.dpadDown, \.dpadLeft, \.dpadRight, \.buttonA, \.buttonB, \.buttonX, \.buttonY, \.leftShoulder, \.rightShoulder,
        \.leftStickClick, \.rightStickClick, \.buttonMenu, \.buttonOptions, \.buttonHome, \.buttonShare, \.buttonProfile,
        \.buttonL4, \.buttonR4, \.buttonPL, \.buttonPR, \.buttonTouchpad,
    ]
}
