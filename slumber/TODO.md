# Slumber — TODO (Ideas & Roadmap)

> Current status and completed implementation: see [DONE.md](./DONE.md).

## Top User Priority
> The two key apps that must work **10/10** are **YouTube** (with controller support and no ads) and **Infuse** (Plex playback at maximum 4K/HDR quality through Infuse).

## Immediate Priority — v1.0 Wrap-up & Validations
- [ ] **Validate on Mac — Spontrol as a separate app and package removal (step 2, 2026-12-22):**
  - **Open:** the Spontrol Hub tile opens `Spontrol.app`; without it, Slumber goes to Packages with the Spontrol row focused. B in Spontrol returns to the Slumber Hub.
  - **Controller while Spontrol is in front:** View/Menu, R3 and per-app bindings do nothing in Slumber; Home returns to Slumber.
  - **Quick Menu music widget:** shows the official Spotify app's song (first time macOS asks for Automation permission); previous, play/pause, next and ±10 s work.
  - **Remove packages:** Packages → focused installed app → Menu button (or Delete key, or the trash button) → confirm → the app is in the Trash and the list and Hub update. Try VacuumTube, a running app, an app in a custom install folder and an App Store app (Infuse: should show it in Finder).
- [ ] **Validate on Mac — Hub organizing (2026-12-22):** App Options no longer has Pin, Organize or Install/Remove Spontrol. While moving an app (hold A), Y pins it to its current slot or releases it: a pinned app does not move (arrows and mouse drag), other apps jump over it, and the pin badge only shows while organizing. A keeps the changes, B restores the previous order and pins. Apps that were pinned automatically by moving them to the top row are now locked: release them with Y.
- [ ] **Publish the first Spontrol release** (`.zip` or `.dmg` of `Spontrol.app` on `github.com/111wad/Spontrol`): until then Packages cannot download it.
  - **Later idea (Slumber side):** a shortcut compatible with **Steam Big Picture** (passthrough) to open the music widget mid-game without colliding with `Start`.
- [ ] **Updates — publish the first GitHub release and test the installer:** create a release tagged `vX.Y.Z` (higher than the installed version) with a `.zip` of `slumber.app` (Release build, e.g. `ditto -c -k --keepParent slumber.app Slumber-X.Y.Z.zip`). Then, from a copy in `/Applications` (Xcode builds only open the release page), check: automatic and manual checks, the toast, download progress, the swap + relaunch, and the "Slumber updated to …" toast. Watch for macOS *App Management* blocking the swap if the release is signed with a different identity than the installed copy.
- [ ] **Validate Slumber Screen on Mac (TV in *Extend* mode, MacBook kept as main display):** Slumber opens on the TV in *Automatic*; plugging/unplugging the TV moves the Hub; **Settings → Display & Scaling → Slumber Screen** cycles with A and ←→ and moves the Hub at once; the Quick Menu shows on the TV; YouTube (VacuumTube and Brave), Infuse, Plex HTPC, Spotify/Spotifast, custom apps and Steam Big Picture open on the TV, also when they were last left full screen on the MacBook, and with *Force Full Screen* off. Validated by the user on 2026-12-21 except Steam and a slow Plex. **Validated by the user on 2026-12-21:** Plex HTPC opens on the TV with a working controller (Control-latch fix) and Steam Big Picture opens on the TV (fast watcher). **Still to check:** Infuse/YouTube shortcuts after the key-posting change, and Steam with it already running (if it fails, read `~/Library/Logs/Slumber/slumber.log`, `[Steam]` lines); **Screens: Extend or Mirror** in both directions, and that Slumber stays usable after each switch.
- [ ] **Validate on Mac — Slumber parts of the last Spontrol releases** (the Spotify parts moved to Spontrol's `TODO.md`):
  - **Pending validations on Mac (Spontrol v1.7.0 — new name + Hub icon):** the name *Spontrol* everywhere (Hub tile, App Options, Packages, detection modal); **Hub → Spontrol → Options → Hub Icon** cycles with A and ←→ only among Spontrol and the apps installed on the Mac (Spotify, Spotifast), the tile shows the real icon at once, the choice survives a relaunch and a JSON export/import, and after uninstalling the chosen app the tile goes back to Spontrol's own mark.
  - **Pending validations on Mac (button layout):** with a **DualSense / DualShock 4**, Automatic switches every hint to ✕ ○ □ △, L1/R1, L2/R2, Create (Share on DS4) / Options and back to Xbox when an Xbox or 8BitDo controller takes over (press any button on it); forcing Xbox / PlayStation in **Settings → System & Controllers → Button Layout** works and survives a relaunch and a JSON export/import; check the bottom bars of the Hub, Settings, Packages, Quick Menu, startup modals and controller settings, plus toasts like "Hold Create + Options to return".
  - **Pending validations on Mac (app icon):** the new icon in the Dock/Finder/Launchpad (macOS 27 may still frame legacy icons — if it does, build an Icon Composer `.icon`), and the new logo in the splash, Hub top bar and startup modal.
- [ ] **YouTube (polish & testing):** none of the 3 options come preinstalled (VacuumTube recommended). Confirm whether a gray screen still appears on VacuumTube's first launch after a clean install, and test **Brave TV** later.
- **Infuse `R2 + ↓`:** left unassigned; can be configured in the Audio section of the Infuse profile (Infuse only has an official shortcut to cycle forward through audio tracks, not backward).
- *(Upstream note for VacuumTube 2.1.1: its internal `Ctrl+O` menu in `settings/input.js` reads gamepad input even when `controller_support` is `false`; use mouse/keyboard inside it if double inputs occur.)*

## Upcoming Features & User Ideas

### Identity, Distribution & Internationalization
- [ ] **v1.0 Release:** presentation `README.md` on GitHub, `DMG`/packaging, and sustained FPS verification with Instruments if more animated effects are added.

### Plex HTPC & Infuse Visual Quality
- **Crisp 4K Plex UI:** confirmed by the user. Top and bottom bars are caused by Plex HTPC's fixed 16:9 interface on the MacBook Air's 16:10 panel; there is no native setting to remove them without stretching or cropping the image.
- **Future improvement — Infuse gyro mouse:** user tested the gyroscope and reported low control/precision. Revisit motion filtering, sensitivity, and deadzone before offering it again as a usable option; currently disabled by default.

### Advanced Package Manager (Speed, Formats & QoL)
- [ ] **Prevent apps/packages from auto-updating because of Slumber:** make sure Slumber never triggers or allows automatic updates of installed apps/packages (disable built-in updaters when possible, pin installed versions, and only update when the user explicitly requests it), so that modified or patched installations are not overwritten behind the user's back.
- [ ] **Improve download speed** in the future (multi-part/parallel downloads or faster mirrors).
- [ ] **Support for command-based packages / non-ZIP installers** (e.g., `.pkg`, Homebrew casks, Chromium/Brave profiles with preinstalled uBlock Origin) alongside `.zip`/`.dmg`, while keeping automatic temp file cleanup bypassing Trash.
- [ ] **Google account sign-in and cloud sync:** today settings move between Macs only with the manual JSON export/import (`schema v4`). Add sign-in with a Google account and design multi-Mac sync on top of it. iCloud Drive backup was removed on 2026-12-21.
- [ ] **Expand initial detection list and test Brave:** currently covers YouTube (VacuumTube, Built-in, Brave TV), Music (Spontrol, Spotifast, official Spotify), Infuse, Plex HTPC, and Steam; add more apps later.
- [ ] Automatic update detection for more catalog apps without full-disk scanning, plus new living-room packages (Jellyfin Media Player, Moonlight, RetroArch / EmulationStation) with source and size preview.

### Future Apps & Integrations (Low Priority · After Spotify)
- [ ] **Infuse — playback speed shortcuts on Spanish ISO keyboard:** `⇧]`, `⇧[`, and `⇧⌘[` (speed +/−/1×) use ANSI keycodes (`[`/`]`) which send `^`/`*` on a Spanish layout; verify whether Infuse accepts them or adapt keycode resolution per layout (also customizable in Infuse > Settings > Shortcuts). *(Non-priority.)*
- [ ] **Widget system and Photos gallery:** add a **Photos** section/support and extensible Hub (or bar/sidebar) widgets: **Photos widget**, **Weather widget**, **Calendar widget**, and more in the future.
- [ ] **WhatsApp and Messages notifications in Quick Menu** *(investigate safe integration/permissions on macOS to display alerts or recent messages in the floating panel)*.
- [ ] **Apple Music (future):** controller-driven music like Spontrol. Two possible routes: drive the **Music** app through Apple Events, as Spontrol's account-less mode does with Spotify (no developer account; play/pause, skip, playlists, Now Playing), or use **MusicKit** for library, search and catalog (needs a paid Apple Developer membership and the MusicKit service enabled for the app ID; playback needs an Apple Music subscription).
- [ ] **Prime Video** (official macOS app).
- [ ] **IINA** (native macOS media player).
- [ ] **CSS Loader + SteamGridDB-style customization for Steam on macOS** *(user will research this independently for their Steam library)*.
- [ ] **Apple TV** (launching, fullscreen, and controller navigation).
- [ ] **Google Maps (Tauri + MapLibre GL JS):** add it as a lightweight desktop app built with **Tauri (Rust)** on the system `WKWebView`, using **MapLibre GL JS** for the map. Good balance if reusing Slumber's JS/TS UI; it has excellent future potential (vector layers, 3D terrain, and popups linking out to Google Street View). Other approaches (SwiftUI + MapKit, Leaflet/MapLibre in a local window) are discarded for now.
- [ ] **Apple Maps** *(investigate feasibility of living-room / controller usage)*.
- [ ] **Open Spatial** (spatial audio support and integration).
- [ ] **melonDS** (Nintendo DS emulator).
- [ ] **PCSX2** (PlayStation 2 emulator).
- [ ] **Discord (controller use, after v1):** estimate from 2026-12-21, using Spontrol (~6,300 lines) as the yardstick. AI cost grows with the amount of code.
  - **Recommended: controller profile for the official Discord app** (per-app profile like Infuse, a few hundred lines). Map buttons to Discord's keyboard shortcuts: quick switcher, server/channel up/down, mute, deafen, Esc, and use dictation or the on-screen keyboard to type. Cheapest option and allowed by Discord. Downside: the UI is still Discord's.
  - **Own app with the official Discord Social SDK:** friends, DMs, presence and voice in lobbies the app creates; about 1–2× Spontrol. Does not reach servers or channels, which are the main part of Discord. The SDK is C++, so Rust would also need bindings.
  - **Not recommended: full custom client** (servers, chat, voice): 5–15× Spontrol, months of work. Discord's terms do not allow unofficial clients that log in with a user account, so users could be banned and it could break at any time.
  - **Language:** Rust does not make it cheaper. Swift fits better next to Slumber on Mac; Rust only pays off if it must also run on Windows/Linux.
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
- [ ] **Validate the guide on Mac (see DONE.md §6):** first launch with a fresh `defaults` domain, controller/keyboard/mouse navigation, the Home rows reading the real macOS settings with a controller connected and opening the right System Settings screen, Accessibility status refreshing on return, and the detection modal after *Choose My Apps*.
- [ ] **Next steps for the guide:** theme selection, pack import, optional menu bar resident mode (`MenuBarExtra`), and an optional "Steam Home behavior" step if users ask for it.

### Controller Type Detection (Xbox / PlayStation)
- [ ] **Follow-ups:** the 3D viewer's face-button labels are still drawn as A/B/X/Y on the Xbox-style model (it belongs to the future 3D controller catalog); a **Nintendo** layout (B/A swapped labels, −/+) for Switch Pro-style controllers if users ask for it.

### Global System Controls, Remapping & 3D Controller Catalog
- [ ] **Expand future remappable actions:** add any new user-requested actions (e.g., launch a specific app, mute microphone, night mode, screenshot).
- [ ] **3D controller database and catalog by brand and colorway (flagship future idea):**
  - Brands: **DualSense (PS5)**, **DualShock 4**, **Xbox Series S/X**, **8BitDo**, and **GameSir**, including each model, official colorways, and an **advanced 3D model (`.usdz` from Blender/RealityKit)** with named per-button meshes and tintable shell.
  - **First-pairing wizard:** the first time Slumber detects a new controller, offer to customize it (pick model + official color) and bind it to its **unique Bluetooth hardware ID (`DeviceAddress` / `PhysicalDeviceUniqueID`, already verified in IOKit)** so that exact controller is always recognized with its color and 3D model.
- [ ] **8BitDo Ultimate 2 `Square`/`Star`/`Profile` buttons:** check whether `Square` (`data[9] & 0x80`) is emitted by current firmware over BLE; `Star` (LEDs) and `Profile` remain hardware-internal.
