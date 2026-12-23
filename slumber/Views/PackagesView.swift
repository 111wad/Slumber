import AppKit
import SwiftUI

enum PackagesFocusItem: Equatable, Hashable, Sendable {
    case checkUpdates
    case scanSupportedApps
    case plexHTPCPackage
    case kodiPackage
    case vacuumTubePackage
    case youtubePackage
    case spontrolPackage
    case spotifastPackage
    case spotifyOfficialPackage
    case infusePackage
    case steamPackage
    case moonlightPackage
    case retroarchPackage
    case pcsx2Package
    case armsx2Package
    case melondsPackage
    case addCustomApp
    /// An app the user took off the Hub, by its Hub ID.
    case hiddenHubApp(String)

    var packageID: ManagedPackageID? {
        switch self {
        case .plexHTPCPackage: .plexHTPC
        case .kodiPackage: .kodi
        case .vacuumTubePackage: .vacuumTube
        case .spontrolPackage: .spontrol
        case .spotifastPackage: .spotifast
        case .spotifyOfficialPackage: .spotifyOfficial
        case .infusePackage: .infuse
        case .steamPackage: .steam
        case .moonlightPackage: .moonlight
        case .retroarchPackage: .retroarch
        case .pcsx2Package: .pcsx2
        case .armsx2Package: .armsx2
        case .melondsPackage: .melonds
        case .checkUpdates, .scanSupportedApps, .youtubePackage, .addCustomApp, .hiddenHubApp: nil
        }
    }

    /// Rows from top to bottom. Up and down follow this order, so a new row only has to be added here.
    static func rows(hiddenHubIDs: [String]) -> [PackagesFocusItem] {
        let fixed: [PackagesFocusItem] = [
            .checkUpdates,
            .scanSupportedApps,
            .plexHTPCPackage,
            .kodiPackage,
            .vacuumTubePackage,
            .youtubePackage,
            .spontrolPackage,
            .spotifastPackage,
            .spotifyOfficialPackage,
            .infusePackage,
            .steamPackage,
            .moonlightPackage,
            .retroarchPackage,
            .pcsx2Package,
            .armsx2Package,
            .melondsPackage,
            .addCustomApp,
        ]
        return fixed + hiddenHubIDs.map { .hiddenHubApp($0) }
    }
}

struct PackagesView: View {
    let packageManager: PackageManagerService
    let launcher: AppLauncherService
    let theme: SlumberTheme
    /// Apps still installed that the user took off the Hub.
    let hiddenHubItems: [HubAppItem]
    @Binding var focusedItem: PackagesFocusItem
    let onRestoreHubItem: (HubAppItem) -> Void
    let onBack: () -> Void
    @Environment(\.slumberTopSafeInset) private var topSafeInset
    /// The rows below the window are built once the transition ends: all at once, they would delay it.
    @State private var showsAllRows = false

    var body: some View {
        ZStack {
            // Fills the window. The backdrop is in `ContentView`.
            Color.clear

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 52)
                    .padding(.top, max(28, topSafeInset + 8))
                    .padding(.bottom, 16)

                if packageManager.isBusy {
                    progressBanner
                        .padding(.horizontal, 52)
                        .padding(.bottom, 12)
                } else if let banner = packageManager.statusBanner {
                    statusMessageBanner(banner)
                        .padding(.horizontal, 52)
                        .padding(.bottom, 12)
                }

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 26) {
                            updatesSection
                            optimizedPackagesSection
                            if showsAllRows { customAppsSection }
                        }
                        .frame(maxWidth: 980, alignment: .leading)
                        .padding(.horizontal, 44)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                    }
                    .onChange(of: focusedItem) { _, target in
                        guard !showsAllRows else {
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo(target, anchor: .center)
                            }
                            return
                        }
                        // The focus moved before the whole list was built: its row may not exist until the next pass.
                        showsAllRows = true
                        Task {
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo(focusedItem, anchor: .center)
                            }
                        }
                    }
                }

                Spacer(minLength: 8)

                footerBar
                    .padding(.horizontal, 52)
                    .padding(.bottom, 24)
            }

            if let confirmation = packageManager.pendingConfirmation, !packageManager.isShowingDetectionModal {
                PackageConfirmationModal(
                    info: confirmation,
                    theme: theme,
                    removal: removalOptions(for: confirmation),
                    onCancel: { packageManager.cancelPendingInstall() },
                    onConfirm: { Task { await packageManager.confirmPendingInstall() } }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .task {
            // Once the screen is in place: looking for the apps would delay its first frame.
            guard (try? await Task.sleep(for: .slumberScreenTransition)) != nil else { return }
            showsAllRows = true
            // The new rows first; then the disk.
            guard (try? await Task.sleep(for: .milliseconds(60))) != nil else { return }
            await packageManager.refreshLocalStatusAsync()
            launcher.refreshInstalledApps()
            packageManager.refreshDiskUsage()
        }
    }

    private func removalOptions(for confirmation: PendingPackageConfirmation) -> PackageRemovalOptions? {
        guard case .uninstall = confirmation.installKind else { return nil }
        return PackageRemovalOptions(
            usage: packageManager.diskUsage[confirmation.packageID],
            deletionNote: PackageDataLocations.existing(for: confirmation.packageID).isEmpty
                ? nil
                : PackageDataLocations.deletionNote(for: confirmation.packageID),
            deletesData: Binding(
                get: { packageManager.removalDeletesData },
                set: { packageManager.removalDeletesData = $0 }
            )
        )
    }

    private func diskUsageLabel(_ total: Int64, detail: String?) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(PackageDiskUsage.text(total))
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(theme.textPrimary)
            if let detail {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.textSecondary)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
    }

    private var header: some View {
        HStack(spacing: 16) {
            Button(action: onBack) {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                    Text(tr("Back to Hub", "Volver al Hub"))
                        .font(.system(size: 14, weight: .semibold, design: .default))
                }
                .foregroundStyle(theme.textPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .slumberMacOSPillSurface(theme: theme)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Package Manager", "Gestor de Paquetes"))
                    .font(theme.titleFont(size: 30, weight: .medium))
                    .tracking(-0.6)
                    .foregroundStyle(theme.textPrimary)

                Text(
                    tr(
                        "Install apps optimized for Slumber (with download size warning), check for updates, and add your own Mac apps",
                        "Instala apps optimizadas para Slumber (con aviso de peso), busca actualizaciones y añade tus propias apps"
                    )
                )
                    .font(.system(size: 13, weight: .medium, design: .default))
                    .foregroundStyle(theme.textSecondary)
            }

            Spacer()
        }
    }

    private var progressBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                    .tint(theme.accentPrimary)

                Text(packageManager.busyStatusText)
                    .font(.system(size: 13.5, weight: .semibold, design: .default))
                    .foregroundStyle(theme.textPrimary)

                Spacer()

                if let speed = packageManager.downloadSpeedText {
                    Text(speed)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.textSecondary)
                }

                if let progress = packageManager.downloadProgress {
                    Text("\(Int(progress * 100))%")
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.accentPrimary)
                }

                if packageManager.canCancelDownload {
                    ConsoleKeycapHint(button: .menu, label: tr("Cancel", "Cancelar"), theme: theme)
                        .onTapGesture { packageManager.cancelDownload() }
                }
            }

            if let progress = packageManager.downloadProgress {
                ProgressView(value: progress, total: 1.0)
                    .tint(theme.accentPrimary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .slumberMacOSCalloutSurface(theme: theme, cornerRadius: 16)
    }

    private func statusMessageBanner(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(theme.accentPrimary)
            Text(text)
                .font(.system(size: 13, weight: .medium, design: .default))
                .foregroundStyle(theme.textPrimary)
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .slumberMacOSCalloutSurface(theme: theme, cornerRadius: 14)
    }

    // MARK: - Sections

    private var updatesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(tr("Updates & Detection", "Actualizaciones y detección"), systemImage: "arrow.triangle.2.circlepath.circle.fill")

            VStack(spacing: 2) {
                packageRow(
                    title: packageManager.isCheckingUpdates
                        ? tr("Checking for package updates…", "Buscando actualizaciones de paquetes…")
                        : tr("Check for Package Updates", "Buscar actualizaciones de paquetes"),
                    subtitle: tr(
                        "Quickly checks for newer releases of your installed apps (Plex HTPC, Plex Server, VacuumTube, Spotifast, and Infuse)",
                        "Comprueba rápidamente si hay versiones nuevas para tus apps instaladas (Plex HTPC, Plex Server, VacuumTube, Spotifast e Infuse)"
                    ),
                    systemImage: "sparkles",
                    badge: packageManager.availableUpdates.isEmpty
                        ? (packageManager.isCheckingUpdates ? tr("Checking", "Buscando") : tr("Check", "Comprobar"))
                        : tr("\(packageManager.availableUpdates.count) avail.", "\(packageManager.availableUpdates.count) disp."),
                    focusTarget: .checkUpdates
                ) {
                    Task { await packageManager.checkForUpdates() }
                }
                .id(PackagesFocusItem.checkUpdates)

                SlumberHairlineDivider(theme: theme)

                packageRow(
                    title: tr("Detect Compatible Apps", "Detectar apps compatibles"),
                    subtitle: tr(
                        "Opens the instant detection overview (without scanning your drive): YouTube, Spotify/Spotifast, Infuse, Plex HTPC, and Steam",
                        "Abre la ventana de comprobación instantánea (sin escanear tu disco): YouTube, Spotify/Spotifast, Infuse, Plex HTPC y Steam"
                    ),
                    systemImage: "sparkle.magnifyingglass",
                    badge: tr("Scan", "Escanear"),
                    focusTarget: .scanSupportedApps
                ) {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                        launcher.refreshInstalledApps()
                        packageManager.presentDetectionModal(trigger: .manual)
                    }
                }
                .id(PackagesFocusItem.scanSupportedApps)
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
        }
    }

    private var optimizedPackagesSection: some View {
        let plexHTPCBadge: String = if let update = packageManager.availableUpdates[.plexHTPC] {
            tr("Update v\(update)", "Actualizar v\(update)")
        } else if let version = packageManager.installedPlexHTPCVersion {
            tr("Installed · v\(version)", "Instalado · v\(version)")
        } else {
            tr("Download", "Descargar")
        }

        let plexHTPCSubtitle: String = if let version = packageManager.installedPlexHTPCVersion {
            tr(
                "Detected in /Applications (v\(version)) · Plex Server options available via \(buttonName(.menu)) on Plex in the Hub",
                "Detectado en /Applications (v\(version)) · Opciones de Plex Server disponibles con \(buttonName(.menu)) sobre Plex en el Hub"
            )
        } else {
            tr(
                "Official Plex TV client built for 100% gamepad navigation",
                "Versión oficial de Plex diseñada para TV y manejo 100% con mando"
            )
        }

        let vacuumBadge: String = if let update = packageManager.availableUpdates[.vacuumTube] {
            tr("Update v\(update)", "Actualizar v\(update)")
        } else if let version = packageManager.installedVacuumTubeVersion {
            tr("Installed · v\(version)", "Instalado · v\(version)")
        } else {
            tr("Download", "Descargar")
        }

        let spotifastBadge: String = if let update = packageManager.availableUpdates[.spotifast] {
            tr("Update v\(update)", "Actualizar v\(update)")
        } else if let version = packageManager.installedSpotifastVersion {
            tr("Detected · v\(version)", "Detectado · v\(version)")
        } else {
            tr("Download", "Descargar")
        }

        let spotifyOfficialBadge: String = if let version = packageManager.installedSpotifyOfficialVersion {
            tr("Detected · v\(version)", "Detectado · v\(version)")
        } else {
            tr("Official Site", "Web oficial")
        }

        let infuseBadge: String = if let update = packageManager.availableUpdates[.infuse] {
            tr("Update v\(update)", "Actualizar v\(update)")
        } else if let version = packageManager.installedInfuseVersion {
            tr("Installed · v\(version)", "Instalado · v\(version)")
        } else if launcher.isInstalled(.infuse) {
            tr("Installed", "Instalado")
        } else {
            "App Store"
        }

        let steamBadge: String = if let version = packageManager.installedSteamVersion {
            tr("Installed · v\(version)", "Instalado · v\(version)")
        } else if launcher.isInstalled(.steamBigPicture) {
            tr("Installed", "Instalado")
        } else {
            tr("Download", "Descargar")
        }

        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle(tr("Packages Optimized for Slumber", "Paquetes optimizados para Slumber"), systemImage: "shippingbox.fill")

            VStack(spacing: 2) {
            packageRow(
                title: "Plex HTPC",
                subtitle: plexHTPCSubtitle,
                systemImage: "play.tv.fill",
                iconImage: launcher.icon(forBundleIDs: [AppLauncherService.plexHTPCBundleID], appBundleName: "Plex HTPC.app"),
                brandColor: Color(hex: 0xE5A00D),
                badge: plexHTPCBadge,
                focusTarget: .plexHTPCPackage
            ) {
                Task { await packageManager.preparePackage(.plexHTPC) }
            }
            .id(PackagesFocusItem.plexHTPCPackage)

            packageRow(
                title: tr("Kodi (Media Center)", "Kodi (Centro multimedia)"),
                subtitle: packageManager.installedHubPackages[.kodi] != nil
                    ? installedSubtitle(hubItemID: "kodi")
                    : tr(
                        "Not preinstalled · Open-source media center with gamepad support, from kodi.tv",
                        "No viene preinstalado · Centro multimedia libre con soporte de mando, de kodi.tv"
                    ),
                systemImage: "play.tv",
                iconImage: launcher.icon(forBundleIDs: [HubAppItem.kodiBundleID], appBundleName: "Kodi.app"),
                brandColor: Color(hex: 0x17B2E7),
                badge: packageManager.availableUpdates[.kodi].map { tr("Update v\($0)", "Actualizar v\($0)") }
                    ?? packageManager.installedHubPackages[.kodi].map { tr("Installed · v\($0.version)", "Instalado · v\($0.version)") }
                    ?? tr("Download", "Descargar"),
                focusTarget: .kodiPackage
            ) {
                Task { await packageManager.preparePackage(.kodi) }
            }
            .id(PackagesFocusItem.kodiPackage)

            packageRow(
                title: tr("VacuumTube (Recommended · YouTube + AdBlock)", "VacuumTube (Recomendado · YouTube + AdBlock)"),
                subtitle: packageManager.installedVacuumTubeVersion != nil
                    ? tr(
                        "Detected on your Mac · Recommended option for YouTube (switch engines via \(buttonName(.menu)) on YouTube)",
                        "Detectado en tu Mac · Opción recomendada para YouTube (cambia de motor con \(buttonName(.menu)) sobre YouTube)"
                    )
                    : tr(
                        "Not preinstalled · Recommended YouTube TV client for macOS ARM64 with AdBlock, SponsorBlock, and managed gamepad",
                        "No viene preinstalado · Opción recomendada de YouTube TV para macOS ARM64 con AdBlock, SponsorBlock y mando gestionado"
                    ),
                systemImage: "play.tv.fill",
                iconImage: launcher.vacuumTubeIcon(),
                brandColor: Color(hex: 0xFF0033),
                badge: vacuumBadge,
                focusTarget: .vacuumTubePackage
            ) {
                Task { await packageManager.preparePackage(.vacuumTube) }
            }
            .id(PackagesFocusItem.vacuumTubePackage)

            packageRow(
                title: tr("Integrated YouTube + Native AdBlock (Optional)", "YouTube Integrado + AdBlock nativo (Opcional)"),
                subtitle: packageManager.isIntegratedYouTubeInstalled
                    ? tr(
                        "WKWebView module enabled (0 MB extra) · Press to disable or switch engines via \(buttonName(.menu)) on YouTube",
                        "Módulo WKWebView activado (0 MB extra) · Pulsa para desactivar o cambia de motor con \(buttonName(.menu)) en YouTube"
                    )
                    : tr(
                        "Not preinstalled · Optional web module (0 MB extra) with WebKit ad blocking",
                        "No instalado de fábrica · Módulo web opcional (0 MB extra) con bloqueo de anuncios WebKit"
                    ),
                systemImage: "play.rectangle.fill",
                brandColor: Color(hex: 0xE62117),
                badge: packageManager.isIntegratedYouTubeInstalled ? tr("Installed", "Instalado") : tr("Install (0 MB)", "Instalar (0 MB)"),
                focusTarget: .youtubePackage
            ) {
                Task { await packageManager.preparePackage(.youtubeTV) }
            }
            .id(PackagesFocusItem.youtubePackage)

            packageRow(
                title: tr("Spontrol for Spotify (Recommended · Free & Premium)", "Spontrol para Spotify (Recomendado · Free y Premium)"),
                subtitle: packageManager.installedSpontrolVersion != nil
                    ? tr(
                        "Detected on your Mac · Uses Spotifast, Spotify, or any Connect device",
                        "Detectada en tu Mac · Usa Spotifast, Spotify o cualquier dispositivo Connect"
                    )
                    : tr(
                        "Not installed · Controller-first Spotify app, downloaded from GitHub",
                        "No instalada · App de Spotify pensada para mando, se descarga de GitHub"
                    ),
                systemImage: "waveform",
                iconImage: launcher.icon(forBundleIDs: [AppLauncherService.spontrolBundleID], appBundleName: "Spontrol.app"),
                brandColor: Color(hex: 0x1DB954),
                badge: packageManager.availableUpdates[.spontrol].map { tr("Update v\($0)", "Actualizar v\($0)") }
                    ?? packageManager.installedSpontrolVersion.map { tr("Installed · v\($0)", "Instalada · v\($0)") }
                    ?? tr("Download", "Descargar"),
                focusTarget: .spontrolPackage
            ) {
                Task { await packageManager.preparePackage(.spontrol) }
            }
            .id(PackagesFocusItem.spontrolPackage)

            packageRow(
                title: tr("Spotifast (Spotify Audio Engine · Rust)", "Spotifast (Motor de audio Spotify · Rust)"),
                subtitle: packageManager.installedSpotifastVersion != nil
                    ? tr(
                        "Detected on your Mac · Slumber can launch it in the background for Spontrol",
                        "Detectado en tu Mac · Slumber puede iniciarlo en segundo plano para Spontrol"
                    )
                    : tr(
                        "Not preinstalled · Lightweight librespot-based client (requires Spotify Premium)",
                        "No viene preinstalado · Cliente ligero basado en librespot (requiere Spotify Premium)"
                    ),
                systemImage: "hifispeaker.fill",
                iconImage: launcher.icon(forBundleIDs: [AppLauncherService.spotifastBundleID], appBundleName: "Spotifast.app"),
                brandColor: Color(hex: 0x16A34A),
                badge: spotifastBadge,
                focusTarget: .spotifastPackage
            ) {
                Task { await packageManager.preparePackage(.spotifast) }
            }
            .id(PackagesFocusItem.spotifastPackage)

            packageRow(
                title: tr("Official Spotify (macOS Audio Engine)", "Spotify oficial (Motor de audio macOS)"),
                subtitle: packageManager.installedSpotifyOfficialVersion != nil
                    ? tr(
                        "Detected on your Mac · Slumber can run it hidden as a Spotify Connect receiver without patching it",
                        "Detectado en tu Mac · Slumber puede usarlo oculto como receptor Spotify Connect sin parchearlo"
                    )
                    : tr(
                        "Not preinstalled · Download from spotify.com",
                        "No viene preinstalado · Descargar desde spotify.com"
                    ),
                systemImage: "music.note",
                iconImage: launcher.icon(forBundleIDs: [AppLauncherService.spotifyBundleID], appBundleName: "Spotify.app"),
                brandColor: Color(hex: 0x1DB954),
                badge: spotifyOfficialBadge,
                focusTarget: .spotifyOfficialPackage
            ) {
                Task { await packageManager.preparePackage(.spotifyOfficial) }
            }
            .id(PackagesFocusItem.spotifyOfficialPackage)

            packageRow(
                title: "Infuse",
                subtitle: launcher.isInstalled(.infuse)
                    ? tr(
                        "Detected in /Applications without drive scan · Forced full screen + gamepad & rescue cursor",
                        "Detectado en /Applications sin escanear disco · Pantalla completa forzada + mando y puntero de rescate"
                    )
                    : tr(
                        "Not installed · Open official listing on the Mac App Store",
                        "No instalado · Abrir ficha oficial en el Mac App Store"
                    ),
                systemImage: "film.stack.fill",
                iconImage: launcher.icon(for: .infuse),
                brandColor: Color(hex: 0xFF6B1A),
                badge: infuseBadge,
                focusTarget: .infusePackage
            ) {
                Task { await packageManager.preparePackage(.infuse) }
            }
            .id(PackagesFocusItem.infusePackage)

            packageRow(
                title: "Steam Big Picture",
                subtitle: launcher.isInstalled(.steamBigPicture)
                    ? tr(
                        "Detected in /Applications · Direct Big Picture launch with strict passthrough",
                        "Detectado en /Applications · Lanzamiento directo en Big Picture con passthrough estricto"
                    )
                    : tr(
                        "Not installed · Download official Valve installer",
                        "No instalado · Descargar instalador oficial de Valve"
                    ),
                systemImage: "gamecontroller.fill",
                iconImage: launcher.icon(for: .steamBigPicture),
                brandColor: Color(hex: 0x1B64B0),
                badge: steamBadge,
                focusTarget: .steamPackage
            ) {
                Task { await packageManager.preparePackage(.steam) }
            }
            .id(PackagesFocusItem.steamPackage)

            if showsAllRows { hubPackageRows }
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
        }
    }

    /// The emulators and Moonlight: apps with a `HubPackageApp`.
    @ViewBuilder
    private var hubPackageRows: some View {
        hubPackageRow(
            .moonlight,
            title: tr("Moonlight (Game Streaming)", "Moonlight (Juegos en streaming)"),
            missingSubtitle: tr(
                "Not preinstalled · Play your PC games on this Mac; the PC needs Sunshine",
                "No viene preinstalado · Juega en este Mac a los juegos de tu PC; el PC necesita Sunshine"
            ),
            brandColor: Color(hex: 0x5C6BC0),
            focusTarget: .moonlightPackage
        )

        hubPackageRow(
            .retroarch,
            title: tr("RetroArch (Emulators)", "RetroArch (Emuladores)"),
            missingSubtitle: tr(
                "Not preinstalled · Emulators in one app; cores are downloaded inside and you add your games",
                "No viene preinstalado · Emuladores en una sola app; los cores se descargan dentro y los juegos los pones tú"
            ),
            brandColor: Color(hex: 0x7A7F87),
            focusTarget: .retroarchPackage
        )

        hubPackageRow(
            .pcsx2,
            title: tr("PCSX2 (PlayStation 2)", "PCSX2 (PlayStation 2)"),
            missingSubtitle: tr(
                "Not preinstalled · Opens in Big Picture for the controller; Intel app, needs Rosetta",
                "No viene preinstalado · Se abre en Big Picture para el mando; app Intel, necesita Rosetta"
            ),
            brandColor: Color(hex: 0x2E6DB4),
            focusTarget: .pcsx2Package
        )

        hubPackageRow(
            .armsx2,
            title: tr("ARMSX2 (PlayStation 2 · Apple Silicon)", "ARMSX2 (PlayStation 2 · Apple Silicon)"),
            missingSubtitle: tr(
                "Not preinstalled · PCSX2 fork made for Apple Silicon; opens in Big Picture for the controller",
                "No viene preinstalado · Versión de PCSX2 para Apple Silicon; se abre en Big Picture para el mando"
            ),
            brandColor: Color(hex: 0x4A7FD0),
            focusTarget: .armsx2Package
        )

        hubPackageRow(
            .melonds,
            title: tr("melonDS (Nintendo DS)", "melonDS (Nintendo DS)"),
            missingSubtitle: tr(
                "Not preinstalled · Slumber adds a controller pointer; not notarized by Apple",
                "No viene preinstalado · Slumber añade un puntero para el mando; no está notarizado por Apple"
            ),
            brandColor: Color(hex: 0x5FA84A),
            focusTarget: .melondsPackage
        )
    }

    private func installedSubtitle(hubItemID: String) -> String {
        hiddenHubItems.contains { $0.id == hubItemID }
            ? tr("Detected on your Mac · Removed from the Hub, add it back below", "Detectado en tu Mac · Quitado del Hub, vuelve a añadirlo abajo")
            : tr("Detected on your Mac · It has its own tile on the Hub", "Detectado en tu Mac · Tiene su propio mosaico en el Hub")
    }

    /// Row for a `HubPackageApp`. Its Hub tile appears once the app is installed.
    @ViewBuilder
    private func hubPackageRow(
        _ packageID: ManagedPackageID,
        title: String,
        missingSubtitle: String,
        brandColor: Color,
        focusTarget: PackagesFocusItem
    ) -> some View {
        if let app = HubPackageApp.app(for: packageID) {
            let installed = packageManager.installedHubPackages[packageID]
            packageRow(
                title: title,
                subtitle: installed != nil
                    ? installedSubtitle(hubItemID: app.id)
                    : missingSubtitle,
                systemImage: app.systemImage,
                iconImage: launcher.icon(forBundleIDs: app.bundleIDs, appBundleName: app.appBundleName),
                brandColor: brandColor,
                badge: packageManager.availableUpdates[packageID].map { tr("Update v\($0)", "Actualizar v\($0)") }
                    ?? installed.map { tr("Installed · v\($0.version)", "Instalado · v\($0.version)") }
                    ?? tr("Download", "Descargar"),
                focusTarget: focusTarget
            ) {
                Task { await packageManager.preparePackage(packageID) }
            }
            .id(focusTarget)
        }
    }

    private var customAppsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(tr("Your Custom Applications", "Tus aplicaciones personalizadas"), systemImage: "plus.app.fill")

            VStack(spacing: 2) {
            packageRow(
                title: tr("Add a Mac App to the Hub", "Añadir una app del Mac al Hub"),
                subtitle: tr(
                    "Choose any .app in /Applications to launch it from Slumber in full screen",
                    "Elige cualquier .app de /Applications para abrirla desde Slumber a pantalla completa"
                ),
                systemImage: "folder.badge.plus",
                badge: tr("+ Add", "+ Añadir"),
                focusTarget: .addCustomApp
            ) {
                packageManager.addCustomAppWithPanel()
            }
            .id(PackagesFocusItem.addCustomApp)

            ForEach(hiddenHubItems) { item in
                packageRow(
                    title: item.title,
                    subtitle: tr("Removed from the Hub · Your settings are kept", "Quitada del Hub · Se conservan sus ajustes"),
                    systemImage: item.systemImage,
                    iconImage: launcher.icon(forBundleIDs: item.appBundleIDs),
                    badge: tr("+ Add to Hub", "+ Añadir al Hub"),
                    focusTarget: .hiddenHubApp(item.id)
                ) {
                    onRestoreHubItem(item)
                }
                .id(PackagesFocusItem.hiddenHubApp(item.id))
            }

            if !packageManager.customApps.isEmpty {
                ForEach(packageManager.customApps) { customApp in
                    HStack(spacing: 14) {
                        if let icon = launcher.icon(forAppPath: customApp.appPath) {
                            Image(nsImage: icon)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 34, height: 34)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(customApp.name)
                                .font(.system(size: 14.5, weight: .semibold, design: .default))
                                .foregroundStyle(theme.textPrimary)
                            Text(customApp.appPath)
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(theme.textMuted)
                        }

                        Spacer()

                        if let size = packageManager.customAppSizes[customApp.appPath] {
                            diskUsageLabel(size, detail: nil)
                        }

                        Button {
                            packageManager.removeCustomApp(id: customApp.id)
                        } label: {
                            Text(tr("Remove", "Quitar"))
                                .font(.system(size: 12, weight: .bold, design: .default))
                                .foregroundStyle(theme.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(theme.surfacePill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .slumberMacOSGroupedRow(theme: theme, cornerRadius: 12, isFocused: false)
                }
            }
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
        }
    }

    // MARK: - Reusable Row Helper

    private func packageRow(
        title: String,
        subtitle: String,
        systemImage: String,
        iconImage: NSImage? = nil,
        brandColor: Color? = nil,
        badge: String,
        focusTarget: PackagesFocusItem,
        action: @escaping () -> Void
    ) -> some View {
        let isFocused = focusedItem == focusTarget
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

        return HStack(spacing: 16) {
            if let iconImage = iconImage ?? focusTarget.packageID?.bundledIcon {
                Image(nsImage: iconImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
            } else if let brandColor {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [brandColor, brandColor.opacity(0.72)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 44, height: 44)
                        .shadow(color: brandColor.opacity(0.35), radius: 6, y: 2)
                    Image(systemName: systemImage)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                }
            } else {
                Image(systemName: systemImage)
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                    .slumberMacOSIconBadge(theme: theme, size: 42, cornerRadius: 11, isFocused: isFocused)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15.5, weight: .semibold, design: .default))
                    .foregroundStyle(theme.textPrimary)
                Text(subtitle)
                    .font(.system(size: 12.5, weight: .regular, design: .default))
                    .foregroundStyle(theme.textSecondary)
            }

            Spacer()

            if let usage = focusTarget.packageID.flatMap({ packageManager.diskUsage[$0] }) {
                diskUsageLabel(
                    usage.total,
                    detail: usage.data > 0
                        ? tr(
                            "App \(PackageDiskUsage.text(usage.app)) · Data \(PackageDiskUsage.text(usage.data))",
                            "App \(PackageDiskUsage.text(usage.app)) · Datos \(PackageDiskUsage.text(usage.data))"
                        )
                        : nil
                )
            }

            Text(badge)
                .font(.system(size: 12, weight: .semibold, design: .default))
                .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                .slumberInstantFocusColor(isFocused)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .slumberMacOSPillSurface(theme: theme, isEmphasized: isFocused)

            if let packageID = focusTarget.packageID, packageManager.removablePackages.contains(packageID) {
                Button {
                    focusedItem = focusTarget
                    packageManager.prepareRemoval(packageID)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.textSecondary)
                        .frame(width: 30, height: 30)
                        .background(theme.surfacePill, in: Circle())
                }
                .buttonStyle(.plain)
                .help(tr("Remove", "Borrar"))
            }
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
            ConsoleKeycapHint(key: "↑↓", label: tr("Navigate", "Navegar"), theme: theme)
            ConsoleKeycapHint(button: .a, label: tr("Select", "Seleccionar"), theme: theme, emphasized: true)
            ConsoleKeycapHint(button: .b, label: tr("Back to Hub", "Volver al Hub"), theme: theme)
            if let packageID = focusedItem.packageID, packageManager.removablePackages.contains(packageID) {
                ConsoleKeycapHint(button: .menu, label: tr("Remove", "Borrar"), theme: theme)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .slumberMacOSPillSurface(theme: theme, fill: theme.surfacePanel)
    }
}
