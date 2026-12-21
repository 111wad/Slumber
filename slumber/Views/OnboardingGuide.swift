import AppKit
import GameController
import SwiftUI

// MARK: - Steps

/// The steps of the quick start guide, in the order they are shown.
///
/// The guide is modular: to add a step (theme, packs…), add a case here, list its focusable items in `actions`,
/// and give it a header and a body in `OnboardingGuideView.stepBody(_:)`. Nothing else has to change.
enum OnboardingStep: Int, CaseIterable, Identifiable, Sendable {
    case language
    case homeButton
    case accessibility
    case apps

    var id: Int { rawValue }

    var shortTitle: String {
        switch self {
        case .language: tr("Language", "Idioma")
        case .homeButton: tr("\(buttonName(.home)) button", "Botón \(buttonName(.home))")
        case .accessibility: tr("Accessibility", "Accesibilidad")
        case .apps: "Apps"
        }
    }

    var systemImage: String {
        switch self {
        case .language: "globe"
        case .homeButton: "house.circle.fill"
        case .accessibility: "hand.raised.fill"
        case .apps: "square.grid.2x2.fill"
        }
    }

    var title: String {
        switch self {
        case .language: tr("Welcome to Slumber", "Bienvenido a Slumber")
        case .homeButton: tr("Your Controller's \(buttonName(.home)) Button", "El botón \(buttonName(.home)) del mando")
        case .accessibility: tr("Accessibility Permission", "Permiso de Accesibilidad")
        case .apps: tr("Your Apps", "Tus apps")
        }
    }

    var subtitle: String {
        switch self {
        case .language:
            tr(
                "Four quick steps to get your Mac ready for the couch. First, choose your language.",
                "Cuatro pasos rápidos para dejar tu Mac lista para el sofá. Primero, elige tu idioma."
            )
        case .homeButton:
            tr(
                "Make \(buttonName(.home)) bring you back to Slumber from anywhere (also from Steam, even when it is minimized) instead of opening Apple's Games app.",
                "Haz que \(buttonName(.home)) te traiga a Slumber desde cualquier sitio (también desde Steam, aunque esté minimizado) en vez de abrir la app Juegos de Apple."
            )
        case .accessibility:
            tr(
                "Slumber needs it to put apps in full screen and to control Infuse and other apps with your controller.",
                "Slumber lo necesita para poner apps a pantalla completa y controlar Infuse y otras apps con el mando."
            )
        case .apps:
            tr(
                "Nothing comes preinstalled. Next you will see what Slumber found on your Mac, and you can install the rest with one button.",
                "No viene nada instalado. Ahora verás lo que Slumber ha encontrado en tu Mac y podrás instalar el resto con un botón."
            )
        }
    }

    /// Focusable items of the step, top to bottom. The last one moves the guide forward.
    var actions: [OnboardingAction] {
        switch self {
        case .language: AppLanguage.allCases.map(OnboardingAction.language) + [.next]
        case .homeButton: [.homeButtonOpensSlumber, .homeButtonInsideApps, .next]
        case .accessibility: [.grantAccessibility, .next]
        case .apps: [.chooseApps]
        }
    }
}

enum OnboardingAction: Equatable, Sendable {
    case language(AppLanguage)
    case homeButtonOpensSlumber
    case homeButtonInsideApps
    case grantAccessibility
    case next
    case chooseApps
}

/// What macOS does when Home is pressed outside apps that use it (System Settings → Game Controllers).
enum HomeButtonSystemStatus: Equatable, Sendable {
    case opensSlumber
    case opensAnotherApp
    case off
    case needsController
    case unknown
}

/// Whether the app in front can use Home (Slumber, Steam) or macOS always takes it.
enum HomeButtonInAppStatus: Equatable, Sendable {
    case appsDecide
    case alwaysSystem
    case alwaysApps
    case needsController
    case unknown
}

// MARK: - Controller

/// State and navigation of the quick start guide (controller, keyboard, and mouse).
@MainActor
@Observable
final class OnboardingGuideController {
    private(set) var isPresented = false
    private(set) var step: OnboardingStep = .language
    var focusedIndex = 0
    private(set) var homeSystemStatus: HomeButtonSystemStatus = .unknown
    private(set) var homeInAppStatus: HomeButtonInAppStatus = .unknown

    @ObservationIgnored var currentLanguage: (() -> AppLanguage)?
    @ObservationIgnored var onSelectLanguage: ((AppLanguage) -> Void)?
    @ObservationIgnored var isAccessibilityGranted: (() -> Bool)?
    @ObservationIgnored var onRequestAccessibility: (() -> Void)?
    /// Called when the guide closes: `true` when the user finished it (show the app picker), `false` when skipped.
    @ObservationIgnored var onClose: ((_ finished: Bool) -> Void)?

    @ObservationIgnored private var homeButtonSettings: GCControllerHomeButtonSettingsManager?
    @ObservationIgnored private var homeButtonSettingsTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private static let gameControllerSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Game-Controller-Settings.extension")

    var steps: [OnboardingStep] { OnboardingStep.allCases }
    var stepIndex: Int { steps.firstIndex(of: step) ?? 0 }
    var actions: [OnboardingAction] { step.actions }
    var isFirstStep: Bool { stepIndex == 0 }

    var isHomeButtonReady: Bool {
        homeSystemStatus == .opensSlumber && (homeInAppStatus == .appsDecide || homeInAppStatus == .alwaysApps)
    }

    func isFocused(_ action: OnboardingAction) -> Bool {
        actions.indices.contains(focusedIndex) && actions[focusedIndex] == action
    }

    func focus(_ action: OnboardingAction) {
        if let index = actions.firstIndex(of: action) {
            focusedIndex = index
        }
    }

    func present() {
        refreshHomeButtonStatus()
        step = steps.first ?? .language
        focusedIndex = defaultFocusIndex(for: step)
        isPresented = true
        startObserving()
    }

    func close(finished: Bool) {
        guard isPresented else { return }
        isPresented = false
        stopObserving()
        onClose?(finished)
    }

    // MARK: Navigation

    func handle(_ action: GamepadAction) {
        switch action {
        case .up, .left:
            moveFocus(by: -1)
        case .down, .right:
            moveFocus(by: 1)
        case .confirm:
            activateFocused()
        case .back, .leftShoulder:
            goBack()
        case .rightShoulder:
            goForward()
        default:
            break
        }
    }

    func moveFocus(by delta: Int) {
        focusedIndex = min(max(0, focusedIndex + delta), max(0, actions.count - 1))
    }

    func activateFocused() {
        guard actions.indices.contains(focusedIndex) else { return }
        activate(actions[focusedIndex])
    }

    func activate(_ action: OnboardingAction) {
        focus(action)
        switch action {
        case .language(let language):
            onSelectLanguage?(language)
            focus(.next)
        case .homeButtonOpensSlumber:
            openHomeButtonSettings(for: .customizeSystemAction)
        case .homeButtonInsideApps:
            openHomeButtonSettings(for: .customizeInAppAction)
        case .grantAccessibility:
            if isAccessibilityGranted?() == true {
                focus(.next)
            } else {
                onRequestAccessibility?()
            }
        case .next:
            goForward()
        case .chooseApps:
            close(finished: true)
        }
    }

    func goForward() {
        let index = stepIndex
        guard index + 1 < steps.count else {
            close(finished: true)
            return
        }
        show(steps[index + 1])
    }

    func goBack() {
        let index = stepIndex
        guard index > 0 else { return }
        show(steps[index - 1])
    }

    private func show(_ newStep: OnboardingStep) {
        if newStep == .homeButton {
            refreshHomeButtonStatus()
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
            step = newStep
            focusedIndex = defaultFocusIndex(for: newStep)
        }
    }

    /// Focuses what is still pending in a step, or Continue when it is already done.
    private func defaultFocusIndex(for step: OnboardingStep) -> Int {
        let actions = step.actions
        let preferred: OnboardingAction = switch step {
        case .language: .language(currentLanguage?() ?? .english)
        case .homeButton: homeSystemStatus == .opensSlumber ? .next : .homeButtonOpensSlumber
        case .accessibility: isAccessibilityGranted?() == true ? .next : .grantAccessibility
        case .apps: .chooseApps
        }
        return actions.firstIndex(of: preferred) ?? 0
    }

    // MARK: Home Button Settings (macOS 27)

    /// Reads the Home button settings. macOS only answers while a controller is connected.
    func refreshHomeButtonStatus() {
        guard !GCController.controllers().isEmpty else {
            homeSystemStatus = .needsController
            homeInAppStatus = .needsController
            return
        }
        let settings = homeButtonSettingsManager()

        do {
            homeSystemStatus = switch try settings.controllerHomeButtonSystemAction.action {
            case .openCurrentApplication: .opensSlumber
            case .other: .opensAnotherApp
            case .disabled: .off
            case .unavailable: .unknown
            @unknown default: .unknown
            }
        } catch {
            homeSystemStatus = .unknown
        }

        do {
            homeInAppStatus = switch try settings.controllerHomeButtonInAppAction.action {
            case .defer: .appsDecide
            case .systemDefault: .alwaysSystem
            case .disabled: .alwaysApps
            case .unavailable: .unknown
            @unknown default: .unknown
            }
        } catch {
            homeInAppStatus = .unknown
        }
    }

    /// Opens the exact Game Controllers screen in System Settings (or the Game Controllers pane without a controller).
    private func openHomeButtonSettings(for activity: GCControllerHomeButtonSettingsManager.SettingsCustomizationActivity) {
        if !GCController.controllers().isEmpty {
            do {
                try homeButtonSettingsManager().openControllerHomeButtonSettings(for: activity)
                return
            } catch {
                // Fall back to the Game Controllers pane below.
            }
        }
        if let url = Self.gameControllerSettingsURL {
            NSWorkspace.shared.open(url)
        }
    }

    private func homeButtonSettingsManager() -> GCControllerHomeButtonSettingsManager {
        if let homeButtonSettings {
            return homeButtonSettings
        }
        let settings = GCControllerHomeButtonSettingsManager()
        homeButtonSettings = settings
        homeButtonSettingsTask = Task { @MainActor [weak self, settings] in
            for await _ in settings.settingsUpdates {
                guard let self, !Task.isCancelled else { return }
                self.refreshHomeButtonStatus()
            }
        }
        return settings
    }

    private func startObserving() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        let refresh: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshHomeButtonStatus()
            }
        }
        observers = [
            center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main, using: refresh),
            center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main, using: refresh),
            center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main, using: refresh),
        ]
    }

    private func stopObserving() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        homeButtonSettingsTask?.cancel()
        homeButtonSettingsTask = nil
        homeButtonSettings = nil
    }
}

// MARK: - View

/// Quick start guide shown the first time Slumber opens (and from Settings → Quick Start Guide).
/// Fully usable with a controller, the keyboard, and the mouse.
struct OnboardingGuideView: View {
    let guide: OnboardingGuideController
    let theme: SlumberTheme
    let language: AppLanguage
    let isAccessibilityGranted: Bool

    private let goodColor = Color(hex: 0x4ADE80)
    private let warningColor = Color(hex: 0xFBBF24)
    private let badColor = Color(hex: 0xF87171)

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black.opacity(0.72)
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 20) {
                    stepTracker
                    header

                    stepBody(guide.step)
                        .id(guide.step)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .offset(x: 18)),
                            removal: .opacity
                        ))

                    footer
                }
                .padding(28)
                .frame(width: min(760, max(560, proxy.size.width - 80)))
                .slumberMacOSPanelSurface(theme: theme, cornerRadius: 26)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Chrome

    private var stepTracker: some View {
        HStack(spacing: 8) {
            ForEach(Array(guide.steps.enumerated()), id: \.element) { index, step in
                let isCurrent = step == guide.step
                let isDone = index < guide.stepIndex
                HStack(spacing: 6) {
                    Image(systemName: isDone ? "checkmark" : step.systemImage)
                        .font(.system(size: 10.5, weight: .bold))
                    Text(step.shortTitle)
                        .font(.system(size: 11.5, weight: .semibold, design: theme.bodyDesign))
                        .lineLimit(1)
                }
                .foregroundStyle(isCurrent ? theme.activeBadgeForeground : (isDone ? theme.textPrimary : theme.textMuted))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .slumberMacOSPillSurface(theme: theme, isEmphasized: isCurrent)

                if index < guide.steps.count - 1 {
                    Capsule()
                        .fill(isDone ? theme.accentPrimary.opacity(0.7) : theme.borderSubtle)
                        .frame(width: 14, height: 2)
                }
            }
            Spacer(minLength: 0)
            Text(tr("Step \(guide.stepIndex + 1) of \(guide.steps.count)", "Paso \(guide.stepIndex + 1) de \(guide.steps.count)"))
                .font(.system(size: 11.5, weight: .medium, design: theme.bodyDesign))
                .foregroundStyle(theme.textMuted)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            if guide.step == .language {
                Image("SlumberLogo")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(Color.white.opacity(theme.isLight ? 0.55 : 0.22), lineWidth: 1)
                    )
            } else {
                Image(systemName: guide.step.systemImage)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(theme.activeBadgeForeground)
                    .frame(width: 48, height: 48)
                    .background(
                        LinearGradient(
                            colors: [theme.accentPrimary, theme.accentSecondary],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                    )
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(guide.step.title)
                    .font(.system(size: 24, weight: .bold, design: theme.bodyDesign))
                    .foregroundStyle(theme.textPrimary)
                Text(guide.step.subtitle)
                    .font(.system(size: 13.5, weight: .medium, design: theme.bodyDesign))
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Button {
                    guide.close(finished: false)
                } label: {
                    Text(tr("Skip guide", "Saltar guía"))
                        .font(.system(size: 12.5, weight: .semibold, design: theme.bodyDesign))
                        .foregroundStyle(theme.textMuted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.plain)

                Spacer()

                if !guide.isFirstStep {
                    Button {
                        guide.goBack()
                    } label: {
                        Text(tr("Back", "Atrás"))
                            .font(.system(size: 13.5, weight: .bold, design: theme.bodyDesign))
                            .foregroundStyle(theme.textPrimary)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .slumberMacOSPillSurface(theme: theme)
                    }
                    .buttonStyle(.plain)
                }

                primaryButton
            }

            HStack(spacing: 18) {
                ConsoleKeycapHint(key: "↑↓", label: tr("Choose", "Elegir"), theme: theme)
                ConsoleKeycapHint(button: .a, label: tr("Select", "Seleccionar"), theme: theme, emphasized: true)
                if !guide.isFirstStep {
                    ConsoleKeycapHint(button: .b, label: tr("Back", "Atrás"), theme: theme)
                }
                ConsoleKeycapHint(
                    [.compactButton(.lb), .text("/"), .compactButton(.rb)],
                    label: tr("Previous / next step", "Paso anterior / siguiente"),
                    theme: theme
                )
                Spacer()
            }
        }
    }

    @ViewBuilder
    private var primaryButton: some View {
        let action: OnboardingAction = guide.step == .apps ? .chooseApps : .next
        let title = guide.step == .apps
            ? tr("Choose My Apps", "Elegir mis apps")
            : tr("Continue", "Continuar")
        let isFocused = guide.isFocused(action)
        Button {
            guide.activate(action)
        } label: {
            HStack(spacing: 7) {
                Text(title)
                Image(systemName: "arrow.right")
                    .font(.system(size: 12, weight: .bold))
            }
            .font(.system(size: 13.5, weight: .bold, design: theme.bodyDesign))
            .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(isFocused ? theme.activeBadgeBackground : theme.accentPrimary.opacity(0.22), in: Capsule())
            .overlay(
                Capsule().strokeBorder(isFocused ? theme.borderElevated : theme.accentPrimary.opacity(0.6), lineWidth: isFocused ? 1.5 : 1)
            )
            .scaleEffect(isFocused ? 1.03 : 1)
            .animation(.easeOut(duration: 0.16), value: isFocused)
        }
        .buttonStyle(.plain)
        .onHover { if $0 { guide.focus(action) } }
    }

    // MARK: Steps

    @ViewBuilder
    private func stepBody(_ step: OnboardingStep) -> some View {
        switch step {
        case .language: languageBody
        case .homeButton: homeButtonBody
        case .accessibility: accessibilityBody
        case .apps: appsBody
        }
    }

    private var languageBody: some View {
        HStack(spacing: 14) {
            ForEach(AppLanguage.allCases) { option in
                let isSelected = option == language
                let isFocused = guide.isFocused(.language(option))
                let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
                Button {
                    guide.activate(.language(option))
                } label: {
                    HStack(spacing: 12) {
                        Text(option.shortBadge)
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                            .frame(width: 40, height: 40)
                            .slumberMacOSIconBadge(theme: theme, size: 40, cornerRadius: 11, isFocused: isFocused)
                        Text(option.displayName)
                            .font(.system(size: 17, weight: .semibold, design: theme.bodyDesign))
                            .foregroundStyle(theme.textPrimary)
                        Spacer(minLength: 4)
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(isSelected ? goodColor : theme.textMuted)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
                    .slumberMacOSCardSurface(theme: theme, cornerRadius: 18, isFocused: isFocused)
                    .scaleEffect(isFocused ? 1.015 : 1)
                    .animation(.easeOut(duration: 0.16), value: isFocused)
                    .contentShape(shape)
                }
                .buttonStyle(.plain)
                .onHover { if $0 { guide.focus(.language(option)) } }
            }
        }
    }

    private var homeButtonBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            actionRow(
                action: .homeButtonOpensSlumber,
                icon: "arrow.uturn.backward.circle.fill",
                title: tr("\(buttonName(.home)) opens Slumber", "\(buttonName(.home)) abre Slumber"),
                detail: homeSystemDetail,
                status: homeSystemCheck,
                buttonTitle: homeSystemStatus == .opensSlumber ? tr("Change", "Cambiar") : tr("Choose Slumber", "Elegir Slumber")
            )
            actionRow(
                action: .homeButtonInsideApps,
                icon: "gamecontroller.fill",
                title: tr("Apps can use \(buttonName(.home))", "Las apps pueden usar \(buttonName(.home))"),
                detail: homeInAppDetail,
                status: homeInAppCheck,
                buttonTitle: tr("Change", "Cambiar")
            )

            noteText(
                guide.homeSystemStatus == .needsController
                    ? tr(
                        "macOS only shows these settings while a controller is connected. Connect it and this step updates by itself.",
                        "macOS solo muestra estos ajustes con un mando conectado. Conéctalo y este paso se actualiza solo."
                    )
                    : tr(
                        "In System Settings → Game Controllers, pick Slumber as the app for the \(buttonName(.home)) button and let apps use it. Then come back: this step updates by itself.",
                        "En Ajustes del Sistema → Mandos de juego, elige Slumber como app del botón \(buttonName(.home)) y deja que las apps lo usen. Luego vuelve: este paso se actualiza solo."
                    )
            )
        }
    }

    private var accessibilityBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            actionRow(
                action: .grantAccessibility,
                icon: isAccessibilityGranted ? "checkmark.shield.fill" : "hand.raised.fill",
                title: tr("Allow Slumber in Accessibility", "Permitir Slumber en Accesibilidad"),
                detail: isAccessibilityGranted
                    ? tr("Granted · full screen, \(buttonName(.view)) + \(buttonName(.y)), and Infuse controls are ready.", "Concedido · pantalla completa, \(buttonName(.view)) + \(buttonName(.y)) y el mando en Infuse listos.")
                    : tr("System Settings → Privacy & Security → Accessibility → turn on Slumber.", "Ajustes del Sistema → Privacidad y seguridad → Accesibilidad → activa Slumber."),
                status: isAccessibilityGranted ? .good : .bad,
                buttonTitle: isAccessibilityGranted ? tr("Granted", "Concedido") : tr("Open Settings", "Abrir Ajustes")
            )

            noteText(tr(
                "If Slumber is not in the list, press + and add it from Applications (when running from Xcode, Finder opens with the app selected so you can drag it in).",
                "Si Slumber no sale en la lista, pulsa + y añádelo desde Aplicaciones (si lo ejecutas desde Xcode, Finder se abre con la app seleccionada para arrastrarla)."
            ))
        }
    }

    private var appsBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            let groups: [(icon: String, name: String)] = [
                ("play.rectangle.fill", "YouTube"),
                ("waveform", "Spotify"),
                ("film.stack", "Infuse"),
                ("tv.and.mediabox", "Plex HTPC"),
                ("gamecontroller.fill", "Steam"),
            ]
            HStack(spacing: 10) {
                ForEach(groups, id: \.name) { group in
                    HStack(spacing: 7) {
                        Image(systemName: group.icon)
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(theme.accentPrimary)
                        Text(group.name)
                            .font(.system(size: 13, weight: .semibold, design: theme.bodyDesign))
                            .foregroundStyle(theme.textPrimary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .slumberMacOSPillSurface(theme: theme)
                }
            }

            noteText(tr(
                "Nothing is installed without your permission. You can open this guide again from Settings → Quick Start Guide.",
                "No se instala nada sin tu permiso. Puedes volver a abrir esta guía desde Ajustes → Guía rápida."
            ))
        }
    }

    // MARK: Rows

    private enum CheckState {
        case good
        case partial
        case bad
        case unknown
    }

    private func actionRow(
        action: OnboardingAction,
        icon: String,
        title: String,
        detail: String,
        status: CheckState,
        buttonTitle: String
    ) -> some View {
        let isFocused = guide.isFocused(action)
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let (statusIcon, statusColor): (String, Color) = switch status {
        case .good: ("checkmark.circle.fill", goodColor)
        case .partial: ("exclamationmark.circle.fill", warningColor)
        case .bad: ("xmark.circle.fill", badColor)
        case .unknown: ("questionmark.circle.fill", theme.textMuted)
        }

        return Button {
            guide.activate(action)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                    .slumberMacOSIconBadge(theme: theme, size: 40, cornerRadius: 11, isFocused: isFocused)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 15.5, weight: .semibold, design: theme.bodyDesign))
                            .foregroundStyle(theme.textPrimary)
                        Image(systemName: statusIcon)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(statusColor)
                    }
                    Text(detail)
                        .font(.system(size: 12.5, weight: .medium, design: theme.bodyDesign))
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Text(buttonTitle)
                    .font(.system(size: 12, weight: .semibold, design: theme.bodyDesign))
                    .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .slumberMacOSPillSurface(theme: theme, isEmphasized: isFocused)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .slumberMacOSCardSurface(theme: theme, cornerRadius: 18, isFocused: isFocused)
            .scaleEffect(isFocused ? 1.008 : 1)
            .animation(.easeOut(duration: 0.16), value: isFocused)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { if $0 { guide.focus(action) } }
    }

    private func noteText(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.textMuted)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 12, weight: .medium, design: theme.bodyDesign))
                .foregroundStyle(theme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }

    // MARK: Home Button Status Texts

    private var homeSystemStatus: HomeButtonSystemStatus { guide.homeSystemStatus }

    private var homeSystemCheck: CheckState {
        switch homeSystemStatus {
        case .opensSlumber: .good
        case .off: .partial
        case .opensAnotherApp: .bad
        case .needsController, .unknown: .unknown
        }
    }

    private var homeSystemDetail: String {
        switch homeSystemStatus {
        case .opensSlumber:
            tr("Done · it opens Slumber from any app, even when Slumber is closed.", "Listo · abre Slumber desde cualquier app, incluso con Slumber cerrado.")
        case .opensAnotherApp:
            tr("It opens another app (such as Games). Choose Slumber instead.", "Abre otra app (como Juegos). Elige Slumber en su lugar.")
        case .off:
            tr("Off · Slumber only catches it while it is open. Choose Slumber to make it work everywhere.", "Desactivado · Slumber solo lo recibe mientras está abierto. Elige Slumber para que funcione en todas partes.")
        case .needsController:
            tr("Connect a controller to check this setting.", "Conecta un mando para comprobar este ajuste.")
        case .unknown:
            tr("macOS did not report this setting. Open it to check.", "macOS no ha informado de este ajuste. Ábrelo para comprobarlo.")
        }
    }

    private var homeInAppCheck: CheckState {
        switch guide.homeInAppStatus {
        case .appsDecide, .alwaysApps: .good
        case .alwaysSystem: .partial
        case .needsController, .unknown: .unknown
        }
    }

    private var homeInAppDetail: String {
        switch guide.homeInAppStatus {
        case .appsDecide:
            tr("Done · Slumber (and Steam, if it asks for it) can use it while in front.", "Listo · Slumber (y Steam, si lo pide) pueden usarlo mientras están delante.")
        case .alwaysApps:
            tr("Done · the app in front always gets it.", "Listo · la app que está delante siempre lo recibe.")
        case .alwaysSystem:
            tr("macOS always takes it, so Slumber's own \(buttonName(.home)) shortcuts will not work. Let apps use it.", "macOS siempre se lo queda, así que los atajos de \(buttonName(.home)) de Slumber no funcionarán. Deja que las apps lo usen.")
        case .needsController:
            tr("Connect a controller to check this setting.", "Conecta un mando para comprobar este ajuste.")
        case .unknown:
            tr("macOS did not report this setting. Open it to check.", "macOS no ha informado de este ajuste. Ábrelo para comprobarlo.")
        }
    }
}
