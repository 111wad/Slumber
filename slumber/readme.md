<div align="center">

<!-- Replace this block with your AppIcon or banner once ready -->
<h1>Slumber</h1>
<p><strong>A native, controller-first macOS hub built for living-room & TV setups.</strong></p>

<p>
  <img src="https://img.shields.io/badge/platform-macOS%20(Apple%20Silicon)-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS Apple Silicon" />
  <img src="https://img.shields.io/badge/Swift-SwiftUI%20%7C%20AppKit-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift & SwiftUI" />
  <img src="https://img.shields.io/badge/Graphics-Metal%20%26%20SceneKit-5E5CE6?style=flat-square" alt="Metal & SceneKit" />
  <img src="https://img.shields.io/badge/version-1.0.0-2EA44F?style=flat-square" alt="Version 1.0.0" />
</p>

</div>

---

<!-- Tip: Drag & drop a 10-second MP4/GIF or a hero screenshot of the Hub here -->
<!-- ![Slumber Hub Preview](docs/media/hub-preview.png) -->

## Overview

**Slumber** turns a Mac mini or MacBook connected to a TV into a cohesive, couch-friendly console experience. Designed natively for Apple Silicon using SwiftUI, AppKit, Metal, SceneKit, and low-level `IOKit` APIs, it lets you launch apps, control macOS media/display settings, remap controllers per app, and switch between games and streaming without ever reaching for a mouse or keyboard.

---

## Key Features

### Controller Engine & Interactive 3D Remapper
- **Multi-controller support:** two or more at once, each with its own name and button settings, recognized by its Bluetooth address or serial number even next to an identical one, with live per-controller battery indicators (native `GameController` battery for DualSense, DualShock 4, and Xbox, plus passive `IOHIDManager` polling for real battery level and extra paddles `L4`/`R4`/`PL`/`PR` on the **8BitDo Ultimate 2 Wireless** over BLE).
- **Interactive 3D Controller Viewer (SceneKit)** with animated triggers, thumbsticks, buttons, PBR finishes matching the active theme, and automatic focus zoom when pressing any input. The DualSense, the DualShock 4, the Xbox One and the 8BitDo Ultimate 2 have their own 3D models, in several colors, as optional downloads.
- **Visual Yuzu-style Remapper & Macros:** Hub and per-app button profiles for each controller, 2–3 button custom combos (tap or 0.5s hold), and direct macOS actions (volume, mute, audio output switching, brightness, sleep, fullscreen toggle, hide cursor, quick app close).
- **Zero-interference Steam Passthrough:** Launches Steam Big Picture cleanly via Launch Services with a sanitized environment, fully pausing `GameController` callbacks, HID listeners, and battery polling until Steam exits—then automatically bringing Slumber back to fullscreen.

### Native 10-Foot UI & Themes
- **6 Built-in Visual Themes** (dark & light modes), including a custom **Metal shader** (`Indigo & Lava`), a textile pattern, and independent dark/light custom cover art per app.
- **Edge-to-Edge Fullscreen** with smart notch safe-area handling and automatic **MacBook / TV display detection**.
- **Floating Quick Menu (`NSPanel`):** Non-activating overlay accessible above running apps with volume/brightness sliders, active audio output switcher (with AirPods & case battery), Spotify mini-player, and quick exit/reload controls.
- **Smart Top Bar:** Live download progress (`%` and `MB/s`), connected gamepads, active personal audio output, event-driven MacBook battery status (including charge-limit detection), and live network speed indicator.

### Deep App Integrations & Built-in Package Manager
- **YouTube TV:** Modular choice (nothing preinstalled by default) supporting **VacuumTube** (recommended, with automatic controller configuration), built-in WebKit YouTube TV (with AdBlock), or **Brave TV**.
- **Infuse & Plex HTPC:** Dedicated per-app controller profiles, automatic fullscreen enforcement, Plex Media Server controls, library refresh, and 4K UI resolution inspection.
- **Spontrol for Spotify (Optional, 0 MB):** Native 10-foot interface for Spotify (Free & Premium; formerly *Spotify Console*; its Hub tile can show the Spontrol, Spotify or Spotifast icon) powered by OAuth 2.0 PKCE (loopback callback, tokens stored exclusively in macOS Keychain), live synced lyrics via LRCLIB, and Spotify Connect device switching.
- **Package Manager:** Native download, installation, update detection, and custom install directory support (including external APFS/HFS+ drives) for living-room apps.

### Portable Configuration
- **Full JSON Backup & Restore:** Export and import all themes, dock layout, custom apps, controller profiles/macros, and dark/light custom cover art (OAuth credentials are never exported and stay in macOS Keychain).

---

## Installation

> [!WARNING]
> The Slumber `.dmg` is **not signed with a Developer ID and not notarized** by Apple, so macOS blocks it the first time you open it. Only install it if you downloaded it from this repository's [Releases](https://github.com/111wad/slumber/releases) page.

1. Open the `.dmg` and drag **Slumber** to `/Applications`.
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
└── Views/            # Hub, Settings, Package Manager, Quick Menu, YouTube TV, Spontrol
