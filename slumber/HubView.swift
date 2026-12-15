import AppKit
import SwiftUI

struct HubView: View {
    let items: [HubAppItem]
    @Binding var focusedIndex: Int
    @Binding var isQuitButtonFocused: Bool
    let theme: SlumberTheme
    let displayMode: ActiveDisplayMode
    let gamepadManager: GamepadManager
    let networkMonitor: NetworkStatusMonitor
    let macBatteryMonitor: MacBatteryMonitor
    let launcher: AppLauncherService
    let packageManager: PackageManagerService
    let toastMessage: String?
    let onSelectItem: (HubAppItem) -> Void
    let onOpenAppOptions: (HubAppItem) -> Void
    let onOpenPackages: () -> Void
    let onOpenSettings: () -> Void
    let onOpenRadar: () -> Void
    let onRequestQuit: () -> Void

    private var columnCount: Int {
        displayMode.hubColumnCount
    }

    private var focusedAccent: CardAccentStyle {
        guard items.indices.contains(focusedIndex) else {
            return theme.accent(for: 0)
        }
        return theme.accent(for: items[focusedIndex].accentIndex)
    }

    var body: some View {
        GeometryReader { proxy in
            let isTV = displayMode == .tv
            let horizontalPadding = max(isTV ? 64 : 44, min(96, proxy.size.width * (isTV ? 0.065 : 0.055)))
            let gridSpacing: CGFloat = isTV ? 30 : 24
            let tileAspect: CGFloat = 1.62

            ZStack {
                SlumberBackdrop(theme: theme, focusedAccentGlow: focusedAccent.glow)

                VStack(spacing: 0) {
                    topBar
                        .padding(.horizontal, horizontalPadding)
                        .padding(.top, isTV ? 34 : 26)
                        .padding(.bottom, isTV ? 4 : 0)
                        .zIndex(10)

                    Spacer(minLength: 4)

                    ScrollViewReader { scrollProxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVGrid(
                                columns: Array(
                                    repeating: GridItem(.flexible(), spacing: gridSpacing),
                                    count: columnCount
                                ),
                                spacing: isTV ? 42 : 34
                            ) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                    AppleTVAppTile(
                                        item: item,
                                        appIcon: resolvedAppIcon(for: item),
                                        theme: theme,
                                        accent: theme.accent(for: item.accentIndex),
                                        isFocused: !isQuitButtonFocused && focusedIndex == index,
                                        tileAspect: tileAspect,
                                        isTVMode: isTV
                                    )
                                    .id(index)
                                    .onHover { hovering in
                                        if hovering && (isQuitButtonFocused || focusedIndex != index) {
                                            withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
                                                isQuitButtonFocused = false
                                                focusedIndex = index
                                            }
                                        }
                                    }
                                    .onTapGesture {
                                        isQuitButtonFocused = false
                                        focusedIndex = index
                                        onSelectItem(item)
                                    }
                                    .contextMenu {
                                        Button("Abrir \(item.title)") {
                                            isQuitButtonFocused = false
                                            focusedIndex = index
                                            onSelectItem(item)
                                        }
                                        Button("Opciones de \(item.title)…") {
                                            isQuitButtonFocused = false
                                            focusedIndex = index
                                            onOpenAppOptions(item)
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, horizontalPadding)
                            .padding(.top, isTV ? 60 : 46)
                            .padding(.bottom, isTV ? 52 : 40)
                        }
                        .scrollClipDisabled(true)
                        .onChange(of: focusedIndex) { _, newIndex in
                            withAnimation(.easeOut(duration: 0.2)) {
                                scrollProxy.scrollTo(newIndex, anchor: .center)
                            }
                        }
                    }
                    .zIndex(1)

                    Spacer(minLength: 4)

                    bottomBar
                        .padding(.horizontal, horizontalPadding)
                        .padding(.bottom, isTV ? 30 : 22)
                        .zIndex(10)
                }

                if let toastMessage {
                    VStack {
                        Spacer()
                        toastBanner(toastMessage)
                            .padding(.bottom, 84)
                    }
                    .zIndex(20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }

    private func resolvedAppIcon(for item: HubAppItem) -> NSImage? {
        switch item.action {
        case .launchExternal(let target):
            return launcher.icon(for: target)
        case .launchCustomApp(let customApp):
            return launcher.icon(forAppPath: customApp.appPath)
        case .openYouTubeTV, .openSpotify, .openPackages, .openRadar, .openSettings:
            return nil
        }
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [theme.accentPrimary, theme.accentSecondary],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 38, height: 38)
                        .shadow(color: theme.focusGlow, radius: 10, y: 3)

                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.activeBadgeForeground)
                }

                Text("Slumber")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)
            }

            Spacer()

            HStack(spacing: 10) {
                if packageManager.isBusy {
                    Button(action: onOpenPackages) {
                        downloadProgressPill
                    }
                    .buttonStyle(.plain)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }

                Button(action: onOpenRadar) {
                    controllerStatusPill
                }
                .buttonStyle(.plain)

                networkStatusPill

                if let battery = macBatteryMonitor.reading {
                    macBatteryPill(battery)
                }

                Button(action: onOpenSettings) {
                    displayModePill
                }
                .buttonStyle(.plain)

                Button(action: onOpenSettings) {
                    paletteStatusPill
                }
                .buttonStyle(.plain)

                clockPill

                quitSlumberButton
            }
        }
    }

    private var downloadProgressPill: some View {
        let progress = packageManager.downloadProgress ?? 0
        let pctText = packageManager.downloadProgress != nil ? "\(Int(progress * 100))%" : "…"
        return HStack(spacing: 8) {
            ProgressView()
                .controlSize(.mini)
                .tint(theme.accentPrimary)

            Text(packageManager.busyStatusText.isEmpty ? "Descargando…" : packageManager.busyStatusText)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)

            Text(pctText)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.accentPrimary)

            if let speed = packageManager.downloadSpeedText {
                Text("· \(speed)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
        .background(
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    theme.surfacePill
                    theme.accentPrimary.opacity(0.22)
                        .frame(width: max(0, geo.size.width * CGFloat(progress)))
                }
            }
            .clipShape(Capsule())
        )
        .overlay(Capsule().strokeBorder(theme.borderElevated, lineWidth: 1))
    }

    private var controllerStatusPill: some View {
        let isConnected = !gamepadManager.connectedControllers.isEmpty
        return HStack(spacing: 8) {
            Circle()
                .fill(isConnected ? theme.connectedIndicator : theme.disconnectedIndicator)
                .frame(width: 7, height: 7)
                .shadow(color: isConnected ? theme.connectedIndicator.opacity(0.6) : .clear, radius: 4)

            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isConnected ? theme.textPrimary : theme.textMuted)

            Text(isConnected ? gamepadManager.activeControllerName : "Sin mando")
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(isConnected ? theme.textPrimary : theme.textSecondary)
                .lineLimit(1)

            if isConnected, let battery = gamepadManager.activeControllerBattery {
                HStack(spacing: 4) {
                    Image(systemName: battery.symbolName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(
                            battery.isLow
                                ? theme.disconnectedIndicator
                                : (battery.isCharging ? theme.connectedIndicator : theme.accentPrimary)
                        )
                    Text("\(battery.percentage)%")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(battery.isLow ? theme.disconnectedIndicator : theme.textPrimary)
                }
                .padding(.leading, 4)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
        .background(theme.surfacePill, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
    }

    private var networkStatusPill: some View {
        HStack(spacing: 6) {
            Image(systemName: networkMonitor.symbolName)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(networkMonitor.quality.color)
                .shadow(color: networkMonitor.quality.color.opacity(0.45), radius: 4)

            Text(networkMonitor.speedLabel)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.surfacePill, in: Capsule())
        .overlay(Capsule().strokeBorder(networkMonitor.quality.color.opacity(0.35), lineWidth: 1))
        .onTapGesture {
            networkMonitor.refreshMetrics(forceSpeedTest: true)
        }
    }

    private func macBatteryPill(_ battery: MacBatteryReading) -> some View {
        let iconColor: Color = switch battery.state {
        case .charging, .full:
            Color(hex: 0x4ADE80)
        case .pausedOrLimited:
            Color(hex: 0xFBBF24)
        case .discharging:
            battery.isLow ? Color(hex: 0xF87171) : theme.textPrimary
        }

        let borderColor: Color = switch battery.state {
        case .charging, .full:
            Color(hex: 0x4ADE80).opacity(0.38)
        case .pausedOrLimited:
            Color(hex: 0xFBBF24).opacity(0.45)
        case .discharging:
            battery.isLow ? Color(hex: 0xF87171).opacity(0.45) : theme.borderSubtle
        }

        return HStack(spacing: 5) {
            Image(systemName: "laptopcomputer")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(theme.textMuted)

            HStack(spacing: 2) {
                Image(systemName: battery.symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(iconColor)

                if battery.state == .pausedOrLimited {
                    Image(systemName: "pause.circle.fill")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(iconColor)
                } else if battery.state == .full {
                    Image(systemName: "powerplug.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(iconColor)
                }
            }

            Text("\(battery.percentage)%")
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .foregroundStyle(battery.isLow ? Color(hex: 0xF87171) : theme.textPrimary)
        }
        .fixedSize()
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(theme.surfacePill, in: Capsule())
        .overlay(Capsule().strokeBorder(borderColor, lineWidth: 1))
        .help(battery.helpText)
        .onTapGesture {
            macBatteryMonitor.refresh()
        }
    }

    private var displayModePill: some View {
        HStack(spacing: 7) {
            Image(systemName: displayMode.systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.accentPrimary)

            Text(displayMode.label)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.textPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.surfacePill, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
    }

    private var paletteStatusPill: some View {
        HStack(spacing: 8) {
            PaletteDotsPreview(palette: theme.palette, dotSize: 9)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(theme.surfacePill, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
    }

    private var clockPill: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            Text(context.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .padding(.horizontal, 15)
                .padding(.vertical, 8)
                .background(theme.surfacePanel, in: Capsule())
                .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
        }
    }

    private var quitSlumberButton: some View {
        let isFocused = isQuitButtonFocused
        return Button(action: onRequestQuit) {
            HStack(spacing: isFocused ? 6 : 0) {
                Image(systemName: "power")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(isFocused ? Color.white : Color(hex: 0xF87171))

                if isFocused {
                    Text("Salir")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.white)
                }
            }
            .fixedSize()
            .padding(.horizontal, isFocused ? 13 : 10.5)
            .padding(.vertical, 8.5)
            .background(
                (isFocused ? Color(hex: 0xDC2626) : theme.surfacePanel),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: isFocused ? theme.focusRingColors : [Color(hex: 0xF87171).opacity(0.35), theme.borderSubtle],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isFocused ? 2.2 : 1
                )
            )
            .shadow(color: isFocused ? Color(hex: 0xEF4444).opacity(0.55) : .clear, radius: isFocused ? 14 : 0, y: isFocused ? 3 : 0)
            .scaleEffect(isFocused ? 1.07 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.80), value: isFocused)
        }
        .buttonStyle(.plain)
        .help("Cerrar Slumber (↑ desde la fila superior con el mando)")
        .onHover { hovering in
            if hovering {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.80)) {
                    isQuitButtonFocused = true
                }
            }
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 14) {
            ConsoleKeycapHint(key: "↑↓←→", label: "Mover", theme: theme)
            ConsoleKeycapHint(key: "A", label: isQuitButtonFocused ? "Cerrar Slumber" : "Abrir", theme: theme, emphasized: true)
            ConsoleKeycapHint(key: "B", label: "Salir", theme: theme)
            ConsoleKeycapHint(key: "View (-)", label: "Opciones", theme: theme)
            ConsoleKeycapHint(key: "X", label: "Paleta", theme: theme)
            ConsoleKeycapHint(key: "Y", label: "Ajustes", theme: theme)
            ConsoleKeycapHint(key: "Menú (+)", label: "Audio / Salir", theme: theme)

            Spacer()

            ConsoleKeycapHint(key: "View + Menú", label: "Volver al Hub", theme: theme)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(theme.surfacePanel, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
    }

    private func toastBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(theme.activeBadgeForeground)

            Text(message)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.activeBadgeForeground)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(theme.activeBadgeBackground, in: Capsule())
        .shadow(color: theme.focusGlow, radius: 18, y: 6)
    }
}

private struct AppleTVAppTile: View {
    let item: HubAppItem
    let appIcon: NSImage?
    let theme: SlumberTheme
    let accent: CardAccentStyle
    let isFocused: Bool
    let tileAspect: CGFloat
    let isTVMode: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isTVMode ? 26 : 22, style: .continuous)

        VStack(spacing: isTVMode ? 14 : 11) {
            ZStack {
                // Halo atmosférico difuso detrás de la carátula enfocada (estilo Apple TV)
                if isFocused {
                    shape
                        .fill(tileGlowColor)
                        .blur(radius: isTVMode ? 36 : 28)
                        .scaleEffect(1.06)
                        .opacity(0.62)
                }

                // Carátula limpia: solo fondo + icono centrado, sin textos internos
                tileSurface(shape: shape)
                    .aspectRatio(tileAspect, contentMode: .fit)
                    .overlay(
                        shape
                            .strokeBorder(
                                LinearGradient(
                                    colors: isFocused ? theme.focusRingColors : [theme.borderSubtle, theme.borderSubtle],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: isFocused ? 2.8 : 1
                            )
                    )
                    .shadow(
                        color: isFocused ? Color.black.opacity(0.45) : Color.black.opacity(0.28),
                        radius: isFocused ? 22 : 10,
                        y: isFocused ? 14 : 6
                    )
            }
            .scaleEffect(isFocused ? 1.085 : 1.0)
            .zIndex(isFocused ? 2 : 0)

            // Nombre minimalista solo visible al enfocar (exactamente como Apple TV)
            Text(item.title)
                .font(.system(size: isTVMode ? 17 : 14.5, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .opacity(isFocused ? 1.0 : 0.0)
                .offset(y: isFocused ? 2 : -4)
        }
        .animation(.spring(response: 0.26, dampingFraction: 0.78), value: isFocused)
        .contentShape(Rectangle())
    }

    private var tileGlowColor: Color {
        switch item.action {
        case .openYouTubeTV:
            Color(hex: 0xE62117)
        case .openSpotify:
            Color(hex: 0x1DB954)
        case .launchExternal(.plex):
            Color(hex: 0xE5A00D)
        case .launchExternal(.infuse):
            Color(hex: 0xFF7A00)
        case .launchExternal(.steamBigPicture):
            Color(hex: 0x2A75BB)
        default:
            accent.primary
        }
    }

    @ViewBuilder
    private func tileSurface(shape: RoundedRectangle) -> some View {
        switch item.action {
        case .openYouTubeTV:
            ZStack {
                shape.fill(
                    LinearGradient(
                        colors: [Color(hex: 0x1A1A1D), Color(hex: 0x0E0E10)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(hex: 0xFF0000))
                            .frame(width: isTVMode ? 62 : 52, height: isTVMode ? 44 : 36)
                        Image(systemName: "play.fill")
                            .font(.system(size: isTVMode ? 22 : 18, weight: .bold))
                            .foregroundStyle(.white)
                            .offset(x: 1.5)
                    }
                    Text("YouTube")
                        .font(.system(size: isTVMode ? 28 : 22, weight: .heavy, design: .rounded))
                        .tracking(-0.6)
                        .foregroundStyle(.white)
                }
            }

        case .openSpotify:
            ZStack {
                shape.fill(
                    LinearGradient(
                        colors: [Color(hex: 0x102117), Color(hex: 0x0A120D)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                HStack(spacing: 11) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: 0x1DB954))
                            .frame(width: isTVMode ? 52 : 44, height: isTVMode ? 52 : 44)
                        Image(systemName: "waveform")
                            .font(.system(size: isTVMode ? 24 : 20, weight: .heavy))
                            .foregroundStyle(.black)
                    }
                    Text("Spotify")
                        .font(.system(size: isTVMode ? 28 : 22, weight: .heavy, design: .rounded))
                        .tracking(-0.5)
                        .foregroundStyle(.white)
                }
            }

        case .launchExternal, .launchCustomApp:
            ZStack {
                shape.fill(
                    LinearGradient(
                        colors: isFocused
                            ? [theme.surfaceCardFocusedTop, theme.surfaceCardFocusedBottom]
                            : [theme.surfaceCardTop, theme.surfaceCardBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

                shape.fill(
                    RadialGradient(
                        colors: [tileGlowColor.opacity(isFocused ? 0.34 : 0.14), .clear],
                        center: .center,
                        startRadius: 8,
                        endRadius: 150
                    )
                )

                if let appIcon {
                    Image(nsImage: appIcon)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: isTVMode ? 96 : 80, height: isTVMode ? 96 : 80)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(color: Color.black.opacity(0.4), radius: 10, y: 5)
                } else {
                    Image(systemName: item.systemImage)
                        .font(.system(size: isTVMode ? 46 : 38, weight: .semibold))
                        .foregroundStyle(isFocused ? theme.textPrimary : accent.primary)
                }
            }

        case .openPackages, .openRadar, .openSettings:
            ZStack {
                shape.fill(
                    LinearGradient(
                        colors: isFocused
                            ? [theme.surfaceCardFocusedTop, theme.surfaceCardFocusedBottom]
                            : [theme.surfaceCardTop, theme.surfaceCardBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

                shape.fill(
                    RadialGradient(
                        colors: [accent.glow.opacity(isFocused ? 1.0 : 0.45), .clear],
                        center: .center,
                        startRadius: 6,
                        endRadius: 140
                    )
                )

                Image(systemName: item.systemImage)
                    .font(.system(size: isTVMode ? 46 : 38, weight: .semibold))
                    .foregroundStyle(isFocused ? theme.accentPrimary : accent.primary.opacity(0.9))
            }
        }
    }
}
