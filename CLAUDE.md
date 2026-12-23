# Slumber

Controller-first macOS hub for a TV or MacBook: opens apps (Plex HTPC, Infuse, Steam, Kodi, emulators, YouTube), remaps
controllers per app, and shows a Quick Menu over any app. Spotify lives in its own app, Spontrol (`~/Documents/spontrol`);
Slumber only opens it.

Read only what the task needs: `slumber/TODO.md` (next work and pending checks) and the section of `slumber/DONE.md` for the
area being changed (how it works and why). `slumber/DEVLOG.md` is a dated log, rarely needed.

## Build

```sh
xcodebuild -project slumber.xcodeproj -scheme MyApp -configuration Debug -destination 'platform=macOS' -derivedDataPath <scratch folder> build CODE_SIGNING_ALLOWED=NO
```

Swift 5 mode with `MainActor` by default, SwiftUI + AppKit, macOS 27, not sandboxed. The `slumber/` folder is synchronized: new
`.swift` and `.metal` files join the target on their own. There are no tests: build, then the user checks on the Mac.

## Where things are (`slumber/`)

- `App/ContentView.swift`: all the app's state, the screen in front (`HubRoute`), and keyboard shortcuts. Its logic is split by screen:
  - `+Input`: where controller and keyboard actions go (`handleGamepadAction`, `handleDirection`, `handleConfirm`, `handleEscape`), and
    remapped buttons (`handleSystemControlAction`).
  - `+Hub`, `+AppOptions`, `+Games`, `+Settings`, `+Packages`, `+ControllerSettings`, `+QuickMenu`: focus and actions of each screen.
  - `+Navigation`: opening screens and toasts. `+Services`: connects the services at launch, plus the first-launch guide.
- `App/WindowConfigurator.swift`: edge-to-edge window, cursor hiding.
- `Views/`: what each screen draws. `HubView` also has the covers store (`HubCoverStore`).
- `Controllers/`: `GamepadManager` (input, repeat, who gets each press), `ControllerSession` (what each connected controller is holding),
  `ControllerIdentity` (brand, model and ID of each one), `HIDBatteryMonitor` (8BitDo raw reports), `ControllerProfileStore` (the settings
  of each controller, macros, JSON backup), `ControllerSettingsView` (button map), `ControllerDetailsView` (ID, name, which one it is),
  `ControllerCopy` and `ControllerCopyView` (copy settings from one to another, and its warning),
  `Gamepad3DView` (SceneKit viewer), `Gamepad3DModelRig` (presses, lights up and frames the buttons
  of a 3D model), `GamepadRadarView` (full-screen 3D viewer), `ControllerModelStore` and `ControllerModelsView` (downloads, colors and
  deletion of 3D models), `ControllerModelSuggestion` (offers the model of a new controller), `ControllerLayout` (Xbox/PlayStation names).
- `ControllerModels/`: the manifests of the 3D models of controllers and the module that reads the models. It uses nothing from the rest. The
  GLBs are in `controller-models/`, at the root of the repository: the user downloads them. Only the generic one, the
  Xbox One, comes with the app (`ControllerModels/xbox-one.glb`, the same file).
- `Launchers/`: opening apps. `AppLauncherService` (also which app is in front), Steam, Kodi keymap, melonDS settings.
- `Services/`: `PackageManagerService` (catalog, updates, installs, removals), `AccessibilityControlService` (keys, pointer and
  windows of other apps), `DisplayModeManager` (TV/MacBook, Slumber Screen, mirroring), audio, network, battery, notifications, updates.
- `Models/`: `HubApp` (Hub tiles), `HubPackageApp` (catalog of apps with their own tile), `CreditedProject`.
- `UI/`: `Theme.swift` (palettes, `SlumberTheme`, and the settings store `AppSettingsStore`), backdrops, keycaps, `tr()`.

## Common changes

- **New row in Settings:** case in `SettingsFocusItem`, its place in `rowsBelowThemes` (both in `SettingsView.swift`), its row in the view,
  and what it does in `activateFocusedSetting`. If ← → change its value, also add it to `changeFocusedSetting`.
- **New saved setting:** `AppSettingsStore`, plus the JSON export and import in `ControllerProfileStore`.
- **New app in Packages:** `ManagedPackageID`, `HubPackageApp`, then in `PackagesView.swift` its `PackagesFocusItem` case, its `packageID`, its
  place in `rows` and its row. A bundled icon also needs `CreditedProject` and `CREDITS.md`.
- **New 3D model of a controller:** its GLB in `controller-models/` as `<id>-<version>.glb` (a new version is a new file: older copies of Slumber
  still download the old one), its `<id>.controller.json` in `ControllerModels/` (what goes in it, colors included: `ControllerModelManifest`),
  and its author in `CREDITS.md`. Settings › Credits reads the manifest.

## Rules

- Everything must work with a controller alone; keyboard (arrows, Return/Space, Esc) and mouse do the same.
- Every visible string goes through `tr("English", "Español")`. Button names go through `buttonName(.a)` or `ConsoleKeycapHint`, never a
  hard-coded "A".
- Do not react to the controller while Steam is in front (only Home), and only to Home in apps that read it themselves
  (`ownControllerBundleIDs`; Kodi also lets the Quick Menu button through).
- Never install, update or remove anything without the user confirming it. Removed apps go to the Trash.
- Keep it light: no polling where macOS sends a notification, and animations stop in the background.
- `gamepadManager.state` changes on every stick movement: read it in small views, not in a whole screen.
- Smooth menus: never animate the colors or width of a border with a gradient (use the surfaces in `ConsoleComponents`), never read the disk in a
  view's `body`, and leave what a new screen does not show at first for after `slumberScreenTransition`.
- Version: `.githooks/pre-commit` raises the patch and build on every commit (enable once per clone:
  `git config core.hooksPath .githooks`). A version edited by hand in `project.xcproj` is kept.
- Update `TODO.md` and `DONE.md` with each change, and add a line to `DEVLOG.md`. In `DONE.md`, edit the area's section to describe how it
  works now instead of adding a dated one. Checks that need the real Mac or a controller go in `TODO.md`.
