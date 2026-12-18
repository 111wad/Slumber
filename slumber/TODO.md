# Slumber — TODO (Ideas & Roadmap)

> Current status and completed implementation: see [DONE.md](./DONE.md).

## Top User Priority
> The two key apps that must work **10/10** are **YouTube** (with controller support and no ads) and **Infuse** (Plex playback at maximum 4K/HDR quality through Infuse).

## Immediate Priority — v1.0 Wrap-up & Validations
- [x] **macOS 27 redesign (`UI Stacks`), 7 themes, Metal shader, and notchless edge-to-edge fullscreen (Part 7):** unified matte shell, `Sage Tartan (Green 1)` + `Sage Patchwork (Green 2)` with tiled `CGImage`, optimized Metal `Indigo & Lava` (1 height evaluation / 4 noise passes + `dfdx`/`dfdy`), `Apple TV Tweed` retired (migrated to `Green 1`), light themes `Cluster Labs` and `Oceanic Crystal` with independent light/dark custom covers (`schema v4`), mobile-style reordering (drag & drop + hold `A`), multi-controller with clean names (`Xbox`), active personal audio output only (with AirPods and case battery), unclipped clock/Quick Menu, and edge-to-edge fullscreen with `slumberTopSafeInset`. Validated by the user on Mac.
- [ ] **Review notch safe-area margin in secondary views:** apply `slumberTopSafeInset` where needed in `GamepadRadarView`, `SpotifyConsoleView`, and `YouTubeTVView` (already applied in Hub, Settings, Packages, and Controllers).
- [x] **Steam / controller handoff:** Steam launches via Launch Services from `SteamLaunchService.swift` with an environment limited to `PATH`/`HOME`; `steam_osx` is never invoked directly. Before opening any external app in the foreground, Slumber stops wireless discovery, removes `GameController` handlers, releases snapshots retaining elements, restores system gestures, and stops HID/battery polling. Steam retains full handoff until closed; non-Steam apps restore integrations when activated.
- [x] **Listener reset in Settings:** **System & Controllers > Reset controller detection** button to reinitialize Slumber's callbacks/HID and run an 8-second wireless discovery scan.
- [ ] **Validate Steam with FF7 Remake on Mac:** confirm with the physical controller that Steam Input works again with Slumber both open and closed. Also check Steam's PPID on the machine: `NSWorkspace` launches it via Launch Services, though the public API cannot force or guarantee a parent of exactly PID 1.
- [ ] **Slumber custom logo (`AppIcon`) and startup animation:** design official app icon and brief animated splash before the Hub / detection modal (respecting *Reduce Motion*).
- [ ] **Spotify Console — pending validations:** test *Liked Songs* playback (native context + fallback), inline floating device list, `L2/R2` ±10 s, and automatic fallback to official Spotify if Spotifast fails to register on Connect cloud.
- [ ] **Spotify — future improvements:** **Spotify Free** mode; **direct audio quality** / **standalone app** mode (would require integrating `librespot` in Rust to remove dependency on Spotifast/Spotify and Personal-tier `Client ID`); and an optional shortcut compatible with **Steam Big Picture** (passthrough) to open the Spotify widget mid-game without colliding with `Start`.
- [ ] **YouTube (polish & testing):** none of the 3 options come preinstalled (VacuumTube recommended). Confirm whether a gray screen still appears on VacuumTube's first launch after a clean install, and test **Brave TV** later.
- [ ] **Infuse — playback speed shortcuts on Spanish ISO keyboard:** `⇧]`, `⇧[`, and `⇧⌘[` (speed +/−/1×) use ANSI keycodes (`[`/`]`) which send `^`/`*` on a Spanish layout; verify whether Infuse accepts them or adapt keycode resolution per layout (also customizable in Infuse > Settings > Shortcuts).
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
- [ ] **Improve download speed** in the future (multi-part/parallel downloads or faster mirrors).
- [ ] **Support for command-based packages / non-ZIP installers** (e.g., `.pkg`, Homebrew casks, Chromium/Brave profiles with preinstalled uBlock Origin) alongside `.zip`/`.dmg`, while keeping automatic temp file cleanup bypassing Trash.
- [ ] **Automatic cloud sync:** full local JSON export/import (`schema v4`) already covers all settings and light/dark covers, with manual iCloud Drive backup; design automatic multi-Mac cloud sync in the future.
- [ ] **Expand initial detection list and test Brave:** currently covers YouTube (VacuumTube, Built-in, Brave TV), Music (Spotify Console, Spotifast, official Spotify), Infuse, Plex HTPC, and Steam; add more apps later.
- [ ] Automatic update detection for more catalog apps without full-disk scanning, plus new living-room packages (Jellyfin Media Player, Moonlight, RetroArch / EmulationStation) with source and size preview.

### Future Apps & Integrations (Low Priority · After Spotify)
- [ ] **Widget system and Photos gallery:** add a **Photos** section/support and extensible Hub (or bar/sidebar) widgets: **Photos widget**, **Weather widget**, **Calendar widget**, and more in the future.
- [ ] **WhatsApp and Messages notifications in Quick Menu** *(investigate safe integration/permissions on macOS to display alerts or recent messages in the floating panel)*.
- [ ] **Prime Video** (official macOS app).
- [ ] **IINA** (native macOS media player).
- [ ] **CSS Loader + SteamGridDB-style customization for Steam on macOS** *(user will research this independently for their Steam library)*.
- [ ] **Apple TV** (launching, fullscreen, and controller navigation).
- [ ] **Apple Maps** *(investigate feasibility of living-room / controller usage)*.
- [ ] **Open Spatial** (spatial audio support and integration).
- [ ] **melonDS** (Nintendo DS emulator).
- [ ] **PCSX2** (PlayStation 2 emulator).
- [ ] **Discord** *(investigate feasibility for living-room / controller usage)*.
- [ ] **Voice Gemini and ChatGPT** (voice assistant directly inside Slumber).
- [ ] **8BitDo Software** (support/access to 8BitDo Ultimate Software).

### Global System Controls, Remapping & 3D Controller Catalog
- [ ] **Expand future remappable actions:** add any new user-requested actions (e.g., launch a specific app, mute microphone, night mode, screenshot).
- [ ] **3D controller database and catalog by brand and colorway (flagship future idea):**
  - Brands: **DualSense (PS5)**, **DualShock 4**, **Xbox Series S/X**, **8BitDo**, and **GameSir**, including each model, official colorways, and an **advanced 3D model (`.usdz` from Blender/RealityKit)** with named per-button meshes and tintable shell.
  - **First-pairing wizard:** the first time Slumber detects a new controller, offer to customize it (pick model + official color) and bind it to its **unique Bluetooth hardware ID (`DeviceAddress` / `PhysicalDeviceUniqueID`, already verified in IOKit)** so that exact controller is always recognized with its color and 3D model.
- [ ] **8BitDo Ultimate 2 `Square`/`Star`/`Profile` buttons:** check whether `Square` (`data[9] & 0x80`) is emitted by current firmware over BLE; `Star` (LEDs) and `Profile` remain hardware-internal.
