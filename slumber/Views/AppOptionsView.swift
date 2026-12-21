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

    private var steamHomeButtonSubtitle: String {
        let home = buttonName(.home)
        guard settings.captureHomeButton else {
            return tr(
                "\(home) is left to macOS (Controllers → Home: macOS), so Slumber does not use it in Steam.",
                "\(home) queda para macOS (Mandos → Home: macOS), así que Slumber no lo usa en Steam."
            )
        }
        switch settings.steamHomeButtonBehavior {
        case .returnToSlumber:
            return tr(
                "\(home) always returns to the Hub, also with Steam in front or minimized.",
                "\(home) siempre vuelve al Hub, también con Steam delante o minimizado."
            )
        case .steamFirst:
            return tr(
                "A short press stays in Steam · hold \(home) to return · with Steam minimized it returns right away.",
                "Pulsación corta para Steam · mantén \(home) para volver · con Steam minimizado vuelve al momento."
            )
        }
    }

    private var actions: [AppOptionActionItem] {
        var result: [AppOptionActionItem]
        switch item.action {
        case .launchExternal(.plex):
            let serverStatus = packageManager.isPlexServerRunning ? tr("Running", "En ejecución") : tr("Stopped", "Detenido")
            let serverVersion = packageManager.installedPlexServerVersion.map { "v\($0)" } ?? tr("Not installed", "No instalado")
            let serverUpdateNote = packageManager.availableUpdates[.plexMediaServer].map { tr("Update v\($0)", "Actualización v\($0)") } ?? tr("Check", "Comprobar")
            let htpcStatus = packageManager.installedPlexHTPCVersion.map { "v\($0)" } ?? tr("Install", "Instalar")

            var items = [
                AppOptionActionItem(
                    id: 0,
                    title: packageManager.isPlexServerRunning
                        ? tr("Stop Plex Media Server", "Apagar Plex Media Server")
                        : tr("Start Plex Media Server", "Iniciar Plex Media Server"),
                    subtitle: tr(
                        "Current status: \(serverStatus) (\(serverVersion)) · Press \(buttonName(.a)) to toggle",
                        "Estado actual: \(serverStatus) (\(serverVersion)) · Pulsa \(buttonName(.a)) para alternar"
                    ),
                    systemImage: packageManager.isPlexServerRunning ? "power.circle.fill" : "server.rack",
                    trailingLabel: packageManager.isPlexServerRunning
                        ? tr("Active · Stop", "Activo · Apagar")
                        : tr("Off · Start", "Apagado · Iniciar"),
                    perform: { packageManager.togglePlexMediaServer() }
                ),
                AppOptionActionItem(
                    id: 1,
                    title: tr("Update Libraries", "Actualizar bibliotecas (Update Libraries)"),
                    subtitle: tr(
                        "Scans for new movies and shows on your local Plex Server and refreshes counts",
                        "Escanea nuevas películas y series en tu Plex Server local y refresca el recuento"
                    ),
                    systemImage: "arrow.triangle.2.circlepath",
                    trailingLabel: tr("Refresh", "Actualizar"),
                    perform: { Task { await packageManager.refreshPlexLibraries() } }
                ),
                AppOptionActionItem(
                    id: 2,
                    title: tr("Update Plex Media Server", "Actualizar Plex Media Server"),
                    subtitle: tr(
                        "Checks and installs the latest official Plex Media Server release (with download size prompt)",
                        "Consulta e instala la última versión oficial de Plex Media Server (con aviso de peso)"
                    ),
                    systemImage: "arrow.down.circle.fill",
                    trailingLabel: serverUpdateNote,
                    perform: { Task { await packageManager.preparePackage(.plexMediaServer) } }
                ),
                AppOptionActionItem(
                    id: 3,
                    title: packageManager.installedPlexHTPCVersion != nil
                        ? tr("Update Plex HTPC", "Actualizar Plex HTPC")
                        : tr("Install Plex HTPC", "Instalar Plex HTPC"),
                    subtitle: tr(
                        "Official Plex TV client with native gamepad navigation",
                        "Cliente oficial de Plex para TV con control nativo por mando"
                    ),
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
                    resolutionSubtitle = tr(
                        "4K interface. Top and bottom bars are due to Plex's fixed 16:9 UI on this 16:10 display; Plex offers no native setting to remove them without stretching or cropping. Press to open Plex HTPC.",
                        "Interfaz 4K. Las bandas superior e inferior son por la interfaz 16:9 de Plex en esta pantalla 16:10; Plex no ofrece un ajuste para quitarlas sin deformar o recortar. Pulsa para abrir Plex HTPC."
                    )
                case "FHD":
                    resolutionLabel = "FHD · 1080p"
                    resolutionSubtitle = tr(
                        "Plex is rendering its UI at 1080p, which can look blurry on a Retina display. Change Settings > Advanced > Resolution to 4K. Press to open Plex HTPC.",
                        "Plex está dibujando la interfaz en 1080p, que puede verse borrosa al ampliarse en una pantalla Retina. Cambia Ajustes > Avanzado > Resolución a 4K. Pulsa para abrir Plex HTPC."
                    )
                case "HD":
                    resolutionLabel = "HD · 720p"
                    resolutionSubtitle = tr(
                        "Plex is rendering its UI at 720p. Change Settings > Advanced > Resolution to 4K for crisp sharpness. Press to open Plex HTPC.",
                        "Plex está dibujando la interfaz en 720p. Cambia Ajustes > Avanzado > Resolución a 4K para mayor nitidez. Pulsa para abrir Plex HTPC."
                    )
                case "Auto":
                    resolutionLabel = tr("Automatic", "Automática")
                    resolutionSubtitle = tr(
                        "Plex picks its UI resolution automatically. For maximum sharpness on a Retina/4K screen, select 4K in Settings > Advanced > Resolution. Press to open Plex HTPC.",
                        "Plex elige automáticamente la resolución de su interfaz. Para nitidez máxima en una pantalla 4K, selecciona 4K en Ajustes > Avanzado > Resolución. Pulsa para abrir Plex HTPC."
                    )
                default:
                    resolutionLabel = tr("Check setting", "Revisar ajuste")
                    resolutionSubtitle = tr(
                        "Could not read UI resolution. Check it in Plex HTPC > Settings > Advanced > Resolution. Press to open Plex HTPC.",
                        "No se pudo leer la resolución de interfaz. Revísala en Plex HTPC > Ajustes > Avanzado > Resolución. Pulsa para abrir Plex HTPC."
                    )
                }

                items.append(
                    AppOptionActionItem(
                        id: 4,
                        title: tr("Plex HTPC Interface Resolution", "Resolución de interfaz Plex HTPC"),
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
            let vacuumStatus = packageManager.installedVacuumTubeVersion.map { "v\($0)" } ?? tr("Install", "Instalar")
            let selectedEngineLabel = settings.youtubeEnginePreference?.shortLabel ?? tr("Not chosen", "Sin elegir")
            let openTitle = settings.youtubeEnginePreference.map {
                tr("Open YouTube (\($0.shortLabel))", "Abrir YouTube (\($0.shortLabel))")
            } ?? tr("Open / Set Up YouTube", "Abrir / Configurar YouTube")
            result = [
                AppOptionActionItem(
                    id: 0,
                    title: tr("YouTube Engine", "Motor de YouTube"),
                    subtitle: tr(
                        "None come preinstalled · VacuumTube recommended; you can also install Integrated YouTube (0 MB) or Brave TV",
                        "Ninguno viene instalado de fábrica · Recomendamos VacuumTube; también puedes instalar YouTube Integrado (0 MB) o Brave TV"
                    ),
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
                    title: tr("Native AdBlocker (Integrated)", "Bloqueador de anuncios nativo (Integrado)"),
                    subtitle: settings.isIntegratedYouTubeInstalled
                        ? tr(
                            "WebKit content rules + lightweight auto-skip for the integrated engine",
                            "Reglas WebKit + salto automático ligero para el motor integrado"
                        )
                        : tr(
                            "Only applies if you enable the optional Integrated YouTube module in Packages",
                            "Solo aplica si instalas el módulo opcional YouTube Integrado en Paquetes"
                        ),
                    systemImage: "shield.lefthalf.filled",
                    trailingLabel: settings.youtubeAdBlockerEnabled ? tr("On", "Activado") : tr("Off", "Desactivado"),
                    perform: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.youtubeAdBlockerEnabled.toggle()
                        }
                    }
                ),
                AppOptionActionItem(
                    id: 2,
                    title: packageManager.installedVacuumTubeVersion != nil
                        ? tr("Update VacuumTube", "Actualizar VacuumTube")
                        : tr("Install VacuumTube (Recommended)", "Instalar VacuumTube (Recomendado)"),
                    subtitle: tr(
                        "Not preinstalled · Open-source YouTube TV client with AdBlock, SponsorBlock, DeArrow, and managed gamepad",
                        "No viene preinstalado · Cliente open-source de YouTube TV con AdBlock, SponsorBlock, DeArrow y mando gestionado"
                    ),
                    systemImage: "arrow.down.app.fill",
                    trailingLabel: vacuumStatus,
                    perform: { Task { await packageManager.preparePackage(.vacuumTube) } }
                ),
                AppOptionActionItem(
                    id: 3,
                    title: openTitle,
                    subtitle: settings.youtubeEnginePreference != nil
                        ? tr(
                            "Launches YouTube using the engine selected above (opens Packages if missing)",
                            "Lanza YouTube usando el motor seleccionado arriba (si falta, abre Paquetes)"
                        )
                        : tr(
                            "Detects any installed option or opens Packages so you can choose one",
                            "Detecta si ya tienes uno instalado o abre Paquetes para elegirlo"
                        ),
                    systemImage: "play.fill",
                    trailingLabel: tr("Open", "Abrir"),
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
            let spotifastLabel = packageManager.installedSpotifastVersion.map {
                tr("Open (v\($0))", "Abrir (v\($0))")
            } ?? tr("Install", "Instalar")
            let hubIconChoices = launcher.availableSpontrolHubIcons
            let hubIcon = hubIconChoices.contains(settings.spontrolHubIcon) ? settings.spontrolHubIcon : .spontrol
            result = [
                AppOptionActionItem(
                    id: 0,
                    title: tr("Audio Engine on This Mac", "Motor de audio en este Mac"),
                    subtitle: tr(
                        "Launches hidden in the background if no other Spotify Connect device is active",
                        "Se arranca oculto en segundo plano si no hay otro dispositivo Spotify Connect activo"
                    ),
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
                    title: launcher.isSpotifastInstalled
                        ? tr("Open Spotifast (Desktop)", "Abrir Spotifast (escritorio)")
                        : tr("Install Spotifast", "Instalar Spotifast"),
                    subtitle: launcher.isSpotifastInstalled
                        ? tr("Launches the standalone Spotifast app in full screen", "Lanza directamente la app Spotifast en pantalla completa")
                        : tr("Lightweight Rust Spotify client (librespot · Premium)", "Cliente Spotify ligero en Rust (librespot · Premium)"),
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
                    title: settings.isSpotifyModuleInstalled
                        ? tr("Disable Spontrol", "Desactivar Spontrol")
                        : tr(
                            "Install Spontrol (\(PackageManagerService.spontrolSizeText))",
                            "Instalar Spontrol (\(PackageManagerService.spontrolSizeText))"
                        ),
                    subtitle: tr(
                        "Native 10-foot Slumber module for Spotify (never modifies your installed apps)",
                        "Módulo nativo 10-foot de Slumber para Spotify (no modifica tus apps instaladas)"
                    ),
                    systemImage: "waveform",
                    trailingLabel: settings.isSpotifyModuleInstalled ? tr("Installed", "Instalado") : tr("Install", "Instalar"),
                    perform: { Task { await packageManager.preparePackage(.spotifyModule) } }
                ),
                AppOptionActionItem(
                    id: 3,
                    title: tr("Hub Icon", "Icono en el Hub"),
                    subtitle: hubIconChoices.count > 1
                        ? tr(
                            "Cycle with \(buttonName(.a)) or ←→ between Spontrol and the icons of your installed apps",
                            "Alterna con \(buttonName(.a)) o ←→ entre Spontrol y los iconos de tus apps instaladas"
                        )
                        : tr(
                            "Install Spotify or Spotifast to use its icon on this tile",
                            "Instala Spotify o Spotifast para usar su icono en esta tarjeta"
                        ),
                    systemImage: "app.fill",
                    trailingLabel: hubIcon.label,
                    perform: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.cycleSpontrolHubIcon(step: 1, available: hubIconChoices)
                        }
                    }
                ),
                AppOptionActionItem(
                    id: 4,
                    title: tr("Open Spontrol", "Abrir Spontrol"),
                    subtitle: tr(
                        "Native TV/console interface 100% controllable with a gamepad",
                        "Interfaz nativa estilo TV/consola controlable al 100 % con mando"
                    ),
                    systemImage: "play.fill",
                    trailingLabel: tr("Open", "Abrir"),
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
                    title: tr("Force Full Screen on Launch", "Forzar pantalla completa al abrir"),
                    subtitle: tr(
                        "Automatically switches Infuse to full screen when launched",
                        "Pasa Infuse a pantalla completa nativa automáticamente al abrirlo"
                    ),
                    systemImage: "arrow.up.left.and.arrow.down.right",
                    trailingLabel: settings.forceExternalAppsFullScreen ? tr("On", "Activado") : tr("Off", "Desactivado"),
                    perform: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.forceExternalAppsFullScreen.toggle()
                        }
                    }
                ),
                AppOptionActionItem(
                    id: 1,
                    title: tr("macOS Accessibility Permission", "Permiso de Accesibilidad de macOS"),
                    subtitle: accessibilityControl.isAccessibilityGranted
                        ? tr(
                            "Granted · Gamepad, right-stick cursor, and optional gyroscope for Infuse",
                            "Concedido · Mando, puntero con stick derecho y giroscopio opcional para Infuse"
                        )
                        : tr(
                            "Pending · Required for forced full screen and gamepad control inside Infuse",
                            "Pendiente · Obligatorio para pantalla completa forzada y mando dentro de Infuse"
                        ),
                    systemImage: accessibilityControl.isAccessibilityGranted ? "checkmark.shield.fill" : "hand.raised.fill",
                    trailingLabel: accessibilityControl.isAccessibilityGranted ? tr("Granted", "Concedido") : tr("Enable", "Activar"),
                    perform: { accessibilityControl.requestAccessibilityPermission() }
                ),
                AppOptionActionItem(
                    id: 2,
                    title: tr("Gyroscope Mouse for Infuse", "Ratón con giroscopio para Infuse"),
                    subtitle: !accessibilityControl.isAccessibilityGranted
                        ? tr(
                            "Requires Accessibility permission above. Right stick = pointer; D-pad = arrow keys.",
                            "Requiere el permiso de Accesibilidad de la opción anterior. Stick derecho = puntero; cruceta = flechas."
                        )
                        : settings.infuseGyroMouseEnabled
                            ? tr(
                                "On · Tilt your 8BitDo Ultimate 2 to move the pointer. Right stick also works.",
                                "Activado · Inclina el 8BitDo Ultimate 2 para mover el puntero. El stick derecho también funciona."
                            )
                            : tr(
                                "Off · D-pad navigates with arrows and right stick moves the pointer. Press to enable tilt control.",
                                "Desactivado · La cruceta navega con flechas y el stick derecho mueve el puntero. Pulsa para añadir control por giro."
                            ),
                    systemImage: "gyroscope",
                    trailingLabel: !accessibilityControl.isAccessibilityGranted
                        ? tr("Needs permission", "Requiere permiso")
                        : settings.infuseGyroMouseEnabled ? tr("On", "Activado") : tr("Off", "Desactivado"),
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
                    title: tr("Open Infuse", "Abrir Infuse"),
                    subtitle: tr(
                        "D-pad = arrows · A = Enter · Right stick = pointer · Infuse profile in Settings > Controllers to remap actions.",
                        "Cruceta = flechas · A = Enter · Stick derecho = puntero · Perfil Infuse en Ajustes > Mandos para remapear acciones."
                    ),
                    systemImage: "play.fill",
                    trailingLabel: tr("Open", "Abrir"),
                    perform: {
                        onClose()
                        onOpenApp()
                    }
                ),
            ]

        case .launchExternal(.steamBigPicture):
            result = [
                AppOptionActionItem(
                    id: 0,
                    title: tr("\(buttonName(.home)) Button in Steam", "Botón \(buttonName(.home)) en Steam"),
                    subtitle: steamHomeButtonSubtitle,
                    systemImage: "house.circle.fill",
                    trailingLabel: settings.steamHomeButtonBehavior.label,
                    perform: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.steamHomeButtonBehavior = settings.steamHomeButtonBehavior.next
                        }
                    }
                ),
                AppOptionActionItem(
                    id: 1,
                    title: tr("Open \(item.title)", "Abrir \(item.title)"),
                    subtitle: tr(
                        "Strict passthrough mode: Slumber never interferes with Steam Input or games",
                        "Modo passthrough estricto: Slumber no interfiere con Steam Input ni juegos"
                    ),
                    systemImage: "play.fill",
                    trailingLabel: tr("Open", "Abrir"),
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
                    title: tr("Open \(customApp.name)", "Abrir \(customApp.name)"),
                    subtitle: customApp.appPath,
                    systemImage: "play.fill",
                    trailingLabel: tr("Open", "Abrir"),
                    perform: {
                        onClose()
                        onOpenApp()
                    }
                ),
                AppOptionActionItem(
                    id: 1,
                    title: tr("Force Full Screen on Launch", "Forzar pantalla completa al abrir"),
                    subtitle: tr(
                        "Applies automatic full screen via Accessibility",
                        "Aplica pantalla completa automática mediante Accesibilidad"
                    ),
                    systemImage: "arrow.up.left.and.arrow.down.right",
                    trailingLabel: settings.forceExternalAppsFullScreen ? tr("On", "Activado") : tr("Off", "Desactivado"),
                    perform: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.forceExternalAppsFullScreen.toggle()
                        }
                    }
                ),
                AppOptionActionItem(
                    id: 2,
                    title: tr("Remove from Hub", "Quitar del Hub"),
                    subtitle: tr(
                        "Removes this shortcut from the main grid (does not uninstall the app from your Mac)",
                        "Elimina este acceso directo del menú principal (no desinstala la app del Mac)"
                    ),
                    systemImage: "trash",
                    trailingLabel: tr("Remove", "Quitar"),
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
                    title: tr("Open \(item.title)", "Abrir \(item.title)"),
                    subtitle: tr("Direct shortcut from Slumber", "Acceso directo desde Slumber"),
                    systemImage: "play.fill",
                    trailingLabel: tr("Open", "Abrir"),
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
                title: isPinned
                    ? tr("Unpin from Favorites Dock", "Quitar del Dock de favoritos")
                    : tr("Pin to Main Dock", "Fijar en el Dock principal"),
                subtitle: isPinned
                    ? tr(
                        "Pinned at Dock slot #\(currentIndex + 1) · Press to move below the Dock",
                        "Fijada en la posición #\(currentIndex + 1) del Dock · Pulsa para bajarla debajo del Dock"
                    )
                    : tr(
                        "Places it in the top Dock row with a pin badge (max \(dockCount))",
                        "La coloca en las primeras plazas del Dock superior con icono de chincheta (máx. \(dockCount))"
                    ),
                systemImage: isPinned ? "pin.slash.fill" : "pin.fill",
                trailingLabel: isPinned ? tr("Pinned · #\(currentIndex + 1)", "Fijada · #\(currentIndex + 1)") : tr("Pin", "Fijar"),
                perform: {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        if let outcome = settings.togglePinInDock(item.id, orderedItems: orderedHubItems, dockCount: dockCount) {
                            let message: String
                            if outcome.isPinned {
                                if let displaced = outcome.displacedTitle {
                                    message = tr(
                                        "\(item.title) pinned to Dock (#\(outcome.newIndex + 1)) · \(displaced) moved below",
                                        "\(item.title) fijada en el Dock (#\(outcome.newIndex + 1)) · \(displaced) pasó abajo"
                                    )
                                } else {
                                    message = tr(
                                        "\(item.title) pinned to Dock (#\(outcome.newIndex + 1))",
                                        "\(item.title) fijada en el Dock (#\(outcome.newIndex + 1))"
                                    )
                                }
                            } else {
                                message = tr("\(item.title) unpinned from Dock", "\(item.title) quitada del Dock")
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
                title: tr("Organize & Move on Hub", "Organizar y mover en el Hub"),
                subtitle: tr(
                    "Enables jiggle mode: move freely with ↑↓←→ or drag with the mouse (moving into the top row pins it to the Dock). You can also hold A on the Hub.",
                    "Activa el modo móvil: mueve libremente con ↑↓←→ o arrastra con el ratón (subir a la fila superior la fija en el Dock). También puedes mantener pulsado A en el Hub."
                ),
                systemImage: "arrow.up.and.down.and.arrow.left.and.right",
                trailingLabel: tr("Organize", "Organizar"),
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
                let modePrefix = isCurrentThemeMode
                    ? tr("Used with your current theme · ", "Se usa con tu tema actual · ")
                    : tr(
                        "Applied when switching to a \(appearance.shortLabel.lowercased()) theme · ",
                        "Se aplica al cambiar a un tema \(appearance.shortLabel.lowercased()) · "
                    )
                result.append(
                    AppOptionActionItem(
                        id: result.count,
                        title: tr("Add Cover · \(appearance.label)", "Añadir carátula · \(appearance.label)"),
                        subtitle: tr(
                            "\(modePrefix)Ideal: \(HubCoverStore.recommendedResolutionSummary). Stored internally and included in backups.",
                            "\(modePrefix)Ideal: \(HubCoverStore.recommendedResolutionSummary). Se guarda copia interna e incluye al exportar."
                        ),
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
                        title: tr("Active \(appearance.adjective) cover", "Carátula \(appearance.adjective) activa"),
                        subtitle: tr(
                            "Cycle with A or ←→ between the default cover and your \(count) saved cover(s) for \(appearance.label.lowercased())",
                            "Alterna con A o ←→ entre la básica y tus \(count) carátula(s) guardada(s) para \(appearance.label.lowercased())"
                        ),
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
                        title: tr("Delete Selected \(appearance.shortLabel) Cover", "Eliminar carátula \(appearance.adjective) seleccionada"),
                        subtitle: tr(
                            "Deletes only this \(appearance.label.lowercased()) image (your remaining history and default cover are preserved)",
                            "Borra solo esta imagen de \(appearance.label.lowercased()) (el resto del historial y la básica se mantienen)"
                        ),
                        systemImage: "trash",
                        trailingLabel: tr("Delete", "Eliminar"),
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
                        Text(tr("Options · \(item.title)", "Opciones · \(item.title)"))
                            .font(theme.titleFont(size: 24, weight: .semibold))
                            .tracking(-0.4)
                            .foregroundStyle(theme.textPrimary)

                        Text(tr("Per-application settings", "Ajustes propios de esta aplicación"))
                            .font(.system(size: 13, weight: .medium, design: .default))
                            .foregroundStyle(theme.textSecondary)
                    }

                    Spacer()

                    Button(tr("Close (B)", "Cerrar (B)"), action: onClose)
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

                // Active Plex Media Server libraries (only in Plex Options)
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
                    ConsoleKeycapHint(key: "↑↓", label: tr("Move", "Mover"), theme: theme)
                    ConsoleKeycapHint(button: .a, label: tr("Select", "Seleccionar"), theme: theme, emphasized: true)
                    ConsoleKeycapHint(button: .b, label: tr("Close", "Cerrar"), theme: theme)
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
            // Let the modal draw on the first frame before querying LaunchServices / disk.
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
                            Text(
                                tr(
                                    "HISTORY · \(appearance.label.uppercased()) (\(saved.count + 1))",
                                    "HISTORIAL · \(appearance.label.uppercased()) (\(saved.count + 1))"
                                )
                            )
                                .font(.system(size: 10.5, weight: .semibold, design: .default))
                                .tracking(0.6)
                        }
                        .foregroundStyle(theme.textMuted)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                coverThumbButton(label: tr("Default", "Básica"), isSelected: activeID == nil) {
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
                Label(tr("Active Libraries on Plex Media Server", "Bibliotecas activas en Plex Media Server"), systemImage: "books.vertical.fill")
                    .font(.system(size: 12, weight: .bold, design: .default))
                    .foregroundStyle(theme.textSecondary)
                Spacer()
                if packageManager.isLoadingPlexLibraries {
                    ProgressView().controlSize(.mini).tint(theme.accentPrimary)
                }
            }

            if packageManager.plexLibraries.isEmpty {
                Text(
                    packageManager.isPlexServerRunning
                        ? tr(
                            "Could not read local libraries (check that you're signed in to Plex Media Server on port 32400).",
                            "No se pudieron leer las bibliotecas locales (comprueba sesión en Plex Media Server en el puerto 32400)."
                        )
                        : tr(
                            "Plex Media Server is stopped. Press “Start Plex Media Server” to view your libraries.",
                            "Plex Media Server está detenido. Pulsa «Iniciar Plex Media Server» para ver tus bibliotecas."
                        )
                )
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
                        Text(tr("Confirm Installation", "Confirmar instalación"))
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
                    infoLine(tr("Version", "Versión"), value: info.version)
                    infoLine(tr("Official Source", "Origen oficial"), value: info.sourceName)
                    infoLine(tr("Download Size", "Peso de descarga"), value: info.sizeText)
                    infoLine(tr("Destination", "Destino"), value: info.destinationNote)
                }
                .padding(14)
                .background(theme.backgroundBase.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                HStack(spacing: 14) {
                    Spacer()

                    Button(tr("Cancel (B)", "Cancelar (B)"), action: onCancel)
                        .buttonStyle(.plain)
                        .font(.system(size: 14, weight: .semibold, design: .default))
                        .foregroundStyle(theme.textPrimary)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(theme.surfacePill, in: Capsule())

                    Button(tr("Download & Install (\(buttonName(.a)))", "Descargar e instalar (\(buttonName(.a)))"), action: onConfirm)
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
