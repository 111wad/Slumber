import SwiftUI

/// Offers the 3D model of a controller the first time its settings are opened with it. Only once per controller, whatever the answer:
/// later, it is in Settings.
@MainActor
@Observable
final class ControllerModelSuggestionController {
    let store: ControllerModelStore
    private(set) var manifest: ControllerModelManifest?
    private(set) var controllerName = ""
    /// Its model, when what is offered is a similar one.
    private(set) var controllerWithoutModel: String?
    /// The first button is the one that downloads.
    private(set) var isDownloadFocused = true

    @ObservationIgnored private let defaults: UserDefaults
    private static let askedKey = "slumber.controllerModelSuggestions"

    init(store: ControllerModelStore? = nil, defaults: UserDefaults = .standard) {
        self.store = store ?? .shared
        self.defaults = defaults
    }

    /// It closes by itself when the model arrives.
    var isPresented: Bool { manifest.map { !store.isDownloaded($0) } ?? false }

    var download: ControllerModelStore.Download? { manifest.flatMap { store.downloads[$0.id] } }
    var isDownloading: Bool {
        switch download {
        case .waiting, .running: true
        case .failed, nil: false
        }
    }

    /// Does nothing if there is no model for it, it is already here, or it was offered before.
    func suggest(for controller: ConnectedGamepadInfo?) {
        guard let controller, controller.identity.recognition != .pending, !store.isDownloading else { return }
        // What the viewer would show: it depends on Button Layout and on the buttons the controller has.
        let subject = Gamepad3DSubject(model: controller.identity.model, buttons: controller.identity.buttons)
        guard let subject, let manifest = store.manifest(for: subject.name, with: subject.extraButtons),
              !store.isDownloaded(manifest) else { return }
        let question = "\(controller.profileID)/\(manifest.id)"
        let asked = defaults.stringArray(forKey: Self.askedKey) ?? []
        guard !asked.contains(question) else { return }
        defaults.set(asked + [question], forKey: Self.askedKey)
        controllerName = controller.name
        controllerWithoutModel = manifest.stands(for: subject.name) ? nil : subject.name
        isDownloadFocused = true
        self.manifest = manifest
    }

    /// A download that already started goes on.
    func close() {
        manifest = nil
    }

    func handle(_ action: GamepadAction) {
        switch action {
        case .left: focusDownload(true)
        case .right: focusDownload(false)
        case .confirm: isDownloadFocused && !isDownloading ? startDownload() : close()
        case .back, .menu: close()
        default: break
        }
    }

    func focusDownload(_ isFocused: Bool) { isDownloadFocused = isFocused }

    func startDownload() {
        guard let manifest else { return }
        store.download([manifest.id])
    }
}

struct ControllerModelSuggestionView: View {
    let suggestion: ControllerModelSuggestionController
    let theme: SlumberTheme

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .onTapGesture { suggestion.close() }

            if let manifest = suggestion.manifest {
                VStack(alignment: .leading, spacing: 16) {
                    header(manifest)
                    status(manifest)
                    buttons(manifest)
                    HStack(spacing: 16) {
                        if !suggestion.isDownloading {
                            ConsoleKeycapHint(key: "← →", label: tr("Move", "Moverse"), theme: theme)
                        }
                        ConsoleKeycapHint(button: .a, label: tr("Choose", "Elegir"), theme: theme, emphasized: true)
                        ConsoleKeycapHint([.button(.b), .text("/ Esc")], label: tr("Close", "Cerrar"), theme: theme)
                    }
                }
                .padding(24)
                .frame(width: 560)
                .slumberMacOSPanelSurface(theme: theme, cornerRadius: 24)
            }
        }
    }

    private func header(_ manifest: ControllerModelManifest) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.accentPrimary)
                .slumberMacOSIconBadge(theme: theme, size: 42, cornerRadius: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("New controller: \(suggestion.controllerName)", "Mando nuevo: \(suggestion.controllerName)"))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                Text(offer(manifest))
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
    }

    private func offer(_ manifest: ControllerModelManifest) -> String {
        let size = ControllerModelStore.sizeText(manifest.size)
        if let controller = suggestion.controllerWithoutModel {
            return tr(
                "The \(controller) has no 3D model yet. The \(manifest.name) is similar · \(size)",
                "\(controller) aún no tiene modelo 3D. El de \(manifest.name) se parece · \(size)"
            )
        }
        return tr("There is a 3D model of the \(manifest.name) · \(size)", "Hay un modelo 3D de \(manifest.name) · \(size)")
    }

    @ViewBuilder
    private func status(_ manifest: ControllerModelManifest) -> some View {
        switch suggestion.download {
        case .running(let progress):
            ProgressView(value: progress)
                .progressViewStyle(.linear)
                .tint(theme.accentPrimary)
        case .waiting:
            ProgressView(value: 0)
                .progressViewStyle(.linear)
        case .failed(let reason):
            note(tr("Not downloaded: \(reason)", "No se ha descargado: \(reason)"))
        case nil:
            note(tr(
                "Without it, you will see the generic controller. You can download it later, or change its color, in Settings › 3D Controller Models.",
                "Sin él verás el mando genérico. Puedes descargarlo más tarde, o cambiarle el color, en Ajustes › Modelos 3D de mandos."
            ))
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func buttons(_ manifest: ControllerModelManifest) -> some View {
        if suggestion.isDownloading {
            actionButton(tr("Continue while it downloads", "Seguir mientras se descarga"), isFocused: true, action: suggestion.close)
        } else {
            HStack(spacing: 10) {
                actionButton(
                    suggestion.download == nil ? tr("Download", "Descargar") : tr("Try again", "Reintentar"),
                    isFocused: suggestion.isDownloadFocused,
                    action: suggestion.startDownload
                )
                .onHover { if $0 { suggestion.focusDownload(true) } }
                actionButton(tr("Use the generic one", "Usar el genérico"), isFocused: !suggestion.isDownloadFocused, action: suggestion.close)
                    .onHover { if $0 { suggestion.focusDownload(false) } }
            }
        }
    }

    private func actionButton(_ title: String, isFocused: Bool, action: @escaping () -> Void) -> some View {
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
    }
}
