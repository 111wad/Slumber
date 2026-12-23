import SwiftUI

enum ControllerPickerChoice: Equatable, Hashable, Sendable {
    case inheritGlobal
    case action(SystemControlAction)

    static func allChoices(scopeKey: String) -> [ControllerPickerChoice] {
        var list: [ControllerPickerChoice] = []
        if scopeKey != ControllerBindingScope.globalKey {
            list.append(.inheritGlobal)
        }
        list.append(.action(.none))
        for category in SystemControlCategory.categories(forScopeKey: scopeKey) {
            for action in SystemControlAction.actions(in: category) {
                list.append(.action(action))
            }
        }
        return list
    }
}

/// The parts of the controller editor that a controller or the arrow keys can move between, top to bottom.
enum ControllerSettingsArea: Sendable {
    case controllers, scopes, buttons
}

/// Visual controller editor inspired by Yuzu: the interactive 3D controller sits in the center with
/// all buttons arranged around it. Clicking any box (with a mouse or controller) or using
/// "Detect Button" highlights and focuses the button in 3D and opens the action dropdown.
struct ControllerSettingsView: View {
    @Bindable var settings: AppSettingsStore
    let gamepadManager: GamepadManager
    let profileStore: ControllerProfileStore
    let details: ControllerDetailsController
    let copy: ControllerCopyController
    let modelSuggestion: ControllerModelSuggestionController
    let customApps: [CustomHubApp]
    let toastMessage: String?

    @Binding var focusedArea: ControllerSettingsArea
    @Binding var selectedScopeKey: String
    @Binding var focusedButton: MappableControllerButton
    @Binding var pickerButton: MappableControllerButton?
    @Binding var pickerSelection: ControllerPickerChoice
    @Binding var isCapturingButton: Bool

    let backLabel: String
    let onOpenFullScreen3D: () -> Void
    let onCopySettings: () -> Void
    let onBack: () -> Void

    @State private var hoveredButton: MappableControllerButton?
    @State private var cameraPreset: Gamepad3DCameraPreset = .autoFocus
    @State private var autoFocusLabel: String?

    // State for the editor/custom macro creator
    @State private var isMacroEditorVisible: Bool = false
    @State private var editingMacroID: UUID?
    @State private var draftMacroKeys: [MacroTriggerKey] = []
    @State private var draftMacroAction: SystemControlAction = .openQuickMenu
    @State private var draftMacroRequiresHold: Bool = false
    @State private var isRecordingMacro: Bool = false
    @Environment(\.slumberTopSafeInset) private var topSafeInset

    private var theme: SlumberTheme { settings.theme }
    /// The settings on screen: the ones of the controller chosen in the first row.
    private var profile: ControllerProfile { profileStore.editedProfile }
    private var scopes: [ControllerBindingScope] { ControllerBindingScope.allScopes(customApps: customApps) }
    private var resetBindingsLabel: String {
        switch selectedScopeKey {
        case ControllerBindingScope.globalKey: tr("Reset Global", "Restablecer Global")
        case ControllerBindingScope.youtubeKey: tr("Reset YouTube", "Restablecer YouTube")
        case ControllerBindingScope.infuseKey: tr("Reset Infuse", "Restablecer Infuse")
        case ControllerBindingScope.plexHTPCKey: tr("Reset Plex HTPC", "Restablecer Plex HTPC")
        default: tr("Clear App", "Limpiar app")
        }
    }
    private var activeScope: ControllerBindingScope {
        scopes.first(where: { $0.key == selectedScopeKey }) ?? scopes[0]
    }
    private var highlightedButton: MappableControllerButton? {
        pickerButton ?? hoveredButton ?? (isCapturingButton || focusedArea != .buttons ? nil : focusedButton)
    }

    var body: some View {
        ZStack {
            // Fills the window. The backdrop is in `ContentView`.
            Color.clear

            VStack(spacing: 12) {
                topHeader
                controllerStrip
                scopeStrip
                fixedNavigationHintStrip
                yuzuCanvas
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                bottomControlsBar
            }
            .padding(.horizontal, 34)
            .padding(.top, max(20, topSafeInset + 8))
            .padding(.bottom, 18)

            if let button = pickerButton {
                actionDropdownOverlay(for: button)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            if isMacroEditorVisible {
                macroEditorOverlay
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            if details.isPresented {
                ControllerDetailsView(details: details, theme: theme)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            if copy.isPresented {
                ControllerCopyView(copy: copy, theme: theme)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            if modelSuggestion.isPresented {
                ControllerModelSuggestionView(suggestion: modelSuggestion, theme: theme)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            if let toastMessage {
                SlumberToast(message: toastMessage, theme: theme)
                    .padding(.bottom, 84)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onAppear {
            gamepadManager.refreshActiveBattery()
            if !scopes.contains(where: { $0.key == selectedScopeKey }) {
                selectedScopeKey = ControllerBindingScope.globalKey
            }
        }
        .onChange(of: gamepadManager.connectedControllers.map(\.profileID), initial: true) { _, connected in
            // The controller on screen was turned off: show the one in use.
            guard !connected.isEmpty, !connected.contains(profile.id) else { return }
            pickerButton = nil
            closeMacroEditor()
            profileStore.editedProfileID = profileStore.activeProfileID
        }
        .onChange(of: selectedScopeKey) { _, newScope in
            if !draftMacroAction.isAvailable(inScopeKey: newScope) {
                draftMacroAction = .openQuickMenu
            }
        }
        .onChange(of: isCapturingButton) { _, capturing in
            if capturing {
                isRecordingMacro = false
                gamepadManager.onCaptureMacroKeys = nil
                gamepadManager.onCapturePhysicalButton = { button in
                    openPicker(for: button)
                }
            } else {
                gamepadManager.onCapturePhysicalButton = nil
            }
        }
        .onChange(of: isRecordingMacro) { _, recording in
            if recording {
                isCapturingButton = false
                gamepadManager.onCapturePhysicalButton = nil
                draftMacroKeys = []
                gamepadManager.onCaptureMacroKeys = { pressed in
                    let ordered = MacroTriggerKey.allCases.filter { pressed.contains($0) }
                    // Holds the widest combo simultaneously (up to 3 buttons)
                    if ordered.count >= draftMacroKeys.count && ordered.count <= 3 {
                        draftMacroKeys = ordered
                    }
                }
            } else {
                gamepadManager.onCaptureMacroKeys = nil
            }
        }
        .onDisappear {
            isCapturingButton = false
            isRecordingMacro = false
            gamepadManager.onCapturePhysicalButton = nil
            gamepadManager.onCaptureMacroKeys = nil
        }
    }

    // MARK: - Header & Scope Selector

    private var topHeader: some View {
        HStack(spacing: 14) {
            Button(action: onBack) {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .bold))
                    Text(backLabel)
                        .font(.system(size: 13.5, weight: .semibold, design: .default))
                }
                .foregroundStyle(theme.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(theme.surfacePill, in: Capsule())
                .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Controller Settings", "Configuración de Mandos"))
                    .font(.system(size: 24, weight: .bold, design: .default))
                    .foregroundStyle(theme.textPrimary)

                Text(tr(
                    "Click any button or press \(buttonName(.a)) to assign an action · Choose Detect Button and press it on your controller",
                    "Haz clic en cualquier botón o pulsa \(buttonName(.a)) para elegir su acción · Puedes pulsar «Detectar botón» y tocarlo en el mando"
                ))
                    .font(.system(size: 12, weight: .medium, design: .default))
                    .foregroundStyle(theme.textSecondary)
            }

            Spacer()

            Button {
                isCapturingButton.toggle()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: isCapturingButton ? "dot.radiowaves.left.and.right" : "hand.tap.fill")
                        .font(.system(size: 12.5, weight: .bold))
                    Text(isCapturingButton ? tr("Press a button…", "Pulsa un botón…") : tr("Detect Button", "Detectar botón"))
                        .font(.system(size: 12.5, weight: .bold, design: .default))
                }
                .foregroundStyle(isCapturingButton ? theme.activeBadgeForeground : theme.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(isCapturingButton ? theme.activeBadgeBackground : theme.surfacePill, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(
                        isCapturingButton ? Color.clear : theme.accentPrimary.opacity(0.45),
                        lineWidth: 1.2
                    )
                )
            }
            .buttonStyle(.plain)

            Button(action: onOpenFullScreen3D) {
                HStack(spacing: 6) {
                    Image(systemName: "cube.transparent.fill")
                        .font(.system(size: 12.5, weight: .bold))
                    Text(tr("3D Viewer", "Visor 3D"))
                        .font(.system(size: 12.5, weight: .bold, design: .default))
                }
                .foregroundStyle(theme.textPrimary)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(theme.surfacePill, in: Capsule())
                .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    /// Which controller is being edited. Each one has its own settings.
    private var controllerStrip: some View {
        let controllers = gamepadManager.connectedControllers
        return HStack(spacing: 8) {
            stripTitle(tr("CONTROLLER:", "MANDO:"))

            if controllers.isEmpty {
                stripChip(isSelected: true, isFocused: focusedArea == .controllers, action: {}) {
                    Image(systemName: "gamecontroller")
                        .font(.system(size: 11.5, weight: .bold))
                    Text(tr("\(profile.displayName) (not connected)", "\(profile.displayName) (sin conectar)"))
                }
            }

            ForEach(controllers) { controller in
                let isSelected = controller.profileID == profile.id
                stripChip(isSelected: isSelected, isFocused: focusedArea == .controllers && isSelected) {
                    if isSelected { details.open(controller) } else { profileStore.editedProfileID = controller.profileID }
                } label: {
                    // On the chosen chip, only its text color can be read in every theme.
                    Circle()
                        .fill(isSelected ? theme.activeBadgeForeground : theme.connectedIndicator)
                        .opacity(controller.id == gamepadManager.activeControllerID ? 1 : 0.35)
                        .frame(width: 7, height: 7)
                    Text(controller.name)
                    if let battery = controller.battery {
                        Image(systemName: battery.symbolName)
                            .foregroundStyle(
                                isSelected ? theme.activeBadgeForeground : (battery.isLow ? theme.disconnectedIndicator : theme.accentPrimary)
                            )
                        Text("\(battery.percentage)%")
                            .monospacedDigit()
                    } else if controller.isWired {
                        Image(systemName: "cable.connector")
                    }
                    if [.model, .ambiguous].contains(controller.identity.recognition) {
                        Image(systemName: "questionmark.circle")
                    }
                }
            }

            if let selected = controllers.first(where: { $0.profileID == profile.id }) {
                Button { details.open(selected) } label: {
                    Label(tr("Name and details", "Nombre y detalles"), systemImage: "info.circle")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.textSecondary)
                }
                .buttonStyle(.plain)
                .padding(.leading, 4)
            }

            if canCopySettings {
                Button(action: onCopySettings) {
                    Label(tr("Copy settings", "Copiar ajustes"), systemImage: "doc.on.doc")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.textSecondary)
                }
                .buttonStyle(.plain)
                .padding(.leading, 4)
            }

            Spacer(minLength: 0)
        }
        .padding(2)
    }

    private var canCopySettings: Bool { profileStore.savedControllers.count > 1 }

    private var scopeStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    stripTitle("APP:")

                    ForEach(scopes) { scope in
                        let isSelected = scope.key == selectedScopeKey
                        let overrideCount = scope.isGlobal ? 0 : (profile.perAppBindings[scope.key]?.count ?? 0)
                        stripChip(isSelected: isSelected, isFocused: focusedArea == .scopes && isSelected) {
                            withAnimation(.easeOut(duration: 0.18)) {
                                selectedScopeKey = scope.key
                            }
                        } label: {
                            Image(systemName: scope.systemImage)
                                .font(.system(size: 11.5, weight: .bold))
                            Text(scope.displayName)
                            if overrideCount > 0 {
                                Text("\(overrideCount)")
                                    .font(.system(size: 10, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(isSelected ? theme.accentPrimary : theme.activeBadgeForeground)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(
                                        isSelected ? theme.activeBadgeForeground : theme.accentPrimary,
                                        in: Capsule()
                                    )
                            }
                        }
                        .id(scope.key)
                    }

                    Spacer(minLength: 12)

                    if !activeScope.isGlobal {
                        Text(tr("Dimmed buttons inherit Global settings", "Las casillas tenues heredan los ajustes Globales"))
                            .font(.system(size: 11.5, weight: .medium, design: .default))
                            .foregroundStyle(theme.textMuted)
                    }
                }
                .padding(2)
            }
            .onChange(of: selectedScopeKey) { _, scopeKey in
                withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo(scopeKey) }
            }
        }
    }

    private func stripTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .heavy, design: .default))
            .tracking(1.1)
            .foregroundStyle(theme.textMuted)
            .padding(.trailing, 2)
    }

    private func stripChip<Content: View>(
        isSelected: Bool,
        isFocused: Bool,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Content
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) { label() }
                .font(.system(size: 12, weight: .bold, design: .default))
                .lineLimit(1)
                .foregroundStyle(isSelected ? theme.activeBadgeForeground : theme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSelected ? theme.activeBadgeBackground : theme.surfacePanel, in: Capsule())
                .overlay(Capsule().strokeBorder(isSelected ? Color.clear : theme.borderSubtle, lineWidth: 1))
                .padding(3)
                .overlay(Capsule().strokeBorder(isFocused ? theme.accentPrimary : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }

    private var fixedNavigationHintStrip: some View {
        HStack(spacing: 10) {
            Text(tr("FIXED:", "FIJOS:"))
                .font(.system(size: 10, weight: .heavy, design: .default))
                .tracking(1.0)
                .foregroundStyle(theme.textMuted)

            fixedChip("D-pad / Left Stick", tr("Move", "Moverse"))
            fixedChip(buttonName(.a), tr("Confirm (in menus)", "Confirmar (en menús)"))
            fixedChip(buttonName(.b), selectedScopeKey == ControllerBindingScope.infuseKey ? tr("Escape / Back", "Escape / Atrás") : tr("Back (in menus)", "Atrás (en menús)"))
            if selectedScopeKey == ControllerBindingScope.infuseKey {
                fixedChip(buttonName(.r3), tr("Click", "Clic"))
            }
            fixedChip(tr("Right Stick", "Stick Der."), tr("Rescue pointer", "Puntero de rescate"))
            fixedChip(buttonName(.home), tr("Return to Hub", "Volver al Hub"))
            if selectedScopeKey != ControllerBindingScope.infuseKey {
                fixedChip(buttonName(.r3), tr("Full Screen", "Pantalla completa"))
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(theme.surfacePanel.opacity(0.68), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.borderSubtle.opacity(0.7), lineWidth: 1))
    }

    private func fixedChip(_ key: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            Text(key)
                .font(.system(size: 10, weight: .heavy, design: .default))
                .foregroundStyle(theme.accentPrimary)
            Text(label)
                .font(.system(size: 10, weight: .medium, design: .default))
                .foregroundStyle(theme.textSecondary)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(theme.backgroundBase.opacity(0.48), in: Capsule())
    }

    // MARK: - Yuzu-Style 3-Column Interactive Workspace

    private var yuzuCanvas: some View {
        HStack(spacing: 16) {
            // Left column: left shoulders, L3, PL, and View ↑↓ combos
            VStack(spacing: 12) {
                groupCard(tr("Left Shoulder Buttons", "Hombros izq.")) {
                    bindingBox(.lb)
                    bindingBox(.lt)
                    bindingBox(.l4)
                }

                groupCard(tr("Left Stick & Back Paddle", "Stick y trasera izq.")) {
                    bindingBox(.l3)
                    bindingBox(.pl)
                }

                if selectedScopeKey == ControllerBindingScope.infuseKey {
                    infuseTrackCombosCard
                } else {
                    macrosCard
                }

                Spacer(minLength: 0)
            }
            .frame(width: 242)

            // Center column: center buttons + live 3D controller
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    bindingBox(.view, compact: true)
                    bindingBox(.home, compact: true)
                    bindingBox(.menu, compact: true)
                    bindingBox(.square, compact: true)
                }

                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [theme.surfaceCardTop, theme.surfaceCardBottom],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .strokeBorder(
                                    isCapturingButton ? theme.accentPrimary : theme.borderSubtle,
                                    lineWidth: isCapturingButton ? 2 : 1
                                )
                        )

                    Gamepad3DLiveView(
                        manager: gamepadManager,
                        theme: theme,
                        cameraPreset: cameraPreset,
                        highlightedButton: highlightedButton,
                        subject: Gamepad3DSubject(
                            model: profile.device?.model ?? profile.modelName,
                            buttons: profile.device?.buttons ?? []
                        ),
                        onAutoFocusLabelChanged: { label in
                            autoFocusLabel = label
                        }
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

                    VStack {
                        HStack {
                            if isCapturingButton {
                                HStack(spacing: 6) {
                                    Image(systemName: "dot.radiowaves.left.and.right")
                                        .font(.system(size: 11.5, weight: .bold))
                                    Text(tr("Press any button on your controller…", "Pulsa cualquier botón en tu mando…"))
                                        .font(.system(size: 12, weight: .bold, design: .default))
                                }
                                .foregroundStyle(theme.activeBadgeForeground)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(theme.activeBadgeBackground, in: Capsule())
                            } else if let label = autoFocusLabel ?? highlightedButton?.displayName {
                                HStack(spacing: 6) {
                                    Image(systemName: "scope")
                                        .font(.system(size: 11, weight: .bold))
                                    Text(label)
                                        .font(.system(size: 11.5, weight: .bold, design: .default))
                                }
                                .foregroundStyle(theme.textPrimary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(theme.backgroundBase.opacity(0.76), in: Capsule())
                                .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
                            }

                            Spacer()

                            HStack(spacing: 5) {
                                ForEach(Gamepad3DCameraPreset.allCases) { preset in
                                    let selected = cameraPreset == preset
                                    Button {
                                        cameraPreset = preset
                                    } label: {
                                        Image(systemName: preset.systemImage)
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(selected ? theme.activeBadgeForeground : theme.textSecondary)
                                            .frame(width: 28, height: 26)
                                            .background(
                                                selected ? theme.activeBadgeBackground : theme.backgroundBase.opacity(0.72),
                                                in: Capsule()
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .help(preset.label)
                                }
                            }
                        }

                        Spacer()

                        ControllerTelemetryRow(manager: gamepadManager, theme: theme)
                    }
                    .padding(12)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // Right column: right shoulders, A/B/X/Y, R3, PR, and View ←→ combos
            VStack(spacing: 12) {
                groupCard(tr("Right Shoulder Buttons", "Hombros der.")) {
                    bindingBox(.rb)
                    bindingBox(.rt)
                    bindingBox(.r4)
                }

                groupCard(tr("Face Buttons", "Botones frontales")) {
                    SlumberGrid(columns: 2, spacing: 6, rowSpacing: 6) {
                        bindingBox(.y, compact: true)
                        bindingBox(.x, compact: true)
                        bindingBox(.b, compact: true)
                        bindingBox(.a, compact: true)
                    }
                }

                groupCard(tr("Right Stick & Back Paddle", "Stick y trasera der.")) {
                    bindingBox(.r3)
                    bindingBox(.pr)
                }

                Spacer(minLength: 0)
            }
            .frame(width: 242)
        }
    }

    // MARK: - Macros Card & Creator Modal

    private var macrosCard: some View {
        let scopeMacros = profile.customMacros.filter { $0.scopeKey == selectedScopeKey }
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(tr("Macros / Combos", "Macros / Combos"))
                    .font(.system(size: 10, weight: .heavy, design: .default))
                    .tracking(1.0)
                    .textCase(.uppercase)
                    .foregroundStyle(theme.textMuted)
                Spacer()
                Button {
                    openNewMacroEditor()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .heavy))
                        Text(tr("Add", "Añadir"))
                            .font(.system(size: 10.5, weight: .bold, design: .default))
                    }
                    .foregroundStyle(theme.activeBadgeForeground)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(theme.activeBadgeBackground, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            if scopeMacros.isEmpty {
                Text(tr("Create custom combos (e.g. \(buttonName(.lb)) + \(buttonName(.rb)) or \(buttonName(.lt)) + \(buttonName(.a))) with “+ Add”.", "Crea tus propios combos (ej. \(buttonName(.lb)) + \(buttonName(.rb)) o \(buttonName(.lt)) + \(buttonName(.a))) con «+ Añadir»."))
                    .font(.system(size: 10.5, weight: .medium, design: .default))
                    .foregroundStyle(theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 5) {
                        ForEach(scopeMacros) { macro in
                            HStack(spacing: 6) {
                                Button {
                                    openEditMacroEditor(macro)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 4) {
                                            Text(macro.comboLabel)
                                                .font(.system(size: 10.5, weight: .heavy, design: .default))
                                                .foregroundStyle(theme.textPrimary)
                                                .lineLimit(1)
                                            if macro.requiresHold {
                                                Text(tr("0.5s", "0,5s"))
                                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                                    .foregroundStyle(theme.accentPrimary)
                                                    .padding(.horizontal, 4)
                                                    .padding(.vertical, 1)
                                                    .background(theme.surfacePill, in: Capsule())
                                            }
                                        }
                                        Text(macro.action.shortLabel)
                                            .font(.system(size: 10, weight: .semibold, design: .default))
                                            .foregroundStyle(theme.accentPrimary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    profileStore.removeMacro(id: macro.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(theme.textMuted)
                                        .frame(width: 20, height: 20)
                                        .background(theme.surfacePill, in: Circle())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(theme.backgroundBase.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(theme.accentPrimary.opacity(0.3), lineWidth: 1)
                            )
                        }
                    }
                }
                .frame(maxHeight: 165)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .slumberMacOSCardSurface(theme: theme, cornerRadius: 16, fill: theme.surfacePanel)
    }

    private var infuseTrackCombosCard: some View {
        let scopeMacros = profile.customMacros.filter { $0.scopeKey == selectedScopeKey }
        let otherMacros = scopeMacros.filter { !InfuseTrackComboSlot.isSlotMacro($0) }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(tr("Infuse Shortcuts", "Atajos de Infuse"))
                    .font(.system(size: 10, weight: .heavy, design: .default))
                    .tracking(1.0)
                    .textCase(.uppercase)
                    .foregroundStyle(theme.textMuted)
                Spacer()
                Button {
                    openNewMacroEditor()
                } label: {
                    Label(tr("Add", "Añadir"), systemImage: "plus")
                        .font(.system(size: 10, weight: .bold, design: .default))
                        .foregroundStyle(theme.activeBadgeForeground)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(theme.activeBadgeBackground, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    infuseTrackComboSection(tr("Audio", "Audio"), slots: InfuseTrackComboSlot.audioSlots)
                    infuseTrackComboSection(tr("Video / subtitles", "Vídeo / subtítulos"), slots: InfuseTrackComboSlot.subtitleSlots)

                    if !otherMacros.isEmpty {
                        Text(tr("Other combos", "Otros combos"))
                            .font(.system(size: 9, weight: .heavy, design: .default))
                            .foregroundStyle(theme.textMuted)
                            .textCase(.uppercase)
                            .padding(.top, 2)
                        ForEach(otherMacros) { macro in
                            HStack(spacing: 5) {
                                Button {
                                    openEditMacroEditor(macro)
                                } label: {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(macro.comboLabel)
                                            .font(.system(size: 9.5, weight: .bold, design: .default))
                                            .foregroundStyle(theme.textPrimary)
                                        Text(macro.action.shortLabel)
                                            .font(.system(size: 9, weight: .semibold, design: .default))
                                            .foregroundStyle(theme.accentPrimary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                                Button {
                                    profileStore.removeMacro(id: macro.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(theme.textMuted)
                                        .frame(width: 18, height: 18)
                                        .background(theme.surfacePill, in: Circle())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(theme.backgroundBase.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
            }
            .frame(maxHeight: 178)

            Text(tr("\(buttonName(.rt)) + ↑: next audio track · ←: toggle subtitles · →: next subtitle track · ↓: configure.", "\(buttonName(.rt)) + ↑: siguiente audio · ←: subtítulos on/off · →: pista siguiente · ↓: configurar."))
                .font(.system(size: 9, weight: .medium, design: .default))
                .foregroundStyle(theme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(theme.borderSubtle, lineWidth: 1)
        )
    }

    private func infuseTrackComboSection(_ title: String, slots: [InfuseTrackComboSlot]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 9, weight: .heavy, design: .default))
                .foregroundStyle(theme.textMuted)
                .textCase(.uppercase)

            ForEach(slots) { slot in
                infuseTrackComboRow(slot)
            }
        }
    }

    private func infuseTrackComboRow(_ slot: InfuseTrackComboSlot) -> some View {
        let macro = profile.customMacros.first(where: { $0.id == slot.macroID })
        let displayMacro = macro ?? slot.defaultMacro
        let action = macro?.action ?? slot.defaultAction
        return HStack(spacing: 4) {
            Button {
                openInfuseComboEditor(for: slot)
            } label: {
                HStack(spacing: 6) {
                    Text(displayMacro.comboLabel)
                        .font(.system(size: 9.5, weight: .heavy, design: .default))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(action?.shortLabel ?? tr("Configure", "Configurar"))
                        .font(.system(size: 8.5, weight: .bold, design: .default))
                        .foregroundStyle(action == nil ? theme.textMuted : theme.accentPrimary)
                        .lineLimit(1)
                    Image(systemName: "pencil")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(theme.textMuted)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
                .background(theme.backgroundBase.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)

            if slot.defaultAction == nil, macro != nil {
                Button {
                    profileStore.removeMacro(id: slot.macroID)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(theme.textMuted)
                        .frame(width: 20, height: 20)
                        .background(theme.surfacePill, in: Circle())
                }
                .buttonStyle(.plain)
                .help(tr("Leave this combo unassigned", "Dejar este combo sin asignar"))
            }
        }
        .help(action?.displayName ?? tr("Unassigned · Click to configure", "Sin asignar · pulsa para configurar"))
    }

    private func openInfuseComboEditor(for slot: InfuseTrackComboSlot) {
        let macro = profile.customMacros.first(where: { $0.id == slot.macroID }) ?? slot.defaultMacro
        openEditMacroEditor(macro)
    }

    private func openNewMacroEditor() {
        editingMacroID = nil
        draftMacroKeys = []
        draftMacroAction = selectedScopeKey == ControllerBindingScope.infuseKey ? .infuseCycleAudio : .openQuickMenu
        draftMacroRequiresHold = false
        isRecordingMacro = false
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
            isMacroEditorVisible = true
        }
    }

    private func openEditMacroEditor(_ macro: ControllerMacro) {
        editingMacroID = macro.id
        draftMacroKeys = macro.keys
        draftMacroAction = macro.action
        draftMacroRequiresHold = macro.requiresHold
        isRecordingMacro = false
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
            isMacroEditorVisible = true
        }
    }

    private func closeMacroEditor() {
        isRecordingMacro = false
        withAnimation(.easeOut(duration: 0.16)) {
            isMacroEditorVisible = false
        }
    }

    private func toggleDraftMacroKey(_ key: MacroTriggerKey) {
        if let idx = draftMacroKeys.firstIndex(of: key) {
            draftMacroKeys.remove(at: idx)
        } else if draftMacroKeys.count < 3 {
            draftMacroKeys.append(key)
        }
    }

    private var macroEditorOverlay: some View {
        let canSave = draftMacroKeys.count >= 2 && draftMacroAction != .none
        return ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .onTapGesture(perform: closeMacroEditor)

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(editingMacroID == nil ? tr("New Macro / Combo", "Nueva macro / combo") : tr("Edit Macro / Combo", "Editar macro / combo"))
                            .font(.system(size: 20, weight: .bold, design: .default))
                            .foregroundStyle(theme.textPrimary)
                        Text(tr("\(profile.displayName) · \(activeScope.displayName) · Choose 2 or 3 buttons to press together", "\(profile.displayName) · \(activeScope.displayName) · Elige 2 o 3 botones simultáneos"))
                            .font(.system(size: 12, weight: .medium, design: .default))
                            .foregroundStyle(theme.textSecondary)
                    }
                    Spacer()
                    Button(action: closeMacroEditor) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.textSecondary)
                            .frame(width: 28, height: 28)
                            .background(theme.surfacePill, in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                // 1. Select / record macro buttons
                HStack(spacing: 10) {
                    Text(draftMacroKeys.isEmpty ? tr("No buttons selected yet", "Ningún botón elegido aún") : draftMacroKeys.map(\.label).joined(separator: " + "))
                        .font(.system(size: 15, weight: .heavy, design: .default))
                        .foregroundStyle(draftMacroKeys.isEmpty ? theme.textMuted : theme.accentPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(theme.backgroundBase.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(isRecordingMacro ? theme.accentPrimary : theme.borderSubtle, lineWidth: isRecordingMacro ? 2 : 1)
                        )

                    Button {
                        isRecordingMacro.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isRecordingMacro ? "stop.circle.fill" : "record.circle")
                                .font(.system(size: 13, weight: .bold))
                            Text(isRecordingMacro ? tr("Done", "Listo") : tr("Record Controller", "Grabar mando"))
                                .font(.system(size: 12.5, weight: .bold, design: .default))
                        }
                        .foregroundStyle(isRecordingMacro ? theme.activeBadgeForeground : theme.textPrimary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)
                        .background(isRecordingMacro ? theme.activeBadgeBackground : theme.surfacePill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 6) {
                    ForEach(MacroTriggerKey.allCases) { key in
                        let selected = draftMacroKeys.contains(key)
                        Button {
                            isRecordingMacro = false
                            toggleDraftMacroKey(key)
                        } label: {
                            Text(key.label)
                                .font(.system(size: 11, weight: .bold, design: .default))
                                .foregroundStyle(selected ? theme.activeBadgeForeground : theme.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(selected ? theme.activeBadgeBackground : theme.surfacePill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 2. Activation mode
                HStack(spacing: 10) {
                    Text(tr("Trigger:", "Activación:"))
                        .font(.system(size: 12.5, weight: .bold, design: .default))
                        .foregroundStyle(theme.textSecondary)

                    Button {
                        draftMacroRequiresHold = false
                    } label: {
                        Text(tr("On press", "Al pulsar"))
                            .font(.system(size: 12, weight: .bold, design: .default))
                            .foregroundStyle(!draftMacroRequiresHold ? theme.activeBadgeForeground : theme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(!draftMacroRequiresHold ? theme.activeBadgeBackground : theme.surfacePill, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        draftMacroRequiresHold = true
                    } label: {
                        Text(tr("Hold 0.5 s (prevents accidents)", "Mantener 0,5 s (anti-accidente)"))
                            .font(.system(size: 12, weight: .bold, design: .default))
                            .foregroundStyle(draftMacroRequiresHold ? theme.activeBadgeForeground : theme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(draftMacroRequiresHold ? theme.activeBadgeBackground : theme.surfacePill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                // 3. Action to execute
                HStack {
                    Text(tr("Action:", "Acción:"))
                        .font(.system(size: 12.5, weight: .bold, design: .default))
                        .foregroundStyle(theme.textSecondary)

                    Picker(tr("Action", "Acción"), selection: $draftMacroAction) {
                        Text(tr("Unassigned", "Sin asignar"))
                            .tag(SystemControlAction.none)
                        ForEach(SystemControlCategory.categories(forScopeKey: selectedScopeKey)) { category in
                            Section(category.displayName) {
                                ForEach(SystemControlAction.actions(in: category)) { action in
                                    Text(action.displayName).tag(action)
                                }
                            }
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack {
                    Spacer()
                    Button(tr("Cancel", "Cancelar"), action: closeMacroEditor)
                        .buttonStyle(.plain)
                        .font(.system(size: 13, weight: .semibold, design: .default))
                        .foregroundStyle(theme.textSecondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(theme.surfacePill, in: Capsule())

                    Button {
                        let macro = ControllerMacro(
                            id: editingMacroID ?? UUID(),
                            keys: draftMacroKeys,
                            scopeKey: selectedScopeKey,
                            action: draftMacroAction,
                            requiresHold: draftMacroRequiresHold
                        )
                        profileStore.addOrUpdateMacro(macro)
                        closeMacroEditor()
                    } label: {
                        Text(tr("Save Macro", "Guardar macro"))
                            .font(.system(size: 13, weight: .bold, design: .default))
                            .foregroundStyle(theme.activeBadgeForeground)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(canSave ? theme.activeBadgeBackground : theme.surfacePill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                    .opacity(canSave ? 1.0 : 0.45)
                }
            }
            .padding(24)
            .frame(width: 580)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 24)
        }
    }

    private func groupCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 10, weight: .heavy, design: .default))
                .tracking(1.0)
                .textCase(.uppercase)
                .foregroundStyle(theme.textMuted)
                .padding(.leading, 2)

            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .slumberMacOSCardSurface(theme: theme, cornerRadius: 16, fill: theme.surfacePanel)
    }

    private func bindingBox(_ button: MappableControllerButton, compact: Bool = false) -> some View {
        let resolved = profile.resolvedAction(for: button, scopeKey: selectedScopeKey)
        let isFocused = (focusedArea == .buttons && focusedButton == button) || hoveredButton == button
        let isDetected = profile.device?.buttons.contains(button) ?? true
        let isAssigned = isDetected && resolved.action != .none
        let label = isDetected ? resolved.action.shortLabel : tr("Not detected", "No detectado")
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)

        return Button {
            openPicker(for: button)
        } label: {
            Group {
                if compact {
                    VStack(spacing: 3) {
                        Text(button.badge)
                            .font(.system(size: 11, weight: .heavy, design: .default))
                            .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                            .slumberInstantFocusColor(isFocused)
                            .lineLimit(1)

                        Text(label)
                            .font(.system(size: 10, weight: .semibold, design: .default))
                            .foregroundStyle(
                                isFocused
                                    ? theme.activeBadgeForeground.opacity(0.9)
                                    : (isAssigned ? (resolved.isInherited ? theme.textSecondary : theme.accentPrimary) : theme.textMuted)
                            )
                            .slumberInstantFocusColor(isFocused)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 7)
                } else {
                    HStack(spacing: 8) {
                        Text(button.badge)
                            .font(.system(size: 11.5, weight: .heavy, design: .default))
                            .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                            .slumberInstantFocusColor(isFocused)
                            .frame(minWidth: 52, alignment: .leading)

                        Spacer(minLength: 4)

                        HStack(spacing: 4) {
                            if isAssigned {
                                Image(systemName: resolved.action.systemImage)
                                    .font(.system(size: 10.5, weight: .bold))
                            }
                            Text(label)
                                .font(.system(size: 11, weight: .bold, design: .default))
                                .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 8.5, weight: .bold))
                                .opacity(0.7)
                        }
                        .foregroundStyle(
                            isFocused
                                ? theme.activeBadgeForeground
                                : (isAssigned ? (resolved.isInherited ? theme.textSecondary : theme.accentPrimary) : theme.textMuted)
                        )
                        .slumberInstantFocusColor(isFocused)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                }
            }
            .background {
                // Two still looks that fade, like the rest of the surfaces (see `ConsoleComponents`).
                ZStack {
                    if isFocused {
                        shape.fill(theme.activeBadgeBackground)
                            .overlay(shape.strokeBorder(theme.accentPrimary, lineWidth: 1.8))
                            .transition(.opacity)
                    } else {
                        shape
                            .fill(isAssigned ? theme.surfaceCardFocusedTop.opacity(resolved.isInherited ? 0.45 : 0.9) : theme.backgroundBase.opacity(0.55))
                            .overlay(
                                shape.strokeBorder(
                                    isAssigned && !resolved.isInherited ? theme.accentPrimary.opacity(0.45) : theme.borderSubtle,
                                    lineWidth: 1
                                )
                            )
                            .transition(.opacity)
                    }
                }
            }
            .opacity(isDetected || isFocused ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredButton = button
                focusedArea = .buttons
                focusedButton = button
            } else if hoveredButton == button {
                hoveredButton = nil
            }
        }
    }

    // MARK: - Bottom Bar (Deadzone, Rescue Cursor, Home Capture, Reset, Hints)

    private var bottomControlsBar: some View {
        HStack(spacing: 12) {
            miniSettingPill(
                icon: "dial.medium.fill",
                label: tr("Deadzone: \(profile.deadzone.displayName)", "Zona muerta: \(profile.deadzone.displayName)")
            ) {
                profileStore.cycleDeadzone()
            }

            miniSettingPill(
                icon: "cursorarrow.motionlines",
                label: tr("Pointer: \(profile.rescueCursorSpeed.displayName)", "Puntero: \(profile.rescueCursorSpeed.displayName)")
            ) {
                profileStore.cycleRescueCursorSpeed()
            }

            miniSettingPill(
                icon: "house.circle.fill",
                label: tr("Home: \(settings.captureHomeButton ? "Slumber" : "macOS")", "Home: \(settings.captureHomeButton ? "Slumber" : "macOS")")
            ) {
                settings.captureHomeButton.toggle()
            }

            miniSettingPill(
                icon: "arrow.counterclockwise",
                label: resetBindingsLabel
            ) {
                profileStore.resetBindings(forScopeKey: selectedScopeKey)
            }

            Spacer()

            HStack(spacing: 14) {
                if focusedArea != .buttons {
                    ConsoleKeycapHint(key: "← →", label: focusedArea == .scopes ? "App" : tr("Controller", "Mando"), theme: theme)
                }
                if focusedArea != .scopes {
                    let label = focusedArea == .controllers ? tr("Name and details", "Nombre y detalles") : tr("Assign", "Asignar")
                    ConsoleKeycapHint(button: .a, label: label, theme: theme, emphasized: true)
                }
                if canCopySettings {
                    ConsoleKeycapHint(button: .x, label: tr("Copy", "Copiar"), theme: theme)
                }
                ConsoleKeycapHint(button: .y, label: tr("Detect", "Detectar"), theme: theme)
                ConsoleKeycapHint(button: .b, label: tr("Back", "Volver"), theme: theme)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(theme.surfacePanel, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
    }

    private func miniSettingPill(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(theme.accentPrimary)
                Text(label)
                    .font(.system(size: 11.5, weight: .semibold, design: .default))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(theme.surfacePill, in: Capsule())
            .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Dropdown Action Picker (Mouse + Gamepad)

    private func openPicker(for button: MappableControllerButton) {
        isCapturingButton = false
        focusedArea = .buttons
        focusedButton = button
        let resolved = profile.resolvedAction(for: button, scopeKey: selectedScopeKey)
        if !activeScope.isGlobal && resolved.isInherited {
            pickerSelection = .inheritGlobal
        } else {
            pickerSelection = .action(resolved.action)
        }
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
            pickerButton = button
        }
    }

    private func applyChoice(_ choice: ControllerPickerChoice, to button: MappableControllerButton) {
        switch choice {
        case .inheritGlobal:
            profileStore.clearOverride(for: button, scopeKey: selectedScopeKey)
        case .action(let action):
            profileStore.setBinding(action, for: button, scopeKey: selectedScopeKey)
        }
        withAnimation(.easeOut(duration: 0.16)) {
            pickerButton = nil
        }
    }

    private func actionDropdownOverlay(for button: MappableControllerButton) -> some View {
        let resolved = profile.resolvedAction(for: button, scopeKey: selectedScopeKey)
        let globalAction = profile.action(for: button, scopeKey: ControllerBindingScope.globalKey)

        return ZStack {
            Color.black.opacity(0.58)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeOut(duration: 0.16)) {
                        pickerButton = nil
                    }
                }

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Text(button.badge)
                        .font(.system(size: 15, weight: .heavy, design: .default))
                        .foregroundStyle(theme.activeBadgeForeground)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(theme.activeBadgeBackground, in: Capsule())

                    VStack(alignment: .leading, spacing: 2) {
                        Text(button.displayName)
                            .font(.system(size: 18, weight: .bold, design: .default))
                            .foregroundStyle(theme.textPrimary)
                        Text("\(profile.displayName) · \(activeScope.displayName)")
                            .font(.system(size: 12, weight: .medium, design: .default))
                            .foregroundStyle(theme.textSecondary)
                    }

                    Spacer()

                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            pickerButton = nil
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.textSecondary)
                            .frame(width: 28, height: 28)
                            .background(theme.surfacePill, in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 6) {
                            if !activeScope.isGlobal {
                                pickerRow(
                                    choice: .inheritGlobal,
                                    title: tr("Use Global Setting (\(globalAction.displayName))", "Usar ajuste global (\(globalAction.displayName))"),
                                    icon: "globe",
                                    isCurrent: resolved.isInherited
                                ) {
                                    applyChoice(.inheritGlobal, to: button)
                                }
                                .id(ControllerPickerChoice.inheritGlobal)
                            }

                            pickerRow(
                                choice: .action(.none),
                                title: activeScope.isGlobal
                                    ? tr("Unassigned (default behavior)", "Sin asignar (comportamiento normal)")
                                    : tr("Disable in \(activeScope.displayName)", "Desactivar en \(activeScope.displayName)"),
                                icon: "minus.circle",
                                isCurrent: !resolved.isInherited && resolved.action == .none
                            ) {
                                applyChoice(.action(.none), to: button)
                            }
                            .id(ControllerPickerChoice.action(.none))

                            ForEach(SystemControlCategory.categories(forScopeKey: selectedScopeKey)) { category in
                                Text(category.displayName)
                                    .font(.system(size: 10.5, weight: .heavy, design: .default))
                                    .tracking(1.0)
                                    .textCase(.uppercase)
                                    .foregroundStyle(theme.textMuted)
                                    .padding(.top, 8)
                                    .padding(.leading, 4)

                                ForEach(SystemControlAction.actions(in: category)) { action in
                                    let choice = ControllerPickerChoice.action(action)
                                    pickerRow(
                                        choice: choice,
                                        title: action.displayName,
                                        icon: action.systemImage,
                                        isCurrent: !resolved.isInherited && resolved.action == action
                                    ) {
                                        applyChoice(choice, to: button)
                                    }
                                    .id(choice)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                        .padding(.trailing, 4)
                    }
                    .frame(maxHeight: 400)
                    .onChange(of: pickerSelection) { _, target in
                        withAnimation(.easeOut(duration: 0.14)) {
                            proxy.scrollTo(target, anchor: .center)
                        }
                    }
                }

                HStack(spacing: 16) {
                    ConsoleKeycapHint(key: "↑↓", label: tr("Choose", "Elegir"), theme: theme)
                    ConsoleKeycapHint(button: .a, label: tr("Save", "Guardar"), theme: theme, emphasized: true)
                    ConsoleKeycapHint([.button(.b), .text("/ Esc")], label: tr("Cancel", "Cancelar"), theme: theme)
                }
            }
            .padding(22)
            .frame(width: 500)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 24)
        }
    }

    private func pickerRow(
        choice: ControllerPickerChoice,
        title: String,
        icon: String,
        isCurrent: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let isHighlighted = pickerSelection == choice
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

        return Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(isHighlighted ? theme.activeBadgeForeground : theme.accentPrimary)
                    .frame(width: 24)

                Text(title)
                    .font(.system(size: 13.5, weight: .semibold, design: .default))
                    .foregroundStyle(isHighlighted ? theme.activeBadgeForeground : theme.textPrimary)

                Spacer()

                if isCurrent {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(isHighlighted ? theme.activeBadgeForeground : theme.accentPrimary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(isHighlighted ? theme.activeBadgeBackground : theme.surfaceCardTop.opacity(0.65), in: shape)
            .overlay(shape.strokeBorder(isHighlighted ? theme.borderElevated : theme.borderSubtle, lineWidth: isHighlighted ? 1.5 : 1))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering { pickerSelection = choice }
        }
    }
}

/// Sticks, triggers and latest press, under the 3D controller. It reads the state of the controller on its own, so moving a stick only
/// redraws this row.
private struct ControllerTelemetryRow: View {
    let manager: GamepadManager
    let theme: SlumberTheme

    var body: some View {
        let state = manager.state
        HStack(spacing: 10) {
            chip("LS", String(format: "%.1f,%.1f", state.leftX, state.leftY))
            chip("RS", String(format: "%.1f,%.1f", state.rightX, state.rightY))
            chip(buttonName(.lt), "\(Int(state.leftTrigger * 100))%")
            chip(buttonName(.rt), "\(Int(state.rightTrigger * 100))%")
            Spacer()
            if let latest = manager.eventLog.first {
                Text(latest)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(theme.backgroundBase.opacity(0.72), in: Capsule())
            }
        }
    }

    private func chip(_ title: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .heavy, design: .default))
                .foregroundStyle(theme.accentPrimary)
            Text(value)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(theme.textPrimary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(theme.backgroundBase.opacity(0.74), in: Capsule())
    }
}
