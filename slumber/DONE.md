# Slumber — DONE (Current Status)

> How Slumber works today, by area. Pending work: [TODO.md](./TODO.md). Dates: [DEVLOG.md](./DEVLOG.md). Map of the code: `CLAUDE.md` at the
> root of the repository. The longer version of this file, with the history of the old Spotify console and Brave TV, is in git up to `bf5ba10`.

## Project
- **Stack:** Swift, SwiftUI, AppKit, Metal, SceneKit, WebKit, `GameController`, `IOKit.hid`, `IOKit.ps`, CoreAudio, `DisplayServices`, CoreWLAN, `AXUIElement` / `CGEvent`. Apple Silicon, not sandboxed.
- **Test hardware:** MacBook Air M4 (macOS 27.3), 8BitDo Ultimate 2 (BLE), Xbox Series X (USB), AirPods and wired headphones.
- **Version** (`App/AppVersion.swift`, `.githooks/pre-commit`): shown at the top right of Settings. The hook raises patch and build on every commit, keeps a version edited by hand, and does not bump twice on `--amend`. Skip once with `SLUMBER_SKIP_VERSION_BUMP=1`.
- **Icon and logo:** `AppIcon` follows Apple's macOS grid (1024 canvas, 824 squircle, transparent outside). `SlumberLogo` (1024) is the same artwork full-bleed, because each view clips it. Always draw it with `SlumberLogoImage(size:)`: it reduces the artwork to the exact pixels of the screen, otherwise its thin rings look jagged.
- **Distribution:** GitHub release plus `brew install --cask 111wad/tap/slumber` (`auto_updates true`). Not signed with a Developer ID or notarized.
- **README pictures** (`docs/`): the real screens at 1440×900 points, in English, with the apps installed on the test Mac. They were taken from a temporary copy of the project that opens each screen and captures its own window, so no Screen Recording permission is needed and the app itself has no code for it.

## 1. Controllers
Files: `Controllers/`, `ControllerModels/`, `controller-models/` (root of the repository), `Services/SystemMediaControlService.swift`.

- **Input:** `GameController` in the foreground and background, plus a passive HID reader for the **8BitDo Ultimate 2** over BLE (`0x2DC8:0x6012`): real battery (byte 14, per SDL3) and `L4 R4 PL PR Square Home`. Both run only with a controller connected and stop during Steam. `"Controller"` is resolved to Xbox / DualSense / DualShock 4.
- **Several controllers at once** (`ControllerSession.swift`): each one has its own settings, battery, repeats, macros and long presses, so using one never cuts off the other. The one *in use* is the last that pressed or pushed something: it decides the button names, the pointer speed and `gamepadManager.state`. All of them count as one only for the Infuse pointer and in melonDS (`combinedSnapshot`).
- **Which controller is it** (`ControllerIdentity.swift`): `GameController` only gives the model, so each controller is paired with its device in macOS's HID registry, which has the brand, the model and an ID that never changes: the Bluetooth address (`mac-…`) or, by USB, the serial number (`sn-…`). Sony controllers have no serial number by cable, but they tell their address when asked (feature report `0x09`, or `0x12` on the DualShock 4). The pairing uses an undocumented GameController property (`hidServices`); if it is missing, the name and the order they connect in.
  - **Without an ID** (marked with **?** in the editor) it is remembered by its model and USB port. If it changes ports and only one saved controller of that model is free, it is that one; otherwise the user chooses.
  - **Two identical ones already on when Slumber opens:** macOS may not say which is which. They work, but they also have the **?** until one is turned off and on, or the user chooses.
  - **The same controller by cable, Bluetooth or receiver** can have a different ID in each. A 2.4G receiver gives its own number, not the controller's. The user links them once in its details, and both open the same settings.
- **8BitDo notes:** View had a ~300 ms delay, fixed with `preferredSystemGestureState = .disabled`. Star and Profile are handled by the controller's firmware.
- **Button names** (`ControllerLayout.swift`): Xbox or PlayStation, following the controller in use, or fixed in Settings → Button Layout. Only labels change, since GameController maps by position. Use `ConsoleKeycapHint` and `buttonName(_:)` / `buttonComboName(_:_:)`.
- **Default buttons**, all editable: Home → Hub, Y → Settings, X → theme, View → Quick Menu, Menu → App Options, L3 → close the app, R3 → full screen. On the 8BitDo, L4/R4 are volume and PL/PR brightness.
- **Editor** (`ControllerSettingsView.swift`): the 3D controller surrounded by the 18 buttons, and macros of 2–3 buttons (on press or holding 0.5 s). The first row chooses the controller and the second one the Hub or an app. *Hub (global)* is also what every app uses for the buttons it does not set. It stays on the chosen controller even if another one is used. Buttons the controller does not have say *Not detected*. `A` and `B` are protected in Slumber's menus. Shortcuts pause in Steam, in this screen and in the 3D viewer.
- **Name and details** (`ControllerDetailsView.swift`, A on the chosen controller): brand, model, ID or why there is none, detected buttons, name (on-screen or physical keyboard, up to 18 characters) and *Which controller is it?*.
- **Copy settings** (`ControllerCopy.swift`, `ControllerCopyView.swift`): X in the editor, or *Copy settings* next to the controller, once two controllers are saved. It asks from which one, to which one (also those not connected) and what: everything (Hub, apps, combos, deadzone and pointer), the Hub or one app.
  - Only the buttons both have are copied, and the combos that use only those. The target keeps the rest: an Xbox does not erase what L4 or R4 do on an 8BitDo.
  - `ControllerCopyPlan` works out the result and the list of changes before touching anything. If the buttons do not match, or something would be deleted or replaced, a warning lists it with *Cancel* (chosen first) and *Continue*. If it only adds, it copies at once.
  - An app is copied with only what it changes itself; its other buttons follow the Hub of the target.
- **Settings of each controller** (`ControllerProfileStore.swift`, `slumber.controllerProfiles.v2`): a profile with a `device` belongs to that controller; without it, it is the starting point of its model. A new controller copies the settings of its model, or the default ones. The old settings, one per model (`v1`), are read once and stay on disk untouched. Migrations never overwrite what the user changed. The Home button options are still the same for every controller.
- **3D viewer** (`Gamepad3DView.swift`, SceneKit): animated buttons, sticks and triggers that light up in the color of the theme. Auto-Zoom focuses on what is pressed; also Front, Top, Rear and 360°. It shows the model of the controller in use if the user downloaded it, and the generic one otherwise.
  - **Models** (`ControllerModels/`, which uses nothing from the rest of Slumber): each one is a GLB and its manifest, `<id>.controller.json`, with id, name, file, version, license, author, source, download address, size in bytes, SHA-256, the controllers it stands for, the mesh of each button and its colors. The app comes with the manifests and one GLB, the generic one (`ControllerModels/xbox-one.glb`). There are four: DualSense, DualShock 4, Xbox One and 8BitDo Ultimate 2 (CC BY 4.0, authors in `CREDITS.md`). `GLBReader` opens it, because macOS only opens USDZ and OBJ. `ControllerModelLibrary` looks in its `sources`: today only `DownloadableControllerModels`, which reads the manifests of the app and the GLBs in `~/Library/Application Support/Slumber/ControllerModels`. It never downloads.
  - **Generic controller:** the Xbox One (`isGeneric`), for every controller without a model, or whose model is not downloaded or is damaged, and without a controller. It is never downloaded or deleted, and its color is chosen in the 3D models panel. It has no Share, L4, R4, PL or PR: they do not light up, but the camera goes to where they would be (`closeUp`). Its buttons are called by their Xbox letters, the ones drawn on it, also with PlayStation names. Its GLB is also in `controller-models/`, because Slumber 1.4.0 downloads it from there.
  - **Downloads** (Settings › 3D Controller Models, `ControllerModelStore.swift` and `ControllerModelsView.swift`): the user marks the models, sees their size and the total, and downloads them one after another from `controller-models/` on GitHub (`main`), with progress and Cancel. One that fails says why in its row and does not stop the rest; a file with another SHA-256 is thrown away. Closing the panel does not stop them. Deleting asks first, erases the file, not to the Trash, and keeps the color. Nothing is downloaded on its own. A GLB with another size counts as not downloaded.
  - **Suggestion** (`ControllerModelSuggestion.swift`): opening the controller settings, from the Hub or from Settings, with a controller whose model is not downloaded offers it, with its size: *Download* or *Use the generic one*. Only once per controller and model (`slumber.controllerModelSuggestions`), whatever the answer. The panel shows the progress, the reason if it fails, and closes when the model arrives; closing it first does not stop the download. A controller with no model, not even a similar one, is not asked anything.
  - **Similar models:** `similar` in a manifest lists controllers of the same brand that use it while they have none of their own: the Xbox One stands in for the Xbox Series X|S, the 360 and the Elite, the DualShock 4 for older DualShocks, and the 8BitDo Ultimate 2 for the Ultimate 2C, which has no back paddles. Not when it lacks one of their paddles. The suggestion says it is not the same controller. The Xbox ones are not asked anything, because the Xbox One comes with the app.
  - **X in the panel** deletes, instead of what the Hub has assigned to it (`isShowingControllerModels`).
  - **Colors:** variants of material of the same GLB, never another file. Each color in the manifest says which materials get a plain color (`materials`), which keep their picture tinted (`tints`), and how much light it needs. The first one is the GLB as it is. They are painted before the buttons are prepared, so pressed buttons light up the same. Saved per model (`slumber.controllerModelColors`) and in the JSON backup. On the DualShock 4, a color replaces the picture of the shell, so its small printed marks go away.
  - **8BitDo Ultimate 2:** made from a model of the Ultimate 2C, with the back paddles, the buttons in the middle and the rings of light added. Purple, black or white. The rings do not change with the color. The star is drawn but does not light up: the controller does not send it.
  - **Drawing it** (`Gamepad3DModelRig.swift`): how each button moves, lights up (emissive material) and is framed is worked out from its mesh, so a new model only needs its manifest. A black controller also says there how much more light it needs (`light`), and one with a one-piece D-pad which node tilts (`dpad`). A pressed button lights up whole and its mark stays darker; a mark lighter than its button is a material whose name starts with `mark`.
  - **Which one is shown** (`Gamepad3DSubject`): the model of the controller in use; a DualSense, with PlayStation names set by hand in Button Layout and another brand or no controller. The generic one, with any other controller, when the model lacks one of its buttons (L4, R4, PL, PR), and when it is not downloaded, or its file is damaged (the reason goes to the log).
  - **Looked for and not included** (2026-12-22): **Xbox Series X|S**, because no model found can be redistributed (they come from Microsoft's own file, do not say where they come from, or are one single piece); it uses the one of the Xbox One.
- **Who gets the controller:** `AppLauncherService.ownControllerBundleIDs` (Spontrol, Kodi, Moonlight, RetroArch, PCSX2, ARMSX2) read it themselves, so Slumber only listens to Home there. In Kodi the Quick Menu button also works.

### Steam
- Before opening Steam, Slumber drops its controller callbacks, stops the HID reader and battery polling, and hides. While Steam or one of its games is in front nothing reaches Slumber, except a **Home-only watcher** (`refreshSteamHomeWatcher()`).
- **Home Button in Steam** (Steam's App Options): *Slumber* returns on every press; *Steam* returns when Home is held ~0.7 s, or at once if Steam is minimized. `isSteamSessionVisibleInFront()` checks window owner and bounds only, so it needs no Screen Recording permission.
- `SteamLaunchService` opens `Steam.app` through `NSWorkspace` with only `PATH` and `HOME`, then `steam://open/bigpicture`. It never starts `steam_osx` itself.
- When Steam ends, `restartControllerDetection()` runs 1.5 s later, because Steam can still hold the HID device. Settings has the same action by hand.

## 2. Hub and look
Files: `Views/HubView.swift`, `Models/HubApp.swift`, `UI/`, `Shaders/`.

- **Tiles:** first row in a Dock panel and a grid below, 1.62:1 covers, real app icons, and custom covers kept apart for dark and light themes (`Application Support/Slumber/Covers/`).
- **Organizing:** hold A (0.45 s) or drag. **Y** pins a tile to its slot; pinned tiles never move and the others flow around them (`orderedHubItems`, `toggleHubPin`, `moveHubItemToIndex` in `UI/Theme.swift`).
- **Remove from Hub:** hides a tile (`hiddenHubItemIDs`); apps added by hand are taken off the list. It comes back from Packages, from Add a Mac App, or by installing the app again. Slumber's own sections cannot be removed.
- **Open apps** glow in their color. `runningBundleIDs` observes `NSWorkspace.runningApplications`, without polling: macOS sometimes sends no termination notice for Infuse, which left it as open. YouTube counts VacuumTube only.
- **6 themes:** macOS Graphite (default), Charcoal & Sage, Sage Patchwork (static), Indigo & Lava (Metal shader), Cluster Labs and Oceanic Glass (light; these last three are animated, at 30 frames per second on any display: at 60 the GPU used about three times the power). Animations stop in the background, with Reduce Motion, or from Settings. Themes that no longer exist open Sage Patchwork (`SlumberPalette(savedID:)`), also in imported backups.
- **Top bar:** download, controllers, personal audio in use (AirPods battery through `system_profiler`, every 90 s), MacBook battery (event-driven; amber when the charge is limited), network (1.5 MB probe every 90 s, only in the Hub), clock.
- **Quit Slumber:** ⏻ button, B in the Hub, or the Quick Menu; always asks first.
- **Smooth focus:** a border with a gradient is drawn by the CPU, so animating its colors or its width draws it again on every frame. Each surface in `UI/ConsoleComponents.swift` (card, pill, row) has one still look at rest and another in focus, and they fade. Texts and symbols change color at once (`slumberInstantFocusColor`).
- **Grids:** `SlumberGrid` for the ones that are always whole (Hub, themes, button map). `LazyVGrid` placed and drew its cells again while scrolling; it stays in Games, where the list can be long.
- **App icons** are kept (`AppLauncherService`) and looked up again only when the installed apps are: a view never reads the disk while it is drawn.
- `ScrollViewReader` with `.scrollClipDisabled(true)` keeps the focus glow from being cut. The cursor hides with the controller, or after 2.5 s.

## 3. Screens and full screen
Files: `Services/DisplayModeManager.swift`, `Services/AccessibilityControlService.swift`, `App/WindowConfigurator.swift`.

- **Changing screens:** the transition lasts 0.24 s, and only what the window shows is built for it. The rest waits for `slumberScreenTransition` (0.3 s): the lower sections of Settings and Packages (at once if the focus gets there first), the 3D controller (`Gamepad3DLiveView`), and looking for installed apps, sizes and devices.
- **Backdrop:** a single one, in `ContentView`, behind every screen but YouTube. The theme cards use pictures drawn once (`ThemePreviewStore`).
- **MacBook / TV mode:** automatic by size (TV from 28") and name, or fixed in Settings. iPhone, iPad and Sidecar never count as a TV.
- **Slumber Screen:** Automatic (TV, then the largest external screen, then the MacBook) or a fixed one (`slumber.preferredScreenID`, not exported because it depends on the Mac). The Hub, the Quick Menu and every opened app go there.
- **Extend or Mirror:** changes macOS for every connected display. The main display stays as the source.
- **Own window:** its view does not ask the screens for their smallest size (`sizingOptions`), because the window sets its own. `SlumberMainWindow` covers the whole screen without the black notch bar. `slumberTopSafeInset` keeps headers below the notch.
- **Apps opened by Slumber** always go full screen; there is no setting. Order: `AXFullScreen`, the green button, then ⌃⌘F. Apps that restore their own full screen get up to 1.5 s first: catching Plex mid-animation broke it.
- **Synthetic keys** carry exactly the modifiers they ask for. Before, a Control left over from ⌃⌘F made Plex ignore the controller.
- **Plex HTPC** reads its window from `windowX/windowY` in `plex.ini` and ignores its `screen` key, so Slumber rewrites those keys while Plex is closed.
- **Steam Big Picture** is always created on the macOS main display. Slumber watches Steam's windows for 45 s and moves each one of at least 640×360 to the right screen, up to 8 corrections. Steam's `config.vdf` is never edited: it holds sign-in data.
- **Coming back:** `bringSlumberToFront()` insists after the Space animation, and `GamepadManager` reactivates Slumber if its window is visible but macOS left the focus on another app.
- **Log:** `~/Library/Logs/Slumber/slumber.log` (reset past 512 KB) has window moves and every step of the Steam watcher.

## 4. Quick Menu
Files: `Views/QuickMenuPanelController.swift`, `Views/QuickExitMenuView.swift`, `App/ContentView+QuickMenu.swift`.

- `NSPanel` that does not activate Slumber or change Space; it closes on its own when the app or Space changes. Volume, brightness, audio output (with earbud and case battery), controllers, network, music, notifications, and quitting the app.
- **Music:** `NowPlayingService` and `SpotifyLocalPlayer`, only the official Spotify app, through Apple Events.
- **Notifications:** `NotificationInboxService` reads Notification Center read-only: up to 50, from the `SocialApps` list, not blocked in System Settings, and only once the user has opened the list. The main menu shows counts, never text. Settings can turn it off, which also stops the reading.
- **Kodi:** `KodiKeymap` frees the View button, and `hide()` waits before giving the focus back.

## 5. Apps
Files: `Launchers/`, `Views/AppOptionsView.swift`, `Views/YouTubeTVView.swift`, `Controllers/ControllerProfileStore.swift`.

- **App Options:** Menu button or right click. Quit is the red button at the top (Y), only while the app is open. It is a normal quit, except PCSX2 and ARMSX2: they get a single SIGTERM, because ARMSX2 crashes on a normal quit and a second signal would stop them while saving.
- **Plex HTPC:** start, stop, update and refresh Plex Media Server (`127.0.0.1:32400`), which has no tile of its own. Never confused with Plex Desktop (`tv.plex.desktop`). Options shows the real resolution in `plex.ini`. The bars on a 16:10 panel are Plex's fixed 16:9.
- **YouTube:** VacuumTube (recommended) or the built-in one (WebKit with AdBlock); none is preinstalled. With Accessibility, Slumber sets `controller_support` to `false` in VacuumTube's `config.json` and sends it keys: arrows, A Enter, B Esc, X Space, Y search, LB/RB ←→, R3 Shift+Enter, Square subtitles. It never creates that file.
- **Infuse:** its own category of actions, right stick as pointer, `R2 +` ↑ ← → for audio and subtitles (`R2 + ↓` is free), and an optional gyroscope pointer with the 8BitDo. Gyro reports are off unless that is on.
- **Kodi, Moonlight, RetroArch, PCSX2, ARMSX2, melonDS:** all come from the `HubPackageApp` catalog.
  - RetroArch uses the `retroarch-metal` cask, which has no checksum, so only the size is verified.
  - PCSX2 and ARMSX2 open with `-bigpicture -fullscreen`. PCSX2 is Intel only (Rosetta, limited from macOS 28). ARMSX2's bundle only carries a commit name, so `PackageManagerService` remembers the version it installed.
  - **melonDS** opens from covers in Slumber (`GamesView`, `GameLibraryService`): the last 7 games, then the whole list. In games Slumber holds melonDS's own keys, read from its settings and never written, unless the user assigned the controller there. Right stick and R2 are the touch pen. Shortcuts and the Quick Menu are off. It is ad-hoc signed.
- **Spontrol** is a separate app (`~/Documents/spontrol`, `github.com/111wad/Spontrol`). Its Hub ID is still `spotify`, so saved order and covers keep working. App Options → Hub Icon chooses between its mark, Spotify and Spotifast.

## 6. Packages
Files: `Services/PackageManagerService.swift`, `PackageInstaller.swift`, `FileDownloader.swift`, `PackageDiskUsage.swift`, `Views/PackagesView.swift`, `Views/StartupModals.swift`.

- Nothing installs or updates without confirmation. Slumber only searches on its own on the very first launch (`slumber.lastSeenAppVersion` empty); later searches are ordered by the user.
- **Download:** parallel parts with retry, size and SHA-256 check, free-space check, cancel with the Menu button. **Install:** `.zip`, `.dmg`, `.tar.xz` (also inside a `.zip`) and signed `.pkg`. A running app is closed only when the new version is ready, and the old copy returns if the swap fails.
- **Sources:** GitHub releases or the public Homebrew catalog; Homebrew is not needed.
- **Folder:** `/Applications` or a custom one, external drives included. Checks that the volume is mounted and warns about exFAT, FAT32 and NTFS.
- **Removal:** to the Trash, wherever the app is, with Keep Settings or Delete Everything and the space each one frees. Data folders are a fixed list per app inside `~/Library`. Infuse's container is left out, because macOS asks for permission just to look at it.
- **Icons:** `Assets.xcassets/PackageIcons` holds those whose license allows it. Kodi, Plex, Infuse, Steam and Spotify keep a symbol because of their trademark rules. `CreditedProject` feeds Settings › Credits, and `CREDITS.md` ships inside the app.

## 7. Quick Start Guide
Files: `Views/OnboardingGuide.swift`, `App/ContentView+Services.swift`.

- Only on the first launch (`slumber.hasCompletedOnboarding`), before app detection. Steps: language, Home button, Accessibility, apps. A new step is a case of `OnboardingStep` with its `actions` and body.
- **Home button** reads macOS's own settings (`GCControllerHomeButtonSettingsManager`, only with a controller connected) and opens the right System Settings screen. If macOS opens Slumber with Home, it also brings it back from any app, or starts it.
- A release of A confirms only if its press started the Hub hold (`isConfirmHoldArmed`). Before, leaving the guide confirmed twice.

## 8. Backup and updates
- **JSON** (`ControllerProfileStore.swift`, schema v5, reads v1–v4): every setting, Hub order, pins and hidden tiles, custom apps, the color of each 3D controller model (not the models), covers (base64, reduced to 1620 px past 900 KB), and the profile, macros, name and ID (address or serial number) of each controller. Backups up to v4 have one profile per model: it goes to every saved controller of that model. The Slumber Screen is left out, because it depends on the Mac.
- **Slumber updates** (`SlumberUpdateService.swift`): checks GitHub releases never, weekly (default), monthly, or on every launch and daily. Installing downloads the `.zip` or `.dmg`, checks the bundle ID, swaps the app once Slumber quits, restores the old one if it fails, and opens it again. Xcode builds only open the release page. Validated by the user on 2026-12-23.
