// Retrogram for iPhone (v3.0 — Future-Proof Native Engine):
// Sideload ONCE and iterate over-the-air via https://retrogramapp.github.io/!
// Built-in iOS 16+ Native Subsystems exposed to JS (window.__rgNative):
//  1. Live Underlay AVFoundation Triple-Lens Camera Engine (0.5x/1x/2x/3x, smooth zoom, focus, flash/torch,
//     HDR still capture, 15s MP4 video recording) rendered directly behind transparent WKWebView
//     so 100% of Camera UI can be redesigned over-the-air with ZERO re-sideloads!
//  2. Full Headless PhotoKit Bridge (list all iPhone Albums, paginated Recents/Album thumbnails,
//     latest photo thumb, high-res JPEG/MP4 export, limited-library picker, direct Save to Photos)
//     so Gallery & Album Picker UI can be redesigned over-the-air with ZERO re-sideloads!
//  3. Standalone Native Camera & Gallery ViewControllers (kept for backward compatibility)
//  4. Native AAC Voice Note Recorder + live mic metering (for DM voice messages)
//  5. Native Local Notifications + Home Screen App Icon Badge counter (UserNotifications)
//  6. Rich Native Share Sheet (text, URLs, AND image/video files via AirDrop/iMessage/etc.)
//  7. Native GPS + Apple CLGeocoder place lookup (CoreLocation)
//  8. Native Contacts Invite Picker (ContactsUI — zero full-contacts permission needed)
//  9. Native Face ID / Touch ID Biometric Lock (LocalAuthentication)
// 10. In-App Safari Sheet (SafariServices), Native Clipboard, Full Haptics Palette,
//     Dynamic Status Bar, Screen Keep-Awake, Clean iMessage Keyboard, App Lifecycle & retrogram:// Deep Links!

import UIKit
import WebKit
import AVFoundation
import Photos
import PhotosUI
import UserNotifications
import CoreLocation
import SafariServices
import ContactsUI
import LocalAuthentication
import ObjectiveC.runtime

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    private weak var rootVC: WebViewController?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let vc = WebViewController()
        self.rootVC = vc
        UNUserNotificationCenter.current().delegate = vc
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = vc
        window.makeKeyAndVisible()
        self.window = window
        return true
    }

    func application(_ app: UIApplication, open url: URL,
                     options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        rootVC?.handleDeepLink(url)
        return true
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        rootVC?.notifyLifecycle("foreground")
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        rootVC?.notifyLifecycle("background")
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
final class WebViewController: UIViewController, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler, UNUserNotificationCenterDelegate {
    private static let appURL = URL(string: "https://retrogramapp.github.io/")!
    private var rootContainer: UIView!
    private var underlayCameraView: UIView!
    private var webView: CleanKeyboardWebView!
    private var offlineOverlay: UIView?
    private var pendingDeepLink: String?
    private var currentStatusBarStyle: UIStatusBarStyle = .lightContent
    private var underlayCamActive = false

    // Modular Native Subsystems (all ready on demand, zero overhead when idle)
    private lazy var underlayCamera = UnderlayCameraEngine(container: underlayCameraView)
    private lazy var photoKitBridge = NativePhotoKitBridge()
    private lazy var voiceRecorder = NativeVoiceRecorder()
    private lazy var locationBridge = NativeLocationBridge()
    private var contactPickerHelper: NativeContactPickerHelper?

    // Full iOS Haptics Palette
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let heavyImpact = UIImpactFeedbackGenerator(style: .heavy)
    private let rigidImpact = UIImpactFeedbackGenerator(style: .rigid)
    private let softImpact = UIImpactFeedbackGenerator(style: .soft)
    private let selectionFeedback = UISelectionFeedbackGenerator()
    private let notifyFeedback = UINotificationFeedbackGenerator()

    private var adaptiveBg: UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.078, green: 0.078, blue: 0.082, alpha: 1) // #141415 charcoal
                : UIColor(red: 0.925, green: 0.894, blue: 0.847, alpha: 1) // #ece4d8 cream linen
        }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { currentStatusBarStyle }

    override func loadView() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(self, name: "retrogram")

        let initJS = """
        document.documentElement.classList.add('native-ios');
        window.__rgNativeCamera=true;
        window.__rgNativeSavePhotos=true;
        window.__rgNativeGalleryPicker=true;
        window.__rgNative={
          version:'3.0',
          build:'9',
          capabilities:[
            'underlayCamera','nativeCamera','photokit','nativeGallery','saveToPhotos',
            'voiceRecorder','haptics','shareFiles','clipboard','localNotifications',
            'badgeCount','location','contacts','biometrics','inAppBrowser',
            'statusBar','keepAwake','deepLinks','lifecycle','reload'
          ]
        };
        """
        config.userContentController.addUserScript(WKUserScript(
            source: initJS,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))

        let container = UIView(frame: UIScreen.main.bounds)
        container.backgroundColor = adaptiveBg

        let camLayerHost = UIView(frame: container.bounds)
        camLayerHost.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        camLayerHost.backgroundColor = .black
        camLayerHost.isHidden = true
        container.addSubview(camLayerHost)

        let webView = CleanKeyboardWebView(frame: container.bounds, configuration: config)
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.scrollsToTop = true
        webView.scrollView.keyboardDismissMode = .interactive
        webView.allowsBackForwardNavigationGestures = true
        webView.hideKeyboardAccessoryBar()
        webView.isOpaque = false
        webView.backgroundColor = adaptiveBg
        webView.scrollView.backgroundColor = adaptiveBg
        container.addSubview(webView)

        self.rootContainer = container
        self.underlayCameraView = camLayerHost
        self.webView = webView
        self.view = container
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        lightImpact.prepare()
        mediumImpact.prepare()
        selectionFeedback.prepare()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKeyboardWillShow),
            name: UIResponder.keyboardWillShowNotification,
            object: nil
        )
        loadApp()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if underlayCamActive { underlayCamera.updateLayoutIfNeeded() }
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

    func handleDeepLink(_ url: URL) {
        let str = url.absoluteString
        pendingDeepLink = str
        dispatchEvent(jsName: "__rgDeepLink", payload: ["url": str])
    }

    func notifyLifecycle(_ state: String) {
        dispatchEvent(jsName: "__rgAppLifecycle", payload: ["state": state])
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .badge])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let urlStr = response.notification.request.content.userInfo["url"] as? String
        Task { @MainActor [weak self] in
            if let urlStr, !urlStr.isEmpty {
                self?.dispatchEvent(jsName: "__rgDeepLink", payload: ["url": urlStr])
            }
            completionHandler()
        }
    }

    // MARK: - Unified Async Request/Response Native Bridge

    private func resolveRequest(_ reqId: String?, _ payload: [String: Any]) {
        guard let reqId, !reqId.isEmpty else { return }
        let wrapper: [String: Any] = ["reqId": reqId, "result": payload]
        guard let data = try? JSONSerialization.data(withJSONObject: wrapper),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.__rgNativeResolve && window.__rgNativeResolve(\(json));")
    }

    private func dispatchEvent(jsName: String, payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.\(jsName) && window.\(jsName)(\(json));")
    }

    private func setWebViewTransparent(_ transparent: Bool) {
        if transparent {
            underlayCameraView.isHidden = false
            rootContainer.backgroundColor = .black
            webView.backgroundColor = .clear
            webView.scrollView.backgroundColor = .clear
        } else {
            underlayCameraView.isHidden = true
            rootContainer.backgroundColor = adaptiveBg
            webView.backgroundColor = adaptiveBg
            webView.scrollView.backgroundColor = adaptiveBg
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }
        let reqId = body["reqId"] as? String

        switch type {
        // ---- 1. Haptics ----
        case "haptic":
            let style = (body["style"] as? String) ?? "light"
            switch style {
            case "medium": mediumImpact.impactOccurred(); mediumImpact.prepare()
            case "heavy": heavyImpact.impactOccurred(); heavyImpact.prepare()
            case "rigid": rigidImpact.impactOccurred(); rigidImpact.prepare()
            case "soft": softImpact.impactOccurred(); softImpact.prepare()
            case "selection": selectionFeedback.selectionChanged(); selectionFeedback.prepare()
            case "success": notifyFeedback.notificationOccurred(.success); notifyFeedback.prepare()
            case "warning": notifyFeedback.notificationOccurred(.warning); notifyFeedback.prepare()
            case "error": notifyFeedback.notificationOccurred(.error); notifyFeedback.prepare()
            default: lightImpact.impactOccurred(); lightImpact.prepare()
            }
            resolveRequest(reqId, ["ok": true])

        // ---- 2. Rich Native Share Sheet (Text, URLs, AND Image/Video Files!) ----
        case "share":
            var items: [Any] = []
            var tempURLs: [URL] = []
            if let title = body["title"] as? String, !title.isEmpty { items.append(title) }
            if let text = body["text"] as? String, !text.isEmpty { items.append(text) }
            if let urlStr = body["url"] as? String, let url = URL(string: urlStr) { items.append(url) }
            if let imgB64 = body["imageBase64"] as? String, let d = Data(base64Encoded: imgB64), let img = UIImage(data: d) {
                items.append(img)
            }
            if let vidB64 = body["videoBase64"] as? String, let d = Data(base64Encoded: vidB64) {
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("rg-share-\(UUID().uuidString).mp4")
                if (try? d.write(to: tmp)) != nil {
                    items.append(tmp)
                    tempURLs.append(tmp)
                }
            }
            guard !items.isEmpty else { resolveRequest(reqId, ["ok": false]); return }
            let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
            vc.completionWithItemsHandler = { [weak self] _, completed, _, _ in
                for u in tempURLs { try? FileManager.default.removeItem(at: u) }
                Task { @MainActor in self?.resolveRequest(reqId, ["ok": completed]) }
            }
            vc.popoverPresentationController?.sourceView = view
            present(vc, animated: true)

        // ---- 3. Standalone Native Camera & Gallery VCs (backward-compatible) ----
        case "openCamera":
            let allowVideo = (body["allowVideo"] as? Bool) ?? true
            let defaultAspect = (body["defaultAspect"] as? String) ?? "9:16"
            presentNativeCamera(allowVideo: allowVideo, defaultAspect: defaultAspect)

        case "openGalleryPicker":
            let allowMulti = (body["allowMulti"] as? Bool) ?? true
            presentNativeGalleryPicker(allowMulti: allowMulti)

        // ---- 4. Save Directly to Photos Library ----
        case "saveToPhotos":
            let kind = (body["kind"] as? String) ?? "image"
            let b64 = (body["data"] as? String) ?? ""
            saveBase64ToPhotos(kind: kind, base64: b64, reqId: reqId)

        // ---- 5. Live Underlay AVFoundation Camera Engine (OTA Camera UI!) ----
        case "camStart":
            let posStr = (body["position"] as? String) ?? "back"
            let videoMode = (body["videoMode"] as? Bool) ?? false
            let flashStr = (body["flash"] as? String) ?? "auto"
            underlayCamActive = true
            setWebViewTransparent(true)
            underlayCamera.start(position: posStr == "front" ? .front : .back, videoMode: videoMode, flash: flashStr) { [weak self] info in
                if (info["ok"] as? Bool) != true {
                    self?.underlayCamActive = false
                    self?.setWebViewTransparent(false)
                }
                self?.resolveRequest(reqId, info)
            }

        case "camSetFrame":
            let x = CGFloat((body["x"] as? Double) ?? 0)
            let y = CGFloat((body["y"] as? Double) ?? 0)
            let w = CGFloat((body["width"] as? Double) ?? Double(view.bounds.width))
            let h = CGFloat((body["height"] as? Double) ?? Double(view.bounds.height))
            let r = CGFloat((body["radius"] as? Double) ?? 0)
            let bottomOnly = (body["bottomOnly"] as? Bool) ?? false
            underlayCamera.setFrame(CGRect(x: x, y: y, width: w, height: h), cornerRadius: r, bottomOnly: bottomOnly)
            resolveRequest(reqId, ["ok": true])

        case "camFlip":
            let videoMode = (body["videoMode"] as? Bool) ?? false
            underlayCamera.flip(videoMode: videoMode) { [weak self] info in
                self?.resolveRequest(reqId, info)
            }

        case "camSetMode":
            let videoMode = (body["videoMode"] as? Bool) ?? false
            underlayCamera.setVideoMode(videoMode) { [weak self] info in
                self?.resolveRequest(reqId, info)
            }

        case "camZoom":
            let z = CGFloat((body["zoom"] as? Double) ?? 1.0)
            let animated = (body["animated"] as? Bool) ?? false
            let actual = underlayCamera.setDisplayZoom(z, animated: animated)
            resolveRequest(reqId, ["ok": true, "zoom": Double(actual)])

        case "camFlash":
            let mode = (body["mode"] as? String) ?? "auto"
            underlayCamera.setFlash(mode)
            resolveRequest(reqId, ["ok": true])

        case "camTorch":
            let on = (body["on"] as? Bool) ?? false
            underlayCamera.setTorch(on)
            resolveRequest(reqId, ["ok": true])

        case "camFocus":
            let nx = CGFloat((body["x"] as? Double) ?? 0.5)
            let ny = CGFloat((body["y"] as? Double) ?? 0.5)
            underlayCamera.focus(normalizedPoint: CGPoint(x: nx, y: ny))
            resolveRequest(reqId, ["ok": true])

        case "camSnap":
            let aspect = (body["aspect"] as? String) ?? "9:16"
            underlayCamera.snap(aspect: aspect) { [weak self] res in
                self?.resolveRequest(reqId, res)
            }

        case "camRecStart":
            let maxDur = (body["maxDuration"] as? Double) ?? 15.0
            underlayCamera.startRecording(maxDuration: maxDur) { [weak self] started in
                self?.resolveRequest(reqId, started)
            } onFinished: { [weak self] finished in
                self?.dispatchEvent(jsName: "__rgNativeCamVideoDone", payload: finished)
            }

        case "camRecStop":
            underlayCamera.stopRecording()
            resolveRequest(reqId, ["ok": true])

        case "camStop":
            if underlayCamActive { underlayCamera.stop() }
            underlayCamActive = false
            setWebViewTransparent(false)
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            resolveRequest(reqId, ["ok": true])

        // ---- 6. Full Headless PhotoKit Bridge (OTA Gallery & Albums UI!) ----
        case "photosAuthStatus":
            resolveRequest(reqId, ["status": photoKitBridge.authStatusString()])

        case "photosRequestAuth":
            photoKitBridge.requestAuth { [weak self] status in
                self?.resolveRequest(reqId, ["status": status])
            }

        case "photosLatestThumb":
            photoKitBridge.fetchLatestThumb { [weak self] dataUrl in
                self?.resolveRequest(reqId, ["ok": dataUrl != nil, "dataUrl": dataUrl ?? ""])
            }

        case "photosListAlbums":
            Task { @MainActor [weak self] in
                guard let self else { return }
                let res = await self.photoKitBridge.listAlbums()
                self.resolveRequest(reqId, res)
            }

        case "photosGetAssets":
            let albumId = body["albumId"] as? String
            let offset = (body["offset"] as? Int) ?? 0
            let limit = min(60, max(1, (body["limit"] as? Int) ?? 30))
            let mediaType = (body["mediaType"] as? String) ?? "all"
            Task { @MainActor [weak self] in
                guard let self else { return }
                let res = await self.photoKitBridge.getAssets(albumId: albumId, offset: offset, limit: limit, mediaType: mediaType)
                self.resolveRequest(reqId, res)
            }

        case "photosExportAsset":
            let assetId = (body["assetId"] as? String) ?? ""
            let maxEdge = CGFloat((body["maxEdge"] as? Double) ?? 1440.0)
            Task { @MainActor [weak self] in
                guard let self else { return }
                let res = await self.photoKitBridge.exportAsset(assetId: assetId, maxEdge: maxEdge)
                self.resolveRequest(reqId, res)
            }

        case "photosPresentLimitedPicker":
            PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: self)
            resolveRequest(reqId, ["ok": true])

        // ---- 7. Native Voice Note Recorder (DM Audio Messages!) ----
        case "voiceStart":
            voiceRecorder.start { [weak self] res in self?.resolveRequest(reqId, res) }

        case "voiceMeter":
            resolveRequest(reqId, voiceRecorder.currentMeter())

        case "voiceStop":
            let res = voiceRecorder.stop()
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            resolveRequest(reqId, res)

        case "voiceCancel":
            voiceRecorder.cancel()
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            resolveRequest(reqId, ["ok": true])

        // ---- 8. Native Local Notifications & App Icon Badge ----
        case "notifStatus":
            UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
                let st: String
                switch settings.authorizationStatus {
                case .authorized, .provisional, .ephemeral: st = "authorized"
                case .denied: st = "denied"
                default: st = "notDetermined"
                }
                Task { @MainActor in self?.resolveRequest(reqId, ["status": st]) }
            }

        case "notifRequest":
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { [weak self] granted, err in
                Task { @MainActor in
                    self?.resolveRequest(reqId, ["granted": granted, "error": err?.localizedDescription ?? ""])
                }
            }

        case "notifyLocal":
            let id = (body["id"] as? String) ?? UUID().uuidString
            let title = (body["title"] as? String) ?? "Retrogram"
            let subtitle = (body["subtitle"] as? String) ?? ""
            let msgBody = (body["body"] as? String) ?? ""
            let url = (body["url"] as? String) ?? ""
            let delay = max(0.1, (body["delaySeconds"] as? Double) ?? 0.2)
            let content = UNMutableNotificationContent()
            content.title = title
            if !subtitle.isEmpty { content.subtitle = subtitle }
            content.body = msgBody
            content.sound = .default
            if !url.isEmpty { content.userInfo = ["url": url] }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
            UNUserNotificationCenter.current().add(request) { [weak self] err in
                Task { @MainActor in
                    self?.resolveRequest(reqId, ["ok": err == nil, "error": err?.localizedDescription ?? ""])
                }
            }

        case "setBadgeCount":
            let count = max(0, (body["count"] as? Int) ?? 0)
            if #available(iOS 17.0, *) {
                UNUserNotificationCenter.current().setBadgeCount(count) { [weak self] err in
                    Task { @MainActor in self?.resolveRequest(reqId, ["ok": err == nil]) }
                }
            } else {
                UIApplication.shared.applicationIconBadgeNumber = count
                resolveRequest(reqId, ["ok": true])
            }

        // ---- 9. Native GPS + Apple CLGeocoder ----
        case "getLocation":
            locationBridge.fetchCurrentLocation { [weak self] res in
                self?.resolveRequest(reqId, res)
            }

        // ---- 10. Native Contacts Picker ----
        case "pickContact":
            let helper = NativeContactPickerHelper { [weak self] res in
                self?.contactPickerHelper = nil
                self?.resolveRequest(reqId, res)
            }
            self.contactPickerHelper = helper
            helper.present(from: self)

        // ---- 11. Face ID / Touch ID Biometrics ----
        case "biometricAuth":
            let reason = (body["reason"] as? String) ?? "Unlock Retrogram"
            let ctx = LAContext()
            var authErr: NSError?
            let biometryName: String
            if ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authErr) {
                switch ctx.biometryType {
                case .faceID: biometryName = "faceID"
                case .touchID: biometryName = "touchID"
                default: biometryName = "passcode"
                }
                ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] ok, err in
                    Task { @MainActor in
                        self?.resolveRequest(reqId, [
                            "ok": ok,
                            "biometryType": biometryName,
                            "error": err?.localizedDescription ?? "",
                        ])
                    }
                }
            } else {
                resolveRequest(reqId, ["ok": false, "error": authErr?.localizedDescription ?? "Biometrics unavailable"])
            }

        // ---- 12. Clipboard, In-App Safari, Settings, Device & App Controls ----
        case "copyText":
            if let t = body["text"] as? String { UIPasteboard.general.string = t }
            resolveRequest(reqId, ["ok": true])

        case "copyImage":
            if let b64 = body["data"] as? String, let d = Data(base64Encoded: b64), let img = UIImage(data: d) {
                UIPasteboard.general.image = img
                resolveRequest(reqId, ["ok": true])
            } else {
                resolveRequest(reqId, ["ok": false])
            }

        case "readClipboard":
            resolveRequest(reqId, ["text": UIPasteboard.general.string ?? ""])

        case "openBrowser":
            if let urlStr = body["url"] as? String, let url = URL(string: urlStr),
               (url.scheme == "http" || url.scheme == "https") {
                let sf = SFSafariViewController(url: url)
                sf.preferredControlTintColor = UIColor(red: 0.627, green: 0.443, blue: 0.333, alpha: 1)
                present(sf, animated: true)
                resolveRequest(reqId, ["ok": true])
            } else {
                resolveRequest(reqId, ["ok": false])
            }

        case "openSettings":
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            resolveRequest(reqId, ["ok": true])

        case "setStatusBar":
            let st = (body["style"] as? String) ?? "light"
            currentStatusBarStyle = (st == "dark") ? .darkContent : .lightContent
            setNeedsStatusBarAppearanceUpdate()
            resolveRequest(reqId, ["ok": true])

        case "setKeepAwake":
            UIApplication.shared.isIdleTimerDisabled = (body["on"] as? Bool) ?? false
            resolveRequest(reqId, ["ok": true])

        case "setSwipeBack":
            webView.allowsBackForwardNavigationGestures = (body["enabled"] as? Bool) ?? true
            resolveRequest(reqId, ["ok": true])

        case "getDeviceInfo":
            let info: [String: Any] = [
                "version": "3.0",
                "build": "9",
                "systemVersion": UIDevice.current.systemVersion,
                "model": UIDevice.current.model,
                "screenWidth": Double(UIScreen.main.bounds.width),
                "screenHeight": Double(UIScreen.main.bounds.height),
                "screenScale": Double(UIScreen.main.scale),
                "safeTop": Double(view.safeAreaInsets.top),
                "safeBottom": Double(view.safeAreaInsets.bottom),
                "pendingDeepLink": pendingDeepLink ?? "",
            ]
            pendingDeepLink = nil
            resolveRequest(reqId, info)

        case "reloadApp":
            let clearCache = (body["clearCache"] as? Bool) ?? false
            if clearCache {
                let types: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache, WKWebsiteDataTypeOfflineWebApplicationCache]
                WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
                    Task { @MainActor in self?.loadApp() }
                }
            } else {
                loadApp()
            }
            resolveRequest(reqId, ["ok": true])

        default:
            resolveRequest(reqId, ["ok": false, "error": "Unknown native command: \(type)"])
        }
    }

    private func saveBase64ToPhotos(kind: String, base64: String, reqId: String? = nil) {
        guard let rawData = Data(base64Encoded: base64), !rawData.isEmpty else {
            deliverSaveResult(["ok": false, "error": "Invalid media data."], reqId: reqId)
            return
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in
                    self?.deliverSaveResult(["ok": false, "error": "Allow Photos access in iPhone Settings to save."], reqId: reqId)
                }
                return
            }
            if kind == "video" {
                let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("rg-save-\(UUID().uuidString).mp4")
                do {
                    try rawData.write(to: tmpURL)
                } catch {
                    Task { @MainActor in
                        self?.deliverSaveResult(["ok": false, "error": "Could not prepare video file."], reqId: reqId)
                    }
                    return
                }
                PHPhotoLibrary.shared().performChanges({
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: tmpURL)
                }) { success, err in
                    try? FileManager.default.removeItem(at: tmpURL)
                    Task { @MainActor in
                        if success {
                            self?.notifyFeedback.notificationOccurred(.success)
                            self?.deliverSaveResult(["ok": true], reqId: reqId)
                        } else {
                            self?.deliverSaveResult(["ok": false, "error": err?.localizedDescription ?? "Could not save video."], reqId: reqId)
                        }
                    }
                }
            } else {
                PHPhotoLibrary.shared().performChanges({
                    let req = PHAssetCreationRequest.forAsset()
                    req.addResource(with: .photo, data: rawData, options: nil)
                }) { success, err in
                    Task { @MainActor in
                        if success {
                            self?.notifyFeedback.notificationOccurred(.success)
                            self?.deliverSaveResult(["ok": true], reqId: reqId)
                        } else {
                            self?.deliverSaveResult(["ok": false, "error": err?.localizedDescription ?? "Could not save photo."], reqId: reqId)
                        }
                    }
                }
            }
        }
    }

    private func deliverSaveResult(_ payload: [String: Any], reqId: String? = nil) {
        resolveRequest(reqId, payload)
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.__rgNativeSaveResult && window.__rgNativeSaveResult(\(json));")
    }

    private func presentNativeCamera(allowVideo: Bool, defaultAspect: String = "9:16") {
        let camVC = RetrogramCameraViewController(allowVideo: allowVideo, defaultAspect: defaultAspect) { [weak self] payload in
            guard let self else { return }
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

    private func presentNativeGalleryPicker(allowMulti: Bool) {
        let galVC = RetrogramGalleryPickerViewController(allowMulti: allowMulti) { [weak self] payload in
            self?.deliverGalleryPayload(payload)
        }
        galVC.modalPresentationStyle = .fullScreen
        present(galVC, animated: true)
    }

    private func deliverGalleryPayload(_ payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.__rgNativeGalleryResult && window.__rgNativeGalleryResult(\(json));")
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
// MARK: - Native 2011 iOS 5 Retrogram AVFoundation Camera Controller (v2.4)
// =========================================================================

@MainActor
final class RetrogramCameraViewController: UIViewController, AVCapturePhotoCaptureDelegate, AVCaptureFileOutputRecordingDelegate {
    private let allowVideo: Bool
    private let onFinish: ([String: Any]) -> Void
    private var didFinish = false

    // Capture session (mutated strictly on sessionQueue)
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "retrogram.camera.session")
    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?

    private var position: AVCaptureDevice.Position = .back
    private var flashMode: AVCaptureDevice.FlashMode = .auto
    private var frameAspect: String = "9:16" // "9:16" (default full-bleed) | "4:5" | "1:1"
    private var isVideoMode = false
    private var isRecording = false
    private var showGrid = true
    private var hasUltraWide = false
    private var wideZoomFactor: CGFloat = 1.0
    private var currentDisplayZoom: CGFloat = 1.0
    private var pinchStartZoom: CGFloat = 1.0
    private var panStartZoom: CGFloat = 1.0
    private var lastStopTick: CGFloat = 1.0
    private var dialHideTimer: Timer?
    private var recTimer: Timer?
    private var recStartTime: Date?

    // UI Elements
    private let previewContainer = UIView()
    private var fullBleedConstraints: [NSLayoutConstraint] = []
    private var framedConstraints: [NSLayoutConstraint] = []
    private var framedAspectConstraint: NSLayoutConstraint?
    private let previewLayer = AVCaptureVideoPreviewLayer()
    private let gridOverlay = GridOverlayView()
    private let focusBox = FocusReticleView()
    private let irisView = MechanicalIrisView()
    private let flashBurstView = UIView()

    private let topBar = UIView()
    private let topCapsule = UIView()
    private let topCapsuleGrad = CAGradientLayer()
    private let flashBtn = GlossyPillButton(title: "Auto", symbol: "bolt.fill")
    private let gridBtn = GlossyPillButton(title: nil, symbol: "grid")
    private let arBtn = GlossyPillButton(title: "9:16", symbol: nil)
    private let flipBtn = GlossyPillButton(title: nil, symbol: "arrow.triangle.2.circlepath.camera.fill")
    private let closeBtn = GlossyPillButton(title: nil, symbol: "xmark")

    private let recPill = UIView()
    private let recDot = UIView()
    private let recLabel = UILabel()

    private let zoomDial = ZoomRulerDialView()
    private let zoomPill = UIStackView()
    private var zoomButtons: [(CGFloat, UIButton)] = []

    private let deck = UIView()
    private let deckGradient = CAGradientLayer()
    private let recProgressTrack = UIView()
    private let recProgressFill = UIView()
    private var recProgressWidth: NSLayoutConstraint?

    private let libBtn = UIButton(type: .custom)
    private let libThumbView = UIImageView()
    private let libFallbackIcon = UIImageView()

    private let shutterWell = UIView()
    private let shutterBtn = UIButton(type: .custom)
    private let shutterGrad = CAGradientLayer()
    private let shutterGloss = CAGradientLayer()
    private let shutterIcon = UIImageView()
    private let recDotInner = UIView()

    // Always-visible flanking Photo & Video buttons + recessed 2011 track inside tactile housing
    private let modeHousing = UIView()
    private let modeContainer = UIStackView()
    private let modePhotoBtn = UIButton(type: .system)
    private let modeVideoBtn = UIButton(type: .system)
    private let modeTrack = UIControl()
    private let modeThumb = UIView()
    private var modeThumbLeft: NSLayoutConstraint?

    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
    private let medHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let selHaptic = UISelectionFeedbackGenerator()

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    init(allowVideo: Bool, defaultAspect: String = "9:16", onFinish: @escaping ([String: Any]) -> Void) {
        self.allowVideo = allowVideo
        self.frameAspect = (defaultAspect == "1:1" || defaultAspect == "4:5") ? defaultAspect : "9:16"
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.027, blue: 0.024, alpha: 1) // #090706
        setupUI()
        loadLatestLibraryPhoto()
        checkPermissionAndStart()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer.frame = previewContainer.bounds
        deckGradient.frame = deck.bounds
        topCapsuleGrad.frame = topCapsule.bounds
        shutterGrad.frame = shutterBtn.bounds
        shutterGloss.frame = CGRect(x: 1, y: 1, width: max(0, shutterBtn.bounds.width - 2), height: max(0, shutterBtn.bounds.height * 0.46))
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        recTimer?.invalidate()
        dialHideTimer?.invalidate()
        let sess = session
        sessionQueue.async {
            if sess.isRunning { sess.stopRunning() }
        }
    }

    // MARK: - Load Real Latest Photo from iPhone Camera Roll

    private func loadLatestLibraryPhoto() {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .authorized || status == .limited {
            fetchLatestThumbnail()
        } else if status == .notDetermined {
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] nextStatus in
                if nextStatus == .authorized || nextStatus == .limited {
                    Task { @MainActor in self?.fetchLatestThumbnail() }
                }
            }
        }
    }

    private func fetchLatestThumbnail() {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opts.fetchLimit = 1
        let assets = PHAsset.fetchAssets(with: .image, options: opts)
        guard let latest = assets.firstObject else { return }

        let reqOpts = PHImageRequestOptions()
        reqOpts.deliveryMode = .opportunistic
        reqOpts.resizeMode = .fast
        reqOpts.isNetworkAccessAllowed = false

        PHImageManager.default().requestImage(
            for: latest,
            targetSize: CGSize(width: 150, height: 150),
            contentMode: .aspectFill,
            options: reqOpts
        ) { [weak self] img, _ in
            guard let img else { return }
            Task { @MainActor in
                guard let self else { return }
                self.libThumbView.image = img
                self.libThumbView.isHidden = false
                self.libFallbackIcon.isHidden = true
            }
        }
    }

    // MARK: - Build Classic 2011 iOS 5 Retrogram UI

    private func setupUI() {
        // 1. Full-bleed 9:16 Viewfinder Stage (zero black borders by default; toggles 9:16 / 4:5 / 1:1)
        previewContainer.translatesAutoresizingMaskIntoConstraints = false
        previewContainer.backgroundColor = UIColor(red: 0.04, green: 0.03, blue: 0.025, alpha: 1)
        previewContainer.clipsToBounds = true
        previewContainer.layer.cornerRadius = 18
        previewContainer.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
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

        // Smooth Draggable Zoom Ruler Dial (appears cleanly above zoomPill while scrubbing)
        zoomDial.translatesAutoresizingMaskIntoConstraints = false
        zoomDial.alpha = 0
        zoomDial.isUserInteractionEnabled = false
        previewContainer.addSubview(zoomDial)

        // Classic optical zoom pill (0.5x | 1x | 2x | 3x) — tap to ramp OR drag horizontally smoothly!
        zoomPill.translatesAutoresizingMaskIntoConstraints = false
        zoomPill.axis = .horizontal
        zoomPill.spacing = 2
        zoomPill.layoutMargins = UIEdgeInsets(top: 3, left: 3, bottom: 3, right: 3)
        zoomPill.isLayoutMarginsRelativeArrangement = true
        zoomPill.backgroundColor = UIColor(red: 0.07, green: 0.05, blue: 0.04, alpha: 0.8)
        zoomPill.layer.cornerRadius = 15.5
        zoomPill.layer.borderWidth = 1
        zoomPill.layer.borderColor = UIColor(red: 1.0, green: 0.94, blue: 0.88, alpha: 0.2).cgColor
        previewContainer.addSubview(zoomPill)

        let zoomPan = UIPanGestureRecognizer(target: self, action: #selector(handleZoomPan(_:)))
        zoomPill.addGestureRecognizer(zoomPan)

        // Symmetrical 8-Blade Mechanical Iris Shutter
        irisView.translatesAutoresizingMaskIntoConstraints = false
        irisView.isUserInteractionEnabled = false
        previewContainer.addSubview(irisView)

        let tapFocus = UITapGestureRecognizer(target: self, action: #selector(handleTapFocus(_:)))
        previewContainer.addGestureRecognizer(tapFocus)
        let pinchZoom = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        previewContainer.addGestureRecognizer(pinchZoom)

        // 2. Balanced 3-part 2011 Smoked-Espresso Top HUD: [× Close]  [⚡ Auto | ⊞ | 9:16]  [⇄ Flip]
        topBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topBar)

        closeBtn.layer.cornerRadius = 10
        flipBtn.layer.cornerRadius = 10
        closeBtn.addTarget(self, action: #selector(tapClose), for: .touchUpInside)
        flipBtn.addTarget(self, action: #selector(tapFlip), for: .touchUpInside)
        topBar.addSubview(closeBtn)
        topBar.addSubview(flipBtn)

        topCapsule.translatesAutoresizingMaskIntoConstraints = false
        topCapsule.layer.cornerRadius = 10
        topCapsule.clipsToBounds = true
        topCapsule.layer.borderWidth = 1
        topCapsule.layer.borderColor = UIColor(red: 0.95, green: 0.85, blue: 0.75, alpha: 0.34).cgColor
        topCapsuleGrad.colors = [
            UIColor(red: 0.42, green: 0.32, blue: 0.24, alpha: 0.82).cgColor,
            UIColor(red: 0.20, green: 0.14, blue: 0.10, alpha: 0.88).cgColor,
            UIColor(red: 0.12, green: 0.08, blue: 0.06, alpha: 0.92).cgColor,
        ]
        topCapsuleGrad.locations = [0.0, 0.5, 1.0]
        topCapsule.layer.insertSublayer(topCapsuleGrad, at: 0)
        topBar.addSubview(topCapsule)

        flashBtn.addTarget(self, action: #selector(tapFlash), for: .touchUpInside)
        gridBtn.isActive = true
        gridBtn.addTarget(self, action: #selector(tapGrid), for: .touchUpInside)
        arBtn.setLabel(frameAspect, symbol: nil)
        arBtn.isActive = frameAspect != "9:16"
        arBtn.addTarget(self, action: #selector(tapAspect), for: .touchUpInside)

        for b in [flashBtn, gridBtn, arBtn] {
            b.layer.cornerRadius = 7
        }
        let centerStack = UIStackView(arrangedSubviews: [flashBtn, gridBtn, arBtn])
        centerStack.spacing = 4
        centerStack.translatesAutoresizingMaskIntoConstraints = false
        topCapsule.addSubview(centerStack)

        // 3. Recording timer pill
        recPill.translatesAutoresizingMaskIntoConstraints = false
        recPill.backgroundColor = UIColor(red: 0.16, green: 0.10, blue: 0.07, alpha: 0.92)
        recPill.layer.cornerRadius = 14
        recPill.layer.borderWidth = 1
        recPill.layer.borderColor = UIColor(red: 0.95, green: 0.85, blue: 0.75, alpha: 0.32).cgColor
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

        // 4. Bottom 2011 iOS 5 Brushed Dark-Espresso Deck (comfortable, balanced 68pt height!)
        deck.translatesAutoresizingMaskIntoConstraints = false
        deckGradient.colors = [
            UIColor(red: 0.34, green: 0.255, blue: 0.20, alpha: 1).cgColor,
            UIColor(red: 0.23, green: 0.165, blue: 0.12, alpha: 1).cgColor,
            UIColor(red: 0.145, green: 0.10, blue: 0.075, alpha: 1).cgColor,
            UIColor(red: 0.08, green: 0.055, blue: 0.04, alpha: 1).cgColor,
        ]
        deckGradient.locations = [0.0, 0.12, 0.52, 1.0]
        deck.layer.addSublayer(deckGradient)
        view.addSubview(deck)

        let deckTopLine = UIView()
        deckTopLine.translatesAutoresizingMaskIntoConstraints = false
        deckTopLine.backgroundColor = UIColor(red: 0.92, green: 0.81, blue: 0.70, alpha: 0.38)
        deck.addSubview(deckTopLine)

        recProgressTrack.translatesAutoresizingMaskIntoConstraints = false
        recProgressTrack.backgroundColor = UIColor(white: 1, alpha: 0.14)
        recProgressTrack.isHidden = true
        recProgressFill.translatesAutoresizingMaskIntoConstraints = false
        recProgressFill.backgroundColor = UIColor(red: 0.92, green: 0.36, blue: 0.38, alpha: 1)
        recProgressTrack.addSubview(recProgressFill)
        deck.addSubview(recProgressTrack)

        // Left: Classic Analog Polaroid-Framed Latest Photo Button!
        libBtn.translatesAutoresizingMaskIntoConstraints = false
        libBtn.backgroundColor = UIColor(red: 0.97, green: 0.94, blue: 0.89, alpha: 1) // warm ivory instant-print frame
        libBtn.layer.cornerRadius = 7
        libBtn.clipsToBounds = true
        libBtn.layer.borderWidth = 1
        libBtn.layer.borderColor = UIColor(red: 0.12, green: 0.08, blue: 0.05, alpha: 0.85).cgColor
        libBtn.addTarget(self, action: #selector(tapLibrary), for: .touchUpInside)
        deck.addSubview(libBtn)

        libThumbView.translatesAutoresizingMaskIntoConstraints = false
        libThumbView.contentMode = .scaleAspectFill
        libThumbView.clipsToBounds = true
        libThumbView.layer.cornerRadius = 3
        libThumbView.isUserInteractionEnabled = false
        libThumbView.isHidden = true
        libBtn.addSubview(libThumbView)

        libFallbackIcon.translatesAutoresizingMaskIntoConstraints = false
        libFallbackIcon.image = UIImage(systemName: "photo.on.rectangle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold))
        libFallbackIcon.tintColor = UIColor(red: 0.32, green: 0.22, blue: 0.15, alpha: 1)
        libFallbackIcon.isUserInteractionEnabled = false
        libBtn.addSubview(libFallbackIcon)

        // Center: Recessed Chrome Shutter Well holding Retrogram's 1:1-ish Glossy Caramel-Leather Camera Button!
        shutterWell.translatesAutoresizingMaskIntoConstraints = false
        shutterWell.backgroundColor = UIColor(red: 0.06, green: 0.04, blue: 0.03, alpha: 1)
        shutterWell.layer.cornerRadius = 15
        shutterWell.layer.borderWidth = 1
        shutterWell.layer.borderColor = UIColor(red: 0.95, green: 0.85, blue: 0.75, alpha: 0.22).cgColor
        deck.addSubview(shutterWell)

        shutterBtn.translatesAutoresizingMaskIntoConstraints = false
        shutterBtn.layer.cornerRadius = 11
        shutterBtn.clipsToBounds = true
        shutterBtn.layer.borderWidth = 1
        shutterBtn.layer.borderColor = UIColor(red: 0.24, green: 0.14, blue: 0.08, alpha: 1).cgColor
        shutterGrad.colors = [
            UIColor(red: 0.835, green: 0.67, blue: 0.54, alpha: 1).cgColor,  // #d5ab8a --cam-hi
            UIColor(red: 0.627, green: 0.443, blue: 0.333, alpha: 1).cgColor, // #a07155 --cam
            UIColor(red: 0.431, green: 0.278, blue: 0.188, alpha: 1).cgColor, // #6e4730 --cam-lo
        ]
        shutterGrad.locations = [0.0, 0.5, 1.0]
        shutterBtn.layer.insertSublayer(shutterGrad, at: 0)

        shutterGloss.colors = [
            UIColor(red: 1, green: 0.98, blue: 0.95, alpha: 0.34).cgColor,
            UIColor(red: 1, green: 0.98, blue: 0.95, alpha: 0.04).cgColor,
        ]
        shutterGloss.cornerRadius = 9
        shutterBtn.layer.insertSublayer(shutterGloss, at: 1)
        shutterBtn.addTarget(self, action: #selector(tapShutter), for: .touchUpInside)
        shutterWell.addSubview(shutterBtn)

        shutterIcon.translatesAutoresizingMaskIntoConstraints = false
        shutterIcon.image = UIImage(systemName: "camera.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 21, weight: .bold))
        shutterIcon.tintColor = UIColor(red: 1.0, green: 0.98, blue: 0.95, alpha: 1)
        shutterIcon.isUserInteractionEnabled = false
        shutterBtn.addSubview(shutterIcon)

        recDotInner.translatesAutoresizingMaskIntoConstraints = false
        recDotInner.backgroundColor = UIColor(red: 0.88, green: 0.16, blue: 0.22, alpha: 1)
        recDotInner.layer.cornerRadius = 9.5
        recDotInner.layer.borderWidth = 1.5
        recDotInner.layer.borderColor = UIColor(red: 1.0, green: 0.96, blue: 0.92, alpha: 0.85).cgColor
        recDotInner.isUserInteractionEnabled = false
        recDotInner.isHidden = true
        shutterBtn.addSubview(recDotInner)

        // Right: Tactile 2011 Recessed Housing for Photo [📷] — [●  ] — [🎥] Video Switch!
        modeHousing.translatesAutoresizingMaskIntoConstraints = false
        modeHousing.backgroundColor = UIColor(red: 0.08, green: 0.055, blue: 0.04, alpha: 0.82)
        modeHousing.layer.cornerRadius = 16
        modeHousing.layer.borderWidth = 1
        modeHousing.layer.borderColor = UIColor(red: 0.95, green: 0.85, blue: 0.75, alpha: 0.18).cgColor
        modeHousing.isHidden = !allowVideo
        deck.addSubview(modeHousing)

        modeContainer.translatesAutoresizingMaskIntoConstraints = false
        modeContainer.axis = .horizontal
        modeContainer.alignment = .center
        modeContainer.spacing = 5
        modeHousing.addSubview(modeContainer)

        let iconCfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
        modePhotoBtn.translatesAutoresizingMaskIntoConstraints = false
        modePhotoBtn.setImage(UIImage(systemName: "camera.fill", withConfiguration: iconCfg), for: .normal)
        modePhotoBtn.addTarget(self, action: #selector(tapModePhoto), for: .touchUpInside)

        modeVideoBtn.translatesAutoresizingMaskIntoConstraints = false
        modeVideoBtn.setImage(UIImage(systemName: "video.fill", withConfiguration: iconCfg), for: .normal)
        modeVideoBtn.addTarget(self, action: #selector(tapModeVideo), for: .touchUpInside)

        modeTrack.translatesAutoresizingMaskIntoConstraints = false
        modeTrack.backgroundColor = UIColor(red: 0.07, green: 0.05, blue: 0.038, alpha: 1)
        modeTrack.layer.cornerRadius = 11
        modeTrack.layer.borderWidth = 1
        modeTrack.layer.borderColor = UIColor(red: 1.0, green: 0.94, blue: 0.88, alpha: 0.24).cgColor
        modeTrack.addTarget(self, action: #selector(tapModeToggle), for: .touchUpInside)

        modeThumb.translatesAutoresizingMaskIntoConstraints = false
        modeThumb.backgroundColor = UIColor(red: 0.93, green: 0.88, blue: 0.82, alpha: 1)
        modeThumb.layer.cornerRadius = 8
        modeThumb.layer.borderWidth = 1
        modeThumb.layer.borderColor = UIColor(red: 0.12, green: 0.08, blue: 0.06, alpha: 1).cgColor
        modeThumb.isUserInteractionEnabled = false
        modeTrack.addSubview(modeThumb)

        modeContainer.addArrangedSubview(modePhotoBtn)
        modeContainer.addArrangedSubview(modeTrack)
        modeContainer.addArrangedSubview(modeVideoBtn)
        syncModeSwitchAppearance(animated: false)

        // Screen flash overlay (front selfie flash)
        flashBurstView.translatesAutoresizingMaskIntoConstraints = false
        flashBurstView.backgroundColor = UIColor(red: 1.0, green: 0.98, blue: 0.93, alpha: 1)
        flashBurstView.alpha = 0
        flashBurstView.isUserInteractionEnabled = false
        view.addSubview(flashBurstView)

        let thumbLeft = modeThumb.leadingAnchor.constraint(equalTo: modeTrack.leadingAnchor, constant: 3)
        modeThumbLeft = thumbLeft
        let progW = recProgressFill.widthAnchor.constraint(equalToConstant: 0)
        recProgressWidth = progW

        fullBleedConstraints = [
            previewContainer.topAnchor.constraint(equalTo: view.topAnchor),
            previewContainer.bottomAnchor.constraint(equalTo: deck.topAnchor),
        ]
        let boxCenterY = previewContainer.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -14)
        let boxTopMin = previewContainer.topAnchor.constraint(greaterThanOrEqualTo: topBar.bottomAnchor, constant: 8)
        let boxBottomMax = previewContainer.bottomAnchor.constraint(lessThanOrEqualTo: deck.topAnchor, constant: -8)
        framedConstraints = [boxCenterY, boxTopMin, boxBottomMax]

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            topBar.heightAnchor.constraint(equalToConstant: 38),

            closeBtn.leadingAnchor.constraint(equalTo: topBar.leadingAnchor),
            closeBtn.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            flipBtn.trailingAnchor.constraint(equalTo: topBar.trailingAnchor),
            flipBtn.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            topCapsule.centerXAnchor.constraint(equalTo: topBar.centerXAnchor),
            topCapsule.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            topCapsule.heightAnchor.constraint(equalToConstant: 36),
            centerStack.topAnchor.constraint(equalTo: topCapsule.topAnchor, constant: 2),
            centerStack.bottomAnchor.constraint(equalTo: topCapsule.bottomAnchor, constant: -2),
            centerStack.leadingAnchor.constraint(equalTo: topCapsule.leadingAnchor, constant: 3),
            centerStack.trailingAnchor.constraint(equalTo: topCapsule.trailingAnchor, constant: -3),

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

            gridOverlay.topAnchor.constraint(equalTo: previewContainer.topAnchor),
            gridOverlay.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor),
            gridOverlay.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor),
            gridOverlay.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor),

            irisView.topAnchor.constraint(equalTo: previewContainer.topAnchor),
            irisView.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor),
            irisView.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor),
            irisView.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor),

            zoomPill.centerXAnchor.constraint(equalTo: previewContainer.centerXAnchor),
            zoomPill.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor, constant: -14),
            zoomPill.heightAnchor.constraint(equalToConstant: 31),

            zoomDial.centerXAnchor.constraint(equalTo: previewContainer.centerXAnchor),
            zoomDial.bottomAnchor.constraint(equalTo: zoomPill.topAnchor, constant: -7),
            zoomDial.widthAnchor.constraint(equalToConstant: 244),
            zoomDial.heightAnchor.constraint(equalToConstant: 50),

            deck.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            deck.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            deck.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            deck.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -68),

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
            shutterWell.topAnchor.constraint(equalTo: deck.topAnchor, constant: 8),
            shutterWell.widthAnchor.constraint(equalToConstant: 56),
            shutterWell.heightAnchor.constraint(equalToConstant: 52),

            shutterBtn.centerXAnchor.constraint(equalTo: shutterWell.centerXAnchor),
            shutterBtn.centerYAnchor.constraint(equalTo: shutterWell.centerYAnchor),
            shutterBtn.widthAnchor.constraint(equalToConstant: 48),
            shutterBtn.heightAnchor.constraint(equalToConstant: 44),

            shutterIcon.centerXAnchor.constraint(equalTo: shutterBtn.centerXAnchor),
            shutterIcon.centerYAnchor.constraint(equalTo: shutterBtn.centerYAnchor),

            recDotInner.centerXAnchor.constraint(equalTo: shutterBtn.centerXAnchor),
            recDotInner.centerYAnchor.constraint(equalTo: shutterBtn.centerYAnchor),
            recDotInner.widthAnchor.constraint(equalToConstant: 19),
            recDotInner.heightAnchor.constraint(equalToConstant: 19),

            libBtn.leadingAnchor.constraint(equalTo: deck.leadingAnchor, constant: 18),
            libBtn.centerYAnchor.constraint(equalTo: shutterWell.centerYAnchor),
            libBtn.widthAnchor.constraint(equalToConstant: 46),
            libBtn.heightAnchor.constraint(equalToConstant: 46),

            libThumbView.topAnchor.constraint(equalTo: libBtn.topAnchor, constant: 3),
            libThumbView.bottomAnchor.constraint(equalTo: libBtn.bottomAnchor, constant: -5),
            libThumbView.leadingAnchor.constraint(equalTo: libBtn.leadingAnchor, constant: 3),
            libThumbView.trailingAnchor.constraint(equalTo: libBtn.trailingAnchor, constant: -3),

            libFallbackIcon.centerXAnchor.constraint(equalTo: libBtn.centerXAnchor),
            libFallbackIcon.centerYAnchor.constraint(equalTo: libBtn.centerYAnchor),

            modeHousing.trailingAnchor.constraint(equalTo: deck.trailingAnchor, constant: -14),
            modeHousing.centerYAnchor.constraint(equalTo: shutterWell.centerYAnchor),
            modeContainer.topAnchor.constraint(equalTo: modeHousing.topAnchor, constant: 4),
            modeContainer.bottomAnchor.constraint(equalTo: modeHousing.bottomAnchor, constant: -4),
            modeContainer.leadingAnchor.constraint(equalTo: modeHousing.leadingAnchor, constant: 6),
            modeContainer.trailingAnchor.constraint(equalTo: modeHousing.trailingAnchor, constant: -6),

            modePhotoBtn.widthAnchor.constraint(equalToConstant: 20),
            modePhotoBtn.heightAnchor.constraint(equalToConstant: 24),
            modeVideoBtn.widthAnchor.constraint(equalToConstant: 20),
            modeVideoBtn.heightAnchor.constraint(equalToConstant: 24),

            modeTrack.widthAnchor.constraint(equalToConstant: 40),
            modeTrack.heightAnchor.constraint(equalToConstant: 22),

            thumbLeft,
            modeThumb.centerYAnchor.constraint(equalTo: modeTrack.centerYAnchor),
            modeThumb.widthAnchor.constraint(equalToConstant: 16),
            modeThumb.heightAnchor.constraint(equalToConstant: 16),

            flashBurstView.topAnchor.constraint(equalTo: view.topAnchor),
            flashBurstView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            flashBurstView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            flashBurstView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        applyAspectLayout(animated: false)
    }

    private func applyAspectLayout(animated: Bool) {
        NSLayoutConstraint.deactivate(fullBleedConstraints)
        NSLayoutConstraint.deactivate(framedConstraints)
        framedAspectConstraint?.isActive = false
        framedAspectConstraint = nil

        if frameAspect == "9:16" {
            NSLayoutConstraint.activate(fullBleedConstraints)
            previewContainer.layer.cornerRadius = 18
            previewContainer.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            previewContainer.layer.borderWidth = 0
        } else {
            let mult: CGFloat = (frameAspect == "4:5") ? 1.25 : 1.0
            let arC = previewContainer.heightAnchor.constraint(equalTo: previewContainer.widthAnchor, multiplier: mult)
            arC.priority = UILayoutPriority(999)
            framedAspectConstraint = arC
            NSLayoutConstraint.activate(framedConstraints + [arC])
            previewContainer.layer.cornerRadius = 0
            previewContainer.layer.borderWidth = 0.5
            previewContainer.layer.borderColor = UIColor(red: 1.0, green: 0.94, blue: 0.88, alpha: 0.14).cgColor
        }

        if animated {
            UIView.animate(withDuration: 0.24, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0.3) {
                self.view.layoutIfNeeded()
                self.previewLayer.frame = self.previewContainer.bounds
            }
        }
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
                self.zoomDial.minZoom = foundUW ? 0.5 : 1.0
                self.zoomDial.maxZoom = 6.0
                self.rebuildZoomPills()
                self.irisView.openIris(animated: true)
            }
        }
    }

    private func rebuildZoomPills() {
        zoomPill.arrangedSubviews.forEach { $0.removeFromSuperview() }
        zoomButtons = []
        let options: [(CGFloat, String)] = hasUltraWide
            ? [(0.5, "0.5×"), (1.0, "1×"), (2.0, "2×"), (3.0, "3×")]
            : [(1.0, "1×"), (2.0, "2×"), (3.0, "3×")]

        for (zVal, title) in options {
            let btn = UIButton(type: .custom)
            btn.setTitle(title, for: .normal)
            btn.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold)
            btn.layer.cornerRadius = 12.5
            btn.contentEdgeInsets = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
            btn.tag = Int(round(zVal * 10))
            btn.addTarget(self, action: #selector(tapZoomPreset(_:)), for: .touchUpInside)
            zoomPill.addArrangedSubview(btn)
            zoomButtons.append((zVal, btn))
        }
        highlightZoomButton()
    }

    private func formatZoom(_ z: CGFloat) -> String {
        let r = (z * 10).rounded() / 10
        if abs(r - r.rounded()) < 0.01 { return "\(Int(r.rounded()))×" }
        return String(format: "%.1f×", r)
    }

    private func highlightZoomButton() {
        guard !zoomButtons.isEmpty else { return }
        var closestIdx = 0
        var minDiff: CGFloat = 999
        for (idx, item) in zoomButtons.enumerated() {
            let d = abs(item.0 - currentDisplayZoom)
            if d < minDiff { minDiff = d; closestIdx = idx }
        }
        for (idx, item) in zoomButtons.enumerated() {
            let on = idx == closestIdx
            item.1.backgroundColor = on ? UIColor(red: 0.67, green: 0.45, blue: 0.32, alpha: 1) : .clear
            item.1.setTitleColor(on ? UIColor(red: 1, green: 0.98, blue: 0.95, alpha: 1) : UIColor(white: 1, alpha: 0.78), for: .normal)
            item.1.setTitle(on ? formatZoom(currentDisplayZoom) : formatZoom(item.0), for: .normal)
        }
    }

    private func setDisplayZoom(_ displayZoom: CGFloat, animated: Bool = false, hapticStops: Bool = false) {
        guard let dev = videoInput?.device else { return }
        let minDisplay: CGFloat = hasUltraWide ? 0.5 : 1.0
        let clampedDisplay = max(minDisplay, min(6.0, displayZoom))
        let hwFactor = max(1.0, min(dev.activeFormat.videoMaxZoomFactor, clampedDisplay * wideZoomFactor))
        currentDisplayZoom = hwFactor / wideZoomFactor
        try? dev.lockForConfiguration()
        if animated {
            dev.cancelVideoZoomRamp()
            dev.ramp(toVideoZoomFactor: hwFactor, withRate: 8.5)
        } else {
            dev.cancelVideoZoomRamp()
            dev.videoZoomFactor = hwFactor
        }
        dev.unlockForConfiguration()

        if hapticStops {
            for stop: CGFloat in [0.5, 1.0, 2.0, 3.0, 5.0] {
                if abs(currentDisplayZoom - stop) < 0.055 && lastStopTick != stop {
                    lastStopTick = stop
                    selHaptic.selectionChanged()
                }
            }
        }
        zoomDial.update(zoom: currentDisplayZoom)
        highlightZoomButton()
    }

    private func showZoomDial(autoHideAfter delay: TimeInterval? = nil) {
        dialHideTimer?.invalidate()
        zoomDial.update(zoom: currentDisplayZoom)
        if zoomDial.alpha < 0.99 {
            UIView.animate(withDuration: 0.16) { self.zoomDial.alpha = 1 }
        }
        if let delay {
            dialHideTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                Task { @MainActor in
                    UIView.animate(withDuration: 0.2) { self?.zoomDial.alpha = 0 }
                }
            }
        }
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
            flashBtn.setLabel("On", symbol: "bolt.fill")
            flashBtn.isActive = true
        case .on:
            flashMode = .off
            flashBtn.setLabel("Off", symbol: "bolt.slash.fill")
            flashBtn.isActive = false
        default:
            flashMode = .auto
            flashBtn.setLabel("Auto", symbol: "bolt.fill")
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

    @objc private func tapAspect() {
        lightHaptic.impactOccurred()
        if frameAspect == "9:16" {
            frameAspect = "4:5"
            arBtn.setLabel("4:5", symbol: nil)
            arBtn.isActive = true
        } else if frameAspect == "4:5" {
            frameAspect = "1:1"
            arBtn.setLabel("1:1", symbol: nil)
            arBtn.isActive = true
        } else {
            frameAspect = "9:16"
            arBtn.setLabel("9:16", symbol: nil)
            arBtn.isActive = false
        }
        applyAspectLayout(animated: true)
    }

    @objc private func tapFlip() {
        guard !isRecording else { return }
        lightHaptic.impactOccurred()
        irisView.closeIris(animated: true)
        let nextPos: AVCaptureDevice.Position = (position == .back) ? .front : .back
        configureSession(position: nextPos, withAudio: isVideoMode)
    }

    @objc private func tapZoomPreset(_ sender: UIButton) {
        lightHaptic.impactOccurred()
        setDisplayZoom(CGFloat(sender.tag) / 10.0, animated: true)
        showZoomDial(autoHideAfter: 0.9)
    }

    @objc private func handleZoomPan(_ gr: UIPanGestureRecognizer) {
        switch gr.state {
        case .began:
            panStartZoom = currentDisplayZoom
            selHaptic.prepare()
            showZoomDial()
        case .changed:
            let dx = gr.translation(in: previewContainer).x
            // Smooth logarithmic feel across 0.5x -> 6x
            let factor = pow(2.0, dx / 95.0)
            setDisplayZoom(panStartZoom * factor, animated: false, hapticStops: true)
        default:
            showZoomDial(autoHideAfter: 0.85)
        }
    }

    @objc private func handlePinch(_ gr: UIPinchGestureRecognizer) {
        if gr.state == .began {
            pinchStartZoom = currentDisplayZoom
            selHaptic.prepare()
            showZoomDial()
        } else if gr.state == .changed {
            setDisplayZoom(pinchStartZoom * gr.scale, animated: false, hapticStops: true)
        } else {
            showZoomDial(autoHideAfter: 0.8)
        }
    }

    @objc private func handleTapFocus(_ gr: UITapGestureRecognizer) {
        let pt = gr.location(in: previewContainer)
        if zoomPill.frame.insetBy(dx: -10, dy: -10).contains(pt) { return }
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

    private func setVideoMode(_ video: Bool) {
        guard allowVideo, !isRecording, isVideoMode != video else { return }
        lightHaptic.impactOccurred()
        isVideoMode = video
        syncModeSwitchAppearance(animated: true)
        configureSession(position: position, withAudio: isVideoMode)
    }

    private func syncModeSwitchAppearance(animated: Bool) {
        modeThumbLeft?.constant = isVideoMode ? 21 : 3
        shutterIcon.isHidden = isVideoMode
        recDotInner.isHidden = !isVideoMode
        let activeTint = UIColor(red: 1.0, green: 0.96, blue: 0.90, alpha: 1.0)
        let mutedTint = UIColor(red: 1.0, green: 0.96, blue: 0.90, alpha: 0.42)
        modePhotoBtn.tintColor = isVideoMode ? mutedTint : activeTint
        modeVideoBtn.tintColor = isVideoMode ? activeTint : mutedTint
        if animated {
            UIView.animate(withDuration: 0.22, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.4) {
                self.modeTrack.layoutIfNeeded()
            }
        }
    }

    @objc private func tapModePhoto() { setVideoMode(false) }
    @objc private func tapModeVideo() { setVideoMode(true) }
    @objc private func tapModeToggle() { setVideoMode(!isVideoMode) }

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

    // MARK: - Full-Sensor Apple HDR Still Capture (ready for ANY aspect ratio in Studio!)

    private func captureStillPhoto() {
        shutterBtn.isEnabled = false
        let useFrontScreenFlash = (position == .front && flashMode == .on)

        let fire = { [weak self] in
            guard let self else { return }
            let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            if self.position == .back, self.photoOutput.supportedFlashModes.contains(self.flashMode) {
                settings.flashMode = self.flashMode
            }
            self.irisView.blinkShutter()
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
            let normalized = Self.renderCapturedPhoto(img, mirror: self.position == .front, aspect: self.frameAspect, maxLongEdge: 1440)
            guard let jpg = normalized.jpegData(compressionQuality: 0.88) else {
                self.finish(with: ["kind": "cancel"])
                return
            }
            self.finish(with: [
                "kind": "image",
                "mime": "image/jpeg",
                "aspect": self.frameAspect,
                "data": jpg.base64EncodedString(),
            ])
        }
    }

    private static func renderCapturedPhoto(_ image: UIImage, mirror: Bool, aspect: String, maxLongEdge: CGFloat) -> UIImage {
        let size = image.size
        let srcW = max(1, size.width)
        let srcH = max(1, size.height)
        let srcAr = srcW / srcH

        // When shooting in default 9:16, crop cleanly to exact 9:16 (zero black borders!).
        // Otherwise preserve full sensor framing so any aspect ratio remains available in Share Studio.
        let targetAr: CGFloat? = (aspect == "9:16") ? (9.0 / 16.0) : nil
        let outW: CGFloat
        let outH: CGFloat
        if let tAr = targetAr {
            if tAr >= 1.0 {
                outW = maxLongEdge
                outH = round(maxLongEdge / tAr)
            } else {
                outH = min(1920, maxLongEdge * 1.12)
                outW = round(outH * tAr)
            }
        } else {
            let scale = min(1.0, maxLongEdge / max(srcW, srcH))
            outW = max(320, round(srcW * scale))
            outH = max(320, round(srcH * scale))
        }
        let outSize = CGSize(width: outW, height: outH)

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        let renderer = UIGraphicsImageRenderer(size: outSize, format: fmt)
        return renderer.image { ctx in
            if mirror {
                ctx.cgContext.translateBy(x: outW, y: 0)
                ctx.cgContext.scaleBy(x: -1, y: 1)
            }
            let drawRect: CGRect
            if let tAr = targetAr {
                if srcAr > tAr {
                    let drawH = outH
                    let drawW = outH * srcAr
                    drawRect = CGRect(x: (outW - drawW) / 2, y: 0, width: drawW, height: drawH)
                } else {
                    let drawW = outW
                    let drawH = outW / srcAr
                    drawRect = CGRect(x: 0, y: (outH - drawH) / 2, width: drawW, height: drawH)
                }
            } else {
                drawRect = CGRect(origin: .zero, size: outSize)
            }
            image.draw(in: drawRect)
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
        shutterWell.layer.borderColor = UIColor(red: 1.0, green: 0.3, blue: 0.35, alpha: 0.78).cgColor
        UIView.animate(withDuration: 0.16) {
            self.recDotInner.layer.cornerRadius = 4
            self.recDotInner.transform = CGAffineTransform(scaleX: 0.84, y: 0.84)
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
        shutterWell.layer.borderColor = UIColor(red: 1.0, green: 0.94, blue: 0.88, alpha: 0.18).cgColor
        UIView.animate(withDuration: 0.16) {
            self.recDotInner.layer.cornerRadius = 9.5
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
                "aspect": self.frameAspect,
                "data": bytes.base64EncodedString(),
            ])
        }
    }

    private func finish(with payload: [String: Any]) {
        guard !didFinish else { return }
        didFinish = true
        recTimer?.invalidate()
        dialHideTimer?.invalidate()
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

// =========================================================================
// MARK: - 2011 iOS 5 Camera Helper Views (Symmetrical Iris, Zoom Ruler, Pills)
// =========================================================================

/// 100% mathematically symmetrical 8-blade mechanical aperture iris shutter.
private final class MechanicalIrisView: UIView {
    private var bladeLayers: [CAShapeLayer] = []
    private let centerRing = CAShapeLayer()
    private var isClosed = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = true
        for _ in 0..<8 {
            let blade = CAShapeLayer()
            blade.fillColor = UIColor(red: 0.13, green: 0.098, blue: 0.076, alpha: 1).cgColor
            blade.strokeColor = UIColor(red: 0.88, green: 0.76, blue: 0.64, alpha: 0.18).cgColor
            blade.lineWidth = 1.0
            layer.addSublayer(blade)
            bladeLayers.append(blade)
        }
        centerRing.fillColor = UIColor(red: 0.08, green: 0.06, blue: 0.045, alpha: 1).cgColor
        centerRing.strokeColor = UIColor(red: 0.88, green: 0.76, blue: 0.64, alpha: 0.24).cgColor
        centerRing.lineWidth = 1.2
        layer.addSublayer(centerRing)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let cx = bounds.midX
        let cy = bounds.midY
        let r = hypot(bounds.width, bounds.height) * 0.72
        guard r > 10 else { return }

        // One exact curved crescent-wedge blade path centered on origin (0,0), repeated at 8 exact 45-degree angles!
        let path = UIBezierPath()
        path.move(to: .zero)
        path.addQuadCurve(to: CGPoint(x: r * 0.42, y: -r * 0.92), controlPoint: CGPoint(x: r * 0.06, y: -r * 0.48))
        path.addLine(to: CGPoint(x: r * 0.98, y: -r * 0.34))
        path.addQuadCurve(to: .zero, controlPoint: CGPoint(x: r * 0.46, y: -r * 0.1))
        path.close()

        for (i, blade) in bladeLayers.enumerated() {
            blade.position = CGPoint(x: cx, y: cy)
            blade.path = path.cgPath
            blade.transform = bladeTransform(index: i, closed: isClosed, radius: r)
        }
        centerRing.position = CGPoint(x: cx, y: cy)
        centerRing.path = UIBezierPath(ovalIn: CGRect(x: -18, y: -18, width: 36, height: 36)).cgPath
        centerRing.opacity = isClosed ? 0.95 : 0
    }

    private func bladeTransform(index: Int, closed: Bool, radius: CGFloat) -> CATransform3D {
        let angle = CGFloat(index) * (.pi / 4.0)
        var t = CATransform3DIdentity
        t = CATransform3DRotate(t, angle, 0, 0, 1)
        if !closed {
            t = CATransform3DTranslate(t, 0, -radius * 0.85, 0)
            t = CATransform3DRotate(t, -0.26, 0, 0, 1)
        }
        return t
    }

    func openIris(animated: Bool) {
        isClosed = false
        let r = max(200, hypot(bounds.width, bounds.height) * 0.72)
        applyTransforms(closed: false, radius: r, duration: animated ? 0.32 : 0)
    }

    func closeIris(animated: Bool) {
        isClosed = true
        let r = max(200, hypot(bounds.width, bounds.height) * 0.72)
        applyTransforms(closed: true, radius: r, duration: animated ? 0.14 : 0)
    }

    func blinkShutter() {
        closeIris(animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
            self?.openIris(animated: true)
        }
    }

    private func applyTransforms(closed: Bool, radius: CGFloat, duration: CFTimeInterval) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0))
        for (i, blade) in bladeLayers.enumerated() {
            blade.transform = bladeTransform(index: i, closed: closed, radius: radius)
            blade.opacity = closed ? 1.0 : 0.0
        }
        centerRing.opacity = closed ? 0.95 : 0.0
        centerRing.transform = closed ? CATransform3DIdentity : CATransform3DMakeScale(1.5, 1.5, 1)
        CATransaction.commit()
    }
}

/// Tactile 2011 Zoom Ruler Dial shown while dragging horizontally or pinching zoom.
private final class ZoomRulerDialView: UIView {
    var minZoom: CGFloat = 0.5
    var maxZoom: CGFloat = 6.0
    private var currentZoom: CGFloat = 1.0

    private let readout = UILabel()
    private let rulerView = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.065, green: 0.045, blue: 0.032, alpha: 0.88)
        layer.cornerRadius = 15
        layer.borderWidth = 1
        layer.borderColor = UIColor(red: 0.88, green: 0.76, blue: 0.64, alpha: 0.3).cgColor
        clipsToBounds = true

        readout.translatesAutoresizingMaskIntoConstraints = false
        readout.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .heavy)
        readout.textColor = UIColor(red: 0.96, green: 0.85, blue: 0.74, alpha: 1)
        readout.textAlignment = .center
        readout.text = "1.0×"
        addSubview(readout)

        rulerView.translatesAutoresizingMaskIntoConstraints = false
        rulerView.backgroundColor = .clear
        addSubview(rulerView)

        NSLayoutConstraint.activate([
            readout.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            readout.centerXAnchor.constraint(equalTo: centerXAnchor),
            rulerView.topAnchor.constraint(equalTo: readout.bottomAnchor, constant: 2),
            rulerView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            rulerView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            rulerView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(zoom: CGFloat) {
        currentZoom = zoom
        readout.text = String(format: "%.1f×", zoom)
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let midX = rect.midX
        let bottomY = rect.height - 6
        let pxPerTenth: CGFloat = 7.5
        let curTick = currentZoom * 10.0

        for t in Int(round(minZoom * 10))...Int(round(maxZoom * 10)) {
            let x = midX + (CGFloat(t) - curTick) * pxPerTenth
            if x < 12 || x > rect.width - 12 { continue }
            let major = (t == 5 || t == 10 || t == 20 || t == 30 || t == 40 || t == 50 || t == 60)
            let h: CGFloat = major ? 13 : 7
            ctx.setStrokeColor(UIColor(red: 1, green: 0.96, blue: 0.91, alpha: major ? 0.85 : 0.34).cgColor)
            ctx.setLineWidth(major ? 1.8 : 1.1)
            ctx.move(to: CGPoint(x: x, y: bottomY))
            ctx.addLine(to: CGPoint(x: x, y: bottomY - h))
            ctx.strokePath()
        }

        // Center caramel needle
        ctx.setStrokeColor(UIColor(red: 0.89, green: 0.69, blue: 0.52, alpha: 1).cgColor)
        ctx.setLineWidth(2.2)
        ctx.move(to: CGPoint(x: midX, y: bottomY + 1))
        ctx.addLine(to: CGPoint(x: midX, y: bottomY - 17))
        ctx.strokePath()
    }
}

private final class GlossyPillButton: UIButton {
    private let grad = CAGradientLayer()
    var isActive: Bool = false { didSet { updateStyle() } }

    init(title: String?, symbol: String?) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        layer.cornerRadius = 15.5
        clipsToBounds = true
        layer.borderWidth = 1
        layer.insertSublayer(grad, at: 0)

        tintColor = UIColor(red: 1.0, green: 0.98, blue: 0.95, alpha: 1)
        setTitleColor(UIColor(red: 1.0, green: 0.98, blue: 0.95, alpha: 1), for: .normal)
        titleLabel?.font = .systemFont(ofSize: 11.5, weight: .bold)

        setLabel(title, symbol: symbol)
        if title == nil {
            widthAnchor.constraint(equalToConstant: 32).isActive = true
        } else {
            contentEdgeInsets = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        }
        heightAnchor.constraint(equalToConstant: 31).isActive = true
        updateStyle()
    }

    required init?(coder: NSCoder) { fatalError() }

    func setLabel(_ text: String?, symbol: String?) {
        if let symbol {
            let cfg = UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)
            setImage(UIImage(systemName: symbol, withConfiguration: cfg), for: .normal)
        } else {
            setImage(nil, for: .normal)
        }
        if let text {
            setTitle(symbol != nil ? " \(text)" : text, for: .normal)
        } else {
            setTitle(nil, for: .normal)
        }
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
        ctx.setStrokeColor(UIColor(red: 1.0, green: 0.96, blue: 0.91, alpha: 0.34).cgColor)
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
        let gold = UIColor(red: 0.91, green: 0.72, blue: 0.53, alpha: 1).cgColor
        ctx.setStrokeColor(gold)
        ctx.setLineWidth(1.8)
        let inset = rect.insetBy(dx: 1.5, dy: 1.5)
        ctx.stroke(inset)
        let tick: CGFloat = 6
        ctx.move(to: CGPoint(x: inset.midX, y: inset.minY)); ctx.addLine(to: CGPoint(x: inset.midX, y: inset.minY + tick))
        ctx.move(to: CGPoint(x: inset.midX, y: inset.maxY)); ctx.addLine(to: CGPoint(x: inset.midX, y: inset.maxY - tick))
        ctx.move(to: CGPoint(x: inset.minX, y: inset.midY)); ctx.addLine(to: CGPoint(x: inset.minX + tick, y: inset.midY))
        ctx.move(to: CGPoint(x: inset.maxX, y: inset.midY)); ctx.addLine(to: CGPoint(x: inset.maxX - tick, y: inset.midY))
        ctx.strokePath()
    }

    func animate(at point: CGPoint) {
        center = point
        layer.removeAllAnimations()
        transform = CGAffineTransform(scaleX: 1.45, y: 1.45)
        alpha = 1
        UIView.animate(withDuration: 0.22, delay: 0, usingSpringWithDamping: 0.72, initialSpringVelocity: 0.4) {
            self.transform = .identity
        } completion: { _ in
            UIView.animate(withDuration: 0.28, delay: 0.55) {
                self.alpha = 0
            }
        }
    }
}

// =========================================================================
// MARK: - Native PhotoKit Recents & Albums Gallery Picker (v2.5)
// Tile #1 = Retrogram Camera | Full iPhone Photos Albums Switcher
// =========================================================================

@MainActor
final class RetrogramGalleryPickerViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private struct AlbumEntry {
        let title: String
        let collection: PHAssetCollection?
        let count: Int
    }

    private struct ExportedMedia: Sendable {
        let kind: String
        let mime: String
        let data: String
    }

    private final class ResumeOnce: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func tryClaim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if done { return false }
            done = true
            return true
        }
    }

    private let allowMulti: Bool
    private let onFinish: ([String: Any]) -> Void
    private var didFinish = false

    private let imageManager = PHCachingImageManager()
    private var albums: [AlbumEntry] = []
    private var activeAlbumIdx = 0
    private var assets: PHFetchResult<PHAsset>?
    private var multiSelectMode = false
    private var selectedIds: [String] = []
    private var isExporting = false

    private let headerBar = UIView()
    private let headerGrad = CAGradientLayer()
    private let cancelBtn = UIButton(type: .system)
    private let albumBtn = UIButton(type: .system)
    private let rightBtn = UIButton(type: .system)

    private var collectionView: UICollectionView!
    private let emptyStack = UIStackView()
    private let busyOverlay = UIView()
    private let busySpinner = UIActivityIndicatorView(style: .large)
    private let lightHaptic = UIImpactFeedbackGenerator(style: .light)

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    init(allowMulti: Bool, onFinish: @escaping ([String: Any]) -> Void) {
        self.allowMulti = allowMulti
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.078, green: 0.078, blue: 0.082, alpha: 1) // #141415 charcoal
                : UIColor(red: 0.925, green: 0.894, blue: 0.847, alpha: 1) // #ece4d8 cream linen
        }
        setupUI()
        checkPhotoPermissionAndLoad()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        headerGrad.frame = headerBar.bounds
        applyThemeGradients()
    }

    private func applyThemeGradients() {
        let dark = traitCollection.userInterfaceStyle == .dark
        if dark {
            headerGrad.colors = [
                UIColor(red: 0.30, green: 0.215, blue: 0.16, alpha: 1).cgColor,
                UIColor(red: 0.231, green: 0.165, blue: 0.122, alpha: 1).cgColor, // #3b2a1f
                UIColor(red: 0.155, green: 0.105, blue: 0.075, alpha: 1).cgColor,
            ]
        } else {
            headerGrad.colors = [
                UIColor(red: 0.71, green: 0.515, blue: 0.39, alpha: 1).cgColor,
                UIColor(red: 0.627, green: 0.443, blue: 0.333, alpha: 1).cgColor, // #a07155
                UIColor(red: 0.49, green: 0.325, blue: 0.225, alpha: 1).cgColor,
            ]
        }
        headerGrad.locations = [0.0, 0.5, 1.0]
    }

    private func styleLeatherButton(_ btn: UIButton) {
        btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        btn.setTitleColor(UIColor(red: 1.0, green: 0.98, blue: 0.95, alpha: 1), for: .normal)
        btn.backgroundColor = UIColor(white: 0, alpha: 0.22)
        btn.layer.cornerRadius = 7
        btn.layer.borderWidth = 1
        btn.layer.borderColor = UIColor(red: 0.18, green: 0.11, blue: 0.06, alpha: 0.68).cgColor
        btn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 11, bottom: 6, right: 11)
        btn.titleLabel?.layer.shadowColor = UIColor.black.cgColor
        btn.titleLabel?.layer.shadowOffset = CGSize(width: 0, height: -1)
        btn.titleLabel?.layer.shadowOpacity = 0.55
        btn.titleLabel?.layer.shadowRadius = 0
    }

    private func setupUI() {
        // Classic Retrogram caramel / espresso leather top bar (adaptive Light/Dark!)
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        headerBar.layer.addSublayer(headerGrad)
        applyThemeGradients()
        view.addSubview(headerBar)

        let headerLine = UIView()
        headerLine.translatesAutoresizingMaskIntoConstraints = false
        headerLine.backgroundColor = UIColor(red: 0.14, green: 0.09, blue: 0.05, alpha: 0.9)
        headerBar.addSubview(headerLine)

        cancelBtn.translatesAutoresizingMaskIntoConstraints = false
        cancelBtn.setTitle("Cancel", for: .normal)
        styleLeatherButton(cancelBtn)
        cancelBtn.addTarget(self, action: #selector(tapCancel), for: .touchUpInside)
        headerBar.addSubview(cancelBtn)

        albumBtn.translatesAutoresizingMaskIntoConstraints = false
        albumBtn.setTitle("Recents ▾", for: .normal)
        styleLeatherButton(albumBtn)
        albumBtn.titleLabel?.font = .systemFont(ofSize: 14.5, weight: .bold)
        albumBtn.showsMenuAsPrimaryAction = true
        headerBar.addSubview(albumBtn)

        rightBtn.translatesAutoresizingMaskIntoConstraints = false
        styleLeatherButton(rightBtn)
        rightBtn.addTarget(self, action: #selector(tapRightAction), for: .touchUpInside)
        rightBtn.isHidden = !allowMulti
        headerBar.addSubview(rightBtn)
        syncRightButton()

        // 3-column instant-print square photo grid with Tile #1 = Retrogram Camera!
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 5
        layout.minimumLineSpacing = 5
        layout.sectionInset = UIEdgeInsets(top: 6, left: 6, bottom: 16, right: 6)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = .clear
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(GalleryCameraCell.self, forCellWithReuseIdentifier: "cam")
        collectionView.register(GalleryMediaCell.self, forCellWithReuseIdentifier: "media")
        view.addSubview(collectionView)

        // Empty / permission state
        emptyStack.translatesAutoresizingMaskIntoConstraints = false
        emptyStack.axis = .vertical
        emptyStack.alignment = .center
        emptyStack.spacing = 12
        emptyStack.isHidden = true

        let emptyTitle = UILabel()
        emptyTitle.text = "Allow Photos Access"
        emptyTitle.font = .boldSystemFont(ofSize: 18)
        emptyTitle.textColor = UIColor(red: 1, green: 0.98, blue: 0.95, alpha: 1)

        let emptySub = UILabel()
        emptySub.text = "Enable Photos access in iPhone Settings to browse Recents & Albums — or tap Camera to shoot a new photo."
        emptySub.font = .systemFont(ofSize: 14)
        emptySub.textColor = UIColor(red: 0.78, green: 0.73, blue: 0.68, alpha: 1)
        emptySub.numberOfLines = 0
        emptySub.textAlignment = .center

        var sCfg = UIButton.Configuration.filled()
        sCfg.title = "Open Settings"
        sCfg.baseBackgroundColor = UIColor(red: 0.627, green: 0.443, blue: 0.333, alpha: 1)
        sCfg.baseForegroundColor = .white
        let settingsBtn = UIButton(configuration: sCfg)
        settingsBtn.addTarget(self, action: #selector(tapOpenSettings), for: .touchUpInside)

        emptyStack.addArrangedSubview(emptyTitle)
        emptyStack.addArrangedSubview(emptySub)
        emptyStack.addArrangedSubview(settingsBtn)
        view.addSubview(emptyStack)

        busyOverlay.translatesAutoresizingMaskIntoConstraints = false
        busyOverlay.backgroundColor = UIColor(white: 0, alpha: 0.55)
        busyOverlay.isHidden = true
        busySpinner.translatesAutoresizingMaskIntoConstraints = false
        busySpinner.color = UIColor(red: 1, green: 0.97, blue: 0.92, alpha: 1)
        busyOverlay.addSubview(busySpinner)
        view.addSubview(busyOverlay)

        NSLayoutConstraint.activate([
            headerBar.topAnchor.constraint(equalTo: view.topAnchor),
            headerBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            headerBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 48),

            headerLine.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor),
            headerLine.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor),
            headerLine.bottomAnchor.constraint(equalTo: headerBar.bottomAnchor),
            headerLine.heightAnchor.constraint(equalToConstant: 1),

            cancelBtn.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: 14),
            cancelBtn.bottomAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: -10),

            albumBtn.centerXAnchor.constraint(equalTo: headerBar.centerXAnchor),
            albumBtn.centerYAnchor.constraint(equalTo: cancelBtn.centerYAnchor),

            rightBtn.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -12),
            rightBtn.centerYAnchor.constraint(equalTo: cancelBtn.centerYAnchor),

            collectionView.topAnchor.constraint(equalTo: headerBar.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emptyStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyStack.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 40),
            emptyStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            emptyStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),

            busyOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            busyOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            busyOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            busyOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            busySpinner.centerXAnchor.constraint(equalTo: busyOverlay.centerXAnchor),
            busySpinner.centerYAnchor.constraint(equalTo: busyOverlay.centerYAnchor),
        ])
    }

    private func syncRightButton() {
        guard allowMulti else { rightBtn.isHidden = true; return }
        rightBtn.isHidden = false
        if multiSelectMode {
            if selectedIds.isEmpty {
                rightBtn.setTitle("Done", for: .normal)
                rightBtn.backgroundColor = UIColor(red: 0.627, green: 0.443, blue: 0.333, alpha: 0.42)
            } else {
                rightBtn.setTitle("Next (\(selectedIds.count))", for: .normal)
                rightBtn.backgroundColor = UIColor(red: 0.627, green: 0.443, blue: 0.333, alpha: 1.0)
            }
        } else {
            rightBtn.setTitle("Multiple", for: .normal)
            rightBtn.backgroundColor = UIColor(red: 0.627, green: 0.443, blue: 0.333, alpha: 0.42)
        }
    }

    private func checkPhotoPermissionAndLoad() {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .authorized || status == .limited {
            loadAlbums()
        } else if status == .notDetermined {
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] next in
                Task { @MainActor in
                    guard let self else { return }
                    if next == .authorized || next == .limited { self.loadAlbums() }
                    else { self.emptyStack.isHidden = false }
                }
            }
        } else {
            emptyStack.isHidden = false
        }
    }

    private func fetchOptions() -> PHFetchOptions {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opts.predicate = NSPredicate(format: "mediaType == %d || mediaType == %d", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        return opts
    }

    private func loadAlbums() {
        emptyStack.isHidden = true
        var found: [AlbumEntry] = []

        // 1. Recents (all photos & videos)
        let allAssets = PHAsset.fetchAssets(with: fetchOptions())
        found.append(AlbumEntry(title: "Recents", collection: nil, count: allAssets.count))

        // 2. Useful Smart Albums (Favorites, Selfies, Screenshots, Videos, Live Photos)
        let smartTypes: [PHAssetCollectionSubtype] = [
            .smartAlbumFavorites,
            .smartAlbumSelfPortraits,
            .smartAlbumScreenshots,
            .smartAlbumVideos,
        ]
        for sub in smartTypes {
            let colls = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: sub, options: nil)
            colls.enumerateObjects { coll, _, _ in
                let cnt = PHAsset.fetchAssets(in: coll, options: self.fetchOptions()).count
                if cnt > 0, let name = coll.localizedTitle {
                    found.append(AlbumEntry(title: name, collection: coll, count: cnt))
                }
            }
        }

        // 3. User-created Albums in the native Photos app
        let userAlbums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        userAlbums.enumerateObjects { coll, _, _ in
            let cnt = PHAsset.fetchAssets(in: coll, options: self.fetchOptions()).count
            if cnt > 0, let name = coll.localizedTitle {
                found.append(AlbumEntry(title: name, collection: coll, count: cnt))
            }
        }

        albums = found
        activeAlbumIdx = 0
        rebuildAlbumMenu()
        selectAlbum(index: 0)
    }

    private func rebuildAlbumMenu() {
        let actions = albums.enumerated().map { idx, alb in
            UIAction(
                title: "\(alb.title) (\(alb.count))",
                state: idx == activeAlbumIdx ? .on : .off
            ) { [weak self] _ in
                self?.selectAlbum(index: idx)
            }
        }
        albumBtn.menu = UIMenu(title: "Select Album", children: actions)
        let title = albums.indices.contains(activeAlbumIdx) ? albums[activeAlbumIdx].title : "Recents"
        albumBtn.setTitle("\(title) ▾", for: .normal)
    }

    private func selectAlbum(index: Int) {
        guard albums.indices.contains(index) else { return }
        activeAlbumIdx = index
        let alb = albums[index]
        if let coll = alb.collection {
            assets = PHAsset.fetchAssets(in: coll, options: fetchOptions())
        } else {
            assets = PHAsset.fetchAssets(with: fetchOptions())
        }
        rebuildAlbumMenu()
        collectionView.reloadData()
        collectionView.setContentOffset(.zero, animated: false)
    }

    // MARK: - Actions

    @objc private func tapCancel() {
        lightHaptic.impactOccurred()
        finish(with: ["kind": "cancel"])
    }

    @objc private func tapOpenSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    @objc private func tapRightAction() {
        lightHaptic.impactOccurred()
        if !multiSelectMode {
            multiSelectMode = true
            selectedIds = []
            syncRightButton()
            collectionView.reloadData()
            return
        }
        if selectedIds.isEmpty {
            multiSelectMode = false
            syncRightButton()
            collectionView.reloadData()
            return
        }
        exportSelectedAssets()
    }

    // MARK: - UICollectionViewDataSource & Delegate

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return 1 + (assets?.count ?? 0)
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        if indexPath.item == 0 {
            return collectionView.dequeueReusableCell(withReuseIdentifier: "cam", for: indexPath)
        }
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "media", for: indexPath) as! GalleryMediaCell
        guard let asset = assets?.object(at: indexPath.item - 1) else { return cell }
        let assetId = asset.localIdentifier
        cell.representedId = assetId

        let badgeNum = selectedIds.firstIndex(of: assetId).map { $0 + 1 }
        cell.configureBadge(number: badgeNum, showEmptyCircle: multiSelectMode && asset.mediaType == .image)
        cell.configureDuration(asset.mediaType == .video ? asset.duration : nil)

        let scale = UIScreen.main.scale
        let side = ((collectionView.bounds.width - 4) / 3.0) * scale
        let opts = PHImageRequestOptions()
        opts.deliveryMode = .opportunistic
        opts.resizeMode = .fast
        opts.isNetworkAccessAllowed = true

        imageManager.requestImage(
            for: asset,
            targetSize: CGSize(width: side, height: side),
            contentMode: .aspectFill,
            options: opts
        ) { [weak collectionView] img, _ in
            Task { @MainActor in
                guard let cv = collectionView,
                      let visibleCell = cv.cellForItem(at: indexPath) as? GalleryMediaCell,
                      visibleCell.representedId == assetId else { return }
                visibleCell.imageView.image = img
            }
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let side = floor((collectionView.bounds.width - 22) / 3.0)
        return CGSize(width: side, height: side)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard !isExporting else { return }
        lightHaptic.impactOccurred()

        // Tile #1 = Retrogram Camera!
        if indexPath.item == 0 {
            finish(with: ["kind": "camera"])
            return
        }
        guard let asset = assets?.object(at: indexPath.item - 1) else { return }

        if multiSelectMode && asset.mediaType == .image {
            let id = asset.localIdentifier
            if let idx = selectedIds.firstIndex(of: id) {
                selectedIds.remove(at: idx)
            } else if selectedIds.count < 10 {
                selectedIds.append(id)
            }
            syncRightButton()
            collectionView.reloadItems(at: collectionView.indexPathsForVisibleItems)
            return
        }

        // Single-tap instant pick!
        exportAssets([asset])
    }

    private func exportSelectedAssets() {
        guard let fetch = assets, !selectedIds.isEmpty else { return }
        var picked: [PHAsset] = []
        let lookup = PHAsset.fetchAssets(withLocalIdentifiers: selectedIds, options: nil)
        var map: [String: PHAsset] = [:]
        lookup.enumerateObjects { a, _, _ in map[a.localIdentifier] = a }
        for id in selectedIds {
            if let a = map[id] { picked.append(a) }
        }
        if picked.isEmpty, fetch.count > 0 { return }
        exportAssets(picked)
    }

    private func exportAssets(_ list: [PHAsset]) {
        guard !list.isEmpty, !isExporting else { return }
        isExporting = true
        busyOverlay.isHidden = false
        busySpinner.startAnimating()

        Task { @MainActor [weak self] in
            guard let self else { return }
            var items: [[String: Any]] = []
            for asset in list {
                if asset.mediaType == .video {
                    if let vidItem = await self.exportVideoAsset(asset) {
                        items.append(["kind": vidItem.kind, "mime": vidItem.mime, "data": vidItem.data])
                    }
                } else {
                    if let imgItem = await self.exportImageAsset(asset) {
                        items.append(["kind": imgItem.kind, "mime": imgItem.mime, "data": imgItem.data])
                    }
                }
            }
            self.busySpinner.stopAnimating()
            self.busyOverlay.isHidden = true
            self.isExporting = false
            if items.isEmpty {
                self.finish(with: ["kind": "cancel"])
            } else {
                self.finish(with: ["kind": "files", "items": items])
            }
        }
    }

    private func exportImageAsset(_ asset: PHAsset) async -> ExportedMedia? {
        await withCheckedContinuation { cont in
            let once = ResumeOnce()
            let opts = PHImageRequestOptions()
            opts.deliveryMode = .highQualityFormat
            opts.resizeMode = .exact
            opts.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: 1440, height: 1440),
                contentMode: .aspectFit,
                options: opts
            ) { img, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if isDegraded { return }
                guard once.tryClaim() else { return }
                guard let img, let jpg = img.jpegData(compressionQuality: 0.86) else {
                    cont.resume(returning: nil)
                    return
                }
                cont.resume(returning: ExportedMedia(kind: "image", mime: "image/jpeg", data: jpg.base64EncodedString()))
            }
        }
    }

    private func exportVideoAsset(_ asset: PHAsset) async -> ExportedMedia? {
        await withCheckedContinuation { cont in
            let once = ResumeOnce()
            let opts = PHVideoRequestOptions()
            opts.deliveryMode = .mediumQualityFormat
            opts.isNetworkAccessAllowed = true
            PHImageManager.default().requestAVAsset(forVideo: asset, options: opts) { avAsset, _, _ in
                if let urlAsset = avAsset as? AVURLAsset,
                   let data = try? Data(contentsOf: urlAsset.url),
                   data.count > 1024, data.count <= 14_500_000 {
                    if once.tryClaim() {
                        cont.resume(returning: ExportedMedia(kind: "video", mime: "video/mp4", data: data.base64EncodedString()))
                    }
                    return
                }
                guard let avAsset,
                      let export = AVAssetExportSession(asset: avAsset, presetName: AVAssetExportPresetMediumQuality) else {
                    if once.tryClaim() { cont.resume(returning: nil) }
                    return
                }
                let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("rg-gal-\(UUID().uuidString).mp4")
                try? FileManager.default.removeItem(at: outURL)
                export.outputURL = outURL
                export.outputFileType = .mp4
                export.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: 15.0, preferredTimescale: 600))
                export.exportAsynchronously {
                    let bytes = try? Data(contentsOf: outURL)
                    try? FileManager.default.removeItem(at: outURL)
                    guard once.tryClaim() else { return }
                    if let bytes, bytes.count > 1024 {
                        cont.resume(returning: ExportedMedia(kind: "video", mime: "video/mp4", data: bytes.base64EncodedString()))
                    } else {
                        cont.resume(returning: nil)
                    }
                }
            }
        }
    }

    private func finish(with payload: [String: Any]) {
        guard !didFinish else { return }
        didFinish = true
        dismiss(animated: true) { [onFinish] in
            onFinish(payload)
        }
    }
}

private final class GalleryCameraCell: UICollectionViewCell {
    private let grad = CAGradientLayer()
    private let gloss = CAGradientLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.clipsToBounds = true
        contentView.layer.cornerRadius = 6
        contentView.layer.borderWidth = 1
        contentView.layer.borderColor = UIColor(red: 0.34, green: 0.21, blue: 0.13, alpha: 1).cgColor

        grad.colors = [
            UIColor(red: 0.835, green: 0.67, blue: 0.54, alpha: 1).cgColor,
            UIColor(red: 0.627, green: 0.443, blue: 0.333, alpha: 1).cgColor,
            UIColor(red: 0.431, green: 0.278, blue: 0.188, alpha: 1).cgColor,
        ]
        grad.locations = [0.0, 0.52, 1.0]
        contentView.layer.insertSublayer(grad, at: 0)

        gloss.colors = [
            UIColor(red: 1, green: 0.98, blue: 0.95, alpha: 0.32).cgColor,
            UIColor(red: 1, green: 0.98, blue: 0.95, alpha: 0.03).cgColor,
        ]
        contentView.layer.insertSublayer(gloss, at: 1)

        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 5

        let ico = UIImageView(image: UIImage(systemName: "camera.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 28, weight: .semibold)))
        ico.tintColor = UIColor(red: 1.0, green: 0.98, blue: 0.95, alpha: 1)

        let lbl = UILabel()
        lbl.text = "Camera"
        lbl.font = .systemFont(ofSize: 12, weight: .bold)
        lbl.textColor = UIColor(red: 1.0, green: 0.98, blue: 0.95, alpha: 1)

        stack.addArrangedSubview(ico)
        stack.addArrangedSubview(lbl)
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        grad.frame = contentView.bounds
        gloss.frame = CGRect(x: 1, y: 1, width: max(0, contentView.bounds.width - 2), height: max(0, contentView.bounds.height * 0.45))
    }
}

private final class GalleryMediaCell: UICollectionViewCell {
    var representedId: String = ""
    let imageView = UIImageView()
    private let durLabel = UILabel()
    private let badgeLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.16, green: 0.145, blue: 0.135, alpha: 1)
                : UIColor(red: 0.98, green: 0.965, blue: 0.94, alpha: 1)
        }
        contentView.layer.cornerRadius = 5
        contentView.layer.borderWidth = 1
        contentView.layer.borderColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.92, green: 0.81, blue: 0.70, alpha: 0.2)
                : UIColor(red: 0.76, green: 0.70, blue: 0.63, alpha: 0.9)
        }.cgColor
        contentView.clipsToBounds = true

        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFill
        imageView.layer.cornerRadius = 3
        imageView.clipsToBounds = true
        contentView.addSubview(imageView)

        durLabel.translatesAutoresizingMaskIntoConstraints = false
        durLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold)
        durLabel.textColor = .white
        durLabel.backgroundColor = UIColor(red: 0.14, green: 0.09, blue: 0.06, alpha: 0.78)
        durLabel.layer.cornerRadius = 4
        durLabel.clipsToBounds = true
        durLabel.textAlignment = .center
        durLabel.isHidden = true
        contentView.addSubview(durLabel)

        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        badgeLabel.font = .systemFont(ofSize: 12, weight: .bold)
        badgeLabel.textAlignment = .center
        badgeLabel.layer.cornerRadius = 12
        badgeLabel.layer.borderWidth = 1.5
        badgeLabel.clipsToBounds = true
        badgeLabel.isHidden = true
        contentView.addSubview(badgeLabel)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
            imageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -3),
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 3),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -3),

            durLabel.trailingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: -4),
            durLabel.bottomAnchor.constraint(equalTo: imageView.bottomAnchor, constant: -4),
            durLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 36),
            durLabel.heightAnchor.constraint(equalToConstant: 18),

            badgeLabel.topAnchor.constraint(equalTo: imageView.topAnchor, constant: 5),
            badgeLabel.trailingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: -5),
            badgeLabel.widthAnchor.constraint(equalToConstant: 24),
            badgeLabel.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageView.image = nil
        representedId = ""
        durLabel.isHidden = true
        badgeLabel.isHidden = true
    }

    func configureDuration(_ sec: TimeInterval?) {
        guard let sec else { durLabel.isHidden = true; return }
        let total = max(1, Int(round(sec)))
        durLabel.text = String(format: " %d:%02d ", total / 60, total % 60)
        durLabel.isHidden = false
    }

    func configureBadge(number: Int?, showEmptyCircle: Bool) {
        if let n = number {
            badgeLabel.isHidden = false
            badgeLabel.text = "\(n)"
            badgeLabel.textColor = .white
            badgeLabel.backgroundColor = UIColor(red: 0.627, green: 0.443, blue: 0.333, alpha: 1)
            badgeLabel.layer.borderColor = UIColor.white.cgColor
        } else if showEmptyCircle {
            badgeLabel.isHidden = false
            badgeLabel.text = ""
            badgeLabel.backgroundColor = UIColor(white: 0, alpha: 0.3)
            badgeLabel.layer.borderColor = UIColor(white: 1, alpha: 0.8).cgColor
        } else {
            badgeLabel.isHidden = true
        }
    }
}

// =========================================================================
// MARK: - v3.0 Shared Concurrency Helper
// =========================================================================

private final class SafeResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

// =========================================================================
// MARK: - v3.0 Live Underlay AVFoundation Camera Engine (OTA Camera UI!)
// Renders real 60fps Apple multi-lens preview behind transparent WKWebView!
// =========================================================================

@MainActor
private final class UnderlayCameraEngine: NSObject, AVCapturePhotoCaptureDelegate, AVCaptureFileOutputRecordingDelegate {
    private weak var container: UIView?
    private let previewHost = UIView()
    private let previewLayer = AVCaptureVideoPreviewLayer()
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "retrogram.underlay.camera")
    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()

    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var position: AVCaptureDevice.Position = .back
    private var flashMode: AVCaptureDevice.FlashMode = .auto
    private var isVideoMode = false
    private var hasUltraWide = false
    private var wideZoomFactor: CGFloat = 1.0
    private var currentDisplayZoom: CGFloat = 1.0
    private var customFrame: CGRect?

    private var pendingSnapAspect = "9:16"
    private var pendingSnapCompletion: (([String: Any]) -> Void)?
    private var pendingVideoCompletion: (([String: Any]) -> Void)?

    init(container: UIView) {
        self.container = container
        super.init()
        previewHost.backgroundColor = .black
        previewHost.clipsToBounds = true
        previewLayer.session = session
        previewLayer.videoGravity = .resizeAspectFill
        previewHost.layer.addSublayer(previewLayer)
        container.addSubview(previewHost)
    }

    func updateLayoutIfNeeded() {
        guard let container else { return }
        previewHost.frame = customFrame ?? container.bounds
        previewLayer.frame = previewHost.bounds
    }

    func setFrame(_ rect: CGRect, cornerRadius: CGFloat, bottomOnly: Bool) {
        customFrame = rect
        previewHost.frame = rect
        previewHost.layer.cornerRadius = cornerRadius
        previewHost.layer.maskedCorners = bottomOnly
            ? [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            : [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        previewLayer.frame = previewHost.bounds
    }

    func start(position: AVCaptureDevice.Position, videoMode: Bool, flash: String, completion: @escaping ([String: Any]) -> Void) {
        self.position = position
        self.isVideoMode = videoMode
        setFlash(flash)
        updateLayoutIfNeeded()

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configure(position: position, videoMode: videoMode, completion: completion)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    guard let self else { return }
                    if granted { self.configure(position: position, videoMode: videoMode, completion: completion) }
                    else { completion(["ok": false, "error": "Camera permission denied"]) }
                }
            }
        default:
            completion(["ok": false, "error": "Camera permission denied"])
        }
    }

    func flip(videoMode: Bool, completion: @escaping ([String: Any]) -> Void) {
        let nextPos: AVCaptureDevice.Position = (position == .back) ? .front : .back
        configure(position: nextPos, videoMode: videoMode, completion: completion)
    }

    func setVideoMode(_ videoMode: Bool, completion: @escaping ([String: Any]) -> Void) {
        if videoMode == isVideoMode && session.isRunning {
            completion(["ok": true, "hasUltraWide": hasUltraWide, "minZoom": hasUltraWide ? 0.5 : 1.0, "maxZoom": 6.0, "position": position == .front ? "front" : "back"])
            return
        }
        configure(position: position, videoMode: videoMode, completion: completion)
    }

    func setFlash(_ mode: String) {
        switch mode {
        case "on": flashMode = .on
        case "off": flashMode = .off
        default: flashMode = .auto
        }
    }

    func setTorch(_ on: Bool) {
        guard position == .back, let dev = videoInput?.device, dev.hasTorch else { return }
        try? dev.lockForConfiguration()
        dev.torchMode = on ? .on : .off
        dev.unlockForConfiguration()
    }

    @discardableResult
    func setDisplayZoom(_ displayZoom: CGFloat, animated: Bool) -> CGFloat {
        guard let dev = videoInput?.device else { return 1.0 }
        let minDisplay: CGFloat = hasUltraWide ? 0.5 : 1.0
        let clamped = max(minDisplay, min(6.0, displayZoom))
        let hw = max(1.0, min(dev.activeFormat.videoMaxZoomFactor, clamped * wideZoomFactor))
        currentDisplayZoom = hw / wideZoomFactor
        try? dev.lockForConfiguration()
        dev.cancelVideoZoomRamp()
        if animated { dev.ramp(toVideoZoomFactor: hw, withRate: 8.5) }
        else { dev.videoZoomFactor = hw }
        dev.unlockForConfiguration()
        return currentDisplayZoom
    }

    func focus(normalizedPoint: CGPoint) {
        let layerPt = CGPoint(x: normalizedPoint.x * previewLayer.bounds.width, y: normalizedPoint.y * previewLayer.bounds.height)
        let devPt = previewLayer.captureDevicePointConverted(fromLayerPoint: layerPt)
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

    func snap(aspect: String, completion: @escaping ([String: Any]) -> Void) {
        guard session.isRunning else { completion(["ok": false, "error": "Camera not running"]); return }
        pendingSnapAspect = aspect
        pendingSnapCompletion = completion
        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        if position == .back, photoOutput.supportedFlashModes.contains(flashMode) {
            settings.flashMode = flashMode
        }
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    func startRecording(maxDuration: Double, completion: @escaping ([String: Any]) -> Void, onFinished: @escaping ([String: Any]) -> Void) {
        guard session.isRunning, !movieOutput.isRecording else {
            completion(["ok": false, "error": "Camera busy"])
            return
        }
        if flashMode == .on { setTorch(true) }
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("rg-ucam-\(UUID().uuidString).mp4")
        try? FileManager.default.removeItem(at: outURL)
        movieOutput.maxRecordedDuration = CMTime(seconds: min(60.0, max(3.0, maxDuration)), preferredTimescale: 600)
        pendingVideoCompletion = onFinished
        movieOutput.startRecording(to: outURL, recordingDelegate: self)
        completion(["ok": true])
    }

    func stopRecording() {
        setTorch(false)
        if movieOutput.isRecording { movieOutput.stopRecording() }
    }

    func stop() {
        setTorch(false)
        if movieOutput.isRecording { movieOutput.stopRecording() }
        customFrame = nil
        let sess = session
        sessionQueue.async {
            if sess.isRunning { sess.stopRunning() }
        }
    }

    private nonisolated static func bestDevice(for pos: AVCaptureDevice.Position) -> (AVCaptureDevice, Bool, CGFloat)? {
        if pos == .back {
            let types: [AVCaptureDevice.DeviceType] = [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
            let disc = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .back)
            if let dev = disc.devices.first {
                let uw = dev.deviceType == .builtInTripleCamera || dev.deviceType == .builtInDualWideCamera
                let wf: CGFloat = uw ? CGFloat(dev.virtualDeviceSwitchOverVideoZoomFactors.first?.doubleValue ?? 2.0) : 1.0
                return (dev, uw, wf)
            }
        }
        if let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: pos) {
            return (dev, false, 1.0)
        }
        return nil
    }

    private func configure(position: AVCaptureDevice.Position, videoMode: Bool, completion: @escaping ([String: Any]) -> Void) {
        self.position = position
        self.isVideoMode = videoMode
        let sess = session
        let pOut = photoOutput
        let mOut = movieOutput
        let oldV = videoInput
        let oldA = audioInput

        sessionQueue.async {
            sess.beginConfiguration()
            sess.sessionPreset = videoMode ? .hd1280x720 : .photo
            if let oldV { sess.removeInput(oldV) }
            if let oldA { sess.removeInput(oldA) }

            var newV: AVCaptureDeviceInput?
            var newA: AVCaptureDeviceInput?
            var uw = false
            var wf: CGFloat = 1.0

            if let pick = Self.bestDevice(for: position),
               let vIn = try? AVCaptureDeviceInput(device: pick.0),
               sess.canAddInput(vIn) {
                sess.addInput(vIn)
                newV = vIn
                uw = pick.1
                wf = pick.2
                try? pick.0.lockForConfiguration()
                pick.0.videoZoomFactor = min(pick.0.activeFormat.videoMaxZoomFactor, wf)
                pick.0.unlockForConfiguration()
            }
            if videoMode,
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
                self.hasUltraWide = uw
                self.wideZoomFactor = wf
                self.currentDisplayZoom = 1.0
                self.updateLayoutIfNeeded()
                completion([
                    "ok": newV != nil,
                    "hasUltraWide": uw,
                    "minZoom": uw ? 0.5 : 1.0,
                    "maxZoom": 6.0,
                    "position": position == .front ? "front" : "back",
                ])
            }
        }
    }

    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let raw = photo.fileDataRepresentation()
        Task { @MainActor [weak self] in
            guard let self else { return }
            let cb = self.pendingSnapCompletion
            self.pendingSnapCompletion = nil
            guard error == nil, let raw, let img = UIImage(data: raw) else {
                cb?(["ok": false, "error": "Capture failed"])
                return
            }
            let outImg = Self.renderPhoto(img, mirror: self.position == .front, aspect: self.pendingSnapAspect)
            guard let jpg = outImg.jpegData(compressionQuality: 0.88) else {
                cb?(["ok": false, "error": "JPEG encode failed"])
                return
            }
            cb?([
                "ok": true,
                "kind": "image",
                "mime": "image/jpeg",
                "aspect": self.pendingSnapAspect,
                "data": jpg.base64EncodedString(),
            ])
        }
    }

    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                                from connections: [AVCaptureConnection], error: Error?) {
        let data = try? Data(contentsOf: outputFileURL)
        try? FileManager.default.removeItem(at: outputFileURL)
        Task { @MainActor [weak self] in
            guard let self else { return }
            let cb = self.pendingVideoCompletion
            self.pendingVideoCompletion = nil
            if let data, data.count > 2048 {
                cb?(["ok": true, "kind": "video", "mime": "video/mp4", "data": data.base64EncodedString()])
            } else {
                cb?(["ok": false, "error": error?.localizedDescription ?? "Recording too short"])
            }
        }
    }

    private static func renderPhoto(_ image: UIImage, mirror: Bool, aspect: String) -> UIImage {
        let srcW = max(1, image.size.width)
        let srcH = max(1, image.size.height)
        let srcAr = srcW / srcH
        let targetAr: CGFloat? = (aspect == "9:16") ? (9.0 / 16.0) : (aspect == "4:5") ? 0.8 : (aspect == "1:1") ? 1.0 : nil
        let outW: CGFloat
        let outH: CGFloat
        if let tAr = targetAr {
            if tAr >= 1.0 { outW = 1440; outH = round(1440 / tAr) }
            else { outH = 1600; outW = round(outH * tAr) }
        } else {
            let s = min(1.0, 1440.0 / max(srcW, srcH))
            outW = max(320, round(srcW * s))
            outH = max(320, round(srcH * s))
        }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: outW, height: outH), format: fmt).image { ctx in
            if mirror {
                ctx.cgContext.translateBy(x: outW, y: 0)
                ctx.cgContext.scaleBy(x: -1, y: 1)
            }
            let rect: CGRect
            if let tAr = targetAr {
                if srcAr > tAr {
                    let dw = outH * srcAr
                    rect = CGRect(x: (outW - dw) / 2, y: 0, width: dw, height: outH)
                } else {
                    let dh = outW / srcAr
                    rect = CGRect(x: 0, y: (outH - dh) / 2, width: outW, height: dh)
                }
            } else {
                rect = CGRect(x: 0, y: 0, width: outW, height: outH)
            }
            image.draw(in: rect)
        }
    }
}

// =========================================================================
// MARK: - v3.0 Full Headless PhotoKit Bridge (OTA Recents & Albums!)
// =========================================================================

@MainActor
private final class NativePhotoKitBridge {
    private struct ExportItem: Sendable {
        let ok: Bool
        let kind: String
        let mime: String
        let data: String
        let error: String
    }

    private let manager = PHCachingImageManager()

    func authStatusString() -> String {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized: return "authorized"
        case .limited: return "limited"
        case .denied, .restricted: return "denied"
        default: return "notDetermined"
        }
    }

    func requestAuth(completion: @escaping (String) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
            let str: String
            switch status {
            case .authorized: str = "authorized"
            case .limited: str = "limited"
            case .denied, .restricted: str = "denied"
            default: str = "notDetermined"
            }
            Task { @MainActor in completion(str) }
        }
    }

    private func ensureAuth() async -> Bool {
        let cur = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if cur == .authorized || cur == .limited { return true }
        if cur == .denied || cur == .restricted { return false }
        return await withCheckedContinuation { cont in
            let once = SafeResumeOnce()
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { st in
                guard once.claim() else { return }
                cont.resume(returning: st == .authorized || st == .limited)
            }
        }
    }

    private func baseFetchOptions(mediaType: String = "all") -> PHFetchOptions {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        if mediaType == "image" {
            opts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        } else if mediaType == "video" {
            opts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
        } else {
            opts.predicate = NSPredicate(format: "mediaType == %d || mediaType == %d", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        }
        return opts
    }

    func fetchLatestThumb(completion: @escaping (String?) -> Void) {
        let cur = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard cur == .authorized || cur == .limited else { completion(nil); return }
        let opts = baseFetchOptions(mediaType: "image")
        opts.fetchLimit = 1
        guard let asset = PHAsset.fetchAssets(with: opts).firstObject else { completion(nil); return }
        Task { @MainActor [weak self] in
            guard let self else { completion(nil); return }
            let url = await self.requestThumbDataURL(for: asset, size: 140, quality: 0.7)
            completion(url)
        }
    }

    private func coverFor(_ res: PHFetchResult<PHAsset>) async -> String {
        guard let first = res.firstObject else { return "" }
        let url = await requestThumbDataURL(for: first, size: 120, quality: 0.65)
        return url ?? ""
    }

    func listAlbums() async -> [String: Any] {
        guard await ensureAuth() else { return ["ok": false, "error": "Photos access denied", "albums": [] as [Any]] }
        var out: [[String: Any]] = []

        let all = PHAsset.fetchAssets(with: baseFetchOptions())
        let allCover = await coverFor(all)
        out.append(["id": "recents", "title": "Recents", "count": all.count, "coverDataUrl": allCover])

        let smarts: [PHAssetCollectionSubtype] = [.smartAlbumFavorites, .smartAlbumSelfPortraits, .smartAlbumScreenshots, .smartAlbumVideos]
        for sub in smarts {
            let colls = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: sub, options: nil)
            var list: [PHAssetCollection] = []
            colls.enumerateObjects { c, _, _ in list.append(c) }
            for coll in list {
                let res = PHAsset.fetchAssets(in: coll, options: baseFetchOptions())
                if res.count > 0, let name = coll.localizedTitle {
                    let cover = await coverFor(res)
                    out.append(["id": coll.localIdentifier, "title": name, "count": res.count, "coverDataUrl": cover])
                }
            }
        }

        let userAlbums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        var userList: [PHAssetCollection] = []
        userAlbums.enumerateObjects { c, _, _ in userList.append(c) }
        for coll in userList {
            let res = PHAsset.fetchAssets(in: coll, options: baseFetchOptions())
            if res.count > 0, let name = coll.localizedTitle {
                let cover = await coverFor(res)
                out.append(["id": coll.localIdentifier, "title": name, "count": res.count, "coverDataUrl": cover])
            }
        }

        return ["ok": true, "albums": out]
    }

    func getAssets(albumId: String?, offset: Int, limit: Int, mediaType: String) async -> [String: Any] {
        guard await ensureAuth() else { return ["ok": false, "error": "Photos access denied", "items": [] as [Any], "total": 0, "hasMore": false] }
        let fetch: PHFetchResult<PHAsset>
        if let aid = albumId, !aid.isEmpty, aid != "recents",
           let coll = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [aid], options: nil).firstObject {
            fetch = PHAsset.fetchAssets(in: coll, options: baseFetchOptions(mediaType: mediaType))
        } else {
            fetch = PHAsset.fetchAssets(with: baseFetchOptions(mediaType: mediaType))
        }

        let total = fetch.count
        let start = max(0, min(total, offset))
        let end = max(start, min(total, start + limit))
        var items: [[String: Any]] = []
        let iso = ISO8601DateFormatter()

        for i in start..<end {
            let a = fetch.object(at: i)
            let thumb = await requestThumbDataURL(for: a, size: 220, quality: 0.68) ?? ""
            items.append([
                "id": a.localIdentifier,
                "kind": a.mediaType == .video ? "video" : "image",
                "duration": a.mediaType == .video ? a.duration : 0,
                "width": a.pixelWidth,
                "height": a.pixelHeight,
                "createdAt": a.creationDate.map { iso.string(from: $0) } ?? "",
                "thumbDataUrl": thumb,
            ])
        }
        return ["ok": true, "total": total, "hasMore": end < total, "items": items]
    }

    func exportAsset(assetId: String, maxEdge: CGFloat) async -> [String: Any] {
        guard await ensureAuth() else { return ["ok": false, "error": "Photos access denied"] }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetId], options: nil).firstObject else {
            return ["ok": false, "error": "Photo not found"]
        }
        let item: ExportItem
        if asset.mediaType == .video {
            item = await exportVideo(asset)
        } else {
            item = await exportImage(asset, maxEdge: maxEdge)
        }
        return ["ok": item.ok, "kind": item.kind, "mime": item.mime, "data": item.data, "error": item.error]
    }

    private func requestThumbDataURL(for asset: PHAsset, size: CGFloat, quality: CGFloat) async -> String? {
        await withCheckedContinuation { cont in
            let once = SafeResumeOnce()
            let opts = PHImageRequestOptions()
            opts.deliveryMode = .highQualityFormat
            opts.resizeMode = .fast
            opts.isNetworkAccessAllowed = true
            manager.requestImage(
                for: asset,
                targetSize: CGSize(width: size, height: size),
                contentMode: .aspectFill,
                options: opts
            ) { img, info in
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if degraded { return }
                guard once.claim() else { return }
                guard let img, let jpg = img.jpegData(compressionQuality: quality) else {
                    cont.resume(returning: nil)
                    return
                }
                cont.resume(returning: "data:image/jpeg;base64," + jpg.base64EncodedString())
            }
        }
    }

    private func exportImage(_ asset: PHAsset, maxEdge: CGFloat) async -> ExportItem {
        await withCheckedContinuation { cont in
            let once = SafeResumeOnce()
            let opts = PHImageRequestOptions()
            opts.deliveryMode = .highQualityFormat
            opts.resizeMode = .exact
            opts.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: maxEdge, height: maxEdge),
                contentMode: .aspectFit,
                options: opts
            ) { img, info in
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if degraded { return }
                guard once.claim() else { return }
                guard let img, let jpg = img.jpegData(compressionQuality: 0.86) else {
                    cont.resume(returning: ExportItem(ok: false, kind: "image", mime: "image/jpeg", data: "", error: "Could not export image"))
                    return
                }
                cont.resume(returning: ExportItem(ok: true, kind: "image", mime: "image/jpeg", data: jpg.base64EncodedString(), error: ""))
            }
        }
    }

    private func exportVideo(_ asset: PHAsset) async -> ExportItem {
        await withCheckedContinuation { cont in
            let once = SafeResumeOnce()
            let opts = PHVideoRequestOptions()
            opts.deliveryMode = .mediumQualityFormat
            opts.isNetworkAccessAllowed = true
            PHImageManager.default().requestAVAsset(forVideo: asset, options: opts) { avAsset, _, _ in
                if let urlAsset = avAsset as? AVURLAsset,
                   let data = try? Data(contentsOf: urlAsset.url),
                   data.count > 1024, data.count <= 14_500_000 {
                    if once.claim() {
                        cont.resume(returning: ExportItem(ok: true, kind: "video", mime: "video/mp4", data: data.base64EncodedString(), error: ""))
                    }
                    return
                }
                guard let avAsset,
                      let export = AVAssetExportSession(asset: avAsset, presetName: AVAssetExportPresetMediumQuality) else {
                    if once.claim() { cont.resume(returning: ExportItem(ok: false, kind: "video", mime: "video/mp4", data: "", error: "Video export unavailable")) }
                    return
                }
                let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("rg-pk-\(UUID().uuidString).mp4")
                try? FileManager.default.removeItem(at: outURL)
                export.outputURL = outURL
                export.outputFileType = .mp4
                export.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: 15.0, preferredTimescale: 600))
                export.exportAsynchronously {
                    let bytes = try? Data(contentsOf: outURL)
                    try? FileManager.default.removeItem(at: outURL)
                    guard once.claim() else { return }
                    if let bytes, bytes.count > 1024 {
                        cont.resume(returning: ExportItem(ok: true, kind: "video", mime: "video/mp4", data: bytes.base64EncodedString(), error: ""))
                    } else {
                        cont.resume(returning: ExportItem(ok: false, kind: "video", mime: "video/mp4", data: "", error: "Could not export video"))
                    }
                }
            }
        }
    }
}

// =========================================================================
// MARK: - v3.0 Native AAC Voice Note Recorder (for DM Audio Messages)
// =========================================================================

@MainActor
private final class NativeVoiceRecorder {
    private var recorder: AVAudioRecorder?
    private var fileURL: URL?
    private var startedAt: Date?

    func start(completion: @escaping ([String: Any]) -> Void) {
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            Task { @MainActor in
                guard let self else { return }
                guard granted else {
                    completion(["ok": false, "error": "Microphone permission denied"])
                    return
                }
                do {
                    let sess = AVAudioSession.sharedInstance()
                    try sess.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
                    try sess.setActive(true)
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("rg-voice-\(UUID().uuidString).m4a")
                    try? FileManager.default.removeItem(at: url)
                    let settings: [String: Any] = [
                        AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                        AVSampleRateKey: 44100.0,
                        AVNumberOfChannelsKey: 1,
                        AVEncoderBitRateKey: 64000,
                        AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
                    ]
                    let rec = try AVAudioRecorder(url: url, settings: settings)
                    rec.isMeteringEnabled = true
                    rec.record()
                    self.recorder = rec
                    self.fileURL = url
                    self.startedAt = Date()
                    completion(["ok": true])
                } catch {
                    completion(["ok": false, "error": error.localizedDescription])
                }
            }
        }
    }

    func currentMeter() -> [String: Any] {
        guard let rec = recorder, rec.isRecording else { return ["recording": false, "level": 0.0, "duration": 0.0] }
        rec.updateMeters()
        let db = rec.averagePower(forChannel: 0) // -160 ... 0 dB
        let norm = max(0.0, min(1.0, (Double(db) + 55.0) / 55.0))
        let dur = Date().timeIntervalSince(startedAt ?? Date())
        return ["recording": true, "level": norm, "duration": dur]
    }

    func stop() -> [String: Any] {
        guard let rec = recorder, let url = fileURL else { return ["ok": false, "error": "Not recording"] }
        let dur = max(0.2, Date().timeIntervalSince(startedAt ?? Date()))
        rec.stop()
        recorder = nil
        fileURL = nil
        startedAt = nil
        let bytes = try? Data(contentsOf: url)
        try? FileManager.default.removeItem(at: url)
        guard let bytes, bytes.count > 256 else { return ["ok": false, "error": "Recording empty"] }
        return ["ok": true, "mime": "audio/mp4", "duration": dur, "data": bytes.base64EncodedString()]
    }

    func cancel() {
        recorder?.stop()
        recorder = nil
        if let url = fileURL { try? FileManager.default.removeItem(at: url) }
        fileURL = nil
        startedAt = nil
    }
}

// =========================================================================
// MARK: - v3.0 Native GPS + Apple CLGeocoder Bridge
// =========================================================================

@MainActor
private final class NativeLocationBridge: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var pending: (([String: Any]) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func fetchCurrentLocation(completion: @escaping ([String: Any]) -> Void) {
        pending = completion
        let status = manager.authorizationStatus
        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        default:
            let cb = pending; pending = nil
            cb?(["ok": false, "error": "Location permission denied"])
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self, self.pending != nil else { return }
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.manager.requestLocation()
            } else if status == .denied || status == .restricted {
                let cb = self.pending; self.pending = nil
                cb?(["ok": false, "error": "Location permission denied"])
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.first else { return }
        Task { @MainActor [weak self] in
            guard let self, let cb = self.pending else { return }
            self.pending = nil
            let lat = loc.coordinate.latitude
            let lon = loc.coordinate.longitude
            self.geocoder.cancelGeocode()
            self.geocoder.reverseGeocodeLocation(loc) { placemarks, _ in
                let pm = placemarks?.first
                let hood = pm?.subLocality ?? ""
                let city = pm?.locality ?? ""
                let state = pm?.administrativeArea ?? ""
                let country = pm?.country ?? ""
                let poi = pm?.name ?? ""
                var places: [String] = []
                func add(_ s: String) {
                    let c = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !c.isEmpty && !places.contains(where: { $0.caseInsensitiveCompare(c) == .orderedSame }) {
                        places.append(c)
                    }
                }
                if !hood.isEmpty && !city.isEmpty && hood.caseInsensitiveCompare(city) != .orderedSame { add("\(hood), \(city)") }
                if !city.isEmpty && !state.isEmpty { add("\(city), \(state)") }
                if !city.isEmpty && !country.isEmpty { add("\(city), \(country)") }
                if !poi.isEmpty && !city.isEmpty && poi.caseInsensitiveCompare(city) != .orderedSame { add("\(poi), \(city)") }
                if places.isEmpty && !state.isEmpty && !country.isEmpty { add("\(state), \(country)") }

                Task { @MainActor in
                    cb([
                        "ok": true,
                        "lat": lat,
                        "lon": lon,
                        "places": Array(places.prefix(5)),
                        "neighborhood": hood,
                        "city": city,
                        "state": state,
                        "country": country,
                    ])
                }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, let cb = self.pending else { return }
            self.pending = nil
            cb(["ok": false, "error": error.localizedDescription])
        }
    }
}

// =========================================================================
// MARK: - v3.0 Native Contacts Invite Picker (No Full Permission Needed!)
// =========================================================================

@MainActor
private final class NativeContactPickerHelper: NSObject, CNContactPickerDelegate {
    private let onDone: ([String: Any]) -> Void
    private var finished = false

    init(onDone: @escaping ([String: Any]) -> Void) {
        self.onDone = onDone
    }

    func present(from vc: UIViewController) {
        let picker = CNContactPickerViewController()
        picker.delegate = self
        vc.present(picker, animated: true)
    }

    nonisolated func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
        let name = [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
        let phones = contact.phoneNumbers.map { $0.value.stringValue }
        let emails = contact.emailAddresses.map { $0.value as String }
        Task { @MainActor [weak self] in
            guard let self, !self.finished else { return }
            self.finished = true
            self.onDone(["ok": true, "name": name, "phones": phones, "emails": emails])
        }
    }

    nonisolated func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
        Task { @MainActor [weak self] in
            guard let self, !self.finished else { return }
            self.finished = true
            self.onDone(["ok": false, "cancelled": true])
        }
    }
}
