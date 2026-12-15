#if STORE_EDITION
import MusicKit
import Combine
import UIKit

/// v1.6 商店版歌单页（Miller 2026-12-11 18:33：列表展示全
/// 搬过去）：Virelai 歌单页四形态——网格 / 列表（序号＋封面
/// ＋歌名歌手＋爱心＋＋）/ 拍立得 / 海报（整页大封面左右
/// 滑选歌）。排版按截图：顶部歌单名＋首数＋搜索＋视图图标
/// （菜单四形态、当前高亮），底部细进度条（StorePlayerDeck
/// 收起态，点按展开四款）。数据源 Apple Music 资料库
/// （preparePlayback 同通路），封面走 NativeCoverLoader
/// 商店版直连＋降档重试＋MP 兜底（与墙面同一通路）。
final class StorePlaylistPageViewController: UIViewController,
    UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UIGestureRecognizerDelegate {

    private let wallId: String
    private let pageTitle: String
    private let coverUrl: String?
    private var tracks: [FoliaTrack] = []
    private var albumNotes = SleeveNotes()
    private var songs: [Song] = []
    private var filtered: [Int] = []   // tracks 下标（搜索过滤）
    private var mode: Int {
        get { min(max(UserDefaults.standard.integer(
            forKey: "store.playlistViewMode16"), 0), 3) }
        set {
            UserDefaults.standard.set(newValue,
                forKey: "store.playlistViewMode16")
            if newValue < 3 {
                UserDefaults.standard.set(newValue,
                    forKey: "foliaPlaylistLayout91")
            }
        }
    }

    private let titleLabel = UILabel()
    private let countLabel = UILabel()
    private var collection: UICollectionView!
    private let searchBar = UISearchBar()
    private var searchVisible = false
    private let deck = StorePlayerDeckView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private let emptyLabel = UILabel()

    init(wallId: String, title: String, subtitle: String?,
         coverUrl: String?) {
        self.wallId = wallId
        self.pageTitle = title
        self.coverUrl = coverUrl
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        StoreLog.page("playlist", "enter")
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isBeingDismissed { StoreLog.page("playlist", "exit") }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        overrideUserInterfaceStyle = .dark
        let edge = EdgeBack101.install(on: self, page: "store-playlist16") { [weak self] in
            self?.dismiss(animated: true)
        }
        buildTopBar()
        buildCollection()
        if let pan = edge.pan { collection.panGestureRecognizer.require(toFail:pan) }
        trackObserver = PlaybackEngine.shared.$currentTrack.receive(on:DispatchQueue.main)
            .sink { [weak self] track in
                guard let self, self.mode == 1 else { return }
                for case let cell as StoreTrackCell16 in self.collection.visibleCells {
                    cell.highlightPlaying(track?.id)
                }
            }
        buildDeck()
        spinner.color = .white
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)
        emptyLabel.textColor = UIColor.white.withAlphaComponent(0.6)
        emptyLabel.font = .systemFont(ofSize: 15)
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 32),
            emptyLabel.trailingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -32),
        ])
        loadTracks()
    }

    override func viewWillTransition(to size: CGSize,
        with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { _ in
            self.collection.collectionViewLayout.invalidateLayout()
        })
    }

    // MARK: 顶行（歌单名＋首数＋搜索＋视图图标）

    private let likedThumbnail = UIImageView()

    @objc private func updateLikedThumbnail() {
        likedThumbnail.image = StoreLikedCover.image
    }

    private func buildTopBar() {
        titleLabel.text = pageTitle
        titleLabel.font = .systemFont(ofSize: 24, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.lineBreakMode = .byTruncatingTail
        countLabel.font = .systemFont(ofSize: 15)
        countLabel.textColor = UIColor.white.withAlphaComponent(0.55)
        let searchBtn = UIButton(type: .system)
        searchBtn.setImage(UIImage(systemName: "magnifyingglass",
            withConfiguration: UIImage.SymbolConfiguration(
                pointSize: 19, weight: .medium)), for: .normal)
        searchBtn.tintColor = .white
        searchBtn.accessibilityLabel = "搜索"
        searchBtn.addTarget(self, action: #selector(searchTapped),
                            for: .touchUpInside)
        let viewBtn = UIButton(type: .system)
        viewBtn.setImage(UIImage(systemName: "list.bullet",
            withConfiguration: UIImage.SymbolConfiguration(
                pointSize: 19, weight: .medium)), for: .normal)
        viewBtn.tintColor = .white
        viewBtn.accessibilityLabel = "视图切换"
        viewBtn.menu = viewMenu()
        viewBtn.showsMenuAsPrimaryAction = true
        let backBtn = UIButton(type: .system)
        backBtn.setImage(UIImage(systemName: "chevron.left",
            withConfiguration: UIImage.SymbolConfiguration(
                pointSize: 18, weight: .semibold)), for: .normal)
        backBtn.tintColor = .white
        backBtn.accessibilityLabel = "返回"
        backBtn.addTarget(self, action: #selector(backTapped),
                          for: .touchUpInside)
        for v in [backBtn, titleLabel, countLabel, searchBtn, viewBtn] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        searchBar.searchBarStyle = .minimal
        if wallId == "store_liked" {
            let change = UIButton(type:.system)
            change.setTitle("更换封面",for:.normal)
            change.setContentCompressionResistancePriority(.required, for: .horizontal)
            titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            likedThumbnail.translatesAutoresizingMaskIntoConstraints = false
            likedThumbnail.contentMode = .scaleAspectFill
            likedThumbnail.clipsToBounds = true
            likedThumbnail.layer.cornerRadius = 8
            change.addSubview(likedThumbnail)
            change.contentHorizontalAlignment = .right
            updateLikedThumbnail()
            NotificationCenter.default.addObserver(self, selector: #selector(updateLikedThumbnail),
                name: StoreLikedCover.changed, object: nil)
            change.titleLabel?.font = .systemFont(ofSize:13,weight:.medium)
            change.tintColor = .white
            change.translatesAutoresizingMaskIntoConstraints = false
            change.addAction(UIAction { [weak self] _ in self?.chooseLikedCover() },for:.touchUpInside)
            view.addSubview(change)
            NSLayoutConstraint.activate([
                likedThumbnail.leadingAnchor.constraint(equalTo: change.leadingAnchor),
                likedThumbnail.centerYAnchor.constraint(equalTo: change.centerYAnchor),
                likedThumbnail.widthAnchor.constraint(equalToConstant: 30),
                likedThumbnail.heightAnchor.constraint(equalToConstant: 30),
                change.widthAnchor.constraint(equalToConstant: 92),
                change.trailingAnchor.constraint(equalTo:searchBtn.leadingAnchor,constant:-4),
                change.heightAnchor.constraint(equalToConstant:44),
                change.centerYAnchor.constraint(equalTo:backBtn.centerYAnchor),
                countLabel.trailingAnchor.constraint(lessThanOrEqualTo:change.leadingAnchor,constant:-4)
            ])
        }
        searchBar.placeholder = "搜索这张歌单"
        searchBar.delegate = self
        searchBar.isHidden = true
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchBar)
        NSLayoutConstraint.activate([
            backBtn.leadingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            backBtn.topAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            backBtn.widthAnchor.constraint(equalToConstant: 36),
            backBtn.heightAnchor.constraint(equalToConstant: 36),
            titleLabel.leadingAnchor.constraint(
                equalTo: backBtn.trailingAnchor, constant: 2),
            titleLabel.centerYAnchor.constraint(equalTo: backBtn.centerYAnchor),
            countLabel.leadingAnchor.constraint(
                equalTo: titleLabel.trailingAnchor, constant: 10),
            countLabel.centerYAnchor.constraint(equalTo: backBtn.centerYAnchor),
            searchBtn.trailingAnchor.constraint(
                equalTo: viewBtn.leadingAnchor, constant: -6),
            searchBtn.centerYAnchor.constraint(equalTo: backBtn.centerYAnchor),
            searchBtn.widthAnchor.constraint(equalToConstant: 40),
            searchBtn.heightAnchor.constraint(equalToConstant: 40),
            viewBtn.trailingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -14),
            viewBtn.centerYAnchor.constraint(equalTo: backBtn.centerYAnchor),
            viewBtn.widthAnchor.constraint(equalToConstant: 40),
            viewBtn.heightAnchor.constraint(equalToConstant: 40),
            titleLabel.trailingAnchor.constraint(
                lessThanOrEqualTo: searchBtn.leadingAnchor, constant: -8),
            searchBar.leadingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            searchBar.trailingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -8),
            searchBar.topAnchor.constraint(
                equalTo: backBtn.bottomAnchor, constant: 4),
            searchBar.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    private func viewMenu() -> UIMenu {
        let names = ["网格", "列表", "拍立得", "海报"]
        let icons = ["square.grid.2x2", "list.bullet",
                     "photo.on.rectangle", "photo"]
        var actions = names.enumerated().map { i, name in
            UIAction(title: name,
                     image: UIImage(systemName: icons[i]),
                     state: i == mode ? .on : .off) { [weak self] _ in
                self?.switchMode(i)
            }
        }
        if wallId == "store_liked" {
            actions.append(UIAction(title: "自定义封面", image: UIImage(systemName: "photo")) { [weak self] _ in
                self?.chooseLikedCover()
            })
        }
        return UIMenu(children: actions)
    }

    private func switchMode(_ i: Int) {
        guard i != mode else { return }
        collapseRows()
        mode = i
        Breadcrumbs.log("store.playlist16 mode=\(i)")
        UIView.transition(with: collection, duration: 0.35,
                          options: [.transitionCrossDissolve,
                                    .allowUserInteraction]) {
            self.applyLayout()
            self.collection.reloadData()
            self.collection.layoutIfNeeded()
        }
        // 菜单选中态刷新
        if let btn = view.subviews.compactMap({ $0 as? UIButton })
            .first(where: { $0.accessibilityLabel == "视图切换" }) {
            btn.menu = viewMenu()
        }
    }

    @objc private func backTapped() { dismiss(animated: true) }

    @objc private func searchTapped() {
        searchVisible.toggle()
        searchBar.isHidden = !searchVisible
        if searchVisible {
            searchBar.becomeFirstResponder()
        } else {
            searchBar.text = nil
            searchBar.resignFirstResponder()
            applyFilter("")
        }
        view.layoutIfNeeded()
    }

    // MARK: 数据

    private func loadTracks() {
        // v1.9 本地集合（搜索本地专辑/本地歌单）：曲目直读
        // 注册表，不走 MusicKit 取曲。
        if let local = StoreSearch19.localCollections[wallId] {
            tracks = local
            songs = []
            filtered = Array(tracks.indices)
            countLabel.text = "\(tracks.count) 首"
            collection.reloadData()
            Breadcrumbs.log("store.playlist16 local loaded "
                + "wallId=\(wallId) n=\(tracks.count)")
            return
        }
        if wallId == "store_liked",
           (UserDefaults.standard.stringArray(forKey: "folia.likedTrackIds") ?? []).isEmpty {
            countLabel.text = "0 首"
            emptyLabel.text = "还没有喜欢的音乐"
            emptyLabel.isHidden = false
            return
        }
        spinner.startAnimating()
        Task { [weak self] in
            guard let self else { return }
            let prepared = await AppleMusicService.shared
                .preparePlayback(wallId: wallId)
            await MainActor.run {
                self.spinner.stopAnimating()
                if let prepared, !prepared.tracks.isEmpty {
                    self.tracks = prepared.tracks
                    self.songs = prepared.songs
                    self.albumNotes = prepared.notes
                    self.filtered = Array(self.tracks.indices)
                    self.countLabel.text = "\(self.tracks.count) 首" + (prepared.notes.fallback ? " · 仅现有曲目" : "")
                    self.collection.reloadData()
                    Breadcrumbs.log("store.playlist16 loaded n=\(self.tracks.count) mode=\(self.mode)")
                } else {
                    self.countLabel.text = "0 首"
                    self.emptyLabel.text = AppleMusicService.shared.catalogPlayable
                        ? "没能取到这张卡的曲目，稍后再试。"
                        : "需要有效的 Apple Music 订阅才能读取曲目。"
                    self.emptyLabel.isHidden = false
                }
            }
        }
    }

    private func applyFilter(_ text: String) {
        expandedRows = 0..<0
        let q = text.trimmingCharacters(in: .whitespaces)
        filtered = tracks.indices.filter { i in
            q.isEmpty
                || tracks[i].title.localizedCaseInsensitiveContains(q)
                || tracks[i].artist.localizedCaseInsensitiveContains(q)
        }
        collection.reloadData()
    }

    private func play(at trackIndex: Int,
                      coverImage: UIImage? = nil,
                      sourceRect: CGRect? = nil) {
        guard tracks.indices.contains(trackIndex) else { return }
        Breadcrumbs.log("store.playlist16 play at=\(trackIndex)")
        if songs.isEmpty {
            QueueManager.shared.setQueue(
                tracks, startingAt: trackIndex, source: "search19-local")
        } else {
            AppleMusicBridge.shared.playCollection(
                wallId: wallId, tracks: tracks, songs: songs,
                startingAt: trackIndex)
        }
        // v1.10 黑胶手撕仪式（Miller 令，样板 v3 五段移植）：
        // 先起播＋展开播放台，再呈现拆封→抽片→划入落针；
        // 膜只撕一次，按曲目 id 持久化已拆封。
        deck.setExpanded(true)
        view.layoutIfNeeded()
        let track = tracks[trackIndex]
        let key = "store.vinyl.unsealed.\(track.id)"
        StoreVinylTearView.present(
            coverImage: coverImage, title: track.title,
            alreadyUnsealed: UserDefaults.standard.bool(forKey: key),
            in: view, dockRect: deck.frame,
            sourceRect: sourceRect) { [weak self] in
            UserDefaults.standard.set(true, forKey: key)
            self?.deck.setExpanded(true)
            Breadcrumbs.log("store.deck.show source=playlist-tear-done")
        }
    }

    // MARK: 集合与四形态布局

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell,
                        forItemAt indexPath: IndexPath) {
        guard expandedRows.contains(indexPath.item), !UIAccessibility.isReduceMotionEnabled else { return }
        var fold = CATransform3DIdentity
        fold.m34 = -1 / 550
        cell.layer.transform = CATransform3DRotate(fold,-82 * .pi/180,1,0,0)
        UIView.animate(withDuration:0.38,delay:0,usingSpringWithDamping:0.88,initialSpringVelocity:0,
                       options:[.beginFromCurrentState,.allowUserInteraction]) {
            cell.layer.transform = CATransform3DIdentity
        }
    }

    private var trackObserver: AnyCancellable?
    private var expandedRows: Range<Int> = 0..<0
    private func collapseRows() {
        filtered.removeSubrange(expandedRows)
        expandedRows = 0..<0
    }

    @objc private func held(_ g: UILongPressGestureRecognizer) {
        if g.state == .cancelled || g.state == .failed { Breadcrumbs.log("v4.album.cancel") }
        guard g.state == .began,
              let path = collection.indexPathForItem(at: g.location(in: collection)),
              let cell = collection.cellForItem(at: path), !expandedRows.contains(path.item) else { return }
        let image = (cell as? StoreTrackCell16)?.coverImage ?? (cell as? StorePosterCell16)?.coverImage
        Breadcrumbs.log("v4.album.begin mode=\(mode)")
        let selected = filtered[path.item]
        let t = tracks[selected]
        let ids = tracks.indices.filter {
            wallId.hasPrefix("am_album_") || wallId.hasPrefix("local_album_") || $0 == selected ||
                (!t.album.isEmpty && tracks[$0].album == t.album && tracks[$0].artist == t.artist)
        }
        let heldCover = (cell as? StoreTrackCell16)?.containsCover(g.location(in: cell)) == true
        if mode == 1 && !heldCover {
            let closing = !expandedRows.isEmpty
            let first = path.item + 1
            let rows = closing ? expandedRows : (first..<(first+ids.count))
            let paths = rows.map { IndexPath(item:$0,section:0) }
            collection.performBatchUpdates {
                if closing {
                    self.collapseRows()
                    self.collection.deleteItems(at:paths)
                } else {
                    self.expandedRows = rows
                    self.filtered.insert(contentsOf:ids,at:first)
                    self.collection.insertItems(at:paths)
                }
            } completion: { [weak self] _ in
                guard let self, !closing, self.expandedRows == rows else { return }
                self.collection.scrollToItem(at:path,at:.top,animated:!UIAccessibility.isReduceMotionEnabled)
            }
        } else {
            let rect = (cell as? StoreTrackCell16)?.sleeveOrigin ?? (cell as? StorePosterCell16)?.sleeveOrigin
            showAlbum(selected, image:image, vinyl:true, origin:rect)
        }
        Breadcrumbs.log("v4.album.end")
    }

    private func showAlbum(_ selected: Int, image: UIImage?, vinyl: Bool, origin: CGRect? = nil) {
        guard presentedViewController == nil else { return }
        let book = StoreSleeve(image:image, vinyl:vinyl)
        book.origin = origin
        var keys = Set<[String]>()
        let whole = wallId.hasPrefix("am_album_") || wallId.hasPrefix("local_album_")
        let indices = tracks.indices.filter { i in
            let t = tracks[i]
            return whole ? i == selected : keys.insert(t.album.isEmpty ? [t.id] : [t.album,t.artist]).inserted
        }
        let current = indices.firstIndex { i in
            i == selected || (!tracks[i].album.isEmpty && tracks[i].album == tracks[selected].album && tracks[i].artist == tracks[selected].artist)
        }
        book.configureShelf(indices.map { (tracks[$0].album.isEmpty ? tracks[$0].title : tracks[$0].album, tracks[$0].artworkURL) },current:current) { [weak self, weak book] i in
            guard let book else { return }
            self?.loadAlbum(indices[i], into:book)
        }
        present(book,animated:!vinyl)
        loadAlbum(selected, into:book)
    }

    private func loadAlbum(_ selected: Int, into book: StoreSleeve) {
        let revision = book.revision
        let t = tracks[selected]
        if let url = t.artworkURL { book.requestCover(url) }
        let whole = wallId.hasPrefix("am_album_") || wallId.hasPrefix("local_album_")
        let ids = tracks.indices.filter {
            whole || $0 == selected || (!t.album.isEmpty && tracks[$0].album == t.album && tracks[$0].artist == t.artist)
        }
        let rows = ids.map { tracks[$0] }
        let available = songs.isEmpty ? [] : ids.map { songs[$0] }
        Task { @MainActor [weak self,weak book] in
            guard let self else { return }
            var notes = self.albumNotes
            var list = rows
            var queue = available
            if !whole && !available.isEmpty {
                if let album = await AppleMusicService.shared.catalogAlbum(title:t.album,artist:t.artist,knownTitles:rows.map(\.title)) {
                    notes = album.notes
                    list = album.tracks
                    queue = album.songs
                } else { notes.fallback = true }
            }
            guard let book, book.revision == revision else { return }
            book.populate(list,notes:notes) { [weak self,list,queue] row in
                guard let self else { return }
                if queue.isEmpty {
                    QueueManager.shared.setQueue(list,startingAt:row,source:"search19-local")
                } else {
                    AppleMusicBridge.shared.playCollection(wallId:self.wallId,tracks:list,songs:queue,startingAt:row)
                }
            }
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var target = touch.view
        while let item = target, item !== collection {
            if item is UIControl { return false }
            target = item.superview
        }
        guard let path = collection.indexPathForItem(at:touch.location(in:collection)),
              let cell = collection.cellForItem(at:path), !expandedRows.contains(path.item) else { return false }
        let point = touch.location(in:cell)
        return (cell as? StoreTrackCell16)?.containsCover(point) == true ||
            (cell as? StorePosterCell16)?.containsCover(point) == true ||
            (mode == 1 && gestureRecognizer is UILongPressGestureRecognizer)
    }

    @objc private func coverTapped(_ gesture: UITapGestureRecognizer) {
        guard let path = collection.indexPathForItem(at:gesture.location(in:collection)),
              let cell = collection.cellForItem(at:path) else { return }
        showAlbum(filtered[path.item],image:(cell as? StoreTrackCell16)?.coverImage ?? (cell as? StorePosterCell16)?.coverImage,vinyl:false)
    }

    private func buildCollection() {
        let layout = UICollectionViewFlowLayout()
        collection = UICollectionView(frame: .zero,
                                      collectionViewLayout: layout)
        collection.backgroundColor = .clear
        let hold = UILongPressGestureRecognizer(target:self,action:#selector(held))
        hold.minimumPressDuration = 0.46
        hold.allowableMovement = 6
        hold.delegate = self
        collection.addGestureRecognizer(hold)
        let tap = UITapGestureRecognizer(target:self,action:#selector(coverTapped))
        tap.require(toFail:hold)
        tap.delegate = self
        collection.addGestureRecognizer(tap)
        collection.register(UICollectionViewCell.self,forCellWithReuseIdentifier:"albumRow")
        collection.dataSource = self
        collection.delegate = self
        collection.register(StoreTrackCell16.self,
                            forCellWithReuseIdentifier: "track16")
        collection.register(StorePosterCell16.self,
                            forCellWithReuseIdentifier: "poster16")
        collection.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collection)
        NSLayoutConstraint.activate([
            collection.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            collection.topAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 58),
            collection.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])
        applyLayout()
    }

    private func applyLayout() {
        collection.backgroundColor = mode == 1 ? UIColor(white:0.095,alpha:1) : .clear
        let layout = UICollectionViewFlowLayout()
        switch mode {
        case 0: // 网格
            layout.scrollDirection = .vertical
            layout.minimumInteritemSpacing = 12
            layout.minimumLineSpacing = 16
            layout.sectionInset = UIEdgeInsets(
                top: 12, left: 16, bottom: 120, right: 16)
            collection.isPagingEnabled = false
        case 1: // 列表
            layout.scrollDirection = .vertical
            layout.minimumLineSpacing = 7
            layout.sectionInset = UIEdgeInsets(
                top: 8, left: 16, bottom: 120, right: 16)
            collection.isPagingEnabled = false
        case 2: // 拍立得
            layout.scrollDirection = .vertical
            layout.minimumInteritemSpacing = 14
            layout.minimumLineSpacing = 18
            layout.sectionInset = UIEdgeInsets(
                top: 12, left: 16, bottom: 120, right: 16)
            collection.isPagingEnabled = false
        default: // 海报：整页横滑
            layout.scrollDirection = .horizontal
            layout.minimumLineSpacing = 0
            layout.sectionInset = .zero
            collection.isPagingEnabled = true
        }
        collection.setCollectionViewLayout(layout, animated: false)
        collection.showsVerticalScrollIndicator = mode != 3
        collection.showsHorizontalScrollIndicator = false
    }

    private func buildDeck() {
        view.addSubview(deck)
        NSLayoutConstraint.activate([
            deck.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            deck.bottomAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -2),
        ])
    }

    func collectionView(_ cv: UICollectionView,
                        numberOfItemsInSection section: Int) -> Int {
        filtered.count
    }

    func collectionView(_ cv: UICollectionView,
                        cellForItemAt indexPath: IndexPath)
        -> UICollectionViewCell {
        let trackIndex = filtered[indexPath.item]
        let track = tracks[trackIndex]
        if expandedRows.contains(indexPath.item) {
            let cell = cv.dequeueReusableCell(withReuseIdentifier:"albumRow",for:indexPath)
            var config = UIListContentConfiguration.cell()
            let n = indexPath.item-expandedRows.lowerBound+1
            config.text = String(format:"%02d   ",n)+track.title
            config.textProperties.color = .white
            config.image = UIImage(systemName:"play.fill")
            config.imageProperties.tintColor = .white
            if n == 1 { config.secondaryText = track.album+" · "+track.artist }
            cell.contentConfiguration = config
            return cell
        }
        if mode == 3 {
            let cell = cv.dequeueReusableCell(
                withReuseIdentifier: "poster16",
                for: indexPath) as! StorePosterCell16
            cell.configure(track: track)
            cell.onDesign = { [weak self,weak cell] in
                guard let self, let image = cell?.coverImage else { return }
                let whole = self.wallId.hasPrefix("am_album_") || self.wallId.hasPrefix("local_album_")
                let rows = self.tracks.filter {
                    whole || $0.id == track.id || (!track.album.isEmpty && $0.album == track.album && $0.artist == track.artist)
                }
                let studio = StorePrint(track:track,image:image,tracks:rows,notes:self.albumNotes)
                Task { @MainActor [weak studio] in
                    if let url = track.artworkURL,
                       let art = await NativeCoverLoader.shared.image(for:url.absoluteString,tier:1200) {
                        studio?.updateArt(art)
                    }
                    guard !self.songs.isEmpty && !whole, studio != nil else { return }
                    if let album = await AppleMusicService.shared.catalogAlbum(title:track.album,artist:track.artist,knownTitles:rows.map(\.title)) {
                        studio?.updateAlbum(album.tracks,notes:album.notes)
                        if let url = album.tracks.first?.artworkURL,
                           let cover = await NativeCoverLoader.shared.image(for:url.absoluteString,tier:1200) {
                            studio?.updateArt(cover)
                        }
                    } else {
                        var fallback = SleeveNotes()
                        fallback.fallback = true
                        studio?.updateAlbum(rows,notes:fallback)
                    }
                }
                self.present(studio,animated:true)
            }
            return cell
        }
        let cell = cv.dequeueReusableCell(
            withReuseIdentifier: "track16",
            for: indexPath) as! StoreTrackCell16
        cell.configure(track: track, index: trackIndex, mode: mode)
        cell.onPlay = { [weak self, weak cell] in
            guard let self, let cell else { return }
            self.play(at: trackIndex, coverImage: cell.coverImage,
                      sourceRect: cell.convert(cell.bounds, to: self.view))
        }
        return cell
    }

    func collectionView(_ cv: UICollectionView,
                        didSelectItemAt indexPath: IndexPath) {
        if mode == 1 && !expandedRows.isEmpty && !expandedRows.contains(indexPath.item) {
            let paths = expandedRows.map { IndexPath(item:$0,section:0) }
            collapseRows()
            cv.deleteItems(at:paths)
            return
        }
        let cell = cv.cellForItem(at: indexPath)
        let image = (cell as? StoreTrackCell16)?.coverImage
            ?? (cell as? StorePosterCell16)?.coverImage
        play(at: filtered[indexPath.item], coverImage: image,
             sourceRect: cell.map { $0.convert($0.bounds, to: view) })
    }

    func collectionView(_ cv: UICollectionView,
                        layout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let w = cv.bounds.width
        switch mode {
        case 0:
            let side = (w - 32 - 24) / 3
            return CGSize(width: side, height: side + 42)
        case 1:
            return CGSize(width: w - 32, height: expandedRows.contains(indexPath.item) ? 56 : 70)
        case 2:
            let side = (w - 32 - 14) / 2
            return CGSize(width: side, height: side + 64)
        default:
            return CGSize(width: w, height: cv.bounds.height)
        }
    }
}

extension StorePlaylistPageViewController: UISearchBarDelegate {
    func searchBar(_ searchBar: UISearchBar, textDidChange text: String) {
        applyFilter(text)
    }
    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
    }
}

/// 封面图加载（与墙面同通路：直连＋降档重试＋MP 兜底）。
private final class StoreArtworkView: UIImageView {
    var request = UUID()
}

private func storeLoadCover16(into imageView: StoreArtworkView,
                              track: FoliaTrack, tier: Int = 512) {
    let token = UUID()
    imageView.request = token
    imageView.image = NativeCoverLoader.shared.placeholderImage(for:track.id)
    imageView.backgroundColor = UIColor(white: 0.16, alpha: 1)
    guard let raw = track.artworkURL?.absoluteString,
          let urlString = NativeCoverLoader.shared
            .proxiedURLString(raw, tier: tier) else {
        if let mp = StoreMediaCover.image(songTitle: track.title,
                                          artist: track.artist) {
            imageView.image = mp
        }
        return
    }
    if let cached = NativeCoverLoader.shared.cachedImage(for: urlString,tier:tier) {
        imageView.image = cached
        return
    }
    imageView.image = NativeCoverLoader.shared.placeholderImage(for: raw)
    Task { [weak imageView] in
        let image = await NativeCoverLoader.shared
            .image(for: urlString, tier: tier)
        await MainActor.run {
            guard let imageView, imageView.request == token else { return }
            if let image {
                imageView.image = image
            } else if let mp = StoreMediaCover.image(
                songTitle: track.title, artist: track.artist) {
                imageView.image = mp
            }
        }
    }
}

/// 网格/列表/拍立得共用 cell（mode 切排版）。
final class StoreTrackCell16: UICollectionViewCell {
    override var isHighlighted: Bool {
        didSet {
            let scale: CGFloat = isHighlighted && !UIAccessibility.isReduceMotionEnabled ? 0.945 : 1
            UIView.animate(withDuration:0.32,delay:0,usingSpringWithDamping:0.87,initialSpringVelocity:0,
                           options:[.allowUserInteraction,.beginFromCurrentState]) {
                self.cover.transform = CGAffineTransform(scaleX:scale,y:scale)
            }
        }
    }
    var sleeveOrigin: CGRect { cover.convert(cover.bounds,to:nil) }
    var onPlay: (() -> Void)?
    private let spine = CAGradientLayer()
    private let indexLabel = UILabel()
    private let cover = StoreArtworkView()
    var coverImage: UIImage? { cover.image }
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let heartButton = UIButton(type: .system)
    private let plusButton = UIButton(type: .system)
    private var trackId: String?
    private var mode = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        spine.colors = [0.34,0.06,-0.13,-0.33,0.2,-0.6].map {
            UIColor(white:$0 < 0 ? 0 : 1,alpha:CGFloat(abs($0))).cgColor
        }
        spine.locations = [0,0.08,0.48,0.91,0.94,1]
        spine.cornerRadius = 5
        contentView.layer.insertSublayer(spine,at:0)
        indexLabel.font = .monospacedDigitSystemFont(ofSize:13,weight:.regular)
        indexLabel.adjustsFontSizeToFitWidth = true
        indexLabel.layer.borderColor = UIColor.white.withAlphaComponent(0.5).cgColor
        indexLabel.layer.borderWidth = 1
        indexLabel.layer.cornerRadius = 16
        indexLabel.clipsToBounds = true
        indexLabel.textColor = UIColor.white.withAlphaComponent(0.45)
        indexLabel.textAlignment = .center
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        titleLabel.font = .systemFont(ofSize: 17, weight: .medium)
        titleLabel.textColor = .white
        titleLabel.lineBreakMode = .byTruncatingTail
        artistLabel.font = .systemFont(ofSize: 14)
        artistLabel.textColor = UIColor.white.withAlphaComponent(0.55)
        artistLabel.lineBreakMode = .byTruncatingTail
        heartButton.tintColor = .white
        heartButton.addTarget(self, action: #selector(heartTapped),
                              for: .touchUpInside)
        plusButton.setImage(UIImage(systemName: "plus",
            withConfiguration: UIImage.SymbolConfiguration(
                pointSize: 16, weight: .medium)), for: .normal)
        plusButton.tintColor = .white
        plusButton.accessibilityLabel = "加入队列"
        plusButton.addTarget(self, action: #selector(plusTapped),
                             for: .touchUpInside)
        for v in [indexLabel, cover, titleLabel, artistLabel,
                  heartButton, plusButton] {
            contentView.addSubview(v)
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func configure(track: FoliaTrack, index: Int, mode: Int) {
        self.mode = mode
        trackId = track.id
        spine.isHidden = mode != 1
        let seed = track.album.isEmpty ? track.title : track.album
        let hue = seed.utf8.reduce(0) { ($0*31+Int($1))%360 }
        spine.backgroundColor = UIColor(hue:CGFloat(hue)/360,saturation:0.36,brightness:0.43,alpha:1).cgColor
        highlightPlaying(PlaybackEngine.shared.currentTrack?.id)
        indexLabel.text = String(format: "%02d", index + 1)
        titleLabel.text = track.title
        artistLabel.text = track.artist
        refreshHeart()
        storeLoadCover16(into: cover, track: track)
        setNeedsLayout()
    }

    func containsCover(_ point: CGPoint) -> Bool {
        cover.convert(cover.bounds, to: self).contains(point)
    }

    func highlightPlaying(_ id: String?) {
        let active = id != nil && id == trackId
        indexLabel.textColor = active ? .black : .white
        indexLabel.backgroundColor = active ? .white : .clear
    }

    private func refreshHeart() {
        let liked = trackId.map { LikesStore.shared.isLiked($0) } ?? false
        heartButton.setImage(UIImage(
            systemName: liked ? "heart.fill" : "heart",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 15)),
            for: .normal)
        heartButton.tintColor = liked
            ? UIColor(red: 1, green: 0x59 / 255, blue: 0x73 / 255, alpha: 1)
            : .white
        heartButton.accessibilityLabel = liked ? "取消喜欢" : "喜欢"
    }

    @objc private func heartTapped() {
        guard let trackId else { return }
        _ = LikesStore.shared.toggle(trackId)
        refreshHeart()
    }

    @objc private func plusTapped() {
        // ＋＝从这首起播并入队（与点行同路，队列即本歌单）。
        onPlay?()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = contentView.bounds
        switch mode {
        case 1: // 列表：序号＋封面＋歌名歌手＋爱心＋＋
            indexLabel.isHidden = false
            heartButton.isHidden = false
            plusButton.isHidden = false
            contentView.backgroundColor = .clear
            contentView.layer.cornerRadius = 5
            spine.frame = b
            cover.layer.cornerRadius = 1
            cover.frame = CGRect(x:7,y:6,width:58,height:58)
            indexLabel.frame = CGRect(x:b.width-42,y:19,width:32,height:32)
            heartButton.frame = CGRect(x:b.width-134,y:13,width:44,height:44)
            plusButton.frame = CGRect(x:b.width-90,y:13,width:44,height:44)
            titleLabel.frame = CGRect(x:78,y:12,width:max(1,b.width-212),height:24)
            artistLabel.frame = CGRect(x:78,y:39,width:max(1,b.width-212),height:18)
            titleLabel.font = .systemFont(ofSize:17,weight:.semibold)
            artistLabel.font = .systemFont(ofSize:13)
        case 2: // 拍立得：白框＋下方歌名歌手
            indexLabel.isHidden = true
            heartButton.isHidden = true
            plusButton.isHidden = true
            contentView.backgroundColor = .white
            contentView.layer.cornerRadius = 6
            cover.layer.cornerRadius = 2
            cover.frame = CGRect(x: 10, y: 10, width: b.width - 20,
                                 height: b.width - 20)
            titleLabel.frame = CGRect(x: 12, y: b.width - 2,
                                      width: b.width - 24, height: 22)
            artistLabel.frame = CGRect(x: 12, y: b.width + 20,
                                       width: b.width - 24, height: 18)
            titleLabel.textColor = UIColor(white: 0.12, alpha: 1)
            artistLabel.textColor = UIColor(white: 0.45, alpha: 1)
            titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
            artistLabel.font = .systemFont(ofSize: 12.5)
            return
        default: // 网格
            indexLabel.isHidden = true
            heartButton.isHidden = true
            plusButton.isHidden = true
            contentView.backgroundColor = .clear
            cover.layer.cornerRadius = 10
            cover.frame = CGRect(x: 0, y: 0, width: b.width, height: b.width)
            titleLabel.frame = CGRect(x: 2, y: b.width + 6,
                                      width: b.width - 4, height: 20)
            artistLabel.frame = CGRect(x: 2, y: b.width + 26,
                                       width: b.width - 4, height: 16)
            titleLabel.font = .systemFont(ofSize: 14, weight: .medium)
            artistLabel.font = .systemFont(ofSize: 12)
        }
        titleLabel.textColor = .white
        artistLabel.textColor = UIColor.white.withAlphaComponent(0.55)
    }
}

/// 海报形态 cell：整页大封面＋歌名歌手（左右滑选歌，点按起播）。
final class StorePosterCell16: UICollectionViewCell {
    override var isHighlighted: Bool {
        didSet {
            let scale: CGFloat = isHighlighted && !UIAccessibility.isReduceMotionEnabled ? 0.945 : 1
            UIView.animate(withDuration:0.32,delay:0,usingSpringWithDamping:0.87,initialSpringVelocity:0,
                           options:[.allowUserInteraction,.beginFromCurrentState]) {
                self.cover.transform = CGAffineTransform(scaleX:scale,y:scale)
            }
        }
    }
    var sleeveOrigin: CGRect { cover.convert(cover.bounds,to:nil) }
    func containsCover(_ point: CGPoint) -> Bool { cover.convert(cover.bounds,to:self).contains(point) }
    var onDesign: (() -> Void)?
    private let design = UIButton(type:.system)
    private let cover = StoreArtworkView()
    var coverImage: UIImage? { cover.image }
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        design.setImage(UIImage(systemName:"photo.artframe"),for:.normal)
        design.tintColor = .white
        design.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        design.layer.cornerRadius = 23
        design.accessibilityLabel = "海报样式"
        design.addAction(UIAction { [weak self] _ in self?.onDesign?() },for:.touchUpInside)
        cover.layer.cornerRadius = 12
        titleLabel.font = .systemFont(ofSize: 30, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 2
        artistLabel.font = .systemFont(ofSize: 17)
        artistLabel.textColor = UIColor.white.withAlphaComponent(0.6)
        for v in [cover, titleLabel, artistLabel, design] {
            contentView.addSubview(v)
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func configure(track: FoliaTrack) {
        titleLabel.text = track.title
        artistLabel.text = track.artist
        storeLoadCover16(into: cover, track: track, tier: 1200)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = contentView.bounds
        let wide = b.width > b.height
        let side = max(1,min(b.width-56,b.height-(wide ? 32 : 216)))
        cover.frame = CGRect(x:wide ? 24 : (b.width-side)/2,y:16,width:side,height:side)
        let x = wide ? cover.frame.maxX+20 : 28
        let y = wide ? max(0,b.midY-72) : cover.frame.maxY+12
        titleLabel.frame = CGRect(x:x,y:y,width:b.width-x-20,height:74)
        artistLabel.frame = CGRect(x:x,y:y+76,width:b.width-x-20,height:24)
        design.frame = CGRect(x:12,y:12,width:46,height:46)
    }
}
#endif
