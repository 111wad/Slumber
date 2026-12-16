import AppKit
import SwiftUI

struct AppOptionActionItem: Identifiable {
    let id: Int
    let title: String
    let subtitle: String
    let systemImage: String
    let trailingLabel: String
    let perform: () -> Void
}

struct AppOptionsView: View {
    let item: HubAppItem
    @Bindable var settings: AppSettingsStore
    let packageManager: PackageManagerService
    let launcher: AppLauncherService
    let accessibilityControl: AccessibilityControlService
    let displayMode: ActiveDisplayMode
    let orderedHubItems: [HubAppItem]
    @Binding var focusedIndex: Int
    let onOpenApp: () -> Void
    let onHubItemsReordered: (Int, String) -> Void
    let onStartReordering: (HubAppItem) -> Void
    let onClose: () -> Void

    @State private var cachedPlexResolution: String?
    private let coverStore = HubCoverStore.shared

    private var theme: SlumberTheme { settings.theme }

    private var actions: [AppOptionActionItem] {
        var result: [AppOptionActionItem]
        switch item.action {
        case .launchExternal(.plex):
            let serverStatus = packageManager.isPlexServerRunning ? "En ejecución" : "Detenido"
            let serverVersion = packageManager.installedPlexServerVersion.map { "v\($0)" } ?? "No instalado"
            let serverUpdateNote = packageManager.availableUpdates[.plexMediaServer].map { "Actualización v\($0)" } ?? "Comprobar"
            let htpcStatus = packageManager.installedPlexHTPCVersion.map { "v\($0)" } ?? "Instalar"

            var items = [
                AppOptionActionItem(
                    id: 0,
                    title: packageManager.isPlexServerRunning ? "Apagar Plex Media Server" : "Iniciar Plex Media Server",
                    subtitle: "Estado actual: \(serverStatus) (\(serverVersion)) · Pulsa A para alternar",
                    systemImage: packageManager.isPlexServerRunning ? "power.circle.fill" : "server.rack",
                    trailingLabel: packageManager.isPlexServerRunning ? "Activo · Apagar" : "Apagado · Iniciar",
                    perform: { packageManager.togglePlexMediaServer() }
                ),
                AppOptionActionItem(
                    id: 1,
                    title: "Actualizar bibliotecas (Update Libraries)",
                    subtitle: "Escanea nuevas películas y series en tu Plex Server local y refresca el recuento",
                    systemImage: "arrow.triangle.2.circlepath",
                    trailingLabel: "Actualizar",
                    perform: { Task { await packageManager.refreshPlexLibraries() } }
                ),
                AppOptionActionItem(
                    id: 2,
                    title: "Actualizar Plex Media Server",
                    subtitle: "Consulta e instala la última versión oficial de Plex Media Server (con aviso de peso)",
                    systemImage: "arrow.down.circle.fill",
                    trailingLabel: serverUpdateNote,
                    perform: { Task { await packageManager.preparePackage(.plexMediaServer) } }
                ),
                AppOptionActionItem(
                    id: 3,
                    title: packageManager.installedPlexHTPCVersion != nil ? "Actualizar Plex HTPC" : "Instalar Plex HTPC",
                    subtitle: "Cliente oficial de Plex para TV con control nativo por mando",
                    systemImage: "tv.and.mediabox",
                    trailingLabel: htpcStatus,
                    perform: { Task { await packageManager.preparePackage(.plexHTPC) } }
                ),
            ]

            if launcher.isPlexHTPCInstalled {
                let interfaceResolution = cachedPlexResolution
                let resolutionLabel: String
                let resolutionSubtitle: String
                switch interfaceResolution {
                case "4K":
                    resolutionLabel = "4K · 3840×2160"
                    resolutionSubtitle = "Interfaz 4K. Las bandas superior e inferior son por la interfaz 16:9 de Plex en esta pantalla 16:10; Plex no ofrece un ajuste para quitarlas sin deformar o recortar. Pulsa para abrir Plex HTPC."
                case "FHD":
                    resolutionLabel = "FHD · 1080p"
                    resolutionSubtitle = "Plex está dibujando la interfaz en 1080p, que puede verse borrosa al ampliarse en una pantalla Retina. Cambia Ajustes > Avanzado > Resolución a 4K. Pulsa para abrir Plex HTPC."
                case "HD":
                    resolutionLabel = "HD · 720p"
                    resolutionSubtitle = "Plex está dibujando la interfaz en 720p. Cambia Ajustes > Avanzado > Resolución a 4K para mayor nitidez. Pulsa para abrir Plex HTPC."
                case "Auto":
                    resolutionLabel = "Automática"
                    resolutionSubtitle = "Plex elige automáticamente la resolución de su interfaz. Para nitidez máxima en una pantalla 4K, selecciona 4K en Ajustes > Avanzado > Resolución. Pulsa para abrir Plex HTPC."
                default:
                    resolutionLabel = "Revisar ajuste"
                    resolutionSubtitle = "No se pudo leer la resolución de interfaz. Revísala en Plex HTPC > Ajustes > Avanzado > Resolución. Pulsa para abrir Plex HTPC."
                }

                items.append(
                    AppOptionActionItem(
                        id: 4,
                        title: "Resolución de interfaz Plex HTPC",
                        subtitle: resolutionSubtitle,
                        systemImage: interfaceResolution == "4K" ? "display.2" : "exclamationmark.display",
                        trailingLabel: resolutionLabel,
                        perform: {
                            onClose()
                            Task { _ = await launcher.launch(.plex, autoStartPlexServer: false, forceFullScreen: false) }
                        }
                    )
                )
            }
            result = items

        case .openYouTubeTV:
            let vacuumStatus = packageManager.installedVacuumTubeVersion.map { "v\($0)" } ?? "Instalar"
            let selectedEngineLabel = settings.youtubeEnginePreference?.shortLabel ?? "Sin elegir"
            let openTitle = settings.youtubeEnginePreference.map { "Abrir YouTube (\($0.shortLabel))" } ?? "Abrir / Configurar YouTube"
            result = [
                AppOptionActionItem(
                    id: 0,
                    title: "Motor de YouTube",
                    subtitle: "Ninguno viene instalado de fábrica · Recomendamos VacuumTube; también puedes instalar YouTube Integrado (0 MB) o Brave TV",
                    systemImage: "cpu.fill",
                    trailingLabel: selectedEngineLabel,
                    perform: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.youtubeEnginePreference = settings.youtubeEnginePreference?.next ?? .vacuumTube
                        }
                    }
                ),
                AppOptionActionItem(
                    id: 1,
                    title: "Bloqueador de anuncios nativo (Integrado)",
                    subtitle: settings.isIntegratedYouTubeInstalled
                        ? "Reglas WebKit + salto automático ligero para el motor integrado"
                        : "Solo aplica si instalas el módulo opcional YouTube Integrado en Paquetes",
                    systemImage: "shield.lefthalf.filled",
                    trailingLabel: settings.youtubeAdBlockerEnabled ? "Activado" : "Desactivado",
                    perform: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.youtubeAdBlockerEnabled.toggle()
                        }
                    }
                ),
                AppOptionActionItem(
                    id: 2,
                    title: packageManager.installedVacuumTubeVersion != nil ? "Actualizar VacuumTube" : "Instalar VacuumTube (Recomendado)",
                    subtitle: "No viene preinstalado · Cliente open-source de YouTube TV con AdBlock, SponsorBlock, DeArrow y mando gestionado",
                    systemImage: "arrow.down.app.fill",
                    trailingLabel: vacuumStatus,
                    perform: { Task { await packageManager.preparePackage(.vacuumTube) } }
                ),
                AppOptionActionItem(
                    id: 3,
                    title: openTitle,
                    subtitle: settings.youtubeEnginePreference != nil
                        ? "Lanza YouTube usando el motor seleccionado arriba (si falta, abre Paquetes)"
                        : "Detecta si ya tienes uno instalado o abre Paquetes para elegirlo",
                    systemImage: "play.fill",
                    trailingLabel: "Abrir",
                    perform: {
                        onClose()
                        onOpenApp()
                    }
                ),
            ]

        case .openSpotify:
            let receiverLabel: String = if let chosen = settings.spotifyAudioReceiver {
                chosen.shortLabel
            } else if launcher.isSpotifastInstalled {
                "Auto (Spotifast)"
            } else if launcher.isSpotifyOfficialInstalled {
                "Auto (Spotify)"
            } else {
                "Auto (Connect)"
            }
            let spotifastLabel = packageManager.installedSpotifastVersion.map { "Abrir (v\($0))" } ?? "Instalar"
            result = [
                AppOptionActionItem(
                    id: 0,
                    title: "Motor de audio en este Mac",
                    subtitle: "Se arranca oculto en segundo plano si no hay otro dispositivo Spotify Connect activo",
                    systemImage: "hifispeaker.fill",
                    trailingLabel: receiverLabel,
                    perform: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.spotifyAudioReceiver = settings.spotifyAudioReceiver?.next ?? .spotifast
                        }
                    }
                ),
                AppOptionActionItem(
                    id: 1,
                    title: launcher.isSpotifastInstalled ? "Abrir Spotifast (escritorio)" : "Instalar Spotifast",
                    subtitle: launcher.isSpotifastInstalled
                        ? "Lanza directamente la app Spotifast en pantalla completa"
                        : "Cliente Spotify ligero en Rust (librespot · Premium)",
                    systemImage: "bolt.circle.fill",
                    trailingLabel: spotifastLabel,
                    perform: {
                        if launcher.isSpotifastInstalled {
                            onClose()
                            _ = launcher.launchSpotifyExternalApp(preference: .spotifast, forceFullScreen: settings.forceExternalAppsFullScreen)
                        } else {
                            Task { await packageManager.preparePackage(.spotifast) }
                        }
                    }
                ),
                AppOptionActionItem(
                    id: 2,
                    title: settings.isSpotifyModuleInstalled ? "Desactivar Spotify Consola" : "Instalar Spotify Consola (0 MB)",
                    subtitle: "Módulo nativo 10-foot de Slumber (no modifica tus apps instaladas)",
                    systemImage: "waveform",
                    trailingLabel: settings.isSpotifyModuleInstalled ? "Instalado" : "Instalar",
                    perform: { Task { await packageManager.preparePackage(.spotifyModule) } }
                ),
                AppOptionActionItem(
                    id: 3,
                    title: "Abrir Spotify Consola",
                    subtitle: "Interfaz nativa estilo TV/consola controlable al 100 % con mando",
                    systemImage: "play.fill",
                    trailingLabel: "Abrir",
                    perform: {
                        onClose()
                        onOpenApp()
                    }
                ),
            ]

        case .launchExternal(.infuse):
            result = [
                AppOptionActionItem(
                    id: 0,
                    title: "Forzar pantalla completa al abrir",
                    subtitle: "Pasa Infuse a pantalla completa nativa automáticamente al abrirlo",
                    systemImage: "arrow.up.left.and.arrow.down.right",
                    trailingLabel: settings.forceExternalAppsFullScreen ? "Activado" : "Desactivado",
                    perform: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.forceExternalAppsFullScreen.toggle()
                        }
                    }
                ),
                AppOptionActionItem(
                    id: 1,
                    title: "Permiso de Accesibilidad de macOS",
                    subtitle: accessibilityControl.isAccessibilityGranted
                        ? "Concedido · Mando, puntero con stick derecho y giroscopio opcional para Infuse"
                        : "Pendiente · Obligatorio para pantalla completa forzada y mando dentro de Infuse",
                    systemImage: accessibilityControl.isAccessibilityGranted ? "checkmark.shield.fill" : "hand.raised.fill",
                    trailingLabel: accessibilityControl.isAccessibilityGranted ? "Concedido" : "Activar",
                    perform: { accessibilityControl.requestAccessibilityPermission() }
                ),
                AppOptionActionItem(
                    id: 2,
                    title: "Ratón con giroscopio para Infuse",
                    subtitle: !accessibilityControl.isAccessibilityGranted
                        ? "Requiere el permiso de Accesibilidad de la opción anterior. Stick derecho = puntero; cruceta = flechas."
                        : settings.infuseGyroMouseEnabled
                            ? "Activado · Inclina el 8BitDo Ultimate 2 para mover el puntero. El stick derecho también funciona."
                            : "Desactivado · La cruceta navega con flechas y el stick derecho mueve el puntero. Pulsa para añadir control por giro.",
                    systemImage: "gyroscope",
                    trailingLabel: !accessibilityControl.isAccessibilityGranted
                        ? "Requiere permiso"
                        : settings.infuseGyroMouseEnabled ? "Activado" : "Desactivado",
                    perform: {
                        guard accessibilityControl.isAccessibilityGranted else {
                            accessibilityControl.requestAccessibilityPermission()
                            return
                        }
                        settings.infuseGyroMouseEnabled.toggle()
                    }
                ),
                AppOptionActionItem(
                    id: 3,
                    title: "Abrir Infuse",
                    subtitle: "Cruceta = flechas · A = Enter · Stick derecho = puntero · Perfil Infuse en Ajustes > Mandos para remapear acciones.",
                    systemImage: "play.fill",
                    trailingLabel: "Abrir",
                    perform: {
                        onClose()
                        onOpenApp()
                    }
                ),
            ]

        case .launchCustomApp(let customApp):
            result = [
                AppOptionActionItem(
                    id: 0,
                    title: "Abrir \(customApp.name)",
                    subtitle: customApp.appPath,
                    systemImage: "play.fill",
                    trailingLabel: "Abrir",
                    perform: {
                        onClose()
                        onOpenApp()
                    }
                ),
                AppOptionActionItem(
                    id: 1,
                    title: "Forzar pantalla completa al abrir",
                    subtitle: "Aplica pantalla completa automática mediante Accesibilidad",
                    systemImage: "arrow.up.left.and.arrow.down.right",
                    trailingLabel: settings.forceExternalAppsFullScreen ? "Activado" : "Desactivado",
                    perform: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.forceExternalAppsFullScreen.toggle()
                        }
                    }
                ),
                AppOptionActionItem(
                    id: 2,
                    title: "Quitar del Hub",
                    subtitle: "Elimina este acceso directo del menú principal (no desinstala la app del Mac)",
                    systemImage: "trash",
                    trailingLabel: "Quitar",
                    perform: {
                        packageManager.removeCustomApp(id: customApp.id)
                        onClose()
                    }
                ),
            ]

        default:
            result = [
                AppOptionActionItem(
                    id: 0,
                    title: "Abrir \(item.title)",
                    subtitle: item.action == .launchExternal(.steamBigPicture)
                        ? "Modo passthrough estricto: Slumber no interfiere con Steam Input ni juegos"
                        : "Acceso directo desde Slumber",
                    systemImage: "play.fill",
                    trailingLabel: "Abrir",
                    perform: {
                        onClose()
                        onOpenApp()
                    }
                ),
            ]
        }

        let dockCount = displayMode.hubColumnCount
        let isPinned = settings.isPinnedInDock(item.id)
        let currentIndex = orderedHubItems.firstIndex(where: { $0.id == item.id }) ?? 0
        result.append(
            AppOptionActionItem(
                id: result.count,
                title: isPinned ? "Quitar del Dock de favoritos" : "Fijar en el Dock principal",
                subtitle: isPinned
                    ? "Fijada en la posición #\(currentIndex + 1) del Dock · Pulsa para bajarla debajo del Dock"
                    : "La coloca en las primeras plazas del Dock superior con icono de chincheta (máx. \(dockCount))",
                systemImage: isPinned ? "pin.slash.fill" : "pin.fill",
                trailingLabel: isPinned ? "Fijada · #\(currentIndex + 1)" : "Fijar",
                perform: {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        if let outcome = settings.togglePinInDock(item.id, orderedItems: orderedHubItems, dockCount: dockCount) {
                            let message: String
                            if outcome.isPinned {
                                if let displaced = outcome.displacedTitle {
                                    message = "\(item.title) fijada en el Dock (#\(outcome.newIndex + 1)) · \(displaced) pasó abajo"
                                } else {
                                    message = "\(item.title) fijada en el Dock (#\(outcome.newIndex + 1))"
                                }
                            } else {
                                message = "\(item.title) quitada del Dock"
                            }
                            onHubItemsReordered(outcome.newIndex, message)
                        }
                    }
                }
            )
        )
        result.append(
            AppOptionActionItem(
                id: result.count,
                title: "Organizar y mover en el Hub",
                subtitle: "Activa el modo móvil: mueve libremente con ↑↓←→ o arrastra con el ratón (subir a la fila superior la fija en el Dock). También puedes mantener pulsado A en el Hub.",
                systemImage: "arrow.up.and.down.and.arrow.left.and.right",
                trailingLabel: "Organizar",
                perform: {
                    onClose()
                    onStartReordering(item)
                }
            )
        )

        let activeThemeAppearance: HubCoverAppearance = theme.usesLightCovers ? .light : .dark
        for row in coverStore.optionRows(for: item.id) {
            switch row {
            case .add(let appearance):
                let isCurrentThemeMode = appearance == activeThemeAppearance
                result.append(
                    AppOptionActionItem(
                        id: result.count,
                        title: "Añadir carátula · \(appearance.label)",
                        subtitle: "\(isCurrentThemeMode ? "Se usa con tu tema actual · " : "Se aplica al cambiar a un tema \(appearance.shortLabel.lowercased()) · ")Ideal: \(HubCoverStore.recommendedResolutionSummary). Se guarda copia interna e incluye al exportar.",
                        systemImage: appearance.systemImage,
                        trailingLabel: "+ \(appearance.shortLabel)",
                        perform: {
                            coverStore.pickCover(for: item.id, title: item.title, appearance: appearance)
                        }
                    )
                )
            case .select(let appearance):
                let count = coverStore.savedCovers(for: item.id, appearance: appearance).count
                result.append(
                    AppOptionActionItem(
                        id: result.count,
                        title: "Carátula \(appearance.adjective) activa",
                        subtitle: "Alterna con A o ←→ entre la básica y tus \(count) carátula(s) guardada(s) para \(appearance.label.lowercased())",
                        systemImage: "photo.on.rectangle.angled",
                        trailingLabel: coverStore.activeCoverSummary(for: item.id, appearance: appearance),
                        perform: {
                            coverStore.cycleCover(for: item.id, appearance: appearance, step: 1)
                        }
                    )
                )
            case .delete(let appearance):
                result.append(
                    AppOptionActionItem(
                        id: result.count,
                        title: "Eliminar carátula \(appearance.adjective) seleccionada",
                        subtitle: "Borra solo esta imagen de \(appearance.label.lowercased()) (el resto del historial y la básica se mantienen)",
                        systemImage: "trash",
                        trailingLabel: "Eliminar",
                        perform: {
                            coverStore.deleteActiveCover(for: item.id, appearance: appearance)
                            focusedIndex = max(0, focusedIndex - 1)
                        }
                    )
                )
            }
        }
        return result
    }

    var actionCount: Int { actions.count }

    private nonisolated static func readPlexHTPCInterfaceResolution() -> String? {
        let configURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Plex HTPC/plex.ini")
        guard let config = try? String(contentsOf: configURL, encoding: .utf8),
              let line = config.components(separatedBy: .newlines)
                .first(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("Resolution=") }) else {
            return nil
        }
        return line
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "Resolution=", with: "")
    }

    func triggerFocusedAction() {
        guard actions.indices.contains(focusedIndex) else { return }
        actions[focusedIndex].perform()
    }

    var body: some View {
        ZStack {
            Color.black.opacity(theme.isLight ? 0.30 : 0.68)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)

            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Opciones · \(item.title)")
                            .font(theme.titleFont(size: 24, weight: .semibold))
                            .tracking(-0.4)
                            .foregroundStyle(theme.textPrimary)

                        Text("Ajustes propios de esta aplicación")
                            .font(.system(size: 13, weight: .medium, design: .default))
                            .foregroundStyle(theme.textSecondary)
                    }

                    Spacer()

                    Button("Cerrar (B)", action: onClose)
                        .buttonStyle(.plain)
                        .font(.system(size: 12.5, weight: .semibold, design: .default))
                        .foregroundStyle(theme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .slumberMacOSPillSurface(theme: theme)
                }

                if packageManager.isBusy {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            ProgressView().controlSize(.small).tint(theme.accentPrimary)
                            Text(packageManager.busyStatusText)
                                .font(.system(size: 12.5, weight: .semibold, design: .default))
                                .foregroundStyle(theme.textPrimary)
                            Spacer()
                            if let speed = packageManager.downloadSpeedText {
                                Text(speed)
                                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(theme.accentPrimary)
                            }
                        }
                        if let progress = packageManager.downloadProgress {
                            ProgressView(value: progress, total: 1.0).tint(theme.accentPrimary)
                        }
                    }
                    .padding(12)
                    .slumberMacOSCalloutSurface(theme: theme, cornerRadius: 14)
                } else if let status = packageManager.statusBanner,
                          item.action == .launchExternal(.plex) || item.action == .openYouTubeTV {
                    Text(status)
                        .font(.system(size: 12.5, weight: .medium, design: .default))
                        .foregroundStyle(theme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .slumberMacOSCalloutSurface(theme: theme, cornerRadius: 14)
                }

                // Bibliotecas activas de Plex Media Server (solo en Opciones de Plex)
                if item.action == .launchExternal(.plex) {
                    plexLibrariesPanel
                }

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 12) {
                            VStack(spacing: 2) {
                                ForEach(actions) { action in
                                    optionRow(action)
                                        .id(action.id)
                                    if action.id < actions.count - 1 {
                                        SlumberHairlineDivider(theme: theme)
                                    }
                                }
                            }
                            .padding(6)
                            .slumberMacOSGroupSurface(theme: theme, cornerRadius: 16)

                            if coverStore.hasAnySavedCovers(for: item.id) {
                                coverGalleryStrip
                                    .padding(.top, 2)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .frame(maxHeight: 400)
                    .onChange(of: focusedIndex) { _, newValue in
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(newValue, anchor: .center)
                        }
                    }
                }

                HStack(spacing: 18) {
                    ConsoleKeycapHint(key: "↑↓", label: "Mover", theme: theme)
                    ConsoleKeycapHint(key: "A", label: "Seleccionar", theme: theme, emphasized: true)
                    ConsoleKeycapHint(key: "B", label: "Cerrar", theme: theme)
                    Spacer()
                }
            }
            .padding(26)
            .frame(maxWidth: 680)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 24)

            if let confirmation = packageManager.pendingConfirmation {
                PackageConfirmationModal(
                    info: confirmation,
                    theme: theme,
                    onCancel: { packageManager.cancelPendingInstall() },
                    onConfirm: { Task { await packageManager.confirmPendingInstall() } }
                )
            }
        }
        .task(id: item.id) {
            focusedIndex = 0
            // Deja dibujar el modal en el primer fotograma antes de consultar LaunchServices / disco.
            await Task.yield()
            accessibilityControl.refreshPermissionStatus()
            await packageManager.refreshLocalStatusAsync()
            if item.action == .openYouTubeTV {
                launcher.refreshVacuumTubeStatus(accessibilityGranted: accessibilityControl.isAccessibilityGranted)
            } else if item.action == .launchExternal(.plex) {
                cachedPlexResolution = await Task.detached(priority: .userInitiated) {
                    Self.readPlexHTPCInterfaceResolution()
                }.value
                await packageManager.loadPlexLibraries()
            }
        }
    }

    private var coverGalleryStrip: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(HubCoverAppearance.allCases, id: \.self) { appearance in
                let saved = coverStore.savedCovers(for: item.id, appearance: appearance)
                if !saved.isEmpty {
                    let activeID = coverStore.activeCoverID(for: item.id, appearance: appearance)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: appearance.systemImage)
                                .font(.system(size: 10, weight: .semibold))
                            Text("HISTORIAL · \(appearance.label.uppercased()) (\(saved.count + 1))")
                                .font(.system(size: 10.5, weight: .semibold, design: .default))
                                .tracking(0.6)
                        }
                        .foregroundStyle(theme.textMuted)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                coverThumbButton(label: "Básica", isSelected: activeID == nil) {
                                    ZStack {
                                        LinearGradient(
                                            colors: appearance == .light
                                                ? [Color(hex: 0xF5F7FA), Color(hex: 0xE5EAF2)]
                                                : [Color(hex: 0x262930), Color(hex: 0x15171B)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                        Image(systemName: item.systemImage)
                                            .font(.system(size: 20, weight: .semibold))
                                            .foregroundStyle(appearance == .light ? Color(hex: 0x1E293B) : theme.accentPrimary)
                                    }
                                } action: {
                                    coverStore.selectCover(id: nil, for: item.id, appearance: appearance)
                                }

                                ForEach(saved) { cover in
                                    coverThumbButton(label: cover.label, isSelected: activeID == cover.id) {
                                        if let img = coverStore.image(for: item.id, cover: cover) {
                                            Image(nsImage: img)
                                                .resizable()
                                                .scaledToFill()
                                        } else {
                                            theme.surfacePill
                                        }
                                    } action: {
                                        coverStore.selectCover(id: cover.id, for: item.id, appearance: appearance)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                            .padding(.horizontal, 2)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private func coverThumbButton<Preview: View>(
        label: String,
        isSelected: Bool,
        @ViewBuilder preview: () -> Preview,
        action: @escaping () -> Void
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button(action: action) {
            VStack(spacing: 4) {
                preview()
                    .frame(width: 108, height: 67)
                    .clipShape(shape)
                    .overlay(
                        shape.strokeBorder(isSelected ? theme.accentPrimary : theme.borderSubtle, lineWidth: isSelected ? 2.4 : 1)
                    )
                    .overlay(alignment: .topTrailing) {
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(theme.accentPrimary)
                                .background(Circle().fill(.black.opacity(0.65)))
                                .padding(4)
                        }
                    }
                Text(label)
                    .font(.system(size: 10.5, weight: isSelected ? .bold : .medium, design: .default))
                    .foregroundStyle(isSelected ? theme.textPrimary : theme.textSecondary)
                    .lineLimit(1)
                    .frame(width: 108)
            }
        }
        .buttonStyle(.plain)
    }

    private var plexLibrariesPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Bibliotecas activas en Plex Media Server", systemImage: "books.vertical.fill")
                    .font(.system(size: 12, weight: .bold, design: .default))
                    .foregroundStyle(theme.textSecondary)
                Spacer()
                if packageManager.isLoadingPlexLibraries {
                    ProgressView().controlSize(.mini).tint(theme.accentPrimary)
                }
            }

            if packageManager.plexLibraries.isEmpty {
                Text(packageManager.isPlexServerRunning
                     ? "No se pudieron leer las bibliotecas locales (comprueba sesión en Plex Media Server en el puerto 32400)."
                     : "Plex Media Server está detenido. Pulsa «Iniciar Plex Media Server» para ver tus bibliotecas.")
                    .font(.system(size: 12, weight: .medium, design: .default))
                    .foregroundStyle(theme.textMuted)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), spacing: 8)], spacing: 8) {
                    ForEach(packageManager.plexLibraries) { lib in
                        HStack(spacing: 9) {
                            Image(systemName: lib.systemImage)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(theme.accentPrimary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(lib.title)
                                    .font(.system(size: 12.5, weight: .bold, design: .default))
                                    .foregroundStyle(theme.textPrimary)
                                    .lineLimit(1)
                                Text(lib.countLabel)
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle(theme.textSecondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(theme.backgroundBase.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
        .padding(14)
        .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(theme.borderSubtle, lineWidth: 1)
        )
    }

    private func optionRow(_ action: AppOptionActionItem) -> some View {
        let isFocused = focusedIndex == action.id
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        return HStack(spacing: 14) {
            Image(systemName: action.systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                .slumberMacOSIconBadge(theme: theme, size: 38, cornerRadius: 10, isFocused: isFocused)

            VStack(alignment: .leading, spacing: 2) {
                Text(action.title)
                    .font(.system(size: 14.5, weight: .semibold, design: .default))
                    .foregroundStyle(theme.textPrimary)
                Text(action.subtitle)
                    .font(.system(size: 12, weight: .regular, design: .default))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(2)
            }

            Spacer()

            Text(action.trailingLabel)
                .font(.system(size: 12, weight: .semibold, design: .default))
                .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .slumberMacOSPillSurface(theme: theme, isEmphasized: isFocused)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .slumberMacOSGroupedRow(theme: theme, cornerRadius: 12, isFocused: isFocused)
        .contentShape(shape)
        .onHover { hovering in
            if hovering { focusedIndex = action.id }
        }
        .onTapGesture {
            focusedIndex = action.id
            action.perform()
        }
    }
}

struct PackageConfirmationModal: View {
    let info: PendingPackageConfirmation
    let theme: SlumberTheme
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.72)
                .ignoresSafeArea()
                .onTapGesture(perform: onCancel)

            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.down.app.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(theme.accentPrimary)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Confirmar instalación")
                            .font(.system(size: 22, weight: .bold, design: .default))
                            .foregroundStyle(theme.textPrimary)
                        Text(info.title)
                            .font(.system(size: 14, weight: .semibold, design: .default))
                            .foregroundStyle(theme.accentSecondary)
                    }
                }

                Text(info.summary)
                    .font(.system(size: 13.5, weight: .medium, design: .default))
                    .foregroundStyle(theme.textSecondary)

                VStack(spacing: 8) {
                    infoLine("Versión", value: info.version)
                    infoLine("Origen oficial", value: info.sourceName)
                    infoLine("Peso de descarga", value: info.sizeText)
                    infoLine("Destino", value: info.destinationNote)
                }
                .padding(14)
                .background(theme.backgroundBase.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                HStack(spacing: 14) {
                    Spacer()

                    Button("Cancelar (B)", action: onCancel)
                        .buttonStyle(.plain)
                        .font(.system(size: 14, weight: .semibold, design: .default))
                        .foregroundStyle(theme.textPrimary)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(theme.surfacePill, in: Capsule())

                    Button("Descargar e instalar (A)", action: onConfirm)
                        .buttonStyle(.plain)
                        .font(.system(size: 14, weight: .bold, design: .default))
                        .foregroundStyle(theme.activeBadgeForeground)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(theme.activeBadgeBackground, in: Capsule())
                        .shadow(color: theme.focusGlow, radius: 12, y: 4)
                }
            }
            .padding(28)
            .frame(maxWidth: 560)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 24)
        }
    }

    private func infoLine(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12.5, weight: .semibold, design: .default))
                .foregroundStyle(theme.textMuted)
            Spacer()
            Text(value)
                .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.textPrimary)
        }
    }
}
