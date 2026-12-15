import SwiftUI

enum SettingsFocusItem: Equatable, Hashable, Sendable {
    case paletteCarbonSalvia
    case paletteIndigoSol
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
        switch palette {
        case .carbonSalvia: .paletteCarbonSalvia
        case .indigoSol: .paletteIndigoSol
        }
    }
}

struct SettingsView: View {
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
                    .padding(.top, 28)
                    .padding(.bottom, 18)

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 24) {
                            paletteSection
                            windowSection
                            controllerSection
                            storageSection
                            cloudSyncSection
                        }
                        .padding(.horizontal, 52)
                        .padding(.vertical, 8)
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
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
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
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(theme.textPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(theme.surfacePill, in: Capsule())
                .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text("Ajustes generales")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)

                Text("Paletas, modo de pantalla, permisos y mandos · Los ajustes propios de Plex o YouTube están con View (-) sobre cada app")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
            }

            Spacer()
        }
    }

    private var paletteSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Apariencia · Paletas de color", systemImage: "paintpalette.fill")

            HStack(spacing: 20) {
                paletteCard(for: .carbonSalvia, focusTarget: .paletteCarbonSalvia)
                    .id(SettingsFocusItem.paletteCarbonSalvia)
                paletteCard(for: .indigoSol, focusTarget: .paletteIndigoSol)
                    .id(SettingsFocusItem.paletteIndigoSol)
            }
        }
    }

    private func paletteCard(for palette: SlumberPalette, focusTarget: SettingsFocusItem) -> some View {
        let previewTheme = palette.theme
        let isSelected = settings.selectedPalette == palette
        let isFocused = focusedItem == focusTarget
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(palette.displayName)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(previewTheme.textPrimary)

                    Text(palette.subtitle)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(previewTheme.textSecondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 10)

                if isSelected {
                    Label("Activa", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(previewTheme.activeBadgeForeground)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(previewTheme.activeBadgeBackground, in: Capsule())
                } else {
                    Text("Seleccionar")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(previewTheme.textSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(previewTheme.surfacePill, in: Capsule())
                }
            }

            HStack(spacing: 4) {
                ForEach(palette.swatches) { swatch in
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(swatch.color)
                        .frame(height: 28)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                        )
                }
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 118), spacing: 8)],
                alignment: .leading,
                spacing: 8
            ) {
                ForEach(palette.swatches) { swatch in
                    HStack(spacing: 7) {
                        Circle()
                            .fill(swatch.color)
                            .frame(width: 12, height: 12)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8)
                            )

                        VStack(alignment: .leading, spacing: 0) {
                            Text(swatch.name)
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(previewTheme.textPrimary.opacity(0.92))
                                .lineLimit(1)

                            Text(swatch.hex)
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(previewTheme.textSecondary)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(previewTheme.backgroundBase.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(
            LinearGradient(
                colors: [previewTheme.surfaceCardFocusedTop, previewTheme.backgroundBase],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: shape
        )
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: isFocused
                        ? theme.focusRingColors
                        : (isSelected ? [previewTheme.accentPrimary.opacity(0.75), previewTheme.accentSecondary.opacity(0.6)] : [previewTheme.borderSubtle, previewTheme.borderSubtle]),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: isFocused ? 2.8 : (isSelected ? 1.8 : 1)
            )
        )
        .shadow(
            color: isFocused ? theme.focusGlow : Color.black.opacity(0.22),
            radius: isFocused ? 20 : 8,
            y: isFocused ? 8 : 4
        )
        .scaleEffect(isFocused ? 1.018 : 1.0)
        .animation(.spring(response: 0.25, dampingFraction: 0.82), value: isFocused)
        .contentShape(shape)
        .onHover { hovering in
            if hovering { focusedItem = focusTarget }
        }
        .onTapGesture {
            focusedItem = focusTarget
            withAnimation(.easeInOut(duration: 0.32)) {
                settings.selectedPalette = palette
            }
        }
    }

    private var windowSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Pantalla y escala", systemImage: "display")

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
                Text(settings.displayModePreference.displayLabel(detectedMode: displayModeManager.detectedMode))
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(
                        focusedItem == .cycleDisplayMode ? theme.activeBadgeForeground : theme.textPrimary
                    )
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(
                        focusedItem == .cycleDisplayMode ? theme.activeBadgeBackground : theme.surfacePill,
                        in: Capsule()
                    )
            }
            .id(SettingsFocusItem.cycleDisplayMode)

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

            settingsRow(
                title: isFullScreen ? "Salir de pantalla completa" : "Entrar en pantalla completa",
                subtitle: isFullScreen ? "Slumber está en pantalla completa nativa de macOS" : "Slumber está en modo ventana",
                systemImage: isFullScreen ? "arrow.down.right.and.arrow.up.left" : "viewfinder",
                focusTarget: .toggleFullScreenNow,
                action: onToggleFullScreen
            ) {
                Text(isFullScreen ? "Salir" : "Activar")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(
                        focusedItem == .toggleFullScreenNow ? theme.activeBadgeForeground : theme.textPrimary
                    )
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(
                        focusedItem == .toggleFullScreenNow ? theme.activeBadgeBackground : theme.surfacePill,
                        in: Capsule()
                    )
            }
            .id(SettingsFocusItem.toggleFullScreenNow)
        }
    }

    private var controllerSection: some View {
        let batteryText = gamepadManager.activeControllerBattery.map { " · Batería \($0.percentage)%" } ?? ""
        let controllerSubtitle: String = if gamepadManager.connectedControllers.isEmpty {
            "Visor 3D, perfiles por modelo, zona muerta, puntero y botón Home · Sin mando conectado"
        } else {
            "Conectado: \(gamepadManager.activeControllerName)\(batteryText) · Perfil \(profileStore.activeProfile.deadzone.displayName)"
        }

        let accessibilitySubtitle = accessibilityControl.isAccessibilityGranted
            ? "Concedido · Pantalla completa forzada, atajo View (-) + Y y mando + puntero de rescate en Infuse activos"
            : "Pendiente · Necesario para forzar pantalla completa en Infuse/apps externas y controlar Infuse con mando"

        return VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Sistema y mandos", systemImage: "gearshape.2.fill")

            settingsRow(
                title: "Permiso de Accesibilidad de macOS",
                subtitle: accessibilitySubtitle,
                systemImage: accessibilityControl.isAccessibilityGranted ? "checkmark.shield.fill" : "hand.raised.fill",
                focusTarget: .requestAccessibility,
                action: {
                    accessibilityControl.requestAccessibilityPermission()
                }
            ) {
                Text(accessibilityControl.isAccessibilityGranted ? "Concedido" : "Activar")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(
                        (accessibilityControl.isAccessibilityGranted || focusedItem == .requestAccessibility)
                            ? theme.activeBadgeForeground
                            : theme.textPrimary
                    )
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(
                        (accessibilityControl.isAccessibilityGranted || focusedItem == .requestAccessibility)
                            ? theme.activeBadgeBackground
                            : theme.surfacePill,
                        in: Capsule()
                    )
            }
            .id(SettingsFocusItem.requestAccessibility)

            settingsRow(
                title: "Ajustes de Mandos y Visor 3D",
                subtitle: controllerSubtitle,
                systemImage: "gamecontroller.fill",
                focusTarget: .openControllerSettings,
                action: onOpenControllerSettings
            ) {
                HStack(spacing: 6) {
                    Text("Configurar")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(
                    focusedItem == .openControllerSettings ? theme.activeBadgeForeground : theme.textPrimary
                )
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    focusedItem == .openControllerSettings ? theme.activeBadgeBackground : theme.surfacePill,
                    in: Capsule()
                )
            }
            .id(SettingsFocusItem.openControllerSettings)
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

        return VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Almacenamiento e instalación de paquetes", systemImage: "externaldrive.fill")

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
    }

    private var cloudSyncSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Copia completa (JSON) y futura nube", systemImage: "externaldrive.badge.icloud")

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

            settingsRow(
                title: "Restaurar desde iCloud Drive",
                subtitle: "Importa paletas, preferencias, perfiles de mando y apps propias desde iCloud Drive/Slumber",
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

            settingsRow(
                title: "Exportar toda la configuración (JSON)",
                subtitle: "Incluye paletas, pantalla, YouTube, carpeta de instalación, botón Home, giroscopio, perfiles de mando, macros y apps propias (schema v2)",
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

            settingsRow(
                title: "Importar configuración completa (JSON)",
                subtitle: "Restaura un archivo slumber-config.json (compatible con copias v1 y v2; la nube automática llegará más adelante)",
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
    }

    private func actionCapsule(title: String, isFocused: Bool) -> some View {
        Text(title)
            .font(.system(size: 12.5, weight: .bold, design: .rounded))
            .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(isFocused ? theme.activeBadgeBackground : theme.surfacePill, in: Capsule())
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
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isFocused ? theme.activeBadgeBackground : theme.surfacePill)
                    .frame(width: 42, height: 42)

                Image(systemName: systemImage)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)

                Text(subtitle)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
            }

            Spacer()

            trailing()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(
            LinearGradient(
                colors: isFocused
                    ? [theme.surfaceCardFocusedTop, theme.surfaceCardFocusedBottom]
                    : [theme.surfaceCardTop, theme.surfaceCardBottom],
                startPoint: .leading,
                endPoint: .trailing
            ),
            in: shape
        )
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: isFocused ? theme.focusRingColors : [theme.borderSubtle, theme.borderSubtle],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: isFocused ? 2.2 : 1
            )
        )
        .shadow(
            color: isFocused ? theme.focusGlow : .clear,
            radius: isFocused ? 14 : 0,
            y: isFocused ? 5 : 0
        )
        .scaleEffect(isFocused ? 1.008 : 1.0)
        .animation(.spring(response: 0.24, dampingFraction: 0.84), value: isFocused)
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
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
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
                .font(.system(size: 13, weight: .bold, design: .rounded))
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
        .background(theme.surfacePanel, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
    }
}
