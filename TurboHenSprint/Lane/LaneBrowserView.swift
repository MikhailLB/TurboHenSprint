import SwiftUI
import UIKit
import WebKit

/// The web lane: fullscreen `WKWebView` for the destination URL, padded by
/// real safe-area insets (not a JS CSS hack — see `webview_safe_area_injection.mdc`).
/// A structural difference from the template: this app always shows the
/// loading splash before mounting the browser (even for a cold-start push
/// tap), so the immersive-mode/status-bar settle race that causes the
/// classic stretched-webview bug doesn't arise the same way here. The
/// post-load resize + one-time reload still runs on cold starts as a cheap
/// safety net.
struct LaneBrowserView: View {
    let url: String
    var coldStart: Bool = false

    @State private var midSessionOffline = false
    @State private var reloadToken = 0
    /// Set to wherever the user actually was when connectivity dropped —
    /// Retry must resume there, not jump back to the lane's original entry
    /// URL (mirrors the template's `current = controller.currentUrl() ??
    /// widget.url`).
    @State private var resumeURL: String?
    @State private var handle = LaneWebViewHandle()
    /// The `WKWebView` itself defaults to a white background before its
    /// first paint — shown for a few ms on every transition into this
    /// screen otherwise. Kept hidden (revealing the black backdrop behind
    /// it instead) until the very first page load actually finishes.
    @State private var pageLoaded = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()

            if midSessionOffline {
                LaneOfflineView(onRetry: retry)
            } else {
                // Deliberately NOT ignoring safe area here — SwiftUI insets a
                // plain view from the notch/home-indicator by default, which
                // is exactly the "pad on all sides" behaviour we want.
                // `.keyboard` is excluded on purpose though: without this,
                // SwiftUI ALSO shrinks this view's own frame from the
                // bottom whenever the keyboard appears (its default
                // behaviour since iOS 14), on top of whatever the page's
                // own JS does in reaction to the keyboard. Two independent
                // mechanisms moving/resizing the same content is exactly
                // what produced "looks right for a moment, then jumps" no
                // matter how the JS math itself was tuned — this leaves
                // ONLY the JS-driven, position:fixed-aware lift in control.
                LaneWebView(
                    url: resumeURL ?? url, coldStart: coldStart, handle: handle,
                    onOffline: goOffline, onFirstLoad: { withAnimation(.easeIn(duration: 0.2)) { pageLoaded = true } }
                )
                .id(reloadToken)
                .opacity(pageLoaded ? 1 : 0)
                .ignoresSafeArea(.keyboard, edges: .bottom)
            }
        }
        .onAppear {
            LaneReach.onStatusChange = { isOnline in
                if !isOnline { goOffline() }
            }
            // Connections opened before a VPN toggle / Wi-Fi switch can die
            // outright without ever reporting "offline" (satisfied both
            // before and after) — a stuck page has no way to recover on its
            // own if nothing on it happens to trigger a fresh request. A
            // reload forces new connections over the interface that's
            // actually live now.
            LaneReach.onInterfaceChange = {
                handle.webView?.reload()
            }
        }
        // Safety net: `didFinish` might never fire for a first load that
        // fails in a way `handleFailure` doesn't treat as offline (see
        // Coordinator) — never leave the screen hidden behind the black
        // backdrop forever (FINAL_CHECKLIST §15, "never a permanently
        // blank screen"). Re-arms on every retry via `.task(id:)`.
        .task(id: reloadToken) {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !pageLoaded else { return }
            withAnimation(.easeIn(duration: 0.2)) { pageLoaded = true }
        }
        // A new `url` prop (e.g. a push notification tapped while this exact
        // browser instance is still on-screen) is a fresh navigation intent —
        // any earlier offline "resume point" no longer applies and must not
        // keep masking it.
        .onChange(of: url) { _, _ in resumeURL = nil }
        // Hide the top status bar (clock, battery, signal) for the gray
        // web lane only. The modifier is scoped to this view, so a user
        // routed to `.game` (white lane) or `.offline` keeps the normal
        // status bar. Info.plist doesn't set
        // `UIViewControllerBasedStatusBarAppearance` explicitly, which
        // means it defaults to YES on iOS — SwiftUI's hosting VC honours
        // `prefersStatusBarHidden` set through this modifier.
        .statusBarHidden(true)
    }

    private func goOffline() {
        guard !midSessionOffline else { return }
        resumeURL = handle.webView?.url?.absoluteString ?? resumeURL
        midSessionOffline = true
    }

    private func retry() {
        midSessionOffline = false
        pageLoaded = false
        reloadToken += 1
    }
}

/// Shared, stable reference to the live `WKWebView` — lets the SwiftUI layer
/// read `webView.url` (e.g. to capture a resume point) without owning the
/// UIKit lifecycle itself.
final class LaneWebViewHandle {
    weak var webView: WKWebView?
}

// MARK: - WKWebView wrapper

private struct LaneWebView: UIViewRepresentable {
    let url: String
    let coldStart: Bool
    let handle: LaneWebViewHandle
    let onOffline: () -> Void
    let onFirstLoad: () -> Void

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // `forMainFrameOnly: false` is the crux of the keyboard fix below:
        // a login/signup modal on a partner site is very often rendered
        // inside an <iframe> (common for gambling/affiliate widgets, which
        // is exactly what the reported popup looks like). `evaluateJavaScript`
        // (what this used to run on, from `didFinish`) only ever executes in
        // the MAIN frame — it can't see or touch an iframe's own DOM at all,
        // which is why every previous version of this fix had zero visible
        // effect on that specific popup regardless of how the JS math
        // inside it was written. A `WKUserScript` auto-injects separately
        // into every frame, main and nested, on every navigation.
        let userScript = WKUserScript(
            source: Coordinator.bundledScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false
        )
        config.userContentController.addUserScript(userScript)
        #if DEBUG
        // Surfaces what the keyboard-lift JS actually sees at runtime
        // (top frame vs iframe, computed keyboard height, whether a
        // position:fixed ancestor was found) into the Xcode/Console log —
        // no more guessing whether a given theory about the page's
        // structure is even correct. Registered DEBUG-only; the JS side
        // checks the handler exists before calling it, so this is a no-op
        // in release (see `apple_moderation_hardening.mdc` §9.9 — no debug
        // logging shipped in release).
        config.userContentController.add(context.coordinator, name: "laneDebug")
        #endif

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = TrackAgent.userAgent()
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        // Belt-and-suspenders against the white-flash-before-first-paint:
        // the SwiftUI `.opacity` gate above already hides this view fully,
        // but a WKWebView also defaults to an opaque white `UIScrollView`
        // background, which is worth not having at all.
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        // Follows the system appearance (including its keyboard) instead of
        // inheriting whatever `overrideUserInterfaceStyle` an ancestor window
        // happens to have — the game screens force `.light` independently.
        webView.overrideUserInterfaceStyle = .unspecified
        context.coordinator.webView = webView
        handle.webView = webView

        if let requestUrl = URL(string: url) {
            context.coordinator.lastMainFrameURL = requestUrl
            context.coordinator.lastAppliedExternalURL = requestUrl
            webView.load(URLRequest(url: requestUrl))
        }
        return webView
    }

    /// The SwiftUI-facing `url` can change while this exact `WKWebView`
    /// instance stays alive — e.g. a push notification tapped while the
    /// browser is already the visible screen updates `LaneDestination.web`'s
    /// url, but SwiftUI reuses this view (same identity), so `makeUIView`
    /// never runs again. Without this, that new url was silently dropped.
    /// Only reacts to a change coming from OUTSIDE (a fresh `url` prop) —
    /// never fights the user's own in-page navigation, which is tracked
    /// separately via `lastMainFrameURL`.
    func updateUIView(_ uiView: WKWebView, context: Context) {
        guard let requested = URL(string: url),
              requested != context.coordinator.lastAppliedExternalURL else { return }
        context.coordinator.lastAppliedExternalURL = requested
        context.coordinator.lastMainFrameURL = requested
        uiView.load(URLRequest(url: requested))
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(coldStart: coldStart, onOffline: onOffline, onFirstLoad: onFirstLoad)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        private let coldStart: Bool
        private let onOffline: () -> Void
        private let onFirstLoad: () -> Void
        private var redirectRetries = 0
        private var networkRetries = 0
        private var coldReloadDone = false
        private var hasFiredFirstLoad = false
        /// The last URL a *main-frame* navigation actually started with —
        /// updated continuously as the user browses (not frozen at the
        /// lane's entry URL). A `-1007` failure retries THIS, not the
        /// original entry point, exactly like the template's `_lastMainUrl`
        /// (`onNavigationRequest` + `onPageStarted`): retrying the true
        /// entry URL just replays the same deterministic redirect chain,
        /// while the last-known-good main-frame URL is often already past
        /// whatever caused the loop.
        var lastMainFrameURL: URL?
        /// The last URL applied because the SwiftUI `url` prop changed (as
        /// opposed to in-page navigation) — lets `updateUIView` detect a
        /// genuinely new external request without re-triggering on every
        /// SwiftUI re-render.
        var lastAppliedExternalURL: URL?
        /// `keyboardWillChangeFrameNotification` does not fire exactly once
        /// per show/hide — confirmed on-device via `laneDebug`: opening a
        /// single field logged a burst of frame values like
        /// `342 → 369 → 0 → 212 → 256` within the same gesture, the `0`
        /// being a transient mid-animation frame, not a real dismiss. Acting
        /// on every one of those immediately is exactly what produced the
        /// visible "pulls up, snaps back down, pulls up again" — each `0`
        /// cleared the shift, then the next real value re-applied it.
        /// Coalescing rapid-fire notifications into the last one after a
        /// short quiet gap means only the settled height ever reaches the
        /// page.
        private var pendingKeyboardWorkItem: DispatchWorkItem?

        init(coldStart: Bool, onOffline: @escaping () -> Void, onFirstLoad: @escaping () -> Void) {
            self.coldStart = coldStart
            self.onOffline = onOffline
            self.onFirstLoad = onFirstLoad
            super.init()
            NotificationCenter.default.addObserver(
                self, selector: #selector(orientationChanged),
                name: UIDevice.orientationDidChangeNotification, object: nil
            )
            NotificationCenter.default.addObserver(
                self, selector: #selector(keyboardFrameChanged(_:)),
                name: UIResponder.keyboardWillChangeFrameNotification, object: nil
            )
            // Belt-and-suspenders for the case where tapping outside the
            // field (not the accessory bar's own Done/checkmark button) to
            // dismiss the keyboard doesn't yield a clean `willChangeFrame`
            // update — this fires whenever the keyboard is actually gone,
            // full stop, and forces the shift to clear regardless of
            // whatever the frame-change path did or didn't compute.
            NotificationCenter.default.addObserver(
                self, selector: #selector(keyboardDidHide),
                name: UIResponder.keyboardDidHideNotification, object: nil
            )
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        @objc private func orientationChanged() {
            guard let webView else { return }
            pokeReflow(webView)
            // Rotating while the keyboard is up leaves whatever shift was
            // computed against the OLD orientation's keyboard height
            // (portrait keyboards run noticeably taller than landscape
            // ones) still applied to the NEW, much shorter viewport —
            // that's what "pulls up way too much in landscape" actually
            // was. Clear it immediately so nothing stale from the previous
            // orientation ever lingers.
            webView.evaluateJavaScript(
                "if (window.__laneClearShift) { window.__laneClearShift(); }",
                completionHandler: nil
            )
            // iOS does send a fresh `keyboardWillChangeFrameNotification`
            // on rotation while a field is focused, which re-applies the
            // correct amount on its own — this is just a safety net in
            // case that notification's timing doesn't line up cleanly
            // with the rotation animation settling.
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(400)) { [weak webView] in
                webView?.evaluateJavaScript(
                    "if (window.__laneApplyKb) { window.__laneApplyKb(); }",
                    completionHandler: nil
                )
            }
        }

        /// `visualViewport` turned out to be unreliable for detecting the
        /// keyboard on this specific site — confirmed via the `laneDebug`
        /// bridge below: every `measure` log showed `currentKb: 0`, meaning
        /// `visualViewport`'s `resize` event never fired (or fired far later
        /// than any reasonable wait — independently reported delays of
        /// 600–700ms exist even in Safari). `UIResponder
        /// .keyboardWillChangeFrameNotification` is a system notification
        /// that always fires, regardless of whether a given WKWebView
        /// configuration happens to forward keyboard state into
        /// `visualViewport` — so the native height becomes the single
        /// source of truth, pushed into the page via `evaluateJavaScript`.
        @objc private func keyboardFrameChanged(_ note: Notification) {
            guard let webView,
                  let endFrameValue = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue
            else { return }
            let endFrameInView = webView.convert(endFrameValue.cgRectValue, from: nil)
            let overlapPx = max(0, webView.bounds.maxY - endFrameInView.minY)
            let durationSeconds = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.25

            pendingKeyboardWorkItem?.cancel()
            let roundedPx = Int(overlapPx.rounded())
            let workItem = DispatchWorkItem { [weak webView] in
                webView?.evaluateJavaScript(
                    "window.__laneNativeKb=\(roundedPx);" +
                    "window.__laneKbDuration=\(durationSeconds);" +
                    "if (window.__laneApplyKb) { window.__laneApplyKb(); }",
                    completionHandler: nil
                )
            }
            pendingKeyboardWorkItem = workItem
            // 45ms is short enough that the very first real height still
            // reaches the page well within the keyboard's own show/hide
            // animation, but long enough to swallow the burst of transient
            // in-between frames UIKit sends for a single show/hide gesture.
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(45), execute: workItem)
        }

        @objc private func keyboardDidHide() {
            pendingKeyboardWorkItem?.cancel()
            webView?.evaluateJavaScript(
                "window.__laneNativeKb=0;" +
                "if (window.__laneApplyKb) { window.__laneApplyKb(); }",
                completionHandler: nil
            )
        }

        // Not wrapped in `#if DEBUG`: the class declares conformance to
        // `WKScriptMessageHandler` unconditionally, so the protocol's
        // required method must always be compiled too — only the actual
        // *registration* of this handler (`addUserScript`/`add(... name:
        // "laneDebug")` above) is DEBUG-only. A Release archive build (as
        // Codemagic always uses for `xcode-project build-ipa`) doesn't
        // define `DEBUG`, so wrapping the method itself here silently
        // broke protocol conformance in exactly that configuration —
        // never caught by a local Debug-only build.
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            #if DEBUG
            NSLog("[lane.keyboard] %@", "\(message.body)")
            #endif
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            redirectRetries = 0
            networkRetries = 0
            scheduleResizeSettle(webView)
            if !hasFiredFirstLoad {
                hasFiredFirstLoad = true
                onFirstLoad()
            }
        }

        // MARK: Navigation policy — tracks the last main-frame URL (for the
        // redirect retry below) and hands non-web schemes off to the OS,
        // mirroring the template's `onNavigationRequest`.
        func webView(
            _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let requestUrl = navigationAction.request.url, let scheme = requestUrl.scheme?.lowercased() else {
                decisionHandler(.cancel)
                return
            }
            let webSchemes: Set<String> = ["http", "https", "about", "data", "blob"]
            guard webSchemes.contains(scheme) else {
                UIApplication.shared.open(requestUrl)
                decisionHandler(.cancel)
                return
            }
            if navigationAction.targetFrame?.isMainFrame == true {
                lastMainFrameURL = requestUrl
            }
            decisionHandler(.allow)
        }

        // Native WKNavigationDelegate callbacks are inherently main-frame
        // scoped — no `isForMainFrame == nil` ambiguity to guard here.
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleFailure(error, webView: webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleFailure(error, webView: webView)
        }

        private func handleFailure(_ error: Error, webView: WKWebView) {
            let nsError = error as NSError
            if nsError.code == NSURLErrorCancelled { return }
            let lower = nsError.localizedDescription.lowercased()
            let isRedirectLoop = nsError.code == NSURLErrorHTTPTooManyRedirects
                || lower.contains("too many redirects") || lower.contains("too_many_redirects")
            if isRedirectLoop {
                guard let retryURL = lastMainFrameURL, redirectRetries < LaneSettings.redirectLoopRetries else {
                    // Retries exhausted (or nothing to retry) — never leave a
                    // permanently blank page (FINAL_CHECKLIST §15): surface
                    // the recoverable error screen instead.
                    onOffline()
                    return
                }
                redirectRetries += 1
                webView.load(URLRequest(url: retryURL))
                return
            }
            guard networkErrorCodes.contains(nsError.code) else { return }
            guard LaneReach.isOnline else {
                onOffline()
                return
            }
            // The load started while offline and failed for that reason,
            // but the network came back by the time this delegate call
            // landed — WKWebView does NOT retry a failed navigation on its
            // own just because connectivity returns. Silently doing nothing
            // here (the previous behaviour, on the theory that "we're
            // online now, this must already be resolving itself") left a
            // permanently blank WebView with no retry affordance at all: no
            // offline screen (we're online), no content (the failed load
            // never got anywhere) — exactly "no wifi → black screen that
            // only a full app relaunch fixes".
            guard networkRetries < LaneSettings.redirectLoopRetries else {
                onOffline()
                return
            }
            networkRetries += 1
            if let retryURL = lastMainFrameURL {
                webView.load(URLRequest(url: retryURL))
            } else {
                webView.reload()
            }
        }

        /// Error codes that mean "this specific load attempt couldn't reach
        /// the network" — worth retrying once connectivity is confirmed,
        /// unlike e.g. a plain HTTP 4xx/5xx (a real page, just an error
        /// status) which WKWebView already renders as content.
        private let networkErrorCodes: Set<Int> = [
            NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost,
            NSURLErrorCannotConnectToHost, NSURLErrorTimedOut, NSURLErrorDNSLookupFailed,
            NSURLErrorCannotFindHost, NSURLErrorInternationalRoamingOff,
            NSURLErrorDataNotAllowed, NSURLErrorCannotLoadFromNetwork,
            NSURLErrorSecureConnectionFailed,
        ]

        // MARK: Merged JS behaviour bundle — one sentinel flag, not six
        // independently-injected scripts (see gray_part_mixing_review.mdc §6b).
        // Injected as a `WKUserScript` (see `makeUIView`), not called from
        // here — it needs to run in every frame automatically, including
        // ones this delegate's `didFinish` never fires for individually.

        private func scheduleResizeSettle(_ webView: WKWebView) {
            let delay = coldStart
                ? LaneSettings.coldViewportSettleDelayMs
                : LaneSettings.postLoadResizeDelayMs
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak webView] in
                guard let webView else { return }
                webView.evaluateJavaScript(
                    "window.dispatchEvent(new Event('resize'));" +
                    "if(window.visualViewport){window.visualViewport.dispatchEvent(new Event('resize'));}",
                    completionHandler: nil
                )
                if self.coldStart, !self.coldReloadDone {
                    self.coldReloadDone = true
                    webView.reload()
                }
            }
        }

        /// Re-pokes layout on rotation — WKWebView keeps the pre-rotation
        /// viewport width briefly, then snaps; dispatching a few staggered
        /// resize events smooths the reflow.
        func pokeReflow(_ webView: WKWebView) {
            for delayMs in LaneSettings.reflowPokeDelaysMs {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delayMs)) { [weak webView] in
                    webView?.evaluateJavaScript(
                        "window.dispatchEvent(new Event('orientationchange'));" +
                        "window.dispatchEvent(new Event('resize'));",
                        completionHandler: nil
                    )
                }
            }
        }

        // MARK: WKUIDelegate — JS dialogs + target="_blank" hand-off

        func webView(
            _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
        }

        func webView(
            _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void
        ) {
            completionHandler()
        }

        func webView(
            _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void
        ) {
            completionHandler(true)
        }

        static let bundledScript = """
        (function(){
          if (window.__laneReady) return;
          window.__laneReady = true;

          var meta = document.querySelector('meta[name="viewport"]');
          var content = 'width=device-width,initial-scale=1,maximum-scale=1,minimum-scale=1,user-scalable=no,viewport-fit=cover';
          if (meta) { meta.setAttribute('content', content); }
          else {
            meta = document.createElement('meta');
            meta.name = 'viewport'; meta.content = content;
            document.head.appendChild(meta);
          }

          document.addEventListener('gesturestart', function(e){ e.preventDefault(); }, {passive:false});
          document.addEventListener('gesturechange', function(e){ e.preventDefault(); }, {passive:false});
          var lastTap = 0;
          document.addEventListener('touchend', function(e){
            var now = Date.now();
            if (now - lastTap <= 300) { e.preventDefault(); }
            lastTap = now;
          }, {passive:false});

          var style = document.createElement('style');
          style.textContent =
            '*{-webkit-tap-highlight-color:transparent!important;}' +
            'html,body{overscroll-behavior:none!important;overscroll-behavior-y:none!important;}' +
            '::selection{background:#6C4CE055;}' +
            '::-webkit-scrollbar{width:6px;height:6px;}' +
            '::-webkit-scrollbar-thumb{background:#6C4CE099;border-radius:3px;}';
          document.head.appendChild(style);

          // Keyboard lift — ONLY for fields trapped inside a
          // `position:fixed` dialog (the common case for a full-screen
          // popup). WKWebView has its OWN built-in behaviour that already
          // scrolls a normal, in-flow focused field into view correctly —
          // that's why it looks "fine at first". An earlier version of this
          // patch re-measured and re-applied a shift on top of THAT native
          // scroll for every field, and the second, redundant adjustment is
          // what produced the later snap. A `position:fixed` element never
          // moves when the page scrolls, so it's the one case native
          // scrolling truly cannot fix — everything else is left alone.
          //
          // Keyboard height comes from NATIVE code (`window.__laneNativeKb`,
          // set via `evaluateJavaScript` from `UIResponder
          // .keyboardWillChangeFrameNotification`), not from
          // `window.visualViewport`. Confirmed on-device via the `laneDebug`
          // bridge: `visualViewport`'s `resize` event never fired at all for
          // this page's keyboard, so `currentKb` was permanently stuck at 0
          // and no shift was ever computed, regardless of how the shift
          // math itself was written. The native height is relayed via
          // `postMessage` to every descendant frame (any nesting depth), for
          // the (different) case where the actual input lives inside an
          // iframe instead of the top frame.
          var isTop = (window.top === window.self);
          var currentKb = 0;
          // `window.innerHeight` is NOT a stable "screen minus keyboard"
          // baseline on this page — confirmed via `laneDebug`: for the exact
          // same native keyboard height, the very first measurement (60ms
          // after focus) and the safety-net measurement (420ms later) report
          // two different `innerHeight` values, the second one already
          // short by roughly the keyboard's own height. WKWebView applies
          // its own internal content-size adjustment for the keyboard a
          // little while after it appears, regardless of the SwiftUI
          // `.ignoresSafeArea(.keyboard)` wrapper around it. Subtracting
          // `currentKb` from an `innerHeight` that has ALREADY shrunk by
          // that same amount double-counts the keyboard — that's what
          // produced the sudden downward snap after the field first landed
          // correctly, and (worse) drove the shift negative on the shorter
          // landscape screen. Cache the height while the keyboard is closed
          // and always measure against that fixed baseline instead.
          var fullViewportHeight = window.innerHeight;
          var refreshFullHeight = function(){
            if (currentKb === 0) { fullViewportHeight = window.innerHeight; }
          };
          window.addEventListener('resize', refreshFullHeight);
          window.addEventListener('orientationchange', function(){ setTimeout(refreshFullHeight, 50); });

          var laneDebug = function(payload){
            try {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.laneDebug) {
                payload.isTop = isTop;
                payload.href = location.href;
                window.webkit.messageHandlers.laneDebug.postMessage(payload);
              }
            } catch (e) {}
          };
          laneDebug({event: 'init', frameCount: window.frames.length});

          function onKbChange(px){
            if (Math.abs(px - currentKb) < 2) return;
            currentKb = px;
            refreshFullHeight();
            laneDebug({event: 'kb', px: px});
            for (var i = 0; i < window.frames.length; i++) {
              try { window.frames[i].postMessage({__laneKb: px}, '*'); } catch (e) {}
            }
            if (document.activeElement) { measureAndLift(); }
          }
          if (isTop) {
            window.__laneApplyKb = function(){ onKbChange(window.__laneNativeKb || 0); };
          }
          window.addEventListener('message', function(e){
            var data = e && e.data;
            if (!data || typeof data.__laneKb !== 'number') return;
            onKbChange(data.__laneKb);
          });

          var isEditable = function(node){
            return !!node && typeof node.matches === 'function' &&
              node.matches('input, textarea, select, [contenteditable="true"]');
          };
          var isInFixedContainer = function(node){
            var el = node;
            while (el && el !== document.body && el !== document.documentElement) {
              if (window.getComputedStyle(el).position === 'fixed') { return true; }
              el = el.parentElement;
            }
            return false;
          };
          var appliedShift = 0;
          var focusTimer = null;

          var setShift = function(px){
            if (Math.abs(px - appliedShift) < 2) return;
            appliedShift = px;
            var dur = (typeof window.__laneKbDuration === 'number') ? window.__laneKbDuration : 0.22;
            document.body.style.transition = 'transform ' + dur + 's ease-out';
            document.body.style.transform = px > 0 ? 'translateY(-' + px + 'px)' : '';
          };
          // Which field the CURRENTLY applied shift was actually computed
          // for. Needed for the check inside `measureAndLift` below.
          var shiftedFor = null;
          // Called from native on device rotation — see `orientationChanged`
          // in the Coordinator for why a stale shift must never survive an
          // orientation flip.
          window.__laneClearShift = function(){ shiftedFor = null; setShift(0); };

          // Declared with `function` (not `var =`) so it's hoisted and
          // callable from `onKbChange` above, which is defined earlier in
          // this same scope.
          function measureAndLift(){
            var active = document.activeElement;
            var editable = isEditable(active);
            var fixed = editable && isInFixedContainer(active);
            laneDebug({
              event: 'measure', editable: editable, fixed: fixed, currentKb: currentKb,
              tag: active ? active.tagName : null,
            });
            if (!editable || !fixed || currentKb <= 80) { shiftedFor = null; setShift(0); return; }
            // Moving focus from one field to another WITHOUT the keyboard
            // ever going away (e.g. tabbing from email straight into
            // password) hits a different failure mode than re-measuring
            // the SAME field: the "remove the old shift, measure, put the
            // old shift back" trick below only reconstructs an honest
            // ground truth when the shift being removed was actually
            // computed FOR the field being measured. Removing a shift
            // that belonged to a DIFFERENT, now-blurred field and
            // measuring the new one against that isn't the same
            // computation — confirmed on-device as exactly the "next
            // field lands higher than it needs to" case (going straight
            // to that same field, with no shift to remove, measured it
            // correctly). Dropping the stale shift first and re-entering
            // once the page has had a real frame to settle on the new
            // field's natural (unshifted) layout sidesteps the mismatch
            // entirely, at the cost of one extra short wait.
            if (shiftedFor !== null && shiftedFor !== active) {
              shiftedFor = null;
              setShift(0);
              setTimeout(measureAndLift, 80);
              return;
            }
            // Reconstructing the untransformed position via arithmetic
            // (rect.bottom + appliedShift) drifts if anything ELSE nudges
            // the page between measurements — confirmed on-device: WebKit
            // itself makes a small internal adjustment when its password/
            // AutoFill suggestion bar attaches to the keyboard (visible as
            // the keyboard height oscillating between two values while
            // typing), and that residual error compounded a couple of
            // pixels further up each cycle, which is what "pulls up too
            // much" actually was. Measuring the REAL position instead:
            // clear the transform, force a synchronous layout via
            // getBoundingClientRect(), then restore it — happens within a
            // single script turn, before the next paint, so nothing is
            // ever visibly shown in the untransformed state.
            var hadShift = appliedShift !== 0;
            if (hadShift) {
              document.body.style.transition = 'none';
              document.body.style.transform = '';
            }
            var rect = active.getBoundingClientRect();
            if (hadShift) {
              document.body.style.transform = 'translateY(-' + appliedShift + 'px)';
            }
            var visibleBottom = fullViewportHeight - currentKb;
            var overlap = rect.bottom - visibleBottom;
            // The cap's job is only to stop a shift from pushing the
            // field's OWN top edge off the top of the screen — not to
            // limit it to some fraction of the remaining height. A
            // fraction-based cap (the previous approach) shrinks right
            // along with the screen in landscape, so it capped the shift
            // at a fraction of a already-small landscape height instead of
            // whatever was actually needed to clear the keyboard — that's
            // what "barely moves, field stays hidden behind the keyboard"
            // in landscape actually was. Bounding by the field's own
            // current position instead scales correctly in both
            // orientations and never fights the goal of fully revealing it.
            var topMargin = 12;
            var maxAllowedShift = Math.max(0, Math.round(rect.top - topMargin));
            var shift = overlap > 0
              ? Math.min(Math.round(overlap) + 16, maxAllowedShift)
              : 0;
            laneDebug({event: 'shift', overlap: Math.round(overlap), shift: shift, cap: maxAllowedShift});
            shiftedFor = active;
            setShift(shift);
          }

          document.addEventListener('focusin', function(e){
            if (!isEditable(e.target)) return;
            if (focusTimer) { clearTimeout(focusTimer); }
            // Native pushes the keyboard height in near-lockstep with the
            // system's own animation start (see `keyboardFrameChanged`), so
            // this no longer has to wait out a slow/unreliable
            // `visualViewport` signal — just a short settle for the tap's
            // own layout to land before measuring.
            focusTimer = setTimeout(measureAndLift, 60);
            // Safety net: dismissing the keyboard by tapping the page
            // (vs. the system accessory bar's own Done/checkmark button)
            // goes through WKWebView's full touch/gesture-deferral
            // pipeline, which has a known quirk (seen on-device: "Touch
            // event gesture recognizer failed to reset after ending
            // gesture deferral") that can delay the NEXT native keyboard
            // notification by more than the 60ms above — the field then
            // never got lifted at all on that re-focus. Only runs the
            // catch-up check if the first pass genuinely never applied any
            // shift — confirmed on-device that this can NOT be a blind
            // "no-op if already correct" re-check as originally assumed:
            // by 420ms, WKWebView's own scroll-into-view behaviour has
            // usually already nudged the page to reveal the field, which
            // moves the SAME field's `getBoundingClientRect()` result out
            // from under this second measurement and made it recompute a
            // smaller, wrong shift on top of the first, correct one — that
            // extra, needless shrink is what "ends up pulled slightly more
            // than it should" actually was.
            setTimeout(function(){
              if (appliedShift === 0) { measureAndLift(); }
            }, 420);
          }, true);
          document.addEventListener('focusout', function(){
            if (focusTimer) { clearTimeout(focusTimer); }
            focusTimer = setTimeout(function(){ shiftedFor = null; setShift(0); }, 80);
          }, true);
          // Re-tapping a field that's ALREADY `document.activeElement`
          // (its keyboard was dismissed by tapping outside earlier, which
          // resigns the keyboard at the native level without always
          // telling the web content the field lost focus) never fires a
          // fresh `focusin` — there's no focus CHANGE for the browser to
          // report, so the two safety nets above never run at all. That
          // leaves the native keyboard-height notification as the ONLY
          // remaining signal for this retap, and confirmed on-device it
          // isn't reliably timely for this exact dismiss-by-tap-then-retap
          // sequence (worse in landscape, where the shorter keyboard
          // animation and tighter layout make the timing more marginal).
          // Reacting to the tap itself needs no native notification to
          // arrive at all.
          document.addEventListener('touchend', function(e){
            if (!isEditable(e.target)) return;
            var target = e.target;
            setTimeout(function(){
              if (document.activeElement === target) { measureAndLift(); }
            }, 400);
          }, true);

          // A second, independent source of the same "dialog jumps/clips"
          // symptom: iOS auto-zooms the whole page when a focused input's
          // font-size is under 16px.
          if (!window.__laneFocusScaleGuard) {
            window.__laneFocusScaleGuard = true;
            var scaleGuardStyle = document.createElement('style');
            scaleGuardStyle.textContent =
              'input,textarea,select,[contenteditable="true"]{font-size:max(16px,1em)!important;}';
            (document.head || document.documentElement).appendChild(scaleGuardStyle);
          }
        })();
        """
    }
}
