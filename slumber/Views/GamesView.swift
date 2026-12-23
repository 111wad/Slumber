import SwiftUI

/// Nintendo DS games as Hub covers: the last ones played, the whole list, and melonDS's settings and folder below.
struct GamesView: View {
    enum Entry: Identifiable {
        case game(GameLibraryService.Game)
        case allGames
        /// Back to melonDS when it is open; otherwise opens it without a game.
        case emulator
        case chooseFolder

        var id: String {
            switch self {
            case .game(let game): game.id
            case .allGames: "all"
            case .emulator: "emulator"
            case .chooseFolder: "folder"
            }
        }
    }

    /// Two rows of four, with the last cover for the whole list.
    private static let recentCount = 7
    private static let footerCount = 2

    let library: GameLibraryService
    let appID: String
    let isEmulatorRunning: Bool
    let openGameID: String?
    let showsAllGames: Bool
    let theme: SlumberTheme
    let displayMode: ActiveDisplayMode
    @Binding var focusedIndex: Int
    let onSelect: (Entry) -> Void
    let onBack: () -> Void
    @Environment(\.slumberTopSafeInset) private var topSafeInset
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// In focus order. The covers end with the two entries of the row below them.
    static func entries(library: GameLibraryService, showsAllGames: Bool) -> [Entry] {
        if showsAllGames { return library.games.map(Entry.game) }
        let covers = library.games.isEmpty ? [] : library.recentGames.prefix(recentCount).map(Entry.game) + [.allGames]
        return covers + [.emulator, .chooseFolder]
    }

    static func nextIndex(
        from index: Int, direction: GamepadDirection, entries: [Entry], showsAllGames: Bool, columns: Int
    ) -> Int {
        if showsAllGames {
            switch direction {
            case .up: return max(0, index - 1)
            case .down: return max(0, min(entries.count - 1, index + 1))
            case .left, .right: return index
            }
        }
        let covers = entries.count - footerCount
        if index >= covers {
            // Below the covers, the two entries sit under the middle columns.
            switch direction {
            case .left: return covers
            case .right: return covers + 1
            case .down: return index
            case .up:
                guard covers > 0 else { return index }
                let lastRow = (covers - 1) / columns * columns
                return min(covers - 1, lastRow + columns / 2 - 1 + index - covers)
            }
        }
        switch direction {
        case .left: return index % columns > 0 ? index - 1 : index
        case .right: return index % columns < columns - 1 && index + 1 < covers ? index + 1 : index
        case .up: return index >= columns ? index - columns : index
        case .down:
            if index + columns < covers { return index + columns }
            if (index / columns + 1) * columns < covers { return covers - 1 }
            return index % columns < columns / 2 ? covers : covers + 1
        }
    }

    var body: some View {
        let entries = Self.entries(library: library, showsAllGames: showsAllGames)
        let isTV = displayMode == .tv
        GeometryReader { proxy in
            let horizontalPadding = max(isTV ? 64 : 44, min(96, proxy.size.width * (isTV ? 0.065 : 0.055)))
            ZStack {
                // Fills the window. The backdrop is in `ContentView`.
                Color.clear

                VStack(alignment: .leading, spacing: 0) {
                    header
                        .padding(.horizontal, horizontalPadding)
                        .padding(.top, max(isTV ? 34 : 24, topSafeInset + 8))
                        .zIndex(10)

                    ScrollViewReader { scroll in
                        ScrollView(.vertical, showsIndicators: false) {
                            Group {
                                if showsAllGames {
                                    gameList(entries)
                                } else {
                                    covers(entries, width: proxy.size.width - horizontalPadding * 2, isTV: isTV)
                                }
                            }
                            .padding(.horizontal, horizontalPadding)
                            .padding(.vertical, isTV ? 40 : 30)
                        }
                        .scrollClipDisabled(!showsAllGames)
                        .onChange(of: focusedIndex) { _, index in
                            guard entries.indices.contains(index) else { return }
                            withAnimation(.easeOut(duration: 0.2)) {
                                scroll.scrollTo(entries[index].id, anchor: .center)
                            }
                        }
                    }

                    footer
                        .padding(.horizontal, horizontalPadding)
                        .padding(.bottom, isTV ? 30 : 22)
                        .zIndex(10)
                }
            }
        }
    }

    // MARK: - Covers

    private func covers(_ entries: [Entry], width: CGFloat, isTV: Bool) -> some View {
        let columns = displayMode.hubColumnCount
        let spacing: CGFloat = isTV ? 30 : 24
        let tileWidth = max(0, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        let covers = Array(entries.dropLast(Self.footerCount).enumerated())
        let footer = Array(entries.enumerated().suffix(Self.footerCount))

        return VStack(spacing: isTV ? 34 : 24) {
            if !covers.isEmpty {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columns),
                    spacing: isTV ? 34 : 24
                ) {
                    ForEach(covers, id: \.element.id) { index, entry in
                        tile(entry, index: index, aspect: 1.62, isTV: isTV)
                    }
                }
            } else if !library.isLoading {
                Text(emptyMessage)
                    .font(.system(size: isTV ? 22 : 17, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 90)
            }

            HStack(spacing: spacing) {
                ForEach(footer, id: \.element.id) { index, entry in
                    tile(entry, index: index, aspect: 3.6, isTV: isTV)
                        .frame(width: tileWidth)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func tile(_ entry: Entry, index: Int, aspect: CGFloat, isTV: Bool) -> some View {
        let item = hubItem(for: entry)
        var icon: NSImage?
        var isOpen = false
        if case .game(let game) = entry {
            icon = game.icon
            isOpen = isEmulatorRunning && openGameID == game.id
        }
        return AppleTVAppTile(
            item: item,
            appIcon: icon,
            customCover: nil,
            isRunning: isOpen,
            isPinned: false,
            isOrganizing: false,
            isGrabbed: false,
            jiggleReversed: false,
            reduceMotion: reduceMotion,
            theme: theme,
            accent: theme.accent(for: item.accentIndex),
            isFocused: focusedIndex == index,
            tileAspect: aspect,
            isTVMode: isTV,
            titleLines: 2
        )
        .onHover { if $0 { focusedIndex = index } }
        .onTapGesture {
            focusedIndex = index
            onSelect(entry)
        }
        .id(entry.id)
    }

    /// The Hub's cover draws these: a game like an app with its icon, the rest like Slumber's own sections.
    private func hubItem(for entry: Entry) -> HubAppItem {
        switch entry {
        case .game(let game):
            HubAppItem(
                id: game.id, title: game.title, systemImage: "gamecontroller.fill", accentIndex: 4,
                action: .launchCustomApp(CustomHubApp(id: appID, name: game.title, bundleIdentifier: nil, appPath: game.url.path))
            )
        case .allGames:
            HubAppItem(
                id: entry.id, title: tr("All Games (\(library.games.count))", "Todos los juegos (\(library.games.count))"),
                systemImage: "square.grid.2x2.fill", accentIndex: 0, action: .openPackages
            )
        case .emulator:
            HubAppItem(
                id: entry.id,
                title: isEmulatorRunning ? tr("Back to melonDS", "Volver a melonDS") : tr("melonDS Settings", "Ajustes de melonDS"),
                systemImage: isEmulatorRunning ? "play.fill" : "gearshape.fill", accentIndex: 0, action: .openSettings
            )
        case .chooseFolder:
            HubAppItem(
                id: entry.id, title: tr("Games Folder", "Carpeta de juegos"),
                systemImage: "folder.fill", accentIndex: 0, action: .openSettings
            )
        }
    }

    // MARK: - Whole list

    private func gameList(_ entries: [Entry]) -> some View {
        LazyVStack(spacing: 2) {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                if case .game(let game) = entry {
                    row(game, isFocused: focusedIndex == index)
                        .onHover { if $0 { focusedIndex = index } }
                        .onTapGesture {
                            focusedIndex = index
                            onSelect(entry)
                        }
                        .id(entry.id)
                }
            }
        }
        .padding(6)
        .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
        .frame(maxWidth: 980)
        .frame(maxWidth: .infinity)
    }

    private func row(_ game: GameLibraryService.Game, isFocused: Bool) -> some View {
        HStack(spacing: 16) {
            if let icon = game.icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            } else {
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                    .slumberMacOSIconBadge(theme: theme, size: 44, cornerRadius: 11, isFocused: isFocused)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(game.title)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                Text(game.url.lastPathComponent)
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.textSecondary)
                    .truncationMode(.middle)
            }
            .lineLimit(1)
            Spacer()
            if isEmulatorRunning && openGameID == game.id {
                Text(tr("Open", "Abierto"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .slumberMacOSPillSurface(theme: theme)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .slumberMacOSGroupedRow(theme: theme, cornerRadius: 14, isFocused: isFocused)
        .contentShape(Rectangle())
    }

    // MARK: - Header and footer

    private var backLabel: String {
        showsAllGames ? tr("Back", "Volver") : tr("Back to Hub", "Volver al Hub")
    }

    private var emptyMessage: String {
        guard let folder = library.folder else {
            return tr("Choose the folder where you keep your Nintendo DS games.", "Elige la carpeta donde guardas tus juegos de Nintendo DS.")
        }
        return tr("No .nds games in \(folder.path)", "No hay juegos .nds en \(folder.path)")
    }

    private var header: some View {
        HStack(spacing: 16) {
            Button(action: onBack) {
                Label(backLabel, systemImage: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .slumberMacOSPillSurface(theme: theme)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(showsAllGames ? tr("All Games", "Todos los juegos") : "Nintendo DS")
                    .font(theme.titleFont(size: 30, weight: .medium))
                    .tracking(-0.6)
                    .foregroundStyle(theme.textPrimary)
                if let folder = library.folder {
                    Text(folder.path)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer()
        }
    }

    private var footer: some View {
        HStack(spacing: 22) {
            ConsoleKeycapHint(key: showsAllGames ? "↑↓" : "↑↓←→", label: tr("Navigate", "Navegar"), theme: theme)
            ConsoleKeycapHint(button: .a, label: tr("Open", "Abrir"), theme: theme, emphasized: true)
            ConsoleKeycapHint(button: .b, label: backLabel, theme: theme)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .slumberMacOSPillSurface(theme: theme, fill: theme.surfacePanel)
    }
}
