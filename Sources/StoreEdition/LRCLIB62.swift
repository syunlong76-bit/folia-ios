#if STORE_EDITION
import CryptoKit
import Foundation
import UIKit

/// 商店版 LRCLIB 取词（v1.3）。
///
/// 优先级（LyricRepository 商店分发组装，本文件只管
/// LRCLIB 一腿）：用户导入伴随 .lrc/.txt/.yrc 与内嵌歌词
/// （LocalLibrary62 既有通路）→ LRCLIB → 无词降级。
/// Apple Music 无歌词 API，LRCLIB 是商店版唯一在线词源；
/// 其 syncedLyrics 为逐行 LRC（无逐字戳），桥组 wlines
/// 时不带 words，网页侧 buildTimedWords 合成扫光
/// （审计 webeffect-split-audit §4 既有降级）。
///
/// 接口（LRCLIB 官方）：GET /api/get 精确匹配（歌名/歌手/
/// 专辑/时长秒取整），未命中或无 syncedLyrics 再
/// /api/search 按时长最接近且有 syncedLyrics 者取。
/// 只带通用 User-Agent，不带任何用户标识/cookie。
/// 结果落盘缓存（含负缓存）防反复打接口；网络失败不落
/// 负缓存（仓库层 transient 负结果短 TTL 后可重试）。
enum LRCLIB62 {

    enum Outcome {
        /// 逐行同步歌词原文（LRC）。
        case hit(String)
        /// 源头无词（404 / 无 syncedLyrics / 时长对不上）。
        case miss
        /// 网络/服务端失败（可重试，不落负缓存）。
        case error
    }

    /// 正缓存 30 天（歌词文本稳定）；负缓存 7 天（LRCLIB
    /// 后补词不至于被钉死太久，又不反复打接口）。
    private static let positiveTTL: TimeInterval = 30 * 24 * 3600
    private static let negativeTTL: TimeInterval = 7 * 24 * 3600
    /// search 兜底的时长容差：差超过此值视为另一版本
    /// （live/混音），宁可无词不贴错词。
    private static let searchDurationTolerance: TimeInterval = 15

    private struct CacheRecord: Codable {
        /// nil = 负缓存（源头无词）。
        var lyrics: String?
        var fetchedAt: TimeInterval
    }

    private struct Record: Decodable {
        var duration: Double?
        var instrumental: Bool?
        var syncedLyrics: String?
    }

    // 在途合并：同曲并发只发一次请求（仓库层已有同
    // songId 合并，此处再兜一层同元数据不同 id 的情形）。
    private static let lock = NSLock()
    private static var inFlight: [String: Task<Outcome, Never>] = [:]

    static func syncedLyrics(track: FoliaTrack) async -> Outcome {
        // v1.9：在线歌词可关停（设置→特效→在线歌词），
        // 关停后不直连、不读在线缓存，只走本地歌词通路。
        guard StorePrefs.bool("lyricOnline", true) else {
            Breadcrumbs.log("lrclib.disabled track=\(track.id)")
            return .miss
        }
        let key = cacheKey(track: track)
        if let cached = readCache(key: key) {
            Breadcrumbs.log("lrclib.cache track=\(track.id)"
                + " hit=\(cached.lyrics != nil ? 1 : 0)")
            if let lyrics = cached.lyrics { return .hit(lyrics) }
            return .miss
        }
        lock.lock()
        if let existing = inFlight[key] {
            lock.unlock()
            return await existing.value
        }
        let task = Task<Outcome, Never> {
            let outcome = await fetch(track: track)
            switch outcome {
            case .hit(let lyrics):
                writeCache(key: key, lyrics: lyrics)
            case .miss:
                writeCache(key: key, lyrics: nil)
            case .error:
                break
            }
            Self.lock.lock()
            Self.inFlight[key] = nil
            Self.lock.unlock()
            return outcome
        }
        inFlight[key] = task
        lock.unlock()
        return await task.value
    }

    // MARK: - 取数

    private static func fetch(track: FoliaTrack) async -> Outcome {
        // 第一腿：/api/get 精确匹配。
        var getItems = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist),
        ]
        if !track.album.isEmpty {
            getItems.append(URLQueryItem(name: "album_name",
                                         value: track.album))
        }
        if track.duration > 0 {
            getItems.append(URLQueryItem(
                name: "duration",
                value: String(Int(track.duration.rounded()))))
        }
        switch await request(path: "/api/get", items: getItems) {
        case .record(let record):
            if let lyrics = usableSynced(record) {
                Breadcrumbs.log("lrclib.hit track=\(track.id) via=get"
                    + " chars=\(lyrics.count)")
                return .hit(lyrics)
            }
            // 命中曲目但无同步词（纯音乐/只有 plainLyrics）：
            // 落到 search 看有无带词版本。
        case .notFound:
            break
        case .failed(let status):
            Breadcrumbs.log("lrclib.error track=\(track.id) leg=get"
                + " status=\(status)")
            return .error
        }

        // 第二腿：/api/search，取时长最接近且有同步词者。
        let searchItems = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist),
        ]
        switch await requestList(path: "/api/search", items: searchItems) {
        case .records(let records):
            let candidates = records.compactMap { record -> (String, Double)? in
                guard let lyrics = usableSynced(record) else { return nil }
                let delta = track.duration > 0
                    ? abs((record.duration ?? 0) - track.duration)
                    : 0
                return (lyrics, delta)
            }
            guard let best = candidates.min(by: { $0.1 < $1.1 }),
                  track.duration <= 0
                    || best.1 <= searchDurationTolerance else {
                Breadcrumbs.log("lrclib.miss track=\(track.id)"
                    + " candidates=\(candidates.count)")
                return .miss
            }
            Breadcrumbs.log("lrclib.hit track=\(track.id) via=search"
                + " delta=\(String(format: "%.1f", best.1))"
                + " chars=\(best.0.count)")
            return .hit(best.0)
        case .notFound:
            Breadcrumbs.log("lrclib.miss track=\(track.id) candidates=0")
            return .miss
        case .failed(let status):
            Breadcrumbs.log("lrclib.error track=\(track.id) leg=search"
                + " status=\(status)")
            return .error
        }
    }

    private static func usableSynced(_ record: Record) -> String? {
        guard record.instrumental != true,
              let lyrics = record.syncedLyrics?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !lyrics.isEmpty else { return nil }
        return lyrics
    }

    private enum SingleResult {
        case record(Record)
        case notFound
        case failed(Int)
    }

    private enum ListResult {
        case records([Record])
        case notFound
        case failed(Int)
    }

    private static func request(path: String,
                                items: [URLQueryItem]) async -> SingleResult {
        guard let data = await perform(path: path, items: items) else {
            return .failed(-1)
        }
        switch data {
        case .notFound:
            return .notFound
        case .failed(let status):
            return .failed(status)
        case .body(let body):
            guard let record = try? JSONDecoder().decode(Record.self,
                                                         from: body) else {
                return .failed(-2)
            }
            return .record(record)
        }
    }

    private static func requestList(path: String,
                                    items: [URLQueryItem]) async -> ListResult {
        guard let data = await perform(path: path, items: items) else {
            return .failed(-1)
        }
        switch data {
        case .notFound:
            return .notFound
        case .failed(let status):
            return .failed(status)
        case .body(let body):
            guard let records = try? JSONDecoder().decode([Record].self,
                                                          from: body) else {
                return .failed(-2)
            }
            return .records(records)
        }
    }

    private enum RawResult {
        case body(Data)
        case notFound
        case failed(Int)
    }

    /// nil 仅在 URL 组装失败时（入参恒为常量基址＋查询项，
    /// 实际不可达）；网络失败归 .failed(-1)。
    private static func perform(path: String,
                                items: [URLQueryItem]) async -> RawResult? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "lrclib.net"
        components.path = path
        components.queryItems = items
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("Virelai/3.7 (iOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            if status == 404 { return .notFound }
            guard status == 200 else { return .failed(status) }
            return .body(data)
        } catch {
            return .failed(-1)
        }
    }

    // MARK: - 磁盘缓存

    private static var cacheDir: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory,
                                           in: .userDomainMask)[0]
            .appendingPathComponent("LRCLIB62", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func cacheKey(track: FoliaTrack) -> String {
        let raw = [track.title, track.artist, track.album,
                   String(Int(track.duration.rounded()))]
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .joined(separator: "|")
        return SHA256.hash(data: Data(raw.utf8))
            .map { String(format: "%02x", $0) }.joined()
    }

    private static func readCache(key: String) -> CacheRecord? {
        let url = cacheDir.appendingPathComponent("\(key).json")
        guard let data = try? Data(contentsOf: url),
              let record = try? JSONDecoder().decode(CacheRecord.self,
                                                     from: data) else {
            return nil
        }
        let ttl = record.lyrics != nil ? positiveTTL : negativeTTL
        guard Date().timeIntervalSince1970 - record.fetchedAt < ttl else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return record
    }

    private static func writeCache(key: String, lyrics: String?) {
        let record = CacheRecord(lyrics: lyrics,
                                 fetchedAt: Date().timeIntervalSince1970)
        guard let data = try? JSONEncoder().encode(record) else { return }
        try? data.write(to: cacheDir.appendingPathComponent("\(key).json"),
                        options: .atomic)
    }
}

/// 商店版网页特效封面落盘（v1.3）：artworkRef 必须是
/// WebView 可读的本地文件引用，不给远程 URL（离线与
/// 审核面，审计 §4）。Apple Music 封面下载后转 JPEG
/// 落 Caches/StoreWebArtwork，本地曲目封面（库内
/// art/ 文件，track.artworkURL 为 nil）经
/// LocalLibrary62.artworkImage 同样落盘；引用形如
/// /store-artwork/<sha256>.jpg，由 LocalServer 商店段
/// 静态服务（同源 127.0.0.1，网页 img 直接可读）。
enum StoreWebArtwork62 {

    static var directory: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory,
                                           in: .userDomainMask)[0]
            .appendingPathComponent("StoreWebArtwork", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static let lock = NSLock()
    /// 文件名 → 等待回调（主线程执行）；在途合并防重复下载。
    private static var waiters: [String: [() -> Void]] = [:]

    private static func fileName(for track: FoliaTrack) -> String {
        // 远程封面把 URL 入哈希：同曲换封面 URL 不吃旧图；
        // 本地封面以曲目 id 为准（库内 art 文件同 id 稳定）。
        let raw = track.id + "|" + (track.artworkURL?.absoluteString ?? "")
        return SHA256.hash(data: Data(raw.utf8))
            .map { String(format: "%02x", $0) }.joined() + ".jpg"
    }

    /// 已落盘则返回同源引用；未落盘返回 nil 并后台备图，
    /// 备好后 onReady 在主线程回调（桥据此补发 artwork）。
    static func ref(for track: FoliaTrack,
                    onReady: @escaping () -> Void) -> String? {
        let name = fileName(for: track)
        let url = directory.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: url.path) {
            return "/store-artwork/\(name)"
        }
        lock.lock()
        if waiters[name] != nil {
            waiters[name]?.append(onReady)
            lock.unlock()
            return nil
        }
        waiters[name] = [onReady]
        lock.unlock()
        Task.detached(priority: .utility) {
            let ok = await Self.prepare(track: track, dest: url)
            let callbacks: [() -> Void]
            Self.lock.lock()
            callbacks = Self.waiters.removeValue(forKey: name) ?? []
            Self.lock.unlock()
            Breadcrumbs.log("store.artwork track=\(track.id)"
                + " ok=\(ok ? 1 : 0)")
            if ok {
                await MainActor.run { callbacks.forEach { $0() } }
            }
        }
        return nil
    }

    private static func prepare(track: FoliaTrack, dest: URL) async -> Bool {
        let image: UIImage?
        if let remote = track.artworkURL,
           remote.scheme == "https" || remote.scheme == "http" {
            guard let (data, response) = try? await URLSession.shared
                    .data(from: remote),
                  (response as? HTTPURLResponse)?.statusCode == 200 else {
                return false
            }
            image = UIImage(data: data)
        } else {
            // 本地曲目：封面在 LocalLibrary62 库内 art/ 下。
            image = await MainActor.run {
                LocalLibrary62.shared.artworkImage(for: track.id)
            }
        }
        guard let image, let jpeg = image.jpegData(compressionQuality: 0.85)
        else { return false }
        return (try? jpeg.write(to: dest, options: .atomic)) != nil
    }
}
#endif
