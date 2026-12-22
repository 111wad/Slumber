import SwiftUI

/// One of the answers to "Which controller is it?".
struct ControllerChoice: Identifiable, Equatable {
    /// `nil`: a new controller.
    let profileID: String?
    let title: String
    let subtitle: String
    let isCurrent: Bool

    var id: String { profileID ?? "new" }
}

/// State and navigation of a controller's details: its ID, its name, and which saved controller it is.
@MainActor
@Observable
final class ControllerDetailsController {
    static let maxNameLength = 18

    /// `ConnectedGamepadInfo.id` of the controller shown.
    private var controllerID: String?
    /// 0 is the name, then the answers to "Which controller is it?".
    var focusedRow = 0

    private var isEditingName = false
    var draftName = ""
    private(set) var isShifted = true
    var focusedKey = NameKey.character("Q")

    @ObservationIgnored private var gamepadManager: GamepadManager?
    @ObservationIgnored private var profileStore: ControllerProfileStore?

    func configure(gamepadManager: GamepadManager, profileStore: ControllerProfileStore) {
        self.gamepadManager = gamepadManager
        self.profileStore = profileStore
    }

    /// `nil` when it is closed, or when the controller disconnects.
    var controller: ConnectedGamepadInfo? {
        controllerID.flatMap { id in gamepadManager?.connectedControllers.first { $0.id == id } }
    }

    var isPresented: Bool { controller != nil }
    var isNaming: Bool { isEditingName && isPresented }

    func open(_ controller: ConnectedGamepadInfo) {
        guard controller.identity.recognition != .pending else { return }
        controllerID = controller.id
        focusedRow = 0
        isEditingName = false
    }

    func close() {
        controllerID = nil
        isEditingName = false
    }

    func handle(_ action: GamepadAction) {
        if isNaming {
            handleNaming(action)
            return
        }
        switch action {
        case .up: focusedRow = max(0, focusedRow - 1)
        case .down: focusedRow = min(choices.count, focusedRow + 1)
        case .confirm: activate(row: focusedRow)
        case .back, .menu: close()
        default: break
        }
    }

    func activate(row: Int) {
        focusedRow = row
        if row == 0 {
            startNaming()
        } else if choices.indices.contains(row - 1) {
            choose(choices[row - 1])
        }
    }

    // MARK: Which controller is it?

    /// Empty when there is nothing to choose.
    var choices: [ControllerChoice] {
        guard let controller, let gamepadManager, let profileStore,
              let current = profileStore.profile(controller.profileID), let device = current.device else { return [] }
        let recognition = controller.identity.recognition

        // Identical ones without a permanent ID can be mixed up while both are connected.
        let interchangeable = recognition == .permanent ? [] : gamepadManager.connectedControllers.filter {
            $0.id != controller.id && $0.identity.recognition == recognition
                && $0.identity.brand == controller.identity.brand && $0.identity.model == controller.identity.model
        }.compactMap { profileStore.profile($0.profileID) }

        let connectedIDs = Set(gamepadManager.connectedControllers.map(\.profileID))
        let saved = recognition == .ambiguous ? [] : profileStore.profiles.filter { $0.device != nil && !connectedIDs.contains($0.id) }
        func choice(for profile: ControllerProfile) -> ControllerChoice {
            ControllerChoice(
                profileID: profile.id,
                title: profile.displayName,
                subtitle: Self.summary(of: profile),
                isCurrent: profile.id == current.id
            )
        }

        var list = ([current] + interchangeable + saved.filter { $0.device?.model == device.model }).map(choice)
        if recognition == .model || (recognition == .permanent && device.ids.count > 1) {
            list.append(ControllerChoice(
                profileID: nil,
                title: tr("Another one, a new controller", "Otro, es un mando nuevo"),
                subtitle: tr("It gets its own settings", "Tendrá sus propios ajustes"),
                isCurrent: false
            ))
        }
        list += saved.filter { $0.device?.model != device.model }.map(choice)
        return list.count > 1 ? list : []
    }

    /// Its model, if its name does not say it, and its IDs.
    static func summary(of profile: ControllerProfile) -> String {
        let ids = profile.device?.ids.compactMap(idLabel) ?? []
        // A name given by the user does not say the model.
        let model = profile.device?.customName == nil ? [] : [profile.device?.brand, profile.device?.model].compactMap { $0 }
        return ([model.joined(separator: " ")] + ids).filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func choose(_ choice: ControllerChoice) {
        guard let controller, let gamepadManager, let profileStore else { return }
        if controller.identity.recognition == .ambiguous {
            if let other = gamepadManager.connectedControllers.first(where: { $0.profileID == choice.profileID }) {
                gamepadManager.correctDevice(of: controller.id, asTheOneOf: other.id)
            }
        } else if !choice.isCurrent {
            profileStore.assign(controller.identity, to: choice.profileID)
            gamepadManager.refreshControllers()
        }
        // The same controller, with the settings it has now.
        profileStore.editedProfileID = self.controller?.profileID
        focusedRow = 0
    }

    /// "MAC E4:17:D8:01:02:03" or "Serial number 1A797200C8". `nil` for controllers without a permanent ID.
    static func idLabel(_ id: String) -> String? {
        if id.hasPrefix("mac-") {
            let digits = Array(id.dropFirst(4).uppercased())
            return "MAC " + stride(from: 0, to: digits.count, by: 2).map { String(digits[$0..<min($0 + 2, digits.count)]) }.joined(separator: ":")
        }
        guard id.hasPrefix("sn-") else { return nil }
        let serial = id.split(separator: "-", maxSplits: 2).last.map { $0.uppercased() } ?? ""
        return tr("Serial number \(serial)", "Número de serie \(serial)")
    }

    // MARK: Name

    enum NameKey: Hashable {
        case character(Character)
        case shift, space, delete, save
    }

    /// Every row has ten columns. A wide key takes several.
    static let keyRows: [[NameKey]] = ["1234567890", "QWERTYUIOP", "ASDFGHJKLÑ", "ZXCVBNM-'."].map { $0.map(NameKey.character) }
        + [[.shift, .shift, .space, .space, .space, .space, .delete, .delete, .save, .save]]

    private func startNaming() {
        guard let controller, let profile = profileStore?.profile(controller.profileID) else { return }
        draftName = profile.device?.customName ?? ""
        isShifted = startsWord
        focusedKey = .character("Q")
        isEditingName = true
    }

    func cancelNaming() {
        isEditingName = false
    }

    func saveName() {
        guard let controller else { return }
        profileStore?.rename(controller.profileID, to: draftName)
        gamepadManager?.refreshControllers()
        isEditingName = false
    }

    func press(_ key: NameKey) {
        focusedKey = key
        switch key {
        case .character(let character):
            type(isShifted ? character.uppercased() : character.lowercased())
        case .space:
            type(" ")
        case .shift:
            isShifted.toggle()
        case .delete:
            draftName = String(draftName.dropLast())
            isShifted = startsWord
        case .save:
            saveName()
        }
    }

    private func type(_ text: String) {
        draftName = String((draftName + text).prefix(Self.maxNameLength))
        isShifted = startsWord
    }

    private var startsWord: Bool { draftName.last.map { $0 == " " } ?? true }

    private func handleNaming(_ action: GamepadAction) {
        switch action {
        case .up: moveKey(rows: -1)
        case .down: moveKey(rows: 1)
        case .left: moveKey(columns: -1)
        case .right: moveKey(columns: 1)
        case .confirm: press(focusedKey)
        case .secondary: press(.delete)
        case .tertiary: isShifted.toggle()
        case .menu: saveName()
        case .back: cancelNaming()
        default: break
        }
    }

    private func moveKey(rows: Int = 0, columns: Int = 0) {
        guard let row = Self.keyRows.firstIndex(where: { $0.contains(focusedKey) }),
              let column = columns < 0 ? Self.keyRows[row].firstIndex(of: focusedKey) : Self.keyRows[row].lastIndex(of: focusedKey) else { return }
        let keys = Self.keyRows[min(max(row + rows, 0), Self.keyRows.count - 1)]
        focusedKey = keys[(column + columns + keys.count) % keys.count]
    }
}

struct ControllerDetailsView: View {
    @Bindable var details: ControllerDetailsController
    let theme: SlumberTheme

    @FocusState private var isNameFieldFocused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .onTapGesture { details.close() }

            if let controller = details.controller {
                VStack(alignment: .leading, spacing: 16) {
                    header(controller)
                    if details.isNaming {
                        nameEditor
                    } else {
                        identification(controller)
                        buttonList(controller.identity.buttons)
                        nameRow(controller)
                        choiceList(controller.identity.recognition)
                        HStack(spacing: 16) {
                            ConsoleKeycapHint(key: "↑↓", label: tr("Move", "Moverse"), theme: theme)
                            ConsoleKeycapHint(button: .a, label: tr("Choose", "Elegir"), theme: theme, emphasized: true)
                            ConsoleKeycapHint([.button(.b), .text("/ Esc")], label: tr("Close", "Cerrar"), theme: theme)
                        }
                    }
                }
                .padding(24)
                .frame(width: 580)
                .slumberMacOSPanelSurface(theme: theme, cornerRadius: 24)
            }
        }
    }

    private func header(_ controller: ConnectedGamepadInfo) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.accentPrimary)
                .slumberMacOSIconBadge(theme: theme, size: 42, cornerRadius: 12)

            VStack(alignment: .leading, spacing: 2) {
                Text(controller.name)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(theme.textPrimary)
                Text([controller.identity.brand, controller.identity.model, connection(of: controller)].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
            }
            .lineLimit(1)

            Spacer()

            Button { details.close() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(theme.textSecondary)
                    .frame(width: 28, height: 28)
                    .background(theme.surfacePill, in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    private func connection(of controller: ConnectedGamepadInfo) -> String {
        controller.isWired ? tr("USB (cable or receiver)", "USB (cable o receptor)") : tr("Wireless", "Inalámbrico")
    }

    // MARK: ID

    private func identification(_ controller: ConnectedGamepadInfo) -> some View {
        let identity = controller.identity
        let isKnown = identity.recognition == .permanent
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: isKnown ? "checkmark.seal.fill" : "questionmark.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.accentPrimary)
            VStack(alignment: .leading, spacing: 3) {
                if let label = ControllerDetailsController.idLabel(identity.id) {
                    Text(label)
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.textPrimary)
                        .textSelection(.enabled)
                }
                Text(explanation(of: identity.recognition))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                // Only the Sony ones tell their own address by cable.
                if isKnown, controller.isWired, identity.brand != "Sony" {
                    Text(tr("With a 2.4G receiver, it is the receiver's number.", "Con un receptor 2.4G, es el número del receptor."))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.textMuted)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .slumberMacOSCalloutSurface(theme: theme)
    }

    private func explanation(of recognition: ControllerRecognition) -> String {
        switch recognition {
        case .permanent:
            tr(
                "Slumber always knows which one it is, even next to an identical one.",
                "Slumber siempre sabe cuál es, aunque haya otro idéntico."
            )
        case .ambiguous:
            tr(
                "Two identical controllers were already on, and macOS does not say which is which. Turn one off and on, or choose here which one this is.",
                "Ya había dos mandos idénticos encendidos y macOS no dice cuál es cuál. Apaga y enciende uno, o elige aquí cuál es este."
            )
        case .model, .pending:
            tr(
                "macOS gives no address or serial number for this controller, so Slumber remembers it by its model and USB port. If you change ports, choose here which one it is.",
                "macOS no da la dirección ni el número de serie de este mando, así que Slumber lo recuerda por su modelo y el puerto USB. Si cambias de puerto, elige aquí cuál es."
            )
        }
    }

    // MARK: Buttons

    private func buttonList(_ available: [MappableControllerButton]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            sectionTitle(tr("Buttons macOS detects", "Botones que detecta macOS"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 9), spacing: 6) {
                ForEach(MappableControllerButton.allCases) { button in
                    let isAvailable = available.contains(button)
                    Text(button.badge)
                        .font(.system(size: 10.5, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(isAvailable ? theme.textPrimary : theme.textMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(theme.surfacePill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .opacity(isAvailable ? 1 : 0.4)
                }
            }
        }
    }

    // MARK: Rows

    private func nameRow(_ controller: ConnectedGamepadInfo) -> some View {
        row(0) {
            Image(systemName: "pencil")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.accentPrimary)
                .frame(width: 20)
            Text(tr("Name", "Nombre"))
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(theme.textPrimary)
            Spacer()
            Text(controller.name)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func choiceList(_ recognition: ControllerRecognition) -> some View {
        let choices = details.choices
        if !choices.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                sectionTitle(tr("Which controller is it?", "¿Qué mando es?"))
                if recognition == .permanent {
                    Text(tr(
                        "The same controller can have another ID by cable, Bluetooth or receiver. Choose the one it is and it will keep its settings.",
                        "Un mismo mando puede tener otro ID por cable, Bluetooth o receptor. Elige cuál es y mantendrá sus ajustes."
                    ))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                }

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 2) {
                            ForEach(Array(choices.enumerated()), id: \.element.id) { index, choice in
                                row(index + 1) {
                                    Image(systemName: choice.isCurrent ? "checkmark.circle.fill" : (choice.profileID == nil ? "plus.circle" : "circle"))
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(theme.accentPrimary)
                                        .frame(width: 20)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(choice.title)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(theme.textPrimary)
                                        if !choice.subtitle.isEmpty {
                                            Text(choice.subtitle)
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(theme.textMuted)
                                        }
                                    }
                                    .lineLimit(1)
                                    Spacer()
                                }
                                .id(index + 1)
                            }
                        }
                    }
                    .frame(maxHeight: 225)
                    .fixedSize(horizontal: false, vertical: true)
                    .onChange(of: details.focusedRow) { _, row in
                        withAnimation(.easeOut(duration: 0.14)) { proxy.scrollTo(row, anchor: .center) }
                    }
                }
            }
        }
    }

    private func row<Content: View>(_ index: Int, @ViewBuilder content: () -> Content) -> some View {
        Button { details.activate(row: index) } label: {
            HStack(spacing: 10) { content() }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
                .slumberMacOSGroupedRow(theme: theme, isFocused: details.focusedRow == index)
        }
        .buttonStyle(.plain)
        .onHover { if $0 { details.focusedRow = index } }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .heavy))
            .tracking(1.0)
            .textCase(.uppercase)
            .foregroundStyle(theme.textMuted)
    }

    // MARK: Name editor

    /// A physical keyboard types in the field, and a controller uses the keys on screen.
    private var nameEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(
                tr("Name", "Nombre"),
                text: $details.draftName,
                prompt: Text(tr("Name (empty: its model)", "Nombre (vacío: el de su modelo)")).foregroundStyle(theme.textMuted)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(theme.textPrimary)
            .focused($isNameFieldFocused)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(theme.backgroundBase.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.accentPrimary, lineWidth: 1.5))
            .onSubmit { details.saveName() }
            .onExitCommand { details.cancelNaming() }
            .onChange(of: details.draftName) { _, name in
                if name.count > ControllerDetailsController.maxNameLength {
                    details.draftName = String(name.prefix(ControllerDetailsController.maxNameLength))
                }
            }
            .onAppear { isNameFieldFocused = true }

            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(ControllerDetailsController.keyRows, id: \.self) { keys in
                    GridRow {
                        ForEach(keys.indices.filter { $0 == 0 || keys[$0] != keys[$0 - 1] }, id: \.self) { index in
                            keyCap(keys[index])
                                .gridCellColumns(keys.count { $0 == keys[index] })
                        }
                    }
                }
            }

            HStack(spacing: 14) {
                ConsoleKeycapHint(button: .a, label: tr("Type", "Escribir"), theme: theme, emphasized: true)
                ConsoleKeycapHint(button: .x, label: tr("Delete", "Borrar"), theme: theme)
                ConsoleKeycapHint(button: .y, label: tr("Capitals", "Mayúsculas"), theme: theme)
                ConsoleKeycapHint(button: .menu, label: tr("Save", "Guardar"), theme: theme)
                ConsoleKeycapHint(button: .b, label: tr("Cancel", "Cancelar"), theme: theme)
            }
        }
    }

    private func keyCap(_ key: ControllerDetailsController.NameKey) -> some View {
        let isFocused = details.focusedKey == key
        let isOn = isFocused || (key == .shift && details.isShifted)
        return Button { details.press(key) } label: {
            Group {
                switch key {
                case .character(let character): Text(details.isShifted ? character.uppercased() : character.lowercased())
                case .shift: Image(systemName: details.isShifted ? "shift.fill" : "shift")
                case .space: Text(tr("Space", "Espacio"))
                case .delete: Image(systemName: "delete.left.fill")
                case .save: Text(tr("Save", "Guardar"))
                }
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(isFocused ? theme.activeBadgeForeground : (isOn ? theme.accentPrimary : theme.textPrimary))
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(isFocused ? theme.activeBadgeBackground : theme.surfacePill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
