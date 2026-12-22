import AppKit
import SwiftUI

/// Game list of melonDS.
extension ContentView {
    var isGamesAppRunning: Bool {
        gamesApp?.bundleIdentifier.map(launcher.runningBundleIDs.contains) ?? false
    }

    var gamesEntries: [GamesView.Entry] {
        GamesView.entries(library: gameLibrary, showsAllGames: isShowingAllGames)
    }

    func openGames(for app: CustomHubApp) {
        gamesApp = app
        isShowingAllGames = false
        gamesFocusedIndex = 0
        withAnimation(.easeInOut(duration: 0.24)) {
            route = .games
        }
        refreshGames()
    }

    func refreshGames() {
        Task {
            await gameLibrary.refresh()
            if gameLibrary.games.isEmpty {
                // Nothing to play yet: start on the folder.
                isShowingAllGames = false
                gamesFocusedIndex = max(0, gamesEntries.count - 1)
            } else {
                gamesFocusedIndex = min(gamesFocusedIndex, gamesEntries.count - 1)
            }
        }
    }

    /// From the whole list to the covers, and from the covers to the Hub.
    func leaveGames() {
        guard isShowingAllGames else {
            returnToHub()
            return
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            isShowingAllGames = false
            gamesFocusedIndex = gamesEntries.firstIndex { $0.id == GamesView.Entry.allGames.id } ?? 0
        }
    }

    func activateFocusedGamesEntry() {
        let entries = gamesEntries
        if entries.indices.contains(gamesFocusedIndex) { activateGamesEntry(entries[gamesFocusedIndex]) }
    }

    /// The covers stay behind the emulator, so Home comes back to them.
    func activateGamesEntry(_ entry: GamesView.Entry) {
        guard let gamesApp else { return }
        var game: URL?
        switch entry {
        case .allGames:
            withAnimation(.easeInOut(duration: 0.2)) {
                isShowingAllGames = true
                gamesFocusedIndex = 0
            }
            return
        case .chooseFolder:
            if gameLibrary.chooseFolder() {
                gamesFocusedIndex = 0
                refreshGames()
            }
            return
        case .game(let selected):
            // Opening it again would restart it: the open game just comes back to the front.
            if !isGamesAppRunning || openGameID != selected.id {
                game = selected.url
                openGameID = selected.id
            }
        case .emulator:
            break
        }
        let outcome = launcher.launchCustomApp(
            gamesApp,
            opening: game
        )
        // The pointer and the buttons both need the permission.
        handleLaunchOutcome(outcome, needsAccessibilityHint: true)
    }
}
