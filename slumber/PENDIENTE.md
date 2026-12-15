# Slumber — PENDIENTE (Ideas y Hoja de Ruta)

> Estado actual e implementación completada: ver [HECHO.md](./HECHO.md).

## Prioridad principal del usuario
> Las dos apps clave que deben ir **10/10** son **YouTube** (con mando y sin anuncios) e **Infuse** (desde Infuse se puede ver Plex en máxima calidad 4K/HDR).

## Prioridad inmediata (pruebas y cierre de hito)
- [ ] Validar instalación de **VacuumTube (`arm64.dmg`)** y comparar los 3 motores de YouTube (**Integrado**, **Brave TV**, **VacuumTube**) para elegir el definitivo.
- [ ] Validar control con mando + retorno entre Spaces (`View -` + `Menú +`) en **Infuse** y **Plex HTPC**, más ocultación automática del ratón y progreso de descarga en el Hub.
- [ ] Hacer **commit + push** limpio a `origin/main` cerrando Partes 2, 3 y 4.

## Próximas funcionalidades e ideas del usuario

### Gestor de Paquetes avanzado (velocidad, formatos y QoL)
- [ ] **Mejorar velocidad de descargas** a futuro (descargas multiparte/paralelas o mirrors rápidos).
- [ ] **Soporte para paquetes por comandos / instaladores no-ZIP** (ej. `.pkg`, Homebrew casks, perfiles Chromium/Brave + uBlock Origin preinstalado) además de `.zip`/`.dmg`, manteniendo limpieza automática de archivos temporales sin pasar por la Papelera.
- [ ] Más paquetes optimizados para salón (ej. Jellyfin Media Player, Moonlight, EmulationStation / RetroArch) con aviso previo de origen y peso.

### Controles globales del sistema
- [ ] Controles globales desde el mando para **volumen**, **brillo** y **pausa/siguiente** multimedia del Mac.
- [ ] Evaluar botón dedicado o atajo alternativo configurable para pantalla completa (`fn + F` / `View + Y`).

### Parte 5 — Visor 3D del mando, botones extra HID y Perfiles + iCloud
- [ ] **Visor 3D interactivo del mando** (SceneKit / RealityKit) en la pantalla de Mandos: modelo 3D estilizado con mini-animaciones e iluminación en vivo de cada botón, stick y gatillo al pulsarlos.
- [ ] **Botones extra del 8BitDo Ultimate 2 (`Square`, `L4`, `R4`, `PL`, `PR`, futuro `Star`):** investigar lectura **HID en bruto (`IOHIDManager`)** opcional para capturar botones que `GameController` no expone en modo Bluetooth estándar.
- [ ] **Perfiles por modelo de mando:** plantilla dedicada para `8BitDo Ultimate 2` y otros mandos, con remapeo personalizado por aplicación.
- [ ] **Exportación y sincronización JSON en iCloud Drive:** guardar perfiles de mando, apps personalizadas y preferencias de Slumber en iCloud Drive.

### Mejoras futuras del Gestor de Paquetes y catálogo
- [ ] Detección y sugerencia automática de actualizaciones para más apps compatibles del catálogo sin escanear el disco completo.
- [ ] Más paquetes optimizados para salón (ej. Jellyfin Media Player, Moonlight, EmulationStation / RetroArch) con aviso previo de origen y peso.
