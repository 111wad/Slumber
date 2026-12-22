import AppKit
import SwiftUI

/// Moving between screens, and toasts.
extension ContentView {
    func openSettings() {
        appOptionsItem = nil
        controllerDetails.close()
        controllerCopy.close()
        controllerModels.close()
        modelSuggestion.close()
        settingsFocusedItem = SettingsFocusItem.paletteItem(for: settings.selectedPalette)
        withAnimation(.easeInOut(duration: 0.24)) {
            route = .settings
        }
    }

    func openControllerSettings(returnToSettings: Bool) {
        appOptionsItem = nil
        mapperPickerButton = nil
        isMapperCapturingButton = false
        if case .gamepadRadar = route {} else {
            // It opens with the settings of the controller in use.
            profileStore.editedProfileID = profileStore.activeProfileID
            mapperFocusedArea = .buttons
        }
        withAnimation(.easeInOut(duration: 0.24)) {
            route = .controllerSettings(returnToSettings: returnToSettings)
            modelSuggestion.suggest(for: gamepadManager.activeController)
        }
    }

    /// The panel of 3D models, over Settings.
    func openControllerModels() {
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) { controllerModels.open() }
    }

    func openPackages(initialFocus: PackagesFocusItem) {
        appOptionsItem = nil
        packagesFocusedItem = initialFocus
        withAnimation(.easeInOut(duration: 0.24)) {
            route = .packages
        }
    }

    func openRadar(returnToSettings: Bool) {
        appOptionsItem = nil
        withAnimation(.easeInOut(duration: 0.24)) {
            route = .gamepadRadar(returnToSettings: returnToSettings)
        }
    }

    func returnToHub() {
        appOptionsItem = nil
        isQuitButtonFocused = false
        hideQuickMenuPanel()
        controllerDetails.close()
        controllerCopy.close()
        controllerModels.close()
        modelSuggestion.close()
        mapperPickerButton = nil
        isMapperCapturingButton = false
        packageManager.cancelPendingInstall()
        withAnimation(.easeInOut(duration: 0.24)) {
            route = .hub
        }
        isRootFocused = true
    }

    func requestQuitSlumber() {
        appOptionsItem = nil
        controllerDetails.close()
        controllerCopy.close()
        controllerModels.close()
        modelSuggestion.close()
        quitConfirmSelectedQuit = false
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
            isShowingQuitConfirmation = true
        }
    }

    func quickSwitchPalette() {
        withAnimation(.easeInOut(duration: 0.32)) {
            settings.togglePalette()
        }
        showToast(tr("Active theme: \(settings.selectedPalette.displayName)", "Tema activo: \(settings.selectedPalette.displayName)"))
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            toastMessage = message
        }
        toastTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(3400))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                toastMessage = nil
            }
        }
    }
}
