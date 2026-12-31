//
//  SceneDelegate.swift
//  Lock n Key Wallet
//
//  Created by Javier Gomez on 11/19/21.
//

import UIKit
import FirebaseAuth

class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?
    private var authStateHandle: AuthStateDidChangeListenerHandle?
    private var privacyCover: UIView?
    private var cameraWindow: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = (scene as? UIWindowScene) else { return }

        // Recording, mirroring or AirPlay starting or stopping while the app is open
        windowScene.registerForTraitChanges([UITraitSceneCaptureState.self]) { [weak self] (_: UIWindowScene, _: UITraitCollection) in
            self?.updatePrivacyCover()
        }
        updatePrivacyCover()

        NotificationCenter.default.addObserver(self, selector: #selector(openQuickCameraIfRequested),
                                               name: QuickCameraRequest.received, object: nil)
        handleURLs(connectionOptions.urlContexts)
        if QuickCameraRequest.isPending {
            showPrivacyCover(capturing: false)
        }

        // Wait for the sign-in to reach the shared keychain, or the first callback can be a
        // transient nil that sends a signed-in user back to the sign-in screen
        let appDelegate = UIApplication.shared.delegate as? AppDelegate
        appDelegate?.whenAuthReady { [weak self] in
            guard let self = self else { return }
            self.authStateHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
                guard let self = self else { return }
                if #available(iOS 18.0, *) {
                    LockedPhotos.setUser(user?.uid)
                }
                if user == nil {
                    // Signed out or account deleted: LNK AutoFill must stop offering this vault
                    AutoFillSync.clear()
                    // Only reset if onboarding is complete
                    let onboardingComplete = UserDefaults.standard.value(forKey: "firstLaunching") != nil
                    if onboardingComplete {
                        SessionManager.resetToSignIn(window: self.window)
                    }
                }
            }
        }
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        if let authStateHandle = authStateHandle {
            Auth.auth().removeStateDidChangeListener(authStateHandle)
        }
    }

    // The Home and Lock Screen widgets, while the app is already running
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        handleURLs(URLContexts)
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        openQuickCameraIfRequested()
        updatePrivacyCover()
        (UIApplication.shared.delegate as? AppDelegate)?.whenAuthReady { PhotoQueue.uploadPending() }
    }

    // Before iOS takes the app-switcher snapshot
    func sceneWillResignActive(_ scene: UIScene) {
        showPrivacyCover(capturing: false)
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        openQuickCameraIfRequested()

        // Picks up items added or removed on another device while the app was in the background
        if Auth.auth().currentUser != nil {
            AutoFillSync.refresh()
        }

        let isLocked = UserDefaults.standard.bool(forKey: "locked_app")
        guard isLocked, Auth.auth().currentUser != nil else { return }

        DispatchQueue.main.async {
            guard let rootVC = self.window?.rootViewController else { return }
            var topVC = rootVC
            while let presented = topVC.presentedViewController {
                topVC = presented
            }
            guard !(topVC is MasterPasswordController) else { return }

            let storyboard = UIStoryboard(name: "Main", bundle: nil)
            let vc = storyboard.instantiateViewController(withIdentifier: "MasterPasswordController") as! MasterPasswordController
            vc.setPassword            = false
            vc.modalPresentationStyle = .fullScreen
            vc.modalTransitionStyle   = .crossDissolve
            topVC.present(vc, animated: false)
        }
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        (UIApplication.shared.delegate as? AppDelegate)?.saveContext()
        let autoLock = UserDefaults.standard.bool(forKey: "instant_auto_lock")
        if autoLock {
            UserDefaults.standard.set(true, forKey: "locked_app")
        }
        // Opening the app normally afterwards goes to the vault. The vault's window needs its own
        // cover: iOS takes the app-switcher snapshot after this returns.
        if let camera = cameraWindow?.rootViewController as? QuickCameraController {
            camera.close()
            showPrivacyCover(capturing: false)
        }
    }

    // MARK: — Quick camera

    private func handleURLs(_ contexts: Set<UIOpenURLContext>) {
        if contexts.contains(where: { $0.url == QuickCameraRequest.url }) {
            QuickCameraRequest.send()
        }
    }

    // In its own window, so the lock screen underneath stays in place and closing the camera can't
    // uncover the vault. Without a signed-in user there is no vault to save to: the app opens as usual.
    @objc private func openQuickCameraIfRequested() {
        guard QuickCameraRequest.isPending, let windowScene = window?.windowScene,
              windowScene.activationState != .background else { return }
        (UIApplication.shared.delegate as? AppDelegate)?.whenAuthReady { [weak self] in
            guard let self = self, QuickCameraRequest.isPending else { return }
            QuickCameraRequest.finish()
            guard self.cameraWindow == nil, let uid = Auth.auth().currentUser?.uid else {
                self.updatePrivacyCover()
                return
            }

            let camera = QuickCameraController(
                hint: "quickcamera.hint".localized(),
                onClose: { [weak self] in self?.closeQuickCamera() },
                openSettings: {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                },
                save: { PhotoQueue.add($0, userID: uid, completion: $1) })
            let cameraWindow = UIWindow(windowScene: windowScene)
            cameraWindow.windowLevel        = .normal + 1
            cameraWindow.rootViewController = camera
            cameraWindow.makeKeyAndVisible()
            self.cameraWindow = cameraWindow
            self.updatePrivacyCover()
            NotificationCenter.default.post(name: QuickCameraController.didOpen, object: nil)
        }
    }

    private func closeQuickCamera() {
        guard let cameraWindow = cameraWindow else { return }
        cameraWindow.isHidden = true
        self.cameraWindow = nil
        window?.makeKeyAndVisible()
        updatePrivacyCover()
        NotificationCenter.default.post(name: QuickCameraController.didClose, object: nil)
    }

    // MARK: — Privacy cover

    private var isScreenCaptured: Bool {
        window?.windowScene?.traitCollection.sceneCaptureState == .active
    }

    // Covered while the screen is recorded, mirrored or on AirPlay, and until a requested quick
    // camera is open, or the lock screen would show for a moment; uncovered otherwise
    private func updatePrivacyCover() {
        if isScreenCaptured {
            showPrivacyCover(capturing: true)
        } else if window?.windowScene?.activationState == .foregroundActive, !QuickCameraRequest.isPending {
            hidePrivacyCover()
        }
    }

    // Hides the vault behind the logo. While capturing, also says why the app is hidden
    private func showPrivacyCover(capturing: Bool) {
        guard let window = cameraWindow ?? window else { return }
        privacyCover?.removeFromSuperview()

        let cover = UIView(frame: window.bounds)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.backgroundColor  = .backgroundPrimary

        let logo = UIImageView(image: UIImage(named: "LogoIcon"))
        logo.contentMode = .scaleAspectFit
        logo.translatesAutoresizingMaskIntoConstraints = false

        let message = UILabel()
        message.text          = capturing ? "privacy.capture.message".localized() : nil
        message.font          = .systemFont(ofSize: 15, weight: .regular)
        message.textColor     = .textSecondary
        message.textAlignment = .center
        message.numberOfLines = 0
        message.translatesAutoresizingMaskIntoConstraints = false

        cover.addSubview(logo)
        cover.addSubview(message)
        NSLayoutConstraint.activate([
            logo.centerXAnchor.constraint(equalTo: cover.centerXAnchor),
            logo.centerYAnchor.constraint(equalTo: cover.centerYAnchor, constant: -40),
            logo.widthAnchor.constraint(equalToConstant: 120),
            logo.heightAnchor.constraint(equalToConstant: 120),
            message.topAnchor.constraint(equalTo: logo.bottomAnchor, constant: 24),
            message.leadingAnchor.constraint(equalTo: cover.leadingAnchor, constant: 32),
            message.trailingAnchor.constraint(equalTo: cover.trailingAnchor, constant: -32)
        ])

        // iOS adds the lock screen to the window later than this: stay above it anyway
        cover.layer.zPosition = 1
        window.addSubview(cover)
        privacyCover = cover
    }

    private func hidePrivacyCover() {
        privacyCover?.removeFromSuperview()
        privacyCover = nil
    }
}
