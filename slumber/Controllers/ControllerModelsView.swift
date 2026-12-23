import SwiftUI

/// State and navigation of the 3D models panel: which ones to download, their colors, and deleting them.
@MainActor
@Observable
final class ControllerModelsController {
    let store: ControllerModelStore
    private(set) var isPresented = false
    /// The models, and then the download button.
    private(set) var focusedRow = 0
    /// The model in the preview: the last one with the focus.
    private(set) var previewedIndex = 0
    /// Marked to download.
    private(set) var markedIDs: Set<String> = []
    /// The user has to confirm it.
    private(set) var modelToDelete: ControllerModelManifest?
    private(set) var isDeleteFocused = false
    private(set) var deletionError: String?

    init(store: ControllerModelStore? = nil) {
        self.store = store ?? .shared
    }

    var buttonRow: Int { store.catalog.count }
    var previewed: ControllerModelManifest? { store.catalog.indices.contains(previewedIndex) ? store.catalog[previewedIndex] : nil }
    private var focused: ControllerModelManifest? { store.catalog.indices.contains(focusedRow) ? store.catalog[focusedRow] : nil }
    var markedSize: Int { store.catalog.filter { markedIDs.contains($0.id) }.reduce(0) { $0 + $1.size } }

    func open() {
        store.refresh()
        markedIDs = []
        modelToDelete = nil
        deletionError = nil
        focus(0)
        isPresented = true
    }

    /// Downloads go on.
    func close() {
        isPresented = false
        modelToDelete = nil
    }

    func handle(_ action: GamepadAction) {
        if modelToDelete != nil {
            switch action {
            case .left: isDeleteFocused = false
            case .right: isDeleteFocused = true
            case .confirm: isDeleteFocused ? confirmDeletion() : cancelDeletion()
            case .back, .menu: cancelDeletion()
            default: break
            }
            return
        }
        switch action {
        case .up: focus(focusedRow - 1)
        case .down: focus(focusedRow + 1)
        case .left: changeColor(by: -1)
        case .right: changeColor(by: 1)
        case .confirm: activate(row: focusedRow)
        case .secondary: if let focused { askToDelete(focused) }
        case .back, .menu: close()
        default: break
        }
    }

    func focus(_ row: Int) {
        focusedRow = min(max(row, 0), buttonRow)
        if focused != nil { previewedIndex = focusedRow }
    }

    /// A model that is not here gets marked, and one that is changes color.
    func activate(row: Int) {
        focus(row)
        guard let focused else { return pressButton() }
        if store.isAvailable(focused) {
            changeColor(by: 1)
        } else if !store.isDownloading {
            markedIDs.formSymmetricDifference([focused.id])
        }
    }

    private func changeColor(by step: Int) {
        guard let focused, store.isAvailable(focused) else { return }
        store.changeColor(of: focused, by: step)
    }

    private func pressButton() {
        if store.isDownloading {
            store.cancelDownloads()
        } else {
            store.download(markedIDs)
            markedIDs = []
        }
    }

    // MARK: Deleting

    func askToDelete(_ manifest: ControllerModelManifest) {
        guard store.isDownloaded(manifest) else { return }
        deletionError = nil
        isDeleteFocused = false
        modelToDelete = manifest
    }

    func focusDelete(_ isFocused: Bool) { isDeleteFocused = isFocused }

    func cancelDeletion() { modelToDelete = nil }

    func confirmDeletion() {
        guard let modelToDelete else { return }
        do {
            try store.delete(modelToDelete)
        } catch {
            deletionError = error.localizedDescription
        }
        self.modelToDelete = nil
    }
}

struct ControllerModelsView: View {
    let models: ControllerModelsController
    let theme: SlumberTheme

    private var store: ControllerModelStore { models.store }

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .onTapGesture { models.close() }

            VStack(alignment: .leading, spacing: 16) {
                if let manifest = models.modelToDelete {
                    deletion(of: manifest)
                } else {
                    list
                }
            }
            .padding(24)
            .frame(width: models.modelToDelete == nil ? 900 : 500)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 24)
        }
    }

    private func header(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.accentPrimary)
                .slumberMacOSIconBadge(theme: theme, size: 42, cornerRadius: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(theme.textPrimary)
                Text(subtitle)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: List

    @ViewBuilder
    private var list: some View {
        header(
            icon: "rotate.3d",
            title: tr("3D Controller Models", "Modelos 3D de mandos"),
            subtitle: tr(
                "Optional. Without its model, a controller shows up as the Xbox One.",
                "Opcionales. Sin su modelo, un mando se ve como el de Xbox One."
            )
        )

        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(spacing: 2) {
                    ForEach(Array(store.catalog.enumerated()), id: \.element.id) { index, manifest in
                        row(index, manifest)
                    }
                }
                if let error = models.deletionError {
                    Text(tr("It could not be deleted: \(error)", "No se ha podido borrar: \(error)"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                actionButton(
                    buttonTitle,
                    isFocused: models.focusedRow == models.buttonRow,
                    action: { models.activate(row: models.buttonRow) },
                    onHover: { models.focus(models.buttonRow) }
                )
                .opacity(store.isDownloading || !models.markedIDs.isEmpty ? 1 : 0.5)
                Text(tr(
                    "On this Mac: \(ControllerModelStore.sizeText(store.downloadedSize)) · Downloaded from Slumber's GitHub",
                    "En este Mac: \(ControllerModelStore.sizeText(store.downloadedSize)) · Se descargan del GitHub de Slumber"
                ))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(theme.textMuted)
            }
            .frame(width: 470)

            preview
        }

        HStack(spacing: 16) {
            ConsoleKeycapHint(key: "↑↓", label: tr("Move", "Moverse"), theme: theme)
            ConsoleKeycapHint(button: .a, label: tr("Choose", "Elegir"), theme: theme, emphasized: true)
            ConsoleKeycapHint(key: "← →", label: tr("Color", "Color"), theme: theme)
            ConsoleKeycapHint([.button(.x), .text("/ ⌫")], label: tr("Delete", "Borrar"), theme: theme)
            ConsoleKeycapHint([.button(.b), .text("/ Esc")], label: tr("Close", "Cerrar"), theme: theme)
        }
    }

    private var buttonTitle: String {
        if store.isDownloading { return tr("Cancel download", "Cancelar descarga") }
        if !models.markedIDs.isEmpty {
            let size = ControllerModelStore.sizeText(models.markedSize)
            return tr("Download \(models.markedIDs.count) · \(size)", "Descargar \(models.markedIDs.count) · \(size)")
        }
        return store.downloadedIDs.count == store.downloadable.count
            ? tr("Everything is downloaded", "Todo está descargado")
            : tr("Mark the ones you want to download", "Marca los que quieras descargar")
    }

    private func row(_ index: Int, _ manifest: ControllerModelManifest) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon(of: manifest))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(theme.accentPrimary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(manifest.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                Text(status(of: manifest))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.textMuted)
                    .lineLimit(2)
                if case .running(let progress) = store.downloads[manifest.id] {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .tint(theme.accentPrimary)
                }
            }
            Spacer(minLength: 8)
            if store.isAvailable(manifest) {
                swatches(of: manifest, row: index)
                // The one that comes with the app keeps the space, so that the colors line up.
                Button { models.askToDelete(manifest) } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.textSecondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Delete", "Borrar"))
                .opacity(store.isIncluded(manifest) ? 0 : 1)
                .disabled(store.isIncluded(manifest))
                .accessibilityHidden(store.isIncluded(manifest))
            } else {
                Text(ControllerModelStore.sizeText(manifest.size))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .slumberMacOSGroupedRow(theme: theme, isFocused: models.focusedRow == index)
        .onTapGesture { models.activate(row: index) }
        .onHover { if $0 { models.focus(index) } }
    }

    private func icon(of manifest: ControllerModelManifest) -> String {
        if store.isAvailable(manifest) { return "checkmark.circle.fill" }
        switch store.downloads[manifest.id] {
        case .waiting: return "clock"
        case .running: return "arrow.down.circle"
        case .failed where !models.markedIDs.contains(manifest.id): return "exclamationmark.triangle.fill"
        case .failed, nil: return models.markedIDs.contains(manifest.id) ? "checkmark.square.fill" : "square"
        }
    }

    private func status(of manifest: ControllerModelManifest) -> String {
        if store.isAvailable(manifest) {
            let color = store.color(of: manifest).map { tr($0.name.en, $0.name.es) }
            let origin = store.isIncluded(manifest) ? tr("Included with Slumber", "Incluido en Slumber") : ControllerModelStore.sizeText(manifest.size)
            return [origin, color].compactMap { $0 }.joined(separator: " · ")
        }
        return switch store.downloads[manifest.id] {
        case .waiting: tr("Waiting", "En espera")
        case .running(let progress): tr("Downloading · \(Int(progress * 100))%", "Descargando · \(Int(progress * 100)) %")
        case .failed(let reason): tr("Not downloaded: \(reason)", "No se ha descargado: \(reason)")
        case nil: "\(manifest.author) · \(manifest.license)"
        }
    }

    private func swatches(of manifest: ControllerModelManifest, row: Int) -> some View {
        let current = store.color(of: manifest)
        return HStack(spacing: 3) {
            ForEach(manifest.colors) { color in
                Button {
                    models.focus(row)
                    store.setColor(color.id, of: manifest)
                } label: {
                    Circle()
                        .fill(Color(nsColor: NSColor(hex: color.swatch) ?? .gray))
                        .overlay(Circle().strokeBorder(theme.textMuted.opacity(0.6), lineWidth: 1))
                        .frame(width: 15, height: 15)
                        .padding(3)
                        .overlay(Circle().strokeBorder(theme.accentPrimary, lineWidth: 2).opacity(color == current ? 1 : 0))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr(color.name.en, color.name.es))
            }
        }
    }

    // MARK: Preview

    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(theme.backgroundBase.opacity(0.55))
            if let manifest = models.previewed, store.isAvailable(manifest) {
                Gamepad3DSceneView(
                    snapshot: GamepadSnapshot(),
                    theme: theme,
                    cameraPreset: .front,
                    subject: Gamepad3DSubject(manifest),
                    onAutoFocusLabelChanged: { _ in }
                )
                .allowsHitTesting(false)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "gamecontroller")
                        .font(.system(size: 44, weight: .light))
                    Text(tr("Download it to see it here", "Descárgalo para verlo aquí"))
                        .font(.system(size: 12.5, weight: .medium))
                }
                .foregroundStyle(theme.textMuted)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 290)
    }

    // MARK: Deleting

    @ViewBuilder
    private func deletion(of manifest: ControllerModelManifest) -> some View {
        let size = ControllerModelStore.sizeText(manifest.size)
        header(
            icon: "trash.fill",
            title: tr("Delete the \(manifest.name) model?", "¿Borrar el modelo de \(manifest.name)?"),
            subtitle: tr("It frees up \(size). You can download it again.", "Libera \(size). Puedes volver a descargarlo.")
        )
        HStack(spacing: 10) {
            actionButton(tr("Cancel", "Cancelar"), isFocused: !models.isDeleteFocused, action: models.cancelDeletion) { models.focusDelete(false) }
            actionButton(tr("Delete", "Borrar"), isFocused: models.isDeleteFocused, action: models.confirmDeletion) { models.focusDelete(true) }
        }
        HStack(spacing: 16) {
            ConsoleKeycapHint(key: "← →", label: tr("Move", "Moverse"), theme: theme)
            ConsoleKeycapHint(button: .a, label: tr("Choose", "Elegir"), theme: theme, emphasized: true)
            ConsoleKeycapHint([.button(.b), .text("/ Esc")], label: tr("Cancel", "Cancelar"), theme: theme)
        }
    }

    private func actionButton(
        _ title: String,
        isFocused: Bool,
        action: @escaping () -> Void,
        onHover: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(isFocused ? theme.activeBadgeBackground : theme.surfacePill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { onHover() } }
    }
}
