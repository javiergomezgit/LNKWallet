//
//  QuickCameraController.swift
//  Lock n Key Wallet
//
//  Created by Javier Gomez on 12/30/26.
//

import UIKit
import AVFoundation
import AVKit

// A camera that saves straight to the vault. It opens without the master password, so it must never
// show a vault item or a photo already taken: after a shot it only says how many were saved.
// In the app, SceneDelegate shows it in its own window, above the vault and its lock screen. On a
// locked iPhone it is the whole of LNK Lock Camera, so nothing here may use what extensions can't.
class QuickCameraController: UIViewController {

    // Posted when the camera opens and closes: the lock screen holds Face ID back while it is open
    static let didOpen  = Notification.Name("quickCameraDidOpen")
    static let didClose = Notification.Name("quickCameraDidClose")

    // MARK: — State
    private let hint: String
    private let save: ((UIImage, @escaping (Bool) -> Void) -> Void)?
    private let onClose: (() -> Void)?
    private let openSettings: (() -> Void)?

    private let session      = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "QuickCamera")  // everything on the session runs here
    private let photoOutput  = AVCapturePhotoOutput()
    private var input: AVCaptureDeviceInput?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var flashMode    = AVCaptureDevice.FlashMode.auto
    private var savedCount   = 0

    // MARK: — Views
    private lazy var previewLayer = AVCaptureVideoPreviewLayer(session: session)
    private let previewView   = UIView()
    private let closeButton   = UIButton(type: .system)
    private let flashButton   = UIButton(type: .system)
    private let flipButton    = UIButton(type: .system)
    private let shutterButton = UIButton(type: .custom)
    private let statusLabel   = UILabel()

    // MARK: — Lifecycle

    // Without save there is nowhere to put photos: the shutter stays off and the hint says why.
    // Without onClose there is no close button: iOS closes the locked camera itself.
    init(hint: String, onClose: (() -> Void)? = nil, openSettings: (() -> Void)? = nil,
         save: ((UIImage, @escaping (Bool) -> Void) -> Void)?) {
        self.hint         = hint
        self.onClose      = onClose
        self.openSettings = openSettings
        self.save         = save
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        setupPreview()
        setupButtons()
        setupStatusLabel()
        setupLayout()
        setupVolumeButtons()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        startCamera()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer.frame = previewView.bounds
    }

    // MARK: — Setup

    private func setupPreview() {
        previewLayer.videoGravity = .resizeAspect
        previewView.layer.addSublayer(previewLayer)
        previewView.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:))))
    }

    private func setupButtons() {
        setupIconButton(closeButton, icon: "xmark", label: "quickcamera.close", action: #selector(closeTapped))
        closeButton.isHidden = onClose == nil
        setupIconButton(flipButton, icon: "arrow.triangle.2.circlepath.camera", label: "quickcamera.flip", action: #selector(flipTapped))
        setupIconButton(flashButton, icon: "bolt.badge.automatic.fill", label: "quickcamera.flash.auto", action: #selector(flashTapped))

        shutterButton.backgroundColor    = .white
        shutterButton.layer.cornerRadius = 36
        shutterButton.layer.borderWidth  = 5
        shutterButton.layer.borderColor  = UIColor.lightGray.cgColor
        shutterButton.isEnabled          = false
        shutterButton.accessibilityLabel = "quickcamera.shutter".localized()
        shutterButton.addTarget(self, action: #selector(shutterTapped), for: .touchUpInside)
    }

    private func setupIconButton(_ button: UIButton, icon: String, label: String, action: Selector) {
        button.setImage(UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 22)), for: .normal)
        button.tintColor          = .white
        button.accessibilityLabel = label.localized()
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    private func setupStatusLabel() {
        statusLabel.text          = hint
        statusLabel.font          = .systemFont(ofSize: 14, weight: .medium)
        statusLabel.textColor     = .white
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 2
    }

    private func setupLayout() {
        [previewView, closeButton, flashButton, flipButton, shutterButton, statusLabel].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview($0)
        }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            closeButton.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 12),
            closeButton.widthAnchor.constraint(equalToConstant: 44),
            closeButton.heightAnchor.constraint(equalToConstant: 44),

            flashButton.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            flashButton.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -12),
            flashButton.widthAnchor.constraint(equalToConstant: 44),
            flashButton.heightAnchor.constraint(equalToConstant: 44),

            previewView.topAnchor.constraint(equalTo: closeButton.bottomAnchor, constant: 8),
            previewView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            previewView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            previewView.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -12),

            statusLabel.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 20),
            statusLabel.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -20),
            statusLabel.heightAnchor.constraint(equalToConstant: 36),
            statusLabel.bottomAnchor.constraint(equalTo: shutterButton.topAnchor, constant: -12),

            shutterButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            shutterButton.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -16),
            shutterButton.widthAnchor.constraint(equalToConstant: 72),
            shutterButton.heightAnchor.constraint(equalToConstant: 72),

            flipButton.centerYAnchor.constraint(equalTo: shutterButton.centerYAnchor),
            flipButton.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -32),
            flipButton.widthAnchor.constraint(equalToConstant: 48),
            flipButton.heightAnchor.constraint(equalToConstant: 48)
        ])
    }

    // The volume buttons take a photo, as in the Camera app
    private func setupVolumeButtons() {
        guard #available(iOS 17.2, *) else { return }
        view.addInteraction(AVCaptureEventInteraction { [weak self] event in
            if event.phase == .ended { self?.shutterTapped() }
        })
    }

    // MARK: — Actions

    @objc private func closeTapped() {
        close()
    }

    // Also called when the app goes to the background
    func close() {
        // Behind any shot still being taken, which is asked for on this same queue
        sessionQueue.async { [session] in session.stopRunning() }
        onClose?()
    }

    @objc private func shutterTapped() {
        guard shutterButton.isEnabled else { return }
        shutterButton.isEnabled = false

        previewView.alpha = 0
        UIView.animate(withDuration: 0.25) { self.previewView.alpha = 1 }

        let flash = flashMode
        sessionQueue.async {
            guard self.session.isRunning, let connection = self.photoOutput.connection(with: .video) else {
                DispatchQueue.main.async { self.showResult(saved: false) }
                return
            }
            if let angle = self.rotation?.videoRotationAngleForHorizonLevelCapture,
               connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
            let settings = AVCapturePhotoSettings()
            if self.photoOutput.supportedFlashModes.contains(flash) { settings.flashMode = flash }
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    @objc private func flipTapped() {
        shutterButton.isEnabled = false
        sessionQueue.async {
            self.useCamera(self.input?.device.position == .front ? .back : .front)
        }
    }

    @objc private func flashTapped() {
        let icon: String, label: String
        switch flashMode {
        case .auto: (flashMode, icon, label) = (.on, "bolt.fill", "quickcamera.flash.on")
        case .on:   (flashMode, icon, label) = (.off, "bolt.slash.fill", "quickcamera.flash.off")
        default:    (flashMode, icon, label) = (.auto, "bolt.badge.automatic.fill", "quickcamera.flash.auto")
        }
        flashButton.setImage(UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 22)), for: .normal)
        flashButton.accessibilityLabel = label.localized()
    }

    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        let change = gesture.scale
        gesture.scale = 1
        sessionQueue.async {
            guard let device = self.input?.device, (try? device.lockForConfiguration()) != nil else { return }
            let most = min(device.maxAvailableVideoZoomFactor, 8)
            device.videoZoomFactor = min(max(device.videoZoomFactor * change, device.minAvailableVideoZoomFactor), most)
            device.unlockForConfiguration()
        }
    }

    // MARK: — Camera

    private func startCamera() {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            guard let self = self else { return }
            guard granted else {
                DispatchQueue.main.async { self.showNoAccess() }
                return
            }
            self.sessionQueue.async {
                guard self.input == nil else { return }
                self.session.beginConfiguration()
                self.session.sessionPreset = .photo
                if self.session.canAddOutput(self.photoOutput) { self.session.addOutput(self.photoOutput) }
                self.session.commitConfiguration()
                self.useCamera(.back)
                self.session.startRunning()
            }
        }
    }

    // Session queue. Puts the previous camera back if the new one can't be used.
    private func useCamera(_ position: AVCaptureDevice.Position) {
        let previous = input
        session.beginConfiguration()
        if let previous = previous { session.removeInput(previous) }
        if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
           let newInput = try? AVCaptureDeviceInput(device: device), session.canAddInput(newInput) {
            session.addInput(newInput)
            input    = newInput
            rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        } else if let previous = previous {
            session.addInput(previous)
        }
        session.commitConfiguration()

        let ready = input != nil
        DispatchQueue.main.async {
            self.shutterButton.isEnabled = ready && self.save != nil
            if !ready { self.statusLabel.text = "quickcamera.unavailable".localized() }
            // The app is portrait only
            if let connection = self.previewLayer.connection, connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
        }
    }

    private func showResult(saved: Bool) {
        shutterButton.isEnabled = true
        if saved {
            savedCount += 1
            statusLabel.text = "quickcamera.saved".localized(with: savedCount)
        } else {
            statusLabel.text = "quickcamera.failed".localized()
        }
        UINotificationFeedbackGenerator().notificationOccurred(saved ? .success : .error)
        UIAccessibility.post(notification: .announcement, argument: statusLabel.text)
    }

    // MARK: — Alert helper

    private func showNoAccess() {
        guard let openSettings = openSettings else {
            statusLabel.text = "quickcamera.no_access.message".localized()
            return
        }
        let alert = UIAlertController(title: "quickcamera.no_access.title".localized(),
                                      message: "quickcamera.no_access.message".localized(),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "quickcamera.no_access.settings".localized(), style: .default) { [weak self] _ in
            openSettings()
            self?.close()
        })
        alert.addAction(UIAlertAction(title: "button.cancel".localized(), style: .cancel) { [weak self] _ in
            self?.close()
        })
        present(alert, animated: true)
    }
}

// MARK: — Photo capture

extension QuickCameraController: AVCapturePhotoCaptureDelegate {

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil, let data = photo.fileDataRepresentation(), let image = UIImage(data: data) else {
            DispatchQueue.main.async { self.showResult(saved: false) }
            return
        }
        save?(image) { self.showResult(saved: $0) }
    }
}
