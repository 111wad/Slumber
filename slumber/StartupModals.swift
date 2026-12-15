import SwiftUI

/// Ventana modal de detección de apps compatibles.
/// Se muestra automáticamente solo la primera vez que se abre Slumber y tras cada actualización de versión/build,
/// o de forma manual desde el Gestor de Paquetes. Navegable al 100 % con mando, teclado y ratón.
struct AppDetectionModalView: View {
    let packageManager: PackageManagerService
    let trigger: AppDetectionTrigger
    let theme: SlumberTheme
    @Binding var focusedIndex: Int
    let onSelectPackage: (ManagedPackageID) -> Void
    let onOpenPackages: () -> Void
    let onContinue: () -> Void

    private var entries: [SupportedAppScanEntry] {
        packageManager.initialScanEntries
    }

    private var youtubeEntries: [(index: Int, entry: SupportedAppScanEntry)] {
        entries.enumerated().compactMap { $0.element.group == .youtube ? ($0.offset, $0.element) : nil }
    }

    private var musicEntries: [(index: Int, entry: SupportedAppScanEntry)] {
        entries.enumerated().compactMap { $0.element.group == .music ? ($0.offset, $0.element) : nil }
    }

    private var appEntries: [(index: Int, entry: SupportedAppScanEntry)] {
        entries.enumerated().compactMap { $0.element.group == .apps ? ($0.offset, $0.element) : nil }
    }

    private var openPackagesIndex: Int { entries.count }
    private var continueIndex: Int { entries.count + 1 }

    private var headerTitle: String {
        switch trigger {
        case .firstLaunch:
            "Bienvenido a Slumber"
        case .appUpdated(_, let current):
            "Slumber actualizado · v\(current)"
        case .manual:
            "Apps compatibles detectadas"
        }
    }

    private var headerSubtitle: String {
        let detected = entries.filter(\.isInstalled).count
        switch trigger {
        case .firstLaunch:
            return "Detectadas \(detected) de \(entries.count) opciones en tu Mac (sin escanear el disco). Ninguna app se instala de fábrica: elige las que quieras."
        case .appUpdated(let previous, _):
            return "Actualizado desde \(previous). Detectadas \(detected) de \(entries.count) opciones compatibles en tu Mac."
        case .manual:
            return "Comprobación instantánea vía LaunchServices: \(detected) de \(entries.count) listas. Solo aparece automáticamente al instalar o actualizar."
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let maxListHeight = min(500, max(220, proxy.size.height - 290))

            ZStack {
                Color.black.opacity(0.68)
                    .ignoresSafeArea()
                    .onTapGesture {
                        if packageManager.pendingConfirmation == nil {
                            onContinue()
                        }
                    }

                VStack(alignment: .leading, spacing: 18) {
                    header

                    if packageManager.isBusy {
                        busyBanner
                    }

                    ScrollViewReader { scrollProxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 16) {
                                sectionBlock(
                                    title: "YouTube · elige e instala la que prefieras",
                                    systemImage: "play.rectangle.fill",
                                    note: "Ninguna viene instalada de fábrica. Recomendamos VacuumTube; si ya tienes alguna, aparece detectada.",
                                    rows: youtubeEntries
                                )

                                sectionBlock(
                                    title: "Música · Spotify (Premium)",
                                    systemImage: "waveform",
                                    note: "Consola nativa dentro de Slumber + motor de audio opcional en segundo plano (sin modificar tus apps).",
                                    rows: musicEntries
                                )

                                sectionBlock(
                                    title: "Apps de entretenimiento",
                                    systemImage: "tv.and.mediabox",
                                    note: nil,
                                    rows: appEntries
                                )
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                        }
                        .padding(.horizontal, -10)
                        .frame(maxHeight: maxListHeight)
                        .onChange(of: focusedIndex) { _, target in
                            withAnimation(.easeOut(duration: 0.16)) {
                                scrollProxy.scrollTo(target, anchor: .center)
                            }
                        }
                    }

                Text("Ninguna app se instala sin tu permiso. Esta ventana solo vuelve a salir tras una actualización de Slumber.")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textMuted)

                HStack(spacing: 12) {
                    Spacer()

                    Button(action: onOpenPackages) {
                        let isFocused = focusedIndex == openPackagesIndex
                        Text("Abrir Paquetes")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(isFocused ? theme.activeBadgeBackground : theme.surfacePill, in: Capsule())
                            .overlay(
                                Capsule().strokeBorder(
                                    LinearGradient(
                                        colors: isFocused ? theme.focusRingColors : [theme.borderSubtle, theme.borderSubtle],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: isFocused ? 2 : 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .onHover { if $0 { focusedIndex = openPackagesIndex } }

                    Button(action: onContinue) {
                        let isFocused = focusedIndex == continueIndex
                        Text("Continuar al Hub")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .background(
                                isFocused ? theme.activeBadgeBackground : theme.accentPrimary.opacity(0.22),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    LinearGradient(
                                        colors: isFocused ? theme.focusRingColors : [theme.accentPrimary.opacity(0.6), theme.borderElevated],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: isFocused ? 2.2 : 1
                                )
                            )
                            .shadow(color: isFocused ? theme.focusGlow : .clear, radius: isFocused ? 12 : 0)
                    }
                    .buttonStyle(.plain)
                    .onHover { if $0 { focusedIndex = continueIndex } }
                }

                HStack(spacing: 18) {
                    ConsoleKeycapHint(key: "↑↓", label: "Elegir", theme: theme)
                    ConsoleKeycapHint(key: "A", label: "Instalar / Confirmar", theme: theme, emphasized: true)
                    ConsoleKeycapHint(key: "B", label: "Ir al Hub", theme: theme)
                    Spacer()
                }
            }
            .padding(26)
            .frame(width: min(740, max(540, proxy.size.width - 80)))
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
            .shadow(color: theme.focusGlow, radius: 28, y: 12)

            if let confirmation = packageManager.pendingConfirmation {
                PackageConfirmationModal(
                    info: confirmation,
                    theme: theme,
                    onCancel: { packageManager.cancelPendingInstall() },
                    onConfirm: { Task { await packageManager.confirmPendingInstall() } }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [theme.accentPrimary, theme.accentSecondary],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 44, height: 44)
                Image(systemName: trigger == .manual ? "sparkle.magnifyingglass" : "moon.stars.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(theme.activeBadgeForeground)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(headerTitle)
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)
                Text(headerSubtitle)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)
        }
    }

    private var busyBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                    .tint(theme.accentPrimary)
                Text(packageManager.busyStatusText.isEmpty ? "Preparando…" : packageManager.busyStatusText)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                Spacer()
                if let speed = packageManager.downloadSpeedText {
                    Text(speed)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.textSecondary)
                }
                if let progress = packageManager.downloadProgress {
                    Text("\(Int(progress * 100))%")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.accentPrimary)
                }
            }
            if let progress = packageManager.downloadProgress {
                ProgressView(value: progress, total: 1.0)
                    .tint(theme.accentPrimary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.borderElevated, lineWidth: 1)
        )
    }

    private func sectionBlock(
        title: String,
        systemImage: String,
        note: String?,
        rows: [(index: Int, entry: SupportedAppScanEntry)]
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(theme.accentSecondary)
                Text(title)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .textCase(.uppercase)
                    .foregroundStyle(theme.textSecondary)
            }

            if let note {
                Text(note)
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textMuted)
            }

            ForEach(rows, id: \.entry.id) { item in
                entryRow(item.entry, index: item.index)
                    .id(item.index)
            }
        }
    }

    private func entryRow(_ entry: SupportedAppScanEntry, index: Int) -> some View {
        let isFocused = focusedIndex == index
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let statusColor: Color = entry.isInstalled ? Color(hex: 0x4ADE80) : theme.accentPrimary

        let badgeText: String = if entry.isInstalled {
            if let version = entry.version, version != "Instalada" {
                "Detectada · v\(version)"
            } else if entry.packageID == .youtubeTV || entry.packageID == .spotifyModule {
                "Instalado"
            } else {
                "Detectada"
            }
        } else if entry.isExternalStore {
            "App Store"
        } else if entry.packageID == .youtubeTV || entry.packageID == .spotifyModule {
            "Instalar (0 MB)"
        } else {
            "Instalar"
        }

        return HStack(spacing: 12) {
            Image(systemName: entry.isInstalled ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(statusColor)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(entry.name)
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.textPrimary)
                    if entry.isRecommended {
                        Text("Recomendado")
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                            .foregroundStyle(theme.activeBadgeForeground)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(theme.activeBadgeBackground, in: Capsule())
                    }
                }
                Text(entry.detail)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(badgeText)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(
                    isFocused
                        ? theme.activeBadgeForeground
                        : (entry.isInstalled ? Color(hex: 0x4ADE80) : theme.textPrimary)
                )
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    isFocused
                        ? theme.activeBadgeBackground
                        : (entry.isInstalled ? Color(hex: 0x4ADE80).opacity(0.14) : theme.surfacePill),
                    in: Capsule()
                )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            isFocused ? theme.surfaceCardFocusedBottom : theme.backgroundBase.opacity(0.42),
            in: shape
        )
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
        .scaleEffect(isFocused ? 1.008 : 1.0)
        .animation(.spring(response: 0.2, dampingFraction: 0.84), value: isFocused)
        .contentShape(shape)
        .onHover { if $0 { focusedIndex = index } }
        .onTapGesture {
            focusedIndex = index
            onSelectPackage(entry.packageID)
        }
    }
}

/// Modal de confirmación para cerrar Slumber desde el menú principal o el Menú rápido.
struct QuitSlumberModalView: View {
    let theme: SlumberTheme
    @Binding var selectedQuit: Bool
    let onCancel: () -> Void
    let onConfirmQuit: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.68)
                .ignoresSafeArea()
                .onTapGesture(perform: onCancel)

            VStack(spacing: 18) {
                Image(systemName: "power.circle.fill")
                    .font(.system(size: 46, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xF87171))
                    .shadow(color: Color(hex: 0xEF4444).opacity(0.45), radius: 14)

                VStack(spacing: 6) {
                    Text("¿Cerrar Slumber?")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.textPrimary)
                    Text("Saldrás de Slumber y volverás al escritorio de macOS.")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: 12) {
                    Button(action: onCancel) {
                        Text("Cancelar")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(!selectedQuit ? theme.activeBadgeForeground : theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(!selectedQuit ? theme.activeBadgeBackground : theme.surfacePill, in: Capsule())
                            .overlay(
                                Capsule().strokeBorder(
                                    LinearGradient(
                                        colors: !selectedQuit ? theme.focusRingColors : [theme.borderSubtle, theme.borderSubtle],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: !selectedQuit ? 2 : 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .onHover { if $0 { selectedQuit = false } }

                    Button(action: onConfirmQuit) {
                        Text("Cerrar Slumber")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(selectedQuit ? Color(hex: 0xDC2626) : Color(hex: 0xDC2626).opacity(0.45), in: Capsule())
                            .overlay(
                                Capsule().strokeBorder(
                                    LinearGradient(
                                        colors: selectedQuit ? theme.focusRingColors : [Color(hex: 0xF87171).opacity(0.4), theme.borderSubtle],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: selectedQuit ? 2.2 : 1
                                )
                            )
                            .shadow(color: selectedQuit ? Color(hex: 0xEF4444).opacity(0.5) : .clear, radius: selectedQuit ? 12 : 0)
                    }
                    .buttonStyle(.plain)
                    .onHover { if $0 { selectedQuit = true } }
                }
                .animation(.spring(response: 0.2, dampingFraction: 0.84), value: selectedQuit)

                HStack(spacing: 18) {
                    ConsoleKeycapHint(key: "←→", label: "Elegir", theme: theme)
                    ConsoleKeycapHint(key: "A", label: "Confirmar", theme: theme, emphasized: true)
                    ConsoleKeycapHint(key: "B", label: "Cancelar", theme: theme)
                }
            }
            .padding(28)
            .frame(width: 440)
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
            .shadow(color: theme.focusGlow, radius: 26, y: 10)
        }
    }
}
