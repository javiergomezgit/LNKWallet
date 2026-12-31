//
//  OpenVaultController.swift
//  Lock n Key Wallet
//
//  Created by Javier Gomez on 11/19/21.
//

import UIKit
import FirebaseAuth
import FirebaseFirestore

class OpenVaultController: UIViewController {

    // MARK: - Outlets
    @IBOutlet weak var tableView: UITableView!

    // MARK: - Filter
    private let filterScrollView = UIScrollView()
    private let filterStackView  = UIStackView()
    private var filterButtons: [UIButton] = []
    var preloadedItems: [LNKData]? = nil

    private let filterOptions: [(titleKey: String, type: String?)] = [
        ("filter.all", nil),
        ("filter.passwords", "type_2"),
        ("filter.cards", "type_1"),
        ("filter.images", "type_4"),
        ("filter.notes", "type_3")
    ]

    // MARK: - Album
    // Images show as a photo grid in place of the list
    private lazy var albumView = UICollectionView(frame: .zero, collectionViewLayout: albumLayout())
    private let albumRefreshControl = UIRefreshControl()
    private var showsAlbum: Bool { preFilterType == VaultCategory.images.typeKey }

    // MARK: - Data
    let refreshControl = UIRefreshControl()
    private var lnkDatas: [LNKData] = []
    private var filteredDatas: [LNKData] = []
    private var searchController = UISearchController()
    var preFilterType: String? = nil

    // MARK: - Lifecycle
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .backgroundPrimary
        setupNavBar()
        setupFilterChips()
        setupTableView()
        setupAlbumView()
        updateNavTitle()
        configureSecurity()
        NotificationCenter.default.addObserver(self, selector: #selector(vaultDidChange),
                                               name: .vaultDidChange, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        getAllDatas()
    }

    // MARK: - Nav Bar
    private func setupNavBar() {
        searchController = UISearchController(searchResultsController: nil)
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = "vault.search_in_vault".localized()
        navigationItem.searchController = searchController
        definesPresentationContext = true

        let passwordItem = UIAction(title: "menu.password".localized(), image: UIImage(systemName: "person.badge.key.fill")) { _ in
            self.goToController(nameController: "NavDataPasswordController")
        }
        let creditCardItem = UIAction(title: "menu.credit_card".localized(), image: UIImage(systemName: "creditcard.fill")) { _ in
            self.goToController(nameController: "NavDataCreditCardController")
        }
        let secureNote = UIAction(title: "menu.secure_note".localized(), image: UIImage(systemName: "lock.rectangle.fill")) { _ in
            self.goToController(nameController: "NavDataSecureNoteController")
        }
        let imageItem = UIAction(title: "menu.image".localized(), image: UIImage(systemName: "photo.fill")) { _ in
            self.goToController(nameController: "NavDataImageController")
        }
        let menu = UIMenu(title: "menu.store_info".localized(), options: .displayInline, children: [passwordItem, creditCardItem, imageItem, secureNote])
        let rightButtonItem = UIBarButtonItem(image: UIImage(systemName: "plus"), primaryAction: nil, menu: menu)
        rightButtonItem.tintColor = .accentBrand
        navigationItem.rightBarButtonItem = rightButtonItem
    }

    private func updateNavTitle() {
        if let type = preFilterType {
            title = VaultCategory.allCases.first { $0.typeKey == type }?.title ?? "vault.open".localized()
        } else {
            title = "vault.open".localized()
        }
    }

    // MARK: - Filter Chips
    private func setupFilterChips() {
        filterScrollView.showsHorizontalScrollIndicator = false
        filterScrollView.translatesAutoresizingMaskIntoConstraints = false
        filterStackView.axis = .horizontal
        filterStackView.spacing = 8
        filterStackView.translatesAutoresizingMaskIntoConstraints = false

        filterScrollView.addSubview(filterStackView)
        view.addSubview(filterScrollView)

        NSLayoutConstraint.activate([
            filterScrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            filterScrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            filterScrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            filterScrollView.heightAnchor.constraint(equalToConstant: 40),

            filterStackView.topAnchor.constraint(equalTo: filterScrollView.topAnchor),
            filterStackView.bottomAnchor.constraint(equalTo: filterScrollView.bottomAnchor),
            filterStackView.leadingAnchor.constraint(equalTo: filterScrollView.leadingAnchor, constant: 16),
            filterStackView.trailingAnchor.constraint(equalTo: filterScrollView.trailingAnchor, constant: -16),
            filterStackView.heightAnchor.constraint(equalTo: filterScrollView.heightAnchor),
        ])

        filterOptions.forEach { option in
            let button = makeChip(title: option.titleKey.localized(), type: option.type)
            filterStackView.addArrangedSubview(button)
            filterButtons.append(button)
        }

        styleChips()
    }

    private func makeChip(title: String, type: String?) -> UIButton {
        var config = UIButton.Configuration.filled()
        config.title = title
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14)
        config.cornerStyle = .capsule
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attrs in
            var a = attrs
            a.font = UIFont.systemFont(ofSize: 13, weight: .medium)
            return a
        }
        let button = UIButton(configuration: config)
        button.tag = filterOptions.firstIndex(where: { $0.type == type }) ?? 0
        button.addTarget(self, action: #selector(filterChipTapped(_:)), for: .touchUpInside)
        return button
    }

    private func styleChips() {
        for (index, button) in filterButtons.enumerated() {
            let option = filterOptions[index]
            let isActive = option.type == preFilterType || (option.type == nil && preFilterType == nil)
            let category = VaultCategory.allCases.first { $0.typeKey == (option.type ?? "") }
            let accent = category?.accent ?? .accentBrand
            var config = button.configuration ?? UIButton.Configuration.filled()
            config.baseForegroundColor = isActive ? accent : .textSecondary
            config.baseBackgroundColor = isActive ? accent.withAlphaComponent(0.15) : .backgroundSecondary
            button.configuration = config
        }
    }

    @objc private func filterChipTapped(_ sender: UIButton) {
        let option = filterOptions[sender.tag]
        preFilterType = option.type
        updateNavTitle()
        styleChips()
        applyFilter()
    }

    // MARK: - Table View
    private func setupTableView() {
        tableView.register(DatasViewCell.self, forCellReuseIdentifier: DatasViewCell.identifier)
        tableView.separatorColor = .border
        tableView.separatorInset = UIEdgeInsets(top: 0, left: 68, bottom: 0, right: 0)
        tableView.backgroundColor = .backgroundPrimary
        tableView.delegate = self
        tableView.dataSource = self
        tableView.tableFooterView = UIView(frame: .zero)

        refreshControl.attributedTitle = NSAttributedString(string: "vault.pull_to_refresh".localized())
        refreshControl.addTarget(self, action: #selector(refreshTable), for: .valueChanged)
        tableView.addSubview(refreshControl)

        // Pin table below filter chips
        tableView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 56),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    // MARK: - Album View
    private func setupAlbumView() {
        albumView.register(ImageGridCell.self, forCellWithReuseIdentifier: ImageGridCell.identifier)
        albumView.backgroundColor      = .backgroundPrimary
        albumView.alwaysBounceVertical = true
        albumView.delegate             = self
        albumView.dataSource           = self
        albumView.isHidden             = !showsAlbum
        tableView.isHidden             = showsAlbum

        albumRefreshControl.addTarget(self, action: #selector(refreshTable), for: .valueChanged)
        albumView.refreshControl = albumRefreshControl

        albumView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(albumView)
        NSLayoutConstraint.activate([
            albumView.topAnchor.constraint(equalTo: tableView.topAnchor),
            albumView.leadingAnchor.constraint(equalTo: tableView.leadingAnchor),
            albumView.trailingAnchor.constraint(equalTo: tableView.trailingAnchor),
            albumView.bottomAnchor.constraint(equalTo: tableView.bottomAnchor),
        ])
    }

    // Square photos, three across on iPhone and more on wider screens
    private func albumLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { _, environment in
            let columns = max(3, Int(environment.container.effectiveContentSize.width / 150))
            let item    = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1 / CGFloat(columns)),
                                                                   heightDimension: .fractionalHeight(1)))
            let group   = NSCollectionLayoutGroup.horizontal(
                layoutSize: .init(widthDimension: .fractionalWidth(1),
                                  heightDimension: .fractionalWidth(1 / CGFloat(columns))),
                repeatingSubitem: item, count: columns)
            group.interItemSpacing = .fixed(2)
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = 2
            return section
        }
    }

    // MARK: - Data
    // Applies the selected chip and the search text together
    private func applyFilter() {
        let searchText = searchController.searchBar.text ?? ""
        filteredDatas = lnkDatas.filter {
            (preFilterType == nil || $0.typeData == preFilterType) &&
            (searchText.isEmpty || $0.nameData.range(of: searchText, options: .caseInsensitive) != nil)
        }
        if showsAlbum {
            filteredDatas.sort { ImageName.albumOrder($0.nameData, $1.nameData) }
        }
        tableView.isHidden = showsAlbum
        albumView.isHidden = !showsAlbum
        tableView.reloadData()
        albumView.reloadData()
    }

    private func getAllDatas() {
        if let preloaded = preloadedItems {
                lnkDatas      = preloaded
                applyFilter()
                updateUI()
                return
            }
        DBManager.shared.getAllDatas(userID: Auth.auth().currentUser!.uid) { result in
            self.refreshControl.endRefreshing()
            self.albumRefreshControl.endRefreshing()

            self.lnkDatas = result ?? []
            self.applyFilter()
            self.updateUI()
        }
    }

    private func updateUI() {
        searchController.searchBar.isHidden = lnkDatas.isEmpty
    }

    @objc private func refreshTable() {
        getAllDatas()
    }

    // A preloaded list (Password Health) is a fixed snapshot, so it stays as it is
    @objc private func vaultDidChange() {
        guard preloadedItems == nil else { return }
        DispatchQueue.main.async { self.getAllDatas() }
    }

    // MARK: - Navigation
    @objc private func goToController(nameController: String) {
        let storyboard = UIStoryboard(name: "Vault", bundle: nil)
        let vc = storyboard.instantiateViewController(withIdentifier: nameController)
        present(vc, animated: true)
    }

    // MARK: - Security
    @objc private func configureSecurity() {
        MasterPasswordController.presentIfNeeded(from: self)
    }
}

// MARK: - UITableViewDelegate & DataSource
extension OpenVaultController: UITableViewDelegate, UITableViewDataSource {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        filteredDatas.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: DatasViewCell.identifier, for: indexPath) as! DatasViewCell
        cell.configure(model: filteredDatas[indexPath.row])
        return cell
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return 65
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        openItem(filteredDatas[indexPath.row])
    }

    private func openItem(_ model: LNKData) {
        // Record last accessed
        recordAccess(for: model)

        switch model.typeData {
        case "type_1":
            let nav = storyboard?.instantiateViewController(withIdentifier: "NavDataCreditCardController") as! UINavigationController
            let vc = nav.viewControllers.first as! DataCreditCardController
            vc.nameData = model.nameData
            present(nav, animated: true)
        case "type_2":
            let nav = storyboard?.instantiateViewController(withIdentifier: "NavDataPasswordController") as! UINavigationController
            let vc = nav.viewControllers.first as! DataPasswordController
            vc.nameData = model.nameData
            present(nav, animated: true)
        case "type_3":
            let nav = storyboard?.instantiateViewController(withIdentifier: "NavDataSecureNoteController") as! UINavigationController
            let vc = nav.viewControllers.first as! DataSecureNoteController
            vc.nameData = model.nameData
            present(nav, animated: true)
        case "type_4":
            let nav = storyboard?.instantiateViewController(withIdentifier: "NavDataImageController") as! UINavigationController
            let vc = nav.viewControllers.first as! DataImageController
            vc.nameData = model.nameData
            present(nav, animated: true)
        default:
            let nav = storyboard?.instantiateViewController(withIdentifier: "NavDataSecureNoteController") as! UINavigationController
            let vc = nav.viewControllers.first as! DataPasswordController
            vc.nameData = model.nameData
            present(nav, animated: true)
        }
    }

    private func recordAccess(for item: LNKData) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let db = Firestore.firestore()
        db.collection("User")
            .document(uid)
            .collection("secret_datas")
            .document(item.nameData)
            .updateData(["lastAccessed": FieldValue.serverTimestamp()])
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete else { return }
        confirmDelete(filteredDatas[indexPath.row])
    }

    private func confirmDelete(_ lnkData: LNKData) {
        let alert = UIAlertController(
            title: "vault.delete_confirm.title".localized(),
            message: "vault.delete_confirm.message".localized(with: lnkData.nameData),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "button.delete".localized(), style: .destructive) { [weak self] _ in
            self?.deleteItem(lnkData)
        })
        alert.addAction(UIAlertAction(title: "button.cancel".localized(), style: .cancel) { [weak self] _ in
            self?.tableView.setEditing(false, animated: true)
        })
        present(alert, animated: true)
    }

    private func deleteItem(_ lnkData: LNKData) {
        let uid = Auth.auth().currentUser!.uid
        DBManager.shared.deleteIndividualData(userID: uid, lnkData: lnkData) { [weak self] deleted in
            guard deleted else { return }
            if lnkData.typeData == PasswordRecord.typeKey {
                AutoFillSync.refresh()
            }
            ImageThumbnails.remove(nameData: lnkData.nameData, userID: uid)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.lnkDatas.removeAll { $0.nameData == lnkData.nameData }
                self.applyFilter()
                // In the album the photo just disappears, as in Photos
                if self.showsAlbum { return }

                let alert = UIAlertController(title: "alert.deleted.title".localized(), message: "alert.deleted.message".localized(), preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "button.ok".localized(), style: .default) { _ in
                    self.navigationController?.popToRootViewController(animated: true)
                })
                self.present(alert, animated: true)
            }
        }
    }
}

// MARK: - UICollectionViewDelegate & DataSource
extension OpenVaultController: UICollectionViewDelegate, UICollectionViewDataSource {

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        showsAlbum ? filteredDatas.count : 0
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ImageGridCell.identifier, for: indexPath) as! ImageGridCell
        if let uid = Auth.auth().currentUser?.uid {
            cell.configure(nameData: filteredDatas[indexPath.item].nameData, userID: uid)
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        openItem(filteredDatas[indexPath.item])
    }

    // Long press to delete; the list uses swipe
    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        guard let indexPath = indexPaths.first else { return nil }
        let lnkData = filteredDatas[indexPath.item]
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            UIMenu(title: lnkData.nameData, children: [
                UIAction(title: "button.delete".localized(), image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                    self?.confirmDelete(lnkData)
                }
            ])
        })
    }
}

// MARK: - UISearchResultsUpdating
extension OpenVaultController: UISearchResultsUpdating, UISearchControllerDelegate {

    func updateSearchResults(for searchController: UISearchController) {
        applyFilter()
    }
}
