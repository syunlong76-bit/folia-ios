import Foundation
import Combine
import UIKit

// DiaryBookStore99.swift — (99) 第 7 项：音乐日记本 P0 原生试用版数据层。
//
// 与既有两套数据的分工（调研结论）：
// - DiaryStore90（Player/）：旧简版日记（贴歌＋文字＋涂鸦，UserDefaults），
//   控制台/拍立得入口仍在用，本文件不改它、不迁它的数据。
// - SketchbookStore（Sketchbook/）：名为「日记本」的歌曲暂存抽屉（收歌器），
//   不是日记正文，与本功能无关，不复用。
// 本店是 P0 新版的独立单源：Documents/folia-diary99.json（整表 JSON、原子写，
// 照 PlayHistoryStore / SketchbookStore 既有口径），含正式条目、回收站、
// 今日草稿确认标记、编辑器自动保存草稿四部分。
//
// 今日草稿数据口径（如实）：数据源为 PlayHistoryStore（成功起播记账，
// 听众日 = 凌晨 4 点分界）。今日次数取 records.days 里听众日 == 今天的计数；
// 总时长为「次数 × 曲长」的估算（PlayHistoryStore 不记实际收听秒数）。

/// (101) 第 5 项：贴纸自由画布落点（样板定版机制）——
/// 落点用分数坐标存条目：fx/fy 为画布宽高的分数（0–1）、
/// s 缩放、r 旋转（弧度）。系统不生成落点：全部由用户在
/// 编辑器画布上手动拖放产生。
struct DiaryStickerPlacement99: Codable, Equatable, Identifiable {
    var name: String
    var fx: Double
    var fy: Double
    var scale: Double
    var rotation: Double
    var id: String { name }
    /// (114) 第 1 条锚点制：anchor＝"song"（歌卡）／
    /// "body"（正文区）／nil（存量未迁移、仍走 fx/fy 场
    /// 坐标）；adx/ady＝落点相对锚点元素帧左上的偏移
    /// （pt）。三面渲染时按各面实测的锚点帧＋偏移落位，
    /// 取代「钉在 354×576 固定场、与流式内容无锚定关
    /// 系」的旧契约（(113) 定源：打印歌卡相对上移约
    /// 45pt 而贴纸不动致相对下坠）。旧档无此三键、解码
    /// 回落 nil，迁移在书页/编辑面出现时按实帧补写。
    var anchor114: String? = nil
    var adx114: Double? = nil
    var ady114: Double? = nil
}

/// (109) 照片贴图落点（样板 PhotoLayer 口径）：与贴纸落点
/// 同一坐标场——fx/fy 为画布宽高的分数、scale 缩放、
/// rotation 旋转（弧度，与 DiaryStickerPlacement99 同制）。
/// 媒体本体存沙盒文件（DiaryPhotoMedia109），条目只存引用
/// 文件名与呈现参数：mediaName（图片 JPEG / 视频原样拷贝）、
/// posterName（视频封面帧 JPEG，图片为 nil）、isVideo、
/// caption 题注、aspect 媒体宽高比（w/h）、tape 胶带色序
/// （0–3 四色轮换）。
struct DiaryPhotoPlacement109: Codable, Equatable, Identifiable {
    var id: String
    var mediaName: String
    var posterName: String?
    var isVideo: Bool
    var caption: String
    var aspect: Double
    var tape: Int
    var fx: Double
    var fy: Double
    var scale: Double
    var rotation: Double
    /// (114) 第 1 条锚点制（与 DiaryStickerPlacement99
    /// 同义）：anchor＝"song"/"body"/nil（未迁移），
    /// adx/ady＝相对锚点帧左上偏移（pt）。
    var anchor114: String? = nil
    var adx114: Double? = nil
    var ady114: Double? = nil
}

/// (109) 照片贴图媒体仓：Documents/DiaryMedia109/ 下的本地
/// 文件（图片存 JPEG、视频从相册临时文件原样拷贝、视频封面
/// 帧存 JPEG）。条目 JSON 只存文件名，媒体不进 JSON 本体。
enum DiaryPhotoMedia109 {

    static var directory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("DiaryMedia109", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func url(for name: String) -> URL { directory.appendingPathComponent(name) }

    static func image(for name: String) -> UIImage? {
        // (113) §4.4：解码缓存——旧制每次渲染同步读盘解
        // 码，捏合/滚动等高频重渲染下逐帧解码致闪屏与
        // 卡顿；同名文件内容不可变（saveImage 恒新
        // UUID 名），缓存无失效问题，delete 时顺手逐出。
        if let hit = imageCache113.object(forKey: name as NSString) {
            return hit
        }
        guard let image = UIImage(contentsOfFile: url(for: name).path)
        else { return nil }
        imageCache113.setObject(image, forKey: name as NSString)
        return image
    }

    private static let imageCache113 = NSCache<NSString, UIImage>()

    /// 存一张图（条目照片或视频封面帧），返回文件名。
    @discardableResult
    static func saveImage(_ image: UIImage, quality: CGFloat = 0.85) -> String? {
        guard let data = image.jpegData(compressionQuality: quality) else { return nil }
        let name = UUID().uuidString + ".jpg"
        do {
            try data.write(to: url(for: name), options: .atomic)
            return name
        } catch { return nil }
    }

    /// 拷贝视频文件进仓（相册回调的临时文件随时会被清，
    /// 必须同步拷走），返回文件名（保留原扩展名）。
    @discardableResult
    static func saveVideoCopy(from tempURL: URL) -> String? {
        let ext = tempURL.pathExtension.isEmpty ? "mov" : tempURL.pathExtension
        let name = UUID().uuidString + "." + ext
        do {
            try FileManager.default.copyItem(at: tempURL, to: url(for: name))
            return name
        } catch { return nil }
    }

    static func delete(_ name: String?) {
        guard let name else { return }
        imageCache113.removeObject(forKey: name as NSString)
        try? FileManager.default.removeItem(at: url(for: name))
    }

    static func deleteAll(of photo: DiaryPhotoPlacement109) {
        delete(photo.mediaName)
        delete(photo.posterName)
    }
}

struct DiaryEntry99: Codable, Identifiable, Equatable {
    var id: String
    /// 本地日历日键 yyyy-MM-dd。
    var dateKey: String
    var createdAt: TimeInterval
    var text: String
    /// (110) G #18：条目标题（样板 DiaryPage 标题行：正文
    /// 字号+3、粗体、就地可编辑）；旧档缺键回落空串。
    var title: String = ""
    /// (110) G #19：歌曲卡歌词行（记一笔时取当时当前歌
    /// 词行）；旧档缺键回落 nil、不渲染。
    var lyric: String? = nil
    /// 情绪标签（(110) G #21 改回样板 6 个：开心/平静/
    /// 低落/失眠/通勤/想念），可空。
    var mood: String?
    /// 贴纸相对路径（Diary/Stickers/<类>/<名>.png 里的 <类>/<名>），正文区小图呈现。
    var stickerNames: [String]
    /// (101) 第 5 项：贴纸手动落点（与 stickerNames 同步：
    /// stickerNames = placements 的 name 序）。旧档无此键
    /// 时解码回落空数组（自定义 init 见下方 extension）。
    var placements: [DiaryStickerPlacement99] = []
    var songId: String?
    var songTitle: String?
    var songArtist: String?
    var songArtwork: String?
    /// true = 由今日草稿确认生成（卡面打「今日草稿」标）。
    var fromDraft: Bool
    /// (102) 第 2 项：正文字体名（nil = 默认 Songti）。
    /// 与 scanAllowed 一起走 decodeIfPresent 回落，旧档零迁移。
    var fontName: String? = nil
    /// (102) 第 2 项：「允许扫码访问」——控制打印页是否
    /// 印二维码与访客页可见性；旧档缺键回落 true。
    var scanAllowed: Bool = true
    /// (109) 照片贴图落点（与 placements 同坐标场）；
    /// 旧档无此键时解码回落空数组。
    var photos: [DiaryPhotoPlacement109] = []
    /// (109) 条目标签（样板 TAG_POOL 多选＋chip 行）；
    /// 旧档无此键时解码回落空数组。
    var tags: [String] = []
    /// (110) DS 二轮 A8 边界：歌曲「＋」追加卡——今日页
    /// 已有歌曲卡时新歌以追加卡落此列（同页可多卡、不
    /// 覆盖主卡与正文）；旧档无此键时解码回落空数组。
    var moreSongs: [DiarySong90] = []
}

extension DiaryEntry99 {
    private enum CodingKeys101: String, CodingKey {
        case id, dateKey, createdAt, text, mood, stickerNames, placements
        case songId, songTitle, songArtist, songArtwork, fromDraft
        case fontName, scanAllowed
        case photos, tags
        case title, lyric
        case moreSongs
    }

    /// 旧档兼容解码：placements 缺键回落空数组，其余键与
    /// (99) 落盘格式逐一对应。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys101.self)
        id = try c.decode(String.self, forKey: .id)
        dateKey = try c.decode(String.self, forKey: .dateKey)
        createdAt = try c.decode(TimeInterval.self, forKey: .createdAt)
        text = try c.decode(String.self, forKey: .text)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        lyric = try c.decodeIfPresent(String.self, forKey: .lyric)
        mood = try c.decodeIfPresent(String.self, forKey: .mood)
        stickerNames = try c.decode([String].self, forKey: .stickerNames)
        placements = try c.decodeIfPresent(
            [DiaryStickerPlacement99].self, forKey: .placements) ?? []
        songId = try c.decodeIfPresent(String.self, forKey: .songId)
        songTitle = try c.decodeIfPresent(String.self, forKey: .songTitle)
        songArtist = try c.decodeIfPresent(String.self, forKey: .songArtist)
        songArtwork = try c.decodeIfPresent(String.self, forKey: .songArtwork)
        fromDraft = try c.decode(Bool.self, forKey: .fromDraft)
        fontName = try c.decodeIfPresent(String.self, forKey: .fontName)
        scanAllowed = try c.decodeIfPresent(Bool.self, forKey: .scanAllowed) ?? true
        photos = try c.decodeIfPresent(
            [DiaryPhotoPlacement109].self, forKey: .photos) ?? []
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        moreSongs = try c.decodeIfPresent(
            [DiarySong90].self, forKey: .moreSongs) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys101.self)
        try c.encode(id, forKey: .id)
        try c.encode(dateKey, forKey: .dateKey)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(text, forKey: .text)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(lyric, forKey: .lyric)
        try c.encodeIfPresent(mood, forKey: .mood)
        try c.encode(stickerNames, forKey: .stickerNames)
        try c.encode(placements, forKey: .placements)
        try c.encodeIfPresent(songId, forKey: .songId)
        try c.encodeIfPresent(songTitle, forKey: .songTitle)
        try c.encodeIfPresent(songArtist, forKey: .songArtist)
        try c.encodeIfPresent(songArtwork, forKey: .songArtwork)
        try c.encode(fromDraft, forKey: .fromDraft)
        try c.encodeIfPresent(fontName, forKey: .fontName)
        try c.encode(scanAllowed, forKey: .scanAllowed)
        try c.encode(photos, forKey: .photos)
        try c.encode(tags, forKey: .tags)
        try c.encode(moreSongs, forKey: .moreSongs)
    }
}

struct DiaryTodayPlay99 {
    var track: FoliaTrack
    var playsToday: Int
}

final class DiaryStore99: ObservableObject {

    static let shared = DiaryStore99()

    /// (110) G #21：心情清单改回样板 6 个逐值（旧 7 个含
    /// 想哭/兴奋、缺想念——旧条目若存了想哭/兴奋，抽屉无
    /// 对应 chip、按未设置显示，数据不删）。
    static let moods = ["开心", "平静", "低落", "失眠", "通勤", "想念"]

    @Published private(set) var entries: [DiaryEntry99] = []
    @Published private(set) var trashed: [DiaryEntry99] = []
    /// 今日草稿已确认的日键（yyyy-MM-dd）；等于今天 = 今日草稿已入册。
    @Published private(set) var draftConfirmedKey: String?
    /// 编辑器自动保存的未完成正文（打开编辑器时恢复）。
    @Published var editorAutosave: String = ""

    private struct Persisted: Codable {
        var entries: [DiaryEntry99]
        var trashed: [DiaryEntry99]
        var draftConfirmedKey: String?
        var editorAutosave: String
    }

    private let fileURL: URL

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = docs.appendingPathComponent("folia-diary99.json")
        load()
    }

    // MARK: - 今日草稿（PlayHistoryStore 派生）

    /// 今天（听众日口径）播放过的歌与次数，次数多者在前。
    func todayPlays() -> [DiaryTodayPlay99] {
        let today = PlayHistoryStore.listenerDay(at: Date().timeIntervalSince1970)
        var result: [DiaryTodayPlay99] = []
        for record in PlayHistoryStore.shared.records {
            let count = record.days.first(where: { $0[0] == today })?[1] ?? 0
            if count > 0 {
                result.append(DiaryTodayPlay99(track: record.track, playsToday: count))
            }
        }
        return result.sorted { $0.playsToday > $1.playsToday }
    }

    var todayDraftConfirmed: Bool { draftConfirmedKey == Self.dateKey(for: Date()) }

    /// 草稿自动正文：听了哪些歌、共多少次、估算总时长。
    func draftText(plays: [DiaryTodayPlay99]) -> String {
        let totalPlays = plays.reduce(0) { $0 + $1.playsToday }
        let estSeconds = plays.reduce(0.0) { $0 + Double($1.playsToday) * $1.track.duration }
        let minutes = Int(estSeconds / 60)
        var lines = ["今天听了 \(plays.count) 首歌，共播放 \(totalPlays) 次，约 \(minutes) 分钟。"]
        for play in plays.prefix(8) {
            lines.append("· \(play.track.title) — \(play.track.artist)（\(play.playsToday) 次）")
        }
        return lines.joined(separator: "\n")
    }

    /// 确认今日草稿为正式日记（挂今日播放最多的一首歌）。
    @discardableResult
    func confirmTodayDraft() -> DiaryEntry99? {
        let plays = todayPlays()
        guard !plays.isEmpty, !todayDraftConfirmed else { return nil }
        let top = plays[0].track
        let entry = DiaryEntry99(
            id: UUID().uuidString,
            dateKey: Self.dateKey(for: Date()),
            createdAt: Date().timeIntervalSince1970,
            text: draftText(plays: plays),
            mood: nil,
            stickerNames: [],
            songId: top.id, songTitle: top.title, songArtist: top.artist,
            songArtwork: top.artworkURL?.absoluteString,
            fromDraft: true)
        entries.insert(entry, at: 0)
        draftConfirmedKey = entry.dateKey
        save()
        Breadcrumbs.log("p99 diary confirm")
        return entry
    }

    /// 「编辑草稿并确认」路径：编辑器存完条目后标今日草稿已确认。
    func markDraftConfirmed() {
        draftConfirmedKey = Self.dateKey(for: Date())
        save()
    }

    // MARK: - 条目增删改

    @discardableResult
    func addEntry(text: String, mood: String?, stickerNames: [String],
                  placements: [DiaryStickerPlacement99] = [],
                  song: DiarySong90?,
                  fontName: String? = nil,
                  scanAllowed: Bool = true,
                  photos: [DiaryPhotoPlacement109] = [],
                  tags: [String] = [],
                  title: String = "",
                  lyric: String? = nil) -> DiaryEntry99 {
        let entry = DiaryEntry99(
            id: UUID().uuidString,
            dateKey: Self.dateKey(for: Date()),
            createdAt: Date().timeIntervalSince1970,
            text: text, title: title, lyric: lyric,
            mood: mood, stickerNames: stickerNames,
            placements: placements,
            songId: song?.id, songTitle: song?.title, songArtist: song?.artist,
            songArtwork: song?.artwork, fromDraft: false, fontName: fontName,
            scanAllowed: scanAllowed, photos: photos, tags: tags)
        entries.insert(entry, at: 0)
        editorAutosave = ""
        save()
        Breadcrumbs.log("p99 diary save")
        return entry
    }

    func updateEntry(_ entry: DiaryEntry99) {
        guard let idx = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        let wasScanAllowed = entries[idx].scanAllowed
        entries[idx] = entry
        save()
        Breadcrumbs.log("p99 diary save")
        // (110) H：已发布条目再编辑保存 → 重新上行覆盖；
        // 扫码开关由开变关 → 撤下（契约 §3.1/§3.3）。
        if entry.scanAllowed {
            DiaryVisitorUpload110.upload(entry)
        } else if wasScanAllowed {
            DiaryVisitorUpload110.remove(entryId: entry.id)
        }
    }

    /// (110) H：上行 409 时为条目换新 UUID（契约 §2），
    /// 返回换 id 后的条目供重试一次。
    @discardableResult
    func regenerateEntryId(_ oldId: String) -> DiaryEntry99? {
        if let idx = entries.firstIndex(where: { $0.id == oldId }) {
            entries[idx].id = UUID().uuidString
            save()
            return entries[idx]
        }
        if let idx = trashed.firstIndex(where: { $0.id == oldId }) {
            trashed[idx].id = UUID().uuidString
            save()
            return trashed[idx]
        }
        return nil
    }

    /// (110) G #48：页脚真序号——全部条目（正式＋回收
    /// 站）按创建时间升序的位次（1 起），代旧 id 哈希派
    /// 生（同条目恒定性让位于真序号语义；彻底删除会使
    /// 其后序号前移，属序号本性）。
    func serialNumber(for entryId: String) -> Int {
        let all = (entries + trashed).sorted { $0.createdAt < $1.createdAt }
        guard let idx = all.firstIndex(where: { $0.id == entryId }) else { return 0 }
        return idx + 1
    }

    /// 删除进回收站（可恢复）。
    func trashEntry(id: String) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        let entry = entries.remove(at: idx)
        trashed.insert(entry, at: 0)
        save()
        // (110) H：移入回收站即撤下访客页（契约 §3.3）。
        if entry.scanAllowed { DiaryVisitorUpload110.remove(entryId: id) }
    }

    func restoreEntry(id: String) {
        guard let idx = trashed.firstIndex(where: { $0.id == id }) else { return }
        let entry = trashed.remove(at: idx)
        entries.insert(entry, at: 0)
        entries.sort { $0.createdAt > $1.createdAt }
        save()
        // (110) H：恢复条目按契约重新上行（开关开时）。
        if entry.scanAllowed { DiaryVisitorUpload110.upload(entry) }
    }

    func purgeEntry(id: String) {
        // (109) 彻底删除连带清照片贴图媒体文件（回收站
        // 阶段不清，恢复条目时贴图须完好）。
        if let entry = trashed.first(where: { $0.id == id }) {
            for photo in entry.photos { DiaryPhotoMedia109.deleteAll(of: photo) }
        }
        trashed.removeAll { $0.id == id }
        save()
        // (110) H：彻底删除再发一次撤下（幂等兜底）。
        DiaryVisitorUpload110.remove(entryId: id)
    }

    func setEditorAutosave(_ text: String) {
        guard editorAutosave != text else { return }
        editorAutosave = text
        save()
    }

    // MARK: - 派生视图

    /// 时间轴：按日倒序分组。
    func entriesByDay() -> [(day: String, items: [DiaryEntry99])] {
        var order: [String] = []
        var map: [String: [DiaryEntry99]] = [:]
        for entry in entries.sorted(by: { $0.createdAt > $1.createdAt }) {
            if map[entry.dateKey] == nil { order.append(entry.dateKey) }
            map[entry.dateKey, default: []].append(entry)
        }
        return order.map { (day: $0, items: map[$0] ?? []) }
    }

    func entries(onDayKey key: String) -> [DiaryEntry99] {
        entries.filter { $0.dateKey == key }.sorted { $0.createdAt > $1.createdAt }
    }

    var daysWithEntries: Set<String> { Set(entries.map(\.dateKey)) }

    /// 往年今日：同月同日、年份不同于今年的条目（无则空，不硬凑）。
    func onThisDayPastYears() -> [DiaryEntry99] {
        let now = Date()
        let cal = Calendar.current
        let month = cal.component(.month, from: now)
        let day = cal.component(.day, from: now)
        let year = cal.component(.year, from: now)
        return entries.filter { entry in
            let date = Date(timeIntervalSince1970: entry.createdAt)
            return cal.component(.month, from: date) == month
                && cal.component(.day, from: date) == day
                && cal.component(.year, from: date) != year
        }
    }

    /// 歌曲聚合：按 songId 分组（无挂歌条目不入），按条数多者在前。
    func entriesBySong() -> [(song: DiarySong90, items: [DiaryEntry99])] {
        var map: [String: (song: DiarySong90, items: [DiaryEntry99])] = [:]
        for entry in entries {
            guard let songId = entry.songId, let title = entry.songTitle else { continue }
            let song = DiarySong90(id: songId, title: title,
                                   artist: entry.songArtist ?? "",
                                   artwork: entry.songArtwork)
            if map[songId] == nil { map[songId] = (song, []) }
            map[songId]?.items.append(entry)
        }
        return map.values
            .map { (song: $0.song, items: $0.items.sorted { $0.createdAt > $1.createdAt }) }
            .sorted { $0.items.count > $1.items.count }
    }

    // MARK: - 落盘

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let file = try? JSONDecoder().decode(Persisted.self, from: data) else { return }
        entries = file.entries
        trashed = file.trashed
        draftConfirmedKey = file.draftConfirmedKey
        editorAutosave = file.editorAutosave
    }

    private func save() {
        let file = Persisted(entries: entries, trashed: trashed,
                             draftConfirmedKey: draftConfirmedKey,
                             editorAutosave: editorAutosave)
        guard let data = try? JSONEncoder().encode(file) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    static func dateKey(for date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}

// MARK: - Fluent 3D 贴纸目录（37 张，样板同源素材）

struct DiarySticker99: Identifiable {
    /// 相对路径 <类>/<名>（不含扩展名），落进条目 stickerNames。
    var id: String { relativeName }
    let relativeName: String
    let category: String

    var isAnimatedDog102: Bool { relativeName == "pets/dog-11" }

    /// bundle 内实文件（folder reference Resources/Diary → "Diary/Stickers/..."）。
    var image: UIImage? {
        if isAnimatedDog102 { return DiaryDogFrame102.image }
        let parts = relativeName.split(separator: "/")
        guard parts.count == 2 else { return nil }
        if let url = Bundle.main.url(forResource: String(parts[1]), withExtension: "png",
                                     subdirectory: "Diary/Stickers/\(parts[0])") {
            return UIImage(contentsOfFile: url.path)
        }
        return nil
    }

    static let all: [DiarySticker99] = {
        let catalog: [(String, [String])] = [
            // (102) 第 2 项：抱心狗动态贴纸——素材是宠物池
            // 的 dog-11 APNG（Resources/Stickers），不在
            // Diary/Stickers 目录下；image 走 DiaryDogFrame102
            // 定格帧，动效由画布 APNG 视图承载（打印定格）。
            ("pets", ["dog-11"]),
            ("faces", ["crying_face_3d", "face_blowing_a_kiss_3d", "face_with_tears_of_joy_3d",
                       "pensive_face_3d", "sleeping_face_3d", "smiling_face_with_heart-eyes_3d",
                       "smiling_face_with_hearts_3d", "smiling_face_with_smiling_eyes_3d",
                       "star-struck_3d", "thinking_face_3d", "winking_face_3d", "yawning_face_3d"]),
            ("animals", ["bear_3d", "bird_3d", "butterfly_3d", "cat_face_3d", "dog_face_3d",
                         "fox_3d", "panda_3d", "rabbit_face_3d"]),
            ("music_daily", ["blossom_3d", "cloud_with_rain_3d", "crescent_moon_3d", "guitar_3d",
                             "headphone_3d", "hot_beverage_3d", "microphone_3d", "musical_note_3d",
                             "musical_notes_3d", "musical_score_3d", "open_book_3d", "optical_disk_3d",
                             "radio_3d", "red_heart_3d", "sparkles_3d", "sparkling_heart_3d",
                             "sunflower_3d"]),
        ]
        return catalog.flatMap { category, names in
            names.map { DiarySticker99(relativeName: "\(category)/\($0)", category: category) }
        }
    }()

    static func named(_ relativeName: String) -> DiarySticker99? {
        all.first { $0.relativeName == relativeName }
    }
}

// MARK: - (101) 第 5 项：手写签名（独立落盘，不动日记主档格式）

/// 签名笔划点：坐标为签名板宽/高的分数（0–1），t 为相对
/// 起笔的毫秒（美化时按速度变线宽用）。
struct DiarySignaturePoint99: Codable, Equatable {
    var x: Double
    var y: Double
    var t: Double
}

/// 签名存储：原始笔划 + 美化渲染 PNG，独立文件
/// folia-diary99-signature.json（与日记主档分开，旧档零
/// 迁移）。打印落款用美化版 PNG；笔划留存供重签/重渲染。
final class DiarySignature99: ObservableObject {

    static let shared = DiarySignature99()

    @Published private(set) var strokes: [[DiarySignaturePoint99]] = []
    /// 签名板宽高比（w/h），渲染时按此还原笔划几何。
    @Published private(set) var aspect: Double = 2.4
    @Published private(set) var beautifiedPNG: Data?

    var beautifiedImage: UIImage? {
        beautifiedPNG.flatMap { UIImage(data: $0) }
    }
    var hasSignature: Bool { !strokes.isEmpty && beautifiedPNG != nil }

    private struct Persisted: Codable {
        var strokes: [[DiarySignaturePoint99]]
        var aspect: Double
        var pngBase64: String?
    }

    private let fileURL: URL

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = docs.appendingPathComponent("folia-diary99-signature.json")
        if let data = try? Data(contentsOf: fileURL),
           let file = try? JSONDecoder().decode(Persisted.self, from: data) {
            strokes = file.strokes
            aspect = file.aspect
            beautifiedPNG = file.pngBase64.flatMap { Data(base64Encoded: $0) }
        }
    }

    func save(strokes: [[DiarySignaturePoint99]], aspect: Double, png: Data?) {
        self.strokes = strokes
        self.aspect = aspect
        self.beautifiedPNG = png
        persist()
        Breadcrumbs.log("p101 diary signature saved strokes=\(strokes.count)")
    }

    func clear() {
        strokes = []
        beautifiedPNG = nil
        persist()
        Breadcrumbs.log("p101 diary signature cleared")
    }

    private func persist() {
        let file = Persisted(strokes: strokes, aspect: aspect,
                             pngBase64: beautifiedPNG?.base64EncodedString())
        guard let data = try? JSONEncoder().encode(file) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
