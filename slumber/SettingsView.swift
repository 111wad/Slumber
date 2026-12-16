import SwiftUI

enum SettingsFocusItem: Equatable, Hashable, Sendable {
    case palette(SlumberPalette)
    case toggleAnimatedBackdrops
    case cycleDisplayMode
    case toggleLaunchFullScreen
    case toggleForceExternalFullScreen
    case toggleFullScreenNow
    case requestAccessibility
    case openControllerSettings
    case chooseInstallDirectory
    case resetInstallDirectory
    case syncToICloud
    case importFromICloud
    case exportManualJSON
    case importManualJSON
    case revealICloudFolder

    static func paletteItem(for palette: SlumberPalette) -> SettingsFocusItem {
        .palette(palette)
    }
}

struct SettingsView: View {
    static let paletteColumnCount: Int = 2
    @Bindable var settings: AppSettingsStore
    let displayModeManager: DisplayModeManager
    let accessibilityControl: AccessibilityControlService
    let gamepadManager: GamepadManager
    let profileStore: ControllerProfileStore
    let packageManager: PackageManagerService
    let isFullScreen: Bool
    let toastMessage: String?
    @Binding var focusedItem: SettingsFocusItem
    let onToggleFullScreen: () -> Void
    let onOpenControllerSettings: () -> Void
    let onShowToast: (String) -> Void
    let onBack: () -> Void
    @Environment(\.slumberTopSafeInset) private var topSafeInset

    private var theme: SlumberTheme {
        settings.theme
    }

    private var activeDisplayMode: ActiveDisplayMode {
        displayModeManager.resolvedMode(for: settings.displayModePreference)
    }

    var body: some View {
        ZStack {
            SlumberBackdrop(theme: theme)

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 52)
                    .padding(.top, max(28, topSafeInset + 8))
                    .padding(.bottom, 18)

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 26) {
                            paletteSection
                            windowSection
                            controllerSection
                            storageSection
                            cloudSyncSection
                        }
                        .frame(maxWidth: 980, alignment: .leading)
                        .padding(.horizontal, 44)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                    }
                    .onChange(of: focusedItem) { _, target in
                        withAnimation(.easeOut(duration: 0.22)) {
                            proxy.scrollTo(target, anchor: .center)
                        }
                    }
                }

                Spacer(minLength: 10)

                if let toastMessage {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(theme.accentPrimary)
                        Text(toastMessage)
                            .font(.system(size: 13.5, weight: .semibold, design: .default))
                            .foregroundStyle(theme.textPrimary)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(theme.surfaceCardFocusedTop, in: Capsule())
                    .overlay(Capsule().strokeBorder(theme.accentPrimary.opacity(0.55), lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.32), radius: 12, y: 4)
                    .padding(.bottom, 10)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                footerBar
                    .padding(.horizontal, 52)
                    .padding(.bottom, 24)
            }
        }
        .onAppear {
            accessibilityControl.refreshPermissionStatus()
            displayModeManager.refreshDisplayState()
            profileStore.refreshICloudStatus()
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            Button(action: onBack) {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                    Text("Volver al Hub")
                        .font(.system(size: 14, weight: .semibold, design: .default))
                }
                .foregroundStyle(theme.textPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .slumberMacOSPillSurface(theme: theme)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text("Ajustes generales")
                    .font(theme.titleFont(size: 30, weight: .medium))
                    .tracking(-0.6)
                    .foregroundStyle(theme.textPrimary)

                Text("Paletas, modo de pantalla, permisos y mandos · Los ajustes propios de Plex o YouTube están con View (-) sobre cada app")
                    .font(.system(size: 13, weight: .medium, design: .default))
                    .foregroundStyle(theme.textSecondary)
            }

            Spacer()
        }
    }

    private var paletteSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Apariencia · Temas e interfaces", systemImage: "paintpalette.fill")

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: Self.paletteColumnCount),
                spacing: 16
            ) {
                ForEach(SlumberPalette.allCases) { palette in
                    let target = SettingsFocusItem.palette(palette)
                    paletteCard(for: palette, focusTarget: target)
                        .id(target)
                }
            }

            VStack(spacing: 2) {
                settingsRow(
                    title: "Fondos animados en movimiento",
                    subtitle: "Activa las ondas y cintas 3D a la tasa nativa de la pantalla (60/120 Hz; se pausan en segundo plano o con Reducir movimiento)",
                    systemImage: "sparkles.tv.fill",
                    focusTarget: .toggleAnimatedBackdrops,
                    action: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.animatedBackdropsEnabled.toggle()
                        }
                    }
                ) {
                    consoleTogglePill(isOn: settings.animatedBackdropsEnabled)
                }
                .id(SettingsFocusItem.toggleAnimatedBackdrops)
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 20)
            .padding(.top, 2)
        }
    }

    private func paletteCard(for palette: SlumberPalette, focusTarget: SettingsFocusItem) -> some View {
        let previewTheme = palette.theme
        let isSelected = settings.selectedPalette == palette
        let isFocused = focusedItem == focusTarget
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let previewShape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        return VStack(alignment: .leading, spacing: 12) {
            // Vista previa real del fondo procedural y la tipografía del tema
            ZStack {
                SlumberBackdrop(theme: previewTheme, animate: false, isPreview: true)
                    .drawingGroup(opaque: true)

                VStack {
                    HStack {
                        Text(palette.styleBadge)
                            .font(.system(size: 10.5, weight: .bold, design: .default))
                            .foregroundStyle(previewTheme.activeBadgeForeground)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(previewTheme.activeBadgeBackground.opacity(0.92), in: Capsule())

                        Spacer()

                        if isSelected {
                            Label("Activa", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 11, weight: .bold, design: .default))
                                .foregroundStyle(previewTheme.activeBadgeForeground)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(previewTheme.activeBadgeBackground, in: Capsule())
                        }
                    }

                    Spacer()

                    HStack(alignment: .lastTextBaseline) {
                        Text("Aa")
                            .font(previewTheme.titleFont(size: 24, weight: .bold))
                            .foregroundStyle(previewTheme.textPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 2)
                            .background(previewTheme.surfacePanel.opacity(0.86), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        Spacer()
                    }
                }
                .padding(10)
            }
            .frame(height: 86)
            .clipShape(previewShape)
            .overlay(previewShape.strokeBorder(previewTheme.borderSubtle, lineWidth: 1))

            VStack(alignment: .leading, spacing: 3) {
                Text(palette.displayName)
                    .font(previewTheme.titleFont(size: 18, weight: .bold))
                    .foregroundStyle(previewTheme.textPrimary)
                    .lineLimit(1)

                Text(palette.subtitle)
                    .font(.system(size: 11.5, weight: .medium, design: .default))
                    .foregroundStyle(previewTheme.textSecondary)
                    .lineLimit(2)
            }

            HStack(spacing: 4) {
                ForEach(palette.swatches) { swatch in
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(swatch.color)
                        .frame(height: 16)
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(previewTheme.borderSubtle, lineWidth: 0.7)
                        )
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .slumberMacOSCardSurface(theme: previewTheme, cornerRadius: 22, isFocused: isFocused || isSelected)
        .scaleEffect(isFocused ? 1.008 : 1.0)
        .animation(.easeOut(duration: 1.0 / 6.0), value: isFocused)
        .contentShape(shape)
        .onHover { hovering in
            if hovering { focusedItem = focusTarget }
        }
        .onTapGesture {
            focusedItem = focusTarget
            withAnimation(.easeInOut(duration: 0.35)) {
                settings.selectedPalette = palette
            }
        }
    }

    private var windowSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Pantalla y escala", systemImage: "display")

            VStack(spacing: 2) {
                settingsRow(
                    title: "Modo de interfaz (MacBook / TV)",
                    subtitle: "\(displayModeManager.activeScreenName) · \(displayModeManager.activeScreenDetail)",
                    systemImage: activeDisplayMode.systemImage,
                    focusTarget: .cycleDisplayMode,
                    action: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.displayModePreference = settings.displayModePreference.next
                        }
                    }
                ) {
                    actionCapsule(
                        title: settings.displayModePreference.displayLabel(detectedMode: displayModeManager.detectedMode),
                        isFocused: focusedItem == .cycleDisplayMode
                    )
                }
                .id(SettingsFocusItem.cycleDisplayMode)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: "Iniciar Slumber a pantalla completa",
                    subtitle: "Abre el Hub directamente en modo consola al arrancar",
                    systemImage: "arrow.up.left.and.arrow.down.right",
                    focusTarget: .toggleLaunchFullScreen,
                    action: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.launchInFullScreen.toggle()
                        }
                    }
                ) {
                    consoleTogglePill(isOn: settings.launchInFullScreen)
                }
                .id(SettingsFocusItem.toggleLaunchFullScreen)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: "Forzar pantalla completa al abrir apps",
                    subtitle: "Pasa automáticamente a pantalla completa Infuse, Plex HTPC y tus apps (también con View (-) + Y)",
                    systemImage: "rectangle.inset.filled.and.person.filled",
                    focusTarget: .toggleForceExternalFullScreen,
                    action: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.forceExternalAppsFullScreen.toggle()
                        }
                    }
                ) {
                    consoleTogglePill(isOn: settings.forceExternalAppsFullScreen)
                }
                .id(SettingsFocusItem.toggleForceExternalFullScreen)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: isFullScreen ? "Salir de pantalla completa" : "Entrar en pantalla completa",
                    subtitle: isFullScreen ? "Slumber está en pantalla completa nativa de macOS" : "Slumber está en modo ventana",
                    systemImage: isFullScreen ? "arrow.down.right.and.arrow.up.left" : "viewfinder",
                    focusTarget: .toggleFullScreenNow,
                    action: onToggleFullScreen
                ) {
                    actionCapsule(
                        title: isFullScreen ? "Salir" : "Activar",
                        isFocused: focusedItem == .toggleFullScreenNow
                    )
                }
                .id(SettingsFocusItem.toggleFullScreenNow)
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
        }
    }

    private var controllerSection: some View {
        let connected = gamepadManager.connectedControllers
        let controllerSubtitle: String
        if connected.isEmpty {
            controllerSubtitle = "Visor 3D, perfiles por modelo, zona muerta, puntero y botón Home · Sin mando conectado"
        } else {
            let summary = connected.map { c in
                if let b = c.battery { return "\(c.shortName) (\(b.percentage)%)" }
                if c.isWired { return "\(c.shortName) (cable)" }
                return c.shortName
            }.joined(separator: " · ")
            controllerSubtitle = "Conectados (\(connected.count)): \(summary) · Perfil \(profileStore.activeProfile.deadzone.displayName)"
        }

        let accessibilitySubtitle = accessibilityControl.isAccessibilityGranted
            ? "Concedido · Pantalla completa forzada, atajo View (-) + Y y mando + puntero de rescate en Infuse activos"
            : "Pendiente · Necesario para forzar pantalla completa en Infuse/apps externas y controlar Infuse con mando"

        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Sistema y mandos", systemImage: "gearshape.2.fill")

            VStack(spacing: 2) {
                settingsRow(
                    title: "Permiso de Accesibilidad de macOS",
                    subtitle: accessibilitySubtitle,
                    systemImage: accessibilityControl.isAccessibilityGranted ? "checkmark.shield.fill" : "hand.raised.fill",
                    focusTarget: .requestAccessibility,
                    action: {
                        accessibilityControl.requestAccessibilityPermission()
                    }
                ) {
                    actionCapsule(
                        title: accessibilityControl.isAccessibilityGranted ? "Concedido" : "Activar",
                        isFocused: accessibilityControl.isAccessibilityGranted || focusedItem == .requestAccessibility
                    )
                }
                .id(SettingsFocusItem.requestAccessibility)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: "Ajustes de Mandos y Visor 3D",
                    subtitle: controllerSubtitle,
                    systemImage: "gamecontroller.fill",
                    focusTarget: .openControllerSettings,
                    action: onOpenControllerSettings
                ) {
                    HStack(spacing: 6) {
                        Text("Configurar")
                            .font(.system(size: 12, weight: .semibold, design: .default))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(
                        focusedItem == .openControllerSettings ? theme.activeBadgeForeground : theme.textPrimary
                    )
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .slumberMacOSPillSurface(theme: theme, isEmphasized: focusedItem == .openControllerSettings)
                }
                .id(SettingsFocusItem.openControllerSettings)
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
        }
    }

    private var storageSection: some View {
        let status = packageManager.installDirectoryStatus
        let statusHint: String = if !status.isAvailable {
            "\(status.path) · Unidad desconectada. Conecta el disco o restablece a /Applications."
        } else if status.isIncompatibleFilesystem {
            "\(status.path) · Aviso: \(status.filesystemFormat ?? "FAT/exFAT") puede romper apps .app; se recomienda APFS o Mac OS Plus."
        } else {
            "\(status.path) · Válido para apps .dmg/.zip (incl. disco externo APFS). Infuse (App Store) y juegos de Steam gestionan su propia ruta."
        }

        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Almacenamiento e instalación de paquetes", systemImage: "externaldrive.fill")

            VStack(spacing: 2) {
                settingsRow(
                    title: "Carpeta de instalación de apps",
                    subtitle: statusHint,
                    systemImage: status.isExternalVolume ? "externaldrive.connected.to.line.below.fill" : "folder.fill",
                    focusTarget: .chooseInstallDirectory,
                    action: {
                        if let result = packageManager.chooseInstallDirectoryWithPanel() {
                            if result.accepted {
                                settings.customPackageInstallDirectoryPath = result.selectedPath
                            }
                            onShowToast(result.message)
                        }
                    }
                ) {
                    actionCapsule(
                        title: status.badgeLabel,
                        isFocused: focusedItem == .chooseInstallDirectory
                    )
                }
                .id(SettingsFocusItem.chooseInstallDirectory)

                if settings.customPackageInstallDirectoryPath != nil {
                    SlumberHairlineDivider(theme: theme)

                    settingsRow(
                        title: "Usar carpeta predeterminada (/Applications)",
                        subtitle: "Vuelve a instalar los nuevos paquetes en la carpeta Aplicaciones del Mac",
                        systemImage: "arrow.uturn.backward.circle.fill",
                        focusTarget: .resetInstallDirectory,
                        action: {
                            settings.customPackageInstallDirectoryPath = nil
                            if focusedItem == .resetInstallDirectory {
                                focusedItem = .chooseInstallDirectory
                            }
                            onShowToast("Carpeta de instalación restablecida a /Applications.")
                        }
                    ) {
                        actionCapsule(
                            title: "Restablecer",
                            isFocused: focusedItem == .resetInstallDirectory
                        )
                    }
                    .id(SettingsFocusItem.resetInstallDirectory)
                }
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
        }
    }

    private var cloudSyncSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Copia completa (JSON) y futura nube", systemImage: "externaldrive.badge.icloud")

            VStack(spacing: 2) {
                settingsRow(
                    title: "Guardar configuración en iCloud Drive",
                    subtitle: profileStore.lastSyncSummary,
                    systemImage: "icloud.and.arrow.up.fill",
                    focusTarget: .syncToICloud,
                    action: {
                        let message = profileStore.exportToICloudDrive(
                            settings: settings,
                            customApps: packageManager.customApps
                        )
                        onShowToast(message)
                    }
                ) {
                    actionCapsule(
                        title: profileStore.isICloudDriveAvailable ? "Guardar" : "No disp.",
                        isFocused: focusedItem == .syncToICloud
                    )
                }
                .id(SettingsFocusItem.syncToICloud)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: "Restaurar desde iCloud Drive",
                    subtitle: "Importa paletas, preferencias, orden del Dock, carátulas, perfiles de mando y apps propias desde iCloud Drive/Slumber",
                    systemImage: "icloud.and.arrow.down.fill",
                    focusTarget: .importFromICloud,
                    action: {
                        let message = profileStore.importFromICloudDrive(
                            into: settings,
                            packageManager: packageManager
                        )
                        onShowToast(message)
                    }
                ) {
                    actionCapsule(
                        title: "Restaurar",
                        isFocused: focusedItem == .importFromICloud
                    )
                }
                .id(SettingsFocusItem.importFromICloud)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: "Exportar toda la configuración (JSON)",
                    subtitle: "Incluye paletas, pantalla, orden y pines del Dock, carátulas claras/oscuras, YouTube, perfiles de mando, macros y apps propias (schema v4)",
                    systemImage: "square.and.arrow.up.fill",
                    focusTarget: .exportManualJSON,
                    action: {
                        if let message = profileStore.exportJSONWithSavePanel(
                            settings: settings,
                            customApps: packageManager.customApps
                        ) {
                            onShowToast(message)
                        }
                    }
                ) {
                    actionCapsule(
                        title: "Exportar",
                        isFocused: focusedItem == .exportManualJSON
                    )
                }
                .id(SettingsFocusItem.exportManualJSON)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: "Importar configuración completa (JSON)",
                    subtitle: "Restaura un archivo slumber-config.json (compatible con copias v1–v4; la nube automática llegará más adelante)",
                    systemImage: "square.and.arrow.down.fill",
                    focusTarget: .importManualJSON,
                    action: {
                        if let message = profileStore.importJSONWithOpenPanel(
                            into: settings,
                            packageManager: packageManager
                        ) {
                            onShowToast(message)
                        }
                    }
                ) {
                    actionCapsule(
                        title: "Importar",
                        isFocused: focusedItem == .importManualJSON
                    )
                }
                .id(SettingsFocusItem.importManualJSON)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: "Abrir carpeta Slumber en iCloud Drive",
                    subtitle: "Muestra la carpeta de sincronización en Finder",
                    systemImage: "folder.fill",
                    focusTarget: .revealICloudFolder,
                    action: {
                        profileStore.revealICloudFolderInFinder()
                    }
                ) {
                    actionCapsule(
                        title: "Finder",
                        isFocused: focusedItem == .revealICloudFolder
                    )
                }
                .id(SettingsFocusItem.revealICloudFolder)
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
        }
    }

    private func actionCapsule(title: String, isFocused: Bool) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold, design: .default))
            .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .slumberMacOSPillSurface(theme: theme, isEmphasized: isFocused)
    }

    private func settingsRow<Trailing: View>(
        title: String,
        subtitle: String,
        systemImage: String,
        focusTarget: SettingsFocusItem,
        action: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        let isFocused = focusedItem == focusTarget
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

        return HStack(spacing: 16) {
            Image(systemName: systemImage)
                .font(.system(size: 16.5, weight: .semibold))
                .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                .slumberMacOSIconBadge(theme: theme, size: 40, cornerRadius: 11, isFocused: isFocused)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold, design: .default))
                    .foregroundStyle(theme.textPrimary)

                Text(subtitle)
                    .font(.system(size: 12.5, weight: .medium, design: .default))
                    .foregroundStyle(theme.textSecondary)
            }

            Spacer()

            trailing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .slumberMacOSGroupedRow(theme: theme, cornerRadius: 14, isFocused: isFocused)
        .animation(.easeOut(duration: 1.0 / 6.0), value: isFocused)
        .contentShape(shape)
        .onHover { hovering in
            if hovering { focusedItem = focusTarget }
        }
        .onTapGesture {
            focusedItem = focusTarget
            action()
        }
    }

    private func consoleTogglePill(isOn: Bool) -> some View {
        HStack(spacing: 8) {
            Text(isOn ? "Activado" : "Desactivado")
                .font(.system(size: 12.5, weight: .semibold, design: .default))
                .foregroundStyle(isOn ? theme.textPrimary : theme.textMuted)

            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? theme.activeBadgeBackground : theme.surfacePill)
                    .frame(width: 48, height: 26)
                    .overlay(
                        Capsule()
                            .strokeBorder(isOn ? Color.clear : theme.borderSubtle, lineWidth: 1)
                    )

                Circle()
                    .fill(isOn ? theme.activeBadgeForeground : theme.textSecondary)
                    .frame(width: 20, height: 20)
                    .padding(3)
            }
        }
    }

    private func sectionTitle(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.accentSecondary)

            Text(title)
                .font(.system(size: 13, weight: .bold, design: .default))
                .tracking(1.1)
                .textCase(.uppercase)
                .foregroundStyle(theme.textSecondary)
        }
    }

    private var footerBar: some View {
        HStack(spacing: 22) {
            ConsoleKeycapHint(key: "↑↓←→", label: "Navegar", theme: theme)
            ConsoleKeycapHint(key: "A", label: "Seleccionar", theme: theme, emphasized: true)
            ConsoleKeycapHint(key: "B", label: "Volver al Hub", theme: theme)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .slumberMacOSPillSurface(theme: theme, fill: theme.surfacePanel)
    }
}
