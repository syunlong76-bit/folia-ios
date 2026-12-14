#if STORE_EDITION
import Foundation
import MusicKit
import MediaPlayer
import UIKit

/// 商店版 Apple Music 接入（v1.2）。
///
/// 选型：SystemMusicPlayer（系统播放器），与 Sleeve 同路。
/// - 与系统播放同步：队列与播放状态就是系统音乐 App 的那一份，
///   锁屏 / 控制中心 / 灵动岛归系统管，我方不抢 Now Playing。
/// - 退出 App 续播：音频在系统进程里，杀掉 Virelai 歌不停。
/// - 代价：播放时钟只能读 player.playbackTime 轮询同步（0.25s），
///   逐行歌词够用；逐字扫光若将来接 LRCLIB 需行内插值。
/// ApplicationMusicPlayer 的好处是队列完全自有、时钟更准，但退出
/// 即停、Now Playing 要自己维护，与「墙即界面、系统兜底」的商店
/// 版定位不合，故不用。
///
/// 签名风险（如实）：MusicKit 授权要求 App ID 在开发者后台开通
/// MusicKit 能力。未签名包侧载后由侧载工具以个人团队重签，
/// bundle id 与能力都可能对不上——授权可能直接 denied 或请求
/// 无弹窗。代码对此优雅降级：状态如实上墙（引导卡文案区分
/// 未决定 / 已拒绝 / 无订阅 / 资料库为空 / 失败），面包屑记
/// am.* 全程，真机一装即可定位卡在哪一步。正式上架前须注册
/// 开发者账号（$99/年）、为 com.miller.virelai.store 开通
/// MusicKit 能力并以正式签名出包。

/// 墙面与引导卡共用的 Apple Music 状态机。
enum StoreMusicState: Equatable {
    case loading
    case notDetermined
    case denied
    case restricted
    case noSubscription
    case emptyLibrary
    case ready(count: Int)
    case failed(String)
}


/// v1.6 封面诊断单源：设置页可见行直接读这里，Miller 截图
/// 即可判读断点在哪一环，不用导日志。计数口径：mk/mp/cat/
/// none＝墙条目封面来源；artNil＝Artwork 本体为空次数；
/// urlNil＝有 Artwork 但取不到 URL；loadOK/loadFail＝墙面
/// 加载器下载解码成败；lastFail＝最近一次失败原因＋host。
enum StoreCoverDiag {
    private static let lock = NSLock()
    private static var mk = 0, mp = 0, cat = 0, none = 0
    private static var artNil = 0, urlNil = 0, maxZero = 0
    private static var loadOK = 0, loadFail = 0
    private static var host = "-"
    private static var lastFail = "无"
    private static var mpAuth = -1, mpAlbums = -1, mpSongs = -1

    static func resetWall(mk: Int, mp: Int, cat: Int, none: Int) {
        lock.lock(); defer { lock.unlock() }
        self.mk = mk; self.mp = mp; self.cat = cat; self.none = none
    }
    static func noteArtworkNil() { lock.lock(); artNil += 1; lock.unlock() }
    static func noteURLNil() { lock.lock(); urlNil += 1; lock.unlock() }
    static func noteMaxZero() { lock.lock(); maxZero += 1; lock.unlock() }
    static func noteHost(_ h: String?) {
        guard let h, !h.isEmpty else { return }
        lock.lock(); host = h; lock.unlock()
    }
    static func noteLoad(ok: Bool, fail: String? = nil) {
        lock.lock(); defer { lock.unlock() }
        if ok { loadOK += 1 } else {
            loadFail += 1
            if let fail { lastFail = fail }
        }
    }
    static func noteMP(auth: Int, albums: Int, songs: Int) {
        lock.lock(); defer { lock.unlock() }
        mpAuth = auth; mpAlbums = albums; mpSongs = songs
    }
    static var summary: String {
        lock.lock(); defer { lock.unlock() }
        return "来源 mk\(mk)/mp\(mp)/cat\(cat)/无\(none)"
            + " · artwork空\(artNil) url空\(urlNil) max0=\(maxZero)"
            + " · 下载成\(loadOK)/败\(loadFail)"
            + " · host \(host) · MP授权\(mpAuth) 索引\(mpAlbums)/\(mpSongs)"
            + " · 最近失败：\(lastFail)"
    }
}

private var storeArtworkDiagCount = 0
private let storeArtworkDiagLock = NSLock()

/// v1.5 深挖：maximumWidth/Height 可能为 0（v1.4 钳制会把
/// 每一档都钳成 0 并跳过、URL 全 nil——与真机黑卡＋播放台
/// 灰封面形态吻合的回归候选）；非正数一律按未知处理回退
/// 1200。前 3 次调用落全量诊断（max 原值/host/路径尾），
/// 真机一装即可判读 MusicKit 侧到底给了什么。
func storeArtworkURL(_ artwork: Artwork?, detail: Bool = false) -> URL? {
    storeArtworkDiagLock.lock()
    storeArtworkDiagCount += 1
    let diag = storeArtworkDiagCount <= 3
    storeArtworkDiagLock.unlock()
    guard let artwork else {
        StoreCoverDiag.noteArtworkNil()
        if diag { Breadcrumbs.log("am.cover2 diag artwork=nil") }
        return nil
    }
    // maximumWidth/Height 为非可选 Int，未知时为 0。
    let rawMaxW = artwork.maximumWidth
    let rawMaxH = artwork.maximumHeight
    if rawMaxW <= 0 || rawMaxH <= 0 { StoreCoverDiag.noteMaxZero() }
    let side = 1200
    if let url = artwork.url(width:side,height:side),
       let fixed = storeFixedArtworkURL(url,width:side,height:side) {
        StoreCoverDiag.noteHost(fixed.host)
        if diag || detail {
            Breadcrumbs.log("am.cover2 maximumWidth=\(rawMaxW) maximumHeight=\(rawMaxH) req=1200x1200 tail=\(fixed.path.suffix(32))")
        }
        return fixed
    }
    StoreCoverDiag.noteURLNil()
    Breadcrumbs.log("am.cover2 url-nil maxRaw=\(rawMaxW)x\(rawMaxH)")
    return nil
}

/// MediaPlayer 本地封面兜底（v1.5）：MusicKit Artwork 拿不到
/// URL 时，经系统媒体库按专辑名＋艺人 / 歌名＋艺人匹配
/// MPMediaItemArtwork，渲染落盘 Caches/store-covers 后以
/// file:// 喂墙（NativeCoverLoader 商店版已支持 file://）。
/// 只在媒体库已授权时读（不额外弹授权窗）；未授权落面包屑
/// 并返回 nil，MusicKit URL 通路照常走。
enum StoreMediaCover {
    private static var albumIndex: [String: MPMediaItemArtwork]?
    private static var songIndex: [String: MPMediaItemArtwork]?
    private static let lock = NSLock()

    private static func key(_ title: String, _ artist: String) -> String {
        (title + "|" + artist).lowercased()
            .trimmingCharacters(in: .whitespaces)
    }

    private static func buildIndexesIfNeeded() {
        lock.lock(); defer { lock.unlock() }
        guard albumIndex == nil else { return }
        albumIndex = [:]; songIndex = [:]
        let status = MPMediaLibrary.authorizationStatus()
        Breadcrumbs.log("am.cover2 mp-auth=\(status.rawValue)")
        StoreCoverDiag.noteMP(auth: status.rawValue, albums: -1, songs: -1)
        guard status == .authorized else { return }
        for collection in MPMediaQuery.albums().collections ?? [] {
            guard let item = collection.representativeItem,
                  let art = item.artwork,
                  let title = item.albumTitle else { continue }
            albumIndex?[key(title, item.albumArtist ?? item.artist ?? "")] = art
            albumIndex?[key(title, "")] = art
        }
        for item in MPMediaQuery.songs().items ?? [] {
            guard let art = item.artwork, let title = item.title
            else { continue }
            songIndex?[key(title, item.artist ?? "")] = art
        }
        Breadcrumbs.log("am.cover2 mp-index albums=\(albumIndex?.count ?? 0)"
            + " songs=\(songIndex?.count ?? 0)")
        StoreCoverDiag.noteMP(auth: status.rawValue,
                              albums: albumIndex?.count ?? 0,
                              songs: songIndex?.count ?? 0)
    }

    /// v1.6：MusicKit 授权不等于 MediaPlayer 授权——此前从未
    /// 单独请求 MPMediaLibrary，MP 兜底索引恒空。授权后清索引
    /// 重建（同一 NSAppleMusicUsageDescription 文案）。
    static func requestAuthorizationIfNeeded() async {
        guard MPMediaLibrary.authorizationStatus() == .notDetermined
        else { return }
        let status = await withCheckedContinuation { cont in
            MPMediaLibrary.requestAuthorization { cont.resume(returning: $0) }
        }
        Breadcrumbs.log("am.cover2 mp-auth-requested=\(status.rawValue)")
        lock.lock(); albumIndex = nil; songIndex = nil; lock.unlock()
    }

    static func image(albumTitle: String, artist: String) -> UIImage? {
        buildIndexesIfNeeded()
        let art = albumIndex?[key(albumTitle, artist)]
            ?? albumIndex?[key(albumTitle, "")]
        return art?.image(at: CGSize(width: 1200, height: 1200))
    }

    static func image(songTitle: String, artist: String) -> UIImage? {
        buildIndexesIfNeeded()
        return songIndex?[key(songTitle, artist)]?
            .image(at: CGSize(width: 1200, height: 1200))
    }

    /// 落盘为 file:// 供墙面加载器同源消费；同键复用不重写。
    static func fileURL(image: UIImage?, cacheKey: String) -> URL? {
        guard let image, let data = image.jpegData(compressionQuality: 0.85)
        else { return nil }
        let dir = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("store-covers", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        var hash: UInt64 = 5381
        for byte in ("1200|"+cacheKey).utf8 { hash = (hash &* 33) &+ UInt64(byte) }
        let file = dir.appendingPathComponent(
            String(format: "%016llx.jpg", hash))
        if !FileManager.default.fileExists(atPath: file.path) {
            do { try data.write(to: file, options: .atomic) }
            catch {
                Breadcrumbs.log("am.cover2 mp-write-fail")
                return nil
            }
        }
        return file
    }
}

func storeFixedArtworkURL(_ url: URL, width: Int, height: Int) -> URL? {
    var str = url.absoluteString
    // v1.8 桥日志定案：资料库 Artwork 给的是非 https 地址
    // （host=artwork、探针 no-https-cover、下载成0/败0），
    // http 明文一律升 https（mzstatic 同图 https 字节一致）；
    // 系统 artwork scheme 原样保留，URLSession 直取实证
    // status=200（deck-fetch），墙加载器侧同步放行。
    if str.hasPrefix("http://") {
        str = "https://" + str.dropFirst(7)
    }
    if str.contains("{w}") || str.contains("{h}") {
        str = str.replacingOccurrences(of: "{w}", with: "\(width)")
                 .replacingOccurrences(of: "{h}", with: "\(height)")
        Breadcrumbs.log("am.artwork template-fixed \(width)x\(height)")
    }
    return URL(string: str)
}

/// 资料库服务：授权、订阅检查、专辑＋歌单读入喂墙。
/// 墙面条目复用 NativePlaylistSummary 形（applyWallData 唯一
/// 装配点不变）：id 前缀 am_album_ / am_playlist_ 区分来源，
/// creatorName 载艺人 / 策展人（副行装配用），coverUrl 为
/// Artwork 大图（1200，海报/舞台不放大缩略图）。
final class AppleMusicService {

    static let shared = AppleMusicService()

    private(set) var state: StoreMusicState = .loading
    /// 墙 id → MusicKit 集合本体（点卡播放时取曲目）。
    private var albumsByWallId: [String: Album] = [:]
    private var playlistsByWallId: [String: Playlist] = [:]
    /// v1.10 墙面单曲卡：资料库单曲上墙，点卡直撕起播。
    private var songsByWallId: [String: Song] = [:]
    private var librarySongsOrdered: [Song] = []
    private var lastRefreshAt: Date?
    private var canPlayCatalog = false

    private init() {}

    var authorizationStatus: MusicAuthorization.Status {
        MusicAuthorization.currentStatus
    }

    /// 全量刷新：授权态 → 订阅 → 资料库。返回墙面条目与状态。
    /// 60 秒内重复调用走缓存（loadEntries 多处触发防抖），
    /// force=true 时强制重读（引导卡重试 / 授权后）。
    func refresh(force: Bool = false) async
        -> (summaries: [NativePlaylistSummary], state: StoreMusicState) {
        if !force, let last = lastRefreshAt,
           Date().timeIntervalSince(last) < 60,
           case .ready = state {
            return (cachedSummaries, state)
        }
        let status = MusicAuthorization.currentStatus
        Breadcrumbs.log("am.auth status=\(status)")
        switch status {
        case .notDetermined:
            state = .notDetermined
            return ([], state)
        case .denied:
            state = .denied
            return ([], state)
        case .restricted:
            state = .restricted
            return ([], state)
        case .authorized:
            break
        @unknown default:
            state = .failed("授权状态未知")
            return ([], state)
        }

        state = .loading
        do {
            let subscription = try await MusicSubscription.current
            canPlayCatalog = subscription.canPlayCatalogContent
            Breadcrumbs.log("am.subscription canPlay=\(canPlayCatalog ? 1 : 0)"
                + " canBecome=\(subscription.canBecomeSubscriber ? 1 : 0)"
                + " cloudLibrary=\(subscription.hasCloudLibraryEnabled ? 1 : 0)")

            async let albumsResponse = Self.fetchAlbums()
            async let playlistsResponse = Self.fetchPlaylists()
            async let songsResponse = Self.fetchSongs()
            let albums = try await albumsResponse
            let playlists = try await playlistsResponse
            let librarySongs = (try? await songsResponse) ?? []
            Breadcrumbs.log("am.library albums=\(albums.count)"
                + " playlists=\(playlists.count)"
                + " songs=\(librarySongs.count)")

            albumsByWallId = Dictionary(uniqueKeysWithValues:
                albums.map { ("am_album_\($0.id.rawValue)", $0) })
            playlistsByWallId = Dictionary(uniqueKeysWithValues:
                playlists.map { ("am_playlist_\($0.id.rawValue)", $0) })
            librarySongsOrdered = librarySongs
            songsByWallId = Dictionary(uniqueKeysWithValues:
                librarySongs.map { ("am_song_\($0.id.rawValue)", $0) })

            // v1.6：先补 MediaPlayer 授权，MP 兜底才有索引。
            await StoreMediaCover.requestAuthorizationIfNeeded()
            var mkCover = 0, mpCover = 0, noCover = 0, catCover = 0
            func coverString(musicKit: URL?, mediaImage: @autoclosure () -> UIImage?,
                             cacheKey: String) -> String? {
                // v1.10.1 桥日志定案：资料库 Artwork 是 artwork
                // scheme，URLSession 直取 -1002 全灭（败10499/成0）。
                // https 才直用；非 https 先走 MediaPlayer 本地图，
                // 再 miss 落 nil 交 Catalog 补图，不喂必死地址。
                if let musicKit, musicKit.scheme == "https" {
                    mkCover += 1; return musicKit.absoluteString
                }
                if let file = StoreMediaCover.fileURL(
                    image: mediaImage(), cacheKey: cacheKey) {
                    mpCover += 1; return file.absoluteString
                }
                noCover += 1; return nil
            }
            var summaries: [NativePlaylistSummary] = []
            summaries += albums.map { album in
                NativePlaylistSummary(
                    id: "am_album_\(album.id.rawValue)",
                    name: album.title,
                    coverUrl: coverString(
                        musicKit: storeArtworkURL(album.artwork),
                        mediaImage: StoreMediaCover.image(
                            albumTitle: album.title,
                            artist: album.artistName),
                        cacheKey: "album|" + album.title + "|"
                            + album.artistName),
                    trackCount: album.trackCount ?? 0,
                    playCount: 0,
                    specialType: 0,
                    creatorId: nil,
                    creatorName: album.artistName)
            }
            summaries += playlists.map { playlist in
                NativePlaylistSummary(
                    id: "am_playlist_\(playlist.id.rawValue)",
                    name: playlist.name,
                    coverUrl: coverString(
                        musicKit: storeArtworkURL(playlist.artwork),
                        mediaImage: nil,
                        cacheKey: "playlist|" + playlist.name),
                    trackCount: 0,
                    playCount: 0,
                    specialType: 0,
                    creatorId: nil,
                    creatorName: playlist.curatorName)
            }
            // v1.10 单曲上墙：与专辑/歌单混排，id 前缀
            // am_song_ 区分类型，点卡直撕起播不进曲目页。
            summaries += librarySongs.map { song in
                NativePlaylistSummary(
                    id: "am_song_\(song.id.rawValue)",
                    name: song.title,
                    coverUrl: coverString(
                        musicKit: storeArtworkURL(song.artwork),
                        mediaImage: StoreMediaCover.image(
                            songTitle: song.title,
                            artist: song.artistName),
                        cacheKey: "song|" + song.title + "|"
                            + song.artistName),
                    trackCount: 1, playCount: 0, specialType: 0,
                    creatorId: nil, creatorName: song.artistName)
            }
            // v1.6 Catalog 补图：Artwork 空且 MP 也 miss 的条目，
            // 按专辑名＋艺人搜 Catalog 取封面（上限 40 条、只在
            // 有订阅时；失败如实留 none，诊断行可见）。
            if canPlayCatalog, noCover > 0 {
                var filled = 0
                for i in summaries.indices where summaries[i].coverUrl == nil {
                    if filled >= 140 { break }
                    let item = summaries[i]
                    let term = item.name + " " + (item.creatorName ?? "")
                    var req = MusicCatalogSearchRequest(term: term,
                                                        types: [Album.self])
                    req.limit = 5
                    guard let resp = try? await req.response() else { continue }
                    let hit = resp.albums.first {
                        $0.title.localizedCaseInsensitiveContains(item.name)
                            || item.name.localizedCaseInsensitiveContains($0.title)
                    } ?? resp.albums.first
                    guard let url = storeArtworkURL(hit?.artwork) else { continue }
                    summaries[i] = NativePlaylistSummary(
                        id: item.id, name: item.name,
                        coverUrl: url.absoluteString,
                        trackCount: item.trackCount,
                        playCount: item.playCount,
                        specialType: item.specialType,
                        creatorId: item.creatorId,
                        creatorName: item.creatorName)
                    filled += 1
                }
                catCover = filled
                noCover -= filled
                Breadcrumbs.log("am.cover2 catalog filled=\(filled)")
            }
            StoreCoverDiag.resetWall(mk: mkCover, mp: mpCover,
                                     cat: catCover, none: noCover)
            let withCover = summaries.filter { $0.coverUrl != nil }.count
            Breadcrumbs.log("am.artwork summaries=\(summaries.count)"
                + " withCover=\(withCover) sampleHost="
                + "\(summaries.first?.coverUrl.flatMap { URL(string: $0)?.host } ?? "nil")")
            Breadcrumbs.log("am.cover2 wall mk=\(mkCover) mp=\(mpCover)"
                + " cat=\(catCover) none=\(noCover)")
            // v1.7 封面探针（第四轮定断点）：绕开墙面加载器，
            // 裸 URLSession 直取第一张封面，状态/字节/类型落
            // 日志。探针通而墙占位＝加载器/cell 段问题；探针
            // 也不通＝URL/网络/服务端问题。一锤定音不靠猜。
            if let probe = summaries.first(where: {
                    $0.coverUrl != nil })?.coverUrl,
               let probeURL = URL(string: probe) {
                Task.detached(priority: .utility) {
                    do {
                        let (data, resp) = try await URLSession.shared
                            .data(from: probeURL)
                        let http = resp as? HTTPURLResponse
                        Breadcrumbs.log("store.cover probe status="
                            + "\(http?.statusCode ?? -1) bytes=\(data.count)"
                            + " type=\(http?.mimeType ?? "?")"
                            + " host=\(probeURL.host ?? "?")")
                    } catch {
                        Breadcrumbs.log("store.cover probe error="
                            + "\((error as NSError).code) "
                            + "\(error.localizedDescription)")
                    }
                }
            } else {
                Breadcrumbs.log("store.cover probe skipped no-cover")
            }
            cachedSummaries = summaries
            lastRefreshAt = Date()

            if summaries.isEmpty {
                state = canPlayCatalog ? .emptyLibrary : .noSubscription
            } else {
                state = .ready(count: summaries.count)
            }
            return (summaries, state)
        } catch {
            Breadcrumbs.log("am.library failed error=\(error.localizedDescription)")
            state = .failed(error.localizedDescription)
            return ([], state)
        }
    }

    private var cachedSummaries: [NativePlaylistSummary] = []

    /// 请求授权（引导卡按钮触发）。返回新状态，调用方据此刷新。
    func requestAuthorization() async -> MusicAuthorization.Status {
        let status = await MusicAuthorization.request()
        Breadcrumbs.log("am.auth requested status=\(status)")
        await StoreMediaCover.requestAuthorizationIfNeeded()
        return status
    }

    private static func fetchAlbums() async throws -> [Album] {
        var request = MusicLibraryRequest<Album>()
        request.limit = 200
        let response = try await request.response()
        return Array(response.items)
    }

    private static func fetchSongs() async throws -> [Song] {
        var request = MusicLibraryRequest<Song>()
        request.limit = 80
        let response = try await request.response()
        return Array(response.items)
    }

    /// 墙面单曲卡起播（v1.10.1 修自动下一首重复同曲）：
    /// 队列＝当前曲＋资料库其余单曲洗牌，播完随机推进；
    /// repeatOne 只在用户显式选该模式时生效（syncPlayMode）。
    func playWallSong(wallId: String) -> FoliaTrack? {
        guard let song = songsByWallId[wallId] else {
            Breadcrumbs.log("am.wallsong unknown id=\(wallId)")
            return nil
        }
        func trackOf(_ s: Song) -> FoliaTrack {
            FoliaTrack(id: "am_\(s.id.rawValue)",
                sourceType: .appleMusic, title: s.title,
                artist: s.artistName, album: s.albumTitle ?? "",
                duration: s.duration ?? 0,
                artworkURL: storeArtworkURL(s.artwork))
        }
        let others = librarySongsOrdered
            .filter { $0.id != song.id }.shuffled()
        let queueSongs = [song] + others
        AppleMusicBridge.shared.playCollection(
            wallId: wallId, tracks: queueSongs.map(trackOf),
            songs: queueSongs, startingAt: 0)
        Breadcrumbs.log("store.auto-next queue n=\(queueSongs.count)"
            + " cur=am_\(song.id.rawValue)"
            + " next=\(others.first.map { "am_\($0.id.rawValue)" } ?? "none")"
            + " mode=\(QueueManager.shared.playMode.rawValue)")
        return trackOf(song)
    }

    private static func fetchPlaylists() async throws -> [Playlist] {
        var request = MusicLibraryRequest<Playlist>()
        request.limit = 200
        let response = try await request.response()
        return Array(response.items)
    }

    func sleeveArtworkURL(_ id: String) -> URL? {
        storeArtworkURL(albumsByWallId[id]?.artwork ?? songsByWallId[id]?.artwork ?? playlistsByWallId[id]?.artwork,detail:true)
    }

    func shelfKey(_ id: String) -> [String] {
        if let album = albumsByWallId[id] { return [album.title,album.artistName] }
        if let song = songsByWallId[id], let title = song.albumTitle, !title.isEmpty {
            return [title,song.artistName]
        }
        return [id]
    }

    private func sleeveDetails(_ album: Album, related: [Album] = []) async -> SleeveNotes {
        var notes = SleeveNotes()
        notes.year = album.releaseDate.map { String(Calendar(identifier: .gregorian).component(.year, from: $0)) } ?? "—"
        notes.genre = album.genreNames.joined(separator: " / ").albumText
        notes.copy = album.editorialNotes?.standard ?? album.editorialNotes?.short ?? ""
        notes.rights = album.copyright ?? ""
        notes.label = album.recordLabelName ?? ""
        notes.artist = album.artistName
        if let expanded = try? await album.with([.artists]),
           let artist = expanded.artists?.first(where: { $0.name == album.artistName }) {
            notes.bio = artist.editorialNotes?.standard ?? artist.editorialNotes?.short ?? ""
        }
        var seen = Set([album.title.lowercased()])
        notes.related = (related + Array(albumsByWallId.values)).filter {
            $0.id != album.id && $0.artistName == album.artistName &&
                $0.artwork != nil && seen.insert($0.title.lowercased()).inserted
        }.sorted { $0.title < $1.title }.prefix(8).compactMap { item -> (String, URL?)? in
            if let url = storeArtworkURL(item.artwork), url.scheme == "https" { return (item.title,url) }
            guard let url = StoreMediaCover.fileURL(
                image:StoreMediaCover.image(albumTitle:item.title,artist:item.artistName),
                cacheKey:"album|" + item.title + "|" + item.artistName) else { return nil }
            return (item.title,url)
        }
        return notes
    }

    typealias AlbumQueue = (tracks: [FoliaTrack], songs: [Song], notes: SleeveNotes)

    func catalogAlbum(title: String, artist: String, knownTitles: [String]) async -> AlbumQueue? {
        func key(_ text: String) -> String {
            let simplified = text.albumText.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? text.albumText
            return simplified.folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive], locale: nil)
                .components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
        }
        func artistKey(_ name: String) -> String {
            let value = key(name)
            // 同一歌手在不同地区的署名，不能靠标题推断歌手身份。
            if ["jaychou", "周杰伦jaychou", "jaychou周杰伦"].contains(value) { return "周杰伦" }
            return ["davidtao", "陶喆davidtao", "davidtao陶喆"].contains(value) ? "陶喆" : value
        }
        func base(_ value: String) -> String {
            for suffix in ["同名专辑", "同名專輯"] where value.hasSuffix(suffix) {
                return String(value.dropLast(suffix.count))
            }
            return value
        }
        func hasLatin(_ value: String) -> Bool {
            value.rangeOfCharacter(from: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz")) != nil
        }
        let target = key(title), singer = artistKey(artist)
        func trackKey(_ title: String) -> String {
            let stripped = title.replacingOccurrences(
                of: #"(?:\s*[（(【\[][^()（）【】\[\]]*[）)】\]])+\s*$"#,
                with: "", options: .regularExpression)
            let value = key(stripped)
            return value.isEmpty ? key(title) : value
        }
        let known = Set(knownTitles.map(trackKey).filter { !$0.isEmpty })
        Breadcrumbs.log("am.album.catalog.begin title=\(title) artist=\(artist) known=\(known.count)")
        guard !singer.isEmpty, !target.isEmpty || !known.isEmpty else {
            Breadcrumbs.log("am.album.catalog.skip artistEmpty=\(singer.isEmpty) known=\(known.count)")
            return nil
        }
        let stem = base(target)
        let selfTitled = stem != target || artistKey(stem) == singer
        func score(_ album: Album) -> Int {
            guard artistKey(album.artistName) == singer else { return 0 }
            let name = key(album.title)
            guard !name.isEmpty else { return 0 }
            if name == target { return 4 }
            if !target.isEmpty && ["single","宣传曲","单曲"].contains(where:{ name == target + $0 }) { return 3 }
            let other = base(name)
            if (!stem.isEmpty && stem == other) || (selfTitled && artistKey(other) == singer) { return 3 }
            if !stem.isEmpty && !other.isEmpty && (stem.contains(other) || other.contains(stem)) { return 2 }
            return hasLatin(name) || hasLatin(target) ? 1 : 0
        }

        var albums: [Album] = []
        var seen = Set<MusicItemID>()
        let terms = selfTitled ? [artist.albumText, title.albumText + " " + artist.albumText]
                               : [title.albumText + " " + artist.albumText, artist.albumText]
        for term in terms {
            guard !Task.isCancelled else { return nil }
            do {
                var search = MusicCatalogSearchRequest(term: term, types: [Album.self])
                search.limit = 25
                let results = try await search.response()
                albums.append(contentsOf: results.albums.filter { seen.insert($0.id).inserted })
            } catch { Breadcrumbs.log("am.album.catalog.failed \(error.localizedDescription)") }
        }
        let candidates = albums.map { album in
            let rank = score(album)
            Breadcrumbs.log("am.album.catalog.hit id=\(album.id) title=\(album.title) artist=\(album.artistName) rank=\(rank)")
            return (album: album, score: rank)
        }
            .filter { $0.score > 0 }.sorted { $0.score > $1.score }
        Breadcrumbs.log("am.album.catalog candidates=\(candidates.count) known=\(known.count)")
        var best: (album: Album, songs: [Song], score: Int)?
        var uncertain: [MusicItemID:(album: Album, songs: [Song], score: Int)] = [:]
        func consider(_ album: Album, rank: Int, route: String, sourceID: MusicItemID? = nil) async {
            do {
                let expanded = try await album.with([.tracks])
                guard var batch = expanded.tracks else {
                    Breadcrumbs.log("am.album.candidate.noTracks route=\(route) id=\(album.id)")
                    return
                }
                var items = Array(batch)
                while batch.hasNextBatch {
                    guard !Task.isCancelled, let next = try await batch.nextBatch(limit:nil) else { return }
                    batch = next
                    items.append(contentsOf: next)
                }
                let songs = items.compactMap { item -> Song? in
                    if case .song(let song) = item { return song }
                    return nil
                }
                let overlap = known.intersection(songs.map { trackKey($0.title) }).count
                let expected = max(expanded.trackCount ?? 0,album.trackCount ?? 0)
                Breadcrumbs.log("am.album.candidate route=\(route) id=\(album.id) title=\(album.title) artist=\(album.artistName) overlap=\(overlap) songs=\(songs.count) items=\(items.count)/\(expected)")
                let exact = !target.isEmpty && key(album.title) == target && artistKey(album.artistName) == singer
                guard items.count >= expected, !songs.isEmpty, exact || overlap > 0 else { return }
                if !exact, let sourceID, !songs.contains(where: { $0.id == sourceID }) {
                    Breadcrumbs.log("am.album.candidate.missingSong id=\(album.id) song=\(sourceID)")
                    return
                }
                let single = album.isSingle == true || ["single","宣传曲","单曲"].contains { key(album.title).hasSuffix($0) }
                guard exact || songs.count > 1 || (single && known.count == 1 && (rank >= 3 || target.isEmpty)) else { return }
                if rank < 3 && overlap < 2 {
                    guard route == "song" else { return }
                    if rank < 2 {
                        uncertain[album.id] = (album,songs,rank)
                        return
                    }
                }
                if rank > (best?.score ?? 0) || (rank == best?.score && songs.count > (best?.songs.count ?? 0)) {
                    best = (album,songs,rank)
                }
            } catch {
                Breadcrumbs.log("am.album.candidate.failed id=\(album.id) error=\(error.localizedDescription)")
            }
        }
        for candidate in candidates {
            guard !Task.isCancelled else { return nil }
            if let match = best, match.score > candidate.score { break }
            if candidate.score < 3 && known.count == 1 { continue }
            await consider(candidate.album,rank:candidate.score,route:"album")
        }
        let trySongs = best == nil && !known.isEmpty
        Breadcrumbs.log("am.album.song.route run=\(trySongs) albumMatched=\(best != nil) known=\(known.count)")
        if trySongs {
            var checked = Set<MusicItemID>()
            var searched = Set<String>()
            let names = knownTitles.filter {
                let normalized = trackKey($0)
                return !normalized.isEmpty && searched.insert(normalized).inserted
            }.prefix(3)
            for (name,term) in names.flatMap({ [($0,$0), ($0,artist+" "+$0)] }) {
                guard !Task.isCancelled else { return nil }
                do {
                    Breadcrumbs.log("am.album.song.search term=\(term) artist=\(artist) target=\(title)")
                    var search = MusicCatalogSearchRequest(term:term,types:[Song.self])
                    search.limit = 25
                    let response = try await search.response()
                    Breadcrumbs.log("am.album.song.results count=\(response.songs.count)")
                    for song in response.songs {
                        guard !Task.isCancelled else { return nil }
                        let sameTitle = trackKey(song.title) == trackKey(name)
                        let sameArtist = artistKey(song.artistName) == singer
                        Breadcrumbs.log("am.album.song.hit id=\(song.id) title=\(song.title) artist=\(song.artistName) album=\(song.albumTitle ?? "") titleOK=\(sameTitle) artistOK=\(sameArtist)")
                        let sameRelease = !target.isEmpty && key(song.albumTitle ?? "") == target
                        guard sameTitle, sameArtist || sameRelease else { continue }
                        do {
                            let detail = try await song.with([.albums])
                            Breadcrumbs.log("am.album.song.albums id=\(song.id) count=\(detail.albums?.count ?? 0)")
                            guard let records = detail.albums else { continue }
                            for record in records where !checked.contains(record.id) {
                                guard !Task.isCancelled else { return nil }
                                // A compilation can credit a different artist. Verify the actual song ID.
                                let sameAlbum = !target.isEmpty && key(record.title) == target
                                guard sameArtist || (sameAlbum && artistKey(record.artistName) == singer) else {
                                    Breadcrumbs.log("am.album.song.artistMismatch id=\(record.id) artist=\(record.artistName)")
                                    continue
                                }
                                let rank = sameAlbum ? 4 : max(1,score(record))
                                Breadcrumbs.log("am.album.song.expand song=\(song.id) id=\(record.id) title=\(record.title) artist=\(record.artistName) rank=\(rank)")
                                if seen.insert(record.id).inserted { albums.append(record) }
                                await consider(record,rank:rank,route:"song",sourceID:song.id)
                                if uncertain[record.id] != nil || best?.album.id == record.id {
                                    checked.insert(record.id)
                                }
                            }
                        } catch {
                            Breadcrumbs.log("am.album.song.albums.failed id=\(song.id) error=\(error.localizedDescription)")
                        }
                    }
                } catch { Breadcrumbs.log("am.album.song.failed \(error.localizedDescription)") }
                if best != nil { break }
            }
        }
        if best == nil && uncertain.count == 1 { best = uncertain.values.first }
        guard let winner = best else {
            Breadcrumbs.log("am.album.catalog.fallback candidates=\(candidates.count) uncertain=\(uncertain.count) selected=none")
            return nil
        }
        let album = winner.album
        let cover = storeArtworkURL(album.artwork,detail:true)
        let tracks = winner.songs.map { song in
            FoliaTrack(id: "am_\(song.id.rawValue)", sourceType: .appleMusic,
                       title: song.title, artist: song.artistName, album: album.title,
                       duration: song.duration ?? 0,
                       artworkURL: cover ?? storeArtworkURL(song.artwork))
        }
        Breadcrumbs.log("am.play prepare selected=\(album.id) candidates=\(candidates.count) score=\(winner.score) playable=\(tracks.count)")
        var notes = await sleeveDetails(album, related: albums)
        var composers = Set<String>()
        notes.composers = winner.songs.compactMap { $0.composerName }.filter {
            !$0.isEmpty && composers.insert($0).inserted
        }
        return (tracks, winner.songs, notes)
    }

    /// 点卡：取集合曲目，组 FoliaTrack 队列并备好系统队列。
    /// 返回 nil 表示取曲失败或集合无可播曲目（调用方给提示）。
    func preparePlayback(wallId: String) async
        -> AlbumQueue? {
        do {
            // v1.10 本地我喜欢：按 LikesStore id 逐首现取。
            if wallId == "store_liked" {
                var foliaTracks: [FoliaTrack] = []
                var likedSongs: [Song] = []
                let ids = UserDefaults.standard
                    .stringArray(forKey: "folia.likedTrackIds") ?? []
                for entryId in ids {
                    if let song = await StoreLikePlus
                        .fetchSong(entryId: entryId) {
                        likedSongs.append(song)
                        foliaTracks.append(FoliaTrack(
                            id: "am_\(song.id.rawValue)",
                            sourceType: .appleMusic,
                            title: song.title,
                            artist: song.artistName,
                            album: song.albumTitle ?? "",
                            duration: song.duration ?? 0,
                            artworkURL: storeArtworkURL(song.artwork)))
                    }
                }
                Breadcrumbs.log("store.likeplus liked prepare "
                    + "ids=\(ids.count) playable=\(foliaTracks.count)")
                guard !foliaTracks.isEmpty else { return nil }
                return (foliaTracks, likedSongs, SleeveNotes())
            }
            if let selected = songsByWallId[wallId] {
                let related = librarySongsOrdered.filter {
                    $0.id != selected.id && selected.albumTitle?.isEmpty == false &&
                    $0.albumTitle == selected.albumTitle && $0.artistName == selected.artistName
                }
                let songs = [selected] + related
                if let queue = await catalogAlbum(title: selected.albumTitle ?? "", artist: selected.artistName,
                                                  knownTitles: songs.map(\.title)) {
                    return queue
                }
                var notes = SleeveNotes()
                notes.fallback = true
                return (songs.map { song in
                    FoliaTrack(id: "am_\(song.id.rawValue)", sourceType: .appleMusic,
                               title: song.title, artist: song.artistName,
                               album: song.albumTitle ?? "", duration: song.duration ?? 0,
                               artworkURL: storeArtworkURL(song.artwork))
                }, songs, notes)
            }
            let tracks: [Track]
            var notes = SleeveNotes()
            if let album = albumsByWallId[wallId] {
                var libraryTracks: [Track] = []
                if var page = try await album.with([.tracks]).tracks {
                    libraryTracks.append(contentsOf:page)
                    while page.hasNextBatch, let next = try await page.nextBatch(limit:nil) {
                        libraryTracks.append(contentsOf:next)
                        page = next
                    }
                }
                tracks = libraryTracks
                let knownTitles = tracks.compactMap { track -> String? in
                    if case .song(let song) = track { return song.title }
                    return nil
                }
                if let queue = await catalogAlbum(title: album.title, artist: album.artistName,
                                                  knownTitles: knownTitles) {
                    return queue
                }
                notes = await sleeveDetails(album)
                notes.fallback = true
            } else if let playlist = playlistsByWallId[wallId] {
                tracks = Array(try await playlist.with([.tracks]).tracks ?? [])
            } else {
                Breadcrumbs.log("am.play unknown wallId=\(wallId)")
                return nil
            }
            var foliaTracks: [FoliaTrack] = []
            var songs: [Song] = []
            for track in tracks {
                guard case .song(let song) = track else { continue }
                songs.append(song)
                foliaTracks.append(FoliaTrack(
                    id: "am_\(song.id.rawValue)",
                    sourceType: .appleMusic,
                    title: song.title,
                    artist: song.artistName,
                    album: song.albumTitle ?? "",
                    duration: song.duration ?? 0,
                    artworkURL: storeArtworkURL(song.artwork)
                        ?? StoreMediaCover.fileURL(
                            image: StoreMediaCover.image(
                                songTitle: song.title,
                                artist: song.artistName),
                            cacheKey: "song|" + song.title + "|"
                                + song.artistName)))
            }
            Breadcrumbs.log("am.play prepare wallId=\(wallId)"
                + " tracks=\(tracks.count) playable=\(foliaTracks.count)"
                + " canPlay=\(canPlayCatalog ? 1 : 0)")
            guard !foliaTracks.isEmpty else { return nil }
            return (foliaTracks, songs, notes)
        } catch {
            Breadcrumbs.log("am.play prepare failed error=\(error.localizedDescription)")
            return nil
        }
    }

    var catalogPlayable: Bool { canPlayCatalog }

    /// v1.9 搜索集合登记：Catalog/资料库搜到的专辑/歌单
    /// 登记进墙 id 表，歌单页 preparePlayback 同通路取曲。
    func registerSearchAlbum(_ album: Album) {
        albumsByWallId["am_album_\(album.id.rawValue)"] = album
    }
    func registerSearchPlaylist(_ playlist: Playlist) {
        playlistsByWallId["am_playlist_\(playlist.id.rawValue)"] = playlist
    }

    /// v1.12 黑胶墙真封面兜底：条目 picUrl 缺失/本地图
    /// miss 时按标题+艺人搜 Catalog 专辑/单曲取封面图。
    private var catalogCoverURLs: [String: URL] = [:]
    func catalogCover(title: String, artist: String) async -> UIImage? {
        let key = title + "|" + artist
        if let hit = catalogCoverURLs[key] {
            if let art = await NativeCoverLoader.shared.image(for:hit.absoluteString,tier:1200) { return art }
            catalogCoverURLs[key] = nil
        }
        guard canPlayCatalog else { return nil }
        var req = MusicCatalogSearchRequest(
            term: title + " " + artist, types: [Album.self, Song.self])
        req.limit = 5
        guard let resp = try? await req.response() else { return nil }
        let album = resp.albums.first {
            $0.title.localizedCaseInsensitiveContains(title)
                || title.localizedCaseInsensitiveContains($0.title)
        } ?? resp.albums.first
        let song = resp.songs.first {
            $0.title.localizedCaseInsensitiveContains(title)
                || title.localizedCaseInsensitiveContains($0.title)
        } ?? resp.songs.first
        guard let url = storeArtworkURL(album?.artwork)
                ?? storeArtworkURL(song?.artwork),
              url.scheme == "https",
              let image = await NativeCoverLoader.shared.image(for:url.absoluteString,tier:1200) else { return nil }
        catalogCoverURLs[key] = url
        Breadcrumbs.log("store.vinylwall catalog-cover hit title=\(title)")
        return image
    }
}

/// 系统播放桥：SystemMusicPlayer 的状态镜像进 PlaybackEngine
/// 发布面（胶囊播放台 / 舞台时钟只认引擎），队列下标镜像回
/// QueueManager。本地播放与 Apple Music 互斥：任一侧起播，
/// 另一侧暂停。
final class AppleMusicBridge {

    static let shared = AppleMusicBridge()

    private let player = SystemMusicPlayer.shared
    /// 当前备好的系统队列（与 QueueManager 队列同序）。
    private var preparedSongs: [Song] = []
    private var preparedCollectionId: String?
    private var pollTimer: Timer?
    private var mirroredTrackId: String?
    /// v1.8 自动下一首判读：上一拍镜像曲的进度/时长，曲目
    /// 切换时若上一拍已近曲终＝系统队列自然推进（auto-next），
    /// 与手动 skip 区分落日志。
    private var lastPollTime: TimeInterval = 0
    private var lastPollDuration: TimeInterval = 0
    private(set) var isActive = false

    private init() {}

    // MARK: 起播

    /// 点卡起播：备队列 → QueueManager.setQueue（胶囊/队列页
    /// 数据面）→ loadTrackAtCurrentIndex 回调 handleLoad 真起播。
    func playCollection(wallId: String, tracks: [FoliaTrack],
                        songs: [Song], startingAt: Int = 0) {
        preparedSongs = songs
        preparedCollectionId = wallId
        let start = min(max(startingAt, 0), max(tracks.count - 1, 0))
        Breadcrumbs.log("am.bridge playCollection id=\(wallId) n=\(songs.count) start=\(start)")
        QueueManager.shared.setQueue(tracks, startingAt: start,
                                     source: "apple-music")
    }

    /// QueueManager 装载 Apple Music 曲目时的落点（主线程）。
    /// 系统队列已备且目标曲在备队内：按下标重建系统队列起播；
    /// 无备队（冷启恢复的快照队列）：只立镜像暂停态，不假装
    /// 能播，用户点卡重进即可。
    func handleLoad(track: FoliaTrack, index: Int) {
        let engine = PlaybackEngine.shared
        guard preparedCollectionId != nil,
              preparedSongs.indices.contains(index) else {
            Breadcrumbs.log("am.bridge load no-prepared track=\(track.id)")
            isActive = true
            engine.beginExternalPlayback(track: track)
            fetchArtwork(for: track)
            engine.updateExternalPlayback(state: .paused, time: 0,
                                          duration: track.duration)
            startPolling()
            return
        }
        isActive = true
        engine.beginExternalPlayback(track: track)
        fetchArtwork(for: track)
        startPolling()
        syncPlayMode()
        let songs = preparedSongs
        Task { @MainActor in
            do {
                player.queue = SystemMusicPlayer.Queue(
                    for: songs, startingAt: songs[index])
                try await player.prepareToPlay()
                try await player.play()
                Breadcrumbs.log("am.bridge playing index=\(index) track=\(track.id)")
            } catch {
                NotificationCenter.default.post(name:StorePrefs.playFailed,object:nil)
                Breadcrumbs.log("am.bridge play failed error=\(error.localizedDescription)")
                engine.updateExternalPlayback(state: .paused, time: 0,
                                              duration: track.duration)
            }
        }
    }

    // MARK: 意图（胶囊 / 引擎路由进来）

    func play() {
        Task { @MainActor in
            do { try await player.play() } catch {
                Breadcrumbs.log("am.bridge play intent failed error=\(error.localizedDescription)")
            }
        }
    }

    func pause() { player.pause() }

    func togglePlayPause() {
        if player.state.playbackStatus == .playing {
            player.pause()
        } else {
            play()
        }
    }

    func seek(to seconds: TimeInterval) {
        player.playbackTime = seconds
        PlaybackEngine.shared.updateExternalPlayback(
            state: mirroredState(), time: seconds,
            duration: PlaybackEngine.shared.duration)
    }

    /// v1.8 自动下一首：系统队列本就整队备好（handleLoad 以
    /// 全部 songs 建 Queue），一首播完系统自动推进——真通路
    /// 是系统队列推进、自管只镜像。但系统默认 repeat/shuffle
    /// 不认我方 playMode：loopAll 队尾不绕回、repeatOne 照
    /// 样进下一首、shuffle 顺序播。此处把 playMode 同步进
    /// 系统播放器（起播时＋每拍轮询比对，播放台/设置改模式
    /// 当拍生效），自动推进即尊重现有模式。
    func syncPlayMode() {
        let mode = QueueManager.shared.playMode
        let repeatMode: MusicKit.MusicPlayer.RepeatMode
        let shuffleMode: MusicKit.MusicPlayer.ShuffleMode
        // v1.13 批注：下一首随机不重复——除单曲循环外，
        // 系统队列恒 shuffle+repeatAll，手动/自动下一首均随机。
        switch mode {
        case .repeatOne: repeatMode = .one; shuffleMode = .off
        default: repeatMode = .all; shuffleMode = .songs
        }
        if player.state.repeatMode != repeatMode
            || player.state.shuffleMode != shuffleMode {
            player.state.repeatMode = repeatMode
            player.state.shuffleMode = shuffleMode
            Breadcrumbs.log("store.auto-next mode-sync mode=\(mode.rawValue)")
        }
    }

    func skipNext() {
        Task { @MainActor in
            do { try await player.skipToNextEntry() } catch {
                Breadcrumbs.log("am.bridge next failed error=\(error.localizedDescription)")
            }
        }
    }

    func skipPrevious() {
        // 与内测版同口径：>5 秒先回开头。
        if player.playbackTime > 5 {
            player.playbackTime = 0
            return
        }
        Task { @MainActor in
            do { try await player.skipToPreviousEntry() } catch {
                Breadcrumbs.log("am.bridge prev failed error=\(error.localizedDescription)")
            }
        }
    }

    /// 本地播放接管时暂停系统播放器并撤镜像（引擎 load 调用）。
    func pauseForLocalPlayback() {
        guard isActive else { return }
        player.pause()
        stopPolling()
        isActive = false
        mirroredTrackId = nil
        Breadcrumbs.log("am.bridge paused for local")
    }

    // MARK: 状态镜像

    private func startPolling() {
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.pollOnce()
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func mirroredState() -> PlaybackState {
        switch player.state.playbackStatus {
        case .playing: return .playing
        case .seekingForward, .seekingBackward: return .waiting
        default: return .paused
        }
    }

    /// 0.25s 一拍：当前曲身份 → 队列下标 + 引擎镜像（曲名/
    /// 歌手/封面/进度/播放态）。系统侧切歌（锁屏、音乐 App、
    /// 自然播完推进）都经此路同步回来。
    private func pollOnce() {
        guard isActive else { return }
        syncPlayMode()
        let queue = QueueManager.shared
        guard let entry = player.queue.currentEntry else {
            // 系统队列被外部清空/换掉：镜像落暂停，不抢。
            PlaybackEngine.shared.updateExternalPlayback(
                state: .paused,
                time: PlaybackEngine.shared.currentTime,
                duration: PlaybackEngine.shared.duration)
            return
        }
        let trackId = "am_\(entry.id)"
        if trackId != mirroredTrackId {
            // v1.8：上一拍近曲终（差 ≤2.5s）且非首曲＝系统
            // 队列自然推进的自动下一首，落 auto-next 事件；
            // repeatOne 同曲重播 trackId 不变，由进度回落判读。
            if let prev = mirroredTrackId, lastPollDuration > 0,
               lastPollTime >= lastPollDuration - 2.5 {
                Breadcrumbs.log("store.auto-next from=\(prev) to=\(trackId)"
                    + " qn=\(queue.queue.count)"
                    + " mode=\(QueueManager.shared.playMode.rawValue)")
            }
            mirroredTrackId = trackId
            // entry.id 与曲目 id 对不上时按标题+艺人兜底匹配。
            let matchedIndex = queue.queue.firstIndex(where: { $0.id == trackId })
                ?? queue.queue.firstIndex(where: {
                    $0.title == entry.title && $0.artist == (entry.subtitle ?? "")
                })
            if let index = matchedIndex {
                queue.syncExternalCurrentIndex(index)
                let track = queue.queue[index]
                PlaybackEngine.shared.beginExternalPlayback(track: track)
                fetchArtwork(for: track)
            } else {
                // 系统在播的不是我方队列里的歌（用户在音乐 App
                // 换了内容）：镜像条目元数据，下标不动。
                let track = FoliaTrack(
                    id: trackId, sourceType: .appleMusic,
                    title: entry.title, artist: entry.subtitle ?? "",
                    album: "",
                    duration: 0,
                    artworkURL: storeArtworkURL(entry.artwork))
                PlaybackEngine.shared.beginExternalPlayback(track: track)
                fetchArtwork(for: track)
            }
            Breadcrumbs.log("am.bridge mirror track=\(trackId)")
        }
        let duration = PlaybackEngine.shared.currentTrack?.duration ?? 0
        if QueueManager.shared.playMode == .repeatOne,
           lastPollDuration > 0,
           lastPollTime >= lastPollDuration - 2.5,
           player.playbackTime < 2 {
            Breadcrumbs.log("store.auto-next repeat-one track=\(trackId)")
        }
        lastPollTime = player.playbackTime
        lastPollDuration = duration
        PlaybackEngine.shared.updateExternalPlayback(
            state: mirroredState(),
            time: player.playbackTime,
            duration: duration)
    }

    private func fetchArtwork(for track: FoliaTrack) {
        let url = track.artworkURL
        Task.detached(priority: .utility) {
            var image: UIImage?
            var via = "none"
            if let url, url.isFileURL {
                image = (try? Data(contentsOf: url)).flatMap(UIImage.init(data:))
                via = "file"
            } else if let url {
                do {
                    let (data, resp) = try await URLSession.shared.data(from: url)
                    let status = (resp as? HTTPURLResponse)?.statusCode ?? -1
                    image = UIImage(data: data)
                    via = "http"
                    Breadcrumbs.log("am.cover2 deck-fetch status=\(status)"
                        + " bytes=\(data.count) decoded=\(image != nil ? 1 : 0)"
                        + " host=\(url.host ?? "?")")
                } catch {
                    Breadcrumbs.log("am.cover2 deck-fetch error="
                        + "\((error as NSError).code) host=\(url.host ?? "?")")
                }
            } else {
                Breadcrumbs.log("am.cover2 deck-fetch url=nil track=\(track.id)")
            }
            if image == nil {
                image = StoreMediaCover.image(songTitle: track.title,
                                              artist: track.artist)
                if image != nil { via = "mediaplayer" }
            }
            guard let image else {
                Breadcrumbs.log("am.cover2 deck-cover none track=\(track.id)")
                return
            }
            Breadcrumbs.log("am.cover2 deck-cover ok via=\(via)")
            await MainActor.run {
                // 曲已切走则不回填旧封面。
                guard PlaybackEngine.shared.currentTrack?.id == track.id
                else { return }
                PlaybackEngine.shared.setExternalArtwork(image)
            }
        }
    }
}
#endif
