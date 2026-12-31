//
//  LNKShortcuts.swift
//  Lock n Key Wallet
//
//  Created by Javier Gomez on 12/30/26.
//

import AppIntents

// Offers the camera in Shortcuts, Spotlight, Siri and the Action button without any set-up.
// The phrases are translated in AppShortcuts.strings.
struct LNKShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenQuickCameraIntent(),
                    phrases: ["Take a photo with \(.applicationName)"],
                    shortTitle: "quickcamera.widget.name",
                    systemImageName: "camera.fill")
    }
}
