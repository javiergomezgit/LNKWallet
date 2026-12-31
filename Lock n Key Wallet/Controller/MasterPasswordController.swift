//
//  PasscodeController.swift
//  Lock n Key Wallet
//
//  Created by Javier Gomez on 11/23/21.
//

import UIKit
import FirebaseAuth
import CloudKit
import LocalAuthentication

class MasterPasswordController: UIViewController {

    // MARK: — Outlets
    @IBOutlet weak var passwordText: UITextField!
    @IBOutlet weak var passwordButton: UIButton!
    @IBOutlet weak var requirementsLabel: UILabel!

    // MARK: — State
    var setPassword      = true
    var temporalPassword = ""
    private var lockoutTimer: Timer?
    private var faceIDContext: LAContext?
    private var waitsForFaceID = false  // held back while the quick camera is open or the app isn't active

    // MARK: — Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()

        setupTextField()
        setupButton()
        setupRequirementsLabel()
        self.hideKeyboardWhenTappedAround()
        passwordText.addTarget(self,
                               action: #selector(textFieldDidChange(_:)),
                               for: .editingChanged)

        setupFaceIDTiming()

        let hasPassword = UserDefaults.standard.bool(forKey: "found_passcode")
        if hasPassword {
            setPassword = false
            updateUI(placeholder: "masterpassword.placeholder.type".localized(), buttonTitle: "masterpassword.button.unlock".localized())
        } else {
            setPassword = true
            updateUI(placeholder: "masterpassword.placeholder.set".localized(), buttonTitle: "masterpassword.button.set".localized())
            // Only fetch from CloudKit if we don't know yet
            downloadMasterPassword()
        }
        
        if !setPassword {
            updateLockout()
            tryFaceIDUnlock()
        }
    }

    // MARK: — Setup

    private func setupTextField() {
        passwordText.backgroundColor    = UIColor.white.withAlphaComponent(0.4)
        passwordText.layer.cornerRadius = 12
        passwordText.layer.borderWidth  = 0
        passwordText.textColor          = .black
        passwordText.tintColor          = .black
        passwordText.font               = UIFont.systemFont(ofSize: 16, weight: .regular)
        passwordText.borderStyle        = .none
        passwordText.autocapitalizationType = .none
        passwordText.autocorrectionType     = .no

        // Padding
        let paddingView = UIView(frame: CGRect(x: 0, y: 0, width: 16, height: 0))
        passwordText.leftView     = paddingView
        passwordText.leftViewMode = .always

        passwordText.attributedPlaceholder = NSAttributedString(
            string: setPassword ? "masterpassword.placeholder.set".localized() : "masterpassword.placeholder.type".localized(),
            attributes: [.foregroundColor: UIColor.black.withAlphaComponent(0.5)]
        )

        passwordText.enablePasswordToggle()
    }

    private func setupButton() {
        passwordButton.isEnabled        = false
        passwordButton.alpha            = 0.75
        passwordButton.setTitleColor(.white, for: .normal)
        passwordButton.setTitleColor(.white, for: .disabled)
        passwordButton.titleLabel?.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        passwordButton.layer.cornerRadius = 14
        passwordButton.layer.backgroundColor = UIColor.black.cgColor
        passwordButton.setTitle(setPassword ? "masterpassword.button.set".localized() : "masterpassword.button.unlock".localized(), for: .normal)
    }

    private func setupRequirementsLabel() {
        requirementsLabel.text      = "masterpassword.requirements".localized()
        requirementsLabel.font      = UIFont.systemFont(ofSize: 13, weight: .regular)
        requirementsLabel.textColor = UIColor.black.withAlphaComponent(0.6)
        requirementsLabel.numberOfLines = 0
        requirementsLabel.alpha     = 0.9
    }

    private func setupFaceIDTiming() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(holdFaceID), name: QuickCameraController.didOpen, object: nil)
        center.addObserver(self, selector: #selector(resumeFaceID), name: QuickCameraController.didClose, object: nil)
        center.addObserver(self, selector: #selector(resumeFaceID), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    // MARK: — Data

    private func downloadMasterPassword() {
        guard let user = Auth.auth().currentUser else { return }
        DBManager.shared.downloadMasterPassword(userID: user.uid) { [weak self] lookup in
            guard let self = self else { return }
            DispatchQueue.main.async {
                switch lookup {
                case .found(let encryptedPassword):
                    self.showUnlockMode()
                    AutoFillSync.storeMasterPasswordCopy(encryptedPassword)
                case .notFound:
                    self.showSetMode()
                case .unreadable:
                    self.showUnlockMode()
                    self.showAlert(title: "masterpassword.alert.icloud_account.title".localized(),
                                   message: "masterpassword.alert.icloud_account.message".localized())
                case .failed:
                    // A failed lookup is not "no master password": ask again rather than offer to set one
                    self.showAlert(title: "masterpassword.alert.connection.title".localized(),
                                   message: "masterpassword.alert.connection.message".localized()) {
                        self.downloadMasterPassword()
                    }
                }
            }
        }
    }

    private func showSetMode() {
        setPassword = true
        updateUI(placeholder: "masterpassword.placeholder.set".localized(), buttonTitle: "masterpassword.button.set".localized())
    }

    private func showUnlockMode() {
        setPassword = false
        updateUI(placeholder: "masterpassword.placeholder.type".localized(), buttonTitle: "masterpassword.button.unlock".localized())
        updateLockout()
    }

    // While locked out, the field and button are off and the button counts down. Face ID still unlocks.
    private func updateLockout() {
        lockoutTimer?.invalidate()
        let remaining = UnlockAttempts.lockoutRemaining
        guard !setPassword, remaining > 0 else {
            passwordText.isEnabled = true
            if !setPassword {
                passwordButton.setTitle("masterpassword.button.unlock".localized(), for: .normal)
            }
            return
        }
        passwordText.text        = ""
        passwordText.isEnabled   = false
        passwordButton.isEnabled = false
        passwordButton.alpha     = 0.5
        passwordButton.setTitle("masterpassword.button.locked".localized(with: Self.formatWait(remaining)), for: .normal)
        lockoutTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
            self?.updateLockout()
        }
    }

    private static func formatWait(_ seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits          = [.minute, .second]
        formatter.unitsStyle            = .positional
        formatter.zeroFormattingBehavior = .pad
        return formatter.string(from: seconds.rounded(.up)) ?? ""
    }

    private func updateUI(placeholder: String, buttonTitle: String) {
        passwordText.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: UIColor.black.withAlphaComponent(0.5)]
        )
        passwordButton.setTitle(buttonTitle, for: .normal)
    }

    // MARK: — Actions

    @IBAction func passwordButtonTapped(_ sender: Any) {
        let cleanPassword = passwordText.text!.cleanPasswordCharacters
        guard let user = Auth.auth().currentUser else { return }
        let timeStamp = Int(user.metadata.creationDate!.timeIntervalSince1970)
        UserDefaults.standard.set(timeStamp, forKey: "date_creation_user")

        if setPassword {
            handleSetPassword(cleanPassword: cleanPassword, user: user, timeStamp: timeStamp)
        } else {
            handleUnlock(cleanPassword: cleanPassword, user: user, timeStamp: timeStamp)
        }
    }

    private func handleSetPassword(cleanPassword: String, user: User, timeStamp: Int) {
        if temporalPassword.isEmpty {
            temporalPassword = cleanPassword
            passwordText.text = ""
            updateUI(placeholder: "masterpassword.placeholder.verify".localized(), buttonTitle: "masterpassword.button.verify".localized())
            passwordButton.isEnabled = false
            passwordButton.alpha     = 0.5
        } else {
            if cleanPassword == temporalPassword {
                let encrypted = EncryptionPassword.shared.encryptMasterPassword(
                    encrypting: true,
                    masterPassword: cleanPassword,
                    timeStamp: timeStamp)
                DBManager.shared.saveMasterPassword(userID: user.uid,
                                                    encryptedPassword: encrypted) { [weak self] success in
                    guard let self = self else { return }
                    DispatchQueue.main.async {
                        if success {
                            UserDefaults.standard.set(false, forKey: "locked_app")
                            UserDefaults.standard.set(false, forKey: "is_new_user")
                            AutoFillSync.storeMasterPasswordCopy(encrypted)
                            AutoFillSync.resetExtensionAttempts()
                            self.dismiss(animated: true)
                        } else {
                            self.showAlert(title: "alert.error.title".localized(),
                                          message: "masterpassword.alert.save_error.message".localized())
                        }
                    }
                }
            } else {
                temporalPassword = ""
                passwordText.text = ""
                updateUI(placeholder: "masterpassword.placeholder.set".localized(), buttonTitle: "masterpassword.button.set".localized())
                showAlert(title: "masterpassword.alert.mismatch.title".localized(), message: "masterpassword.alert.mismatch.message".localized())
            }
        }
    }

    private func handleUnlock(cleanPassword: String, user: User, timeStamp: Int) {
        DBManager.shared.downloadMasterPassword(userID: user.uid) { [weak self] lookup in
            guard let self = self else { return }

            let encrypted: String
            switch lookup {
            case .found(let encryptedPassword):
                encrypted = encryptedPassword
            case .notFound:
                DispatchQueue.main.async {
                    self.passwordText.text = ""
                    self.showSetMode()
                    self.showAlert(title: "masterpassword.alert.not_found.title".localized(),
                                   message: "masterpassword.alert.not_found.message".localized())
                }
                return
            case .unreadable:
                DispatchQueue.main.async {
                    self.showAlert(title: "masterpassword.alert.icloud_account.title".localized(),
                                   message: "masterpassword.alert.icloud_account.message".localized())
                }
                return
            case .failed:
                DispatchQueue.main.async {
                    self.showAlert(title: "masterpassword.alert.connection.title".localized(),
                                   message: "masterpassword.alert.connection.message".localized())
                }
                return
            }

            let decrypted = EncryptionPassword.shared.encryptMasterPassword(
                encrypting: false,
                masterPassword: encrypted,
                timeStamp: timeStamp)

            DispatchQueue.main.async {
                if cleanPassword == decrypted {
                    UserDefaults.standard.set(false, forKey: "locked_app")
                    UnlockAttempts.reset()
                    AutoFillSync.storeMasterPasswordCopy(encrypted)
                    AutoFillSync.resetExtensionAttempts()
                    self.dismiss(animated: true)
                } else {
                    self.passwordText.text = ""
                    switch UnlockAttempts.recordFailure() {
                    case .tryAgain(let remaining):
                        let message = UnlockAttempts.eraseVaultAtLimit
                            ? "masterpassword.alert.wrong.erase_message".localized(with: remaining)
                            : "masterpassword.alert.wrong.message".localized(with: remaining)
                        self.showAlert(title: "masterpassword.alert.wrong.title".localized(), message: message)
                    case .lockedOut:
                        self.updateLockout()
                    case .erase:
                        self.eraseVaultAndSignOut(user: user)
                    }
                }
            }
        }
    }
    
    //Function that records un userdefaults if app will be unlock with face id
    private func tryFaceIDUnlock() {
        let faceIDEnabled = UserDefaults.standard.bool(forKey: "unlock_with_face_id")
        guard faceIDEnabled else { return }
        guard UIApplication.shared.applicationState == .active, !isQuickCameraOpen else {
            waitsForFaceID = true
            return
        }
        waitsForFaceID = false

        let context = LAContext()
        faceIDContext = context
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else { return }

        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                               localizedReason: "Unlock Lock N Key Wallet") { [weak self] success, _ in
            guard let self = self else { return }
            DispatchQueue.main.async {
                if success {
                    UserDefaults.standard.set(false, forKey: "locked_app")
                    UnlockAttempts.reset()
                    AutoFillSync.resetExtensionAttempts()
                    self.dismiss(animated: true)
                }
            }
        }
    }

    // The camera opens without unlocking, so a Face ID prompt mustn't appear over it
    @objc private func holdFaceID() {
        guard !setPassword else { return }
        faceIDContext?.invalidate()
        waitsForFaceID = true
    }

    @objc private func resumeFaceID() {
        guard waitsForFaceID, !setPassword else { return }
        tryFaceIDUnlock()
    }

    private var isQuickCameraOpen: Bool {
        QuickCameraRequest.isPending || UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .contains { !$0.isHidden && $0.rootViewController is QuickCameraController }
    }

    // Only reached when the user turned on Settings › Erase Vault After Limit. Erased or not (offline),
    // this device signs out; the owner signs in with Apple again to continue.
    private func eraseVaultAndSignOut(user: User) {
        passwordText.isEnabled   = false
        passwordButton.isEnabled = false
        AutoFillSync.clear()
        DBManager.shared.deleteAllDatas(userID: user.uid) { [weak self] _ in
            UnlockAttempts.reset()
            SessionManager.forceSignOutAndReset(window: self?.view.window)
        }
    }

    // MARK: — Text field validation

    @objc func textFieldDidChange(_ textField: UITextField) {
        if !setPassword {
                let canTry = !(textField.text?.isEmpty ?? true) && UnlockAttempts.lockoutRemaining == 0
                passwordButton.isEnabled = canTry
                passwordButton.alpha     = canTry ? 1.0 : 0.5
                return
            }

            // Set password mode — full validation
            let text      = textField.text ?? ""
            let hasUpper  = text.hasCharacter(in: .uppercaseLetters)
            let hasSymbol = text.hasCharacter(in: .punctuationCharacters)
            let hasLength = text.count > 8
            let isValid   = hasUpper && hasSymbol && hasLength

            passwordButton.isEnabled = isValid
            passwordButton.alpha     = isValid ? 1.0 : 0.5
            requirementsLabel.alpha  = isValid ? 0.4 : 0.7
    }

    // MARK: — Alert helper

    private func showAlert(title: String, message: String, completion: (() -> Void)? = nil) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "button.ok".localized(), style: .default) { _ in completion?() })
        present(alert, animated: true)
    }
}

// MARK: — Lock gate

extension MasterPasswordController {
    // Shows the set-up screen for a new account without a master password, or the unlock screen when the
    // app is locked. Called from the vault home and each section; does nothing if one is already showing.
    static func presentIfNeeded(from presenter: UIViewController) {
        let isNewUser = UserDefaults.standard.object(forKey: "is_new_user") as? Bool ?? true
        let isLocked  = UserDefaults.standard.object(forKey: "locked_app") as? Bool ?? true
        guard isNewUser || isLocked else { return }

        var top = presenter.view.window?.rootViewController ?? presenter
        while let presented = top.presentedViewController {
            if presented is MasterPasswordController { return }
            top = presented
        }

        let storyboard = UIStoryboard(name: "Main", bundle: nil)
        let vc = storyboard.instantiateViewController(identifier: "MasterPasswordController") as! MasterPasswordController
        vc.setPassword            = isNewUser
        vc.modalPresentationStyle = .fullScreen
        top.present(vc, animated: true)
    }
}
