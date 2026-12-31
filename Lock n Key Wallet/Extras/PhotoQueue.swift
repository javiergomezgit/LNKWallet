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
    private static var lastDate    = Date.distantPast  // work queue only
    private static var isUploading = false             // main only

    private static let root = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PendingPhotos", isDirectory: true)

    // Keeps the photo on this device and starts uploading. Completes on main; true once it is safe here.
    static func add(_ image: UIImage, userID: String, completion: @escaping (Bool) -> Void) {
        work.async {
            // Two shots in the same second must not share a name, or one would replace the other
            var date = Date()
            if date.timeIntervalSince(lastDate) < 1 { date = lastDate.addingTimeInterval(1) }
            lastDate = date

            var stored = false
            if let encrypted = Encryption.shared.encryptImage(oldImage: image, lengthKey: 10) {
                do {
                    let folder = try makeFolder(userID: userID)
                    try encrypted.write(to: folder.appendingPathComponent(ImageName.fromDate(date)),
                                        options: [.atomic, .completeFileProtectionUnlessOpen])
                    stored = true
                } catch {
                    print("Keeping a photo for upload failed: \((error as NSError).code)")
                }
            }
            DispatchQueue.main.async {
                completion(stored)
                uploadPending()
            }
        }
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
        let files = try? FileManager.default.contentsOfDirectory(at: folder(userID: userID), includingPropertiesForKeys: nil)
        return (files ?? [])
            .filter { ImageName.isDate($0.lastPathComponent) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func folder(userID: String) -> URL {
        root.appendingPathComponent(userID, isDirectory: true)
    }

    private static func makeFolder(userID: String) throws -> URL {
        let folder = folder(userID: userID)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var noBackup = URLResourceValues()
        noBackup.isExcludedFromBackup = true
        var url = root
        try url.setResourceValues(noBackup)
        return folder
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
