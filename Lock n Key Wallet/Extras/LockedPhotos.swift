//
//  LockedPhotos.swift
//  Lock n Key Wallet
//
//  Created by Javier Gomez on 12/30/26.
//

import Foundation
import LockedCameraCapture

// The app's side of LNK Lock Camera: says whose photos it takes, and collects them afterwards.
// Apple only offers these calls as async, so the tasks stay inside this file.
@available(iOS 18.0, *)
enum LockedPhotos {

    // nil when nobody is signed in: the locked camera then refuses to take photos
    static func setUser(_ userID: String?) {
        Task {
            try? await CaptureQuickCameraIntent.updateAppContext(userID.map { .init(userID: $0) })
        }
    }

    // Call once at launch. Runs for as long as the app does.
    static func startCollecting() {
        Task.detached(priority: .userInitiated) {
            for await update in LockedCameraCaptureManager.shared.sessionContentUpdates {
                switch update {
                case .initial(let urls): for url in urls { await collect(url) }
                case .added(let url):    await collect(url)
                default:                 break
                }
            }
        }
    }

    // iOS keeps the session's folder until it is invalidated, so nothing is lost if this fails halfway
    private static func collect(_ session: URL) async {
        guard PhotoQueue.adopt(from: session) else { return }
        try? await LockedCameraCaptureManager.shared.invalidateSessionContent(at: session)
        await MainActor.run { PhotoQueue.uploadPending() }
    }
}
