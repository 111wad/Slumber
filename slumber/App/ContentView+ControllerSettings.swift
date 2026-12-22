import AppKit
import SwiftUI

/// Controller button map: focus and the action picker.
extension ContentView {
    func moveControllerSettingsFocus(_ direction: GamepadDirection) {
        if let pickerBtn = mapperPickerButton {
            handleMapperPickerAction(direction.action, for: pickerBtn)
            return
        }
        guard mapperFocusedArea == .buttons else {
            moveControllerSettingsStrip(direction)
            return
        }

        let leftCol: [MappableControllerButton] = [.lb, .lt, .l4, .l3, .pl]
        let centerRow: [MappableControllerButton] = [.view, .home, .menu, .square]
        let rightCol: [MappableControllerButton] = [.rb, .rt, .r4, .y, .x, .b, .a, .r3, .pr]

        var next = mapperFocusedButton
        if let i = leftCol.firstIndex(of: mapperFocusedButton) {
            switch direction {
            case .up: if i > 0 { next = leftCol[i - 1] } else { mapperFocusedArea = .scopes }
            case .down: if i + 1 < leftCol.count { next = leftCol[i + 1] }
            case .right: next = (i < 2) ? .view : rightCol[min(i, rightCol.count - 1)]
            case .left: break
            }
        } else if let i = centerRow.firstIndex(of: mapperFocusedButton) {
            switch direction {
            case .left: next = (i > 0) ? centerRow[i - 1] : .lb
            case .right: next = (i + 1 < centerRow.count) ? centerRow[i + 1] : .rb
            case .down: next = (i < 2) ? .l3 : .r3
            case .up: mapperFocusedArea = .scopes
            }
        } else if let i = rightCol.firstIndex(of: mapperFocusedButton) {
            switch direction {
            case .up: if i > 0 { next = rightCol[i - 1] } else { mapperFocusedArea = .scopes }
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

    /// The two rows above the buttons: ← → chooses the controller or the app being edited.
    private func moveControllerSettingsStrip(_ direction: GamepadDirection) {
        func neighbor(of current: String, in ids: [String]) -> String? {
            guard let index = ids.firstIndex(of: current) else { return ids.first }
            return ids[max(0, min(ids.count - 1, index + (direction == .left ? -1 : 1)))]
        }

        withAnimation(.easeOut(duration: 0.14)) {
            switch (direction, mapperFocusedArea) {
            case (.up, _):
                if !gamepadManager.connectedControllers.isEmpty { mapperFocusedArea = .controllers }
            case (.down, .controllers):
                mapperFocusedArea = .scopes
            case (.down, _):
                mapperFocusedArea = .buttons
            case (_, .controllers):
                let connected = gamepadManager.connectedControllers.map(\.profileID)
                if let id = neighbor(of: profileStore.editedProfile.id, in: connected) { profileStore.editedProfileID = id }
            default:
                let scopes = ControllerBindingScope.allScopes(customApps: packageManager.customApps).map(\.key)
                if let key = neighbor(of: mapperScopeKey, in: scopes) { mapperScopeKey = key }
            }
        }
    }

    func activateFocusedControllerSetting(returnToSettings: Bool) {
        if let pickerBtn = mapperPickerButton {
            handleMapperPickerAction(.confirm, for: pickerBtn)
            return
        }
        switch mapperFocusedArea {
        case .controllers:
            if let controller = gamepadManager.connectedControllers.first(where: { $0.profileID == profileStore.editedProfile.id }) {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) { controllerDetails.open(controller) }
            }
            return
        case .scopes:
            mapperFocusedArea = .buttons
            return
        case .buttons:
            break
        }
        let resolved = profileStore.editedProfile.resolvedAction(for: mapperFocusedButton, scopeKey: mapperScopeKey)
        if mapperScopeKey != ControllerBindingScope.globalKey && resolved.isInherited {
            mapperPickerSelection = .inheritGlobal
        } else {
            mapperPickerSelection = .action(resolved.action)
        }
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
            mapperPickerButton = mapperFocusedButton
        }
    }

    /// Copies settings between two controllers, starting with the controller and the app on screen.
    func openControllerCopy() {
        guard profileStore.savedControllers.count > 1, !controllerCopy.isPresented else { return }
        isMapperCapturingButton = false
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
            controllerCopy.open(scopeKey: mapperScopeKey, scopes: ControllerBindingScope.allScopes(customApps: packageManager.customApps))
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
