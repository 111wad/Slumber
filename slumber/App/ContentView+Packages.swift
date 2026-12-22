import AppKit
import SwiftUI

/// Packages: focus, installs and removals.
extension ContentView {
    func movePackagesFocus(_ direction: GamepadDirection) {
        let rows = PackagesFocusItem.rows(hiddenHubIDs: hiddenHubItems.map(\.id))
        let next: PackagesFocusItem
        if let index = rows.firstIndex(of: packagesFocusedItem) {
            switch direction {
            case .up: next = rows[max(index - 1, 0)]
            case .down: next = rows[min(index + 1, rows.count - 1)]
            case .left, .right: return
            }
        } else {
            // The focused app is back on the Hub, so its row is gone.
            next = .addCustomApp
        }

        if next != packagesFocusedItem {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                packagesFocusedItem = next
            }
        }
    }

    func activateFocusedPackage() {
        switch packagesFocusedItem {
        case .checkUpdates:
            Task { await packageManager.checkForUpdates() }
        case .scanSupportedApps:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                launcher.refreshInstalledApps()
                packageManager.presentDetectionModal(trigger: .manual)
            }
        case .youtubePackage:
            Task { await packageManager.preparePackage(.youtubeTV) }
        case .addCustomApp:
            packageManager.addCustomAppWithPanel()
        case .hiddenHubApp(let id):
            if let item = hiddenHubItems.first(where: { $0.id == id }) { restoreToHub(item) }
        default:
            guard let packageID = packagesFocusedItem.packageID else { return }
            Task { await packageManager.preparePackage(packageID) }
        }
    }

    func removeFocusedPackage() {
        if packageManager.canCancelDownload {
            packageManager.cancelDownload()
        } else if let packageID = packagesFocusedItem.packageID {
            packageManager.prepareRemoval(packageID)
        }
    }

    /// Moves between the two options of the removal window. The second one only exists when there is data to delete.
    func chooseRemoval(deletingData: Bool) {
        guard let confirmation = packageManager.pendingConfirmation, case .uninstall = confirmation.installKind,
              !deletingData || !PackageDataLocations.existing(for: confirmation.packageID).isEmpty else { return }
        packageManager.removalDeletesData = deletingData
    }
}
