//
//  OpenQuickCameraIntent.swift
//  Lock n Key Wallet
//
//  Created by Javier Gomez on 12/30/26.
//

import AppIntents
import Foundation

// How the widgets, the Control Center button and the shortcut ask the app for its camera. Compiled
// into the app and LNK Widgets: iOS runs perform() in the app, which it opens first.
struct OpenQuickCameraIntent: AppIntent {
    static let title: LocalizedStringResource = "quickcamera.intent.title"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickCameraRequest.send()
        return .result()
    }
}

enum QuickCameraRequest {
    // Widgets hand this to the app directly, so the scheme isn't registered for other apps to open
    static let url = URL(string: "lnkwallet://camera")!

    static let received = Notification.Name("quickCameraRequested")

    // Stays set until the scene is ready, which on a cold launch is after the request arrives
    private(set) static var isPending = false

    static func send() {
        isPending = true
        NotificationCenter.default.post(name: received, object: nil)
    }

    static func finish() {
        isPending = false
    }
}
