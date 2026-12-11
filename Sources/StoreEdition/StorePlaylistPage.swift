#if STORE_EDITION
import MusicKit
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
    UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {

    private let wallId: String
    private let pageTitle: String
    private let coverUrl: String?
    private var tracks: [FoliaTrack] = []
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
        EdgeBack101.install(on: self, page: "store-playlist16") { [weak self] in
            self?.dismiss(animated: true)
        }
        buildTopBar()
        buildCollection()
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
                equalTo: view.leadingAnchor, constant: 32),
            emptyLabel.trailingAnchor.constraint(
                equalTo: view.trailingAnchor, constant: -32),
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
        searchBar.placeholder = "搜索这张歌单"
        searchBar.delegate = self
        searchBar.isHidden = true
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchBar)
        NSLayoutConstraint.activate([
            backBtn.leadingAnchor.constraint(
                equalTo: view.leadingAnchor, constant: 8),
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
                equalTo: view.trailingAnchor, constant: -14),
            viewBtn.centerYAnchor.constraint(equalTo: backBtn.centerYAnchor),
            viewBtn.widthAnchor.constraint(equalToConstant: 40),
            viewBtn.heightAnchor.constraint(equalToConstant: 40),
            titleLabel.trailingAnchor.constraint(
                lessThanOrEqualTo: searchBtn.leadingAnchor, constant: -8),
            searchBar.leadingAnchor.constraint(
                equalTo: view.leadingAnchor, constant: 8),
            searchBar.trailingAnchor.constraint(
                equalTo: view.trailingAnchor, constant: -8),
            searchBar.topAnchor.constraint(
                equalTo: backBtn.bottomAnchor, constant: 4),
            searchBar.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    private func viewMenu() -> UIMenu {
        let names = ["网格", "列表", "拍立得", "海报"]
        let icons = ["square.grid.2x2", "list.bullet",
                     "photo.on.rectangle", "photo"]
        return UIMenu(children: names.enumerated().map { i, name in
            UIAction(title: name,
                     image: UIImage(systemName: icons[i]),
                     state: i == mode ? .on : .off) { [weak self] _ in
                self?.switchMode(i)
            }
        })
    }

    private func switchMode(_ i: Int) {
        guard i != mode else { return }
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
                    self.filtered = Array(self.tracks.indices)
                    self.countLabel.text = "\(self.tracks.count) 首"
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

    private func buildCollection() {
        let layout = UICollectionViewFlowLayout()
        collection = UICollectionView(frame: .zero,
                                      collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.dataSource = self
        collection.delegate = self
        collection.register(StoreTrackCell16.self,
                            forCellWithReuseIdentifier: "track16")
        collection.register(StorePosterCell16.self,
                            forCellWithReuseIdentifier: "poster16")
        collection.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collection)
        NSLayoutConstraint.activate([
            collection.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collection.topAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 58),
            collection.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        applyLayout()
    }

    private func applyLayout() {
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
            layout.minimumLineSpacing = 4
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
                equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -6),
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
        if mode == 3 {
            let cell = cv.dequeueReusableCell(
                withReuseIdentifier: "poster16",
                for: indexPath) as! StorePosterCell16
            cell.configure(track: track)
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
            return CGSize(width: w - 32, height: 76)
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
private func storeLoadCover16(into imageView: UIImageView,
                              track: FoliaTrack) {
    imageView.image = nil
    imageView.backgroundColor = UIColor(white: 0.16, alpha: 1)
    guard let raw = track.artworkURL?.absoluteString,
          let urlString = NativeCoverLoader.shared
            .proxiedURLString(raw, tier: 512) else {
        if let mp = StoreMediaCover.image(songTitle: track.title,
                                          artist: track.artist) {
            imageView.image = mp
        }
        return
    }
    if let cached = NativeCoverLoader.shared.cachedImage(for: urlString) {
        imageView.image = cached
        return
    }
    imageView.image = NativeCoverLoader.shared.placeholderImage(for: raw)
    Task { [weak imageView] in
        let image = await NativeCoverLoader.shared
            .image(for: urlString, tier: 512)
        await MainActor.run {
            guard let imageView else { return }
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
    var onPlay: (() -> Void)?
    private let indexLabel = UILabel()
    private let cover = UIImageView()
    var coverImage: UIImage? { cover.image }
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let heartButton = UIButton(type: .system)
    private let plusButton = UIButton(type: .system)
    private var trackId: String?
    private var mode = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        indexLabel.font = .systemFont(ofSize: 15)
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
        indexLabel.text = String(format: "%02d", index + 1)
        titleLabel.text = track.title
        artistLabel.text = track.artist
        refreshHeart()
        storeLoadCover16(into: cover, track: track)
        setNeedsLayout()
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
            cover.layer.cornerRadius = 10
            indexLabel.frame = CGRect(x: 0, y: 0, width: 36, height: b.height)
            cover.frame = CGRect(x: 42, y: 6, width: 64, height: 64)
            heartButton.frame = CGRect(x: b.width - 84, y: (b.height - 36) / 2,
                                       width: 36, height: 36)
            plusButton.frame = CGRect(x: b.width - 42, y: (b.height - 36) / 2,
                                      width: 36, height: 36)
            titleLabel.frame = CGRect(x: 118, y: 14,
                                      width: b.width - 118 - 92, height: 24)
            artistLabel.frame = CGRect(x: 118, y: 40,
                                       width: b.width - 118 - 92, height: 20)
            titleLabel.font = .systemFont(ofSize: 17, weight: .medium)
            artistLabel.font = .systemFont(ofSize: 14)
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
    private let cover = UIImageView()
    var coverImage: UIImage? { cover.image }
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerRadius = 12
        titleLabel.font = .systemFont(ofSize: 30, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 2
        artistLabel.font = .systemFont(ofSize: 17)
        artistLabel.textColor = UIColor.white.withAlphaComponent(0.6)
        for v in [cover, titleLabel, artistLabel] {
            contentView.addSubview(v)
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func configure(track: FoliaTrack) {
        titleLabel.text = track.title
        artistLabel.text = track.artist
        storeLoadCover16(into: cover, track: track)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = contentView.bounds
        let landscape = b.width > b.height
        let side = landscape ? min(b.height - 140, b.width * 0.5)
                             : b.width - 56
        cover.frame = CGRect(x: (b.width - side) / 2, y: 24,
                             width: side, height: side)
        titleLabel.frame = CGRect(x: 28, y: 24 + side + 20,
                                  width: b.width - 56, height: 76)
        artistLabel.frame = CGRect(x: 28, y: 24 + side + 102,
                                   width: b.width - 56, height: 24)
    }
}
#endif
