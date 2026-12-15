# Bitácora del Proyecto — Slumber (Media Hub para macOS)

## Datos del proyecto
- **Ruta local:** `/Users/wad/Documents/slumber`
- **Bundle Identifier:** `com.alvarowadpersonalteam.slumber`
- **Stack:** Swift + SwiftUI (macOS nativo, Apple Silicon, sin App Sandbox)

## Arquitectura modular actual
- `GamepadManager.swift`: módulo independiente de entrada de mandos usando `GameController` (`GCController.shouldMonitorBackgroundEvents = true`). Detecta conexiones/desconexiones en vivo y expone un `GamepadSnapshot` con todos los botones, sticks y gatillos.
- `ContentView.swift`: pantalla temporal de diagnóstico para verificar pulsaciones en primer y segundo plano.

## Progreso
- [x] **Paso 1.1:** Proyecto base en Xcode configurado solo para macOS, firmado con cuenta personal y sin App Sandbox.
- [ ] **Paso 1.2 (en pruebas):** Radar de mandos en vivo (primer y segundo plano) + verificación con 8BitDo Ultimate 2.
- [ ] **Parte 2:** Interfaz principal del Hub (pantalla completa tipo consola) + sistema de 2 paletas de colores en Ajustes.
- [ ] **Parte 3:** Lanzador de apps + Steam Big Picture (passthrough) y YouTube TV / Plex HTPC.
- [ ] **Parte 4:** Integración de Infuse (atajos + puntero de rescate) y controles globales.
- [ ] **Parte 5:** Perfiles por modelo de mando + exportación/sincronización JSON en iCloud Drive.
