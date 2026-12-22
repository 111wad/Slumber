import AppKit
import SwiftUI

/// Controller button map: focus and the action picker.
extension ContentView {
    func moveControllerSettingsFocus(_ direction: GamepadDirection) {
        if let pickerBtn = mapperPickerButton {
            handleMapperPickerAction(direction.action, for: pickerBtn)
            return
        }

        let leftCol: [MappableControllerButton] = [.lb, .lt, .l4, .l3, .pl]
        let centerRow: [MappableControllerButton] = [.view, .home, .menu, .square]
        let rightCol: [MappableControllerButton] = [.rb, .rt, .r4, .y, .x, .b, .a, .r3, .pr]

        var next = mapperFocusedButton
        if let i = leftCol.firstIndex(of: mapperFocusedButton) {
            switch direction {
            case .up: if i > 0 { next = leftCol[i - 1] }
            case .down: if i + 1 < leftCol.count { next = leftCol[i + 1] }
            case .right: next = (i < 2) ? .view : rightCol[min(i, rightCol.count - 1)]
            case .left: break
            }
        } else if let i = centerRow.firstIndex(of: mapperFocusedButton) {
            switch direction {
            case .left: next = (i > 0) ? centerRow[i - 1] : .lb
            case .right: next = (i + 1 < centerRow.count) ? centerRow[i + 1] : .rb
            case .down: next = (i < 2) ? .l3 : .r3
            case .up: break
            }
        } else if let i = rightCol.firstIndex(of: mapperFocusedButton) {
            switch direction {
            case .up: if i > 0 { next = rightCol[i - 1] }
            case .down: if i + 1 < rightCol.count { next = rightCol[i + 1] }
            case .left: next = (i < 2) ? .square : leftCol[min(i, leftCol.count - 1)]
            case .right: break
            }
        }

        if next != mapperFocusedButton {
            withAnimation(.easeOut(duration: 0.14)) {
                mapperFocusedButton = next
            }
        }
    }

    func activateFocusedControllerSetting(returnToSettings: Bool) {
        if let pickerBtn = mapperPickerButton {
            handleMapperPickerAction(.confirm, for: pickerBtn)
            return
        }
        let resolved = profileStore.activeProfile.resolvedAction(for: mapperFocusedButton, scopeKey: mapperScopeKey)
        if mapperScopeKey != ControllerBindingScope.globalKey && resolved.isInherited {
            mapperPickerSelection = .inheritGlobal
        } else {
            mapperPickerSelection = .action(resolved.action)
        }
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
            mapperPickerButton = mapperFocusedButton
        }
    }

    func handleMapperPickerAction(_ action: GamepadAction, for button: MappableControllerButton) {
        let choices = ControllerPickerChoice.allChoices(scopeKey: mapperScopeKey)
        guard let idx = choices.firstIndex(of: mapperPickerSelection) else {
            mapperPickerSelection = choices.first ?? .action(.none)
            return
        }

        switch action {
        case .up:
            if idx > 0 { mapperPickerSelection = choices[idx - 1] }
        case .down:
            if idx + 1 < choices.count { mapperPickerSelection = choices[idx + 1] }
        case .confirm:
            switch mapperPickerSelection {
            case .inheritGlobal:
                profileStore.clearOverride(for: button, scopeKey: mapperScopeKey)
            case .action(let chosen):
                profileStore.setBinding(chosen, for: button, scopeKey: mapperScopeKey)
            }
            withAnimation(.easeOut(duration: 0.16)) {
                mapperPickerButton = nil
            }
        case .back, .menu:
            withAnimation(.easeOut(duration: 0.16)) {
                mapperPickerButton = nil
            }
        default:
            break
        }
    }
}
