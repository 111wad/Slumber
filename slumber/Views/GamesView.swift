import SwiftUI

/// Game list for melonDS: picks a game with the controller and opens it directly.
struct GamesView: View {
    enum Row: Identifiable {
        case game(GameLibraryService.Game)
        /// Back to melonDS when it is open; otherwise opens it without a game.
        case emulator
        case chooseFolder

        var id: String {
            switch self {
            case .game(let game): game.id
            case .emulator: "emulator"
            case .chooseFolder: "folder"
            }
        }
    }

    let library: GameLibraryService
    let isEmulatorRunning: Bool
    let theme: SlumberTheme
    @Binding var focusedIndex: Int
    let onSelect: (Row) -> Void
    let onBack: () -> Void
    @Environment(\.slumberTopSafeInset) private var topSafeInset

    static func rows(library: GameLibraryService, isEmulatorRunning: Bool) -> [Row] {
        let games = library.games.map(Row.game)
        return isEmulatorRunning ? [.emulator] + games + [.chooseFolder] : games + [.chooseFolder, .emulator]
    }

    var body: some View {
        let rows = Self.rows(library: library, isEmulatorRunning: isEmulatorRunning)
        ZStack {
            SlumberBackdrop(theme: theme)

            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 16) {
                    Button(action: onBack) {
                        Label(tr("Back to Hub", "Volver al Hub"), systemImage: "chevron.left")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.textPrimary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .slumberMacOSPillSurface(theme: theme)
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nintendo DS")
                            .font(theme.titleFont(size: 30, weight: .medium))
                            .tracking(-0.6)
                            .foregroundStyle(theme.textPrimary)
                        Text(subtitle)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                }

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 2) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                rowView(row, index: index)
                            }
                        }
                        .padding(6)
                        .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
                        .frame(maxWidth: 980)
                        .frame(maxWidth: .infinity)
                    }
                    .onChange(of: focusedIndex) { _, index in
                        guard rows.indices.contains(index) else { return }
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(rows[index].id, anchor: .center)
                        }
                    }
                }

                HStack(spacing: 22) {
                    ConsoleKeycapHint(key: "↑↓", label: tr("Navigate", "Navegar"), theme: theme)
                    ConsoleKeycapHint(button: .a, label: tr("Open", "Abrir"), theme: theme, emphasized: true)
                    ConsoleKeycapHint(button: .b, label: tr("Back to Hub", "Volver al Hub"), theme: theme)
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .slumberMacOSPillSurface(theme: theme, fill: theme.surfacePanel)
            }
            .padding(.horizontal, 52)
            .padding(.top, max(28, topSafeInset + 8))
            .padding(.bottom, 24)
        }
    }

    private var subtitle: String {
        guard let folder = library.folder else {
            return tr("Choose the folder where you keep your games", "Elige la carpeta donde guardas tus juegos")
        }
        if library.games.isEmpty && !library.isLoading {
            return tr("No .nds games in \(folder.path)", "No hay juegos .nds en \(folder.path)")
        }
        return folder.path
    }

    private func rowView(_ row: Row, index: Int) -> some View {
        let isFocused = focusedIndex == index
        let (title, detail, symbol): (String, String, String) = switch row {
        case .game(let game):
            (game.title, game.url.lastPathComponent, "gamecontroller.fill")
        case .emulator where isEmulatorRunning:
            (tr("Back to melonDS", "Volver a melonDS"), tr("It is open right now", "Está abierto ahora mismo"), "play.fill")
        case .emulator:
            (tr("Open melonDS without a game", "Abrir melonDS sin juego"), tr("For its own settings", "Para sus propios ajustes"), "gearshape.fill")
        case .chooseFolder:
            (tr("Choose Games Folder", "Elegir carpeta de juegos"), library.folder?.path ?? tr("None yet", "Ninguna todavía"), "folder.fill")
        }

        return HStack(spacing: 16) {
            if case .game(let game) = row, let icon = game.icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.none)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.92))
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                    .slumberMacOSIconBadge(theme: theme, size: 44, cornerRadius: 11, isFocused: isFocused)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.textSecondary)
                    .truncationMode(.middle)
            }
            .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .slumberMacOSGroupedRow(theme: theme, cornerRadius: 14, isFocused: isFocused)
        .contentShape(Rectangle())
        .onHover { if $0 { focusedIndex = index } }
        .onTapGesture {
            focusedIndex = index
            onSelect(row)
        }
        .id(row.id)
    }
}
