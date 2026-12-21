# Slumber — TODO (Ideas & Roadmap)

> Current status and completed implementation: see [DONE.md](./DONE.md).

## Top User Priority
> The two key apps that must work **10/10** are **YouTube** (with controller support and no ads) and **Infuse** (Plex playback at maximum 4K/HDR quality through Infuse).

## Immediate Priority — v1.0 Wrap-up & Validations
- [x] **macOS 27 redesign (`UI Stacks`), 7 themes, Metal shader, and notchless edge-to-edge fullscreen (Part 7):** unified matte shell, `Sage Tartan (Green 1)` + `Sage Patchwork (Green 2)` with tiled `CGImage`, optimized Metal `Indigo & Lava` (1 height evaluation / 4 noise passes + `dfdx`/`dfdy`), `Apple TV Tweed` retired (migrated to `Green 1`), light themes `Cluster Labs` and `Oceanic Crystal` with independent light/dark custom covers (`schema v4`), mobile-style reordering (drag & drop + hold `A`), multi-controller with clean names (`Xbox`), active personal audio output only (with AirPods and case battery), unclipped clock/Quick Menu, and edge-to-edge fullscreen with `slumberTopSafeInset`. Validated by the user on Mac.
- [ ] **Review notch safe-area margin in secondary views:** apply `slumberTopSafeInset` where needed in `GamepadRadarView`, `SpotifyConsoleView`, and `YouTubeTVView` (already applied in Hub, Settings, Packages, and Controllers).
- [x] **Steam / controller handoff:** Steam launches via Launch Services from `SteamLaunchService.swift` with an environment limited to `PATH`/`HOME`; `steam_osx` is never invoked directly. Before opening any external app in the foreground, Slumber stops wireless discovery, removes `GameController` handlers, releases snapshots retaining elements, restores system gestures, and stops HID/battery polling. Steam retains full handoff until closed; non-Steam apps restore integrations when activated.
- [x] **Listener reset in Settings:** **System & Controllers > Reset controller detection** button to reinitialize Slumber's callbacks/HID and run an 8-second wireless discovery scan.
- [ ] **Steam — Home button lost after closing Steam:** when Steam is opened from Slumber and then closed, the controller's Home button is no longer recognized and the user cannot return to the controller's main screen. Slumber hands the controller over to Steam (suspends `GameController`/HID, restores system gestures) and resumes afterwards; a recovery step was added (`onSteamSessionEnded` → `restartControllerDetection()` 1.5 s after Steam exits, so Slumber re-captures Home once Steam releases the HID device). **Pending validation on Mac.** If it persists, check whether Steam stays alive in the background after its window is closed (still holding the device through Steam Input) and consider quitting it fully on return, or dropping the full handoff when Steam is not the foreground app.
- [ ] **Updates — publish the first GitHub release and test the installer:** create a release tagged `vX.Y.Z` (higher than the installed version) with a `.zip` of `slumber.app` (Release build, e.g. `ditto -c -k --keepParent slumber.app Slumber-X.Y.Z.zip`). Then, from a copy in `/Applications` (Xcode builds only open the release page), check: automatic and manual checks, the toast, download progress, the swap + relaunch, and the "Slumber updated to …" toast. Watch for macOS *App Management* blocking the swap if the release is signed with a different identity than the installed copy.
- [ ] **Decide: app detection modal after every version bump.** The modal opens on first launch and whenever `"version (build)"` changes (`PackageManagerService.pendingStartupDetectionTrigger`). Now that the pre-commit hook bumps the version on every commit, it will open after each commit's first launch. Option: only trigger it when the minor/major version changes (`0.1.x` → `0.2.0`).
- [ ] **Slumber custom logo (`AppIcon`) and startup animation:** design official app icon and brief animated splash before the Hub / detection modal (respecting *Reduce Motion*).
- [ ] **PRIORITY — Improve and optimize our native Spotify app (`Spotify Console`):**
  - [x] **Optimization (implemented 2026-12-21, see DONE.md):** adaptive polling, device list only while visible, Spotify distributed notifications, dropped no-op polls, isolated mini-player, optimistic transport, on-disk library cache, off-main artwork decoding.
  - [x] **Non-Premium (Spotify Free) users (implemented 2026-12-21):** account-less mode driving the official Spotify app via Apple Events + Free-account routing with automatic `PREMIUM_REQUIRED` fallback, ad handling, and explicit "requires Premium" messages for queue/device switching.
  - [x] **Languages:** remaining hard-coded Spotify strings localized (ES/EN).
  - **Pending validations on Mac (Spotify Console v1.6.0 + button layout):** with a **DualSense / DualShock 4**, Automatic switches every hint to ✕ ○ □ △, L1/R1, L2/R2, Create (Share on DS4) / Options and back to Xbox when an Xbox or 8BitDo controller takes over (press any button on it); forcing Xbox / PlayStation in **Settings → System & Controllers → Button Layout** works and survives a relaunch and a JSON export/import; check the bottom bars of the Hub, Settings, Packages, Quick Menu, startup modals, controller settings and Spotify Console, plus toasts like "Hold Create + Options to return". Spotify: the Soloist receiver shows as **Slumber** ("This Mac · Spotifast Speaker") in the device picker, the console Settings tab, the Now Playing pill and the Quick Menu.
  - **Pending validations on Mac (v1.5.0):** Maximized Home shows 8 tiles (4 in the Dock row + 4 below) of recent playlists/albums/Liked Songs/artists, no single songs, no duplicates; A on a playlist/album opens its detail, on Liked Songs opens the Liked tab, on an artist plays it; a followed playlist outside the first 30 shows its real name/cover (lookup), and an editorial one falls back to the song's album; the new icon in the Dock/Finder/Launchpad (macOS 27 may still frame legacy icons — if it does, build an Icon Composer `.icon`), and the new logo in the splash, Hub top bar and startup modal.
  - **Pending validations on Mac (v1.4.0):** Home in both layouts with the controller (arrows across shortcut rows and the two shelves, sideways scrolling, A opens shortcut / plays song / plays artist, Maximized big covers and Dock row), greeting in ES/EN at different hours, no repeated albums between shortcuts and Recently played, the **Reconnect Spotify** card for the new `user-top-read` scope (sign-in again, then top artists appear), playing an artist through the local Spotify app on Free (`play track "spotify:artist:…"`), Settings tab rows (Home layout, audio engine, devices, sign out) and the `Spotify Console 1.4.0` badge.
  - **Pending validations on Mac (previous):** first Automation consent dialog (Slumber → Spotify) and the hint shown while it is open; account-less mode end to end (A resumes last song with Spotify closed, Y opens Spotify, return with View + Menu); Liked Songs on a Free account through the local app (`spotify:user:{id}:collection` context — if the desktop app rejects it, fall back to `spotify:collection:tracks`); ad detection; library cache startup; that background `NSAppleScript` on a serial queue stays stable over long sessions.
  - **Pending validations (previous):** test *Liked Songs* playback (native context + fallback), inline floating device list, `L2/R2` ±10 s, and automatic fallback to official Spotify if Spotifast fails to register on Connect cloud.
  - **Distribution note:** if Slumber is ever shipped with Hardened Runtime (notarized DMG), add the `com.apple.security.automation.apple-events` entitlement or Apple Events to Spotify will be blocked.
  - **Later ideas:** **direct audio quality** / **standalone app** mode (would require integrating `librespot` in Rust to remove dependency on Spotifast/Spotify and Personal-tier `Client ID`); optional shortcut compatible with **Steam Big Picture** (passthrough) to open the Spotify widget mid-game without colliding with `Start`.
- [ ] **YouTube (polish & testing):** none of the 3 options come preinstalled (VacuumTube recommended). Confirm whether a gray screen still appears on VacuumTube's first launch after a clean install, and test **Brave TV** later.
- **Infuse `R2 + ↓`:** left unassigned; can be configured in the Audio section of the Infuse profile (Infuse only has an official shortcut to cycle forward through audio tracks, not backward).
- *(Upstream note for VacuumTube 2.1.1: its internal `Ctrl+O` menu in `settings/input.js` reads gamepad input even when `controller_support` is `false`; use mouse/keyboard inside it if double inputs occur.)*

## Upcoming Features & User Ideas

### Identity, Distribution & Internationalization
- [ ] **English default, language selector, and English code/docs (i18n):** add a **language selector** in Settings (**English by default** + Spanish and support for future languages via Xcode's `Localizable.xcstrings`), and translate all UI strings, code comments, and documentation (`README`, `DONE`/`TODO`) into English so the project can reach a wider audience.
- [ ] **v1.0 Release:** presentation `README.md` on GitHub, `DMG`/packaging, and sustained FPS verification with Instruments if more animated effects are added.

### Plex HTPC & Infuse Visual Quality
- **Crisp 4K Plex UI:** confirmed by the user. Top and bottom bars are caused by Plex HTPC's fixed 16:9 interface on the MacBook Air's 16:10 panel; there is no native setting to remove them without stretching or cropping the image.
- **Future improvement — Infuse gyro mouse:** user tested the gyroscope and reported low control/precision. Revisit motion filtering, sensitivity, and deadzone before offering it again as a usable option; currently disabled by default.

### Advanced Package Manager (Speed, Formats & QoL)
- [ ] **Prevent apps/packages from auto-updating because of Slumber:** make sure Slumber never triggers or allows automatic updates of installed apps/packages (disable built-in updaters when possible, pin installed versions, and only update when the user explicitly requests it), so that modified or patched installations are not overwritten behind the user's back.
- [ ] **Improve download speed** in the future (multi-part/parallel downloads or faster mirrors).
- [ ] **Support for command-based packages / non-ZIP installers** (e.g., `.pkg`, Homebrew casks, Chromium/Brave profiles with preinstalled uBlock Origin) alongside `.zip`/`.dmg`, while keeping automatic temp file cleanup bypassing Trash.
- [ ] **Automatic cloud sync:** full local JSON export/import (`schema v4`) already covers all settings and light/dark covers, with manual iCloud Drive backup; design automatic multi-Mac cloud sync in the future.
- [ ] **Expand initial detection list and test Brave:** currently covers YouTube (VacuumTube, Built-in, Brave TV), Music (Spotify Console, Spotifast, official Spotify), Infuse, Plex HTPC, and Steam; add more apps later.
- [ ] Automatic update detection for more catalog apps without full-disk scanning, plus new living-room packages (Jellyfin Media Player, Moonlight, RetroArch / EmulationStation) with source and size preview.

### Future Apps & Integrations (Low Priority · After Spotify)
- [ ] **Infuse — playback speed shortcuts on Spanish ISO keyboard:** `⇧]`, `⇧[`, and `⇧⌘[` (speed +/−/1×) use ANSI keycodes (`[`/`]`) which send `^`/`*` on a Spanish layout; verify whether Infuse accepts them or adapt keycode resolution per layout (also customizable in Infuse > Settings > Shortcuts). *(Non-priority.)*
- [ ] **Widget system and Photos gallery:** add a **Photos** section/support and extensible Hub (or bar/sidebar) widgets: **Photos widget**, **Weather widget**, **Calendar widget**, and more in the future.
- [ ] **WhatsApp and Messages notifications in Quick Menu** *(investigate safe integration/permissions on macOS to display alerts or recent messages in the floating panel)*.
- [ ] **Prime Video** (official macOS app).
- [ ] **IINA** (native macOS media player).
- [ ] **CSS Loader + SteamGridDB-style customization for Steam on macOS** *(user will research this independently for their Steam library)*.
- [ ] **Apple TV** (launching, fullscreen, and controller navigation).
- [ ] **Google Maps (Tauri + MapLibre GL JS):** add it as a lightweight desktop app built with **Tauri (Rust)** on the system `WKWebView`, using **MapLibre GL JS** for the map. Good balance if reusing Slumber's JS/TS UI; it has excellent future potential (vector layers, 3D terrain, and popups linking out to Google Street View). Other approaches (SwiftUI + MapKit, Leaflet/MapLibre in a local window) are discarded for now.
- [ ] **Apple Maps** *(investigate feasibility of living-room / controller usage)*.
- [ ] **Open Spatial** (spatial audio support and integration).
- [ ] **melonDS** (Nintendo DS emulator).
- [ ] **PCSX2** (PlayStation 2 emulator).
- [ ] **Discord** *(investigate feasibility for living-room / controller usage)*.
- [ ] **Voice Gemini and ChatGPT** (voice assistant directly inside Slumber).
- [ ] **8BitDo Software** (support/access to 8BitDo Ultimate Software).

### Kodi Support
- [ ] Add Kodi detection to the app scanner by checking its **Bundle Identifier** or `/Applications/Kodi.app`, then show it in the launcher as a media center. The key integration is a **passthrough mode** that monitors the foreground app through `NSWorkspace.shared.frontmostApplication`: while Kodi is active, Slumber should automatically pause its mouse and keyboard emulation so it does not interfere with Kodi's native controller support, matching the behavior used with Steam Big Picture.
- **Future improvement:** evaluate connecting to Kodi's local JSON-RPC API to show recently watched movies or TV shows directly in Slumber.

### Cover Art Pack System
- [ ] Create a manager for visual packs stored in `~/Library/Application Support/Slumber/Packs/`. Each pack can be a folder or a `.zip` file that Slumber automatically extracts on import. A pack should include a `pack.json` file with basic metadata (name, author, and version) and a mapping from each app's **Bundle Identifier** to its image (`.png` or `.webp`). Add a Settings selector to switch between installed packs or return to the default appearance.
- **Card image priority:** define a clear rendering order for each app: **1) User-selected manual cover → 2) Image from the active pack → 3) Native icon obtained through `NSWorkspace`**.

### Cloud Sync with a Google Account (Google Drive)
- [ ] Implement Google sign-in with OAuth 2.0 using `ASWebAuthenticationSession`, requesting only the `drive.appdata` permission. This allows Slumber to save and restore settings in the user's hidden Google Drive `appDataFolder`, enabling free sync across Macs without maintaining servers or accessing the user's other files. As a first step, centralize settings in a `Codable` model with local export/import (`slumber-backup.json`), referencing apps by **Bundle Identifier** rather than absolute paths so that restoring on another Mac enables only apps that are installed there.
- **Initial sync scope (full list to be defined later):** start by saving only 2 or 3 essentials—the visual theme, pinned apps and launcher order, and key preferences (such as Spotify vs. Spotifast). Leave out large local files and Mac-specific settings until the final scope is decided.
- **Publication note:** when Slumber becomes publicly available, move the Google Cloud project from *Testing* to *Production* and add a simple privacy policy (for example, on GitHub Pages).

### Assisted Navigation in Infuse (Computer Vision)
- [ ] Implement a dedicated mode while Infuse is in the foreground. Use `ScreenCaptureKit` to capture the active window and process it locally with Apple's `Vision` framework. With `VNDetectRectanglesRequest`, detect movie-cover rectangles in real time without loading large AI models or using significant resources. From the detected coordinates, when the user moves the controller's D-pad or stick, Slumber should find the center of the nearest cover in that direction and move the cursor there using `CGWarpMouseCursorPosition` (or mouse events through `CGEvent`). Keep a lightweight CoreML model (such as YOLO) as a future improvement only if small, non-rectangular UI buttons need to be detected.

### Modular First-Run Onboarding
- [ ] Create a **first-steps guide** shown the first time the user opens the app, built as independent steps so more can be added later without rebuilding the view. The first version should:
  - **Accessibility permission:** guide the user to grant Slumber access (*System Settings → Privacy & Security → Accessibility*).
  - **Install apps:** let the user pick and install the apps they want (via the Package Manager / initial app scanner).
  - **Remove the Home button opening Games:** step by step, configure macOS (*System Settings → Game Controllers*) so pressing the controller's Home/Guide button no longer opens Apple's native **Games** app, so Slumber can use it instead. Optionally keep Slumber resident in the menu bar (`MenuBarExtra`).
  - **Language:** choose the app language (English / Spanish).
  - **Initial app detector / scanner:** scan `/Applications` for compatible apps and games and let users choose which to add to the launcher.
  - **Extensible structure:** leave room for future steps such as theme selection and pack imports.

### Controller Type Detection (Xbox / PlayStation)
- [x] Done in `Controllers/ControllerLayout.swift` (see DONE.md §1, *Controller button layout*).
- [ ] **Follow-ups:** the 3D viewer's face-button labels are still drawn as A/B/X/Y on the Xbox-style model (it belongs to the future 3D controller catalog); a **Nintendo** layout (B/A swapped labels, −/+) for Switch Pro-style controllers if users ask for it.

### Icon Extraction and Spotify / Spotifast Support
- [ ] Get application icons with `NSWorkspace.shared.icon(forFile:)` instead of searching manually for `.icns` files inside app bundles. This avoids failures with modern apps whose icons are stored in `.car` catalogs and provides high-resolution icons. For Spotify and Spotifast, check which paths or **Bundle Identifiers** are installed: if the user has only one, show its icon and link to that app automatically; if both are installed, provide a Settings selector (saved with `@AppStorage`) to choose which app and logo to show.

### Global System Controls, Remapping & 3D Controller Catalog
- [ ] **Expand future remappable actions:** add any new user-requested actions (e.g., launch a specific app, mute microphone, night mode, screenshot).
- [ ] **3D controller database and catalog by brand and colorway (flagship future idea):**
  - Brands: **DualSense (PS5)**, **DualShock 4**, **Xbox Series S/X**, **8BitDo**, and **GameSir**, including each model, official colorways, and an **advanced 3D model (`.usdz` from Blender/RealityKit)** with named per-button meshes and tintable shell.
  - **First-pairing wizard:** the first time Slumber detects a new controller, offer to customize it (pick model + official color) and bind it to its **unique Bluetooth hardware ID (`DeviceAddress` / `PhysicalDeviceUniqueID`, already verified in IOKit)** so that exact controller is always recognized with its color and 3D model.
- [ ] **8BitDo Ultimate 2 `Square`/`Star`/`Profile` buttons:** check whether `Square` (`data[9] & 0x80`) is emitted by current firmware over BLE; `Star` (LEDs) and `Profile` remain hardware-internal.
