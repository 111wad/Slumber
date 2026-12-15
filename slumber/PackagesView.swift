import AppKit
import SwiftUI

enum PackagesFocusItem: Equatable, Hashable, Sendable {
    case checkUpdates
    case scanSupportedApps
    case plexHTPCPackage
    case vacuumTubePackage
    case youtubePackage
    case braveTVPackage
    case spotifyModulePackage
    case spotifastPackage
    case spotifyOfficialPackage
    case infusePackage
    case steamPackage
    case addCustomApp
}

struct PackagesView: View {
    let packageManager: PackageManagerService
    let launcher: AppLauncherService
    let theme: SlumberTheme
    @Binding var focusedItem: PackagesFocusItem
    let onBack: () -> Void

    var body: some View {
        ZStack {
            SlumberBackdrop(theme: theme)

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 52)
                    .padding(.top, 28)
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
                        VStack(alignment: .leading, spacing: 24) {
                            updatesSection
                            optimizedPackagesSection
                            customAppsSection
                        }
                        .padding(.horizontal, 52)
                        .padding(.vertical, 8)
                    }
                    .onChange(of: focusedItem) { _, target in
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(target, anchor: .center)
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
                    onCancel: { packageManager.cancelPendingInstall() },
                    onConfirm: { Task { await packageManager.confirmPendingInstall() } }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .onAppear {
            packageManager.refreshLocalStatus()
            launcher.refreshInstalledApps()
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
                Text("Gestor de Paquetes")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)

                Text("Instala apps optimizadas para Slumber (con aviso de peso), busca actualizaciones y añade tus propias apps")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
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
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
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
            }

            if let progress = packageManager.downloadProgress {
                ProgressView(value: progress, total: 1.0)
                    .tint(theme.accentPrimary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(theme.borderElevated, lineWidth: 1)
        )
    }

    private func statusMessageBanner(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(theme.accentPrimary)
            Text(text)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.textPrimary)
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(theme.surfacePill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.borderSubtle, lineWidth: 1)
        )
    }

    // MARK: - Sections

    private var updatesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Actualizaciones y detección", systemImage: "arrow.triangle.2.circlepath.circle.fill")

            packageRow(
                title: packageManager.isCheckingUpdates ? "Buscando actualizaciones…" : "Buscar actualizaciones",
                subtitle: "Comprueba rápidamente si hay versiones nuevas para tus apps instaladas (Plex HTPC, Plex Server, VacuumTube, Spotifast e Infuse)",
                systemImage: "sparkles",
                badge: packageManager.availableUpdates.isEmpty
                    ? (packageManager.isCheckingUpdates ? "Buscando" : "Comprobar")
                    : "\(packageManager.availableUpdates.count) disp.",
                focusTarget: .checkUpdates
            ) {
                Task { await packageManager.checkForUpdates() }
            }
            .id(PackagesFocusItem.checkUpdates)

            packageRow(
                title: "Detectar apps compatibles",
                subtitle: "Abre la ventana de comprobación instantánea (sin escanear tu disco): YouTube, Spotify/Spotifast, Infuse, Plex HTPC y Steam",
                systemImage: "sparkle.magnifyingglass",
                badge: "Escanear",
                focusTarget: .scanSupportedApps
            ) {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                    launcher.refreshInstalledApps()
                    packageManager.presentDetectionModal(trigger: .manual)
                }
            }
            .id(PackagesFocusItem.scanSupportedApps)
        }
    }

    private var optimizedPackagesSection: some View {
        let plexHTPCBadge: String = if let update = packageManager.availableUpdates[.plexHTPC] {
            "Actualizar v\(update)"
        } else if let version = packageManager.installedPlexHTPCVersion {
            "Instalado · v\(version)"
        } else {
            "Descargar"
        }

        let plexHTPCSubtitle: String = if let version = packageManager.installedPlexHTPCVersion {
            "Detectado en /Applications (v\(version)) · Opciones de Plex Server disponibles con View (-) sobre Plex en el Hub"
        } else {
            "Versión oficial de Plex diseñada para TV y manejo 100% con mando"
        }

        let vacuumBadge: String = if let update = packageManager.availableUpdates[.vacuumTube] {
            "Actualizar v\(update)"
        } else if let version = packageManager.installedVacuumTubeVersion {
            "Instalado · v\(version)"
        } else {
            "Descargar"
        }

        let braveBadge: String = if let version = packageManager.installedBraveVersion {
            "Detectado · v\(version)"
        } else {
            "Descargar"
        }

        let spotifastBadge: String = if let update = packageManager.availableUpdates[.spotifast] {
            "Actualizar v\(update)"
        } else if let version = packageManager.installedSpotifastVersion {
            "Detectado · v\(version)"
        } else {
            "Descargar"
        }

        let spotifyOfficialBadge: String = if let version = packageManager.installedSpotifyOfficialVersion {
            "Detectado · v\(version)"
        } else {
            "Web oficial"
        }

        let infuseBadge: String = if let update = packageManager.availableUpdates[.infuse] {
            "Actualizar v\(update)"
        } else if let version = packageManager.installedInfuseVersion {
            "Instalado · v\(version)"
        } else if launcher.isInstalled(.infuse) {
            "Instalado"
        } else {
            "App Store"
        }

        let steamBadge: String = if let version = packageManager.installedSteamVersion {
            "Instalado · v\(version)"
        } else if launcher.isInstalled(.steamBigPicture) {
            "Instalado"
        } else {
            "Descargar"
        }

        return VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Paquetes optimizados para Slumber", systemImage: "shippingbox.fill")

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
                title: "VacuumTube (Recomendado · YouTube + AdBlock)",
                subtitle: packageManager.installedVacuumTubeVersion != nil
                    ? "Detectado en tu Mac · Opción recomendada para YouTube (cambia de motor con View (-) sobre YouTube)"
                    : "No viene preinstalado · Opción recomendada de YouTube TV para macOS ARM64 con AdBlock, SponsorBlock y mando gestionado",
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
                title: "YouTube Integrado + AdBlock nativo (Opcional)",
                subtitle: packageManager.isIntegratedYouTubeInstalled
                    ? "Módulo WKWebView activado (0 MB extra) · Pulsa para desactivar o cambia de motor con View (-) en YouTube"
                    : "No instalado de fábrica · Módulo web opcional (0 MB extra) con bloqueo de anuncios WebKit",
                systemImage: "play.rectangle.fill",
                brandColor: Color(hex: 0xE62117),
                badge: packageManager.isIntegratedYouTubeInstalled ? "Instalado" : "Instalar (0 MB)",
                focusTarget: .youtubePackage
            ) {
                Task { await packageManager.preparePackage(.youtubeTV) }
            }
            .id(PackagesFocusItem.youtubePackage)

            packageRow(
                title: "Brave TV (Brave Browser + Shields)",
                subtitle: packageManager.installedBraveVersion != nil
                    ? "Detectado en tu Mac · Se lanza en modo YouTube TV con Shields y perfil aislado"
                    : "No viene preinstalado · Instala Brave Browser ARM64 oficial para usar YouTube TV con Shields",
                systemImage: "shield.lefthalf.filled",
                iconImage: launcher.icon(forBundleIDs: [AppLauncherService.braveBundleID], appBundleName: "Brave Browser.app"),
                brandColor: Color(hex: 0xFB542B),
                badge: braveBadge,
                focusTarget: .braveTVPackage
            ) {
                Task { await packageManager.preparePackage(.braveTV) }
            }
            .id(PackagesFocusItem.braveTVPackage)

            packageRow(
                title: "Spotify Consola (Recomendado · Premium)",
                subtitle: packageManager.isSpotifyModuleInstalled
                    ? "Módulo nativo 10-foot activado (0 MB extra) · Usa Spotifast, Spotify o cualquier dispositivo Connect sin modificarlos"
                    : "No instalado de fábrica · Interfaz nativa de Spotify navegable con mando dentro de Slumber (0 MB extra)",
                systemImage: "waveform",
                brandColor: Color(hex: 0x1DB954),
                badge: packageManager.isSpotifyModuleInstalled ? "Instalado" : "Instalar (0 MB)",
                focusTarget: .spotifyModulePackage
            ) {
                Task { await packageManager.preparePackage(.spotifyModule) }
            }
            .id(PackagesFocusItem.spotifyModulePackage)

            packageRow(
                title: "Spotifast (Motor de audio Spotify · Rust)",
                subtitle: packageManager.installedSpotifastVersion != nil
                    ? "Detectado en tu Mac · Slumber puede iniciarlo en segundo plano para Spotify Consola"
                    : "No viene preinstalado · Cliente ligero basado en librespot (requiere Spotify Premium)",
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
                title: "Spotify oficial (Motor de audio macOS)",
                subtitle: packageManager.installedSpotifyOfficialVersion != nil
                    ? "Detectado en tu Mac · Slumber puede usarlo oculto como receptor Spotify Connect sin parchearlo"
                    : "No viene preinstalado · Descargar desde spotify.com",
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
                    ? "Detectado en /Applications sin escanear disco · Pantalla completa forzada + mando y puntero de rescate"
                    : "No instalado · Abrir ficha oficial en el Mac App Store",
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
                    ? "Detectado en /Applications · Lanzamiento directo en Big Picture con passthrough estricto"
                    : "No instalado · Descargar instalador oficial de Valve",
                systemImage: "gamecontroller.fill",
                iconImage: launcher.icon(for: .steamBigPicture),
                brandColor: Color(hex: 0x1B64B0),
                badge: steamBadge,
                focusTarget: .steamPackage
            ) {
                Task { await packageManager.preparePackage(.steam) }
            }
            .id(PackagesFocusItem.steamPackage)
        }
    }

    private var customAppsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Tus aplicaciones personalizadas", systemImage: "plus.app.fill")

            packageRow(
                title: "Añadir una app del Mac al Hub",
                subtitle: "Elige cualquier .app de /Applications para abrirla desde Slumber a pantalla completa",
                systemImage: "folder.badge.plus",
                badge: "+ Añadir",
                focusTarget: .addCustomApp
            ) {
                packageManager.addCustomAppWithPanel()
            }
            .id(PackagesFocusItem.addCustomApp)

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
                                .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(theme.textPrimary)
                            Text(customApp.appPath)
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(theme.textMuted)
                        }

                        Spacer()

                        Button {
                            packageManager.removeCustomApp(id: customApp.id)
                        } label: {
                            Text("Quitar")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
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
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(theme.borderSubtle, lineWidth: 1)
                    )
                }
            }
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
            if let iconImage {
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
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isFocused ? theme.activeBadgeBackground : theme.surfacePill)
                        .frame(width: 44, height: 44)
                    Image(systemName: systemImage)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                }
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

            Text(badge)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(isFocused ? theme.activeBadgeBackground : theme.surfacePill, in: Capsule())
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
        .shadow(color: isFocused ? theme.focusGlow : .clear, radius: isFocused ? 14 : 0, y: isFocused ? 4 : 0)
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
            ConsoleKeycapHint(key: "↑↓", label: "Navegar", theme: theme)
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
