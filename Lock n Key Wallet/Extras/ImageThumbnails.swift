//
//  ImageThumbnails.swift
//  Lock n Key Wallet
//
//  Created by Javier Gomez on 12/30/26.
//

import UIKit

// Small versions of the vault's photos for the album grid. Kept in memory only, never on disk:
// they are the user's photos in the clear.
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
        DBManager.shared.downloadData(for: userID, nameOfData: nameData) { result in
            DispatchQueue.global(qos: .userInitiated).async {
                var thumbnail: UIImage?
                // decryptImage traps on data shorter than its head and tail
                if case .success(let encryptedData) = result, encryptedData.count > 100,
                   let image = Encryption.shared.decryptImage(data: encryptedData, lengthKey: 10) {
                    let scale = min(1, shortSide / min(image.size.width, image.size.height))
                    thumbnail = image.preparingThumbnail(of: CGSize(width: image.size.width * scale,
                                                                    height: image.size.height * scale))
                }
                DispatchQueue.main.async {
                    if let thumbnail = thumbnail {
                        cache.setObject(thumbnail, forKey: key(nameData, userID))
                    }
                    completion(thumbnail)
                }
            }
        }
    }

    // Call after a photo is saved, replaced or deleted
    static func remove(nameData: String, userID: String) {
        cache.removeObject(forKey: key(nameData, userID))
    }

    private static func key(_ nameData: String, _ userID: String) -> NSString {
        "\(userID)/\(nameData)" as NSString
    }
}

// Photos saved without a title are named after the moment they were added. No "/" or ".", which
// sanitizeNameForDB() replaces, and it sorts by date as plain text.
enum ImageName {

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale     = Locale(identifier: "en_US_POSIX")
        formatter.calendar   = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return formatter
    }()

    static func fromDate(_ date: Date = Date()) -> String {
        formatter.string(from: date)
    }

    static func isDate(_ name: String) -> Bool {
        name.range(of: #"^\d{4}-\d{2}-\d{2} \d{2}-\d{2}-\d{2}$"#, options: .regularExpression) != nil
    }

    // Album order: photos named by date first, newest at the top, then titled ones alphabetically
    static func albumOrder(_ first: String, _ second: String) -> Bool {
        switch (isDate(first), isDate(second)) {
        case (true, true):   return first > second
        case (true, false):  return true
        case (false, true):  return false
        case (false, false): return first.localizedStandardCompare(second) == .orderedAscending
        }
    }
}
