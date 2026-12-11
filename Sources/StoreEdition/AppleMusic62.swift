#if STORE_EDITION
import Foundation
import MusicKit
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


/// Artwork URL 规范化（v1.4 封面修复）：资料库 Artwork 的
/// maximumWidth 常小于 1024，url(width:height:) 超上限返回
/// nil（墙面全占位图根因候选一）；个别条目模板 {w}x{h} 未
/// 替换时 URL(string:) 直接 nil（候选二）。钳到上限内逐档
/// 降级取 URL，模板残留手动替换，取不到落面包屑。
func storeArtworkURL(_ artwork: Artwork?) -> URL? {
    guard let artwork else {
        Breadcrumbs.log("am.artwork nil-artwork")
        return nil
    }
    let maxW = artwork.maximumWidth ?? 1024
    let maxH = artwork.maximumHeight ?? 1024
    for side in [1024, 600, 512, 300] {
        let w = min(side, maxW), h = min(side, maxH)
        guard w > 0, h > 0 else { continue }
        if let url = artwork.url(width: w, height: h) {
            return storeFixedArtworkURL(url, width: w, height: h)
        }
    }
    Breadcrumbs.log("am.artwork url-nil max=\(maxW)x\(maxH)")
    return nil
}

func storeFixedArtworkURL(_ url: URL, width: Int, height: Int) -> URL? {
    var str = url.absoluteString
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
/// Artwork 大图（1024，海报/舞台不放大缩略图）。
final class AppleMusicService {

    static let shared = AppleMusicService()

    private(set) var state: StoreMusicState = .loading
    /// 墙 id → MusicKit 集合本体（点卡播放时取曲目）。
    private var albumsByWallId: [String: Album] = [:]
    private var playlistsByWallId: [String: Playlist] = [:]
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
            let albums = try await albumsResponse
            let playlists = try await playlistsResponse
            Breadcrumbs.log("am.library albums=\(albums.count)"
                + " playlists=\(playlists.count)")

            albumsByWallId = Dictionary(uniqueKeysWithValues:
                albums.map { ("am_album_\($0.id.rawValue)", $0) })
            playlistsByWallId = Dictionary(uniqueKeysWithValues:
                playlists.map { ("am_playlist_\($0.id.rawValue)", $0) })

            var summaries: [NativePlaylistSummary] = []
            summaries += albums.map { album in
                NativePlaylistSummary(
                    id: "am_album_\(album.id.rawValue)",
                    name: album.title,
                    coverUrl: storeArtworkURL(album.artwork)?.absoluteString,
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
                    coverUrl: storeArtworkURL(playlist.artwork)?.absoluteString,
                    trackCount: 0,
                    playCount: 0,
                    specialType: 0,
                    creatorId: nil,
                    creatorName: playlist.curatorName)
            }
            let withCover = summaries.filter { $0.coverUrl != nil }.count
            Breadcrumbs.log("am.artwork summaries=\(summaries.count)"
                + " withCover=\(withCover) sampleHost="
                + "\(summaries.first?.coverUrl.flatMap { URL(string: $0)?.host } ?? "nil")")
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
        return status
    }

    private static func fetchAlbums() async throws -> [Album] {
        var request = MusicLibraryRequest<Album>()
        request.limit = 200
        let response = try await request.response()
        return Array(response.items)
    }

    private static func fetchPlaylists() async throws -> [Playlist] {
        var request = MusicLibraryRequest<Playlist>()
        request.limit = 200
        let response = try await request.response()
        return Array(response.items)
    }

    /// 点卡：取集合曲目，组 FoliaTrack 队列并备好系统队列。
    /// 返回 nil 表示取曲失败或集合无可播曲目（调用方给提示）。
    func preparePlayback(wallId: String) async
        -> (tracks: [FoliaTrack], songs: [Song])? {
        do {
            let tracks: [Track]
            if let album = albumsByWallId[wallId] {
                tracks = Array(try await album.with([.tracks]).tracks ?? [])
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
                    artworkURL: storeArtworkURL(song.artwork)))
            }
            Breadcrumbs.log("am.play prepare wallId=\(wallId)"
                + " tracks=\(tracks.count) playable=\(foliaTracks.count)"
                + " canPlay=\(canPlayCatalog ? 1 : 0)")
            guard !foliaTracks.isEmpty else { return nil }
            return (foliaTracks, songs)
        } catch {
            Breadcrumbs.log("am.play prepare failed error=\(error.localizedDescription)")
            return nil
        }
    }

    var catalogPlayable: Bool { canPlayCatalog }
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
    private(set) var isActive = false

    private init() {}

    // MARK: 起播

    /// 点卡起播：备队列 → QueueManager.setQueue（胶囊/队列页
    /// 数据面）→ loadTrackAtCurrentIndex 回调 handleLoad 真起播。
    func playCollection(wallId: String, tracks: [FoliaTrack], songs: [Song]) {
        preparedSongs = songs
        preparedCollectionId = wallId
        Breadcrumbs.log("am.bridge playCollection id=\(wallId) n=\(songs.count)")
        QueueManager.shared.setQueue(tracks, startingAt: 0, source: "apple-music")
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
            engine.updateExternalPlayback(state: .paused, time: 0,
                                          duration: track.duration)
            startPolling()
            return
        }
        isActive = true
        engine.beginExternalPlayback(track: track)
        startPolling()
        let songs = preparedSongs
        Task { @MainActor in
            do {
                player.queue = SystemMusicPlayer.Queue(
                    for: songs, startingAt: songs[index])
                try await player.prepareToPlay()
                try await player.play()
                Breadcrumbs.log("am.bridge playing index=\(index) track=\(track.id)")
            } catch {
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
        PlaybackEngine.shared.updateExternalPlayback(
            state: mirroredState(),
            time: player.playbackTime,
            duration: duration)
    }

    private func fetchArtwork(for track: FoliaTrack) {
        guard let url = track.artworkURL else { return }
        Task.detached(priority: .utility) {
            guard let (data, resp) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else {
                Breadcrumbs.log("am.artwork deck-fetch-fail host=\(url.host ?? "?")")
                return
            }
            Breadcrumbs.log("am.artwork deck-fetch-ok bytes=\(data.count)"
                + " status=\((resp as? HTTPURLResponse)?.statusCode ?? -1)")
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
