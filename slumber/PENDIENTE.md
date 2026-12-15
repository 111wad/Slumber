# Slumber — PENDIENTE (Ideas y Hoja de Ruta)

> Estado actual e implementación completada: ver [HECHO.md](./HECHO.md).

## Prioridad principal del usuario
> Las dos apps clave que deben ir **10/10** son **YouTube** (con mando y sin anuncios) e **Infuse** (desde Infuse se puede ver Plex en máxima calidad 4K/HDR).

## Prioridad inmediata
- [ ] Validar con el mando físico Infuse: `B = Escape`, `R3 = clic`, cruceta como flechas, `A = Enter`, stick derecho como puntero y combos `R2 + ↑` audio, `R2 + ←/→` subtítulos. Probar también el interruptor de ratón giroscópico; se requiere el permiso de Accesibilidad.
- [ ] Ajustar la sensibilidad y zona muerta del giroscopio tras probarlo físicamente por Bluetooth; el receptor HID está conectado, pero Apple indica que el movimiento no está disponible en su integración estándar de 8BitDo ([compatibilidad de 8BitDo con Apple](https://www.8bitdo.com/apple/)).
- **Infuse `R2 + ↓`:** queda sin asignar; se puede configurar en el apartado Audio del perfil Infuse. El atajo oficial de Infuse permite avanzar a la siguiente pista, sin atajo documentado para volver a la anterior.
- [ ] Comparar los motores de YouTube (**Integrado**, **Brave TV**, **VacuumTube** — VacuumTube verificado en 1080p60 HDR 10-bit AV1; nota: primer arranque puede salir gris hasta reiniciar la app) para elegir el motor principal definitivo.
- *(Nota upstream VacuumTube 2.1.1: su menú interno `Ctrl+O` en `settings/input.js` lee el mando aunque `controller_support` sea `false`; usar ratón/teclado dentro si salta doble.)*

## Próximas funcionalidades e ideas del usuario

### Rediseño visual e internacionalización (tras cerrar funciones core)
- [ ] **Nueva tipografía y estética global de la interfaz:** el usuario se plantea cambiar la fuente y el estilo visual general; dejar para una fase dedicada centralizando fuentes, radios y tokens en `Theme.swift` para actualizar toda la app de una sola vez sin duplicar trabajo.
- [ ] **Inglés por defecto, selector de idiomas y código/docs en inglés (i18n):** añadir un **selector de idiomas** en Ajustes (con **inglés por defecto** + español y soporte para futuros idiomas vía `Localizable.xcstrings` de Xcode) y traducir al inglés todas las cadenas de la UI, comentarios del código y documentación (`README`, `HECHO`/`PENDIENTE`) para que el proyecto pueda llegar a más gente.

### Calidad visual de Plex HTPC e Infuse
- **Plex nítido en 4K:** confirmado por el usuario. Las bandas superior e inferior son la interfaz fija 16:9 de Plex en el panel 16:10 del MacBook Air; no hay un control nativo para quitarlas sin deformar o recortar la imagen.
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
