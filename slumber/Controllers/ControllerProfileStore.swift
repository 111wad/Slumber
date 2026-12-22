import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

enum StickDeadzonePreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case low = "low"
    case balanced = "balanced"
    case high = "high"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .low: tr("Low (38%)", "Baja (38%)")
        case .balanced: tr("Balanced (52%)", "Equilibrada (52%)")
        case .high: tr("High (66%)", "Alta (66%)")
        }
    }

    var engageThreshold: Float {
        switch self {
        case .low: 0.38
        case .balanced: 0.52
        case .high: 0.66
        }
    }

    var releaseThreshold: Float {
        switch self {
        case .low: 0.22
        case .balanced: 0.30
        case .high: 0.40
        }
    }

    var next: StickDeadzonePreset {
        switch self {
        case .low: .balanced
        case .balanced: .high
        case .high: .low
        }
    }
}

enum RescueCursorSpeedPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case slow = "slow"
    case normal = "normal"
    case fast = "fast"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .slow: tr("Precise (Slow)", "Preciso (Suave)")
        case .normal: tr("Normal", "Normal")
        case .fast: tr("Fast (Large TV)", "Ágil (TV grande)")
        }
    }

    var pixelsPerTick: Double {
        switch self {
        case .slow: 12.0
        case .normal: 17.5
        case .fast: 24.5
        }
    }

    var next: RescueCursorSpeedPreset {
        switch self {
        case .slow: .normal
        case .normal: .fast
        case .fast: .slow
        }
    }
}

nonisolated enum MappableControllerButton: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    // Shoulders and triggers
    case lb
    case lt
    case l4
    case rb
    case rt
    case r4
    // Sticks (click) and rear paddles
    case l3
    case r3
    case pl
    case pr
    // Center buttons
    case view
    case home
    case menu
    case square
    // Face buttons
    case y
    case x
    case b
    case a

    var id: String { rawValue }

    var badge: String {
        switch self {
        case .lb: buttonName(.lb)
        case .lt: buttonName(.lt)
        case .l4: "L4"
        case .rb: buttonName(.rb)
        case .rt: buttonName(.rt)
        case .r4: "R4"
        case .l3: buttonName(.l3)
        case .r3: buttonName(.r3)
        case .pl: "PL"
        case .pr: "PR"
        case .view: buttonName(.view)
        case .home: buttonName(.home)
        case .menu: buttonName(.menu)
        case .square: "Square"
        case .y: buttonName(.y)
        case .x: buttonName(.x)
        case .b: buttonName(.b)
        case .a: buttonName(.a)
        }
    }

    var displayName: String {
        switch self {
        case .lb: tr("\(buttonName(.lb)) Shoulder Button", "Botón superior \(buttonName(.lb))")
        case .lt: tr("Left Trigger \(buttonName(.lt))", "Gatillo izquierdo \(buttonName(.lt))")
        case .l4: tr("Extra Left Shoulder Button L4", "Botón extra superior L4")
        case .rb: tr("\(buttonName(.rb)) Shoulder Button", "Botón superior \(buttonName(.rb))")
        case .rt: tr("Right Trigger \(buttonName(.rt))", "Gatillo derecho \(buttonName(.rt))")
        case .r4: tr("Extra Right Shoulder Button R4", "Botón extra superior R4")
        case .l3: tr("Left Stick Click (L3)", "Click stick izquierdo (L3)")
        case .r3: tr("Right Stick Click (R3)", "Click stick derecho (R3)")
        case .pl: tr("Left Back Paddle (PL)", "Palanca trasera izquierda (PL)")
        case .pr: tr("Right Back Paddle (PR)", "Palanca trasera derecha (PR)")
        case .view: tr("\(buttonName(.view)) Button", "Botón \(buttonName(.view))")
        case .home: tr("\(buttonName(.home)) Button", "Botón \(buttonName(.home))")
        case .menu: tr("\(buttonName(.menu)) Button", "Botón \(buttonName(.menu))")
        case .square: tr("Square / Share Button", "Botón Square / Compartir")
        case .y: ControllerButton.y.buttonTitle(for: activeControllerGlyphStyle())
        case .x: ControllerButton.x.buttonTitle(for: activeControllerGlyphStyle())
        case .b: ControllerButton.b.buttonTitle(for: activeControllerGlyphStyle())
        case .a: ControllerButton.a.buttonTitle(for: activeControllerGlyphStyle())
        }
    }

    /// Button key in `Gamepad3DCoordinator` for highlighting and slightly zooming in when selected.
    var model3DKey: String? {
        switch self {
        case .lb: "LB"
        case .lt: "LT"
        case .l4: "L4"
        case .rb: "RB"
        case .rt: "RT"
        case .r4: "R4"
        case .l3: "L3"
        case .r3: "R3"
        case .pl: "PL"
        case .pr: "PR"
        case .view: "View"
        case .home: "Home"
        case .menu: "Menu"
        case .square: "Square"
        case .y: "Y"
        case .x: "X"
        case .b: "B"
        case .a: "A"
        }
    }

    /// Applies only individual physical buttons (excluding combos) for Yuzu-style automatic detection.
    static let singlePhysicalButtons: [MappableControllerButton] = [
        .l4, .r4, .pl, .pr, .l3, .r3,
        .lb, .rb, .lt, .rt,
        .a, .b, .x, .y,
        .view, .menu, .home, .square,
    ]
}

nonisolated enum MacroTriggerKey: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case lb, rb, lt, rt, l4, r4, pl, pr, l3, r3
    case a, b, x, y
    case view, menu, home, square
    case dpadUp, dpadDown, dpadLeft, dpadRight

    var id: String { rawValue }

    var label: String {
        switch self {
        case .lb: buttonName(.lb)
        case .rb: buttonName(.rb)
        case .lt: buttonName(.lt)
        case .rt: buttonName(.rt)
        case .l4: "L4"
        case .r4: "R4"
        case .pl: "PL"
        case .pr: "PR"
        case .l3: buttonName(.l3)
        case .r3: buttonName(.r3)
        case .a: buttonName(.a)
        case .b: buttonName(.b)
        case .x: buttonName(.x)
        case .y: buttonName(.y)
        case .view: ControllerButton.view.compactName(for: activeControllerGlyphStyle())
        case .menu: ControllerButton.menu.compactName(for: activeControllerGlyphStyle())
        case .home: buttonName(.home)
        case .square: "Square"
        case .dpadUp: "↑"
        case .dpadDown: "↓"
        case .dpadLeft: "←"
        case .dpadRight: "→"
        }
    }

    var mappableButton: MappableControllerButton? {
        MappableControllerButton(rawValue: rawValue)
    }

    var isDPad: Bool {
        switch self {
        case .dpadUp, .dpadDown, .dpadLeft, .dpadRight: true
        default: false
        }
    }
}

struct ControllerMacro: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: UUID = UUID()
    var keys: [MacroTriggerKey]
    var scopeKey: String = ControllerBindingScope.globalKey
    var action: SystemControlAction
    var requiresHold: Bool = false

    var comboLabel: String {
        keys.map(\.label).joined(separator: " + ")
    }
}

nonisolated enum InfuseTrackComboSlot: String, CaseIterable, Identifiable, Sendable {
    case audioUp
    case audioDown
    case subtitlesLeft
    case subtitlesRight

    var id: String { rawValue }

    var macroID: UUID {
        switch self {
        case .audioUp: UUID(uuidString: "3d7e3f18-8d0d-4c94-8a5d-160f2c5bd601")!
        case .audioDown: UUID(uuidString: "3d7e3f18-8d0d-4c94-8a5d-160f2c5bd602")!
        case .subtitlesLeft: UUID(uuidString: "3d7e3f18-8d0d-4c94-8a5d-160f2c5bd603")!
        case .subtitlesRight: UUID(uuidString: "3d7e3f18-8d0d-4c94-8a5d-160f2c5bd604")!
        }
    }

    var label: String {
        switch self {
        case .audioUp: tr("Next Audio Track", "Siguiente pista de audio")
        case .audioDown: tr("Unassigned", "Acción abajo")
        case .subtitlesLeft: tr("Toggle Subtitles", "Activar / desactivar subtítulos")
        case .subtitlesRight: tr("Next Subtitle Track", "Siguiente pista de subtítulos")
        }
    }

    var defaultKeys: [MacroTriggerKey] {
        switch self {
        case .audioUp: [.rt, .dpadUp]
        case .audioDown: [.rt, .dpadDown]
        case .subtitlesLeft: [.rt, .dpadLeft]
        case .subtitlesRight: [.rt, .dpadRight]
        }
    }

    var defaultAction: SystemControlAction? {
        switch self {
        case .audioUp: .infuseCycleAudio
        case .audioDown: nil
        case .subtitlesLeft: .infuseToggleSubtitles
        case .subtitlesRight: .infuseCycleSubtitles
        }
    }

    var defaultMacro: ControllerMacro {
        ControllerMacro(
            id: macroID,
            keys: defaultKeys,
            scopeKey: ControllerBindingScope.infuseKey,
            action: defaultAction ?? .none
        )
    }

    static let audioSlots: [InfuseTrackComboSlot] = [.audioUp, .audioDown]
    static let subtitleSlots: [InfuseTrackComboSlot] = [.subtitlesLeft, .subtitlesRight]

    static func isSlotMacro(_ macro: ControllerMacro) -> Bool {
        allCases.contains { $0.macroID == macro.id }
    }

    static var defaultMacros: [ControllerMacro] {
        allCases.compactMap { slot in
            guard let action = slot.defaultAction else { return nil }
            var macro = slot.defaultMacro
            macro.action = action
            return macro
        }
    }
}

nonisolated enum SystemControlCategory: String, CaseIterable, Identifiable, Sendable {
    case youtube = "YouTube / VacuumTube"
    case infuse = "Infuse"
    case plex = "Plex HTPC"
    case audio = "Audio"
    case display = "Pantalla"
    case app = "App y menú rápido"
    case media = "Multimedia"
    case system = "Sistema"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .youtube: "YouTube / VacuumTube"
        case .infuse: "Infuse"
        case .plex: "Plex HTPC"
        case .audio: tr("Audio", "Audio")
        case .display: tr("Display", "Pantalla")
        case .app: tr("App & Quick Menu", "App y menú rápido")
        case .media: tr("Media", "Multimedia")
        case .system: tr("System", "Sistema")
        }
    }
}

extension SystemControlCategory {
    /// Shows each app's own category (YouTube / Infuse / Plex HTPC) at the top only when editing its profile.
    static func categories(forScopeKey scopeKey: String) -> [SystemControlCategory] {
        let general: [SystemControlCategory] = [.audio, .display, .app, .media, .system]
        switch scopeKey {
        case ControllerBindingScope.youtubeKey: return [.youtube] + general
        case ControllerBindingScope.infuseKey: return [.infuse] + general
        case ControllerBindingScope.plexHTPCKey: return [.plex] + general
        default: return general
        }
    }
}

nonisolated enum SystemControlAction: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case none
    case youtubePlayPause
    case youtubeToggleCaptions
    case youtubeOpenSearch
    case youtubeSpeedDown
    case youtubeSpeedUp
    case vacuumTubeOpenSettings
    case youtubeCopyVideoURL
    case infusePlayPause
    case infuseBack
    case infuseMouseClick
    case infuseToggleSubtitles
    case infuseCycleSubtitles
    case infuseCycleAudio
    case infuseAdvancedOptions
    case infuseNextVideo
    case infusePreviousVideo
    case infuseNextChapter
    case infusePreviousChapter
    case infusePictureInPicture
    case infuseFloatOnTop
    case infuseToggleMultiSelect
    case infuseSeekForward
    case infuseSeekBackward
    case infuseSpeedUp
    case infuseSpeedDown
    case infuseNormalSpeed
    case infuseVolumeUp
    case infuseVolumeDown
    case infuseMute
    case infuseToggleFullScreen
    case infuseToggleGyroMouse
    case plexPlayPause
    case plexSearch
    case plexInfo
    case plexToggleSubtitles
    case plexCycleSubtitles
    case plexCycleAudio
    case plexStop
    case plexHome
    case plexContextMenu
    case plexPreviousChapter
    case plexNextChapter
    case plexAspectRatio
    case plexMarkWatched
    case volumeUp
    case volumeDown
    case volumeMute
    case cycleAudioOutput
    case brightnessUp
    case brightnessDown
    case toggleFullScreen
    case toggleDisplayMode
    case openQuickMenu
    case openSettings
    case openAppOptions
    case reloadPage
    case focusSlumber
    case returnToHub
    case quitCurrentApp
    case mediaPlayPause
    case mediaNext
    case mediaPrevious
    case switchPalette
    case hideCursor
    case sleepMac

    var id: String { rawValue }

    var category: SystemControlCategory? {
        switch self {
        case .none: nil
        case .youtubePlayPause, .youtubeToggleCaptions, .youtubeOpenSearch, .youtubeSpeedDown, .youtubeSpeedUp, .vacuumTubeOpenSettings, .youtubeCopyVideoURL: .youtube
        case .infusePlayPause, .infuseBack, .infuseMouseClick, .infuseToggleSubtitles, .infuseCycleSubtitles, .infuseCycleAudio, .infuseAdvancedOptions, .infuseNextVideo, .infusePreviousVideo, .infuseNextChapter, .infusePreviousChapter, .infusePictureInPicture, .infuseFloatOnTop, .infuseToggleMultiSelect, .infuseSeekForward, .infuseSeekBackward, .infuseSpeedUp, .infuseSpeedDown, .infuseNormalSpeed, .infuseVolumeUp, .infuseVolumeDown, .infuseMute, .infuseToggleFullScreen, .infuseToggleGyroMouse: .infuse
        case .plexPlayPause, .plexSearch, .plexInfo, .plexToggleSubtitles, .plexCycleSubtitles, .plexCycleAudio, .plexStop, .plexHome, .plexContextMenu, .plexPreviousChapter, .plexNextChapter, .plexAspectRatio, .plexMarkWatched: .plex
        case .volumeUp, .volumeDown, .volumeMute, .cycleAudioOutput: .audio
        case .brightnessUp, .brightnessDown, .toggleFullScreen, .toggleDisplayMode: .display
        case .openQuickMenu, .openSettings, .openAppOptions, .reloadPage, .focusSlumber, .returnToHub, .quitCurrentApp: .app
        case .mediaPlayPause, .mediaNext, .mediaPrevious: .media
        case .switchPalette, .hideCursor, .sleepMac: .system
        }
    }

    var displayName: String {
        switch self {
        case .none: tr("Unassigned", "Sin asignar")
        case .youtubePlayPause: tr("Play / Pause (YouTube)", "Play / Pausa (YouTube)")
        case .youtubeToggleCaptions: tr("Toggle Captions (CC)", "Activar / desactivar subtítulos (CC)")
        case .youtubeOpenSearch: tr("Open Search", "Abrir búsqueda")
        case .youtubeSpeedDown: tr("Decrease Speed (−0.25×)", "Bajar velocidad (−0,25×)")
        case .youtubeSpeedUp: tr("Increase Speed (+0.25×)", "Subir velocidad (+0,25×)")
        case .vacuumTubeOpenSettings: tr("Open VacuumTube Settings", "Abrir ajustes propios de VacuumTube")
        case .youtubeCopyVideoURL: tr("Copy Video URL", "Copiar URL del vídeo")
        case .infusePlayPause: tr("Play / Pause (Infuse)", "Play / Pausa (Infuse)")
        case .infuseBack: tr("Back / Stop (Infuse)", "Atrás / Detener (Infuse)")
        case .infuseMouseClick: tr("Left Click (Infuse)", "Clic izquierdo (Infuse)")
        case .infuseToggleSubtitles: tr("Toggle Subtitles", "Activar / desactivar subtítulos")
        case .infuseCycleSubtitles: tr("Next Subtitle Track", "Siguiente pista de subtítulos")
        case .infuseCycleAudio: tr("Next Audio Track", "Siguiente pista de audio")
        case .infuseAdvancedOptions: tr("Advanced Options (Audio, Subtitles, Video)", "Opciones avanzadas (audio, subtítulos, vídeo)")
        case .infuseNextVideo: tr("Next Video / Episode", "Siguiente vídeo / episodio")
        case .infusePreviousVideo: tr("Previous Video / Episode", "Vídeo / episodio anterior")
        case .infuseNextChapter: tr("Next Chapter", "Siguiente capítulo")
        case .infusePreviousChapter: tr("Previous Chapter", "Capítulo anterior")
        case .infusePictureInPicture: tr("Picture in Picture (PiP)", "Imagen en imagen (PiP)")
        case .infuseFloatOnTop: tr("Keep Infuse on Top", "Mantener siempre visible (Infuse)")
        case .infuseToggleMultiSelect: tr("Toggle Multi-Select (Infuse)", "Alternar selección múltiple (Infuse)")
        case .infuseSeekForward: tr("Seek Forward 10 Seconds", "Avanzar 10 segundos")
        case .infuseSeekBackward: tr("Seek Back 10 Seconds", "Retroceder 10 segundos")
        case .infuseSpeedUp: tr("Increase Playback Speed", "Aumentar velocidad")
        case .infuseSpeedDown: tr("Decrease Playback Speed", "Reducir velocidad")
        case .infuseNormalSpeed: tr("Normal Playback Speed", "Velocidad normal")
        case .infuseVolumeUp: tr("Volume Up (Infuse)", "Subir volumen (Infuse)")
        case .infuseVolumeDown: tr("Volume Down (Infuse)", "Bajar volumen (Infuse)")
        case .infuseMute: tr("Mute Audio (Infuse)", "Silenciar audio (Infuse)")
        case .infuseToggleFullScreen: tr("Toggle Full Screen (Infuse)", "Alternar pantalla completa (Infuse)")
        case .infuseToggleGyroMouse: tr("Toggle Gyroscope Mouse (Infuse)", "Alternar ratón giroscópico (Infuse)")
        case .plexPlayPause: tr("Play / Pause (Plex)", "Play / Pausa (Plex)")
        case .plexSearch: tr("Open Plex Search", "Abrir búsqueda de Plex")
        case .plexInfo: tr("Show Information", "Mostrar información")
        case .plexToggleSubtitles: tr("Toggle Subtitles", "Activar / desactivar subtítulos")
        case .plexCycleSubtitles: tr("Next Subtitle Track", "Siguiente pista de subtítulos")
        case .plexCycleAudio: tr("Next Audio Track", "Siguiente pista de audio")
        case .plexStop: tr("Stop Playback", "Detener reproducción")
        case .plexHome: tr("Go to Plex Home", "Ir al inicio de Plex")
        case .plexContextMenu: tr("Open Item Context Menu", "Menú contextual del elemento")
        case .plexPreviousChapter: tr("Previous Chapter", "Capítulo anterior")
        case .plexNextChapter: tr("Next Chapter", "Siguiente capítulo")
        case .plexAspectRatio: tr("Change Aspect Ratio", "Cambiar relación de aspecto")
        case .plexMarkWatched: tr("Toggle Watched Status", "Marcar como visto / no visto")
        case .volumeUp: tr("Volume Up", "Subir volumen")
        case .volumeDown: tr("Volume Down", "Bajar volumen")
        case .volumeMute: tr("Mute Audio", "Mutear sonido")
        case .cycleAudioOutput: tr("Choose Audio Output (List)", "Elegir salida de audio (lista)")
        case .brightnessUp: tr("Brightness Up", "Subir brillo")
        case .brightnessDown: tr("Brightness Down", "Bajar brillo")
        case .toggleFullScreen: tr("Toggle App Full Screen", "Pantalla completa de la app")
        case .toggleDisplayMode: tr("Toggle MacBook / TV Mode", "Alternar modo MacBook / TV")
        case .openQuickMenu: tr("Open Quick Menu (Quit / Reload / Audio)", "Abrir menú rápido (salir / recargar / audio)")
        case .openSettings: tr("Open Settings (Hub)", "Abrir Ajustes (en el Hub)")
        case .openAppOptions: tr("Open Focused App Options (Hub)", "Opciones de la app enfocada (en el Hub)")
        case .reloadPage: tr("Reload Page", "Recargar página")
        case .focusSlumber: tr("Bring Slumber to Front", "Enfocar Slumber (traer al frente)")
        case .returnToHub: tr("Return to Hub (Keep App Open)", "Volver al Hub (sin cerrar app)")
        case .quitCurrentApp: tr("Quickly Quit Current App", "Cerrar aplicación rápidamente")
        case .mediaPlayPause: tr("Play / Pause", "Play / Pausa")
        case .mediaNext: tr("Next Track / Video", "Siguiente pista / vídeo")
        case .mediaPrevious: tr("Previous Track / Video", "Pista / vídeo anterior")
        case .switchPalette: tr("Change Color Theme", "Cambiar paleta de color")
        case .hideCursor: tr("Hide Cursor", "Ocultar ratón")
        case .sleepMac: tr("Put Mac to Sleep", "Poner Mac en reposo")
        }
    }

    var shortLabel: String {
        switch self {
        case .none: "—"
        case .youtubePlayPause: tr("Play / Pause", "Play / Pausa")
        case .youtubeToggleCaptions: tr("Captions", "Subtítulos")
        case .youtubeOpenSearch: tr("Search", "Buscar")
        case .youtubeSpeedDown: tr("Speed −", "Velocidad −")
        case .youtubeSpeedUp: tr("Speed +", "Velocidad +")
        case .vacuumTubeOpenSettings: tr("VT Settings", "Ajustes VT")
        case .youtubeCopyVideoURL: tr("Copy URL", "Copiar URL")
        case .infusePlayPause, .plexPlayPause: tr("Play / Pause", "Play / Pausa")
        case .infuseBack: tr("Back / Esc", "Atrás / Esc")
        case .infuseMouseClick: tr("Click", "Clic")
        case .infuseToggleSubtitles, .plexToggleSubtitles: tr("Subtitles", "Subtítulos")
        case .infuseCycleSubtitles, .plexCycleSubtitles: tr("Subtitle Track", "Pista subt.")
        case .infuseCycleAudio, .plexCycleAudio: tr("Audio Track", "Pista audio")
        case .infuseAdvancedOptions: tr("Advanced Options", "Opc. avanzadas")
        case .infuseNextVideo: tr("Next Video", "Siguiente vídeo")
        case .infusePreviousVideo: tr("Previous Video", "Vídeo anterior")
        case .infuseNextChapter, .plexNextChapter: tr("Next Chapter", "Cap. siguiente")
        case .infusePreviousChapter, .plexPreviousChapter: tr("Previous Chapter", "Cap. anterior")
        case .infusePictureInPicture: "PiP"
        case .infuseFloatOnTop: tr("Keep on Top", "Flotar encima")
        case .infuseToggleMultiSelect: tr("Multi-Select", "Multiselección")
        case .infuseSeekForward: tr("Forward 10 s", "Avanzar 10 s")
        case .infuseSeekBackward: tr("Back 10 s", "Retroceder 10 s")
        case .infuseSpeedUp: tr("Speed +", "Velocidad +")
        case .infuseSpeedDown: tr("Speed −", "Velocidad −")
        case .infuseNormalSpeed: tr("Speed 1×", "Velocidad 1×")
        case .infuseVolumeUp: tr("Volume +", "Volumen +")
        case .infuseVolumeDown: tr("Volume −", "Volumen −")
        case .infuseMute: tr("Mute", "Silenciar")
        case .infuseToggleFullScreen: tr("Full Screen", "Pant. completa")
        case .infuseToggleGyroMouse: tr("Gyroscope Mouse", "Ratón giroscópico")
        case .plexSearch: tr("Search", "Buscar")
        case .plexInfo: "Info"
        case .plexStop: tr("Stop", "Detener")
        case .plexHome: tr("Plex Home", "Inicio Plex")
        case .plexContextMenu: tr("Context Menu", "Menú contextual")
        case .plexAspectRatio: tr("Aspect Ratio", "Aspecto")
        case .plexMarkWatched: tr("Watched / Unwatched", "Visto / no visto")
        case .volumeUp: tr("Volume +", "Volumen +")
        case .volumeDown: tr("Volume −", "Volumen −")
        case .volumeMute: tr("Mute", "Mutear")
        case .cycleAudioOutput: tr("Audio Output", "Audio (lista)")
        case .brightnessUp: tr("Brightness +", "Brillo +")
        case .brightnessDown: tr("Brightness −", "Brillo −")
        case .toggleFullScreen: tr("Full Screen", "Pant. completa")
        case .toggleDisplayMode: "MacBook / TV"
        case .openQuickMenu: tr("Quick Menu", "Menú rápido")
        case .openSettings: tr("Settings", "Ajustes")
        case .openAppOptions: tr("App Options", "Opciones app")
        case .reloadPage: tr("Reload", "Recargar")
        case .focusSlumber: tr("Focus Slumber", "Enfocar Slumber")
        case .returnToHub: tr("Back to Hub", "Volver al Hub")
        case .quitCurrentApp: tr("Quit App", "Cerrar app")
        case .mediaPlayPause: tr("Play / Pause", "Play / Pausa")
        case .mediaNext: tr("Next", "Siguiente")
        case .mediaPrevious: tr("Previous", "Anterior")
        case .switchPalette: tr("Theme", "Paleta")
        case .hideCursor: tr("Hide Cursor", "Ocultar ratón")
        case .sleepMac: tr("Sleep Mac", "Reposo Mac")
        }
    }

    var systemImage: String {
        switch self {
        case .none: "minus.circle"
        case .youtubePlayPause: "playpause.circle.fill"
        case .youtubeToggleCaptions: "captions.bubble.fill"
        case .youtubeOpenSearch: "magnifyingglass"
        case .youtubeSpeedDown: "tortoise.fill"
        case .youtubeSpeedUp: "hare.fill"
        case .vacuumTubeOpenSettings: "slider.horizontal.3"
        case .youtubeCopyVideoURL: "link"
        case .infusePlayPause, .plexPlayPause: "playpause.circle.fill"
        case .infuseBack: "arrow.uturn.backward"
        case .infuseMouseClick: "cursorarrow.click"
        case .infuseToggleSubtitles, .plexToggleSubtitles: "captions.bubble.fill"
        case .infuseCycleSubtitles, .plexCycleSubtitles: "text.bubble.fill"
        case .infuseCycleAudio, .plexCycleAudio: "waveform.circle.fill"
        case .infuseAdvancedOptions: "slider.horizontal.3"
        case .infuseNextVideo: "forward.end.fill"
        case .infusePreviousVideo: "backward.end.fill"
        case .infuseNextChapter, .plexNextChapter: "forward.frame.fill"
        case .infusePreviousChapter, .plexPreviousChapter: "backward.frame.fill"
        case .infusePictureInPicture: "pip.fill"
        case .infuseFloatOnTop: "macwindow.on.rectangle"
        case .infuseToggleMultiSelect: "checklist"
        case .infuseSeekForward: "goforward.10"
        case .infuseSeekBackward: "gobackward.10"
        case .infuseSpeedUp: "hare.fill"
        case .infuseSpeedDown: "tortoise.fill"
        case .infuseNormalSpeed: "1.circle.fill"
        case .infuseVolumeUp: "speaker.wave.3.fill"
        case .infuseVolumeDown: "speaker.wave.1.fill"
        case .infuseMute: "speaker.slash.fill"
        case .infuseToggleFullScreen: "arrow.up.left.and.arrow.down.right"
        case .infuseToggleGyroMouse: "gyroscope"
        case .plexSearch: "magnifyingglass"
        case .plexInfo: "info.circle.fill"
        case .plexStop: "stop.circle.fill"
        case .plexHome: "house.fill"
        case .plexContextMenu: "ellipsis.circle.fill"
        case .plexAspectRatio: "aspectratio.fill"
        case .plexMarkWatched: "checkmark.circle.fill"
        case .volumeUp: "speaker.wave.3.fill"
        case .volumeDown: "speaker.wave.1.fill"
        case .volumeMute: "speaker.slash.fill"
        case .cycleAudioOutput: "hifispeaker.2.fill"
        case .brightnessUp: "sun.max.fill"
        case .brightnessDown: "sun.min.fill"
        case .toggleFullScreen: "arrow.up.left.and.arrow.down.right"
        case .toggleDisplayMode: "display"
        case .openQuickMenu: "line.3.horizontal.circle.fill"
        case .openSettings: "gearshape.fill"
        case .openAppOptions: "ellipsis.circle.fill"
        case .reloadPage: "arrow.clockwise"
        case .focusSlumber: "macwindow.on.rectangle"
        case .returnToHub: "moon.stars.fill"
        case .quitCurrentApp: "xmark.circle.fill"
        case .mediaPlayPause: "playpause.fill"
        case .mediaNext: "forward.fill"
        case .mediaPrevious: "backward.fill"
        case .switchPalette: "paintpalette.fill"
        case .hideCursor: "cursorarrow.slash"
        case .sleepMac: "powersleep"
        }
    }

    /// Allows holding the button to continuously increase/decrease the value.
    var supportsHoldRepeat: Bool {
        switch self {
        case .volumeUp, .volumeDown, .brightnessUp, .brightnessDown, .infuseVolumeUp, .infuseVolumeDown: true
        default: false
        }
    }

    /// Volume/brightness actions that remain active while the Quick Menu is open.
    var isQuickLevelControl: Bool {
        switch self {
        case .volumeUp, .volumeDown, .volumeMute, .brightnessUp, .brightnessDown: true
        default: false
        }
    }

    /// Actions that only make sense inside Slumber menus (they must not take X/Y/View from YouTube or Infuse).
    var isSlumberMenuOnly: Bool {
        switch self {
        case .openSettings, .openAppOptions, .switchPalette, .toggleDisplayMode: true
        default: false
        }
    }

    /// App scope in which this action makes sense (`nil` = available in any scope).
    /// Prevents, for example, an Infuse shortcut from triggering inside YouTube or Plex HTPC.
    var requiredScopeKey: String? {
        switch category {
        case .youtube: ControllerBindingScope.youtubeKey
        case .infuse: ControllerBindingScope.infuseKey
        case .plex: ControllerBindingScope.plexHTPCKey
        default: nil
        }
    }

    /// `true` if the action can run in the specified scope.
    func isAvailable(inScopeKey scopeKey: String) -> Bool {
        guard let required = requiredScopeKey else { return true }
        return required == scopeKey
    }

    static func actions(in category: SystemControlCategory) -> [SystemControlAction] {
        allCases.filter { $0.category == category }
    }
}

struct ControllerBindingScope: Identifiable, Equatable, Hashable, Sendable {
    nonisolated static let globalKey = "global"
    nonisolated static let youtubeKey = "app.youtube"
    nonisolated static let infuseKey = "com.firecore.infuse"
    nonisolated static let plexHTPCKey = "tv.plex.htpc"

    let key: String
    let displayName: String
    let systemImage: String

    var id: String { key }
    var isGlobal: Bool { key == Self.globalKey }

    static func allScopes(customApps: [CustomHubApp]) -> [ControllerBindingScope] {
        var list: [ControllerBindingScope] = [
            ControllerBindingScope(key: globalKey, displayName: tr("Hub (Global)", "Hub (global)"), systemImage: "globe"),
            ControllerBindingScope(key: youtubeKey, displayName: "YouTube TV", systemImage: "play.rectangle.fill"),
            ControllerBindingScope(key: infuseKey, displayName: "Infuse", systemImage: "film.fill"),
            ControllerBindingScope(key: plexHTPCKey, displayName: "Plex HTPC", systemImage: "tv.fill"),
        ]
        for app in customApps {
            let key = app.bundleIdentifier ?? "custom.\(app.id)"
            list.append(ControllerBindingScope(key: key, displayName: app.name, systemImage: "app.fill"))
        }
        return list
    }

    /// Determines the active scope key from Slumber's path and the macOS foreground app.
    static func activeScopeKey(isInYouTubeTV: Bool, frontmostBundleID: String?) -> String {
        if isInYouTubeTV {
            return youtubeKey
        }
        guard let bundleID = frontmostBundleID,
              bundleID != Bundle.main.bundleIdentifier else {
            return globalKey
        }
        if bundleID.lowercased().contains("vacuumtube") {
            return youtubeKey
        }
        if bundleID == infuseKey {
            return infuseKey
        }
        if bundleID == plexHTPCKey {
            return plexHTPCKey
        }
        return bundleID
    }
}

struct ControllerProfile: Identifiable, Codable, Equatable, Sendable {
    static let currentBindingsVersion = 8

    let id: String
    var modelName: String
    var deadzone: StickDeadzonePreset
    var rescueCursorSpeed: RescueCursorSpeedPreset
    var repeatIntervalMs: Int
    var notes: String
    var bindingsVersion: Int
    /// Global assignments (default for all apps).
    var buttonBindings: [String: SystemControlAction]
    /// Per-app overrides (`scopeKey` -> `button.rawValue` -> `action`).
    var perAppBindings: [String: [String: SystemControlAction]]
    /// Custom macros / combos created by the user (2–3 simultaneous buttons).
    var customMacros: [ControllerMacro]
    /// The physical controller these settings belong to. Without it they are the ones of a model: each new controller of that model
    /// starts with a copy.
    var device: ControllerDevice?

    /// The name the user gave the controller, or its model's.
    var displayName: String {
        guard let device else { return modelName }
        return device.customName ?? (device.number > 1 ? "\(modelName) (\(device.number))" : modelName)
    }

    init(
        id: String,
        modelName: String,
        deadzone: StickDeadzonePreset,
        rescueCursorSpeed: RescueCursorSpeedPreset,
        repeatIntervalMs: Int,
        notes: String,
        bindingsVersion: Int = ControllerProfile.currentBindingsVersion,
        buttonBindings: [String: SystemControlAction]? = nil,
        perAppBindings: [String: [String: SystemControlAction]] = [:],
        customMacros: [ControllerMacro] = [],
        device: ControllerDevice? = nil
    ) {
        self.id = id
        self.modelName = modelName
        self.deadzone = deadzone
        self.rescueCursorSpeed = rescueCursorSpeed
        self.repeatIntervalMs = repeatIntervalMs
        self.notes = notes
        self.bindingsVersion = bindingsVersion
        self.buttonBindings = buttonBindings ?? Self.defaultBindings(for: modelName)
        self.perAppBindings = perAppBindings
        self.customMacros = customMacros
        self.device = device
    }

    /// The same settings for another controller.
    func copy(id: String, modelName: String, device: ControllerDevice?) -> ControllerProfile {
        ControllerProfile(
            id: id,
            modelName: modelName,
            deadzone: deadzone,
            rescueCursorSpeed: rescueCursorSpeed,
            repeatIntervalMs: repeatIntervalMs,
            notes: notes,
            buttonBindings: buttonBindings,
            perAppBindings: perAppBindings,
            customMacros: customMacros,
            device: device
        )
    }

    func hasSameSettings(as other: ControllerProfile) -> Bool {
        var other = other.copy(id: id, modelName: modelName, device: device)
        other.notes = notes
        return self == other
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        let decodedModel = try container.decode(String.self, forKey: .modelName)
        self.modelName = decodedModel
        self.deadzone = try container.decode(StickDeadzonePreset.self, forKey: .deadzone)
        self.rescueCursorSpeed = try container.decode(RescueCursorSpeedPreset.self, forKey: .rescueCursorSpeed)
        self.repeatIntervalMs = try container.decode(Int.self, forKey: .repeatIntervalMs)
        self.notes = try container.decode(String.self, forKey: .notes)
        let decodedVersion = try container.decodeIfPresent(Int.self, forKey: .bindingsVersion) ?? 1
        var loaded = try container.decodeIfPresent([String: SystemControlAction].self, forKey: .buttonBindings)
            ?? Self.defaultBindings(for: decodedModel)

        // Fill in recent global assignments without overwriting customizations, and remove old hard-coded combos.
        if decodedVersion < 6 {
            let defaults = Self.defaultBindings(for: decodedModel)
            for (key, value) in defaults where loaded[key] == nil {
                loaded[key] = value
            }
            for legacyKey in ["comboViewUp", "comboViewDown", "comboViewLeft", "comboViewRight"] {
                loaded.removeValue(forKey: legacyKey)
            }
        }

        // v7: Quick Menu moved to View and App Options to Menu. Only profiles still on the old pair are swapped.
        let viewKey = MappableControllerButton.view.rawValue
        let menuKey = MappableControllerButton.menu.rawValue
        if decodedVersion < 7, loaded[viewKey] == .openAppOptions, loaded[menuKey] == .openQuickMenu {
            loaded[viewKey] = .openQuickMenu
            loaded[menuKey] = .openAppOptions
        }

        // v8: R3 toggles full screen and Home returns to the Hub (they replace the View + Y and View + Menu combos).
        if decodedVersion < 8 {
            let r3Key = MappableControllerButton.r3.rawValue
            let homeKey = MappableControllerButton.home.rawValue
            if loaded[r3Key] == nil { loaded[r3Key] = .toggleFullScreen }
            if loaded[homeKey] == .focusSlumber { loaded[homeKey] = .returnToHub }
        }

        self.bindingsVersion = Self.currentBindingsVersion
        self.buttonBindings = loaded
        var loadedPerApp = try container.decodeIfPresent([String: [String: SystemControlAction]].self, forKey: .perAppBindings)
            ?? [:]
        // v5/v6 migration: fill in per-app defaults without overwriting previous customizations.
        if decodedVersion < 6 {
            for (scopeKey, defaults) in Self.defaultPerAppBindings() {
                var existing = loadedPerApp[scopeKey] ?? [:]
                for (buttonKey, action) in defaults where existing[buttonKey] == nil {
                    existing[buttonKey] = action
                }
                loadedPerApp[scopeKey] = existing
            }
        }
        self.perAppBindings = loadedPerApp
        var loadedMacros = try container.decodeIfPresent([ControllerMacro].self, forKey: .customMacros) ?? []
        // v6 migration: add Infuse track combos only if they do not already exist in the profile.
        if decodedVersion < 6 {
            let existingMacroIDs = Set(loadedMacros.map(\.id))
            loadedMacros.append(contentsOf: InfuseTrackComboSlot.defaultMacros.filter { !existingMacroIDs.contains($0.id) })
        }
        self.customMacros = loadedMacros
        self.device = try container.decodeIfPresent(ControllerDevice.self, forKey: .device)
    }

    func action(for button: MappableControllerButton, scopeKey: String = ControllerBindingScope.globalKey) -> SystemControlAction {
        resolvedAction(for: button, scopeKey: scopeKey).action
    }

    func resolvedAction(for button: MappableControllerButton, scopeKey: String) -> (action: SystemControlAction, isInherited: Bool) {
        if scopeKey != ControllerBindingScope.globalKey,
           let overrides = perAppBindings[scopeKey],
           let explicit = overrides[button.rawValue] {
            return (explicit, false)
        }
        let globalAction = buttonBindings[button.rawValue] ?? .none
        return (globalAction, scopeKey != ControllerBindingScope.globalKey)
    }

    func effectiveBindings(forScopeKey scopeKey: String) -> [String: SystemControlAction] {
        var result = buttonBindings
        if scopeKey != ControllerBindingScope.globalKey, let overrides = perAppBindings[scopeKey] {
            for (buttonKey, action) in overrides {
                if action == .none {
                    result.removeValue(forKey: buttonKey)
                } else {
                    result[buttonKey] = action
                }
            }
        }
        return result
    }

    func activeMacros(forScopeKey scopeKey: String) -> [ControllerMacro] {
        let appSpecific = customMacros.filter { $0.scopeKey == scopeKey && scopeKey != ControllerBindingScope.globalKey }
        let global = customMacros.filter { $0.scopeKey == ControllerBindingScope.globalKey }
        return appSpecific + global
    }

    static func defaultBindings(for modelName: String) -> [String: SystemControlAction] {
        let normalized = Self.normalizeID(modelName)
        var map: [String: SystemControlAction] = [
            // Slumber default shortcuts, visible and editable in the editor
            MappableControllerButton.home.rawValue: .returnToHub,
            MappableControllerButton.y.rawValue: .openSettings,
            MappableControllerButton.x.rawValue: .switchPalette,
            MappableControllerButton.view.rawValue: .openQuickMenu,
            MappableControllerButton.menu.rawValue: .openAppOptions,
            MappableControllerButton.l3.rawValue: .quitCurrentApp,
            MappableControllerButton.r3.rawValue: .toggleFullScreen,
        ]
        if normalized.contains("8bitdo") || normalized.contains("ultimate") || normalized.contains("pro-2") || normalized.contains("pro-3") {
            map[MappableControllerButton.l4.rawValue] = .volumeDown
            map[MappableControllerButton.r4.rawValue] = .volumeUp
            map[MappableControllerButton.pl.rawValue] = .brightnessDown
            map[MappableControllerButton.pr.rawValue] = .brightnessUp
        }
        return map
    }

    static func defaultPerAppBindings() -> [String: [String: SystemControlAction]] {
        [
            ControllerBindingScope.youtubeKey: [
                MappableControllerButton.x.rawValue: .youtubePlayPause,
                MappableControllerButton.y.rawValue: .youtubeOpenSearch,
                MappableControllerButton.square.rawValue: .youtubeToggleCaptions,
            ],
            // Infuse: official Infuse keyboard shortcuts for macOS (Firecore).
            ControllerBindingScope.infuseKey: [
                MappableControllerButton.x.rawValue: .infusePlayPause,
                MappableControllerButton.y.rawValue: .infuseAdvancedOptions,
                MappableControllerButton.square.rawValue: .infuseToggleSubtitles,
                MappableControllerButton.b.rawValue: .infuseBack,
                MappableControllerButton.r3.rawValue: .infuseMouseClick,
            ],
            // Plex HTPC: same layout as its native Xbox map (X = play, Y = search).
            ControllerBindingScope.plexHTPCKey: [
                MappableControllerButton.x.rawValue: .plexPlayPause,
                MappableControllerButton.y.rawValue: .plexSearch,
                MappableControllerButton.square.rawValue: .plexToggleSubtitles,
            ],
        ]
    }

    static func defaultTemplate(for modelName: String) -> ControllerProfile {
        let normalized = Self.normalizeID(modelName)
        let is8BitDo = normalized.contains("8bitdo") || normalized.contains("ultimate")
        return ControllerProfile(
            id: normalized,
            modelName: modelName,
            deadzone: .balanced,
            rescueCursorSpeed: .normal,
            repeatIntervalMs: 145,
            notes: is8BitDo
                ? tr("8BitDo Ultimate 2 template · L4/R4 Volume · PL/PR Brightness · View without delay", "Plantilla 8BitDo Ultimate 2 · L4/R4 Volumen · PL/PR Brillo · View sin delay")
                : tr("Automatic profile created for \(modelName)", "Perfil automático creado para \(modelName)"),
            buttonBindings: Self.defaultBindings(for: modelName),
            perAppBindings: Self.defaultPerAppBindings(),
            customMacros: InfuseTrackComboSlot.defaultMacros
        )
    }

    static let fallbackProfile = ControllerProfile(
        id: "generic-default",
        modelName: "Perfil general",
        deadzone: .balanced,
        rescueCursorSpeed: .normal,
        repeatIntervalMs: 145,
        notes: tr("Base profile used when no specific controller is connected", "Perfil base aplicado cuando no hay un mando específico conectado"),
        perAppBindings: ControllerProfile.defaultPerAppBindings(),
        customMacros: InfuseTrackComboSlot.defaultMacros
    )

    static func normalizeID(_ name: String) -> String {
        let lowered = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = lowered.map { ch -> Character in
            ch.isLetter || ch.isNumber ? ch : "-"
        }
        let collapsed = String(allowed)
            .split(separator: "-")
            .joined(separator: "-")
        return collapsed.isEmpty ? "generic-default" : collapsed
    }
}

struct SlumberCloudConfigDocument: Codable, Sendable {
    var schemaVersion: Int = 5
    var exportedByAppVersion: String? = nil
    var updatedAt: Date
    var selectedPalette: String
    var animatedBackdropsEnabled: Bool? = nil
    var hubItemOrder: [String]? = nil
    var pinnedHubItemIDs: [String]? = nil
    var hiddenHubItemIDs: [String]? = nil
    var launchInFullScreen: Bool
    var displayModePreference: String
    var captureHomeButton: Bool
    var steamHomeButtonBehavior: String? = nil
    var notificationsEnabled: Bool? = nil
    var infuseGyroMouseEnabled: Bool? = nil
    var youtubeEnginePreference: String? = nil
    var isIntegratedYouTubeInstalled: Bool? = nil
    var spontrolHubIcon: String? = nil
    var updateCheckFrequency: String? = nil
    var controllerLayout: String? = nil
    var packageInstallDirectoryPath: String? = nil
    var youtubeAdBlockerEnabled: Bool
    var activeProfileID: String? = nil
    var customApps: [CustomHubApp]
    var controllerProfiles: [ControllerProfile]
    var customCovers: [String: HubCoverBackupRecord]? = nil
    /// `nil` in backups from before the 3D models had colors.
    var controllerModelColors: [String: String]? = nil

    init(
        schemaVersion: Int = 5,
        exportedByAppVersion: String? = nil,
        updatedAt: Date,
        selectedPalette: String,
        animatedBackdropsEnabled: Bool? = nil,
        hubItemOrder: [String]? = nil,
        pinnedHubItemIDs: [String]? = nil,
        hiddenHubItemIDs: [String]? = nil,
        launchInFullScreen: Bool,
        displayModePreference: String,
        captureHomeButton: Bool,
        steamHomeButtonBehavior: String? = nil,
        notificationsEnabled: Bool? = nil,
        infuseGyroMouseEnabled: Bool? = nil,
        youtubeEnginePreference: String? = nil,
        isIntegratedYouTubeInstalled: Bool? = nil,
        spontrolHubIcon: String? = nil,
        updateCheckFrequency: String? = nil,
        controllerLayout: String? = nil,
        packageInstallDirectoryPath: String? = nil,
        youtubeAdBlockerEnabled: Bool,
        activeProfileID: String? = nil,
        customApps: [CustomHubApp],
        controllerProfiles: [ControllerProfile],
        customCovers: [String: HubCoverBackupRecord]? = nil,
        controllerModelColors: [String: String]? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.exportedByAppVersion = exportedByAppVersion
        self.updatedAt = updatedAt
        self.selectedPalette = selectedPalette
        self.animatedBackdropsEnabled = animatedBackdropsEnabled
        self.hubItemOrder = hubItemOrder
        self.pinnedHubItemIDs = pinnedHubItemIDs
        self.hiddenHubItemIDs = hiddenHubItemIDs
        self.launchInFullScreen = launchInFullScreen
        self.displayModePreference = displayModePreference
        self.captureHomeButton = captureHomeButton
        self.steamHomeButtonBehavior = steamHomeButtonBehavior
        self.notificationsEnabled = notificationsEnabled
        self.infuseGyroMouseEnabled = infuseGyroMouseEnabled
        self.youtubeEnginePreference = youtubeEnginePreference
        self.isIntegratedYouTubeInstalled = isIntegratedYouTubeInstalled
        self.spontrolHubIcon = spontrolHubIcon
        self.updateCheckFrequency = updateCheckFrequency
        self.controllerLayout = controllerLayout
        self.packageInstallDirectoryPath = packageInstallDirectoryPath
        self.youtubeAdBlockerEnabled = youtubeAdBlockerEnabled
        self.activeProfileID = activeProfileID
        self.customApps = customApps
        self.controllerProfiles = controllerProfiles
        self.customCovers = customCovers
        self.controllerModelColors = controllerModelColors
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.exportedByAppVersion = try c.decodeIfPresent(String.self, forKey: .exportedByAppVersion)
        self.updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        self.selectedPalette = try c.decodeIfPresent(String.self, forKey: .selectedPalette) ?? SlumberPalette.macosGraphite.rawValue
        self.animatedBackdropsEnabled = try c.decodeIfPresent(Bool.self, forKey: .animatedBackdropsEnabled)
        self.hubItemOrder = try c.decodeIfPresent([String].self, forKey: .hubItemOrder)
        self.pinnedHubItemIDs = try c.decodeIfPresent([String].self, forKey: .pinnedHubItemIDs)
        self.hiddenHubItemIDs = try c.decodeIfPresent([String].self, forKey: .hiddenHubItemIDs)
        self.launchInFullScreen = try c.decodeIfPresent(Bool.self, forKey: .launchInFullScreen) ?? true
        self.displayModePreference = try c.decodeIfPresent(String.self, forKey: .displayModePreference) ?? DisplayModePreference.automatic.rawValue
        self.captureHomeButton = try c.decodeIfPresent(Bool.self, forKey: .captureHomeButton) ?? true
        self.steamHomeButtonBehavior = try c.decodeIfPresent(String.self, forKey: .steamHomeButtonBehavior)
        self.notificationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .notificationsEnabled)
        self.infuseGyroMouseEnabled = try c.decodeIfPresent(Bool.self, forKey: .infuseGyroMouseEnabled)
        self.youtubeEnginePreference = try c.decodeIfPresent(String.self, forKey: .youtubeEnginePreference)
        self.isIntegratedYouTubeInstalled = try c.decodeIfPresent(Bool.self, forKey: .isIntegratedYouTubeInstalled)
        self.spontrolHubIcon = try c.decodeIfPresent(String.self, forKey: .spontrolHubIcon)
        self.updateCheckFrequency = try c.decodeIfPresent(String.self, forKey: .updateCheckFrequency)
        self.controllerLayout = try c.decodeIfPresent(String.self, forKey: .controllerLayout)
        self.packageInstallDirectoryPath = try c.decodeIfPresent(String.self, forKey: .packageInstallDirectoryPath)
        self.youtubeAdBlockerEnabled = try c.decodeIfPresent(Bool.self, forKey: .youtubeAdBlockerEnabled) ?? true
        self.activeProfileID = try c.decodeIfPresent(String.self, forKey: .activeProfileID)
        self.customApps = try c.decodeIfPresent([CustomHubApp].self, forKey: .customApps) ?? []
        self.controllerProfiles = try c.decodeIfPresent([ControllerProfile].self, forKey: .controllerProfiles) ?? []
        self.customCovers = try c.decodeIfPresent([String: HubCoverBackupRecord].self, forKey: .customCovers)
        self.controllerModelColors = try c.decodeIfPresent([String: String].self, forKey: .controllerModelColors)
    }
}

@MainActor
@Observable
final class ControllerProfileStore {
    /// Settings per controller model, from before each controller had its own. They are read once and never changed.
    private static let modelProfilesKey = "slumber.controllerProfiles.v1"
    private static let profilesKey = "slumber.controllerProfiles.v2"

    /// The settings of each controller, and the ones of each model that new controllers start with (`device` is `nil`).
    private(set) var profiles: [ControllerProfile] = []
    /// The controller in use, or the last one if none is connected.
    private(set) var activeProfileID: String = ControllerProfile.fallbackProfile.id
    /// The controller chosen in the editor.
    var editedProfileID: String?
    @ObservationIgnored var onProfileChanged: ((ControllerProfile) -> Void)?
    /// A new controller could be a saved one of the same model connected in another way.
    @ObservationIgnored var onPossibleDuplicate: ((ControllerProfile) -> Void)?
    /// The connected controllers may have other settings after importing a backup.
    @ObservationIgnored var onProfilesImported: (() -> Void)?

    var activeProfile: ControllerProfile {
        profile(activeProfileID) ?? profiles.first ?? ControllerProfile.fallbackProfile
    }

    var editedProfile: ControllerProfile {
        editedProfileID.flatMap(profile) ?? activeProfile
    }

    init() {
        loadProfiles()
    }

    func profile(_ id: String) -> ControllerProfile? {
        profiles.first { $0.id == id }
    }

    /// Every controller Slumber knows, connected or not.
    var savedControllers: [ControllerProfile] {
        profiles.filter { $0.device != nil }
    }

    // MARK: - Settings of each controller

    /// The controller in use changed. With `nil` (none connected) the last one stays.
    func activate(_ profileID: String?) {
        if let profileID, activeProfileID != profileID { activeProfileID = profileID }
    }

    /// The settings of each connected controller, in the same order. One never seen before starts with the settings of its model.
    func resolveProfiles(for identities: [ControllerIdentity]) -> [ControllerProfile] {
        let before = profiles
        var ids = identities.map { identity in
            identity.recognition == .pending ? nil : ownerIndex(of: identity.id).map { profiles[$0].id }
        }
        for (index, identity) in identities.enumerated() where !ControllerIdentity.isPermanent(identity.id) {
            // It connects like a saved one that is already connected in another way, so it is a different controller.
            guard let id = ids[index], ids.filter({ $0 == id }).count > 1, let owner = ownerIndex(of: identity.id) else { continue }
            profiles[owner].device?.temporaryID = nil
            ids[index] = nil
        }
        for (index, identity) in identities.enumerated() where identity.recognition != .pending {
            let connected = Set(ids.compactMap { $0 })
            if let owner = ownerIndex(of: identity.id) {
                update(at: owner, with: identity)
            } else {
                ids[index] = adoptSavedController(for: identity, connected: connected) ?? addController(identity, connected: connected)
            }
        }
        if profiles != before { saveProfiles() }
        return zip(identities, ids).map { identity, id in id.flatMap(profile) ?? startingProfile(for: identity.names) }
    }

    private func ownerIndex(of id: String) -> Int? {
        profiles.firstIndex { $0.device?.ids.contains(id) == true }
    }

    private func update(at index: Int, with identity: ControllerIdentity) {
        guard var device = profiles[index].device else { return }
        (device.brand, device.model, device.buttons) = (identity.brand, identity.model, identity.buttons)
        if profiles[index].device != device { profiles[index].device = device }
    }

    /// A controller without a permanent ID changed USB ports: it is the saved one of its model, if there is only one it can be.
    private func adoptSavedController(for identity: ControllerIdentity, connected: Set<String>) -> String? {
        let isPermanent = ControllerIdentity.isPermanent(identity.id)
        let candidates = profiles.indices.filter { index in
            guard let device = profiles[index].device, !connected.contains(profiles[index].id) else { return false }
            return device.brand == identity.brand && device.model == identity.model
                && device.temporaryID != nil && !(isPermanent && device.hasPermanentID)
        }
        guard candidates.count == 1 else { return nil }
        if !isPermanent { profiles[candidates[0]].device?.temporaryID = nil }
        profiles[candidates[0]].device?.ids.append(identity.id)
        update(at: candidates[0], with: identity)
        return profiles[candidates[0]].id
    }

    private func addController(_ identity: ControllerIdentity, connected: Set<String>) -> String {
        let name = identity.names[0]
        let added = startingProfile(for: identity.names).copy(
            id: UUID().uuidString,
            modelName: name,
            device: ControllerDevice(
                ids: [identity.id],
                number: nextNumber(for: name),
                brand: identity.brand,
                model: identity.model,
                buttons: identity.buttons
            )
        )
        let hasSavedTwin = profiles.contains {
            $0.device?.brand == identity.brand && $0.device?.model == identity.model && !connected.contains($0.id)
        }
        profiles.append(added)
        if hasSavedTwin { onPossibleDuplicate?(added) }
        return added.id
    }

    /// The settings of its model, or the default ones.
    private func startingProfile(for names: [String]) -> ControllerProfile {
        let models = names.compactMap { name in
            profiles.first { $0.device == nil && $0.id == ControllerProfile.normalizeID(name) }
        }
        return models.first { !$0.hasSameSettings(as: .defaultTemplate(for: $0.modelName)) }
            ?? models.first
            ?? .defaultTemplate(for: names[0])
    }

    /// 1, or 2, 3… when there are already others with the same name.
    private func nextNumber(for modelName: String) -> Int {
        let used = profiles.filter { $0.modelName == modelName && $0.device?.customName == nil }.compactMap(\.device?.number)
        return (1...).first { !used.contains($0) } ?? 1
    }

    /// An empty name goes back to its model's.
    func rename(_ profileID: String, to name: String) {
        guard let index = profiles.firstIndex(where: { $0.id == profileID }), var device = profiles[index].device else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name != device.customName ?? "" else { return }
        if name.isEmpty { device.number = nextNumber(for: profiles[index].modelName) }
        device.customName = name.isEmpty ? nil : name
        profiles[index].device = device
        saveProfiles()
    }

    /// The user says which saved controller a connected one is. `nil`: it is a new one.
    func assign(_ identity: ControllerIdentity, to profileID: String?) {
        guard let current = ownerIndex(of: identity.id), profiles[current].id != profileID else { return }
        profiles[current].device?.ids.removeAll { $0 == identity.id }

        let target = profiles.firstIndex { $0.id == profileID && $0.device != nil }
        if let target {
            if !ControllerIdentity.isPermanent(identity.id) {
                // Two controllers without a permanent ID were plugged in the other way round.
                let port = profiles[target].device?.temporaryID
                profiles[target].device?.temporaryID = nil
                profiles[current].device?.temporaryID = port
            }
            profiles[target].device?.ids.append(identity.id)
            update(at: target, with: identity)
        }
        // The other one was only created to connect this controller. If it was never changed, it is not needed.
        let previous = profiles[current]
        if previous.device?.customName == nil, previous.hasSameSettings(as: startingProfile(for: [previous.modelName])) {
            profiles.remove(at: current)
        }
        if target == nil { _ = addController(identity, connected: Set(profiles.map(\.id))) }
        saveProfiles()
    }

    func cycleDeadzone() {
        updateEditedProfile { profile in
            profile.deadzone = profile.deadzone.next
        }
    }

    func cycleRescueCursorSpeed() {
        updateEditedProfile { profile in
            profile.rescueCursorSpeed = profile.rescueCursorSpeed.next
        }
    }

    func setBinding(
        _ action: SystemControlAction,
        for button: MappableControllerButton,
        scopeKey: String
    ) {
        updateEditedProfile { profile in
            if scopeKey == ControllerBindingScope.globalKey {
                if action == .none {
                    profile.buttonBindings.removeValue(forKey: button.rawValue)
                } else {
                    profile.buttonBindings[button.rawValue] = action
                }
            } else {
                var overrides = profile.perAppBindings[scopeKey] ?? [:]
                overrides[button.rawValue] = action
                profile.perAppBindings[scopeKey] = overrides
            }
        }
    }

    func clearOverride(for button: MappableControllerButton, scopeKey: String) {
        guard scopeKey != ControllerBindingScope.globalKey else { return }
        updateEditedProfile { profile in
            guard var overrides = profile.perAppBindings[scopeKey] else { return }
            overrides.removeValue(forKey: button.rawValue)
            if overrides.isEmpty {
                profile.perAppBindings.removeValue(forKey: scopeKey)
            } else {
                profile.perAppBindings[scopeKey] = overrides
            }
        }
    }

    func addOrUpdateMacro(_ macro: ControllerMacro) {
        guard !macro.keys.isEmpty, macro.action != .none else { return }
        updateEditedProfile { profile in
            if let idx = profile.customMacros.firstIndex(where: { $0.id == macro.id }) {
                profile.customMacros[idx] = macro
            } else {
                profile.customMacros.append(macro)
            }
        }
    }

    func removeMacro(id: UUID) {
        updateEditedProfile { profile in
            profile.customMacros.removeAll { $0.id == id }
        }
    }

    func resetBindings(forScopeKey scopeKey: String) {
        updateEditedProfile { profile in
            if scopeKey == ControllerBindingScope.globalKey {
                profile.buttonBindings = ControllerProfile.defaultBindings(for: profile.modelName)
                profile.customMacros.removeAll { $0.scopeKey == ControllerBindingScope.globalKey }
            } else {
                if let defaults = ControllerProfile.defaultPerAppBindings()[scopeKey] {
                    profile.perAppBindings[scopeKey] = defaults
                } else {
                    profile.perAppBindings.removeValue(forKey: scopeKey)
                }
                profile.customMacros.removeAll { $0.scopeKey == scopeKey }
                if scopeKey == ControllerBindingScope.infuseKey {
                    profile.customMacros.append(contentsOf: InfuseTrackComboSlot.defaultMacros)
                }
            }
        }
    }

    /// Copies the settings of a controller to another one.
    func apply(_ plan: ControllerCopyPlan) {
        guard let index = profiles.firstIndex(where: { $0.id == plan.result.id }) else { return }
        profiles[index] = plan.result
        saveProfiles()
        onProfileChanged?(profiles[index])
    }

    private func updateEditedProfile(_ mutate: (inout ControllerProfile) -> Void) {
        let id = editedProfile.id
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        mutate(&profiles[index])
        saveProfiles()
        onProfileChanged?(profiles[index])
    }

    // MARK: - JSON Export / Import

    func exportJSONWithSavePanel(
        settings: AppSettingsStore,
        customApps: [CustomHubApp]
    ) -> String? {
        let panel = NSSavePanel()
        panel.title = tr("Export Slumber Settings and Profiles", "Exportar configuración y perfiles de Slumber")
        panel.nameFieldStringValue = "slumber-config.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let destination = panel.url else { return nil }
        do {
            let data = try encodeDocument(settings: settings, customApps: customApps)
            try data.write(to: destination, options: .atomic)
            return tr("JSON backup exported to \(destination.lastPathComponent)", "Backup JSON exportado en \(destination.lastPathComponent)")
        } catch {
            return tr("Could not export JSON: \(error.localizedDescription)", "Error exportando JSON: \(error.localizedDescription)")
        }
    }

    func importJSONWithOpenPanel(
        into settings: AppSettingsStore,
        packageManager: PackageManagerService
    ) -> String? {
        let panel = NSOpenPanel()
        panel.title = tr("Import Slumber Settings and Profiles", "Importar configuración y perfiles de Slumber")
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        guard panel.runModal() == .OK, let source = panel.url else { return nil }
        return importDocument(from: source, into: settings, packageManager: packageManager)
    }

    // MARK: - Private Persistence

    private func encodeDocument(
        settings: AppSettingsStore,
        customApps: [CustomHubApp]
    ) throws -> Data {
        let exportedCovers = HubCoverStore.shared.exportBackup()
        let doc = SlumberCloudConfigDocument(
            schemaVersion: 5,
            exportedByAppVersion: PackageManagerService.currentAppVersionIdentifier,
            updatedAt: Date(),
            selectedPalette: settings.selectedPalette.rawValue,
            animatedBackdropsEnabled: settings.animatedBackdropsEnabled,
            hubItemOrder: settings.hubItemOrder.isEmpty ? nil : settings.hubItemOrder,
            pinnedHubItemIDs: settings.pinnedHubItemIDs.isEmpty ? nil : settings.pinnedHubItemIDs,
            hiddenHubItemIDs: settings.hiddenHubItemIDs,
            launchInFullScreen: settings.launchInFullScreen,
            displayModePreference: settings.displayModePreference.rawValue,
            captureHomeButton: settings.captureHomeButton,
            steamHomeButtonBehavior: settings.steamHomeButtonBehavior.rawValue,
            notificationsEnabled: settings.notificationsEnabled,
            infuseGyroMouseEnabled: settings.infuseGyroMouseEnabled,
            youtubeEnginePreference: settings.youtubeEnginePreference?.rawValue,
            isIntegratedYouTubeInstalled: settings.isIntegratedYouTubeInstalled,
            spontrolHubIcon: settings.spontrolHubIcon.rawValue,
            updateCheckFrequency: settings.updateCheckFrequency.rawValue,
            controllerLayout: settings.controllerLayout.rawValue,
            packageInstallDirectoryPath: settings.customPackageInstallDirectoryPath,
            youtubeAdBlockerEnabled: settings.youtubeAdBlockerEnabled,
            activeProfileID: activeProfileID,
            customApps: customApps,
            controllerProfiles: profiles,
            customCovers: exportedCovers.isEmpty ? nil : exportedCovers,
            controllerModelColors: ControllerModelStore.shared.colorIDs
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(doc)
    }

    private func importDocument(
        from url: URL,
        into settings: AppSettingsStore,
        packageManager: PackageManagerService
    ) -> String {
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let doc = try decoder.decode(SlumberCloudConfigDocument.self, from: data)

            if let palette = SlumberPalette(savedID: doc.selectedPalette) {
                settings.selectedPalette = palette
            }
            if let animated = doc.animatedBackdropsEnabled {
                settings.animatedBackdropsEnabled = animated
            }
            if let order = doc.hubItemOrder {
                settings.hubItemOrder = order
            }
            if let pinned = doc.pinnedHubItemIDs {
                settings.pinnedHubItemIDs = pinned
            }
            if let hidden = doc.hiddenHubItemIDs {
                settings.hiddenHubItemIDs = hidden
            }
            settings.launchInFullScreen = doc.launchInFullScreen
            if let mode = DisplayModePreference(rawValue: doc.displayModePreference) {
                settings.displayModePreference = mode
            }
            settings.captureHomeButton = doc.captureHomeButton
            if let raw = doc.steamHomeButtonBehavior, let behavior = SteamHomeButtonBehavior(rawValue: raw) {
                settings.steamHomeButtonBehavior = behavior
            }
            if let enabled = doc.notificationsEnabled {
                settings.notificationsEnabled = enabled
            }
            if let enabled = doc.infuseGyroMouseEnabled {
                settings.infuseGyroMouseEnabled = enabled
            }
            if let rawEngine = doc.youtubeEnginePreference {
                settings.youtubeEnginePreference = YouTubeEnginePreference(rawValue: rawEngine)
            } else if doc.schemaVersion >= 2 {
                settings.youtubeEnginePreference = nil
            }
            if let integratedInstalled = doc.isIntegratedYouTubeInstalled {
                settings.isIntegratedYouTubeInstalled = integratedInstalled
                packageManager.setIntegratedYouTubeInstalled(integratedInstalled)
            } else if settings.youtubeEnginePreference == .integrated {
                settings.isIntegratedYouTubeInstalled = true
                packageManager.setIntegratedYouTubeInstalled(true)
            }
            settings.youtubeAdBlockerEnabled = doc.youtubeAdBlockerEnabled
            if let hubIcon = doc.spontrolHubIcon.flatMap(SpontrolHubIcon.init(rawValue:)) {
                settings.spontrolHubIcon = hubIcon
            }
            if let frequency = doc.updateCheckFrequency.flatMap(UpdateCheckFrequency.init(rawValue:)) {
                settings.updateCheckFrequency = frequency
            }
            if let layout = doc.controllerLayout.flatMap(ControllerLayoutPreference.init(rawValue:)) {
                settings.controllerLayout = layout
            }
            if let installDir = doc.packageInstallDirectoryPath {
                settings.customPackageInstallDirectoryPath = installDir
                packageManager.customInstallDirectoryPath = settings.customPackageInstallDirectoryPath
            }

            if let colors = doc.controllerModelColors { ControllerModelStore.shared.importColors(colors) }

            importProfiles(doc.controllerProfiles, schemaVersion: doc.schemaVersion)

            let customResult = packageManager.replaceCustomApps(doc.customApps)
            let importedCoversCount = doc.customCovers.map { HubCoverStore.shared.importBackup($0) } ?? 0
            let skippedNote = customResult.skippedMissing > 0
                ? tr(" (\(customResult.skippedMissing) custom app(s) not installed on this Mac)", " (\(customResult.skippedMissing) app(s) propia(s) no instalada(s) en este Mac)")
                : ""
            let coversNote = importedCoversCount > 0 ? tr(", \(importedCoversCount) cover(s)", ", \(importedCoversCount) carátula(s)") : ""
            return tr("Imported \(doc.controllerProfiles.count) profile(s), all settings, \(customResult.imported) app(s)\(coversNote)\(skippedNote)", "Importados \(doc.controllerProfiles.count) perfil(es), todos los ajustes, \(customResult.imported) app(s)\(coversNote)\(skippedNote)")
        } catch {
            return tr("Could not import JSON: \(error.localizedDescription)", "No se pudo importar el JSON: \(error.localizedDescription)")
        }
    }

    /// Controllers that are not in the backup stay as they are.
    func importProfiles(_ imported: [ControllerProfile], schemaVersion: Int) {
        guard !imported.isEmpty else { return }
        for profile in imported {
            let ids = Set(profile.device?.ids ?? [])
            profiles.removeAll { $0.id == profile.id || !ids.isDisjoint(with: $0.device?.ids ?? []) }
            var profile = profile
            if let device = profile.device, device.customName == nil,
               profiles.contains(where: { $0.displayName == profile.displayName && $0.device != nil }) {
                profile.device?.number = nextNumber(for: profile.modelName)
            }
            profiles.append(profile)
        }
        // Backups from before version 5 only have settings per model: they are for every controller of that model.
        if schemaVersion < 5 {
            for index in profiles.indices {
                guard let device = profiles[index].device,
                      let model = imported.first(where: { $0.id == ControllerProfile.normalizeID(profiles[index].modelName) }) else { continue }
                profiles[index] = model.copy(id: profiles[index].id, modelName: profiles[index].modelName, device: device)
            }
        }
        if profile(activeProfileID) == nil { activateLastController() }
        saveProfiles()
        onProfilesImported?()
    }

    private func activateLastController() {
        activeProfileID = (profiles.last { $0.device != nil } ?? profiles[0]).id
    }

    private func loadProfiles() {
        let saved = Self.savedProfiles(Self.profilesKey)
        // The first launch starts with a template, and the first one with settings per controller, with the ones per model.
        profiles = saved ?? Self.savedProfiles(Self.modelProfilesKey) ?? [.defaultTemplate(for: "8BitDo Ultimate 2")]
        activateLastController()
        if saved == nil { saveProfiles() }
    }

    private static func savedProfiles(_ key: String) -> [ControllerProfile]? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([ControllerProfile].self, from: data),
              !decoded.isEmpty else { return nil }
        return decoded
    }

    private func saveProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: Self.profilesKey)
        }
    }
}
