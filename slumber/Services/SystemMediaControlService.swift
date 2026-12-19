import AppKit
import CoreGraphics
import Darwin
import Foundation
import IOKit.hidsystem
import Observation

/// Lightweight bridge to `DisplayServices.framework` (used by macOS on Apple Silicon) to read
/// and adjust the actual brightness of the built-in display or compatible Apple displays. If the active display
/// does not support software control (e.g. an HDMI TV without DDC), returns `nil` rather than inventing a percentage.
nonisolated private final class DisplayServicesBridge: @unchecked Sendable {
    typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    typealias CanChangeFn = @convention(c) (CGDirectDisplayID) -> Bool

    private let handle: UnsafeMutableRawPointer?
    let getBrightness: GetBrightnessFn?
    let setBrightness: SetBrightnessFn?
    let canChangeBrightness: CanChangeFn?

    init() {
        let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
        self.handle = h
        guard let h else {
            self.getBrightness = nil
            self.setBrightness = nil
            self.canChangeBrightness = nil
            return
        }
        self.getBrightness = dlsym(h, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetBrightnessFn.self) }
        self.setBrightness = dlsym(h, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: SetBrightnessFn.self) }
        self.canChangeBrightness = dlsym(h, "DisplayServicesCanChangeBrightness").map { unsafeBitCast($0, to: CanChangeFn.self) }
    }

    deinit {
        if let handle {
            dlclose(handle)
        }
    }
}

/// Dispatches native macOS media/hardware keys (volume, brightness, mute,
/// play/pause, next, and previous) using `NSEvent.otherEvent(.systemDefined, subtype: 8)`
/// with the actual `systemUptime` timestamp, and exposes the active display's actual brightness to the Quick Menu.
@MainActor
@Observable
final class SystemMediaControlService {
    var currentBrightness: Float?
    var canControlBrightness: Bool = false

    var brightnessPercent: Int? {
        currentBrightness.map { Int(($0 * 100).rounded()) }
    }

    @ObservationIgnored private static let displayServices = DisplayServicesBridge()
    @ObservationIgnored private var lastDisplayID: CGDirectDisplayID = CGMainDisplayID()

    init() {
        refreshBrightness()
    }

    func refreshBrightness(for displayID: CGDirectDisplayID? = nil) {
        let targetID = displayID ?? preferredDisplayID()
        lastDisplayID = targetID

        let bridge = Self.displayServices
        guard let canChange = bridge.canChangeBrightness,
              let getter = bridge.getBrightness,
              canChange(targetID) else {
            currentBrightness = nil
            canControlBrightness = false
            return
        }

        var value: Float = -1
        if getter(targetID, &value) == 0, value.isFinite, value >= 0 {
            currentBrightness = max(0, min(1, value))
            canControlBrightness = (bridge.setBrightness != nil)
        } else {
            currentBrightness = nil
            canControlBrightness = false
        }
    }

    func setBrightness(_ value: Float, for displayID: CGDirectDisplayID? = nil) {
        let targetID = displayID ?? lastDisplayID
        let clamped = max(0, min(1, value))
        if let setter = Self.displayServices.setBrightness,
           setter(targetID, clamped) == 0 {
            currentBrightness = clamped
        }
        refreshBrightness(for: targetID)
    }

    func adjustBrightness(by delta: Float, for displayID: CGDirectDisplayID? = nil) {
        let targetID = displayID ?? lastDisplayID
        refreshBrightness(for: targetID)
        if let current = currentBrightness, canControlBrightness {
            setBrightness(current + delta, for: targetID)
            return
        }
        postSystemKey(Int32(delta >= 0 ? NX_KEYTYPE_BRIGHTNESS_UP : NX_KEYTYPE_BRIGHTNESS_DOWN))
        scheduleBrightnessRefresh(for: targetID)
    }

    func performMediaAction(_ action: SystemControlAction) {
        switch action {
        case .volumeUp:
            postSystemKey(Int32(NX_KEYTYPE_SOUND_UP))
        case .volumeDown:
            postSystemKey(Int32(NX_KEYTYPE_SOUND_DOWN))
        case .volumeMute:
            postSystemKey(Int32(NX_KEYTYPE_MUTE))
        case .brightnessUp:
            postSystemKey(Int32(NX_KEYTYPE_BRIGHTNESS_UP))
            scheduleBrightnessRefresh(for: lastDisplayID)
        case .brightnessDown:
            postSystemKey(Int32(NX_KEYTYPE_BRIGHTNESS_DOWN))
            scheduleBrightnessRefresh(for: lastDisplayID)
        case .mediaPlayPause:
            postSystemKey(Int32(NX_KEYTYPE_PLAY))
        case .mediaNext:
            postSystemKey(Int32(NX_KEYTYPE_NEXT))
        case .mediaPrevious:
            postSystemKey(Int32(NX_KEYTYPE_PREVIOUS))
        case .sleepMac:
            putMacToSleep()
        case .none, .youtubePlayPause, .youtubeToggleCaptions, .youtubeOpenSearch, .youtubeSpeedDown, .youtubeSpeedUp, .vacuumTubeOpenSettings, .youtubeCopyVideoURL,
             .infusePlayPause, .infuseBack, .infuseMouseClick, .infuseToggleSubtitles, .infuseCycleSubtitles, .infuseCycleAudio, .infuseAdvancedOptions, .infuseNextVideo, .infusePreviousVideo, .infuseNextChapter, .infusePreviousChapter, .infusePictureInPicture, .infuseFloatOnTop, .infuseToggleMultiSelect, .infuseSeekForward, .infuseSeekBackward, .infuseSpeedUp, .infuseSpeedDown, .infuseNormalSpeed, .infuseVolumeUp, .infuseVolumeDown, .infuseMute, .infuseToggleFullScreen, .infuseToggleGyroMouse,
             .plexPlayPause, .plexSearch, .plexInfo, .plexToggleSubtitles, .plexCycleSubtitles, .plexCycleAudio, .plexStop, .plexHome, .plexContextMenu, .plexPreviousChapter, .plexNextChapter, .plexAspectRatio, .plexMarkWatched,
             .toggleFullScreen, .focusSlumber, .returnToHub, .openQuickMenu, .openSettings, .openAppOptions, .reloadPage, .quitCurrentApp, .cycleAudioOutput, .switchPalette, .toggleDisplayMode, .hideCursor:
            break
        }
    }

    private func preferredDisplayID() -> CGDirectDisplayID {
        if let screen = NSScreen.main,
           let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return CGDirectDisplayID(number.uint32Value)
        }
        return CGMainDisplayID()
    }

    private func scheduleBrightnessRefresh(for displayID: CGDirectDisplayID) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(70))
            self?.refreshBrightness(for: displayID)
        }
    }

    private func putMacToSleep() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        task.arguments = ["sleepnow"]
        try? task.run()
    }

    private func postSystemKey(_ keyCode: Int32) {
        let timestamp = ProcessInfo.processInfo.systemUptime
        let downData1 = Int((keyCode << 16) | (0xA << 8))
        let upData1 = Int((keyCode << 16) | (0xB << 8))

        let keyDown = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: 0xA00),
            timestamp: timestamp,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: downData1,
            data2: -1
        )

        let keyUp = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: 0xB00),
            timestamp: timestamp,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: upData1,
            data2: -1
        )

        keyDown?.cgEvent?.post(tap: .cghidEventTap)
        keyUp?.cgEvent?.post(tap: .cghidEventTap)
    }
}
