//
//  ImageGridCell.swift
//  Lock n Key Wallet
//
//  Created by Javier Gomez on 12/30/26.
//

import UIKit

class ImageGridCell: UICollectionViewCell {

    static let identifier = "ImageGridCell"

    private let imageView       = UIImageView()
    private let placeholderView = UIImageView(image: UIImage(systemName: "photo.fill"))
    private var nameData        = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .backgroundSecondary
        contentView.clipsToBounds   = true

        placeholderView.tintColor   = .textSecondary
        placeholderView.contentMode = .scaleAspectFit
        imageView.contentMode       = .scaleAspectFill
        imageView.clipsToBounds     = true

        [placeholderView, imageView].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview($0)
        }
        NSLayoutConstraint.activate([
            placeholderView.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            placeholderView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            placeholderView.widthAnchor.constraint(equalToConstant: 28),
            placeholderView.heightAnchor.constraint(equalToConstant: 28),

            imageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])

        isAccessibilityElement = true
        accessibilityTraits    = [.image, .button]
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        nameData        = ""
        imageView.image = nil
    }

    func configure(nameData: String, userID: String) {
        self.nameData      = nameData
        accessibilityLabel = nameData
        imageView.image    = nil
        ImageThumbnails.load(nameData: nameData, userID: userID) { [weak self] thumbnail in
            // The cell may be showing another photo by the time this one arrives
            guard let self = self, self.nameData == nameData else { return }
            self.imageView.image = thumbnail
        }
    }
}
