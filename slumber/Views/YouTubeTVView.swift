import AppKit
import Observation
import SwiftUI
import WebKit

enum YouTubeOverlayOption: Int, CaseIterable, Equatable, Sendable {
    case returnToHub = 0
    case reload = 1
    case resume = 2

    var title: String {
        switch self {
        case .returnToHub: tr("Back to Hub", "Volver al Hub")
        case .reload: tr("Reload", "Recargar")
        case .resume: tr("Resume", "Continuar")
        }
    }

    var systemImage: String {
        switch self {
        case .returnToHub: "square.grid.2x2.fill"
        case .reload: "arrow.clockwise"
        case .resume: "play.fill"
        }
    }
}

@MainActor
@Observable
final class YouTubeTVController: NSObject, WKNavigationDelegate, WKUIDelegate {
    // Omit env_forceFullAnimation to avoid heavy blurs and reduce WebKit workload.
    static let leanbackURL = URL(string: "https://www.youtube.com/tv")!
    static let tvUserAgent = "Mozilla/5.0 (PlayStation 5/SmartTV) AppleWebKit/605.1.15 (KHTML, like Gecko)"

    private static let adBlockRuleIdentifier = "com.alvarowadpersonalteam.slumber.youtube-adblock.v1"

    private static let adBlockRulesJSON = """
    [
      {
        "trigger": { "url-filter": ".*doubleclick\\\\.net/.*" },
        "action": { "type": "block" }
      },
      {
        "trigger": { "url-filter": ".*googlesyndication\\\\.com/.*" },
        "action": { "type": "block" }
      },
      {
        "trigger": { "url-filter": ".*googleadservices\\\\.com/.*" },
        "action": { "type": "block" }
      },
      {
        "trigger": { "url-filter": ".*youtube\\\\.com/(pagead|ptracking|api/stats/ads|get_midroll_info).*" },
        "action": { "type": "block" }
      },
      {
        "trigger": { "url-filter": ".*googlevideo\\\\.com/videoplayback.*[&?]ctier=L.*" },
        "action": { "type": "block" }
      }
    ]
    """

    private static let adSkipUserScriptSource = """
    (function() {
        if (window.__slumberAdSkipperInstalled) return;
        window.__slumberAdSkipperInstalled = true;

        setInterval(function() {
            const player = document.querySelector('.html5-video-player.ad-showing, .html5-video-player.ad-interrupting');
            if (!player) return;

            const video = document.querySelector('video');
            if (video) {
                video.muted = true;
                if (Number.isFinite(video.duration) && video.duration > 0) {
                    video.currentTime = video.duration;
                }
            }

            const skipBtn = document.querySelector(
                '.ytp-ad-skip-button, .ytp-ad-skip-button-modern, .ytp-skip-ad-button, [class*="skip-ad"]'
            );
            if (skipBtn && typeof skipBtn.click === 'function') {
                skipBtn.click();
            }
        }, 900);
    })();
    """

    /// Keeps YouTube TV 100% edge to edge without black bars and upgrades low-res thumbnails to hq720.jpg.
    private static let fullBleedAndThumbnailScript = """
        (function() {
            let style = document.getElementById('slumber-yt-fullbleed');
            if (!style) {
                style = document.createElement('style');
                style.id = 'slumber-yt-fullbleed';
                (document.head || document.documentElement).appendChild(style);
            }
            style.textContent = `
                html, body {
                    margin: 0 !important;
                    padding: 0 !important;
                    width: 100vw !important;
                    height: 100vh !important;
                    overflow: hidden !important;
                    background: #0f0f0f !important;
                }
            `;

            if (!window.__slumberGamepadGuardInstalled && navigator && typeof navigator.getGamepads === 'function') {
                window.__slumberGamepadGuardInstalled = true;
                window.__slumberQuickMenuOpen = false;
                const origGetGamepads = navigator.getGamepads.bind(navigator);
                navigator.getGamepads = function() {
                    if (window.__slumberQuickMenuOpen) { return []; }
                    return origGetGamepads();
                };
            }

            if (window.__slumberThumbUpgraderInstalled) return;
            window.__slumberThumbUpgraderInstalled = true;

            const lowResPattern = /\\/vi(_webp)?\\/([^\\/]+)\\/(mqdefault|hqdefault|default|0)\\.(jpg|webp)(\\?.*)?$/i;

            function upgradeThumbnails() {
                const imgs = document.querySelectorAll('img[src*="ytimg.com"]');
                for (let i = 0; i < imgs.length; i++) {
                    const img = imgs[i];
                    if (img.dataset.slumberUpgraded) continue;
                    const src = img.getAttribute('src');
                    if (!src || !lowResPattern.test(src)) continue;
                    const upgraded = src.replace(lowResPattern, '/vi$1/$2/hq720.$4$5');
                    img.dataset.slumberUpgraded = '1';
                    img.dataset.slumberOrigSrc = src;
                    img.addEventListener('error', function() {
                        if (img.dataset.slumberOrigSrc && img.src !== img.dataset.slumberOrigSrc) {
                            img.src = img.dataset.slumberOrigSrc;
                        }
                    }, { once: true });
                    img.src = upgraded;
                }

                const styled = document.querySelectorAll('[style*="ytimg.com"]');
                for (let i = 0; i < styled.length; i++) {
                    const el = styled[i];
                    if (el.dataset.slumberBgUpgraded) continue;
                    const bg = el.style.backgroundImage;
                    if (!bg || !lowResPattern.test(bg)) continue;
                    el.dataset.slumberBgUpgraded = '1';
                    el.style.backgroundImage = bg.replace(lowResPattern, '/vi$1/$2/hq720.$4$5');
                }
            }

            let scheduled = false;
            const observer = new MutationObserver(function() {
                if (scheduled) return;
                scheduled = true;
                setTimeout(function() {
                    scheduled = false;
                    upgradeThumbnails();
                }, 260);
            });

            function startObserver() {
                upgradeThumbnails();
                if (document.body) {
                    observer.observe(document.body, { childList: true, subtree: true, attributes: true, attributeFilter: ['src', 'style'] });
                }
            }

            if (document.readyState === 'loading') {
                document.addEventListener('DOMContentLoaded', startObserver, { once: true });
            } else {
                startObserver();
            }
        })();
        """

    var isLoading: Bool = true
    var hasFinishedFirstLoad: Bool = false
    var errorMessage: String?

    @ObservationIgnored weak var webView: WKWebView?

    func configureScriptsAndBlocking(on webView: WKWebView, adBlockerEnabled: Bool) {
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        controller.removeAllContentRuleLists()

        let baseScript = WKUserScript(
            source: Self.fullBleedAndThumbnailScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        controller.addUserScript(baseScript)

        guard adBlockerEnabled else { return }

        let skipScript = WKUserScript(
            source: Self.adSkipUserScriptSource,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false
        )
        controller.addUserScript(skipScript)

        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: Self.adBlockRuleIdentifier,
            encodedContentRuleList: Self.adBlockRulesJSON
        ) { [weak webView] ruleList, _ in
            guard let ruleList, let webView else { return }
            Task { @MainActor in
                webView.configuration.userContentController.add(ruleList)
            }
        }
    }

    func loadHome() {
        errorMessage = nil
        isLoading = true
        hasFinishedFirstLoad = false
        let request = URLRequest(url: Self.leanbackURL)
        webView?.load(request)
    }

    func reload() {
        errorMessage = nil
        isLoading = true
        if webView?.url != nil {
            webView?.reload()
        } else {
            loadHome()
        }
    }

    func focusWebView() {
        guard let webView, let window = webView.window else { return }
        window.makeFirstResponder(webView)
    }

    /// Blocks `navigator.getGamepads()` and keyboard focus inside the WKWebView while the Quick Menu is open.
    func setQuickMenuOpen(_ open: Bool, restoreFocus: Bool = false) {
        let flag = open ? "true" : "false"
        webView?.evaluateJavaScript("window.__slumberQuickMenuOpen = \(flag);", completionHandler: nil)
        if open {
            if let webView, let window = webView.window,
               let responder = window.firstResponder as? NSView,
               responder.isDescendant(of: webView) || responder === webView {
                window.makeFirstResponder(nil)
            }
        } else if restoreFocus {
            focusWebView()
        }
    }

    func performYouTubeAction(_ action: SystemControlAction, onToast: ((String) -> Void)? = nil) {
        switch action {
        case .youtubePlayPause:
            togglePlayPause()
        case .youtubeToggleCaptions:
            dispatchKey(key: "c", code: "KeyC", keyCode: 67)
        case .youtubeOpenSearch:
            dispatchKey(key: "s", code: "KeyS", keyCode: 83)
        case .youtubeSpeedDown:
            adjustPlaybackRate(by: -0.25) { rate in
                onToast?(tr("Speed: \(Self.formatPlaybackRate(rate))×", "Velocidad: \(Self.formatPlaybackRate(rate))×"))
            }
        case .youtubeSpeedUp:
            adjustPlaybackRate(by: 0.25) { rate in
                onToast?(tr("Speed: \(Self.formatPlaybackRate(rate))×", "Velocidad: \(Self.formatPlaybackRate(rate))×"))
            }
        case .youtubeCopyVideoURL:
            copyCurrentURL { url in
                onToast?(
                    url != nil
                        ? tr("Video URL copied", "URL del vídeo copiada")
                        : tr("No active video to copy", "No hay ningún vídeo activo para copiar")
                )
            }
        case .vacuumTubeOpenSettings:
            onToast?(tr("Built-in settings are only available in VacuumTube", "Los ajustes propios solo están disponibles en VacuumTube"))
        default:
            break
        }
    }

    private func adjustPlaybackRate(by delta: Double, onComplete: ((Double) -> Void)? = nil) {
        let js = """
        (function() {
            const video = document.querySelector('video');
            if (!video) return null;
            const next = Math.max(0.25, Math.min(2.0, Math.round((video.playbackRate + (\(delta))) * 100) / 100));
            video.playbackRate = next;
            return next;
        })();
        """
        webView?.evaluateJavaScript(js) { result, _ in
            guard let rate = result as? Double else { return }
            Task { @MainActor in
                onComplete?(rate)
            }
        }
    }

    private func copyCurrentURL(onComplete: ((String?) -> Void)? = nil) {
        let js = """
        (function() {
            const base = window.yt && window.yt.player && window.yt.player.utils && window.yt.player.utils.videoElement_ && window.yt.player.utils.videoElement_.baseURI;
            const href = base || window.location.href || '';
            if (href.includes('/watch?v=')) {
                const id = href.split('/watch?v=')[1].slice(0, 11);
                if (id) return 'https://youtu.be/' + id;
            }
            return href.startsWith('http') ? href : null;
        })();
        """
        webView?.evaluateJavaScript(js) { result, _ in
            let copied = result as? String
            Task { @MainActor in
                if let copied {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(copied, forType: .string)
                }
                onComplete?(copied)
            }
        }
    }

    private static func formatPlaybackRate(_ rate: Double) -> String {
        let rounded = (rate * 100).rounded() / 100
        return String(format: "%g", rounded).replacingOccurrences(of: ".", with: ",")
    }

    func handleGamepadAction(_ action: GamepadAction) {
        switch action {
        case .up:
            dispatchKey(key: "ArrowUp", code: "ArrowUp", keyCode: 38)
        case .down:
            dispatchKey(key: "ArrowDown", code: "ArrowDown", keyCode: 40)
        case .left:
            dispatchKey(key: "ArrowLeft", code: "ArrowLeft", keyCode: 37)
        case .right:
            dispatchKey(key: "ArrowRight", code: "ArrowRight", keyCode: 39)
        case .confirm:
            dispatchKey(key: "Enter", code: "Enter", keyCode: 13)
        case .back:
            dispatchKey(key: "Escape", code: "Escape", keyCode: 27)
        case .secondary:
            togglePlayPause()
        case .leftShoulder, .l4:
            seekVideo(by: -10)
        case .rightShoulder, .r4:
            seekVideo(by: 10)
        case .tertiary:
            dispatchKey(key: "s", code: "KeyS", keyCode: 83)
        case .leftTrigger, .rightTrigger, .menu, .options, .share, .home, .profile, .pl, .pr, .rightStickClick:
            break
        }
    }

    func dispatchKey(key: String, code: String, keyCode: Int) {
        let escapedKey = key
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        let js = """
        (function() {
            const target = document.activeElement || document.body || document;
            ['keydown', 'keyup'].forEach(function(type) {
                const ev = new KeyboardEvent(type, {
                    key: '\(escapedKey)',
                    code: '\(code)',
                    keyCode: \(keyCode),
                    which: \(keyCode),
                    bubbles: true,
                    cancelable: true,
                    composed: true
                });
                if (ev.keyCode !== \(keyCode)) {
                    Object.defineProperty(ev, 'keyCode', { get: () => \(keyCode) });
                }
                if (ev.which !== \(keyCode)) {
                    Object.defineProperty(ev, 'which', { get: () => \(keyCode) });
                }
                target.dispatchEvent(ev);
            });
        })();
        """
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    private func togglePlayPause() {
        let js = """
        (function() {
            const video = document.querySelector('video');
            if (video && video.readyState >= 2) {
                if (video.paused) { video.play(); } else { video.pause(); }
                return;
            }
            const target = document.activeElement || document.body || document;
            ['keydown', 'keyup'].forEach(function(type) {
                const ev = new KeyboardEvent(type, {
                    key: ' ',
                    code: 'Space',
                    keyCode: 32,
                    which: 32,
                    bubbles: true,
                    cancelable: true
                });
                target.dispatchEvent(ev);
            });
        })();
        """
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    private func seekVideo(by seconds: Double) {
        let fallbackKey = seconds < 0 ? ("ArrowLeft", 37) : ("ArrowRight", 39)
        let js = """
        (function() {
            const video = document.querySelector('video');
            if (video && video.readyState >= 2 && Number.isFinite(video.duration)) {
                video.currentTime = Math.max(0, Math.min(video.duration, video.currentTime + (\(seconds))));
                return;
            }
            const target = document.activeElement || document.body || document;
            ['keydown', 'keyup'].forEach(function(type) {
                const ev = new KeyboardEvent(type, {
                    key: '\(fallbackKey.0)',
                    code: '\(fallbackKey.0)',
                    keyCode: \(fallbackKey.1),
                    which: \(fallbackKey.1),
                    bubbles: true,
                    cancelable: true
                });
                target.dispatchEvent(ev);
            });
        })();
        """
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        .allow
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
        errorMessage = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        hasFinishedFirstLoad = true
        focusWebView()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        isLoading = false
        errorMessage = error.localizedDescription
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        isLoading = false
        errorMessage = error.localizedDescription
    }
}

private struct YouTubeTVWebViewRepresentable: NSViewRepresentable {
    let controller: YouTubeTVController
    let adBlockerEnabled: Bool

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsAirPlayForMediaPlayback = true
        config.applicationNameForUserAgent = nil

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = YouTubeTVController.tvUserAgent
        webView.navigationDelegate = controller
        webView.uiDelegate = controller
        webView.wantsLayer = true
        webView.layer?.backgroundColor = NSColor(srgbRed: 15.0 / 255.0, green: 15.0 / 255.0, blue: 15.0 / 255.0, alpha: 1.0).cgColor

        controller.webView = webView
        controller.configureScriptsAndBlocking(
            on: webView,
            adBlockerEnabled: adBlockerEnabled
        )
        controller.loadHome()
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        controller.webView = nsView
    }
}

struct YouTubeTVView: View {
    let controller: YouTubeTVController
    let adBlockerEnabled: Bool
    let theme: SlumberTheme
    let isOverlayVisible: Bool
    let onOpenQuickMenu: () -> Void
    let onReturnToHub: () -> Void

    @State private var isTopCornerHovered: Bool = false
    @Environment(\.slumberTopSafeInset) private var topSafeInset

    var body: some View {
        ZStack {
            Color(hex: 0x0F0F0F).ignoresSafeArea()

            YouTubeTVWebViewRepresentable(
                controller: controller,
                adBlockerEnabled: adBlockerEnabled
            )
            .ignoresSafeArea()

            if !controller.hasFinishedFirstLoad && controller.errorMessage == nil {
                loadingOverlay
            }

            if let errorMessage = controller.errorMessage {
                errorOverlay(message: errorMessage)
            }

            VStack {
                HStack {
                    Spacer()
                    Button(action: onOpenQuickMenu) {
                        HStack(spacing: 8) {
                            Image(systemName: "moon.stars.fill")
                                .font(.system(size: 12, weight: .bold))
                            Text(tr("\(buttonName(.view)) · Slumber", "\(buttonName(.view)) · Slumber"))
                                .font(.system(size: 12, weight: .semibold, design: .default))
                        }
                        .foregroundStyle(theme.textPrimary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(theme.backgroundBase.opacity(0.84), in: Capsule())
                        .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .opacity(isOverlayVisible ? 0 : (isTopCornerHovered ? 1.0 : 0.36))
                    .onHover { hovering in
                        withAnimation(.easeInOut(duration: 0.18)) {
                            isTopCornerHovered = hovering
                        }
                    }
                }
                .padding(.top, max(20, topSafeInset + 8))
                .padding(.trailing, 24)

                Spacer()
            }
        }
    }

    private var loadingOverlay: some View {
        ZStack {
            SlumberBackdrop(theme: theme)

            VStack(spacing: 16) {
                ProgressView()
                    .controlSize(.large)
                    .tint(theme.accentPrimary)

                Text(tr("Loading YouTube TV…", "Cargando YouTube TV…"))
                    .font(.system(size: 20, weight: .bold, design: .default))
                    .foregroundStyle(theme.textPrimary)

                Text(
                    adBlockerEnabled
                        ? tr("Native AdBlocker active · \(buttonName(.view)) to return", "Bloqueador nativo de anuncios activo · \(buttonName(.view)) para volver")
                        : tr("Use D-pad or stick · \(buttonName(.view)) to return to Slumber", "Usa la cruceta o el stick · \(buttonName(.view)) para volver a Slumber")
                )
                    .font(.system(size: 13, weight: .medium, design: .default))
                    .foregroundStyle(theme.textSecondary)
            }
            .padding(30)
            .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(theme.borderSubtle, lineWidth: 1)
            )
        }
    }

    private func errorOverlay(message: String) -> some View {
        ZStack {
            SlumberBackdrop(theme: theme)

            VStack(spacing: 16) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(theme.accentPrimary)

                Text(tr("Could Not Load YouTube TV", "No se pudo cargar YouTube TV"))
                    .font(.system(size: 22, weight: .bold, design: .default))
                    .foregroundStyle(theme.textPrimary)

                Text(message)
                    .font(.system(size: 13, weight: .medium, design: .default))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)

                HStack(spacing: 14) {
                    Button(tr("Retry", "Reintentar")) {
                        controller.reload()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 14, weight: .bold, design: .default))
                    .foregroundStyle(theme.activeBadgeForeground)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(theme.activeBadgeBackground, in: Capsule())

                    Button(tr("Back to Hub", "Volver al Hub"), action: onReturnToHub)
                        .buttonStyle(.plain)
                        .font(.system(size: 14, weight: .semibold, design: .default))
                        .foregroundStyle(theme.textPrimary)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(theme.surfacePill, in: Capsule())
                        .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
                }
            }
            .padding(32)
            .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(theme.borderSubtle, lineWidth: 1)
            )
        }
    }
}
