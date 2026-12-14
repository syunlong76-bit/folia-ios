#if STORE_EDITION
import Foundation
import MusicKit
import UIKit

/// v1.9 搜索换源：Apple Music Catalog＋资料库＋本地三源。
/// 搜索页（SearchWorkspaceView）商店分支调用本服务取数，
/// 结果仍是 FoliaTrack / SearchCollection 既有形状，页面
/// 与点播语义不变。Apple Music 曲目点播须先把 Song 本体
/// 备进系统队列（AppleMusicBridge.handleLoad 按下标认
/// preparedSongs），故搜索时登记 Song 注册表，点播时按
/// 同源子队列组队起播；本地曲走 QueueManager 既有通路。
/// 全程桥日志落痕 store.search.*。
enum StoreSearch19 {

    private static let lock = NSLock()
    private static var songsByTrackId: [String: Song] = [:]
    /// 本地专辑/本地歌单集合：wallId -> 曲目（歌单页直读）。
    private(set) static var localCollections: [String: [FoliaTrack]] = [:]

    private static func register(_ song: Song) {
        lock.lock()
        songsByTrackId["am_\(song.id.rawValue)"] = song
        lock.unlock()
    }
    private static func registeredSong(trackId: String) -> Song? {
        lock.lock(); defer { lock.unlock() }
        return songsByTrackId[trackId]
    }

    static func foliaTrack(_ song: Song) -> FoliaTrack {
        FoliaTrack(
            id: "am_\(song.id.rawValue)",
            sourceType: .appleMusic,
            title: song.title,
            artist: song.artistName,
            album: song.albumTitle ?? "",
            duration: song.duration ?? 0,
            artworkURL: storeArtworkURL(song.artwork)
                ?? StoreMediaCover.fileURL(
                    image: StoreMediaCover.image(
                        songTitle: song.title, artist: song.artistName),
                    cacheKey: "song|" + song.title + "|" + song.artistName))
    }

    private static func matches(_ term: String, _ fields: [String]) -> Bool {
        fields.contains { $0.localizedCaseInsensitiveContains(term) }
    }

    // MARK: 单曲三源

    static func searchSongs(term: String) async -> [FoliaTrack] {
        // 本地：导入曲库按标题/歌手/专辑过滤。
        let local = LocalLibrary62.shared.tracks.filter {
            matches(term, [$0.title, $0.artist, $0.album])
        }
        // 授权未决时先请授权（Catalog 与资料库都依赖它；
        // v1.9 真机搜回音哥只出资料库 3 条，Catalog 静默
        // 失败无声，v1.10 全程落痕定位）。
        if MusicAuthorization.currentStatus == .notDetermined {
            _ = await MusicAuthorization.request()
        }
        let auth = MusicAuthorization.currentStatus
        var library: [FoliaTrack] = []
        if auth == .authorized {
            var req = MusicLibraryRequest<Song>()
            req.limit = 500
            if let resp = try? await req.response() {
                let hits = resp.items.filter {
                    matches(term, [$0.title, $0.artistName,
                                   $0.albumTitle ?? ""])
                }
                hits.forEach(register)
                library = hits.map(foliaTrack)
            }
        }
        // Catalog 主路：MusicCatalogSearchRequest 真搜，
        // 单曲＋艺人双类型、includeTopResults，结果量级
        // 对齐官方（上限 25/类型）。
        var catalog: [FoliaTrack] = []
        var catalogOK = 0
        var catalogError = ""
        do {
            var req = MusicCatalogSearchRequest(
                term: term, types: [Song.self, Artist.self])
            req.limit = 25
            req.includeTopResults = true
            let resp = try await req.response()
            resp.songs.forEach(register)
            catalog = resp.songs.map(foliaTrack)
            // 艺人命中时补拉其热门单曲，官方搜索同口径。
            if catalog.count < 10, let artist = resp.artists.first {
                let detailed = try? await artist.with([.topSongs])
                if let top = detailed?.topSongs {
                    top.forEach(register)
                    let known = Set(catalog.map(\.id))
                    catalog += top.map(foliaTrack)
                        .filter { !known.contains($0.id) }
                }
            }
            catalogOK = 1
        } catch {
            catalogError = String(describing: error)
            Breadcrumbs.log("store.search catalog-songs failed "
                + "auth=\(auth) error=\(catalogError)")
        }
        // Catalog 兜底：未签名侧载无 MusicKit entitlement
        // 时目录搜索会被系统拒（资料库通、目录不通正是
        // 此症）。走苹果官方 iTunes Search API 公开目录
        // （无需授权），trackId 即 Apple Music 目录 id，
        // 点播时按 id 现取 Song 进系统队列。CN 区该 API
        // 音乐类恒空（2026-12-11 实测回音哥/Jay Chou
        // 均为 0），故按 HK→TW→US 顺序取首个有结果区。
        var itunesCount = 0
        if catalog.isEmpty {
            let fallback = await itunesSearchSongs(term: term)
            itunesCount = fallback.count
            catalog = fallback
        }
        // 排序：Catalog 在前（量级对齐官方），资料库与
        // 本地作补充；来源标注进专辑字段尾。
        func tag(_ tracks: [FoliaTrack], _ label: String)
            -> [FoliaTrack] {
            tracks.map { t in
                FoliaTrack(id: t.id, sourceType: t.sourceType,
                           title: t.title, artist: t.artist,
                           album: t.album.isEmpty ? label
                               : t.album + " · " + label,
                           duration: t.duration,
                           artworkURL: t.artworkURL)
            }
        }
        var seen = Set<String>()
        let merged = (tag(catalog, "Apple Music")
                      + tag(library, "资料库")
                      + tag(local, "本地")).filter {
            seen.insert($0.id).inserted
        }
        Breadcrumbs.log("store.search songs term=\(term) "
            + "auth=\(auth) local=\(local.count) "
            + "library=\(library.count) catalog=\(catalog.count) "
            + "catalogOK=\(catalogOK) itunes=\(itunesCount) "
            + "merged=\(merged.count)")
        return merged
    }

    /// iTunes Search API 公开目录兜底（官方接口，无授权）。
    private static func itunesSearchSongs(term: String) async
        -> [FoliaTrack] {
        for country in ["HK", "TW", "US"] {
            var comps = URLComponents(
                string: "https://itunes.apple.com/search")!
            comps.queryItems = [
                URLQueryItem(name: "term", value: term),
                URLQueryItem(name: "media", value: "music"),
                URLQueryItem(name: "entity", value: "song"),
                URLQueryItem(name: "limit", value: "50"),
                URLQueryItem(name: "country", value: country),
            ]
            guard let url = comps.url,
                  let (data, _) = try? await URLSession.shared
                      .data(from: url),
                  let obj = try? JSONSerialization.jsonObject(
                      with: data) as? [String: Any],
                  let results = obj["results"] as? [[String: Any]],
                  !results.isEmpty else { continue }
            let tracks: [FoliaTrack] = results.compactMap { r in
                guard let trackId = r["trackId"] as? Int,
                      let title = r["trackName"] as? String
                else { return nil }
                let artwork = (r["artworkUrl100"] as? String)
                    .map { $0.replacingOccurrences(
                        of: "100x100", with: "1200x1200") }
                return FoliaTrack(
                    id: "am_\(trackId)", sourceType: .appleMusic,
                    title: title,
                    artist: r["artistName"] as? String ?? "",
                    album: r["collectionName"] as? String ?? "",
                    duration: Double(r["trackTimeMillis"] as? Int ?? 0)
                        / 1000,
                    artworkURL: artwork.flatMap(URL.init(string:)))
            }
            Breadcrumbs.log("store.search itunes country=\(country) "
                + "n=\(tracks.count)")
            if !tracks.isEmpty { return tracks }
        }
        Breadcrumbs.log("store.search itunes all-empty term=\(term)")
        return []
    }

    // MARK: 专辑 / 歌单三源

    static func searchCollections(term: String, album: Bool) async
        -> [SearchCollection] {
        var out: [SearchCollection] = []
        var localCount = 0, libraryCount = 0, catalogCount = 0
        if album {
            // 本地专辑（导入曲库分组）。
            for group in LocalLibrary62.shared.albums()
            where matches(term, [group.name, group.artist]) {
                let wallId = "local_album_\(stableHash(group.name + "|" + group.artist))"
                lock.lock(); localCollections[wallId] = group.tracks; lock.unlock()
                out.append(SearchCollection(
                    id: stableHash(wallId), kind: .album, name: group.name,
                    coverURL: group.tracks.first?.artworkURL,
                    ownerName: group.artist, year: nil, playCount: nil,
                    trackCount: group.tracks.count, storeKey: wallId))
                localCount += 1
            }
            if MusicAuthorization.currentStatus == .authorized {
                var req = MusicLibraryRequest<Album>()
                req.limit = 200
                if let resp = try? await req.response() {
                    for item in resp.items
                    where matches(term, [item.title, item.artistName]) {
                        out.append(albumCollection(item))
                        libraryCount += 1
                    }
                }
            }
            do {
                var req = MusicCatalogSearchRequest(term: term,
                                                    types: [Album.self])
                req.limit = 25
                let resp = try await req.response()
                for item in resp.albums {
                    out.append(albumCollection(item))
                    catalogCount += 1
                }
            } catch {
                Breadcrumbs.log("store.search catalog-albums failed "
                    + "error=\(error.localizedDescription)")
            }
        } else {
            // 本地歌单（命名歌单存储）。
            for playlist in LocalPlaylistStore.shared.playlists
            where matches(term, [playlist.name]) {
                let wallId = "local_playlist_\(playlist.id)"
                lock.lock()
                localCollections[wallId] = playlist.tracks
                lock.unlock()
                out.append(SearchCollection(
                    id: stableHash(wallId), kind: .playlist,
                    name: playlist.name,
                    coverURL: playlist.tracks.first?.artworkURL,
                    ownerName: "本地歌单", year: nil, playCount: nil,
                    trackCount: playlist.tracks.count, storeKey: wallId))
                localCount += 1
            }
            if MusicAuthorization.currentStatus == .authorized {
                var req = MusicLibraryRequest<Playlist>()
                req.limit = 200
                if let resp = try? await req.response() {
                    for item in resp.items
                    where matches(term, [item.name,
                                         item.curatorName ?? ""]) {
                        out.append(playlistCollection(item))
                        libraryCount += 1
                    }
                }
            }
            do {
                var req = MusicCatalogSearchRequest(term: term,
                                                    types: [Playlist.self])
                req.limit = 25
                let resp = try await req.response()
                for item in resp.playlists {
                    out.append(playlistCollection(item))
                    catalogCount += 1
                }
            } catch {
                Breadcrumbs.log("store.search catalog-playlists failed "
                    + "error=\(error.localizedDescription)")
            }
        }
        var seen = Set<String>()
        let merged = out.filter { seen.insert($0.storeKey ?? "\($0.id)").inserted }
        Breadcrumbs.log("store.search collections kind=\(album ? "album" : "playlist") "
            + "term=\(term) local=\(localCount) library=\(libraryCount) "
            + "catalog=\(catalogCount) merged=\(merged.count)")
        return merged
    }

    private static func albumCollection(_ item: Album) -> SearchCollection {
        let wallId = "am_album_\(item.id.rawValue)"
        AppleMusicService.shared.registerSearchAlbum(item)
        let year = item.releaseDate.map {
            Calendar.current.component(.year, from: $0)
        }
        return SearchCollection(
            id: stableHash(wallId), kind: .album, name: item.title,
            coverURL: storeArtworkURL(item.artwork),
            ownerName: item.artistName, year: year, playCount: nil,
            trackCount: item.trackCount ?? 0, storeKey: wallId)
    }

    private static func playlistCollection(_ item: Playlist)
        -> SearchCollection {
        let wallId = "am_playlist_\(item.id.rawValue)"
        AppleMusicService.shared.registerSearchPlaylist(item)
        return SearchCollection(
            id: stableHash(wallId), kind: .playlist, name: item.name,
            coverURL: storeArtworkURL(item.artwork),
            ownerName: item.curatorName ?? "Apple Music",
            year: nil, playCount: nil, trackCount: 0, storeKey: wallId)
    }

    private static func stableHash(_ s: String) -> Int {
        var h: UInt64 = 5381
        for b in s.utf8 { h = (h &* 33) &+ UInt64(b) }
        return Int(h & 0x3fff_ffff)
    }

    // MARK: 点播

    /// 搜索结果点播：同源子队列起播。Apple Music 先备
    /// Song 本体进系统队列（注册表缺失时按 id 向 Catalog
    /// 现取），本地走 QueueManager。
    static func play(song: FoliaTrack, queue: [FoliaTrack]) {
        let sameSource = queue.filter { $0.sourceType == song.sourceType }
        let start = sameSource.firstIndex { $0.id == song.id } ?? 0
        Breadcrumbs.log("store.search play track=\(song.id) "
            + "source=\(song.sourceType.rawValue) queue=\(sameSource.count) "
            + "start=\(start)")
        guard song.sourceType == .appleMusic else {
            QueueManager.shared.setQueue(sameSource, startingAt: start,
                                         source: "search19")
            return
        }
        Task { @MainActor in
            var songs: [Song] = []
            var tracks: [FoliaTrack] = []
            for track in sameSource {
                if let hit = registeredSong(trackId: track.id) {
                    songs.append(hit); tracks.append(track)
                } else if track.id == song.id,
                          let fetched = await fetchCatalogSong(trackId: track.id) {
                    songs.append(fetched); tracks.append(track)
                }
            }
            guard let idx = tracks.firstIndex(where: { $0.id == song.id })
            else {
                Breadcrumbs.log("store.search play failed no-song "
                    + "track=\(song.id)")
                return
            }
            Breadcrumbs.log("store.search play prepared "
                + "n=\(tracks.count) start=\(idx)")
            AppleMusicBridge.shared.playCollection(
                wallId: "search19", tracks: tracks, songs: songs,
                startingAt: idx)
        }
    }

    /// 最近播放点播（单曲）：AM 曲按 id 现取 Song 后起播。
    static func playSingle(_ track: FoliaTrack) {
        play(song: track, queue: [track])
    }

    private static func fetchCatalogSong(trackId: String) async -> Song? {
        let raw = String(trackId.dropFirst(3))  // 去 am_ 前缀
        do {
            let req = MusicCatalogResourceRequest<Song>(
                matching: \.id, equalTo: MusicItemID(raw))
            let resp = try await req.response()
            if let song = resp.items.first {
                register(song)
                return song
            }
        } catch {
            Breadcrumbs.log("store.search fetch-song failed "
                + "track=\(trackId) error=\(error.localizedDescription)")
        }
        return nil
    }
}

/// v1.9 最近播放展示页（B23 入口恢复）：PlayHistoryStore
/// 一直在记账，探索页货架随三音源删除后无展示面。本页
/// 列表呈现最近播放，点行起播（AM/本地同 StoreSearch19
/// 通路），右滑退出，桥日志落痕。
final class StoreRecentViewController: UIViewController,
    UITableViewDataSource, UITableViewDelegate {

    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private var tracks: [FoliaTrack] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = UIColor(white: 0.05, alpha: 1)
        EdgeBack101.install(on: self, page: "store-recent19") { [weak self] in
            self?.dismiss(animated: true)
        }
        let title = UILabel()
        title.text = "最近播放"
        title.font = .systemFont(ofSize: 28, weight: .bold)
        title.textColor = .white
        title.translatesAutoresizingMaskIntoConstraints = false
        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)),
            for: .normal)
        close.tintColor = UIColor.white.withAlphaComponent(0.5)
        close.translatesAutoresizingMaskIntoConstraints = false
        close.addTarget(self, action: #selector(closeTapped),
                        for: .touchUpInside)
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.translatesAutoresizingMaskIntoConstraints = false
        table.register(UITableViewCell.self, forCellReuseIdentifier: "recent")
        view.addSubview(title); view.addSubview(close); view.addSubview(table)
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: view.leadingAnchor,
                                           constant: 20),
            title.topAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 14),
            close.trailingAnchor.constraint(equalTo: view.trailingAnchor,
                                            constant: -16),
            close.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            close.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
            close.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.topAnchor.constraint(equalTo: title.bottomAnchor,
                                       constant: 12),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        tracks = PlayHistoryStore.shared.recentTracks()
        if tracks.isEmpty {
            tracks = PlayHistoryStore.shared.records.map(\.track)
        }
        Breadcrumbs.log("store.recent19 open n=\(tracks.count)")
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    func tableView(_ tableView: UITableView,
                   numberOfRowsInSection section: Int) -> Int {
        max(tracks.count, 1)
    }

    func tableView(_ tableView: UITableView,
                   cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(
            withIdentifier: "recent", for: indexPath)
        var cfg = cell.defaultContentConfiguration()
        if tracks.isEmpty {
            cfg.text = "还没有播放记录"
            cfg.secondaryText = "播一首歌，这里就会记下来"
            cell.selectionStyle = .none
        } else {
            let track = tracks[indexPath.row]
            cfg.text = track.title
            cfg.secondaryText = track.artist
                + (track.album.isEmpty ? "" : " · " + track.album)
            cell.selectionStyle = .default
        }
        cfg.textProperties.color = .white
        cfg.secondaryTextProperties.color =
            UIColor.white.withAlphaComponent(0.5)
        cell.contentConfiguration = cfg
        cell.backgroundColor = UIColor.white.withAlphaComponent(0.06)
        return cell
    }

    func tableView(_ tableView: UITableView,
                   didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard tracks.indices.contains(indexPath.row) else { return }
        let track = tracks[indexPath.row]
        Breadcrumbs.log("store.recent19 play track=\(track.id)")
        StoreSearch19.play(song: track, queue: tracks)
    }
}
#endif
