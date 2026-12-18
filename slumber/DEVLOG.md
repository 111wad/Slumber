# Slumber Devlog (Index)

Project documentation is split into two compact files to keep context clear and lightweight:

- **[DONE.md](./DONE.md)** — Everything implemented so far, exact palettes, per-file architecture, 8BitDo Ultimate 2 HID details, known limitations, and Git milestones.
- **[TODO.md](./TODO.md)** — Open tasks and pending validations, including physical controller testing of Steam Input with FF7 Remake.

## Log

- **2026-12-16 — Steam, controller, and power usage:** Slumber does not install callbacks if launched while Steam is already in the foreground; upon entering Steam, it pauses `GameController`, HID, and battery polling, hides the Quick Menu, and restores original system gestures. Steam only receives `PATH`/`HOME`; on exit, Slumber returns to fullscreen. The HID reader and battery polling only run when controllers are connected; network probes are canceled when the Hub is hidden. Still pending validation of FF7 Remake with the physical controller; the issue also occurs when Slumber is closed.
- **2026-12-16 — Decoupled launch and controller reset:** Added `Launchers/SteamLaunchService.swift` to open `Steam.app` via Launch Services, enter Big Picture via URL, and pass a clean environment. Handoff prior to launching external apps now disables wireless discovery, callbacks, snapshots, HID, and polling; it restores Slumber's listener when non-Steam apps become active and keeps passthrough active until Steam closes. Settings now includes a detection reset with wireless discovery capped at 8 s. Reorganized `slumber/` into modular folders and the Debug build compiled cleanly; still need to validate Steam Input/FF7 Remake on the physical controller and check the observed PPID on that Mac.
