//
//  LNKLockCamera.swift
//  LNK Lock Camera
//
//  Created by Javier Gomez on 12/30/26.
//

import AppIntents
import ExtensionKit
import LockedCameraCapture
import SwiftUI
import UIKit

// The quick camera on a locked iPhone. iOS gives it no network and no access to the app's storage
// or keychain, so it can't reach the vault. Photos stay in this session's folder until the app
// next runs and collects them (LockedPhotos).
@main
struct LNKLockCamera: LockedCameraCaptureExtension {
    var body: some LockedCameraCaptureExtensionScene {
        LockedCameraCaptureUIScene { session in
            LockCameraView(session: session)
        }
    }
}

struct LockCameraView: View {
    let session: LockedCameraCaptureSession

    // Whose vault the photos are for, left by the app while someone is signed in
    @State private var userID: String?
    @State private var isLoaded = false

    var body: some View {
        Group {
            if isLoaded {
                LockCameraController(session: session, userID: userID)
            } else {
                Color.black
            }
        }
        .ignoresSafeArea()
        .task {
            userID   = (try? await CaptureQuickCameraIntent.appContext)?.userID
            isLoaded = true
        }
    }
}

struct LockCameraController: UIViewControllerRepresentable {
    let session: LockedCameraCaptureSession
    let userID: String?

    func makeUIViewController(context: Context) -> QuickCameraController {
        guard let userID = userID else {
            return QuickCameraController(hint: "quickcamera.locked.sign_in".localized(), save: nil)
        }
        let folder = session.sessionContentURL.appendingPathComponent(userID, isDirectory: true)
        return QuickCameraController(hint: "quickcamera.locked.hint".localized()) { image, completion in
            PhotoFile.write(image, to: folder, completion: completion)
        }
    }

    func updateUIViewController(_ controller: QuickCameraController, context: Context) {}
}
