//
//  PhotoFile.swift
//  Lock n Key Wallet
//
//  Created by Javier Gomez on 12/30/26.
//

import UIKit

// A quick-camera photo waiting on this device, written by the app and by LNK Lock Camera. The file
// is obfuscated like the cloud copy, under iOS file protection, and its name is the item's name.
enum PhotoFile {

    private static let work = DispatchQueue(label: "PhotoFile", qos: .userInitiated)
    private static var lastDate = Date.distantPast  // work queue only

    // Completes once, on main; true when the photo is safely on this device
    static func write(_ image: UIImage, to folder: URL, completion: @escaping (Bool) -> Void) {
        work.async {
            // Two shots in the same second must not share a name, or one would replace the other
            var date = Date()
            if date.timeIntervalSince(lastDate) < 1 { date = lastDate.addingTimeInterval(1) }
            lastDate = date

            var stored = false
            if let encrypted = Encryption.shared.encryptImage(oldImage: image, lengthKey: 10) {
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    // UnlessOpen: a new file can still be written while the phone is locked
                    try encrypted.write(to: folder.appendingPathComponent(ImageName.fromDate(date)),
                                        options: [.atomic, .completeFileProtectionUnlessOpen])
                    stored = true
                } catch {
                    print("Keeping a photo failed: \((error as NSError).code)")
                }
            }
            DispatchQueue.main.async { completion(stored) }
        }
    }

    // Oldest first
    static func all(in folder: URL) -> [URL] {
        let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return (files ?? [])
            .filter { ImageName.isDate($0.lastPathComponent) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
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
