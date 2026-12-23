<div align="center">

<img src="icons/slumber-icon.png" alt="Slumber app icon" width="180" />

<h1>Slumber</h1>
<p><strong>A native, controller-first macOS hub built for living-room & TV setups.</strong></p>

<p>
  <img src="https://img.shields.io/badge/platform-macOS%20(Apple%20Silicon)-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS Apple Silicon" />
  <img src="https://img.shields.io/badge/Swift-SwiftUI%20%7C%20AppKit-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift & SwiftUI" />
  <img src="https://img.shields.io/badge/Graphics-Metal%20%26%20SceneKit-5E5CE6?style=flat-square" alt="Metal & SceneKit" />
  <img src="https://img.shields.io/badge/version-1.3.0-2EA44F?style=flat-square" alt="Version 1.3.0" />
</p>

</div>

<p align="center">
  <img src="docs/quick-menu.png" width="250" alt="The Quick Menu: volume, brightness, audio output and quitting Slumber">
  <img src="docs/hub.png" width="560" alt="The Hub with Infuse, YouTube, Spontrol, Plex HTPC, Steam, PCSX2 and melonDS, in the Indigo &amp; Lava theme">
</p>

---

## Overview

**Slumber** turns a Mac mini or MacBook connected to a TV into a cohesive, couch-friendly console experience. Designed natively for Apple Silicon using SwiftUI, AppKit, Metal, SceneKit, and low-level `IOKit` APIs, it lets you launch apps, control macOS media/display settings, remap controllers per app, and switch between games and streaming without ever reaching for a mouse or keyboard.

---

## Key Features

### Controller Engine & Interactive 3D Remapper
- **Multi-controller support:** two or more at once, each with its own name and button settings, recognized by its Bluetooth address or serial number even next to an identical one, with live per-controller battery indicators (native `GameController` battery for DualSense, DualShock 4, and Xbox, plus passive `IOHIDManager` polling for real battery level and extra paddles `L4`/`R4`/`PL`/`PR` on the **8BitDo Ultimate 2 Wireless** over BLE).
- **Interactive 3D Controller Viewer (SceneKit)** with animated triggers, thumbsticks, buttons, PBR finishes matching the active theme, and automatic focus zoom when pressing any input. The DualSense, the DualShock 4, the Xbox One and the 8BitDo Ultimate 2 have their own 3D models, in several colors: the Xbox One is included, and the rest are optional downloads.
- **Visual Yuzu-style Remapper & Macros:** Hub and per-app button profiles for each controller, 2–3 button custom combos (tap or 0.5s hold), and direct macOS actions (volume, mute, audio output switching, brightness, sleep, fullscreen toggle, hide cursor, quick app close).
- **Zero-interference Steam Passthrough:** Launches Steam Big Picture cleanly via Launch Services with a sanitized environment, fully pausing `GameController` callbacks, HID listeners, and battery polling until Steam exits—then automatically bringing Slumber back to fullscreen.

<p align="center"><img src="docs/controllers.png" width="720" alt="The button map: a 3D controller with the action of every button around it, and profiles for each app"></p>

### Native 10-Foot UI & Themes
- **6 Built-in Visual Themes** (dark & light modes), including a custom **Metal shader** (`Indigo & Lava`), a textile pattern, and independent dark/light custom cover art per app.
- **Edge-to-Edge Fullscreen** with smart notch safe-area handling and automatic **MacBook / TV display detection**.
- **Floating Quick Menu (`NSPanel`):** Non-activating overlay accessible above running apps with volume/brightness sliders, active audio output switcher (with AirPods & case battery), mini-player for the official Spotify app, and quick exit/reload controls.
- **Smart Top Bar:** Live download progress (`%` and `MB/s`), connected gamepads, active personal audio output, event-driven MacBook battery status (including charge-limit detection), and live network speed indicator.

<p align="center">
  <img src="docs/theme-graphite.png" width="270" alt="The Hub in the macOS 27 Graphite theme">
  <img src="docs/theme-charcoal-sage.png" width="270" alt="The Hub in the Charcoal &amp; Sage theme">
  <img src="docs/theme-sage-patchwork.png" width="270" alt="The Hub in the Sage Patchwork theme">
  <br>
  <img src="docs/theme-indigo-lava.png" width="270" alt="The Hub in the Indigo &amp; Lava theme">
  <img src="docs/theme-cluster-labs.png" width="270" alt="The Hub in the Cluster Labs theme">
  <img src="docs/theme-oceanic-glass.png" width="270" alt="The Hub in the Oceanic Glass theme">
</p>

### Deep App Integrations & Built-in Package Manager
- **YouTube TV:** Modular choice (nothing preinstalled by default) supporting **VacuumTube** (recommended, with automatic controller configuration) or the built-in WebKit YouTube TV (with AdBlock).
- **Infuse & Plex HTPC:** Dedicated per-app controller profiles, automatic fullscreen enforcement, Plex Media Server controls, library refresh, and 4K UI resolution inspection.
- **[Spontrol](https://github.com/111wad/Spontrol) (optional companion app):** controller-first Spotify app, opened from its own Hub tile.
- **Kodi, Moonlight, RetroArch, PCSX2, ARMSX2 & melonDS (optional):** install them from Packages and each gets its own Hub tile. Slumber stays out of the way while they read the controller, opens the PS2 emulators in Big Picture, and shows your Nintendo DS games as Hub covers to open them straight in melonDS. Packages shows the space each app uses and lets you remove it with or without its settings.
- **Package Manager:** Downloads in parallel with checksum verification, installs `.zip`, `.dmg` and signed `.pkg`, removes to the Trash, detects updates, and custom install directory support (including external APFS/HFS+ drives) for living-room apps.

<p align="center"><img src="docs/packages.png" width="640" alt="The Package Manager, with the size and version of each app and a button to remove it"></p>

### Portable Configuration
- **Full JSON Backup & Restore:** Export and import all themes, dock layout, custom apps, controller profiles/macros, and dark/light custom cover art (OAuth credentials are never exported and stay in macOS Keychain).

---

## Installation

Requires an Apple Silicon Mac with macOS 27 or later.

With [Homebrew](https://brew.sh):

```sh
brew install --cask 111wad/tap/slumber
```

Or download the `.dmg` from [Releases](https://github.com/111wad/slumber/releases).

> [!WARNING]
> Slumber is **not signed with a Developer ID and not notarized** by Apple, so macOS blocks it the first time you open it. Only install it if you downloaded it from this repository's [Releases](https://github.com/111wad/slumber/releases) page.

1. With the `.dmg`: open it and drag **Slumber** to `/Applications`.
2. Open Slumber once and dismiss the warning.
3. Go to **System Settings → Privacy & Security**, scroll down to *Security* and click **Open Anyway**.

---

## Architecture

Slumber is organized into focused modules under `slumber/`:

```text
slumber/
├── App/              # Entry point, borderless fullscreen window, SwiftUI coordinator
├── Controllers/      # GameController & IOKit HID input, profiles, remapper, SceneKit 3D viewer
├── ControllerModels/ # Manifests of the downloadable 3D controller models, and their loader
├── Launchers/        # Clean external app launching & decoupled Steam Big Picture passthrough
├── Models/           # Hub & app data models
├── Services/         # CoreAudio, Accessibility, DisplayServices, Battery, Network, Packages, Spotify
├── Shaders/          # Custom Metal shaders (SlumberShaders.metal)
├── UI/               # Themes, backdrops, localization, reusable 10-foot components
└── Views/            # Hub, Settings, Package Manager, Quick Menu, YouTube TV
```

---

## Credits

Slumber works with VacuumTube, Spotifast, Moonlight, RetroArch, PCSX2, ARMSX2, melonDS and Kodi. The 3D models of the controllers are by [Taohid Animation](https://sketchfab.com/3d-models/ps5-controller-b7bb9c5102a04cb0b1966c6d02bad7d6) (DualSense), [albertolicea00](https://sketchfab.com/3d-models/dualshock-4-wireless-controller-96d285ca2f974c2c8dab003852e2f4c7) and [larf](https://sketchfab.com/3d-models/ps4-controller-from-3d-controller-overlay-d8569dc4e3af46a4b137f2926423f195) (DualShock 4), [BatonyRobson](https://sketchfab.com/3d-models/xbox-one-s-controllergamepad-animated-a62cf7475b7d4ead9fbf1a86e5a2b6a4) (Xbox One), and [Isshan](https://sketchfab.com/3d-models/8bitdo-ultimate-2c-controller-low-poly-ae49e071dc174f008940ed59d1eebb9c) (8BitDo Ultimate 2), all under CC BY 4.0. Authors, licenses and notices are in [CREDITS.md](slumber/CREDITS.md).
