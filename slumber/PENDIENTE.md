# Slumber — PENDIENTE (Ideas y Hoja de Ruta)

> Estado actual e implementación completada: ver [HECHO.md](./HECHO.md).

## Prioridad principal del usuario
> Las dos apps clave que deben ir **10/10** son **YouTube** (con mando y sin anuncios) e **Infuse** (desde Infuse se puede ver Plex en máxima calidad 4K/HDR).

## Prioridad inmediata (pruebas y cierre de hito)
- [ ] Validar el **Menú rápido** (batería del mando, calidad Wi-Fi/cable, barras de volumen/brillo y cierre automático), la gestión **automática** del mando en **VacuumTube** (sin interruptor en Opciones) y las **7 acciones nuevas** en el perfil `YouTube TV` (subtítulos, búsqueda, play/pausa, velocidad ±0,25×, ajustes VT `Ctrl+O` y copiar URL). Nota upstream VacuumTube 2.1.1: su menú interno `Ctrl+O` (`settings/input.js`) lee el mando aunque `controller_support` sea `false`.
- [ ] Comparar los motores de YouTube (**Integrado**, **Brave TV**, **VacuumTube** — VacuumTube verificado en 1080p60 HDR 10-bit AV1; nota: primer arranque puede salir gris hasta reiniciar la app) para elegir el motor principal definitivo.
- [ ] Hacer **commit + `git push origin main`** cuando el usuario dé el visto bueno (ya existe checkpoint local `ee9daa9` de Partes 2–4).

## Próximas funcionalidades e ideas del usuario

### Rediseño visual (atrasado hasta cerrar funciones core)
- [ ] **Nueva tipografía y estética global de la interfaz:** el usuario se plantea cambiar la fuente y el estilo visual general; dejar para una fase dedicada centralizando fuentes, radios y tokens en `Theme.swift` para actualizar toda la app de una sola vez sin duplicar trabajo.

### Calidad visual de Plex HTPC e Infuse
- [ ] **Nitidez de Plex HTPC en macOS Retina:** la interfaz nativa de Plex HTPC renderiza borrosa (no-HiDPI) en MacBook Retina; investigar flag/escala de ventana o priorizar **Infuse** como reproductor principal de Plex 4K/HDR.
- [ ] Revisar si **VacuumTube** requiere algún ajuste de primer arranque para evitar la pantalla gris inicial al instalarse limpio.

### Gestor de Paquetes avanzado (velocidad, formatos y QoL)
- [ ] **Mejorar velocidad de descargas** a futuro (descargas multiparte/paralelas o mirrors rápidos).
- [ ] **Soporte para paquetes por comandos / instaladores no-ZIP** (ej. `.pkg`, Homebrew casks, perfiles Chromium/Brave + uBlock Origin preinstalado) además de `.zip`/`.dmg`, manteniendo limpieza automática de archivos temporales sin pasar por la Papelera.
- [ ] **Spotify controlable con el mando:** añadir paquete/integración de **Spotify** navegable cómodamente con mando desde el salón.
- [ ] Detección automática de actualizaciones para más apps del catálogo sin escanear el disco completo, y nuevos paquetes de salón (Jellyfin Media Player, Moonlight, RetroArch / EmulationStation) con aviso previo de origen y peso.

### Controles globales del sistema, remapeo y catálogo 3D de mandos
- [ ] **Ampliar acciones remapeables futuras:** añadir cualquier nueva función que pida el usuario (ej. abrir app concreta, silenciar micrófono, modo noche, captura de pantalla).
- [ ] **Base de datos y catálogo 3D de mandos por marca y color (idea estrella a futuro):**
  - Marcas: **DualSense (PS5)**, **DualShock 4**, **Xbox Series S/X**, **8BitDo** y **GameSir**, con cada modelo, sus colores oficiales y su **modelo 3D avanzado (`.usdz` desde Blender/RealityKit)** con mallas nombradas por botón y carcasa tintable.
  - **Asistente de primer emparejamiento:** la primera vez que Slumber detecte un mando nuevo, ofrecer personalizarlo (elegir modelo + color oficial) y guardarlo vinculado a su **identificador único Bluetooth (`DeviceAddress` / `PhysicalDeviceUniqueID`, ya verificado en IOKit)** para reconocer siempre ese mando concreto con su color y modelo 3D.
- [ ] **Botones `Square`/`Star`/`Profile` del 8BitDo Ultimate 2:** comprobar si `Square` (`data[9] & 0x80`) lo emite el firmware actual en BLE; `Star` (LEDs) y `Profile` siguen siendo internos del hardware.
