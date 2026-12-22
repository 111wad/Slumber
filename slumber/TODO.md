# Slumber — TODO (Ideas & Roadmap)

> Current status and completed implementation: see [DONE.md](./DONE.md).

## Top User Priority
> The two key apps that must work **10/10** are **YouTube** (with controller support and no ads) and **Infuse** (Plex playback at maximum 4K/HDR quality through Infuse).

## Immediate Priority — v1.0 Wrap-up & Validations
- **Later idea (Spontrol + Slumber):** a shortcut compatible with **Steam Big Picture** (passthrough) to open the music widget mid-game without colliding with `Start`.
- **Moonlight / RetroArch, if Home ever gets in the way:** it may also reach the streamed PC or RetroArch's menu; use a hold like *Home Button in Steam*. The Quick Menu is off in both on purpose (View is Select in games).
- [ ] **Validate on Mac — settings for each controller, what is left:** the user validated the rest on 2026-12-22 with the 8BitDo by Bluetooth (MAC) and the Xbox by USB (serial number). With its cable plugged in, the 8BitDo was still connected by Bluetooth, so it kept the same MAC. Only when there is hardware for it:
  - **8BitDo by its 2.4G receiver, or by USB as a wired controller:** see whether it is recognized or has to be linked in *Which controller is it?*.
  - **Two identical ones:** turned on one after the other, and both already on when Slumber opens (**?** in the row).
  - **One without an ID:** change USB ports and check that it keeps its settings.
  - **DualSense or DualShock 4:** the same MAC by cable and by Bluetooth.
- [ ] **Generic 3D controller:** the user is making one and will send it. It replaces the controller drawn in code for everyone without a model, so it has to come inside the app and needs L4, R4, PL and PR too (8BitDo).
- [ ] **Validate on Mac — X deletes in the 3D models panel (2026-12-22):** with the controller, X asks to delete and does not change the theme; outside the panel it changes the theme as always.
- [ ] **Validate on Mac — suggested 3D model (2026-12-22):** delete the Xbox One model and, with **Button Layout** on Automatic, open the controllers from the Hub with the Xbox: it offers the Xbox One once. Share zooms in between View and Menu. Try *Download*, and *Use the generic one* with another controller. To be asked again: `defaults delete com.alvarowadpersonalteam.slumber slumber.controllerModelSuggestions`, with Slumber closed.
- [ ] **Validate on Mac — 3D model of the DualSense (2026-12-22):** download it first.
  - **Without a DualSense:** set **Settings → Button Layout** to PlayStation, with the Xbox or with nothing connected. In the button map and in the 3D viewer, each button gets closer and lights up, in dark and light themes. The 8BitDo shows the controller drawn in code there, because a DualSense has no L4, R4, PL or PR.
  - **With a DualSense:** it shows up without changing any setting, and pressing the touchpad also gets closer and lights up. The mute button does not: macOS does not report it.
- [ ] **Validate on Mac — 3D models of the DualShock 4 and the Xbox One (2026-12-22):** download them first.
  - **With one of them:** it shows up by itself in the button map and in the 3D viewer. Each button gets closer and lights up, in dark and light themes; on the DualShock 4, also the touchpad; on the Xbox One, the D-pad tilts.
  - **Without them:** an Xbox Series X|S uses the model of the Xbox One, with **Button Layout** on Automatic.
- [ ] **Validate on Mac — 3D model of the 8BitDo Ultimate 2 (2026-12-22):** its download works once `controller-models/` is pushed to `main`. With **Button Layout** on Automatic, open the controllers with the 8BitDo: it offers the model. In the button map and in the 3D viewer each button gets closer and lights up, also L4, R4, PL, PR and Square. Try purple, black and white, in dark and light themes.
- [ ] **Validate on Mac — reorganized code (2026-12-22):** nothing should look or behave differently. With the controller, go through every row of Settings (↑ ↓, and ← → on the ones with a value) and of Packages, then open and close the Quick Menu, App Options and the button map.
- [ ] **Validate on Mac — closed apps, logo (2026-12-22):** open Infuse from the Hub and close it (L3, and Y in its options): the light goes off and Quit disappears from its options. The logo looks sharp in the Hub, the splash, the guide and app detection, on the MacBook and the TV.
- [ ] **Validate on Mac — Remove from Hub (2026-12-22):** remove PCSX2 and YouTube from their options, then bring one back with Add a Mac App and the other from its row in Packages, with the controller.
- [ ] **Validate on Mac — PCSX2 removal, credits (2026-12-22):** remove PCSX2 from Packages (it is on the Desktop, so macOS may ask for access to that folder), and move through Settings › Credits with the controller.
- **Idea:** the DS covers for PS2 games too.
- [ ] **Validate on Mac — Quick Menu in Kodi and notifications (2026-12-22):**
  - **Kodi:** close Kodi, open it from the Hub (it reads the new keymap on start), press View in its menus and during a video: the Quick Menu opens, Kodi does not move underneath, and closing it with B does not stop the video.
  - **Notifications:** validated by the user on 2026-12-22 ("they work well").
  - **Later:** reply, dismiss, a toast when one arrives, choosing which apps show.
- [ ] **Validate on Mac — v1.1.0:** downloads work well (user, 2026-12-22). Still to check: the Kodi tile appears only when installed and, with Kodi in front, only Home acts in Slumber; full screen on launch behaves; YouTube offers VacuumTube and Integrated only. No catalog package is a `.pkg` yet.
- [ ] **Updates — publish the first GitHub release and test the installer:** create a release tagged `vX.Y.Z` (higher than the installed version) with a `.zip` of `slumber.app` (Release build, e.g. `ditto -c -k --keepParent slumber.app Slumber-X.Y.Z.zip`). Then, from a copy in `/Applications` (Xcode builds only open the release page), check: automatic and manual checks, the toast, download progress, the swap + relaunch, and the "Slumber updated to …" toast. Watch for macOS *App Management* blocking the swap if the release is signed with a different identity than the installed copy.
- [ ] **Validate on Mac — Slumber parts of the last Spontrol releases** (the Spotify parts moved to Spontrol's `TODO.md`):
  - **Pending validations on Mac (Spontrol v1.7.0 — new name + Hub icon):** the name *Spontrol* everywhere (Hub tile, App Options, Packages, detection modal); **Hub → Spontrol → Options → Hub Icon** cycles with A and ←→ only among Spontrol and the apps installed on the Mac (Spotify, Spotifast), the tile shows the real icon at once, the choice survives a relaunch and a JSON export/import, and after uninstalling the chosen app the tile goes back to Spontrol's own mark.
  - **Pending validations on Mac (button layout):** with a **DualSense / DualShock 4**, Automatic switches every hint to ✕ ○ □ △, L1/R1, L2/R2, Create (Share on DS4) / Options and back to Xbox when an Xbox or 8BitDo controller takes over (press any button on it); forcing Xbox / PlayStation in **Settings → System & Controllers → Button Layout** works and survives a relaunch and a JSON export/import; check the bottom bars of the Hub, Settings, Packages, Quick Menu, startup modals and controller settings, plus toasts like "Hold Create + Options to return".
  - **Pending validations on Mac (app icon):** the new icon in the Dock/Finder/Launchpad (macOS 27 may still frame legacy icons — if it does, build an Icon Composer `.icon`), and the new logo in the splash, Hub top bar and startup modal.
- [ ] **YouTube (polish & testing):** none of the 3 options come preinstalled (VacuumTube recommended). No gray screen on VacuumTube's first launch (confirmed by the user on 2026-12-22).
- **Infuse `R2 + ↓`:** left unassigned; can be configured in the Audio section of the Infuse profile (Infuse only has an official shortcut to cycle forward through audio tracks, not backward).
- *(Upstream note for VacuumTube 2.1.1: its internal `Ctrl+O` menu in `settings/input.js` reads gamepad input even when `controller_support` is `false`; use mouse/keyboard inside it if double inputs occur.)*

## Upcoming Features & User Ideas

### Identity, Distribution & Internationalization
- [ ] **v1.0 Release:** `DMG`/packaging (the README has its pictures since 2026-12-22), and sustained FPS verification with Instruments if more animated effects are added.

### Interface & Themes
- [ ] **Interface redesign:** the user wants to change Slumber's interface in the future. Direction still to be defined with them.
- [ ] **More themes:** add new ones to `SlumberPalette` (Sage Tartan was removed on 2026-12-22).

### Plex HTPC & Infuse Visual Quality
- **Crisp 4K Plex UI:** confirmed by the user. Top and bottom bars are caused by Plex HTPC's fixed 16:9 interface on the MacBook Air's 16:10 panel; there is no native setting to remove them without stretching or cropping the image.
- **Future improvement — Infuse gyro mouse:** user tested the gyroscope and reported low control/precision. Revisit motion filtering, sensitivity, and deadzone before offering it again as a usable option; currently disabled by default.

### Advanced Package Manager (Speed, Formats & QoL)
- **Updaters inside other apps:** Slumber never installs or upgrades anything on its own, but Brave, Spotify, Steam and Plex keep their own updaters. Turning those off would change each app's settings; only if the user asks.
- [ ] **Homebrew-only setups:** command-line casks, and Brave profiles with preinstalled uBlock Origin.
- [ ] **Google account sign-in and cloud sync:** today settings move between Macs only with the manual JSON export/import (`schema v5`). Add sign-in with a Google account and design multi-Mac sync on top of it. iCloud Drive backup was removed on 2026-12-21.
- [ ] **Expand initial detection list:** currently covers Kodi, Moonlight, RetroArch, PCSX2, ARMSX2, melonDS, YouTube (VacuumTube, Built-in), Music (Spontrol, Spotifast, official Spotify), Infuse, Plex HTPC, and Steam; add more apps later.
- [ ] Automatic update detection for more catalog apps without full-disk scanning, plus new living-room packages (Jellyfin Media Player, EmulationStation) with source and size preview.

### Future Apps & Integrations (Low Priority · After Spotify)
- [ ] **Infuse — playback speed shortcuts on Spanish ISO keyboard:** `⇧]`, `⇧[`, and `⇧⌘[` (speed +/−/1×) use ANSI keycodes (`[`/`]`) which send `^`/`*` on a Spanish layout; verify whether Infuse accepts them or adapt keycode resolution per layout (also customizable in Infuse > Settings > Shortcuts). *(Non-priority.)*
- [ ] **Widget system and Photos gallery:** add a **Photos** section/support and extensible Hub (or bar/sidebar) widgets: **Photos widget**, **Weather widget**, **Calendar widget**, and more in the future.
- [ ] **Apple Music (future):** controller-driven music like Spontrol. Two possible routes: drive the **Music** app through Apple Events, as Spontrol's account-less mode does with Spotify (no developer account; play/pause, skip, playlists, Now Playing), or use **MusicKit** for library, search and catalog (needs a paid Apple Developer membership and the MusicKit service enabled for the app ID; playback needs an Apple Music subscription).
- [ ] **Prime Video** (official macOS app).
- [ ] **IINA** (native macOS media player).
- [ ] **CSS Loader + SteamGridDB-style customization for Steam on macOS** *(user will research this independently for their Steam library)*.
- [ ] **Apple TV** (launching, fullscreen, and controller navigation).
- [ ] **Google Maps (Tauri + MapLibre GL JS):** add it as a lightweight desktop app built with **Tauri (Rust)** on the system `WKWebView`, using **MapLibre GL JS** for the map. Good balance if reusing Slumber's JS/TS UI; it has excellent future potential (vector layers, 3D terrain, and popups linking out to Google Street View). Other approaches (SwiftUI + MapKit, Leaflet/MapLibre in a local window) are discarded for now.
- [ ] **Apple Maps** *(investigate feasibility of living-room / controller usage)*.
- [ ] **Open Spatial** (spatial audio support and integration).
- [ ] **Discord (controller use, after v1):** estimate from 2026-12-21, using Spontrol (~6,300 lines) as the yardstick. AI cost grows with the amount of code.
  - **Recommended: controller profile for the official Discord app** (per-app profile like Infuse, a few hundred lines). Map buttons to Discord's keyboard shortcuts: quick switcher, server/channel up/down, mute, deafen, Esc, and use dictation or the on-screen keyboard to type. Cheapest option and allowed by Discord. Downside: the UI is still Discord's.
  - **Own app with the official Discord Social SDK:** friends, DMs, presence and voice in lobbies the app creates; about 1–2× Spontrol. Does not reach servers or channels, which are the main part of Discord. The SDK is C++, so Rust would also need bindings.
  - **Not recommended: full custom client** (servers, chat, voice): 5–15× Spontrol, months of work. Discord's terms do not allow unofficial clients that log in with a user account, so users could be banned and it could break at any time.
  - **Language:** Rust does not make it cheaper. Swift fits better next to Slumber on Mac; Rust only pays off if it must also run on Windows/Linux.
- [ ] **Voice Gemini and ChatGPT** (voice assistant directly inside Slumber).
- [ ] **8BitDo Software** (support/access to 8BitDo Ultimate Software).

### Brave TV (removed in v1.1.0)
- The user found it a poor alternative; it may come back. The code is in git history up to commit `5ec61c2`.

### Kodi Support
- **In Packages since v1.1.0** (official app from the `kodi` Homebrew cask). Validated by the user on 2026-12-22: controller and app work well.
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
- [ ] **Validate the guide on Mac (see DONE.md §7):** first launch with a fresh `defaults` domain, controller/keyboard/mouse navigation, the Home rows reading the real macOS settings with a controller connected and opening the right System Settings screen, Accessibility status refreshing on return, and the detection modal after *Choose My Apps*.
- [ ] **Next steps for the guide:** theme selection, pack import, optional menu bar resident mode (`MenuBarExtra`), and an optional "Steam Home behavior" step if users ask for it.

### Controller Type Detection (Xbox / PlayStation)
- [ ] **Follow-ups:** the controller drawn in code still has A/B/X/Y on its buttons, also for a DualSense Edge, whose paddles no 3D model has; a **Nintendo** layout (B/A swapped labels, −/+) for Switch Pro-style controllers if users ask for it.

### Global System Controls, Remapping & 3D Controller Catalog
- [ ] **Expand future remappable actions:** add any new user-requested actions (e.g., launch a specific app, mute microphone, night mode, screenshot).
- [ ] **3D controller database and catalog by brand and colorway (flagship future idea):**
  - Brands: **Xbox Series S/X**, **8BitDo**, and **GameSir**, including each model, official colorways, and an advanced 3D model with named per-button meshes and tintable shell. The DualSense, the DualShock 4, the Xbox One and the 8BitDo Ultimate 2 already have one, with several colors.
  - **Xbox Series X|S:** no model may be redistributed so far. Ask an author for permission, or make one.
  - **First-pairing wizard:** the first time Slumber detects a new controller, offer to customize it (pick model + official color). Each controller already has its own saved profile and ID (`ControllerDevice`), so its color and 3D model can be saved there.
- [ ] **8BitDo Ultimate 2 `Square`/`Star`/`Profile` buttons:** check whether `Square` (`data[9] & 0x80`) is emitted by current firmware over BLE; `Star` (LEDs) and `Profile` remain hardware-internal.
