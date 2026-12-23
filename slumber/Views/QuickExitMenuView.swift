import CoreAudio
import Observation
import SwiftUI

enum QuickMenuOption: Equatable, Hashable, Sendable {
    case resume
    case spotifyWidget
    case volume
    case brightness
    case audioOutput
    case notifications
    case reload
    case returnToHub
    case quitApp
    case quitSlumber

    static func visibleOptions(
        showSpotifyWidget: Bool = false,
        showNotifications: Bool,
        showReload: Bool,
        showQuitApp: Bool,
        showReturnToHub: Bool,
        showQuitSlumber: Bool = false
    ) -> [QuickMenuOption] {
        var list: [QuickMenuOption] = [.resume]
        if showSpotifyWidget { list.append(.spotifyWidget) }
        list.append(contentsOf: [.volume, .brightness, .audioOutput])
        if showNotifications { list.append(.notifications) }
        if showReload { list.append(.reload) }
        if showReturnToHub { list.append(.returnToHub) }
        if showQuitApp { list.append(.quitApp) }
        if showQuitSlumber { list.append(.quitSlumber) }
        return list
    }
}

@MainActor
@Observable
final class QuickMenuViewState {
    var isVisible: Bool = false
    var title: String = tr("Quick Menu · Slumber", "Menú rápido · Slumber")
    var subtitle: String = tr("Overlay on active app", "Superpuesto sobre la app activa")
    var quitAppLabel: String = tr("Quit Application", "Cerrar aplicación")
    var options: [QuickMenuOption] = [.resume, .volume, .brightness, .audioOutput, .notifications]
    var selectedOption: QuickMenuOption = .resume
    var isPickingAudioOutput: Bool = false
    var selectedAudioIndex: Int = 0
    var isShowingNotifications: Bool = false
    var selectedNotificationIndex: Int = 0
}

/// Quick Menu overlay controlled by gamepad, keyboard, and mouse: includes interactive volume
/// and live brightness bars, along with the full list of macOS CoreAudio outputs.
struct QuickExitMenuView: View {
    let state: QuickMenuViewState
    let audioOutput: AudioOutputService
    let mediaControl: SystemMediaControlService
    let gamepadManager: GamepadManager
    let networkMonitor: NetworkStatusMonitor
    let nowPlaying: NowPlayingService
    let notificationInbox: NotificationInboxService
    let settings: AppSettingsStore
    let onSelectOption: (QuickMenuOption) -> Void
    let onSpotifyPrevious: () -> Void
    let onSpotifyPlayPause: () -> Void
    let onSpotifyNext: () -> Void
    let onSetVolume: (Float) -> Void
    let onToggleMute: () -> Void
    let onSetBrightness: (Float) -> Void
    let onOpenAudioList: () -> Void
    let onCloseAudioList: () -> Void
    let onSelectAudioDevice: (AudioOutputDevice) -> Void
    let onCloseNotifications: () -> Void
    let onActivateNotification: () -> Void
    let onDismiss: () -> Void

    private var theme: SlumberTheme { settings.theme }

    var body: some View {
        ZStack {
            Color.black.opacity(theme.isLight ? 0.30 : 0.62)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(spacing: 16) {
                if state.isPickingAudioOutput {
                    audioDeviceListView
                } else if state.isShowingNotifications {
                    notificationListView
                } else {
                    mainMenuView
                }
            }
            .padding(26)
            .frame(width: 560)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 24)
        }
        .preferredColorScheme(theme.isLight ? .light : .dark)
    }

    private var mainMenuView: some View {
        VStack(spacing: 16) {
            VStack(spacing: 5) {
                Text(state.title)
                    .font(theme.titleFont(size: 22, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundStyle(theme.textPrimary)

                Text(state.subtitle)
                    .font(.system(size: 12.5, weight: .medium, design: .default))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                statusBadgesRow
                    .padding(.top, 4)
            }

            VStack(spacing: 2) {
                ForEach(Array(state.options.enumerated()), id: \.element) { idx, option in
                    switch option {
                    case .spotifyWidget:
                        spotifyWidgetRow
                    case .volume:
                        volumeSliderRow
                    case .brightness:
                        brightnessSliderRow
                    case .audioOutput:
                        audioOutputEntryRow
                    case .notifications:
                        notificationsEntryRow
                    default:
                        actionRow(for: option)
                    }
                    if idx < state.options.count - 1 {
                        SlumberHairlineDivider(theme: theme)
                    }
                }
            }
            .padding(6)
            .slumberMacOSGroupSurface(theme: theme, cornerRadius: 16)

            HStack(spacing: 14) {
                if state.selectedOption == .spotifyWidget {
                    ConsoleKeycapHint(key: "←→", label: tr("Track", "Pista"), theme: theme, emphasized: true)
                    ConsoleKeycapHint([.button(.lt), .text("/"), .button(.rt)], label: "±10 s", theme: theme)
                    ConsoleKeycapHint(button: .a, label: nowPlaying.snapshot?.isPlaying == true ? tr("Pause", "Pausar") : "Play", theme: theme)
                    ConsoleKeycapHint(button: .b, label: tr("Close", "Cerrar"), theme: theme)
                } else if state.selectedOption == .volume {
                    ConsoleKeycapHint(key: "←→", label: tr("Adjust", "Ajustar"), theme: theme, emphasized: true)
                    ConsoleKeycapHint(button: .a, label: audioOutput.isMuted ? tr("Unmute", "Activar sonido") : tr("Mute", "Silenciar"), theme: theme)
                    ConsoleKeycapHint(button: .b, label: tr("Close", "Cerrar"), theme: theme)
                } else if state.selectedOption == .brightness {
                    ConsoleKeycapHint(key: "←→", label: tr("Adjust", "Ajustar"), theme: theme, emphasized: true)
                    ConsoleKeycapHint(key: "↑↓", label: tr("Select", "Elegir"), theme: theme)
                    ConsoleKeycapHint(button: .b, label: tr("Close", "Cerrar"), theme: theme)
                } else {
                    ConsoleKeycapHint(key: "↑↓", label: tr("Select", "Elegir"), theme: theme)
                    ConsoleKeycapHint(button: .a, label: tr("Open / Confirm", "Abrir / Confirmar"), theme: theme, emphasized: true)
                    ConsoleKeycapHint(button: .b, label: tr("Close", "Cerrar"), theme: theme)
                }
            }
            .padding(.top, 2)
        }
    }

    private var statusBadgesRow: some View {
        let controllers = gamepadManager.connectedControllers
        let activeAudio = audioOutput.activePersonalAudioDevice
        let ultraCompact = controllers.count >= 3
        let lowColor = theme.isLight ? Color(hex: 0xB91C1C) : Color(hex: 0xF87171)

        return Group {
            if controllers.count >= 2 {
                VStack(spacing: 6) {
                    HStack(spacing: 7) {
                        ForEach(controllers) { controller in
                            quickControllerBadge(
                                controller,
                                showName: true,
                                ultraCompact: ultraCompact,
                                lowColor: lowColor
                            )
                        }
                    }
                    HStack(spacing: 7) {
                        if let activeAudio {
                            quickAudioBadge(activeAudio, lowColor: lowColor)
                        }
                        quickNetworkBadge
                    }
                }
            } else {
                HStack(spacing: 7) {
                    if controllers.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "gamecontroller.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(theme.textMuted)
                            Text(tr("No controller", "Sin mando"))
                                .font(.system(size: 11, weight: .medium, design: .default))
                                .foregroundStyle(theme.textSecondary)
                        }
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .slumberMacOSPillSurface(theme: theme)
                    } else {
                        ForEach(controllers) { controller in
                            quickControllerBadge(
                                controller,
                                showName: controller.battery == nil,
                                ultraCompact: false,
                                lowColor: lowColor
                            )
                        }
                    }

                    if let activeAudio {
                        quickAudioBadge(activeAudio, lowColor: lowColor)
                    }

                    quickNetworkBadge
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func quickControllerBadge(
        _ controller: ConnectedGamepadInfo,
        showName: Bool,
        ultraCompact: Bool,
        lowColor: Color
    ) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.accentPrimary)
            if showName || controller.battery == nil {
                Text(ultraCompact ? controller.ultraShortName : controller.shortName)
                    .font(.system(size: 11, weight: .medium, design: .default))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
            }
            if let battery = controller.battery {
                let batteryColor: Color = battery.isLow
                    ? lowColor
                    : (battery.isCharging ? theme.connectedIndicator : theme.accentPrimary)
                Image(systemName: battery.symbolName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(batteryColor)
                Text("\(battery.percentage)%")
                    .font(.system(size: 11, weight: .semibold, design: .default))
                    .monospacedDigit()
                    .foregroundStyle(battery.isLow ? lowColor : theme.textPrimary)
            } else if controller.isWired {
                Image(systemName: "cable.connector")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
            }
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .slumberMacOSPillSurface(theme: theme)
        .help(
            controller.isWired && controller.battery == nil
                ? tr("\(controller.name) · Wired", "\(controller.name) · Por cable")
                : controller.name
        )
    }

    private func quickAudioBadge(_ device: AudioOutputDevice, lowColor: Color) -> some View {
        let isLow = device.battery?.isLow ?? false
        let tip: String = if let b = device.battery, !b.detailLabel.isEmpty {
            "\(device.name) · \(b.detailLabel)"
        } else if device.isWired {
            tr("\(device.name) · Wired", "\(device.name) · Por cable")
        } else {
            device.name
        }
        return HStack(spacing: 5) {
            Image(systemName: device.systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.accentPrimary)
            if device.battery == nil && !device.isWired {
                Text(device.shortLabel)
                    .font(.system(size: 11, weight: .medium, design: .default))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
            }
            if let battery = device.battery {
                if let pct = battery.summaryPercent {
                    Image(systemName: battery.symbolName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isLow ? lowColor : theme.connectedIndicator)
                    Text("\(pct)%")
                        .font(.system(size: 11, weight: .semibold, design: .default))
                        .monospacedDigit()
                        .foregroundStyle(isLow ? lowColor : theme.textPrimary)
                }
                if let casePct = battery.casePercent, casePct > 0 {
                    Text(tr("· Case \(casePct)%", "· Caja \(casePct)%"))
                        .font(.system(size: 10.5, weight: .medium, design: .default))
                        .monospacedDigit()
                        .foregroundStyle(theme.textSecondary)
                }
            } else if device.isWired {
                Image(systemName: "cable.connector")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
            }
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .slumberMacOSPillSurface(theme: theme, borderColor: isLow ? lowColor.opacity(0.45) : nil)
        .help(tip)
        .onTapGesture {
            audioOutput.refreshDevices(forceBatteryRefresh: true)
        }
    }

    private var quickNetworkBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: networkMonitor.symbolName)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(networkMonitor.quality.color)

            Text(networkMonitor.speedLabel)
                .font(.system(size: 11, weight: .semibold, design: .default))
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .slumberMacOSPillSurface(theme: theme, borderColor: networkMonitor.quality.color.opacity(0.32))
        .onTapGesture {
            networkMonitor.refreshMetrics(forceSpeedTest: true)
        }
    }

    private var spotifyWidgetRow: some View {
        let isFocused = state.selectedOption == .spotifyWidget
        let track = nowPlaying.snapshot
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let green = Color(hex: 0x1DB954)

        return VStack(spacing: 8) {
            HStack(spacing: 12) {
                AsyncImage(url: track?.artworkURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    ZStack {
                        theme.surfacePill
                        Image(systemName: "waveform").foregroundStyle(theme.textSecondary)
                    }
                }
                    .frame(width: 42, height: 42)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(track?.name ?? "Spontrol")
                        .font(.system(size: 14, weight: .bold, design: .default))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                    let subtitleParts: [String] = [track?.artist, track?.album].compactMap { $0 }.filter { !$0.isEmpty }
                    Text(subtitleParts.isEmpty ? tr("Press \(buttonName(.a)) to play", "Pulsa \(buttonName(.a)) para reproducir") : subtitleParts.joined(separator: " · "))
                        .font(.system(size: 11.5, weight: .medium, design: .default))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                    if isFocused, let error = nowPlaying.errorMessage, !error.isEmpty {
                        Text(error)
                            .font(.system(size: 10.5, weight: .semibold, design: .default))
                            .foregroundStyle(Color(hex: 0xFCA5A5))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                HStack(spacing: 6) {
                    Button(action: onSpotifyPrevious) {
                        Image(systemName: "backward.end.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(theme.textPrimary)
                            .frame(width: 30, height: 30)
                            .background(theme.surfacePill, in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button(action: onSpotifyPlayPause) {
                        Image(systemName: track?.isPlaying == true ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 34, height: 34)
                            .background(green, in: Circle())
                    }
                    .buttonStyle(.plain)

                    Button(action: onSpotifyNext) {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(theme.textPrimary)
                            .frame(width: 30, height: 30)
                            .background(theme.surfacePill, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if let track, track.durationMs > 0 {
                TimelineView(.animation(minimumInterval: 0.5, paused: !track.isPlaying)) { context in
                    ProgressView(value: Double(nowPlaying.progressMs(at: context.date)), total: Double(track.durationMs))
                        .tint(green)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            ZStack {
                if isFocused {
                    shape.fill(theme.surfaceCardFocusedBottom)
                        .overlay(spotifyRim(shape, colors: [green, theme.accentPrimary], lineWidth: 2))
                        .transition(.opacity)
                } else {
                    shape.fill(theme.isLight ? Color(hex: 0x1DB954).opacity(0.12) : Color(hex: 0x102117).opacity(0.65))
                        .overlay(spotifyRim(shape, colors: [green.opacity(0.35), theme.borderSubtle], lineWidth: 1))
                        .transition(.opacity)
                }
            }
        }
        .contentShape(shape)
        .onHover { if $0 { state.selectedOption = .spotifyWidget } }
    }

    private func spotifyRim(_ shape: RoundedRectangle, colors: [Color], lineWidth: CGFloat) -> some View {
        shape.strokeBorder(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: lineWidth)
    }

    private var volumeSliderRow: some View {
        let icon: String
        if audioOutput.isMuted || (audioOutput.canControlVolume && audioOutput.volumePercent == 0) {
            icon = "speaker.slash.fill"
        } else if audioOutput.canControlVolume {
            switch audioOutput.volumePercent {
            case ..<35: icon = "speaker.wave.1.fill"
            case ..<70: icon = "speaker.wave.2.fill"
            default: icon = "speaker.wave.3.fill"
            }
        } else {
            icon = "speaker.wave.2.fill"
        }

        let valueLabel: String
        if !audioOutput.canControlVolume {
            valueLabel = audioOutput.isMuted ? tr("Muted", "Silenciado") : tr("Via TV / HDMI", "Por TV / HDMI")
        } else if audioOutput.isMuted {
            valueLabel = tr("Muted", "Silenciado")
        } else {
            valueLabel = "\(audioOutput.volumePercent)%"
        }

        return levelSliderRow(
            option: .volume,
            title: tr("Volume", "Volumen"),
            icon: icon,
            valueLabel: valueLabel,
            fraction: audioOutput.canControlVolume ? (audioOutput.isMuted ? 0 : audioOutput.currentVolume) : nil,
            isDimmed: audioOutput.isMuted,
            onIconTap: audioOutput.canControlMute ? onToggleMute : nil,
            onChange: onSetVolume
        )
    }

    private var brightnessSliderRow: some View {
        let percent = mediaControl.brightnessPercent
        let icon = (percent ?? 100) < 40 ? "sun.min.fill" : "sun.max.fill"
        let valueLabel = percent.map { "\($0)%" } ?? tr("Via display", "Por pantalla")

        return levelSliderRow(
            option: .brightness,
            title: tr("Brightness", "Brillo"),
            icon: icon,
            valueLabel: valueLabel,
            fraction: mediaControl.canControlBrightness ? mediaControl.currentBrightness : nil,
            isDimmed: false,
            onIconTap: nil,
            onChange: onSetBrightness
        )
    }

    private func levelSliderRow(
        option: QuickMenuOption,
        title: String,
        icon: String,
        valueLabel: String,
        fraction: Float?,
        isDimmed: Bool,
        onIconTap: (() -> Void)?,
        onChange: @escaping (Float) -> Void
    ) -> some View {
        let isFocused = state.selectedOption == option
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let clamped = CGFloat(max(0, min(1, fraction ?? 0)))

        return HStack(spacing: 14) {
            Group {
                if let onIconTap {
                    Button(action: onIconTap) {
                        sliderIconBadge(icon: icon, isFocused: isFocused, isDimmed: isDimmed)
                    }
                    .buttonStyle(.plain)
                } else {
                    sliderIconBadge(icon: icon, isFocused: isFocused, isDimmed: isDimmed)
                }
            }

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 14.5, weight: .semibold, design: .default))
                        .foregroundStyle(theme.textPrimary)

                    Spacer()

                    Text(valueLabel)
                        .font(.system(size: 12.5, weight: .semibold, design: .default))
                        .monospacedDigit()
                        .foregroundStyle(isDimmed ? theme.textMuted : (isFocused ? theme.accentPrimary : theme.textSecondary))
                        .contentTransition(.numericText())
                }

                if fraction != nil {
                    GeometryReader { geo in
                        let width = max(1, geo.size.width)
                        let fillWidth = clamped <= 0.005 ? 0 : max(isFocused ? 12 : 6, width * clamped)

                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(theme.surfacePill)
                                .frame(height: 6)

                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: isDimmed
                                            ? [theme.textMuted.opacity(0.6), theme.textMuted.opacity(0.6)]
                                            : [theme.accentSecondary, theme.accentPrimary],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: min(width, fillWidth), height: 6)

                            Circle()
                                .fill(theme.activeBadgeBackground)
                                .frame(width: isFocused ? 14 : 10, height: isFocused ? 14 : 10)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.black.opacity(0.28), lineWidth: 0.8)
                                )
                                .shadow(color: Color.black.opacity(0.28), radius: 3, y: 1)
                                .offset(x: max(0, min(width - (isFocused ? 14 : 10), width * clamped - (isFocused ? 7 : 5))))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    state.selectedOption = option
                                    let ratio = Float(max(0, min(1, value.location.x / width)))
                                    onChange(ratio)
                                }
                        )
                    }
                    .frame(height: 18)
                } else {
                    Text(
                        tr(
                            "Use ← → to send system keys, or use your display's remote",
                            "Usa ← → para enviar teclas del sistema o el mando de la pantalla"
                        )
                    )
                        .font(.system(size: 11, weight: .medium, design: .default))
                        .foregroundStyle(theme.textMuted)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .slumberMacOSGroupedRow(theme: theme, cornerRadius: 12, isFocused: isFocused)
        .animation(.easeOut(duration: 1.0 / 6.0), value: isFocused)
        .contentShape(shape)
        .onHover { hovering in
            if hovering { state.selectedOption = option }
        }
    }

    private func sliderIconBadge(icon: String, isFocused: Bool, isDimmed: Bool) -> some View {
        Image(systemName: icon)
            .font(.system(size: 14.5, weight: .semibold))
            .foregroundStyle(
                isFocused
                    ? theme.activeBadgeForeground
                    : (isDimmed ? theme.textMuted : theme.accentPrimary)
            )
            .slumberMacOSIconBadge(theme: theme, size: 34, cornerRadius: 10, isFocused: isFocused)
    }

    private var audioOutputEntryRow: some View {
        let isFocused = state.selectedOption == .audioOutput
        let active = audioOutput.activeDevice
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        return HStack(spacing: 14) {
            Image(systemName: active?.systemImage ?? "speaker.wave.2.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.accentPrimary)
                .slumberMacOSIconBadge(theme: theme, size: 34, cornerRadius: 10, isFocused: isFocused)

            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Change Audio Output", "Cambiar salida de audio"))
                    .font(.system(size: 14.5, weight: .semibold, design: .default))
                    .foregroundStyle(theme.textPrimary)
                let activeName = active?.name ?? tr("Default", "Predeterminada")
                Text(tr("Current: \(activeName)", "Actual: \(activeName)"))
                    .font(.system(size: 12, weight: .regular, design: .default))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if let battery = active?.battery, let pct = battery.summaryPercent {
                let lowColor = theme.isLight ? Color(hex: 0xB91C1C) : Color(hex: 0xF87171)
                HStack(spacing: 4) {
                    Image(systemName: battery.symbolName)
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("\(pct)%")
                        .font(.system(size: 11, weight: .semibold, design: .default))
                        .monospacedDigit()
                }
                .foregroundStyle(battery.isLow ? lowColor : theme.connectedIndicator)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .slumberMacOSPillSurface(theme: theme)
                .help(battery.detailLabel)
            }

            HStack(spacing: 6) {
                Text(tr("View list (\(audioOutput.outputDevices.count))", "Ver lista (\(audioOutput.outputDevices.count))"))
                    .font(.system(size: 11.5, weight: .semibold, design: .default))
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
            .slumberInstantFocusColor(isFocused)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .slumberMacOSPillSurface(theme: theme, isEmphasized: isFocused)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .slumberMacOSGroupedRow(theme: theme, cornerRadius: 12, isFocused: isFocused)
        .animation(.easeOut(duration: 1.0 / 6.0), value: isFocused)
        .contentShape(shape)
        .onHover { hovering in
            if hovering { state.selectedOption = .audioOutput }
        }
        .onTapGesture {
            state.selectedOption = .audioOutput
            onOpenAudioList()
        }
    }

    private var notificationsEntryRow: some View {
        let isFocused = state.selectedOption == .notifications
        let count = notificationInbox.items.count
        let detail: String = switch notificationInbox.access {
        case .granted: count == 0 ? tr("Nothing new", "Nada nuevo") : notificationInbox.summary
        case .denied: tr("Permission needed", "Falta un permiso")
        case .unsupported: tr("Not available on this macOS version", "No disponible en esta versión de macOS")
        case .unknown: tr("WhatsApp, Messages, Discord…", "WhatsApp, Mensajes, Discord…")
        }

        return HStack(spacing: 14) {
            Image(systemName: count > 0 ? "bell.badge.fill" : "bell.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.accentPrimary)
                .slumberMacOSIconBadge(theme: theme, size: 34, cornerRadius: 10, isFocused: isFocused)

            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Notifications", "Notificaciones"))
                    .font(.system(size: 14.5, weight: .semibold, design: .default))
                    .foregroundStyle(theme.textPrimary)
                Text(detail)
                    .font(.system(size: 12, weight: .regular, design: .default))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Text(count > 0 ? tr("View (\(count))", "Ver (\(count))") : tr("View", "Ver"))
                    .font(.system(size: 11.5, weight: .semibold, design: .default))
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
            .slumberInstantFocusColor(isFocused)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .slumberMacOSPillSurface(theme: theme, isEmphasized: isFocused)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .slumberMacOSGroupedRow(theme: theme, cornerRadius: 12, isFocused: isFocused)
        .animation(.easeOut(duration: 1.0 / 6.0), value: isFocused)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering { state.selectedOption = .notifications }
        }
        .onTapGesture {
            state.selectedOption = .notifications
            onSelectOption(.notifications)
        }
    }

    private var notificationListView: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Button(action: onCloseNotifications) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(theme.textPrimary)
                        .frame(width: 32, height: 32)
                        .background(theme.surfacePill, in: Circle())
                        .overlay(Circle().strokeBorder(theme.borderSubtle, lineWidth: 1))
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Notifications", "Notificaciones"))
                        .font(theme.titleFont(size: 21, weight: .semibold))
                        .tracking(-0.35)
                        .foregroundStyle(theme.textPrimary)
                    Text(tr("From your messaging and social apps", "De tus apps de mensajes y redes sociales"))
                        .font(.system(size: 12.5, weight: .regular, design: .default))
                        .foregroundStyle(theme.textSecondary)
                }

                Spacer()
            }

            switch notificationInbox.access {
            case .denied:
                notificationMessage(
                    symbol: "lock.fill",
                    title: tr("Slumber needs Full Disk Access", "Slumber necesita Acceso total al disco"),
                    detail: tr(
                        "It is the only permission macOS offers for reading other apps' notifications. Turn Slumber on in the list, then quit and reopen it. What it reads never leaves this Mac.",
                        "Es el único permiso que ofrece macOS para leer las notificaciones de otras apps. Activa Slumber en la lista, ciérralo y ábrelo de nuevo. Lo que lee no sale de este Mac."
                    )
                )
            case .unsupported:
                notificationMessage(
                    symbol: "bell.slash.fill",
                    title: tr("Notifications can't be read", "No se pueden leer las notificaciones"),
                    detail: tr(
                        "This macOS version stores them in a way Slumber doesn't know.",
                        "Esta versión de macOS las guarda de una forma que Slumber no conoce."
                    )
                )
            case .unknown:
                ProgressView().controlSize(.small).frame(height: 120)
            case .granted:
                if notificationInbox.items.isEmpty {
                    notificationMessage(symbol: "bell.fill", title: tr("Nothing new", "Nada nuevo"), detail: "")
                } else {
                    notificationRows
                }
            }

            HStack(spacing: 18) {
                if notificationInbox.access == .denied {
                    ConsoleKeycapHint(button: .a, label: tr("Open Settings", "Abrir Ajustes"), theme: theme, emphasized: true)
                } else if !notificationInbox.items.isEmpty {
                    ConsoleKeycapHint(key: "↑↓", label: tr("Select", "Elegir"), theme: theme)
                    ConsoleKeycapHint(button: .a, label: tr("Open app", "Abrir app"), theme: theme, emphasized: true)
                }
                ConsoleKeycapHint(button: .b, label: tr("Back to menu", "Volver al menú"), theme: theme)
            }
        }
    }

    private func notificationMessage(symbol: String, title: String, detail: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(theme.accentPrimary)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.textPrimary)
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .slumberMacOSGroupSurface(theme: theme, cornerRadius: 16)
        .onTapGesture {
            if notificationInbox.access == .denied { onActivateNotification() }
        }
    }

    private var notificationRows: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 4) {
                    ForEach(Array(notificationInbox.items.enumerated()), id: \.element.id) { index, item in
                        notificationRow(item, isFocused: state.selectedNotificationIndex == index)
                            .onHover { hovering in
                                if hovering { state.selectedNotificationIndex = index }
                            }
                            .onTapGesture {
                                state.selectedNotificationIndex = index
                                onActivateNotification()
                            }
                    }
                }
                .padding(6)
                .slumberMacOSGroupSurface(theme: theme, cornerRadius: 16)
            }
            .frame(maxHeight: 380)
            .onChange(of: state.selectedNotificationIndex) { _, target in
                guard notificationInbox.items.indices.contains(target) else { return }
                withAnimation(.easeOut(duration: 0.14)) {
                    proxy.scrollTo(notificationInbox.items[target].id, anchor: .center)
                }
            }
        }
    }

    private func notificationRow(_ item: NotificationInboxService.Item, isFocused: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let icon = item.icon {
                    Image(nsImage: icon).resizable().scaledToFit()
                } else {
                    Image(systemName: "app.badge.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(theme.accentPrimary)
                }
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(item.appName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.textSecondary)
                    Spacer(minLength: 8)
                    Text(item.date, format: .relative(presentation: .named).locale(LocalizationStore.shared.language.locale))
                        .font(.system(size: 11))
                        .foregroundStyle(theme.textSecondary)
                }
                if !item.title.isEmpty {
                    Text(item.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                }
                if !item.body.isEmpty {
                    Text(item.body)
                        .font(.system(size: 13))
                        .foregroundStyle(theme.textPrimary)
                        // The focused one opens up so it can be read whole from the sofa.
                        .lineLimit(isFocused ? 8 : 2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .slumberMacOSGroupedRow(theme: theme, cornerRadius: 12, isFocused: isFocused)
        .contentShape(Rectangle())
    }

    private var audioDeviceListView: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Button(action: onCloseAudioList) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(theme.textPrimary)
                        .frame(width: 32, height: 32)
                        .background(theme.surfacePill, in: Circle())
                        .overlay(Circle().strokeBorder(theme.borderSubtle, lineWidth: 1))
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Audio Output", "Salida de audio"))
                        .font(theme.titleFont(size: 21, weight: .semibold))
                        .tracking(-0.35)
                        .foregroundStyle(theme.textPrimary)
                    Text(tr("Select the macOS audio output device", "Selecciona el dispositivo de salida en macOS"))
                        .font(.system(size: 12.5, weight: .regular, design: .default))
                        .foregroundStyle(theme.textSecondary)
                }

                Spacer()
            }

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 8) {
                        ForEach(Array(audioOutput.outputDevices.enumerated()), id: \.element.id) { index, device in
                            let isFocused = (state.selectedAudioIndex == index)
                            let isActive = (device.id == audioOutput.activeDeviceID)
                            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

                            HStack(spacing: 12) {
                                Image(systemName: device.systemImage)
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.accentPrimary)
                                    .slumberMacOSIconBadge(theme: theme, size: 32, cornerRadius: 9, isFocused: isFocused)

                                Text(device.name)
                                    .font(.system(size: 14, weight: .semibold, design: .default))
                                    .foregroundStyle(theme.textPrimary)
                                    .lineLimit(1)

                                Spacer()

                                if let battery = device.battery, (battery.summaryPercent != nil || (battery.casePercent ?? 0) > 0) {
                                    let lowColor = theme.isLight ? Color(hex: 0xB91C1C) : Color(hex: 0xF87171)
                                    HStack(spacing: 5) {
                                        if let percent = battery.summaryPercent {
                                            Image(systemName: battery.symbolName)
                                                .font(.system(size: 12, weight: .semibold))
                                            Text("\(percent)%")
                                                .font(.system(size: 11.5, weight: .semibold, design: .default))
                                                .monospacedDigit()
                                        }
                                        if let casePercent = battery.casePercent, casePercent > 0 {
                                            Text(tr("· Case \(casePercent)%", "· Caja \(casePercent)%"))
                                                .font(.system(size: 10.5, weight: .medium, design: .default))
                                                .monospacedDigit()
                                                .foregroundStyle(theme.textSecondary)
                                        }
                                    }
                                    .foregroundStyle(battery.isLow ? lowColor : theme.connectedIndicator)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .slumberMacOSPillSurface(theme: theme, borderColor: battery.isLow ? lowColor.opacity(0.45) : nil)
                                    .help(
                                        battery.detailLabel.isEmpty
                                            ? tr("\(device.name) battery", "Batería de \(device.name)")
                                            : tr("\(device.name) battery: \(battery.detailLabel)", "Batería de \(device.name): \(battery.detailLabel)")
                                    )
                                } else if device.isWired && device.isPersonalAudio {
                                    Image(systemName: "cable.connector")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(theme.textSecondary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .slumberMacOSPillSurface(theme: theme)
                                        .help(tr("Connected via cable", "Conectado por cable"))
                                }

                                if isActive {
                                    HStack(spacing: 5) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 12.5, weight: .semibold))
                                        Text(tr("Active", "Activa"))
                                            .font(.system(size: 11.5, weight: .semibold, design: .default))
                                    }
                                    .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.connectedIndicator)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5)
                                    .slumberMacOSPillSurface(theme: theme, isEmphasized: isFocused)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .slumberMacOSGroupedRow(theme: theme, cornerRadius: 12, isFocused: isFocused)
                            .contentShape(shape)
                            .id(index)
                            .onHover { hovering in
                                if hovering { state.selectedAudioIndex = index }
                            }
                            .onTapGesture {
                                state.selectedAudioIndex = index
                                onSelectAudioDevice(device)
                            }
                        }
                    }
                    .padding(6)
                    .slumberMacOSGroupSurface(theme: theme, cornerRadius: 16)
                }
                .frame(maxHeight: 300)
                .onChange(of: state.selectedAudioIndex) { _, target in
                    withAnimation(.easeOut(duration: 0.14)) {
                        proxy.scrollTo(target, anchor: .center)
                    }
                }
            }

            HStack(spacing: 18) {
                ConsoleKeycapHint(key: "↑↓", label: tr("Select output", "Elegir salida"), theme: theme)
                ConsoleKeycapHint(button: .a, label: tr("Activate", "Activar"), theme: theme, emphasized: true)
                ConsoleKeycapHint(button: .b, label: tr("Back to menu", "Volver al menú"), theme: theme)
            }
        }
    }

    private func actionRow(for option: QuickMenuOption) -> some View {
        let isFocused = state.selectedOption == option
        let isDestructive = (option == .quitApp || option == .quitSlumber)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        let (label, icon): (String, String) = switch option {
        case .resume: (tr("Resume", "Continuar"), "play.fill")
        case .spotifyWidget: ("Spontrol", "waveform")
        case .reload: (tr("Reload Page", "Recargar página"), "arrow.clockwise")
        case .returnToHub: (tr("Back to Hub", "Volver al Hub"), "square.grid.2x2.fill")
        case .quitApp: (state.quitAppLabel, "xmark.circle.fill")
        case .quitSlumber: (tr("Quit Slumber", "Cerrar Slumber"), "power")
        case .audioOutput: (tr("Change Audio Output", "Cambiar salida de audio"), "speaker.wave.2.fill")
        case .notifications: (tr("Notifications", "Notificaciones"), "bell.fill")
        case .volume: (tr("Volume", "Volumen"), "speaker.wave.2.fill")
        case .brightness: (tr("Brightness", "Brillo"), "sun.max.fill")
        }

        return HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(
                    isFocused
                        ? theme.activeBadgeForeground
                        : (isDestructive ? Color(hex: 0xF87171) : theme.textPrimary)
                )
                .slumberMacOSIconBadge(
                    theme: theme,
                    size: 34,
                    cornerRadius: 10,
                    isFocused: isFocused,
                    accentTint: (isFocused && isDestructive) ? Color(hex: 0xEF4444) : nil
                )

            Text(label)
                .font(.system(size: 14.5, weight: .semibold, design: .default))
                .foregroundStyle(
                    isDestructive && !isFocused ? Color(hex: 0xFCA5A5) : theme.textPrimary
                )

            Spacer()

            if isFocused {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(theme.accentPrimary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .slumberMacOSGroupedRow(theme: theme, cornerRadius: 12, isFocused: isFocused)
        .animation(.easeOut(duration: 1.0 / 6.0), value: isFocused)
        .contentShape(shape)
        .onHover { hovering in
            if hovering { state.selectedOption = option }
        }
        .onTapGesture {
            state.selectedOption = option
            onSelectOption(option)
        }
    }
}
