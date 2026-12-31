//
//  PhotoQueue.swift
//  Lock n Key Wallet
//
//  Created by Javier Gomez on 12/30/26.
//

import UIKit
import FirebaseAuth

// Photos from the quick camera wait here until they are uploaded, so losing the connection or
// locking the phone right after a shot loses nothing. Each user has a folder; each file is one
// photo, obfuscated like its cloud copy, under iOS file protection and left out of backups.
enum PhotoQueue {

    private static let work = DispatchQueue(label: "PhotoQueue", qos: .userInitiated)
    private static var isUploading = false  // main only

    private static let root = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PendingPhotos", isDirectory: true)

    // Keeps the photo on this device and starts uploading. Completes on main; true once it is safe here.
    static func add(_ image: UIImage, userID: String, completion: @escaping (Bool) -> Void) {
        excludeFromBackup()
        PhotoFile.write(image, to: folder(userID: userID)) { stored in
            completion(stored)
            uploadPending()
        }
    }

    // Copies in the photos of a locked-camera session, one folder per user. True when all are safe
    // here. Doing it twice is harmless: a photo keeps its name, so it replaces itself.
    static func adopt(from session: URL) -> Bool {
        excludeFromBackup()
        let files = FileManager.default
        guard let users = try? files.contentsOfDirectory(at: session, includingPropertiesForKeys: nil) else { return false }
        var allCopied = true
        for user in users {
            for photo in PhotoFile.all(in: user) {
                do {
                    let folder = folder(userID: user.lastPathComponent)
                    try files.createDirectory(at: folder, withIntermediateDirectories: true)
                    try Data(contentsOf: photo).write(to: folder.appendingPathComponent(photo.lastPathComponent),
                                                      options: [.atomic, .completeFileProtectionUnlessOpen])
                } catch {
                    print("Collecting a photo failed: \((error as NSError).code)")
                    allCopied = false
                }
            }
        }
        return allCopied
    }

    // Uploads what is waiting, oldest first. Stops at the first failure; runs again when the app
    // becomes active or another photo is taken. Main thread.
    static func uploadPending() {
        guard !isUploading, let uid = Auth.auth().currentUser?.uid, !pending(userID: uid).isEmpty else { return }
        isUploading = true

        // A little more time if the user leaves right after the shot
        var task = UIBackgroundTaskIdentifier.invalid
        let endTask = {
            guard task != .invalid else { return }
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        task = UIApplication.shared.beginBackgroundTask(expirationHandler: endTask)

        uploadNext(userID: uid) {
            isUploading = false
            endTask()
        }
    }

    // Call before the user's vault is deleted, or waiting photos would upload into it afterwards
    static func clear(userID: String) {
        try? FileManager.default.removeItem(at: folder(userID: userID))
    }

    // MARK: — Files

    static func pending(userID: String) -> [URL] {
        PhotoFile.all(in: folder(userID: userID))
    }

    private static func folder(userID: String) -> URL {
        root.appendingPathComponent(userID, isDirectory: true)
    }

    private static func excludeFromBackup() {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var noBackup = URLResourceValues()
        noBackup.isExcludedFromBackup = true
        var url = root
        try? url.setResourceValues(noBackup)
    }

    // MARK: — Upload

    private static func uploadNext(userID: String, finished: @escaping () -> Void) {
        guard Auth.auth().currentUser?.uid == userID, let file = pending(userID: userID).first else {
            finished()
            return
        }
        let name = file.lastPathComponent
        work.async {
            guard let encrypted = try? Data(contentsOf: file) else {
                DispatchQueue.main.async(execute: finished)
                return
            }
            DBManager.shared.saveEncryptedDataImage(nameOfData: name, lnkData: encrypted, userID: userID) { success in
                DispatchQueue.main.async {
                    guard success else {
                        finished()
                        return
                    }
                    // The vault was erased while this one was on its way: take it back out
                    guard FileManager.default.fileExists(atPath: file.path) else {
                        DBManager.shared.deleteIndividualData(userID: userID, lnkData: LNKData(nameData: name, typeData: "type_4")) { _ in }
                        finished()
                        return
                    }
                    do {
                        try FileManager.default.removeItem(at: file)
                    } catch {
                        // Going on would upload the same photo forever
                        finished()
                        return
                    }
                    work.async {
                        if let image = Encryption.shared.decryptImage(data: encrypted, lengthKey: 10) {
                            ImageThumbnails.store(image, nameData: name, userID: userID)
                        }
                        DispatchQueue.main.async {
                            NotificationCenter.default.post(name: .vaultDidChange, object: nil)
                            uploadNext(userID: userID, finished: finished)
                        }
                    }
                }
            }
        }
    }
}
