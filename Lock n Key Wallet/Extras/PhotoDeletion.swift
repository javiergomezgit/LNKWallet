//
//  PhotoDeletion.swift
//  Lock n Key Wallet
//
//  Created by Javier Gomez on 12/31/26.
//

import UIKit

// Deletes any number of photos from the vault, a few at a time.
enum PhotoDeletion {

    private static let atOnce = 4

    // Call on main. Completes once, on main, with how many were not deleted. Stops starting new ones
    // after a failure: without a connection each would wait its full timeout before failing too.
    static func delete(_ names: [String], userID: String, completion: @escaping (Int) -> Void) {
        var waiting  = names[...]
        var running  = 0
        var deleted  = 0
        var hasError = false

        // A little more time if the user leaves the app meanwhile
        var task = UIBackgroundTaskIdentifier.invalid
        let endTask = {
            guard task != .invalid else { return }
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        task = UIApplication.shared.beginBackgroundTask(expirationHandler: endTask)

        func deleteNext() {
            while running < atOnce, !hasError, let name = waiting.popFirst() {
                running += 1
                DBManager.shared.deleteIndividualData(userID: userID, lnkData: LNKData(nameData: name, typeData: "type_4")) { success in
                    DispatchQueue.main.async {
                        running -= 1
                        if success {
                            deleted += 1
                            ImageThumbnails.remove(nameData: name, userID: userID)
                        } else {
                            hasError = true
                        }
                        deleteNext()
                    }
                }
            }
            if running == 0 {
                completion(names.count - deleted)
                endTask()
            }
        }
        deleteNext()
    }
}
