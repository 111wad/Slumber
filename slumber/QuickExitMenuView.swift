import CoreAudio
import Observation
import SwiftUI

enum QuickMenuOption: Equatable, Hashable, Sendable {
    case resume
    case volume
    case brightness
    case audioOutput
    case reload
    case returnToHub
    case quitApp
    case quitSlumber

    static func visibleOptions(
        showReload: Bool,
        showQuitApp: Bool,
        showReturnToHub: Bool,
        showQuitSlumber: Bool = false
    ) -> [QuickMenuOption] {
        var list: [QuickMenuOption] = [.resume, .volume, .brightness, .audioOutput]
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
    var title: String = "Menú rápido · Slumber"
    var subtitle: String = "Superpuesto sobre la app activa"
    var quitAppLabel: String = "Cerrar aplicación"
    var options: [QuickMenuOption] = [.resume, .volume, .brightness, .audioOutput]
    var selectedOption: QuickMenuOption = .resume
    var isPickingAudioOutput: Bool = false
    var selectedAudioIndex: Int = 0
}

/// Menú rápido superpuesto con mando, teclado y ratón: incluye barras interactivas de volumen
/// y brillo en vivo, además de la lista completa de salidas de audio CoreAudio de macOS.
struct QuickExitMenuView: View {
    let state: QuickMenuViewState
    let audioOutput: AudioOutputService
    let mediaControl: SystemMediaControlService
    let gamepadManager: GamepadManager
    let networkMonitor: NetworkStatusMonitor
    let settings: AppSettingsStore
    let onSelectOption: (QuickMenuOption) -> Void
    let onSetVolume: (Float) -> Void
    let onToggleMute: () -> Void
    let onSetBrightness: (Float) -> Void
    let onOpenAudioList: () -> Void
    let onCloseAudioList: () -> Void
    let onSelectAudioDevice: (AudioOutputDevice) -> Void
    let onDismiss: () -> Void

    private var theme: SlumberTheme { settings.theme }

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(spacing: 16) {
                if state.isPickingAudioOutput {
                    audioDeviceListView
                } else {
                    mainMenuView
                }
            }
            .padding(26)
            .frame(width: 560)
            .background(
                LinearGradient(
                    colors: [theme.surfaceCardFocusedTop, theme.backgroundBase],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 28, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: theme.focusRingColors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 2
                    )
            )
            .shadow(color: theme.focusGlow, radius: 28, y: 10)
        }
        .preferredColorScheme(.dark)
    }

    private var mainMenuView: some View {
        VStack(spacing: 16) {
            VStack(spacing: 5) {
                Text(state.title)
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)

                Text(state.subtitle)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                statusBadgesRow
                    .padding(.top, 4)
            }

            VStack(spacing: 9) {
                ForEach(state.options, id: \.self) { option in
                    switch option {
                    case .volume:
                        volumeSliderRow
                    case .brightness:
                        brightnessSliderRow
                    case .audioOutput:
                        audioOutputEntryRow
                    default:
                        actionRow(for: option)
                    }
                }
            }

            HStack(spacing: 18) {
                if state.selectedOption == .volume {
                    ConsoleKeycapHint(key: "←→", label: "Ajustar", theme: theme, emphasized: true)
                    ConsoleKeycapHint(key: "A", label: audioOutput.isMuted ? "Activar sonido" : "Silenciar", theme: theme)
                    ConsoleKeycapHint(key: "B", label: "Cerrar", theme: theme)
                } else if state.selectedOption == .brightness {
                    ConsoleKeycapHint(key: "←→", label: "Ajustar", theme: theme, emphasized: true)
                    ConsoleKeycapHint(key: "↑↓", label: "Elegir", theme: theme)
                    ConsoleKeycapHint(key: "B", label: "Cerrar", theme: theme)
                } else {
                    ConsoleKeycapHint(key: "↑↓", label: "Elegir", theme: theme)
                    ConsoleKeycapHint(key: "A", label: "Abrir / Confirmar", theme: theme, emphasized: true)
                    ConsoleKeycapHint(key: "B", label: "Cerrar", theme: theme)
                }
            }
            .padding(.top, 2)
        }
    }

    private var statusBadgesRow: some View {
        let isConnected = !gamepadManager.connectedControllers.isEmpty
        return HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(isConnected ? theme.accentPrimary : theme.textMuted)

                if isConnected, let battery = gamepadManager.activeControllerBattery {
                    let batteryColor: Color = battery.isLow
                        ? Color(hex: 0xF87171)
                        : (battery.isCharging ? Color(hex: 0x4ADE80) : theme.accentPrimary)
                    Image(systemName: battery.symbolName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(batteryColor)
                    Text("\(battery.percentage)%")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(battery.isLow ? Color(hex: 0xFCA5A5) : theme.textPrimary)
                } else {
                    Text(isConnected ? "Mando" : "Sin mando")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(theme.surfacePill, in: Capsule())
            .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))

            HStack(spacing: 6) {
                Image(systemName: networkMonitor.symbolName)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(networkMonitor.quality.color)
                    .shadow(color: networkMonitor.quality.color.opacity(0.4), radius: 3)

                Text(networkMonitor.speedLabel)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(theme.surfacePill, in: Capsule())
            .overlay(Capsule().strokeBorder(networkMonitor.quality.color.opacity(0.35), lineWidth: 1))
            .onTapGesture {
                networkMonitor.refreshMetrics(forceSpeedTest: true)
            }
        }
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
            valueLabel = audioOutput.isMuted ? "Silenciado" : "Por TV / HDMI"
        } else if audioOutput.isMuted {
            valueLabel = "Silenciado"
        } else {
            valueLabel = "\(audioOutput.volumePercent)%"
        }

        return levelSliderRow(
            option: .volume,
            title: "Volumen",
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
        let valueLabel = percent.map { "\($0)%" } ?? "Por pantalla"

        return levelSliderRow(
            option: .brightness,
            title: "Brillo",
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
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.textPrimary)

                    Spacer()

                    Text(valueLabel)
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(isDimmed ? theme.textMuted : (isFocused ? theme.accentPrimary : theme.textSecondary))
                        .contentTransition(.numericText())
                }

                if fraction != nil {
                    GeometryReader { geo in
                        let width = max(1, geo.size.width)
                        let fillWidth = clamped <= 0.005 ? 0 : max(isFocused ? 14 : 6, width * clamped)

                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(theme.surfacePill)
                                .frame(height: 9)

                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: isDimmed
                                            ? [theme.textMuted.opacity(0.6), theme.textMuted.opacity(0.6)]
                                            : (isFocused ? theme.focusRingColors : [theme.accentPrimary.opacity(0.85), theme.accentSecondary.opacity(0.85)]),
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: min(width, fillWidth), height: 9)

                            Circle()
                                .fill(theme.activeBadgeForeground)
                                .frame(width: isFocused ? 16 : 12, height: isFocused ? 16 : 12)
                                .overlay(
                                    Circle()
                                        .strokeBorder(theme.accentPrimary, lineWidth: isFocused ? 3 : 2)
                                )
                                .shadow(color: isFocused ? theme.focusGlow : .clear, radius: 6)
                                .offset(x: max(0, min(width - (isFocused ? 16 : 12), width * clamped - (isFocused ? 8 : 6))))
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
                    Text("Usa ← → para enviar teclas del sistema o el mando de la pantalla")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(theme.textMuted)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(isFocused ? theme.surfaceCardFocusedBottom : theme.surfaceCardTop, in: shape)
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: isFocused ? theme.focusRingColors : [theme.borderSubtle, theme.borderSubtle],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: isFocused ? 2 : 1
            )
        )
        .scaleEffect(isFocused ? 1.015 : 1.0)
        .animation(.spring(response: 0.2, dampingFraction: 0.84), value: isFocused)
        .contentShape(shape)
        .onHover { hovering in
            if hovering { state.selectedOption = option }
        }
    }

    private func sliderIconBadge(icon: String, isFocused: Bool, isDimmed: Bool) -> some View {
        Image(systemName: icon)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(
                isFocused
                    ? theme.activeBadgeForeground
                    : (isDimmed ? theme.textMuted : theme.accentPrimary)
            )
            .frame(width: 34, height: 34)
            .background(
                isFocused ? theme.activeBadgeBackground : theme.surfacePill,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
    }

    private var audioOutputEntryRow: some View {
        let isFocused = state.selectedOption == .audioOutput
        let active = audioOutput.activeDevice
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        return HStack(spacing: 14) {
            Image(systemName: active?.systemImage ?? "speaker.wave.2.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.accentPrimary)
                .frame(width: 34, height: 34)
                .background(
                    isFocused ? theme.activeBadgeBackground : theme.surfacePill,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text("Cambiar salida de audio")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)
                Text("Actual: \(active?.name ?? "Predeterminada")")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Text("Ver lista (\(audioOutput.outputDevices.count))")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(isFocused ? theme.activeBadgeBackground : theme.surfacePill, in: Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(isFocused ? theme.surfaceCardFocusedBottom : theme.surfaceCardTop, in: shape)
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: isFocused ? theme.focusRingColors : [theme.borderSubtle, theme.borderSubtle],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: isFocused ? 2 : 1
            )
        )
        .scaleEffect(isFocused ? 1.015 : 1.0)
        .animation(.spring(response: 0.2, dampingFraction: 0.84), value: isFocused)
        .contentShape(shape)
        .onHover { hovering in
            if hovering { state.selectedOption = .audioOutput }
        }
        .onTapGesture {
            state.selectedOption = .audioOutput
            onOpenAudioList()
        }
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
                    Text("Salida de audio")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.textPrimary)
                    Text("Selecciona el dispositivo de salida en macOS")
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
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
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.accentPrimary)
                                    .frame(width: 32, height: 32)
                                    .background(
                                        isFocused ? theme.activeBadgeBackground : theme.surfacePill,
                                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    )

                                Text(device.name)
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(theme.textPrimary)
                                    .lineLimit(1)

                                Spacer()

                                if isActive {
                                    HStack(spacing: 5) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 13, weight: .bold))
                                        Text("Activa")
                                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    }
                                    .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.connectedIndicator)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(
                                        isFocused ? theme.activeBadgeBackground : theme.surfacePill,
                                        in: Capsule()
                                    )
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(isFocused ? theme.surfaceCardFocusedBottom : theme.surfaceCardTop, in: shape)
                            .overlay(
                                shape.strokeBorder(
                                    LinearGradient(
                                        colors: isFocused ? theme.focusRingColors : [theme.borderSubtle, theme.borderSubtle],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: isFocused ? 2 : 1
                                )
                            )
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
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                }
                .padding(.horizontal, -6)
                .frame(maxHeight: 300)
                .onChange(of: state.selectedAudioIndex) { _, target in
                    withAnimation(.easeOut(duration: 0.14)) {
                        proxy.scrollTo(target, anchor: .center)
                    }
                }
            }

            HStack(spacing: 18) {
                ConsoleKeycapHint(key: "↑↓", label: "Elegir salida", theme: theme)
                ConsoleKeycapHint(key: "A", label: "Activar", theme: theme, emphasized: true)
                ConsoleKeycapHint(key: "B", label: "Volver al menú", theme: theme)
            }
        }
    }

    private func actionRow(for option: QuickMenuOption) -> some View {
        let isFocused = state.selectedOption == option
        let isDestructive = (option == .quitApp || option == .quitSlumber)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        let (label, icon): (String, String) = switch option {
        case .resume: ("Continuar", "play.fill")
        case .reload: ("Recargar página", "arrow.clockwise")
        case .returnToHub: ("Volver al Hub", "square.grid.2x2.fill")
        case .quitApp: (state.quitAppLabel, "xmark.circle.fill")
        case .quitSlumber: ("Cerrar Slumber", "power")
        case .audioOutput: ("Cambiar salida de audio", "speaker.wave.2.fill")
        case .volume: ("Volumen", "speaker.wave.2.fill")
        case .brightness: ("Brillo", "sun.max.fill")
        }

        return HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(
                    isFocused
                        ? theme.activeBadgeForeground
                        : (isDestructive ? Color(hex: 0xF87171) : theme.textPrimary)
                )
                .frame(width: 34, height: 34)
                .background(
                    isFocused
                        ? (isDestructive ? Color(hex: 0xEF4444) : theme.activeBadgeBackground)
                        : theme.surfacePill,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )

            Text(label)
                .font(.system(size: 15, weight: .bold, design: .rounded))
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
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(isFocused ? theme.surfaceCardFocusedBottom : theme.surfaceCardTop, in: shape)
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: isFocused ? theme.focusRingColors : [theme.borderSubtle, theme.borderSubtle],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: isFocused ? 2 : 1
            )
        )
        .scaleEffect(isFocused ? 1.015 : 1.0)
        .animation(.spring(response: 0.2, dampingFraction: 0.84), value: isFocused)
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
