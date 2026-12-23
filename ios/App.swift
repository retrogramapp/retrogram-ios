// Retrogram for iPhone (v2.2): native Swift shell loading https://retrogramapp.github.io/
// Native iPhone 18 Pro enhancements:
//  - Zero status-bar blur (native UIViewController status bar + instant html.native-ios injection)
//  - Dynamic Light/Dark launch backing matching Retrogram's cream linen / charcoal surfaces
//  - Clean iMessage-style keyboard (removes Safari's "< > Done" web toolbar on every focus)
//  - AVAudioSession playback category so Music & Video audio plays even with Silent Switch ON
//  - Native GPS permission support (NSLocationWhenInUseUsageDescription)
//  - Real haptic feedback (UIImpactFeedbackGenerator / UINotificationFeedbackGenerator)
//  - Native iOS Share Sheet (UIActivityViewController) + external link handling
//  - Native status-bar tap scroll-to-top + offline fallback screen with Retry
//  - Auto-updates automatically whenever retrogramapp.github.io is updated

import UIKit
import WebKit
import AVFoundation
import ObjectiveC.runtime

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = WebViewController()
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}

/// WKWebView subclass that strips iOS Safari's "< > Done" web accessory bar above the keyboard.
@MainActor
final class CleanKeyboardWebView: WKWebView {
    func hideKeyboardAccessoryBar() {
        for subview in scrollView.subviews {
            let name = String(describing: type(of: subview))
            guard name.hasPrefix("WKContent") else { continue }
            let origClass: AnyClass = type(of: subview)
            if name.hasSuffix("_RetrogramNoBar") { return }
            let subName = "\(name)_RetrogramNoBar"
            if let existing = NSClassFromString(subName) {
                object_setClass(subview, existing)
                return
            }
            guard let subClass = objc_allocateClassPair(origClass, subName, 0) else { return }
            let block: @convention(block) (AnyObject) -> AnyObject? = { _ in nil }
            let imp = imp_implementationWithBlock(block)
            class_addMethod(subClass, #selector(getter: UIResponder.inputAccessoryView), imp, "@@:")
            objc_registerClassPair(subClass)
            object_setClass(subview, subClass)
            return
        }
    }
}

@MainActor
final class WebViewController: UIViewController, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    private static let appURL = URL(string: "https://retrogramapp.github.io/")!
    private var webView: CleanKeyboardWebView!
    private var offlineOverlay: UIView?

    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let notifyFeedback = UINotificationFeedbackGenerator()

    // Retrogram's top bar is caramel or deep brown, so the status bar text is always crisp white.
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func loadView() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(self, name: "retrogram")
        let nativeCssFlag = WKUserScript(
            source: "document.documentElement.classList.add('native-ios');",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(nativeCssFlag)

        let webView = CleanKeyboardWebView(frame: .zero, configuration: config)
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.scrollsToTop = true
        webView.scrollView.keyboardDismissMode = .interactive
        webView.allowsBackForwardNavigationGestures = true
        webView.hideKeyboardAccessoryBar()

        let adaptiveBg = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.078, green: 0.078, blue: 0.082, alpha: 1) // #141415 charcoal
                : UIColor(red: 0.925, green: 0.894, blue: 0.847, alpha: 1) // #ece4d8 cream linen
        }
        webView.isOpaque = false
        webView.backgroundColor = adaptiveBg
        webView.scrollView.backgroundColor = adaptiveBg

        self.webView = webView
        view = webView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        lightImpact.prepare()
        mediumImpact.prepare()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKeyboardWillShow),
            name: UIResponder.keyboardWillShowNotification,
            object: nil
        )
        loadApp()
    }

    @objc private func handleKeyboardWillShow() {
        webView.hideKeyboardAccessoryBar()
    }

    @objc private func loadApp() {
        hideOfflineScreen()
        var req = URLRequest(url: Self.appURL)
        req.cachePolicy = .reloadRevalidatingCacheData
        webView.load(req)
    }

    // MARK: Native Bridge (window.webkit.messageHandlers.retrogram.postMessage)

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        if type == "haptic" {
            let style = (body["style"] as? String) ?? "light"
            switch style {
            case "medium":
                mediumImpact.impactOccurred()
                mediumImpact.prepare()
            case "success":
                notifyFeedback.notificationOccurred(.success)
                notifyFeedback.prepare()
            default:
                lightImpact.impactOccurred()
                lightImpact.prepare()
            }
        } else if type == "share" {
            var items: [Any] = []
            if let title = body["title"] as? String, !title.isEmpty { items.append(title) }
            if let urlStr = body["url"] as? String, let url = URL(string: urlStr) { items.append(url) }
            guard !items.isEmpty else { return }
            let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
            vc.popoverPresentationController?.sourceView = view
            present(vc, animated: true)
        }
    }

    // MARK: Navigation & Offline Handling

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        hideOfflineScreen()
        self.webView.hideKeyboardAccessoryBar()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsErr = error as NSError
        if nsErr.code == NSURLErrorCancelled { return }
        showOfflineScreen()
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let host = (url.host ?? "").lowercased()
        if navigationAction.navigationType == .linkActivated,
           url.scheme == "http" || url.scheme == "https",
           host != "retrogramapp.github.io",
           !host.hasSuffix(".supabase.co") {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url,
           url.scheme == "http" || url.scheme == "https" {
            UIApplication.shared.open(url)
        }
        return nil
    }

    // MARK: Fallback JS Alert / Confirm Panels

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "OK", style: .destructive) { _ in completionHandler(true) })
        present(alert, animated: true)
    }

    // MARK: Offline Overlay

    private func showOfflineScreen() {
        if offlineOverlay != nil { return }
        let overlay = UIView(frame: view.bounds)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlay.backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.078, green: 0.078, blue: 0.082, alpha: 1)
                : UIColor(red: 0.925, green: 0.894, blue: 0.847, alpha: 1)
        }

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        let title = UILabel()
        title.text = "You're Offline"
        title.font = .boldSystemFont(ofSize: 22)
        title.textColor = UIColor { $0.userInterfaceStyle == .dark ? .white : UIColor(red: 0.165, green: 0.125, blue: 0.102, alpha: 1) }

        let sub = UILabel()
        sub.text = "Connect to Wi-Fi or cellular data to load Retrogram."
        sub.font = .systemFont(ofSize: 15)
        sub.textColor = UIColor(red: 0.56, green: 0.52, blue: 0.48, alpha: 1)
        sub.numberOfLines = 0
        sub.textAlignment = .center

        var cfg = UIButton.Configuration.filled()
        cfg.title = "Try Again"
        cfg.baseBackgroundColor = UIColor(red: 0.627, green: 0.443, blue: 0.333, alpha: 1)
        cfg.baseForegroundColor = .white
        cfg.cornerStyle = .medium
        cfg.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 28, bottom: 12, trailing: 28)
        let btn = UIButton(configuration: cfg)
        btn.addTarget(self, action: #selector(loadApp), for: .touchUpInside)

        stack.addArrangedSubview(title)
        stack.addArrangedSubview(sub)
        stack.addArrangedSubview(btn)
        overlay.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: overlay.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: overlay.trailingAnchor, constant: -32),
        ])

        view.addSubview(overlay)
        offlineOverlay = overlay
    }

    private func hideOfflineScreen() {
        offlineOverlay?.removeFromSuperview()
        offlineOverlay = nil
    }
}
