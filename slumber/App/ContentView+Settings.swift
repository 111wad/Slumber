import AppKit
import SwiftUI

/// Settings: focus and what each row does.
extension ContentView {
    func moveSettingsFocus(_ direction: GamepadDirection) {
        let next: SettingsFocusItem
        switch (settingsFocusedItem, direction) {
        case (.palette(let palette), _):
            next = settingsItem(nextTo: palette, direction)
        case (.installUpdate, .left), (.installUpdate, .right):
            // The update can disappear while its row is focused.
            next = updateService.availableRelease != nil ? .installUpdate : .checkForUpdatesNow
        case (_, .left), (_, .right):
            changeFocusedSetting(direction)
            return
        case (.cycleLanguage, .up):
            next = .cycleLanguage
        case (.cycleLanguage, .down):
            next = .paletteItem(for: settings.selectedPalette)
        case (let row, _):
            // The focused row always counts, even if it just stopped being shown.
            let rows = SettingsFocusItem.rowsBelowThemes(
                hasCustomFolder: settings.customPackageInstallDirectoryPath != nil || row == .resetInstallDirectory,
                hasUpdate: updateService.availableRelease != nil || row == .installUpdate
            )
            let index = rows.firstIndex(of: row) ?? 0
            if direction == .down {
                next = rows[min(index + 1, rows.count - 1)]
            } else {
                next = index > 0 ? rows[index - 1] : .palette(SlumberPalette.allCases.last ?? settings.selectedPalette)
            }
        }

        if next != settingsFocusedItem {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settingsFocusedItem = next
            }
        }
    }

    /// Theme grid: left and right run through every theme, up and down keep the column.
    private func settingsItem(nextTo palette: SlumberPalette, _ direction: GamepadDirection) -> SettingsFocusItem {
        let all = SlumberPalette.allCases
        let cols = SettingsView.paletteColumnCount
        guard let idx = all.firstIndex(of: palette) else { return .palette(.carbonSalvia) }
        switch direction {
        case .left:
            return idx > 0 ? .palette(all[idx - 1]) : .palette(palette)
        case .right:
            return idx + 1 < all.count ? .palette(all[idx + 1]) : .palette(palette)
        case .up:
            return idx - cols >= 0 ? .palette(all[idx - cols]) : .cycleLanguage
        case .down:
            if idx + cols < all.count {
                return .palette(all[idx + cols])
            }
            let lastRowStart = ((all.count - 1) / cols) * cols
            if idx < lastRowStart {
                return .palette(all[all.count - 1])
            }
            return .toggleAnimatedBackdrops
        }
    }

    /// Left and right on a row with a value change it, like A does. Slumber Screen also goes backwards.
    private func changeFocusedSetting(_ direction: GamepadDirection) {
        switch settingsFocusedItem {
        case .cycleSlumberScreen:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.cyclePreferredScreen(forward: direction == .right)
            }
        case .cycleLanguage, .toggleAnimatedBackdrops, .cycleDisplayMode, .toggleScreenMirroring,
             .toggleLaunchFullScreen, .cycleControllerLayout, .toggleNotifications, .cycleUpdateFrequency:
            activateFocusedSetting()
        default:
            break
        }
    }

    func activateFocusedSetting() {
        switch settingsFocusedItem {
        case .cycleLanguage:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.appLanguage = settings.appLanguage.next
                displayModeManager.refreshDisplayState()
            }
        case .palette(let palette):
            withAnimation(.easeInOut(duration: 0.35)) {
                settings.selectedPalette = palette
            }
        case .toggleAnimatedBackdrops:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.animatedBackdropsEnabled.toggle()
            }
        case .cycleDisplayMode:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.displayModePreference = settings.displayModePreference.next
            }
        case .cycleSlumberScreen:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.cyclePreferredScreen()
            }
        case .toggleScreenMirroring:
            showToast(displayModeManager.toggleMirroring())
        case .toggleLaunchFullScreen:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.launchInFullScreen.toggle()
            }
        case .toggleFullScreenNow:
            windowController.toggleFullScreen()
        case .requestAccessibility:
            accessibilityControl.requestAccessibilityPermission()
        case .openControllerSettings:
            openControllerSettings(returnToSettings: true)
        case .cycleControllerLayout:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.controllerLayout = settings.controllerLayout.next
            }
        case .openControllerModels:
            openControllerModels()
        case .restartControllerDetection:
            Task {
                let restarted = await gamepadManager.restartControllerDetection()
                showToast(
                    restarted
                        ? tr("Controller detection restarted.", "Detección del mando reiniciada.")
                        : tr("Controller input is currently paused.", "La escucha del mando está pausada ahora mismo.")
                )
            }
        case .toggleNotifications:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.notificationsEnabled.toggle()
            }
        case .chooseInstallDirectory:
            if let result = packageManager.chooseInstallDirectoryWithPanel() {
                if result.accepted {
                    settings.customPackageInstallDirectoryPath = result.selectedPath
                }
                showToast(result.message)
            }
        case .resetInstallDirectory:
            settings.customPackageInstallDirectoryPath = nil
            settingsFocusedItem = .chooseInstallDirectory
            showToast(tr("Installation folder reset to /Applications.", "Carpeta de instalación restablecida a /Applications."))
        case .exportManualJSON:
            if let message = profileStore.exportJSONWithSavePanel(
                settings: settings,
                customApps: packageManager.customApps
            ) {
                showToast(message)
            }
        case .importManualJSON:
            if let message = profileStore.importJSONWithOpenPanel(
                into: settings,
                packageManager: packageManager
            ) {
                showToast(message)
            }
        case .cycleUpdateFrequency:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.updateCheckFrequency = settings.updateCheckFrequency.next
            }
        case .checkForUpdatesNow:
            Task { await updateService.checkForUpdates(userInitiated: true) }
        case .installUpdate:
            if updateService.availableRelease != nil {
                Task { await updateService.installAvailableUpdate() }
            } else {
                settingsFocusedItem = .checkForUpdatesNow
            }
        case .credit(let id):
            if let project = CreditedProject.all.first(where: { $0.id == id }) { NSWorkspace.shared.open(project.url) }
        }
    }
}
