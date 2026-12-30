// Retrogram for iPhone (v2.3): native Swift shell loading https://retrogramapp.github.io/
// Native iPhone 18 Pro / 16 Pro Max enhancements:
//  - True native AVFoundation 2011 iOS 5 Retrogram Camera (0.5x/1x/2x real optical lenses,
//    hardware LED flash, tap-to-focus & exposure, pinch zoom, Apple HDR still capture & 15s video)
//  - Zero status-bar blur (native UIViewController status bar + instant html.native-ios injection)
//  - Dynamic Light/Dark launch backing matching Retrogram's cream linen / charcoal surfaces
//  - Clean iMessage-style keyboard (removes Safari's "< > Done" web toolbar on every focus)
//  - AVAudioSession playback category so Music & Video audio plays even with Silent Switch ON
//  - Native GPS permission support (NSLocationWhenInUseUsageDescription)
//  - Real haptic feedback (UIImpactFeedbackGenerator / UINotificationFeedbackGenerator)
//  - Native iOS Share Sheet (UIActivityViewController) + external link handling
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

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func loadView() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(self, name: "retrogram")
        let nativeInitScript = WKUserScript(
            source: "document.documentElement.classList.add('native-ios');window.__rgNativeCamera=true;",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(nativeInitScript)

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
        } else if type == "openCamera" {
            let allowVideo = (body["allowVideo"] as? Bool) ?? true
            presentNativeCamera(allowVideo: allowVideo)
        }
    }

    private func presentNativeCamera(allowVideo: Bool) {
        let camVC = RetrogramCameraViewController(allowVideo: allowVideo) { [weak self] payload in
            guard let self else { return }
            // Restore playback audio session after camera closes
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            self.deliverCameraPayload(payload)
        }
        camVC.modalPresentationStyle = .overFullScreen
        camVC.modalTransitionStyle = .crossDissolve
        present(camVC, animated: true)
    }

    private func deliverCameraPayload(_ payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.__rgNativeCameraResult && window.__rgNativeCameraResult(\(json));")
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

// =========================================================================
// MARK: - Native 2011 iOS 5 Retrogram AVFoundation Camera Controller
// =========================================================================

@MainActor
final class RetrogramCameraViewController: UIViewController, AVCapturePhotoCaptureDelegate, AVCaptureFileOutputRecordingDelegate {
    private let allowVideo: Bool
    private let onFinish: ([String: Any]) -> Void
    private var didFinish = false

    // Capture session (always mutated on sessionQueue)
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "retrogram.camera.session")
    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?

    private var position: AVCaptureDevice.Position = .back
    private var flashMode: AVCaptureDevice.FlashMode = .auto
    private var isVideoMode = false
    private var isRecording = false
    private var showGrid = true
    private var hasUltraWide = false
    private var wideZoomFactor: CGFloat = 1.0
    private var currentDisplayZoom: CGFloat = 1.0
    private var pinchStartZoom: CGFloat = 1.0
    private var recTimer: Timer?
    private var recStartTime: Date?

    // UI Elements
    private let previewContainer = UIView()
    private let previewLayer = AVCaptureVideoPreviewLayer()
    private let gridOverlay = GridOverlayView()
    private let focusBox = FocusReticleView()
    private let irisCurtain = UIView()
    private let flashBurstView = UIView()

    private let topBar = UIView()
    private let flashBtn = GlossyPillButton(title: "Auto", symbol: "bolt.fill")
    private let gridBtn = GlossyPillButton(title: "Grid", symbol: "grid")
    private let flipBtn = GlossyPillButton(title: nil, symbol: "arrow.triangle.2.circlepath.camera.fill")
    private let closeBtn = GlossyPillButton(title: nil, symbol: "xmark")

    private let recPill = UIView()
    private let recDot = UIView()
    private let recLabel = UILabel()

    private let zoomPill = UIStackView()
    private var zoomButtons: [(CGFloat, UIButton)] = []

    private let deck = UIView()
    private let deckGradient = CAGradientLayer()
    private let recProgressTrack = UIView()
    private let recProgressFill = UIView()
    private var recProgressWidth: NSLayoutConstraint?

    private let libBtn = UIButton(type: .system)
    private let shutterWell = UIView()
    private let shutterBtn = UIButton(type: .custom)
    private let shutterGrad = CAGradientLayer()
    private let shutterIcon = UIImageView()
    private let recDotInner = UIView()
    private let modeSwitch = UIControl()
    private let modeThumb = UIView()
    private var modeThumbLeft: NSLayoutConstraint?

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let medHaptic = UIImpactFeedbackGenerator(style: .medium)

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    init(allowVideo: Bool, onFinish: @escaping ([String: Any]) -> Void) {
        self.allowVideo = allowVideo
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.027, blue: 0.024, alpha: 1) // #090706
        setupUI()
        checkPermissionAndStart()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer.frame = previewContainer.bounds
        deckGradient.frame = deck.bounds
        shutterGrad.frame = shutterBtn.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        recTimer?.invalidate()
        let sess = session
        sessionQueue.async {
            if sess.isRunning { sess.stopRunning() }
        }
    }

    // MARK: - Build Classic 2011 iOS 5 Retrogram UI

    private func setupUI() {
        // 1. Top floating pill bar
        topBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topBar)

        flashBtn.addTarget(self, action: #selector(tapFlash), for: .touchUpInside)
        gridBtn.isActive = true
        gridBtn.addTarget(self, action: #selector(tapGrid), for: .touchUpInside)
        flipBtn.addTarget(self, action: #selector(tapFlip), for: .touchUpInside)
        closeBtn.addTarget(self, action: #selector(tapClose), for: .touchUpInside)

        let leftStack = UIStackView(arrangedSubviews: [flashBtn, gridBtn])
        leftStack.spacing = 8
        leftStack.translatesAutoresizingMaskIntoConstraints = false

        let rightStack = UIStackView(arrangedSubviews: [flipBtn, closeBtn])
        rightStack.spacing = 8
        rightStack.translatesAutoresizingMaskIntoConstraints = false

        topBar.addSubview(leftStack)
        topBar.addSubview(rightStack)

        // 2. Recording timer pill
        recPill.translatesAutoresizingMaskIntoConstraints = false
        recPill.backgroundColor = UIColor(red: 0.09, green: 0.055, blue: 0.043, alpha: 0.86)
        recPill.layer.cornerRadius = 14
        recPill.layer.borderWidth = 1
        recPill.layer.borderColor = UIColor(white: 1, alpha: 0.18).cgColor
        recPill.isHidden = true

        recDot.translatesAutoresizingMaskIntoConstraints = false
        recDot.backgroundColor = UIColor(red: 1.0, green: 0.26, blue: 0.31, alpha: 1)
        recDot.layer.cornerRadius = 4.5

        recLabel.translatesAutoresizingMaskIntoConstraints = false
        recLabel.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .bold)
        recLabel.textColor = UIColor(red: 1.0, green: 0.98, blue: 0.95, alpha: 1)
        recLabel.text = "00:00 / 00:15"

        recPill.addSubview(recDot)
        recPill.addSubview(recLabel)
        view.addSubview(recPill)

        // 3. Square 1:1 Viewfinder Stage
        previewContainer.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.backgroundColor = UIColor(red: 0.05, green: 0.04, blue: 0.03, alpha: 1)
        previewContainer.clipsToBounds = true
        previewContainer.layer.borderWidth = 0.5
        previewContainer.layer.borderColor = UIColor(red: 1.0, green: 0.94, blue: 0.88, alpha: 0.14).cgColor
        view.addSubview(previewContainer)

        previewLayer.session = session
        previewLayer.videoGravity = .resizeAspectFill
        previewContainer.layer.addSublayer(previewLayer)

        gridOverlay.translatesAutoresizingMaskIntoConstraints = false
        gridOverlay.isUserInteractionEnabled = false
        previewContainer.addSubview(gridOverlay)

        focusBox.frame = CGRect(x: 0, y: 0, width: 68, height: 68)
        focusBox.alpha = 0
        focusBox.isUserInteractionEnabled = false
        previewContainer.addSubview(focusBox)

        // Classic optical zoom pill (0.5x | 1x | 2x)
        zoomPill.translatesAutoresizingMaskIntoConstraints = false
        zoomPill.axis = .horizontal
        zoomPill.spacing = 2
        zoomPill.layoutMargins = UIEdgeInsets(top: 3, left: 3, bottom: 3, right: 3)
        zoomPill.isLayoutMarginsRelativeArrangement = true
        zoomPill.backgroundColor = UIColor(red: 0.07, green: 0.05, blue: 0.04, alpha: 0.76)
        zoomPill.layer.cornerRadius = 15
        zoomPill.layer.borderWidth = 1
        zoomPill.layer.borderColor = UIColor(red: 1.0, green: 0.94, blue: 0.88, alpha: 0.18).cgColor
        previewContainer.addSubview(zoomPill)

        // Shutter iris curtain
        irisCurtain.translatesAutoresizingMaskIntoConstraints = false
        irisCurtain.backgroundColor = UIColor(red: 0.09, green: 0.07, blue: 0.055, alpha: 1)
        irisCurtain.isUserInteractionEnabled = false
        irisCurtain.alpha = 1
        previewContainer.addSubview(irisCurtain)

        let tapFocus = UITapGestureRecognizer(target: self, action: #selector(handleTapFocus(_:)))
        previewContainer.addGestureRecognizer(tapFocus)
        let pinchZoom = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        previewContainer.addGestureRecognizer(pinchZoom)

        // 4. Bottom 2011 iOS 5 Brushed Dark-Espresso Metallic Deck
        deck.translatesAutoresizingMaskIntoConstraints = false
        deckGradient.colors = [
            UIColor(red: 0.34, green: 0.26, blue: 0.20, alpha: 1).cgColor,
            UIColor(red: 0.22, green: 0.16, blue: 0.12, alpha: 1).cgColor,
            UIColor(red: 0.14, green: 0.10, blue: 0.08, alpha: 1).cgColor,
            UIColor(red: 0.08, green: 0.06, blue: 0.045, alpha: 1).cgColor,
        ]
        deckGradient.locations = [0.0, 0.12, 0.52, 1.0]
        deck.layer.addSublayer(deckGradient)
        view.addSubview(deck)

        let deckTopLine = UIView()
        deckTopLine.translatesAutoresizingMaskIntoConstraints = false
        deckTopLine.backgroundColor = UIColor(red: 0.88, green: 0.76, blue: 0.64, alpha: 0.36)
        deck.addSubview(deckTopLine)

        recProgressTrack.translatesAutoresizingMaskIntoConstraints = false
        recProgressTrack.backgroundColor = UIColor(white: 1, alpha: 0.14)
        recProgressTrack.isHidden = true
        recProgressFill.translatesAutoresizingMaskIntoConstraints = false
        recProgressFill.backgroundColor = UIColor(red: 0.92, green: 0.36, blue: 0.38, alpha: 1)
        recProgressTrack.addSubview(recProgressFill)
        deck.addSubview(recProgressTrack)

        // Left: Photo Library framed instant-print button
        libBtn.translatesAutoresizingMaskIntoConstraints = false
        libBtn.setImage(UIImage(systemName: "photo.on.rectangle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold)), for: .normal)
        libBtn.tintColor = UIColor(red: 0.95, green: 0.91, blue: 0.85, alpha: 1)
        libBtn.backgroundColor = UIColor(red: 0.24, green: 0.18, blue: 0.14, alpha: 1)
        libBtn.layer.cornerRadius = 9
        libBtn.layer.borderWidth = 1.5
        libBtn.layer.borderColor = UIColor(red: 0.92, green: 0.83, blue: 0.74, alpha: 0.42).cgColor
        libBtn.addTarget(self, action: #selector(tapLibrary), for: .touchUpInside)
        deck.addSubview(libBtn)

        // Center: ICONIC 2011 iOS 5 Raised Brushed-Metallic Oval/Pill Shutter Button
        shutterWell.translatesAutoresizingMaskIntoConstraints = false
        shutterWell.backgroundColor = UIColor(red: 0.06, green: 0.045, blue: 0.035, alpha: 1)
        shutterWell.layer.cornerRadius = 27
        shutterWell.layer.borderWidth = 1
        shutterWell.layer.borderColor = UIColor(red: 1.0, green: 0.94, blue: 0.88, alpha: 0.18).cgColor
        deck.addSubview(shutterWell)

        shutterBtn.translatesAutoresizingMaskIntoConstraints = false
        shutterBtn.layer.cornerRadius = 23
        shutterBtn.clipsToBounds = true
        shutterBtn.layer.borderWidth = 1
        shutterBtn.layer.borderColor = UIColor(red: 0.12, green: 0.08, blue: 0.06, alpha: 1).cgColor
        shutterGrad.colors = [
            UIColor(red: 1.0, green: 0.98, blue: 0.95, alpha: 1).cgColor,
            UIColor(red: 0.93, green: 0.89, blue: 0.84, alpha: 1).cgColor,
            UIColor(red: 0.81, green: 0.75, blue: 0.68, alpha: 1).cgColor,
            UIColor(red: 0.90, green: 0.85, blue: 0.79, alpha: 1).cgColor,
        ]
        shutterGrad.locations = [0.0, 0.47, 0.51, 1.0]
        shutterBtn.layer.insertSublayer(shutterGrad, at: 0)
        shutterBtn.addTarget(self, action: #selector(tapShutter), for: .touchUpInside)
        shutterWell.addSubview(shutterBtn)

        shutterIcon.translatesAutoresizingMaskIntoConstraints = false
        shutterIcon.image = UIImage(systemName: "camera.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .bold))
        shutterIcon.tintColor = UIColor(red: 0.18, green: 0.13, blue: 0.09, alpha: 1)
        shutterIcon.isUserInteractionEnabled = false
        shutterBtn.addSubview(shutterIcon)

        recDotInner.translatesAutoresizingMaskIntoConstraints = false
        recDotInner.backgroundColor = UIColor(red: 0.85, green: 0.15, blue: 0.21, alpha: 1)
        recDotInner.layer.cornerRadius = 9
        recDotInner.layer.borderWidth = 1
        recDotInner.layer.borderColor = UIColor(red: 0.42, green: 0.05, blue: 0.08, alpha: 0.7).cgColor
        recDotInner.isUserInteractionEnabled = false
        recDotInner.isHidden = true
        shutterBtn.addSubview(recDotInner)

        // Right: ICONIC 2011 iOS 5 Sliding Photo / Video Mode Switch
        modeSwitch.translatesAutoresizingMaskIntoConstraints = false
        modeSwitch.backgroundColor = UIColor(red: 0.08, green: 0.06, blue: 0.045, alpha: 1)
        modeSwitch.layer.cornerRadius = 15
        modeSwitch.layer.borderWidth = 1
        modeSwitch.layer.borderColor = UIColor(red: 1.0, green: 0.94, blue: 0.88, alpha: 0.22).cgColor
        modeSwitch.isHidden = !allowVideo
        modeSwitch.addTarget(self, action: #selector(tapModeSwitch), for: .touchUpInside)
        deck.addSubview(modeSwitch)

        let camGlyph = UIImageView(image: UIImage(systemName: "camera.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)))
        camGlyph.tintColor = UIColor(red: 1.0, green: 0.96, blue: 0.91, alpha: 0.58)
        camGlyph.translatesAutoresizingMaskIntoConstraints = false
        let vidGlyph = UIImageView(image: UIImage(systemName: "video.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)))
        vidGlyph.tintColor = UIColor(red: 1.0, green: 0.96, blue: 0.91, alpha: 0.58)
        vidGlyph.translatesAutoresizingMaskIntoConstraints = false

        modeThumb.translatesAutoresizingMaskIntoConstraints = false
        modeThumb.backgroundColor = UIColor(red: 0.90, green: 0.85, blue: 0.78, alpha: 1)
        modeThumb.layer.cornerRadius = 12
        modeThumb.layer.borderWidth = 1
        modeThumb.layer.borderColor = UIColor(red: 0.12, green: 0.08, blue: 0.06, alpha: 1).cgColor
        modeThumb.isUserInteractionEnabled = false

        modeSwitch.addSubview(camGlyph)
        modeSwitch.addSubview(vidGlyph)
        modeSwitch.addSubview(modeThumb)

        // Screen flash overlay (for front selfie flash)
        flashBurstView.translatesAutoresizingMaskIntoConstraints = false
        flashBurstView.backgroundColor = UIColor(red: 1.0, green: 0.98, blue: 0.93, alpha: 1)
        flashBurstView.alpha = 0
        flashBurstView.isUserInteractionEnabled = false
        view.addSubview(flashBurstView)

        let thumbLeft = modeThumb.leadingAnchor.constraint(equalTo: modeSwitch.leadingAnchor, constant: 2.5)
        modeThumbLeft = thumbLeft
        let progW = recProgressFill.widthAnchor.constraint(equalToConstant: 0)
        recProgressWidth = progW

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            topBar.heightAnchor.constraint(equalToConstant: 36),

            leftStack.leadingAnchor.constraint(equalTo: topBar.leadingAnchor),
            leftStack.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            rightStack.trailingAnchor.constraint(equalTo: topBar.trailingAnchor),
            rightStack.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            recPill.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 8),
            recPill.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            recPill.heightAnchor.constraint(equalToConstant: 28),
            recDot.leadingAnchor.constraint(equalTo: recPill.leadingAnchor, constant: 10),
            recDot.centerYAnchor.constraint(equalTo: recPill.centerYAnchor),
            recDot.widthAnchor.constraint(equalToConstant: 9),
            recDot.heightAnchor.constraint(equalToConstant: 9),
            recLabel.leadingAnchor.constraint(equalTo: recDot.trailingAnchor, constant: 7),
            recLabel.trailingAnchor.constraint(equalTo: recPill.trailingAnchor, constant: -11),
            recLabel.centerYAnchor.constraint(equalTo: recPill.centerYAnchor),

            previewContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            previewContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            previewContainer.heightAnchor.constraint(equalTo: previewContainer.widthAnchor),
            previewContainer.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -18),

            gridOverlay.topAnchor.constraint(equalTo: previewContainer.topAnchor),
            gridOverlay.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor),
            gridOverlay.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor),
            gridOverlay.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor),

            irisCurtain.topAnchor.constraint(equalTo: previewContainer.topAnchor),
            irisCurtain.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor),
            irisCurtain.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor),
            irisCurtain.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor),

            zoomPill.centerXAnchor.constraint(equalTo: previewContainer.centerXAnchor),
            zoomPill.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor, constant: -12),
            zoomPill.heightAnchor.constraint(equalToConstant: 30),

            deck.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            deck.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            deck.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            deck.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -82),

            deckTopLine.topAnchor.constraint(equalTo: deck.topAnchor),
            deckTopLine.leadingAnchor.constraint(equalTo: deck.leadingAnchor),
            deckTopLine.trailingAnchor.constraint(equalTo: deck.trailingAnchor),
            deckTopLine.heightAnchor.constraint(equalToConstant: 1),

            recProgressTrack.topAnchor.constraint(equalTo: deck.topAnchor),
            recProgressTrack.leadingAnchor.constraint(equalTo: deck.leadingAnchor),
            recProgressTrack.trailingAnchor.constraint(equalTo: deck.trailingAnchor),
            recProgressTrack.heightAnchor.constraint(equalToConstant: 3),
            recProgressFill.topAnchor.constraint(equalTo: recProgressTrack.topAnchor),
            recProgressFill.bottomAnchor.constraint(equalTo: recProgressTrack.bottomAnchor),
            recProgressFill.leadingAnchor.constraint(equalTo: recProgressTrack.leadingAnchor),
            progW,

            shutterWell.centerXAnchor.constraint(equalTo: deck.centerXAnchor),
            shutterWell.topAnchor.constraint(equalTo: deck.topAnchor, constant: 13),
            shutterWell.widthAnchor.constraint(equalToConstant: 96),
            shutterWell.heightAnchor.constraint(equalToConstant: 54),

            shutterBtn.centerXAnchor.constraint(equalTo: shutterWell.centerXAnchor),
            shutterBtn.centerYAnchor.constraint(equalTo: shutterWell.centerYAnchor),
            shutterBtn.widthAnchor.constraint(equalToConstant: 88),
            shutterBtn.heightAnchor.constraint(equalToConstant: 46),

            shutterIcon.centerXAnchor.constraint(equalTo: shutterBtn.centerXAnchor),
            shutterIcon.centerYAnchor.constraint(equalTo: shutterBtn.centerYAnchor),

            recDotInner.centerXAnchor.constraint(equalTo: shutterBtn.centerXAnchor),
            recDotInner.centerYAnchor.constraint(equalTo: shutterBtn.centerYAnchor),
            recDotInner.widthAnchor.constraint(equalToConstant: 18),
            recDotInner.heightAnchor.constraint(equalToConstant: 18),

            libBtn.leadingAnchor.constraint(equalTo: deck.leadingAnchor, constant: 20),
            libBtn.centerYAnchor.constraint(equalTo: shutterWell.centerYAnchor),
            libBtn.widthAnchor.constraint(equalToConstant: 44),
            libBtn.heightAnchor.constraint(equalToConstant: 44),

            modeSwitch.trailingAnchor.constraint(equalTo: deck.trailingAnchor, constant: -20),
            modeSwitch.centerYAnchor.constraint(equalTo: shutterWell.centerYAnchor),
            modeSwitch.widthAnchor.constraint(equalToConstant: 68),
            modeSwitch.heightAnchor.constraint(equalToConstant: 30),

            camGlyph.leadingAnchor.constraint(equalTo: modeSwitch.leadingAnchor, constant: 9),
            camGlyph.centerYAnchor.constraint(equalTo: modeSwitch.centerYAnchor),
            vidGlyph.trailingAnchor.constraint(equalTo: modeSwitch.trailingAnchor, constant: -9),
            vidGlyph.centerYAnchor.constraint(equalTo: modeSwitch.centerYAnchor),

            thumbLeft,
            modeThumb.centerYAnchor.constraint(equalTo: modeSwitch.centerYAnchor),
            modeThumb.widthAnchor.constraint(equalToConstant: 31),
            modeThumb.heightAnchor.constraint(equalToConstant: 24),

            flashBurstView.topAnchor.constraint(equalTo: view.topAnchor),
            flashBurstView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            flashBurstView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            flashBurstView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    // MARK: - Camera Permissions & AVFoundation Setup

    private func checkPermissionAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSession(position: .back, withAudio: false)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    guard let self else { return }
                    if granted { self.configureSession(position: .back, withAudio: false) }
                    else { self.showPermissionAlert() }
                }
            }
        default:
            showPermissionAlert()
        }
    }

    private func showPermissionAlert() {
        let alert = UIAlertController(
            title: "Camera Access Needed",
            message: "Enable Camera access for Retrogram in iPhone Settings to shoot photos and videos.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Settings", style: .default) { _ in
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            self.finish(with: ["kind": "cancel"])
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in
            self.finish(with: ["kind": "cancel"])
        })
        present(alert, animated: true)
    }

    private nonisolated static func bestCamera(for position: AVCaptureDevice.Position) -> (device: AVCaptureDevice, hasUltraWide: Bool, wideFactor: CGFloat)? {
        if position == .back {
            let types: [AVCaptureDevice.DeviceType] = [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
            let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .back)
            if let dev = discovery.devices.first {
                let isMultiWide = dev.deviceType == .builtInTripleCamera || dev.deviceType == .builtInDualWideCamera
                let wideFactor: CGFloat = isMultiWide ? CGFloat(dev.virtualDeviceSwitchOverVideoZoomFactors.first?.doubleValue ?? 2.0) : 1.0
                return (dev, isMultiWide, wideFactor)
            }
        }
        if let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) {
            return (dev, false, 1.0)
        }
        return nil
    }

    private func configureSession(position: AVCaptureDevice.Position, withAudio: Bool) {
        self.position = position
        let sess = session
        let pOut = photoOutput
        let mOut = movieOutput
        let oldV = videoInput
        let oldA = audioInput
        let videoPreset = isVideoMode

        sessionQueue.async {
            sess.beginConfiguration()
            sess.sessionPreset = videoPreset ? .hd1280x720 : .photo

            if let oldV { sess.removeInput(oldV) }
            if let oldA { sess.removeInput(oldA) }

            var newV: AVCaptureDeviceInput?
            var newA: AVCaptureDeviceInput?
            var foundUW = false
            var foundWide: CGFloat = 1.0

            if let pick = Self.bestCamera(for: position),
               let vIn = try? AVCaptureDeviceInput(device: pick.device),
               sess.canAddInput(vIn) {
                sess.addInput(vIn)
                newV = vIn
                foundUW = pick.hasUltraWide
                foundWide = pick.wideFactor
                try? pick.device.lockForConfiguration()
                pick.device.videoZoomFactor = min(pick.device.activeFormat.videoMaxZoomFactor, foundWide)
                pick.device.unlockForConfiguration()
            }

            if withAudio,
               let mic = AVCaptureDevice.default(for: .audio),
               let aIn = try? AVCaptureDeviceInput(device: mic),
               sess.canAddInput(aIn) {
                sess.addInput(aIn)
                newA = aIn
            }

            if !sess.outputs.contains(pOut), sess.canAddOutput(pOut) {
                sess.addOutput(pOut)
                pOut.isHighResolutionCaptureEnabled = true
            }
            if !sess.outputs.contains(mOut), sess.canAddOutput(mOut) {
                sess.addOutput(mOut)
                mOut.maxRecordedDuration = CMTime(seconds: 15.0, preferredTimescale: 600)
            }

            sess.commitConfiguration()
            if !sess.isRunning { sess.startRunning() }

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.videoInput = newV
                self.audioInput = newA
                self.hasUltraWide = foundUW
                self.wideZoomFactor = foundWide
                self.currentDisplayZoom = 1.0
                self.rebuildZoomPills()
                UIView.animate(withDuration: 0.22) { self.irisCurtain.alpha = 0 }
            }
        }
    }

    private func rebuildZoomPills() {
        zoomPill.arrangedSubviews.forEach { $0.removeFromSuperview() }
        zoomButtons = []
        let options: [(CGFloat, String)] = hasUltraWide
            ? [(0.5, "0.5×"), (1.0, "1×"), (2.0, "2×")]
            : [(1.0, "1×"), (2.0, "2×")]

        for (zVal, title) in options {
            let btn = UIButton(type: .custom)
            btn.setTitle(title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 11, weight: .bold)
            btn.layer.cornerRadius = 12
            btn.contentEdgeInsets = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
            btn.tag = Int(round(zVal * 10))
            btn.addTarget(self, action: #selector(tapZoomPreset(_:)), for: .touchUpInside)
            zoomPill.addArrangedSubview(btn)
            zoomButtons.append((zVal, btn))
        }
        highlightZoomButton()
    }

    private func highlightZoomButton() {
        for (zVal, btn) in zoomButtons {
            let on = abs(zVal - currentDisplayZoom) < 0.22
            btn.backgroundColor = on ? UIColor(red: 0.67, green: 0.45, blue: 0.32, alpha: 1) : .clear
            btn.setTitleColor(on ? UIColor(red: 1, green: 0.98, blue: 0.95, alpha: 1) : UIColor(white: 1, alpha: 0.78), for: .normal)
        }
    }

    private func setDisplayZoom(_ displayZoom: CGFloat) {
        guard let dev = videoInput?.device else { return }
        let minDisplay: CGFloat = hasUltraWide ? 0.5 : 1.0
        let clampedDisplay = max(minDisplay, min(5.0, displayZoom))
        let hwFactor = max(1.0, min(dev.activeFormat.videoMaxZoomFactor, clampedDisplay * wideZoomFactor))
        currentDisplayZoom = hwFactor / wideZoomFactor
        try? dev.lockForConfiguration()
        dev.videoZoomFactor = hwFactor
        dev.unlockForConfiguration()
        highlightZoomButton()
    }

    // MARK: - Actions & Gestures

    @objc private func tapClose() {
        lightHaptic.impactOccurred()
        finish(with: ["kind": "cancel"])
    }

    @objc private func tapLibrary() {
        lightHaptic.impactOccurred()
        finish(with: ["kind": "library"])
    }

    @objc private func tapFlash() {
        lightHaptic.impactOccurred()
        switch flashMode {
        case .auto:
            flashMode = .on
            flashBtn.setLabel("On")
            flashBtn.isActive = true
        case .on:
            flashMode = .off
            flashBtn.setLabel("Off")
            flashBtn.isActive = false
        default:
            flashMode = .auto
            flashBtn.setLabel("Auto")
            flashBtn.isActive = false
        }
        if isRecording { setTorch(flashMode == .on) }
    }

    @objc private func tapGrid() {
        lightHaptic.impactOccurred()
        showGrid.toggle()
        gridBtn.isActive = showGrid
        gridOverlay.isHidden = !showGrid
    }

    @objc private func tapFlip() {
        guard !isRecording else { return }
        lightHaptic.impactOccurred()
        UIView.animate(withDuration: 0.14) { self.irisCurtain.alpha = 1 }
        let nextPos: AVCaptureDevice.Position = (position == .back) ? .front : .back
        configureSession(position: nextPos, withAudio: isVideoMode)
    }

    @objc private func tapZoomPreset(_ sender: UIButton) {
        lightHaptic.impactOccurred()
        setDisplayZoom(CGFloat(sender.tag) / 10.0)
    }

    @objc private func handlePinch(_ gr: UIPinchGestureRecognizer) {
        if gr.state == .began { pinchStartZoom = currentDisplayZoom }
        else if gr.state == .changed { setDisplayZoom(pinchStartZoom * gr.scale) }
    }

    @objc private func handleTapFocus(_ gr: UITapGestureRecognizer) {
        let pt = gr.location(in: previewContainer)
        if zoomPill.frame.insetBy(dx: -8, dy: -8).contains(pt) { return }
        lightHaptic.impactOccurred()
        focusBox.animate(at: pt)

        let devPt = previewLayer.captureDevicePointConverted(fromLayerPoint: pt)
        guard let dev = videoInput?.device else { return }
        try? dev.lockForConfiguration()
        if dev.isFocusPointOfInterestSupported {
            dev.focusPointOfInterest = devPt
            dev.focusMode = .continuousAutoFocus
        }
        if dev.isExposurePointOfInterestSupported {
            dev.exposurePointOfInterest = devPt
            dev.exposureMode = .continuousAutoExposure
        }
        dev.unlockForConfiguration()
    }

    @objc private func tapModeSwitch() {
        guard allowVideo, !isRecording else { return }
        lightHaptic.impactOccurred()
        isVideoMode.toggle()
        modeThumbLeft?.constant = isVideoMode ? 34.5 : 2.5
        shutterIcon.isHidden = isVideoMode
        recDotInner.isHidden = !isVideoMode
        UIView.animate(withDuration: 0.22, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0.4) {
            self.modeSwitch.layoutIfNeeded()
        }
        configureSession(position: position, withAudio: isVideoMode)
    }

    @objc private func tapShutter() {
        medHaptic.impactOccurred()
        if isVideoMode {
            if isRecording { stopVideoRecording() }
            else { startVideoRecording() }
        } else {
            captureStillPhoto()
        }
    }

    private func setTorch(_ on: Bool) {
        guard position == .back, let dev = videoInput?.device, dev.hasTorch else { return }
        try? dev.lockForConfiguration()
        dev.torchMode = on ? .on : .off
        dev.unlockForConfiguration()
    }

    // MARK: - Still Capture (Full Apple HDR / Photonic Engine + 960x960 Square Crop)

    private func captureStillPhoto() {
        shutterBtn.isEnabled = false
        let useFrontScreenFlash = (position == .front && flashMode == .on)

        let fire = { [weak self] in
            guard let self else { return }
            let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            if self.position == .back, self.photoOutput.supportedFlashModes.contains(self.flashMode) {
                settings.flashMode = self.flashMode
            }
            // Classic 2011 iOS 5 quick iris blink
            UIView.animate(withDuration: 0.08, animations: { self.irisCurtain.alpha = 0.92 }) { _ in
                UIView.animate(withDuration: 0.14) { self.irisCurtain.alpha = 0 }
            }
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }

        if useFrontScreenFlash {
            flashBurstView.alpha = 0.96
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                fire()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                    UIView.animate(withDuration: 0.18) { self.flashBurstView.alpha = 0 }
                }
            }
        } else {
            fire()
        }
    }

    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = photo.fileDataRepresentation()
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.shutterBtn.isEnabled = true
            guard error == nil, let raw = data, let img = UIImage(data: raw) else {
                self.finish(with: ["kind": "cancel"])
                return
            }
            let squared = Self.cropCenterSquare(img, mirror: self.position == .front, targetSize: 1080)
            guard let jpg = squared.jpegData(compressionQuality: 0.86) else {
                self.finish(with: ["kind": "cancel"])
                return
            }
            self.finish(with: [
                "kind": "image",
                "mime": "image/jpeg",
                "data": jpg.base64EncodedString(),
            ])
        }
    }

    private static func cropCenterSquare(_ image: UIImage, mirror: Bool, targetSize: CGFloat) -> UIImage {
        let size = image.size
        let side = min(size.width, size.height)
        let scale = targetSize / side
        let drawW = size.width * scale
        let drawH = size.height * scale
        let ox = (targetSize - drawW) / 2.0
        let oy = (targetSize - drawH) / 2.0

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: targetSize, height: targetSize), format: fmt)
        return renderer.image { ctx in
            if mirror {
                ctx.cgContext.translateBy(x: targetSize, y: 0)
                ctx.cgContext.scaleBy(x: -1, y: 1)
            }
            image.draw(in: CGRect(x: ox, y: oy, width: drawW, height: drawH))
        }
    }

    // MARK: - 15s Hardware Video Recording

    private func startVideoRecording() {
        guard !isRecording else { return }
        if flashMode == .on { setTorch(true) }
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("rg-vid-\(UUID().uuidString).mp4")
        try? FileManager.default.removeItem(at: outURL)

        isRecording = true
        recStartTime = Date()
        recPill.isHidden = false
        recProgressTrack.isHidden = false
        recProgressWidth?.constant = 0
        recLabel.text = "00:00 / 00:15"
        UIView.animate(withDuration: 0.16) {
            self.recDotInner.layer.cornerRadius = 4
            self.recDotInner.transform = CGAffineTransform(scaleX: 0.85, y: 0.85)
        }

        movieOutput.startRecording(to: outURL, recordingDelegate: self)
        recTimer?.invalidate()
        recTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let start = self.recStartTime, self.isRecording else { return }
                let sec = Date().timeIntervalSince(start)
                let clamped = min(15.0, sec)
                self.recLabel.text = String(format: "00:%02d / 00:15", Int(clamped))
                self.recProgressWidth?.constant = self.deck.bounds.width * CGFloat(clamped / 15.0)
                if sec >= 15.0 { self.stopVideoRecording() }
            }
        }
    }

    private func stopVideoRecording() {
        guard isRecording else { return }
        isRecording = false
        recTimer?.invalidate()
        setTorch(false)
        recPill.isHidden = true
        recProgressTrack.isHidden = true
        UIView.animate(withDuration: 0.16) {
            self.recDotInner.layer.cornerRadius = 9
            self.recDotInner.transform = .identity
        }
        if movieOutput.isRecording { movieOutput.stopRecording() }
    }

    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                                from connections: [AVCaptureConnection], error: Error?) {
        let data = try? Data(contentsOf: outputFileURL)
        try? FileManager.default.removeItem(at: outputFileURL)
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isRecording = false
            self.recTimer?.invalidate()
            guard let bytes = data, bytes.count > 2048 else {
                self.finish(with: ["kind": "cancel"])
                return
            }
            self.finish(with: [
                "kind": "video",
                "mime": "video/mp4",
                "data": bytes.base64EncodedString(),
            ])
        }
    }

    private func finish(with payload: [String: Any]) {
        guard !didFinish else { return }
        didFinish = true
        recTimer?.invalidate()
        setTorch(false)
        let sess = session
        sessionQueue.async {
            if sess.isRunning { sess.stopRunning() }
        }
        dismiss(animated: true) { [onFinish] in
            onFinish(payload)
        }
    }
}

// MARK: - 2011 iOS 5 Camera Helper Views

private final class GlossyPillButton: UIButton {
    private let grad = CAGradientLayer()
    var isActive: Bool = false { didSet { updateStyle() } }

    init(title: String?, symbol: String) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        layer.cornerRadius = 16
        clipsToBounds = true
        layer.borderWidth = 1
        layer.insertSublayer(grad, at: 0)

        let cfg = UIImage.SymbolConfiguration(pointSize: 12.5, weight: .bold)
        setImage(UIImage(systemName: symbol, withConfiguration: cfg), for: .normal)
        tintColor = UIColor(red: 1.0, green: 0.98, blue: 0.95, alpha: 1)
        setTitleColor(UIColor(red: 1.0, green: 0.98, blue: 0.95, alpha: 1), for: .normal)
        titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)

        if let title {
            setTitle(" \(title)", for: .normal)
            contentEdgeInsets = UIEdgeInsets(top: 0, left: 11, bottom: 0, right: 11)
        } else {
            widthAnchor.constraint(equalToConstant: 34).isActive = true
        }
        heightAnchor.constraint(equalToConstant: 32).isActive = true
        updateStyle()
    }

    required init?(coder: NSCoder) { fatalError() }

    func setLabel(_ text: String) {
        setTitle(" \(text)", for: .normal)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        grad.frame = bounds
    }

    private func updateStyle() {
        if isActive {
            grad.colors = [
                UIColor(red: 0.79, green: 0.61, blue: 0.48, alpha: 0.96).cgColor,
                UIColor(red: 0.56, green: 0.37, blue: 0.25, alpha: 0.96).cgColor,
                UIColor(red: 0.45, green: 0.29, blue: 0.19, alpha: 0.98).cgColor,
            ]
            layer.borderColor = UIColor(red: 0.88, green: 0.72, blue: 0.58, alpha: 0.88).cgColor
        } else {
            grad.colors = [
                UIColor(red: 0.36, green: 0.28, blue: 0.22, alpha: 0.78).cgColor,
                UIColor(red: 0.17, green: 0.12, blue: 0.09, alpha: 0.86).cgColor,
                UIColor(red: 0.12, green: 0.09, blue: 0.06, alpha: 0.92).cgColor,
            ]
            layer.borderColor = UIColor(red: 1.0, green: 0.94, blue: 0.88, alpha: 0.24).cgColor
        }
    }
}

private final class GridOverlayView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.setStrokeColor(UIColor(red: 1.0, green: 0.96, blue: 0.91, alpha: 0.36).cgColor)
        ctx.setLineWidth(0.75)
        for i in 1...2 {
            let x = rect.width * CGFloat(i) / 3.0
            let y = rect.height * CGFloat(i) / 3.0
            ctx.move(to: CGPoint(x: x, y: 0)); ctx.addLine(to: CGPoint(x: x, y: rect.height))
            ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: rect.width, y: y))
        }
        ctx.strokePath()
    }
}

private final class FocusReticleView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let color = UIColor(red: 0.91, green: 0.72, blue: 0.53, alpha: 1) // warm caramel gold
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(1.8)
        let box = rect.insetBy(dx: 1, dy: 1)
        ctx.stroke(box)
        let t: CGFloat = 6
        let midX = box.midX, midY = box.midY
        ctx.move(to: CGPoint(x: midX, y: box.minY)); ctx.addLine(to: CGPoint(x: midX, y: box.minY + t))
        ctx.move(to: CGPoint(x: midX, y: box.maxY)); ctx.addLine(to: CGPoint(x: midX, y: box.maxY - t))
        ctx.move(to: CGPoint(x: box.minX, y: midY)); ctx.addLine(to: CGPoint(x: box.minX + t, y: midY))
        ctx.move(to: CGPoint(x: box.maxX, y: midY)); ctx.addLine(to: CGPoint(x: box.maxX - t, y: midY))
        ctx.strokePath()
    }

    func animate(at point: CGPoint) {
        layer.removeAllAnimations()
        center = point
        transform = CGAffineTransform(scaleX: 1.45, y: 1.45)
        alpha = 0
        UIView.animate(withDuration: 0.18, animations: {
            self.transform = .identity
            self.alpha = 1
        }) { _ in
            UIView.animate(withDuration: 0.14, delay: 0.08, options: [.autoreverse], animations: {
                self.alpha = 0.45
            }) { _ in
                UIView.animate(withDuration: 0.25, delay: 0.45, animations: {
                    self.alpha = 0
                })
            }
        }
    }
}
