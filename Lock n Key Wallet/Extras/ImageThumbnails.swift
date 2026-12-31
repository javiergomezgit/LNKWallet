//
//  ImageThumbnails.swift
//  Lock n Key Wallet
//
//  Created by Javier Gomez on 12/30/26.
//

import UIKit

// Small versions of the vault's photos for the album grid, stored obfuscated next to each photo so
// the album doesn't download every full photo. On the device they are kept in memory only, never on
// disk: there they are the user's photos in the clear.
enum ImageThumbnails {

    private static let shortSide: CGFloat = 400

    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 300
        return cache
    }()

    static func cached(nameData: String, userID: String) -> UIImage? {
        cache.object(forKey: key(nameData, userID))
    }

    // Completes once, on main. nil when the photo can't be downloaded or read.
    static func load(nameData: String, userID: String, completion: @escaping (UIImage?) -> Void) {
        if let thumbnail = cached(nameData: nameData, userID: userID) {
            completion(thumbnail)
            return
        }
        DBManager.shared.downloadThumbnail(for: userID, nameOfData: nameData) { result in
            // Offline or a server error: falling back to the full photo would only fail too
            guard case .success(let encryptedData) = result else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                guard let encryptedData = encryptedData, let thumbnail = decrypt(encryptedData) else {
                    makeFromPhoto(nameData: nameData, userID: userID, completion: completion)
                    return
                }
                DispatchQueue.main.async {
                    cache.setObject(thumbnail, forKey: key(nameData, userID))
                    completion(thumbnail)
                }
            }
        }
    }

    // Makes, keeps and uploads the thumbnail. Call off the main thread, once the photo is stored.
    // A failed upload is fine: the next load finds none and makes it again.
    @discardableResult
    static func store(_ image: UIImage, nameData: String, userID: String) -> UIImage? {
        let scale = min(1, shortSide / min(image.size.width, image.size.height))
        guard let thumbnail = image.preparingThumbnail(of: CGSize(width: image.size.width * scale,
                                                                  height: image.size.height * scale))
        else { return nil }
        cache.setObject(thumbnail, forKey: key(nameData, userID))
        if let encryptedData = Encryption.shared.encryptImage(oldImage: thumbnail, lengthKey: 10) {
            DBManager.shared.uploadThumbnail(with: encryptedData, for: userID, nameOfData: nameData) { _ in }
        }
        return thumbnail
    }

    // Call before a photo is written: whatever fails afterwards, a missing thumbnail is made again
    // while an outdated one would keep showing the old photo.
    static func discard(nameData: String, userID: String, completion: @escaping (Bool) -> Void) {
        remove(nameData: nameData, userID: userID)
        DBManager.shared.deleteThumbnail(for: userID, nameOfData: nameData, completion: completion)
    }

    // Call after a photo is deleted
    static func remove(nameData: String, userID: String) {
        cache.removeObject(forKey: key(nameData, userID))
    }

    // Photos stored before thumbnails existed, or by an older version of the app
    private static func makeFromPhoto(nameData: String, userID: String, completion: @escaping (UIImage?) -> Void) {
        DBManager.shared.downloadData(for: userID, nameOfData: nameData) { result in
            DispatchQueue.global(qos: .userInitiated).async {
                var thumbnail: UIImage?
                if case .success(let encryptedData) = result, let image = decrypt(encryptedData) {
                    thumbnail = store(image, nameData: nameData, userID: userID)
                }
                DispatchQueue.main.async { completion(thumbnail) }
            }
        }
    }

    private static func decrypt(_ encryptedData: Data) -> UIImage? {
        // decryptImage traps on data shorter than its head and tail
        guard encryptedData.count > 100 else { return nil }
        return Encryption.shared.decryptImage(data: encryptedData, lengthKey: 10)
    }

    private static func key(_ nameData: String, _ userID: String) -> NSString {
        "\(userID)/\(nameData)" as NSString
    }
}
