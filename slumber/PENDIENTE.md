# Slumber — PENDIENTE (Ideas y Hoja de Ruta)

> Estado actual e implementación completada: ver [HECHO.md](./HECHO.md).

## Prioridad principal del usuario
> Las dos apps clave que deben ir **10/10** son **YouTube** (con mando y sin anuncios) e **Infuse** (desde Infuse se puede ver Plex en máxima calidad 4K/HDR).

## Prioridad inmediata (pruebas y cierre de hito)
- [ ] Validar **Parte 5**: Visor 3D de mandos (`Frontal`/`Superior`/`Trasera`/`360°`, iluminación y hundimiento de botones en vivo), perfiles de zona muerta/puntero y copia/restauración JSON en **iCloud Drive**.
- [ ] Comparar los motores de YouTube (**Integrado**, **Brave TV**, **VacuumTube** — VacuumTube verificado en 1080p60 HDR 10-bit AV1; nota: primer arranque puede salir gris hasta reiniciar la app) para elegir el motor principal definitivo.
- [ ] Hacer **commit de Parte 5 + `git push origin main`** cuando el usuario dé el visto bueno (ya existe checkpoint local `ee9daa9` de Partes 2–4).

## Próximas funcionalidades e ideas del usuario

### Calidad visual de Plex HTPC e Infuse
- [ ] **Nitidez de Plex HTPC en macOS Retina:** la interfaz nativa de Plex HTPC renderiza borrosa (no-HiDPI) en MacBook Retina; investigar flag/escala de ventana o priorizar **Infuse** como reproductor principal de Plex 4K/HDR.
- [ ] Revisar si **VacuumTube** requiere algún ajuste de primer arranque para evitar la pantalla gris inicial al instalarse limpio.

### Gestor de Paquetes avanzado (velocidad, formatos y QoL)
- [ ] **Mejorar velocidad de descargas** a futuro (descargas multiparte/paralelas o mirrors rápidos).
- [ ] **Soporte para paquetes por comandos / instaladores no-ZIP** (ej. `.pkg`, Homebrew casks, perfiles Chromium/Brave + uBlock Origin preinstalado) además de `.zip`/`.dmg`, manteniendo limpieza automática de archivos temporales sin pasar por la Papelera.
- [ ] Detección automática de actualizaciones para más apps del catálogo sin escanear el disco completo, y nuevos paquetes de salón (Jellyfin Media Player, Moonlight, RetroArch / EmulationStation) con aviso previo de origen y peso.

### Controles globales del sistema, remapeo y catálogo 3D de mandos
- [ ] **Remapeo de botones a acciones del Mac (dentro de Ajustes de Mandos):** asignar botones/combos a **subir/bajar volumen**, **subir/bajar brillo**, **pausa/siguiente multimedia**, pantalla completa (`fn + F` / `View + Y`) y futuras acciones que indique el usuario, con remapeo por app.
- [ ] **Base de datos y catálogo 3D de mandos por marca y color (idea estrella a futuro):**
  - Marcas: **DualSense (PS5)**, **DualShock 4**, **Xbox Series S/X**, **8BitDo** y **GameSir**, con cada modelo, sus colores oficiales y su **modelo 3D avanzado (`.usdz` desde Blender/RealityKit)** con mallas nombradas por botón y carcasa tintable.
  - **Asistente de primer emparejamiento:** la primera vez que Slumber detecte un mando nuevo, ofrecer personalizarlo (elegir modelo + color oficial) y guardarlo vinculado a su **identificador único Bluetooth/HID** para reconocer siempre ese mando concreto con su color y modelo 3D.
- [ ] **Botones extra del 8BitDo Ultimate 2 (`Square`, `L4`, `R4`, `PL`, `PR`, futuro `Star`):** investigar lectura **HID en bruto (`IOHIDManager`)** opcional para capturar botones que `GameController` no expone en Bluetooth estándar.
