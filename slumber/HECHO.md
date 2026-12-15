# Slumber — HECHO (Estado Actual)

> Hoja de ruta e ideas pendientes: ver [PENDIENTE.md](./PENDIENTE.md).

## Proyecto y entorno
- **Ruta:** `/Users/wad/Documents/slumber` · **Scheme:** `MyApp` · **Target:** `slumber` · **Bundle ID:** `com.alvarowadpersonalteam.slumber`
- **Stack:** Swift + SwiftUI + AppKit + `GameController` (`GCControllerLiveInput`) + `SceneKit` + `WebKit` + `AXUIElement`/`CGEvent`. Sin App Sandbox (`ENABLE_APP_SANDBOX = NO`), Apple Silicon macOS nativo.
- **Formato Xcode:** `project.xcproj` con carpeta sincronizada `slumber/` (cualquier `.swift` nuevo entra solo al target).
- **Hardware de prueba:** MacBook Air M4 (`Mac16,13`, macOS 27.3) + mando **8BitDo Ultimate 2**.

## Qué está implementado

### 1. Entrada de mandos, Centro de Mandos, Batería y Visor 3D (`GamepadManager.swift`, `ControllerSettingsView.swift`, `Gamepad3DView.swift`, `GamepadRadarView.swift`, `ControllerProfileStore.swift`)
- Escucha en primer y segundo plano (`GCController.shouldMonitorBackgroundEvents = true`) + lectura de **batería del mando** (`GCController.battery` nativo + respaldo pasivo `IOHIDManager` en `HIDBatteryMonitor.swift` para **8BitDo Ultimate 2 Wireless** en BLE `0x2DC8:0x6012` byte `14` según SDL3) mostrada en la barra superior del **Hub**, en **Ajustes de Mandos** y en el **Visor 3D**.
- **Ajustes de Mandos separados** (`ControllerSettingsView.swift`): pantalla propia separada de Ajustes generales para el Visor 3D, perfil por modelo, zona muerta (`38%` / `52%` / `66%`), velocidad del puntero de rescate (`Preciso` / `Normal` / `Ágil`) y captura del botón Home.
- **Visor 3D interactivo (SceneKit):** carcasa ergonómica bicolor de una sola pieza (`SCNShape` con bisel PBR, sin cortes ni solapes), iluminación reactiva a la paleta activa, Fire Rings, cruceta basculante, gatillos pivotantes `LT/RT`, todos los botones animados y **modo `Auto-Zoom`** por defecto que hace mini zoom y enfoca automáticamente cualquier botón, gatillo o palanca trasera al pulsarlo (sin usar comandos), además de vistas `Frontal`, `Superior`, `Trasera` y `Girar 360°`.
- **8BitDo Ultimate 2 verificado:**
  - `A/B/X/Y`, cruceta, sticks, `LB/RB/LT/RT`, `Menú (+)` OK.
  - `View (-)`: delay de ~300 ms resuelto con `preferredSystemGestureState = .disabled`.
  - `Home`: interruptor en Ajustes de Mandos para cederlo a Slumber (tras desactivar Apple Games en macOS).
  - `Square`, `Star` (LEDs HW), `Profile` (perfiles HW), `L4/R4`, `PL/PR`: integrados en modelo 3D/Radar; el driver estándar `GameController` no reporta `Square`/`Star`/`Profile` por Bluetooth (pendiente lectura HID bruta en `PENDIENTE.md`).
- **Combos globales en segundo plano** (desactivados automáticamente durante passthrough de Steam):
  - Mantener **`View (-) + Menú (+)`** (~0,65 s): vuelve a Slumber desde apps externas.
  - **`View (-) + Y`**: alterna pantalla completa nativa de la app al frente.

### 2. Interfaz Hub estilo Apple TV y 2 paletas (`HubView.swift`, `HubApp.swift`, `Theme.swift`, `ConsoleComponents.swift`, `DisplayModeManager.swift`)
- Cuadrícula limpia `4 columnas` con carátulas `1.62:1` mostrando **solo icono/logo**, halo difuso y nombre únicamente bajo la app enfocada; iconos reales `.icns` de `/Applications`.
- **Paleta 1 — Carbón & Salvia:** `#1A232B` (fondo), `#58645A`, `#83876E`, `#95977B`, `#C8C1A2` (principal/foco).
- **Paleta 2 — Índigo & Sol:** `#220F4A` (fondo), `#1F2980`, `#630B82`, `#D1087D`, `#FA7274`, `#FC9F3A`, `#FCD147`, `#FEF698` (dominante).
- **Modo MacBook / TV inteligente:** `Automático (MacBook)` / `Automático (TV)` distingue pantalla integrada y móviles/Sidecar (< 28" o nombre iPhone/iPad/Sidecar) frente a TVs reales por HDMI (≥ 28" vía `CGDisplayScreenSize` o nombre de TV), con override manual en Ajustes.
- **Auto-scroll y ocultación de ratón:** `ScrollViewReader` en Ajustes/Paquetes/Opciones/Hub; `NSCursor.setHiddenUntilMouseMoves(true)` oculta el cursor al instante al usar el mando o tras 2,5 s quieto.
- **Progreso de descarga en el Hub:** pill en la barra superior del menú principal con `%` y `MB/s` mientras hay una descarga activa (solo visible en el Hub).

### 3. Lanzador, Opciones por app, Paquetes y YouTube TV
- **Lanzador limpio** (`AppLauncherService.swift`): usa `/usr/bin/open` sin variables `DYLD_*`/`__XCODE_*` (resuelve el crash `libViewDebuggerSupport.dylib` de **Infuse** Mac Catalyst en debug). **Steam Big Picture** abre con `steam://open/bigpicture` en **passthrough estricto**.
- **Ajustes propios por app desde el Hub** (`AppOptionsView.swift`, pulsando `View (-)` o clic derecho en la tarjeta):
  - **Plex HTPC:** encender/apagar **Plex Media Server**, **Actualizar bibliotecas** con listado de bibliotecas activas y nº de elementos (`127.0.0.1:32400`), y actualizar Plex Media Server. Detección estricta: `tv.plex.htpc` (Plex HTPC), `tv.plex.desktop` (Plex escritorio) y `com.plexapp.plexmediaserver` (Plex Media Server) nunca se mezclan.
  - **YouTube TV:** selector de motor comparable (`Integrado WKWebView`, `Brave TV Chromium + Shields`, o `VacuumTube AdBlock + SponsorBlock`), AdBlock WebKit e instalador de VacuumTube.
  - **Infuse / Steam / Apps propias:** info, guía de controles, pantalla completa forzada o quitar app personalizada.
- **Gestor de Paquetes** (`PackageManagerService.swift`, `PackagesView.swift`): enfocado exclusivamente a instalar/actualizar apps y añadir apps propias del Mac. Descarga nativa a disco con `URLSessionDownloadTask` (`MB/s` en vivo) con borrado automático del `.zip`/`.dmg` temporal al terminar (sin Papelera), búsqueda recursiva de `.app`, **Plex HTPC oficial real** (`formulae.brew.sh/api/cask/plex-htpc.json`), **VacuumTube ARM64** (`VacuumTube-arm64.dmg` de GitHub `shy1132/VacuumTube`), detección instantánea de versiones vía LaunchServices y **«Buscar actualizaciones»**.
- **YouTube TV integrado** (`YouTubeTVView.swift`): `https://www.youtube.com/tv` 100 % borde a borde sin bandas negras (`#0f0f0f`, AV1 hardware, UA PS5 SmartTV, miniaturas HD `hq720.jpg`, AdBlock nativo WebKit) + alternativas **Brave TV** (perfil aislado + Shields) y **VacuumTube** elegibles desde `View (-)` en YouTube.

### 4. Pantalla completa forzada, Infuse y Plex HTPC (`AccessibilityControlService.swift`, `WindowConfigurator.swift`)
- Arranque de Slumber en pantalla completa esperando a `window.isVisible` antes de `toggleFullScreen`.
- Accesibilidad probada y funcionando (revela `slumber.app` en Finder si corre desde Xcode DerivedData). Infuse abre automáticamente en pantalla completa (`AXFullScreen` + `AXFullScreenButton`).
- Fuerza pantalla completa al abrir Infuse / Plex HTPC / apps propias (`AXFullScreen` → botón verde `AXFullScreenButton` → respaldo `⌃⌘F`).
- En **Infuse** y **Plex HTPC**: cruceta/stick izq. → flechas, `A` Enter, `B` Esc, `X` Espacio, `LB/RB` salto, **stick derecho** → puntero de rescate 60 Hz y **`RSB`/`RT`** → clic izquierdo. `bringSlumberToFront()` usa `open -a` para cambiar de Space de pantalla completa de forma fiable.

### 5. Sincronización iCloud Drive y backup JSON (`ControllerProfileStore.swift`, `SettingsView.swift`)
- Exportación e importación de configuración completa (`slumber-config.json`: paletas, preferencias de pantalla/YouTube/Home, apps personalizadas y todos los perfiles de mando) directo a `iCloud Drive/Slumber` + respaldo/restauración manual vía `NSSavePanel`/`NSOpenPanel` y acceso rápido a Finder.

## Hitos Git
- `7d3baff` Initial Commit · `883ca6d` Parte 1 (radar) · `ee9daa9` Partes 2–4 (checkpoint local, pendiente push) · *(Parte 5 en trabajo, pendiente commit + push tras validar)*
