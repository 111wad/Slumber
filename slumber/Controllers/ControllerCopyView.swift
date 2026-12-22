import SwiftUI

/// State and navigation of "Copy settings": from which controller, to which one and what, and the warning before applying it.
@MainActor
@Observable
final class ControllerCopyController {
    enum Row: CaseIterable {
        case source, target, scope, copy
    }

    private(set) var isPresented = false
    private(set) var focusedRow = Row.scope
    private(set) var scope = ControllerCopyScope.everything
    private var sourceID: String?
    private var targetID: String?
    private var scopes: [ControllerBindingScope] = []

    /// The buttons do not match, or something would be lost: it waits for Continue or Cancel.
    private(set) var isWarning = false
    private(set) var isContinueFocused = false
    /// The list of the warning can be longer than the panel. ↑ ↓ scroll it.
    private(set) var scrollOffset: CGFloat = 0
    var maxScrollOffset: CGFloat = 0

    @ObservationIgnored private var gamepadManager: GamepadManager?
    @ObservationIgnored private var profileStore: ControllerProfileStore?
    @ObservationIgnored private var onCopied: ((String) -> Void)?

    func configure(gamepadManager: GamepadManager, profileStore: ControllerProfileStore, onCopied: @escaping (String) -> Void) {
        self.gamepadManager = gamepadManager
        self.profileStore = profileStore
        self.onCopied = onCopied
    }

    // MARK: What is chosen

    /// The connected ones first.
    private var controllers: [ControllerProfile] {
        let saved = profileStore?.savedControllers ?? []
        return saved.filter(isConnected) + saved.filter { !isConnected($0) }
    }

    var source: ControllerProfile? { sourceID.flatMap { profileStore?.profile($0) } }
    var target: ControllerProfile? { targetID.flatMap { profileStore?.profile($0) } }

    var plan: ControllerCopyPlan? {
        guard let source, let target else { return nil }
        return ControllerCopyPlan(from: source, to: target, scope: scope)
    }

    func isConnected(_ profile: ControllerProfile) -> Bool {
        gamepadManager?.connectedControllers.contains { $0.profileID == profile.id } == true
    }

    var scopeName: String {
        switch scope {
        case .everything: tr("Everything", "Todo")
        case .scope(let key): name(ofScope: key)
        }
    }

    /// An app that is no longer in the Hub keeps its assignments, but only its identifier is known.
    func name(ofScope key: String) -> String {
        scopes.first { $0.key == key }?.displayName ?? key
    }

    // MARK: Opening and moving

    func open(scopeKey: String, scopes: [ControllerBindingScope]) {
        let controllers = controllers
        guard let profileStore, controllers.count > 1 else { return }
        let source = controllers.first { $0.id == profileStore.editedProfile.id } ?? controllers[0]
        sourceID = source.id
        targetID = controllers.first { $0.id != source.id }?.id
        scope = .scope(scopeKey)
        self.scopes = scopes
        focusedRow = .scope
        isWarning = false
        isPresented = true
    }

    func close() {
        isPresented = false
        isWarning = false
    }

    func handle(_ action: GamepadAction) {
        if isWarning {
            handleWarning(action)
            return
        }
        switch action {
        case .up: moveRow(-1)
        case .down: moveRow(1)
        case .left: change(focusedRow, by: -1)
        case .right: change(focusedRow, by: 1)
        case .confirm: activate(focusedRow)
        case .back, .menu: close()
        default: break
        }
    }

    private func handleWarning(_ action: GamepadAction) {
        switch action {
        case .up: scrollOffset = max(0, scrollOffset - 80)
        case .down: scrollOffset = min(maxScrollOffset, scrollOffset + 80)
        case .left: isContinueFocused = false
        case .right: isContinueFocused = true
        case .confirm: if isContinueFocused { apply() } else { close() }
        case .back, .menu: close()
        default: break
        }
    }

    private func moveRow(_ step: Int) {
        let rows = Row.allCases
        guard let index = rows.firstIndex(of: focusedRow), rows.indices.contains(index + step) else { return }
        focusedRow = rows[index + step]
    }

    func focus(_ row: Row) {
        focusedRow = row
    }

    func focusContinue(_ isFocused: Bool) {
        isContinueFocused = isFocused
    }

    func activate(_ row: Row) {
        focusedRow = row
        if row == .copy { copy() } else { change(row, by: 1) }
    }

    func change(_ row: Row, by step: Int) {
        focusedRow = row
        func neighbor<Value: Equatable>(of value: Value?, in values: [Value]) -> Value? {
            guard let index = values.firstIndex(where: { $0 == value }) else { return values.first }
            return values[(index + step + values.count) % values.count]
        }

        switch row {
        case .source:
            let previous = sourceID
            sourceID = neighbor(of: sourceID, in: controllers.map(\.id))
            if sourceID == targetID { targetID = previous }
        case .target:
            let previous = targetID
            targetID = neighbor(of: targetID, in: controllers.map(\.id))
            if targetID == sourceID { sourceID = previous }
        case .scope:
            scope = neighbor(of: scope, in: [.everything] + scopes.map { .scope($0.key) }) ?? .everything
        case .copy:
            break
        }
    }

    // MARK: Copying

    private func copy() {
        guard let plan, !plan.changes.isEmpty else { return }
        guard plan.needsWarning else {
            apply()
            return
        }
        scrollOffset = 0
        isContinueFocused = false
        isWarning = true
    }

    func apply() {
        guard let source, let target, let plan else { return }
        profileStore?.apply(plan)
        onCopied?(tr(
            "Settings copied: \(source.displayName) → \(target.displayName) · \(scopeName)",
            "Ajustes copiados: \(source.displayName) → \(target.displayName) · \(scopeName)"
        ))
        close()
    }
}

struct ControllerCopyView: View {
    let copy: ControllerCopyController
    let theme: SlumberTheme

    @State private var scrollPosition = ScrollPosition(edge: .top)

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .onTapGesture { copy.close() }

            if let source = copy.source, let target = copy.target, let plan = copy.plan {
                VStack(alignment: .leading, spacing: 16) {
                    if copy.isWarning {
                        warning(plan, source: source, target: target)
                    } else {
                        chooser(plan, source: source, target: target)
                    }
                }
                .padding(24)
                .frame(width: 600)
                .slumberMacOSPanelSurface(theme: theme, cornerRadius: 24)
            }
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
            .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    // MARK: From, to and what

    @ViewBuilder
    private func chooser(_ plan: ControllerCopyPlan, source: ControllerProfile, target: ControllerProfile) -> some View {
        header(
            icon: "doc.on.doc.fill",
            title: tr("Copy settings", "Copiar ajustes"),
            subtitle: tr("From one controller to another", "De un mando a otro")
        )

        VStack(spacing: 2) {
            controllerRow(.source, title: tr("From", "De"), profile: source)
            controllerRow(.target, title: tr("To", "A"), profile: target)
            valueRow(.scope, title: tr("What", "Qué")) {
                Text(copy.scopeName)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
            }
        }

        Text(explanation(target: target))
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)

        actionButton(
            plan.changes.isEmpty
                ? tr("Nothing to copy: the buttons both have already do the same", "Nada que copiar: los botones en común ya hacen lo mismo")
                : tr("Copy to \(target.displayName)", "Copiar a \(target.displayName)"),
            isFocused: copy.focusedRow == .copy,
            action: { copy.activate(.copy) },
            onHover: { copy.focus(.copy) }
        )
        .opacity(plan.changes.isEmpty ? 0.5 : 1)

        HStack(spacing: 16) {
            ConsoleKeycapHint(key: "↑↓", label: tr("Move", "Moverse"), theme: theme)
            ConsoleKeycapHint(key: "← →", label: tr("Change", "Cambiar"), theme: theme)
            ConsoleKeycapHint(button: .a, label: tr("Choose", "Elegir"), theme: theme, emphasized: true)
            ConsoleKeycapHint([.button(.b), .text("/ Esc")], label: tr("Close", "Cerrar"), theme: theme)
        }
    }

    private func explanation(target: ControllerProfile) -> String {
        switch copy.scope {
        case .everything:
            tr(
                "The Hub, every app, the combos, the deadzone and the pointer.",
                "El Hub, todas las apps, los combos, la zona muerta y el puntero."
            )
        case .scope(ControllerBindingScope.globalKey):
            tr(
                "The buttons and combos of the Hub. The apps also use them for the buttons they do not change.",
                "Los botones y combos del Hub. Las apps también los usan en los botones que no cambian."
            )
        case .scope:
            tr(
                "Only the buttons and combos this app changes. The others keep following the Hub settings of \(target.displayName).",
                "Solo los botones y combos que cambia esta app. Los demás siguen los ajustes del Hub de \(target.displayName)."
            )
        }
    }

    private func controllerRow(_ row: ControllerCopyController.Row, title: String, profile: ControllerProfile) -> some View {
        valueRow(row, title: title) {
            VStack(spacing: 1) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(theme.connectedIndicator)
                        .opacity(copy.isConnected(profile) ? 1 : 0.25)
                        .frame(width: 7, height: 7)
                    Text(profile.displayName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                }
                Text(([copy.isConnected(profile) ? nil : tr("Not connected", "Sin conectar"), ControllerDetailsController.summary(of: profile)])
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.textMuted)
            }
        }
    }

    private func valueRow<Content: View>(
        _ row: ControllerCopyController.Row,
        title: String,
        @ViewBuilder value: () -> Content
    ) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(theme.textSecondary)
                .frame(width: 48, alignment: .leading)
            arrow("chevron.left") { copy.change(row, by: -1) }
            value()
                .lineLimit(1)
                .frame(maxWidth: .infinity)
            arrow("chevron.right") { copy.change(row, by: 1) }
        }
        .padding(.horizontal, 12)
        .frame(height: 50)
        .contentShape(Rectangle())
        .slumberMacOSGroupedRow(theme: theme, isFocused: copy.focusedRow == row)
        .onTapGesture { copy.activate(row) }
        .onHover { if $0 { copy.focus(row) } }
    }

    private func arrow(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(theme.accentPrimary)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Warning

    @ViewBuilder
    private func warning(_ plan: ControllerCopyPlan, source: ControllerProfile, target: ControllerProfile) -> some View {
        header(
            icon: "exclamationmark.triangle.fill",
            title: tr("Before copying", "Antes de copiar"),
            subtitle: "\(source.displayName) → \(target.displayName) · \(copy.scopeName)"
        )

        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 14) {
                buttonSection(
                    tr("Missing on \(target.displayName)", "Faltan en \(target.displayName)"),
                    buttons: plan.missing,
                    note: tr("They are not copied.", "No se copian.")
                )
                buttonSection(
                    tr("Extra on \(target.displayName)", "Sobran en \(target.displayName)"),
                    buttons: plan.extra,
                    note: tr("They stay as they are.", "Se quedan como están.")
                )
                changeSection(tr("Deleted from \(target.displayName)", "Se borra de \(target.displayName)"), changes: plan.removed)
                changeSection(tr("Changes on \(target.displayName)", "Cambia en \(target.displayName)"), changes: plan.replaced)
                changeSection(tr("Not copied", "No se copia"), changes: plan.notCopied, showsOld: false)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollPosition($scrollPosition)
        .onScrollGeometryChange(for: CGFloat.self) { max(0, $0.contentSize.height - $0.containerSize.height) } action: { _, height in
            copy.maxScrollOffset = height
        }
        .onChange(of: copy.scrollOffset) { _, offset in
            withAnimation(.easeOut(duration: 0.14)) { scrollPosition.scrollTo(y: offset) }
        }
        .frame(maxHeight: 380)
        .fixedSize(horizontal: false, vertical: true)

        HStack(spacing: 10) {
            actionButton(tr("Cancel", "Cancelar"), isFocused: !copy.isContinueFocused, action: copy.close) { copy.focusContinue(false) }
            actionButton(tr("Continue", "Continuar"), isFocused: copy.isContinueFocused, action: copy.apply) { copy.focusContinue(true) }
        }

        HStack(spacing: 16) {
            if copy.maxScrollOffset > 0 {
                ConsoleKeycapHint(key: "↑↓", label: tr("See more", "Ver más"), theme: theme)
            }
            ConsoleKeycapHint(key: "← →", label: tr("Move", "Moverse"), theme: theme)
            ConsoleKeycapHint(button: .a, label: tr("Choose", "Elegir"), theme: theme, emphasized: true)
            ConsoleKeycapHint([.button(.b), .text("/ Esc")], label: tr("Cancel", "Cancelar"), theme: theme)
        }
    }

    @ViewBuilder
    private func buttonSection(_ title: String, buttons: [MappableControllerButton], note: String) -> some View {
        if !buttons.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                sectionTitle(title)
                HStack(spacing: 6) {
                    ForEach(buttons) { button in
                        Text(button.badge)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(theme.textPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(theme.surfacePill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                Text(note)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
            }
        }
    }

    @ViewBuilder
    private func changeSection(_ title: String, changes: [ControllerCopyPlan.Change], showsOld: Bool = true) -> some View {
        if !changes.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                sectionTitle("\(title) (\(changes.count))")
                ForEach(changes.indices, id: \.self) { index in
                    let change = changes[index]
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text([change.scopeKey.map(copy.name(ofScope:)), change.label].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.textPrimary)
                            .frame(width: 190, alignment: .leading)
                        Text((showsOld ? [change.old, change.new] : [change.new]).compactMap { $0 }.joined(separator: " → "))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .heavy))
            .tracking(1.0)
            .textCase(.uppercase)
            .foregroundStyle(theme.textMuted)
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
