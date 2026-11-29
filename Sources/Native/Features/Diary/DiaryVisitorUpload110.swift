import Foundation
import Security

// (110) H：日记访客页上行（契约 visitor-landing/CONTRACT.md）。
// 规则逐条对契约：仅 allowScan 开时上行；PUT 全量覆盖、
// 媒体先传后 PUT；关开关/回收站/彻底删除发 DELETE；
// uploadToken 一份随机 UUID 存 Keychain、函数侧存其
// SHA-256 先到先得；409 → 条目换新 UUID 重试一次；
// PUT 体 ≤512KB 本地自检。KV 未开通（health 的
// kvBound=false）时整体静默跳过——不挡打印、不弹错，
// 只落 p110 落痕（Miller 2026-11-29 令：KV 待他处理，
// 先做其他问题）。黑名单字段（锁数据/mood/账号/本地
// 路径）一律不进上行体——白名单在 payload() 里逐项列。
enum DiaryVisitorUpload110 {

    /// API 基址（DEPLOY.md 定版，EdgeOne Makers 临时域名）。
    static let apiBase = "https://virelai-visitor-api-d4w88jgt.edgeone.cool"

    // MARK: - uploadToken（Keychain，全 App 一份）

    private static let kcService = "com.virelai.diary-upload"
    private static let kcAccount = "uploadToken"

    static func uploadToken() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: kcService,
            kSecAttrAccount as String: kcAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
           let data = item as? Data,
           let token = String(data: data, encoding: .utf8), !token.isEmpty {
            return token
        }
        let token = UUID().uuidString
        let attrs: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: kcService,
            kSecAttrAccount as String: kcAccount,
            kSecValueData as String: Data(token.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        SecItemAdd(attrs as CFDictionary, nil)
        return token
    }

    // MARK: - health 门控（60 秒缓存）

    private static var healthCheckedAt: Date?
    private static var healthOK = false

    private static func healthGate() async -> Bool {
        if let at = healthCheckedAt, Date().timeIntervalSince(at) < 60 {
            return healthOK
        }
        var ok = false
        if let url = URL(string: apiBase + "/api/health"),
           let (data, resp) = try? await URLSession.shared.data(from: url),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            ok = (obj["kvBound"] as? Bool) == true
        }
        healthCheckedAt = Date()
        healthOK = ok
        Breadcrumbs.log("p110 visitor health kv=\(ok)")
        return ok
    }

    // MARK: - 上行

    static func upload(_ entry: DiaryEntry99) {
        guard entry.scanAllowed else {
            // (112) 上行落痕补口：未开放扫码不上行也留痕，
            // 下次日志可分「没触发」与「触发后失败」。
            Breadcrumbs.log("p112 diary uplink id=\(DiaryQRCode102.publicId(for: entry.id)) phase=skip reason=scan-off")
            return
        }
        Task.detached(priority: .utility) {
            guard await healthGate() else {
                Breadcrumbs.log("p110 visitor skip kv-unbound id=\(DiaryQRCode102.publicId(for: entry.id))")
                Breadcrumbs.log("p112 diary uplink id=\(DiaryQRCode102.publicId(for: entry.id)) phase=gate ok=0 kv=0")
                return
            }
            Breadcrumbs.log("p112 diary uplink id=\(DiaryQRCode102.publicId(for: entry.id)) phase=gate ok=1 kv=1")
            await uploadNow(entry, retried: false)
        }
    }

    private static func uploadNow(_ entry: DiaryEntry99, retried: Bool) async {
        let pid = DiaryQRCode102.publicId(for: entry.id)
        // 媒体先传（契约 §5）：照片逐张 POST，失败的照片
        // 本轮不上行（mediaUrl 缺失不进 PUT 体）。
        var mediaURLs: [String: String] = [:]   // photo.id -> url
        var posterURLs: [String: String] = [:]
        for photo in entry.photos {
            if photo.isVideo {
                // 视频：封面帧必传；本体 ≤25MB 才传（契约
                // §5 降级：超限只上行封面帧、访客页不可播）。
                if let url = await uploadMedia(entry: entry, photo: photo, kind: "poster") {
                    posterURLs[photo.id] = url
                }
                let file = DiaryPhotoMedia109.url(for: photo.mediaName)
                let size = (try? FileManager.default.attributesOfItem(
                    atPath: file.path))?[.size] as? Int
                if let size, size <= 25 * 1024 * 1024,
                   let url = await uploadMedia(entry: entry, photo: photo, kind: "video") {
                    mediaURLs[photo.id] = url
                } else if let poster = posterURLs[photo.id] {
                    // 降级：mediaUrl 指向封面帧（mediaType 仍
                    // video，访客页显封面帧＋播放标不可播）。
                    mediaURLs[photo.id] = poster
                }
            } else if let url = await uploadMedia(entry: entry, photo: photo, kind: "image") {
                mediaURLs[photo.id] = url
            }
        }
        // 手写签名图（契约 §4 image 形态）：PNG 经媒体口。
        var signatureImageURL: String?
        if DiaryFontSignature102.shared.channel == "hand",
           let png = DiarySignature99.shared.beautifiedPNG {
            signatureImageURL = await uploadRaw(
                pid: pid, uid: "signature", kind: "signature",
                data: png, mime: "image/png", ext: "png")
        }
        guard let body = payload(entry, mediaURLs: mediaURLs,
                                 posterURLs: posterURLs,
                                 signatureImageURL: signatureImageURL) else {
            Breadcrumbs.log("p110 visitor payload-too-big id=\(pid)")
            Breadcrumbs.log("p112 diary uplink id=\(pid) phase=payload ok=0 reason=too-big")
            return
        }
        var req = URLRequest(url: URL(string: "\(apiBase)/api/entries/\(pid)")!)
        req.httpMethod = "PUT"
        req.setValue("Bearer \(uploadToken())", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        guard let (_, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse else {
            Breadcrumbs.log("p110 visitor put net-fail id=\(pid)")
            Breadcrumbs.log("p112 diary uplink id=\(pid) phase=put ok=0 status=-1")
            return
        }
        // (112) 上行成败＋状态名单行落痕（开放扫码/打印触发
        // 的 PUT 全路径可判读：200/409/其余/网络失败）。
        Breadcrumbs.log("p112 diary uplink id=\(pid) phase=put"
            + " ok=\(http.statusCode == 200 ? 1 : 0)"
            + " status=\(http.statusCode) bytes=\(body.count)")
        switch http.statusCode {
        case 200:
            Breadcrumbs.log("p110 visitor put ok id=\(pid) bytes=\(body.count)")
        case 409 where !retried:
            // 契约 §2：id 被他人令牌先占 → 条目换新 UUID
            // 重试一次（新印的码随之变化）。
            Breadcrumbs.log("p110 visitor put 409 regen id=\(pid)")
            if let fresh = await MainActor.run(body: {
                DiaryStore99.shared.regenerateEntryId(entry.id)
            }) {
                await uploadNow(fresh, retried: true)
            }
        default:
            Breadcrumbs.log("p110 visitor put fail id=\(pid) status=\(http.statusCode)")
        }
    }

    // MARK: - 撤下

    static func remove(entryId: String) {
        let pid = DiaryQRCode102.publicId(for: entryId)
        Task.detached(priority: .utility) {
            guard await healthGate() else { return }
            var req = URLRequest(url: URL(string: "\(apiBase)/api/entries/\(pid)")!)
            req.httpMethod = "DELETE"
            req.setValue("Bearer \(uploadToken())", forHTTPHeaderField: "Authorization")
            if let (_, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse {
                Breadcrumbs.log("p110 visitor delete id=\(pid) status=\(http.statusCode)")
                Breadcrumbs.log("p112 diary uplink id=\(pid) phase=delete status=\(http.statusCode)")
            }
        }
    }

    // MARK: - 媒体上传（契约 §5，Cloud Functions 口）

    private static func uploadMedia(entry: DiaryEntry99,
                                    photo: DiaryPhotoPlacement109,
                                    kind: String) async -> String? {
        let pid = DiaryQRCode102.publicId(for: entry.id)
        switch kind {
        case "image":
            let file = DiaryPhotoMedia109.url(for: photo.mediaName)
            guard let data = try? Data(contentsOf: file) else { return nil }
            return await uploadRaw(pid: pid, uid: photo.id, kind: "image",
                                   data: data, mime: "image/jpeg", ext: "jpg")
        case "poster":
            guard let poster = photo.posterName else { return nil }
            let file = DiaryPhotoMedia109.url(for: poster)
            guard let data = try? Data(contentsOf: file) else { return nil }
            return await uploadRaw(pid: pid, uid: photo.id, kind: "poster",
                                   data: data, mime: "image/jpeg", ext: "jpg")
        case "video":
            let file = DiaryPhotoMedia109.url(for: photo.mediaName)
            guard let data = try? Data(contentsOf: file) else { return nil }
            let ext = file.pathExtension.lowercased()
            let mime = ext == "mov" ? "video/quicktime" : "video/mp4"
            return await uploadRaw(pid: pid, uid: photo.id, kind: "video",
                                   data: data, mime: mime, ext: ext)
        default:
            return nil
        }
    }

    private static func uploadRaw(pid: String, uid: String, kind: String,
                                  data: Data, mime: String, ext: String) async -> String? {
        var comps = URLComponents(string: "\(apiBase)/api/media")!
        comps.queryItems = [
            URLQueryItem(name: "id", value: pid),
            URLQueryItem(name: "uid", value: uid),
            URLQueryItem(name: "kind", value: kind),
        ]
        var req = URLRequest(url: comps.url!)
        req.httpMethod = "POST"
        req.setValue("Bearer \(uploadToken())", forHTTPHeaderField: "Authorization")
        req.setValue(mime, forHTTPHeaderField: "Content-Type")
        req.httpBody = data
        guard let (respData, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              http.statusCode == 201,
              let obj = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
              let url = obj["url"] as? String else {
            Breadcrumbs.log("p110 visitor media fail uid=\(uid) kind=\(kind)")
            Breadcrumbs.log("p112 diary uplink id=\(pid) phase=media uid=\(uid) kind=\(kind) ok=0")
            return nil
        }
        Breadcrumbs.log("p112 diary uplink id=\(pid) phase=media uid=\(uid) kind=\(kind) ok=1")
        _ = ext
        return url
    }

    // MARK: - 白名单 payload（契约 §4 逐项）

    /// 贴纸 key 映射：原生相对名 → 访客页 STICKERS key
    /// （访客页 assets/stickers 同套 Fluent 3D 素材）。
    /// 无对应 key 的贴纸不上行（访客页无图可渲染）。
    private static let stickerKeyMap: [String: String] = [
        "pets/dog-11": "pet-heart",
        "music_daily/musical_note_3d": "note",
        "music_daily/musical_notes_3d": "notes",
        "music_daily/headphone_3d": "headphone",
        "music_daily/microphone_3d": "mic",
        "music_daily/guitar_3d": "guitar",
        "music_daily/red_heart_3d": "heart",
        "music_daily/sparkles_3d": "sparkles",
        "music_daily/blossom_3d": "blossom",
        "music_daily/crescent_moon_3d": "moon",
        "animals/cat_face_3d": "cat",
        "animals/dog_face_3d": "dog",
        "music_daily/hot_beverage_3d": "coffee",
    ]

    private static func payload(_ entry: DiaryEntry99,
                                mediaURLs: [String: String],
                                posterURLs: [String: String],
                                signatureImageURL: String?) -> Data? {
        let pid = DiaryQRCode102.publicId(for: entry.id)
        var stickers: [[String: Any]] = []
        for (i, p) in entry.placements.enumerated() {
            guard let key = stickerKeyMap[p.name] else { continue }
            stickers.append([
                "uid": "s\(i + 1)", "kind": "sticker", "key": key,
                "x": (p.fx * 1000).rounded() / 10,
                "y": (p.fy * 1000).rounded() / 10,
                "scale": p.scale,
                "rotation": p.rotation * 180 / .pi,
            ])
        }
        for photo in entry.photos {
            guard let media = mediaURLs[photo.id] else { continue }
            var item: [String: Any] = [
                "uid": photo.id, "kind": "photo",
                "mediaType": photo.isVideo ? "video" : "image",
                "mediaUrl": media,
                "caption": photo.caption, "aspect": photo.aspect,
                "tape": photo.tape,
                "x": (photo.fx * 1000).rounded() / 10,
                "y": (photo.fy * 1000).rounded() / 10,
                "scale": photo.scale,
                // 原生 rotation 为弧度，契约/访客页为度数。
                "rotation": photo.rotation * 180 / .pi,
            ]
            if let poster = posterURLs[photo.id] { item["posterUrl"] = poster }
            stickers.append(item)
        }
        var song: [String: Any]?
        if let title = entry.songTitle {
            var s: [String: Any] = ["title": title,
                                    "artist": entry.songArtist ?? ""]
            if let lyric = entry.lyric { s["lyric"] = lyric }
            if let cover = entry.songArtwork { s["coverUrl"] = cover }
            // audioUrl：App 侧无该歌可公开直链 → 不带键，
            // 访客页按契约回退不可播态（诚实缺口，报告记）。
            song = s
        }
        var signature: [String: Any]?
        let sigStore = DiaryFontSignature102.shared
        if sigStore.channel == "font", !sigStore.text.isEmpty {
            signature = ["kind": "font", "text": sigStore.text,
                         "font": sigFontId(sigStore.fontName),
                         "size": 44, "tilt": -4]
        } else if sigStore.channel == "hand", let url = signatureImageURL {
            signature = ["kind": "image", "url": url]
        }
        var root: [String: Any] = [
            "id": pid,
            "date": entry.dateKey,
            "weekday": weekdayText(entry.dateKey),
            "title": entry.title,
            "body": entry.text,
            "font": DiaryBodyFont102.spec(for: entry.fontName).id,
            "tags": entry.tags,
            "stickers": stickers,
            "allowScan": true,
            "publishedAt": Int(entry.createdAt * 1000),
            "updatedAt": Int(Date().timeIntervalSince1970 * 1000),
        ]
        if let song { root["song"] = song }
        if let signature { root["signature"] = signature }
        guard let data = try? JSONSerialization.data(withJSONObject: root),
              data.count <= 512 * 1024 else { return nil }
        return data
    }

    private static func sigFontId(_ psName: String) -> String {
        switch psName {
        case "MaShanZheng-Regular": return "mashanzheng"
        case "ZhiMangXing-Regular": return "zhimangxing"
        case "LongCang-Regular": return "longcang"
        case "LiuJianMaoCao-Regular": return "liujianmaocao"
        case "Caveat-Regular": return "caveat"
        case "DancingScript-Regular": return "dancing"
        default: return "mashanzheng"
        }
    }

    private static func weekdayText(_ dateKey: String) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let date = f.date(from: dateKey) else { return "" }
        let zh = DateFormatter()
        zh.locale = Locale(identifier: "zh_CN")
        zh.dateFormat = "EEE"
        return zh.string(from: date)
    }
}
