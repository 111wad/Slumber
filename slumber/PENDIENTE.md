# Slumber — PENDIENTE (Ideas y Hoja de Ruta)

> Estado actual e implementación completada: ver [HECHO.md](./HECHO.md).

## Prioridad principal del usuario
> Las dos apps clave que deben ir **10/10** son **YouTube** (con mando y sin anuncios) e **Infuse** (desde Infuse se puede ver Plex en máxima calidad 4K/HDR).

## Prioridad inmediata (pruebas antes del rediseño visual)
- [x] **Spotify Consola — base Premium verificada** *(pendiente validar reproducción de *Me gusta* tras fix de contexto nativo + fallback, mini-lista inline de dispositivos, `L2/R2` ±10 s y respaldo Auto a Spotify oficial si Spotifast no se registra en la nube)*.
- [ ] **Spotify — mejoras futuras:** modo **Spotify Free**; **calidad de audio directa** / modo **app independiente** (requeriría integrar `librespot` en Rust para no depender de Spotifast/Spotify ni de `Client ID` en tier Personal); y atajo opcional compatible con **Steam Big Picture** (paso directo) para abrir el widget de Spotify en mitad de un juego sin chocar con `Start`.
- [ ] **YouTube (pulido y pruebas):** ninguna de las 3 opciones viene preinstalada (VacuumTube recomendada). Confirmar si aún aparece una pantalla gris en el primer arranque de VacuumTube tras una instalación limpia, y probar **Brave TV** más adelante.
- [ ] **Infuse — atajos de velocidad en teclado Español ISO:** `⇧]`, `⇧[` y `⇧⌘[` (velocidad +/−/1×) usan códigos ANSI (`[`/`]`) que en teclado español envían `^`/`*`; verificar si Infuse los acepta o adaptar su resolución por distribución (también personalizables en Infuse > Ajustes > Atajos).
- **Infuse `R2 + ↓`:** queda sin asignar; se puede configurar en el apartado Audio del perfil Infuse (Infuse solo tiene atajo oficial para avanzar pista, no retroceder).
- *(Nota upstream VacuumTube 2.1.1: su menú interno `Ctrl+O` en `settings/input.js` lee el mando aunque `controller_support` sea `false`; usar ratón/teclado dentro si salta doble.)*

## Próximas funcionalidades e ideas del usuario

### Rediseño visual, identidad e internacionalización (tras cerrar Spotify)
- [ ] **Logo propio de Slumber y animación de inicio:** diseñar un icono/logo oficial de la app y una breve animación de arranque antes de mostrar el Hub (y la ventana de detección en primer inicio o actualización).
- [ ] **Nueva tipografía, estética global y 3 nuevos temas visuales (del PDF `Slumber_Documentacion_1.1.pdf`):** centralizar fuentes, radios y capas de fondo en `Theme.swift` para actualizar toda la app de una sola vez:
  - **Cluster Labs (claro minimalista):** fondo papel roto `#F2F2EE` (**sin** fondo/líneas de puzzle), ondas wireframe azul cobalto `#2952FF`/`#3B63F6` alrededor de un lazo orgánico y tipografía serif editorial azul.
  - **Oceanic / Ondas de cristal (azul 3D):** fondo azul cobalto/cerúleo `#2F5FA8`–`#3B6CB7`, cintas/ondas 3D translúcidas brillantes con reflejos suaves, sans-serif geométrica blanca, divisores finos translúcidos y cifras tabulares.
  - **macOS 27 Grafito & Ámbar:** superficies grafito oscuro translúcido (`#1E1E1E`–`#383838`, bordes finos `white/10`), pills tipo cristal, acento ámbar/dorado `#E5A32E`/`#F5B041` y botón principal claro de alto contraste (estética nativa macOS 27).
  - *(Extra)* Aplicar la estética de **ondas topográficas por capas** del PDF al fondo de `Índigo & Sol`.
- [ ] **Inglés por defecto, selector de idiomas y código/docs en inglés (i18n):** añadir un **selector de idiomas** en Ajustes (con **inglés por defecto** + español y soporte para futuros idiomas vía `Localizable.xcstrings` de Xcode) y traducir al inglés todas las cadenas de la UI, comentarios del código y documentación (`README`, `HECHO`/`PENDIENTE`) para que el proyecto pueda llegar a más gente.

### Calidad visual de Plex HTPC e Infuse
- **Plex nítido en 4K:** confirmado por el usuario. Las bandas superior e inferior son la interfaz fija 16:9 de Plex en el panel 16:10 del MacBook Air; no hay un control nativo para quitarlas sin deformar o recortar la imagen.
- **Mejora futura — ratón giroscópico de Infuse:** el usuario probó el giroscopio y reporta poco control/precisión. Revisar filtro de movimiento, sensibilidad y zona muerta antes de volver a ofrecerlo como alternativa usable; ahora está desactivado por defecto.

### Gestor de Paquetes avanzado (velocidad, formatos y QoL)
- [ ] **Mejorar velocidad de descargas** a futuro (descargas multiparte/paralelas o mirrors rápidos).
- [ ] **Soporte para paquetes por comandos / instaladores no-ZIP** (ej. `.pkg`, Homebrew casks, perfiles Chromium/Brave + uBlock Origin preinstalado) además de `.zip`/`.dmg`, manteniendo limpieza automática de archivos temporales sin pasar por la Papelera.
- [ ] **Sincronización automática en la nube:** la exportación/importación local completa en JSON (`schema v2`) ya cubre todos los ajustes y existe copia manual en iCloud Drive; a futuro diseñar sincronización automática multi-Mac en la nube.
- [ ] **Ampliar lista de detección inicial y probar Brave:** actualmente cubre YouTube (VacuumTube, Integrado, Brave TV), Música (Spotify Consola, Spotifast, Spotify oficial), Infuse, Plex HTPC y Steam; cerrar nuevas apps más adelante.
- [ ] Detección automática de actualizaciones para más apps del catálogo sin escanear el disco completo, y nuevos paquetes de salón (Jellyfin Media Player, Moonlight, RetroArch / EmulationStation) con aviso previo de origen y peso.

### Futuras apps e integraciones (baja prioridad · después de Spotify)
- [ ] **Sistema de widgets y galería de Fotos:** añadir soporte/sección de **Fotos** y widgets extensibles en el Hub (o barra/panel lateral): **widget de fotos**, **widget del tiempo**, **widget de calendario** y más widgets a futuro.
- [ ] **Notificaciones de WhatsApp y Mensajes en el Menú rápido** *(investigar integración segura/permisos en macOS para mostrar alertas o mensajes recientes en el panel flotante)*.
- [ ] **Prime Video** (app oficial de macOS).
- [ ] **IINA** (reproductor multimedia nativo de macOS).
- [ ] **Personalización tipo CSS Loader + SteamGridDB para Steam en macOS** *(el usuario investigará por su cuenta cómo hacerlo con sus juegos de Steam)*.
- [ ] **Apple TV** (lanzamiento, pantalla completa y control con mando).
- [ ] **Apple Maps** *(investigar viabilidad de uso y control con mando)*.
- [ ] **Open Spatial** (soporte e integración de audio espacial).
- [ ] **melonDS** (emulador de Nintendo DS).
- [ ] **PCSX2** (emulador de PlayStation 2).
- [ ] **Discord** *(investigar viabilidad de uso en modo salón / mando)*.
- [ ] **Gemini y ChatGPT por voz** (asistente de voz desde Slumber).
- [ ] **Software de 8BitDo** (soporte/acceso a 8BitDo Ultimate Software).

### Controles globales del sistema, remapeo y catálogo 3D de mandos
- [ ] **Ampliar acciones remapeables futuras:** añadir cualquier nueva función que pida el usuario (ej. abrir app concreta, silenciar micrófono, modo noche, captura de pantalla).
- [ ] **Base de datos y catálogo 3D de mandos por marca y color (idea estrella a futuro):**
  - Marcas: **DualSense (PS5)**, **DualShock 4**, **Xbox Series S/X**, **8BitDo** y **GameSir**, con cada modelo, sus colores oficiales y su **modelo 3D avanzado (`.usdz` desde Blender/RealityKit)** con mallas nombradas por botón y carcasa tintable.
  - **Asistente de primer emparejamiento:** la primera vez que Slumber detecte un mando nuevo, ofrecer personalizarlo (elegir modelo + color oficial) y guardarlo vinculado a su **identificador único Bluetooth (`DeviceAddress` / `PhysicalDeviceUniqueID`, ya verificado en IOKit)** para reconocer siempre ese mando concreto con su color y modelo 3D.
- [ ] **Botones `Square`/`Star`/`Profile` del 8BitDo Ultimate 2:** comprobar si `Square` (`data[9] & 0x80`) lo emite el firmware actual en BLE; `Star` (LEDs) y `Profile` siguen siendo internos del hardware.
