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
        case .returnToHub: "Volver al Hub"
        case .reload: "Recargar"
        case .resume: "Continuar"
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
    // Sin env_forceFullAnimation para evitar desenfoques pesados en WebKit y mantener 60 fps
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

    /// Mantiene YouTube TV 100 % borde a borde sin bandas negras y sube miniaturas de baja res a hq720.jpg.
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
        case .menu, .options, .share, .home, .profile, .pl, .pr:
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
    @Binding var isOverlayVisible: Bool
    @Binding var overlaySelection: YouTubeOverlayOption
    let onReturnToHub: () -> Void

    @State private var isTopCornerHovered: Bool = false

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
                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.84)) {
                            overlaySelection = .returnToHub
                            isOverlayVisible.toggle()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "moon.stars.fill")
                                .font(.system(size: 12, weight: .bold))
                            Text("Menú (+) · Slumber")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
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
                .padding(.top, 20)
                .padding(.trailing, 24)

                Spacer()
            }

            if isOverlayVisible {
                slumberQuickOverlay
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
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

                Text("Cargando YouTube TV…")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)

                Text(adBlockerEnabled ? "Bloqueador nativo de anuncios activo · Menú (+) para volver" : "Usa la cruceta o el stick · Menú (+) para volver a Slumber")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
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

                Text("No se pudo cargar YouTube TV")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)

                Text(message)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)

                HStack(spacing: 14) {
                    Button("Reintentar") {
                        controller.reload()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.activeBadgeForeground)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(theme.activeBadgeBackground, in: Capsule())

                    Button("Volver al Hub", action: onReturnToHub)
                        .buttonStyle(.plain)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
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

    private var slumberQuickOverlay: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeOut(duration: 0.18)) {
                        isOverlayVisible = false
                    }
                    controller.focusWebView()
                }

            VStack(spacing: 22) {
                VStack(spacing: 6) {
                    Text("YouTube TV · Slumber")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.textPrimary)

                    Text("X pausa/reproduce · LB/RB salta ±10 s · B atrás dentro de YouTube")
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundStyle(theme.textSecondary)
                }

                HStack(spacing: 14) {
                    ForEach(YouTubeOverlayOption.allCases, id: \.self) { option in
                        let isSelected = overlaySelection == option
                        Button {
                            overlaySelection = option
                            executeOverlayOption(option)
                        } label: {
                            HStack(spacing: 9) {
                                Image(systemName: option.systemImage)
                                    .font(.system(size: 14, weight: .bold))
                                Text(option.title)
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                            }
                            .foregroundStyle(isSelected ? theme.activeBadgeForeground : theme.textPrimary)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                            .background(
                                isSelected ? theme.activeBadgeBackground : theme.surfacePill,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(
                                        LinearGradient(
                                            colors: isSelected ? theme.focusRingColors : [theme.borderSubtle, theme.borderSubtle],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: isSelected ? 2 : 1
                                    )
                            )
                            .shadow(color: isSelected ? theme.focusGlow : .clear, radius: 14, y: 4)
                            .scaleEffect(isSelected ? 1.04 : 1.0)
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            if hovering { overlaySelection = option }
                        }
                    }
                }

                HStack(spacing: 18) {
                    ConsoleKeycapHint(key: "←→", label: "Elegir", theme: theme)
                    ConsoleKeycapHint(key: "A", label: "Confirmar", theme: theme, emphasized: true)
                    ConsoleKeycapHint(key: "B", label: "Cerrar menú", theme: theme)
                }
            }
            .padding(28)
            .background(
                LinearGradient(
                    colors: [theme.surfaceCardFocusedTop, theme.backgroundBase],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 26, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: theme.focusRingColors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 2
                    )
            )
            .shadow(color: theme.focusGlow, radius: 28, y: 10)
        }
    }

    private func executeOverlayOption(_ option: YouTubeOverlayOption) {
        switch option {
        case .returnToHub:
            isOverlayVisible = false
            onReturnToHub()
        case .reload:
            isOverlayVisible = false
            controller.reload()
        case .resume:
            isOverlayVisible = false
            controller.focusWebView()
        }
    }
}
