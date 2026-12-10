// EdgeOneAPIClient.swift
//
// M1 播放内核：EdgeOne / Netlify JSON 接口客户端（native-arch.md §6）。
// - 节点顺序以 2026-11-14 实测结论为准：Netlify 同源代理为主节点，
//   EdgeOne 直连默认域名为备用（大陆网络直连 *.edgeone.cool 曾回 401 访问保护）。
// - (120) 节点换代：EdgeOne 默认域名 2026-12-10 起全线 401（预览鉴权
//   收紧），三平台函数已迁自有 RackNerd 服务器——主节点改为子域名
//   直连（根路径形状，与旧备用槽同形状，路径拼装不变；端口 8444
//   不可省：服务器 443 被 Xray Reality 占用，Caddy HTTPS 在 8444），Netlify
//   同源代理降为备用（其 /api/* 外链版仍回 401，但函数包部署后即
//   为真冗余；401 快速失败、多花的往返有限）。类名沿用旧名。
// - 单节点 6 秒超时故障转移，锁定当前可用节点。
// - path 前缀以函数实测路由为准：网易云 /search、/song/url/v1、/lyric、
//   /playlist/detail（2026-11-14 本机 curl 实测全部 200；全量文档的
//   /cloudsearch 前缀不盲抄）。
// - QQ search 已知用当前参数回 400（参数待核对）：QQ/酷狗的取流与搜索 DTO
//   未实测核对，M1 不卡 QQ——相关方法抛 providerUnverified 并记 TODO，
//   搜索原始数据可走 searchRaw 供 M3 核对形状后再接类型化 DTO。
// - 音频流 URL 一律直连平台 CDN，代理只代理 JSON。

import Foundation

enum EdgeOneError: Error {
    case allNodesFailed
    case invalidResponse
    case streamURLMissing
    /// 该平台的方法/响应体未实测核对，M1 不提供（防把未验证的形状写成确定能力）。
    case providerUnverified(provider: AudioSourceType, method: String)
}

final class EdgeOneAPIClient {

    static let shared = EdgeOneAPIClient()

    /// 节点优先级：0 = RackNerd 子域名直连（主，(120)），1 = Netlify 同源代理（备）。
    private struct NodePair {
        let primary: URL
        let backup: URL
    }

    private static func nodes(for provider: AudioSourceType) -> NodePair? {
        switch provider {
        case .netease:
            return NodePair(
                primary: URL(string: "https://netease.syun76.xyz:8444")!,
                backup: URL(string: "https://folia-music.netlify.app/api/netease")!
            )
        case .qq:
            return NodePair(
                primary: URL(string: "https://qq.syun76.xyz:8444")!,
                backup: URL(string: "https://folia-music.netlify.app/api/qq")!
            )
        case .kugou:
            return NodePair(
                primary: URL(string: "https://kugou.syun76.xyz:8444")!,
                backup: URL(string: "https://folia-music.netlify.app/api/kugou")!
            )
        case .local:
            return nil
        }
    }

    /// 每个平台独立锁定当前可用节点（0 = 主，1 = 备）。
    private var activeNodeIndex: [AudioSourceType: Int] = [:]

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 6.0 // 单节点 6 秒超时快速切换
        config.timeoutIntervalForResource = 30.0
        return URLSession(configuration: config)
    }()

    private init() {}

    // MARK: - 通用 GET（主备故障转移）

    /// 通用 JSON GET。path 为函数实测路由（如 "/search"），不含平台前缀
    /// （平台前缀已在节点 base URL 里）。
    func requestJSON<T: Decodable>(
        provider: AudioSourceType,
        path: String,
        queryItems: [URLQueryItem] = [],
        as type: T.Type
    ) async throws -> T {
        let data = try await requestData(provider: provider, path: path, queryItems: queryItems)
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// 单节点单次尝试（DS26 拆分）：timeout 非 nil 时按单次请求覆盖
    /// session 的 6 秒配置。非 2xx 抛 invalidResponse，余皆原样抛。
    private func fetchOnce(
        baseURL: URL,
        path: String,
        queryItems: [URLQueryItem],
        timeout: TimeInterval?
    ) async throws -> Data {
        guard var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw EdgeOneError.invalidResponse
        }
        if !queryItems.isEmpty { components.queryItems = queryItems }
        guard let finalURL = components.url else {
            throw EdgeOneError.invalidResponse
        }
        var request = URLRequest(url: finalURL)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let timeout { request.timeoutInterval = timeout }
        let (data, response) = try await session.data(for: request)
        guard let httpResp = response as? HTTPURLResponse,
              (200...299).contains(httpResp.statusCode) else {
            throw EdgeOneError.invalidResponse
        }
        return data
    }

    /// 原始 JSON GET（不解码，供 M3 核对未验证平台的响应形状）。
    func requestData(
        provider: AudioSourceType,
        path: String,
        queryItems: [URLQueryItem] = []
    ) async throws -> Data {
        guard let pair = Self.nodes(for: provider) else {
            throw EdgeOneError.providerUnverified(provider: provider, method: path)
        }
        let bases = [pair.primary, pair.backup]
        let startIndex = activeNodeIndex[provider] ?? 0

        for attempt in 0..<bases.count {
            let index = (startIndex + attempt) % bases.count
            do {
                let data = try await fetchOnce(
                    baseURL: bases[index], path: path,
                    queryItems: queryItems, timeout: nil)
                // 锁定当前可用节点，避免后续请求重复试错。
                activeNodeIndex[provider] = index
                return data
            } catch {
                // 当前节点失败，循环自动尝试下一个备用节点。
                continue
            }
        }
        throw EdgeOneError.allNodesFailed
    }

    /// 双节点并行竞速 GET（DS26 Q3，只给取流用）：串行故障转移在主
    /// 节点冷/慢时要等满 6 秒才切备节点，实测凑出 11–12 秒死等；
    /// 改为两节点同时发、先成功先用，赢家锁定为后续请求的优先
    /// 节点。两节点同参同结果，首个成功即权威。单节点超时 3.7
    /// (40) 由 3s 放宽到 6s：2026-11-20 函数冷路径实测（冷实例
    /// init 0.93–1.68s + 上游长尾）常把双节点一起顶过 3s 造成
    /// 取流全灭，函数侧瘦身后残余冷极值约 5.6s，6s 兜住尾部。
    /// 3.7 (64) T1：6s 是唯一口径——调用点不得再显式传小值覆盖
    /// （(40) 的放宽曾因唯一调用点显式传 3 而从未生效，取证
    /// forensics-2026-11-21-stream-fail §2）。
    /// 3.7 (64) T2：双腿皆败时落 hedge.fail 分腿面包屑（每腿耗
    /// 时＋失败形态 timeout/http<码>/neterr），allNodesFailed
    /// 不再是不可区分的聚合黑箱。
    func requestDataHedged(
        provider: AudioSourceType,
        path: String,
        queryItems: [URLQueryItem] = [],
        perNodeTimeout: TimeInterval = 6
    ) async throws -> Data {
        guard let pair = Self.nodes(for: provider) else {
            throw EdgeOneError.providerUnverified(provider: provider, method: path)
        }
        let bases = [pair.primary, pair.backup]
        // 3.7 (78) 第 5 条超时收敛：单腿 URLRequest 的 6s 是空闲
        // 间隔超时、不是总时长——(77) 日志实证一腿能跑 12,808ms
        // 才判 timeout，hedge 失败路径要等慢腿跑满、整次取流被
        // 拖到 13.4s。本版加总时长硬顶 7s：哨兵任务到点即收官，
        // 两腿一并取消，未归腿记 pending，hedge.fail 带 cap=1。
        // (117) 首败早收：(116) 真机日志实证（2026-12-01）——
        // n1 腿 243ms 拿到 http401 明确失败、n0 腿全程零响应
        // 挂死，竞速被拖满 7s 硬顶才判败（hedge.fail n0=pending
        // n1=243ms/http401 cap=1），随后上层 400ms 后重发新一
        // 次竞速 1.3s 即成。修法：一腿已明确失败后给未归腿
        // 3s 宽限（grace 哨兵），仍无成功即提前判败交上层重
        // 试，不再陪挂死腿睡满 7s。两腿都无任何回音的纯冷启
        // 场景不触发 grace、仍走 7s 硬顶（冷极值 ~5.6s 的成
        // 功腿不被误杀）。
        let deadlineIndex = 99
        let graceIndex = 98
        let hedgeT0 = Date()
        var segGrace117 = false
        var segCap117 = false
        var segWinner117 = -1
        let winner: (Int, Data)? = await withTaskGroup(
            of: (Int, LegOutcome).self
        ) { group in
            for (index, base) in bases.enumerated() {
                group.addTask {
                    (index, await self.fetchLegOutcome(
                        baseURL: base, path: path,
                        queryItems: queryItems, timeout: perNodeTimeout))
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 7_000_000_000)
                return (deadlineIndex, LegOutcome(
                    data: nil, kind: "deadline", elapsedMs: 7000))
            }
            var firstSuccess: (Int, Data)?
            var legs: [Int: LegOutcome] = [:]
            var capped = false
            var graceArmed = false
            for await (index, outcome) in group {
                if index == deadlineIndex {
                    if firstSuccess == nil { capped = true }
                    // 到点收官：取消两腿（URLSession 响应取消），
                    // 任务组排空即返回，不等慢腿跑满自身超时。
                    group.cancelAll()
                    break
                }
                if index == graceIndex {
                    // (117) 宽限到期仍无成功：提前判败（未归腿
                    // 随组取消），hedge.fail 带 grace=1。
                    if firstSuccess == nil { segGrace117 = true }
                    group.cancelAll()
                    break
                }
                legs[index] = outcome
                if let data = outcome.data {
                    firstSuccess = (index, data)
                    segWinner117 = index
                    // 先成先用：取消另一路（URLSession 任务响应取消，
                    // 组排空很快），不再等慢节点跑满超时。
                    group.cancelAll()
                    break
                }
                if legs.count == bases.count {
                    // 两腿皆败已齐：取消 7s 哨兵，不陪它睡满。
                    group.cancelAll()
                    break
                }
                if !graceArmed {
                    // (117) 首腿明确失败：武装 3s 宽限哨兵。
                    graceArmed = true
                    group.addTask {
                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                        return (graceIndex, LegOutcome(
                            data: nil, kind: "grace", elapsedMs: 3000))
                    }
                }
            }
            segCap117 = capped
            if firstSuccess == nil {
                let legText = bases.indices.map { i in
                    let leg = legs[i]
                    return "n\(i)=\(leg?.elapsedMs ?? -1)ms/\(leg?.kind ?? "pending")"
                }.joined(separator: " ")
                Breadcrumbs.log("hedge.fail \(legText)\(capped ? " cap=1" : "")\(segGrace117 ? " grace=1" : "")")
            }
            return firstSuccess
        }
        // (117) 竞速整段计时：与 hedge.fail 对读（ok=0 时看
        // grace/cap 判早收路径是否命中）。
        Breadcrumbs.logSync("p117 hedge seg"
            + " ms=\(Int(Date().timeIntervalSince(hedgeT0) * 1000))"
            + " ok=\(winner != nil ? 1 : 0) winner=\(segWinner117)"
            + " grace=\(segGrace117 ? 1 : 0) cap=\(segCap117 ? 1 : 0)")
        guard let (index, data) = winner else {
            throw EdgeOneError.allNodesFailed
        }
        activeNodeIndex[provider] = index
        return data
    }

    /// hedged 单腿结果（3.7 (64) T2）：成功带数据；失败带形态
    /// 分类，供双腿皆败时落分腿面包屑。请求构造与 fetchOnce
    /// 同口径（GET + Accept + 可选单次超时覆盖）。
    private struct LegOutcome {
        var data: Data?
        var kind: String
        var elapsedMs: Int
    }

    private func fetchLegOutcome(
        baseURL: URL,
        path: String,
        queryItems: [URLQueryItem],
        timeout: TimeInterval?
    ) async -> LegOutcome {
        let start = Date()
        func elapsed() -> Int { Int(Date().timeIntervalSince(start) * 1000) }
        guard var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            return LegOutcome(data: nil, kind: "badurl", elapsedMs: elapsed())
        }
        if !queryItems.isEmpty { components.queryItems = queryItems }
        guard let finalURL = components.url else {
            return LegOutcome(data: nil, kind: "badurl", elapsedMs: elapsed())
        }
        var request = URLRequest(url: finalURL)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let timeout { request.timeoutInterval = timeout }
        do {
            let (data, response) = try await session.data(for: request)
            guard let httpResp = response as? HTTPURLResponse,
                  (200...299).contains(httpResp.statusCode) else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? -1
                return LegOutcome(data: nil, kind: "http\(code)", elapsedMs: elapsed())
            }
            return LegOutcome(data: data, kind: "ok", elapsedMs: elapsed())
        } catch let urlError as URLError {
            return LegOutcome(
                data: nil,
                kind: urlError.code == .timedOut ? "timeout" : "neterr",
                elapsedMs: elapsed())
        } catch {
            return LegOutcome(data: nil, kind: "other", elapsedMs: elapsed())
        }
    }

    // MARK: - 网易云业务方法（实测路由，2026-11-14 全部 200）

    /// 搜索。实测：GET /api/netease/search?keywords=&limit=&type=1 → 200。
    /// 响应体用新形状：songs[].artists / .duration(ms) / .album.picUrl；
    /// 兼容旧键 ar / dt / al 作回退。
    func searchSongs(keywords: String, limit: Int = 30) async throws -> [FoliaTrack] {
        let resp = try await requestJSON(
            provider: .netease,
            path: "/search",
            queryItems: [
                URLQueryItem(name: "keywords", value: keywords),
                URLQueryItem(name: "limit", value: "\(limit)"),
                URLQueryItem(name: "type", value: "1")
            ],
            as: NeteaseSearchResponse.self
        )
        return (resp.result?.songs ?? []).map { $0.toFoliaTrack() }
    }

    /// 取流（/song/url/v1）。VIP 曲 fee=1 回 url:null/code:404 → 抛 streamURLMissing，
    /// 由 QueueManager 走失败跳歌 + 熔断，不写死过期 URL。
    /// 实测：id 1973665667《海屿你》（fee=8）回真实 URL code:200，expi=1200 秒。
    /// 3.7 (30)：取流附登录会话 cookie，与数据链（NativeDataClient）
    /// 同构走 `cookie` 查询参数。根因实测（2026-11-20）：网易云有一
    /// 类非 VIP 歌只给登录会话发流地址——如 id 3348561713《你得先是
    /// 你自己》（fee=8，登录态 App 内带「免」标可播）匿名请求两档
    /// 音质均回 url:null/code:404/cannotListenReason:1；此前取流链
    /// 全程匿名，这类歌被误判 streamURLMissing。cookie 复用
    /// NativeDataClient.webCookie() 的既有缓存/现读机制；取不到
    /// （未登录）时保持匿名请求，不报错、不阻断。附后仍回空才抛
    /// streamURLMissing（真不可播）。cookie 本体是凭据绝不写日志，
    /// 面包屑只记 yes/no。
    func fetchSongStreamURL(provider: AudioSourceType, songId: String) async throws -> URL {
        guard provider == .netease else {
            // TODO(M3)：QQ/酷狗取流路由与响应体未实测核对，先不提供，防误接。
            throw EdgeOneError.providerUnverified(provider: provider, method: "song/url/v1")
        }
        let rawId = songId.replacingOccurrences(of: "ncm_", with: "")
        let cookie = await NativeDataClient.shared.webCookie()
        // (78) 第 5 条见证修复：旧行写 cookie=yes/no，但日志管
        // 线对 cookie= 一律脱敏成 <redacted>，yes/no 根本落不
        // 下来——(77) 日志里判不出当时带没带会话。改用 sess=
        // 键（1=带会话、0=匿名），不再被脱敏规则吞掉。
        let sessFlag = cookie != nil ? "1" : "0"
        // 音质档位（3.7 (62) WC 簇）：读 SettingsStore.streamQuality62
        // （播放面板音质页签写），默认 exhigh 与既有行为一致；
        // 后端对 lossless/hires 是否认账待真机验，见 (62) 报告。
        // (78) 第 5 条数据通路对齐（定案）：网页版取流原式带
        // randomCNIP=true&https=true（folia-major netease.ts），
        // 本客户端此前漏 randomCNIP。2026-11-24 本机对照实测
        // （同一函数、同一 level=exhigh、匿名）：1959667347 与
        // 486188245 不带 randomCNIP 均回 url:null/code:404/
        // cannotListenReason:1，带上即回真实地址——(77) 两首
        // 「有资源却播不了」的主因在此（函数启动时已备随机
        // CN IP，参数置真才用）。https=true 同步对齐网页口径。
        var queryItems = [
            URLQueryItem(name: "id", value: rawId),
            URLQueryItem(name: "level", value: SettingsStore.streamQuality62),
            URLQueryItem(name: "randomCNIP", value: "true"),
            URLQueryItem(name: "https", value: "true")
        ]
        if let cookie {
            queryItems.append(URLQueryItem(name: "cookie", value: cookie))
        }
        // 取流走并行竞速（DS26）：串行故障转移实测凑出 11–12 秒死等。
        // 单节点超时走 requestDataHedged 默认 6s（3.7 (64) T1：
        // 此前此处显式传 3，(40) 的 6s 放宽因此从未生效；函数
        // 延迟实测双峰、慢峰 2.2–4.7s，3s 正切慢峰腰部造成免费
        // 歌批量误杀，取证 forensics-2026-11-21-stream-fail §2/§5）。
        // 竞速两节点共用同一份 queryItems，同带同一 cookie。
        // (117) 取流计时（自竞速发起到解码收口；会话串的
        // 获取在此之前、走 webCookie 自有落痕）：(116) 实测
        // resolve 8.4s 里竞速首败占 7s（见 requestDataHedged
        // 的 (117) 注），下一包按 p117 hedge seg 对读。
        let streamT0 = Date()
        let resp: NeteaseSongURLResponse
        do {
            let data = try await requestDataHedged(
                provider: .netease,
                path: "/song/url/v1",
                queryItems: queryItems
            )
            resp = try JSONDecoder().decode(NeteaseSongURLResponse.self, from: data)
        } catch {
            Breadcrumbs.logSync("p117 stream seg"
                + " ms=\(Int(Date().timeIntervalSince(streamT0) * 1000))"
                + " songId=\(rawId) ok=0")
            Breadcrumbs.log("stream.fetch songId=\(rawId) sess=\(sessFlag) result=failed")
            // (78) 第 5 条：整次取流终败收口行——与紧邻的
            // hedge.fail 分腿行成对，下轮日志一眼判「哪腿先死、
            // 401 是节点保护还是上游真无权」（sess 判会话在否）。
            Breadcrumbs.log("stream.fail78 songId=\(rawId) sess=\(sessFlag)")
            throw error
        }
        guard let urlStr = resp.data?.first?.url,
              let url = URL(string: urlStr.replacingOccurrences(of: "http://", with: "https://")) else {
            Breadcrumbs.logSync("p117 stream seg"
                + " ms=\(Int(Date().timeIntervalSince(streamT0) * 1000))"
                + " songId=\(rawId) ok=missing")
            Breadcrumbs.log("stream.fetch songId=\(rawId) sess=\(sessFlag) result=missing")
            throw EdgeOneError.streamURLMissing
        }
        Breadcrumbs.logSync("p117 stream seg"
            + " ms=\(Int(Date().timeIntervalSince(streamT0) * 1000))"
            + " songId=\(rawId) ok=1")
        Breadcrumbs.log("stream.fetch songId=\(rawId) sess=\(sessFlag) result=ok")
        return url
    }

    /// 歌词。实测：GET /api/netease/lyric?id=1973665667 → 200，lrc.lyric 为 LRC 文本。
    func fetchLyricText(songId: String) async throws -> String {
        let rawId = songId.replacingOccurrences(of: "ncm_", with: "")
        let resp = try await requestJSON(
            provider: .netease,
            path: "/lyric",
            queryItems: [URLQueryItem(name: "id", value: rawId)],
            as: NeteaseLyricResponse.self
        )
        return resp.lrc?.lyric ?? ""
    }

    /// 歌词全量（3.7 (19)）：GET /api/netease/lyric/new 一次返回
    /// lrc + yrc（实测 2026-11-19：id 529319768 → 200，yrc
    /// version 12、逐字戳齐全）。墙链据此优先用 YRC 派生行时刻
    /// 与逐字扫光，与 Web 详情页（同走 /lyric/new）同源时刻表；
    /// yrc 缺失/为空时调用方回落 lrc。舞台/Web 桥仍用上面的
    /// fetchLyricText，本方法只供墙链。
    /// 3.7 (64)：顺带回 nolyric 标志（源头纯音乐标记），供仓库
    /// 做纯音乐识别（审计 A-6）；字段缺失时按 false 处理。
    func fetchLyricBundle(songId: String) async throws -> (lrc: String, yrc: String?, nolyric: Bool) {
        let rawId = songId.replacingOccurrences(of: "ncm_", with: "")
        let resp = try await requestJSON(
            provider: .netease,
            path: "/lyric/new",
            queryItems: [URLQueryItem(name: "id", value: rawId)],
            as: NeteaseLyricNewResponse.self
        )
        let yrc = resp.yrc?.lyric
        return (resp.lrc?.lyric ?? "", (yrc?.isEmpty == false) ? yrc : nil,
                resp.nolyric ?? false)
    }

    /// (110) F / DS 第 4 条：/lyric/new 通路观测结果——现行
    /// requestJSON 把 HTTP 状态/响应字节/失败形态全吞进 throws，
    /// bundle 腿失败时仓库只能 `try?` 得到 nil，日志定不了
    /// 「请求没发/被拒/超时/解码失败」。本结构把四项原样带回。
    struct LyricNewFetch110 {
        /// 解码成功的 bundle（lrc/yrc/nolyric）；任一节点失败
        /// 或解码失败为 nil。
        let bundle: (lrc: String, yrc: String?, nolyric: Bool)?
        /// 命中节点 HTTP 状态；全节点失败 = 最后一次的状态，
        /// 无响应（超时/网络错）= -1。
        let status: Int
        /// 命中响应字节数；失败 = 0。
        let bytes: Int
        /// 命中节点下标（0 主 / 1 备）；失败 = -1。
        let node: Int
        /// 失败原因枚举：http / timeout / network / decode；
        /// 成功 = nil。
        let failure: String?
    }

    /// (110) F：观测版 /lyric/new 取数——节点故障转移顺序与
    /// requestData 逐字同口径（锁定节点优先、失败切备、命中
    /// 回锁），但不抛错：状态/字节/失败枚举随结果回带，供仓
    /// 库落 `p110 lyric new` 定通路。解码形状与 fetchLyricBundle
    /// 同一 DTO（NeteaseLyricNewResponse），两路结果必须一致。
    func fetchLyricBundleObserved110(songId: String) async -> LyricNewFetch110 {
        let rawId = songId.replacingOccurrences(of: "ncm_", with: "")
        guard let pair = Self.nodes(for: .netease) else {
            return LyricNewFetch110(bundle: nil, status: -1, bytes: 0,
                                    node: -1, failure: "network")
        }
        let bases = [pair.primary, pair.backup]
        let startIndex = activeNodeIndex[.netease] ?? 0
        var lastStatus = -1
        var lastFailure: String? = "network"
        for attempt in 0..<bases.count {
            let index = (startIndex + attempt) % bases.count
            let observed = await fetchOnceObserved110(
                baseURL: bases[index], path: "/lyric/new",
                queryItems: [URLQueryItem(name: "id", value: rawId)])
            guard let data = observed.data, observed.failure == nil else {
                lastStatus = observed.status
                lastFailure = observed.failure ?? "network"
                continue
            }
            activeNodeIndex[.netease] = index
            guard let resp = try? JSONDecoder().decode(
                NeteaseLyricNewResponse.self, from: data) else {
                return LyricNewFetch110(bundle: nil, status: observed.status,
                                        bytes: data.count, node: index,
                                        failure: "decode")
            }
            let yrc = resp.yrc?.lyric
            return LyricNewFetch110(
                bundle: (resp.lrc?.lyric ?? "",
                         (yrc?.isEmpty == false) ? yrc : nil,
                         resp.nolyric ?? false),
                status: observed.status, bytes: data.count,
                node: index, failure: nil)
        }
        return LyricNewFetch110(bundle: nil, status: lastStatus, bytes: 0,
                                node: -1, failure: lastFailure)
    }

    /// (110) F：fetchOnce 的观测孪生——URL 拼装与请求头逐字
    /// 同口径，但把结果分类回带（非 2xx = http、URLError 超时
    /// = timeout、其余网络错 = network），不抛错。
    private func fetchOnceObserved110(
        baseURL: URL,
        path: String,
        queryItems: [URLQueryItem]
    ) async -> (data: Data?, status: Int, failure: String?) {
        guard var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            return (nil, -1, "network")
        }
        if !queryItems.isEmpty { components.queryItems = queryItems }
        guard let finalURL = components.url else {
            return (nil, -1, "network")
        }
        var request = URLRequest(url: finalURL)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            guard let httpResp = response as? HTTPURLResponse else {
                return (nil, -1, "network")
            }
            guard (200...299).contains(httpResp.statusCode) else {
                return (nil, httpResp.statusCode, "http")
            }
            return (data, httpResp.statusCode, nil)
        } catch let error as URLError {
            return (nil, -1, error.code == .timedOut ? "timeout" : "network")
        } catch {
            return (nil, -1, "network")
        }
    }

    /// 酷狗歌词两步链（3.7 (64)，审计 R-1）：GET /search/lyric?hash=
    /// 取候选（id + accesskey），再 GET /lyric?id=&accesskey=&fmt=lrc
    /// &charset=utf8 取 content（base64 LRC，解码失败时按原文用，
    /// 与抽样脚本同口径）。函数端现成，2026-11-21 实测 20/20 供词
    /// （forensics-2026-11-21-lyric-missing-audit B-2）。无候选/
    /// 无内容返回空串（源头无词语义），网络失败原样抛。
    func fetchKugouLyricText(hash: String) async throws -> String {
        let search = try await requestJSON(
            provider: .kugou,
            path: "/search/lyric",
            queryItems: [URLQueryItem(name: "hash", value: hash)],
            as: KugouLyricSearchResponse.self
        )
        guard let candidate = search.candidates?.first,
              let accesskey = candidate.accesskey, !accesskey.isEmpty else {
            return ""
        }
        let resp = try await requestJSON(
            provider: .kugou,
            path: "/lyric",
            queryItems: [
                URLQueryItem(name: "id", value: candidate.id),
                URLQueryItem(name: "accesskey", value: accesskey),
                URLQueryItem(name: "fmt", value: "lrc"),
                URLQueryItem(name: "charset", value: "utf8")
            ],
            as: KugouLyricResponse.self
        )
        guard let content = resp.content, !content.isEmpty else { return "" }
        if let data = Data(base64Encoded: content),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return content
    }

    /// QQ 歌词（3.7 (64)，审计 R-2 的 App 侧通路）：GET /lyric?songmid=。
    /// ⚠️ 函数端该路由当前未实装——2026-11-21 实测回 501
    /// 「/lyric is not implemented」（函数自报清单却称 getLyrics=
    /// true，清单与实装矛盾，缺口在函数端，见交付报告外部依赖
    /// 节）。本方法只把 App 侧通路接好：函数补齐前调用恒抛错，
    /// 仓库据此把 QQ 歌标 platformPending（UI 明示未接入），不
    /// 冒充已通；响应形状按网易云同族 {lrc:{lyric}} 假设并兼容
    /// {lyric} 平铺键，函数实装后须以真回包复核形状。
    func fetchQQLyricText(songmid: String) async throws -> String {
        let resp = try await requestJSON(
            provider: .qq,
            path: "/lyric",
            queryItems: [URLQueryItem(name: "songmid", value: songmid)],
            as: QQLyricResponse.self
        )
        return resp.lrc?.lyric ?? resp.lyric ?? ""
    }

    // MARK: - (87) 评论（三家接口主代理 2026-11-25 curl 实测在线，零后端改动）

    /// 评论统一入口。按 track.sourceType 分三家解析；本地曲目无评论
    /// 通路，抛 providerUnverified（面板层据 sourceType 先行拦截显
    /// 示「本地歌曲暂无评论」，走到这里属调用方疏漏）。解析/网络
    /// 失败一律原样抛，不静默吞——面板层显示错误态＋重试。
    func fetchComments87(track: FoliaTrack, limit: Int = 20) async throws -> [FoliaComment87] {
        switch track.sourceType {
        case .netease:
            return try await fetchNeteaseComments87(track: track, limit: limit)
        case .kugou:
            return try await fetchKugouComments87(track: track, limit: limit)
        case .qq:
            return try await fetchQQComments87(track: track, limit: limit)
        case .local:
            throw EdgeOneError.providerUnverified(provider: .local, method: "comment/music")
        }
    }

    /// FoliaTrack.id 去来源前缀取原始 id：网易云 "ncm_<数字>"→数字、
    /// QQ "qq_<songmid>"→songmid、酷狗 "kg_<FileHash>"→FileHash；
    /// 无前缀（旧数据）原样返回。
    private static func rawId87(of track: FoliaTrack) -> String {
        for prefix in ["ncm_", "qq_", "kg_", "local_"] where track.id.hasPrefix(prefix) {
            return String(track.id.dropFirst(prefix.count))
        }
        return track.id
    }

    /// 评论时间文案（解析时定稿）：1 小时内「x分钟前」、当天
    /// 「x小时前」、30 天内「x天前」，更久回日期 yyyy-MM-dd。
    private static func commentTimeText87(from date: Date) -> String {
        let seconds = max(0, Date().timeIntervalSince(date))
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(Int(seconds / 60))分钟前" }
        if seconds < 86400 { return "\(Int(seconds / 3600))小时前" }
        if seconds < 86400 * 30 { return "\(Int(seconds / 86400))天前" }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    /// 网易云：GET /comment/music?id=<数字id>&limit= → hotComments[]
    /// （热门，置顶）＋ comments[]（最新）。字段 2026-11-25 实测：
    /// content / user.nickname / user.avatarUrl / likedCount /
    /// time（毫秒时间戳）。
    private func fetchNeteaseComments87(track: FoliaTrack, limit: Int) async throws -> [FoliaComment87] {
        let resp = try await requestJSON(
            provider: .netease,
            path: "/comment/music",
            queryItems: [
                URLQueryItem(name: "id", value: Self.rawId87(of: track)),
                URLQueryItem(name: "limit", value: "\(limit)")
            ],
            as: NeteaseComments87Response.self
        )
        func map(_ item: NeteaseComments87Response.Item) -> FoliaComment87? {
            guard let content = item.content, !content.isEmpty else { return nil }
            let date = item.time.map { Date(timeIntervalSince1970: Double($0) / 1000.0) }
            return FoliaComment87(
                nickname: item.user?.nickname ?? "匿名用户",
                content: content,
                avatarURL: item.user?.avatarUrl.flatMap(Self.secureURL),
                likedCount: item.likedCount ?? 0,
                timeText: date.map(Self.commentTimeText87(from:)) ?? "")
        }
        let hot = (resp.hotComments ?? []).compactMap(map)
        let latest = (resp.comments ?? []).compactMap(map)
        return hot + latest
    }

    /// 酷狗两步链：GET /privilege/lite?hash=<FileHash> →
    /// data[0].album_audio_id（mixsongid）；再 GET
    /// /comment/music?mixsongid=&page=1&pagesize= → list[]。
    /// list 字段 2026-11-25 以 hash B3A52A7A958BF0AED0EBFBA2E9A818B7 /
    /// mixsongid 32100650 实测确认：content / user_name（昵称）/
    /// user_pic（头像）/ like.count（点赞，likenum 同值回退）/
    /// addtime（"yyyy-MM-dd HH:mm:ss" 字符串，非时间戳）。
    private func fetchKugouComments87(track: FoliaTrack, limit: Int) async throws -> [FoliaComment87] {
        let hash = Self.rawId87(of: track)
        let privilege = try await requestJSON(
            provider: .kugou,
            path: "/privilege/lite",
            queryItems: [URLQueryItem(name: "hash", value: hash)],
            as: KugouPrivilege87Response.self
        )
        guard let mixsongid = privilege.data?.first?.album_audio_id else {
            throw EdgeOneError.invalidResponse
        }
        let resp = try await requestJSON(
            provider: .kugou,
            path: "/comment/music",
            queryItems: [
                URLQueryItem(name: "mixsongid", value: "\(mixsongid)"),
                URLQueryItem(name: "page", value: "1"),
                URLQueryItem(name: "pagesize", value: "\(limit)")
            ],
            as: KugouComments87Response.self
        )
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        timeFormatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        return (resp.list ?? []).compactMap { item in
            guard let content = item.content, !content.isEmpty else { return nil }
            let date = item.addtime.flatMap { timeFormatter.date(from: $0) }
            return FoliaComment87(
                nickname: item.user_name ?? "匿名用户",
                content: content,
                avatarURL: item.user_pic.flatMap(Self.secureURL),
                likedCount: item.like?.count ?? item.like?.likenum ?? 0,
                timeText: date.map(Self.commentTimeText87(from:)) ?? (item.addtime ?? ""))
        }
    }

    /// QQ 两步链：先 GET /search?keywords=<歌名> 在 data.song.list
    /// 里按 songmid 匹配取数字 songid（形状与 SearchWorkspaceView
    /// 的 parseQQSearch62 同源假设：list[].songmid / .songid）；
    /// 再 GET /comment/list?id=<songid>&page=0&limit=&biztype=1 →
    /// data.comment.commentlist[]。评论字段 2026-11-25 以
    /// id=97773 实测确认：rootcommentcontent / nick / avatarurl /
    /// praisenum / time（秒时间戳）。page>0 需 cursor，面板只取
    /// 第一页。搜索匹配不到 songid 抛 invalidResponse（不冒充空评论）。
    private func fetchQQComments87(track: FoliaTrack, limit: Int) async throws -> [FoliaComment87] {
        let songmid = Self.rawId87(of: track)
        let search = try await requestJSON(
            provider: .qq,
            path: "/search",
            queryItems: [
                URLQueryItem(name: "keywords", value: track.title),
                URLQueryItem(name: "limit", value: "30"),
                URLQueryItem(name: "type", value: "1")
            ],
            as: QQSearch87Response.self
        )
        guard let songid = search.data?.song?.list?
            .first(where: { $0.songmid == songmid })?.songid else {
            throw EdgeOneError.invalidResponse
        }
        let resp = try await requestJSON(
            provider: .qq,
            path: "/comment/list",
            queryItems: [
                URLQueryItem(name: "id", value: "\(songid)"),
                URLQueryItem(name: "page", value: "0"),
                URLQueryItem(name: "limit", value: "\(limit)"),
                URLQueryItem(name: "biztype", value: "1")
            ],
            as: QQComments87Response.self
        )
        return (resp.data?.comment?.commentlist ?? []).compactMap { item in
            guard let content = item.rootcommentcontent, !content.isEmpty else { return nil }
            let date = item.time.map { Date(timeIntervalSince1970: Double($0)) }
            return FoliaComment87(
                nickname: item.nick ?? "匿名用户",
                content: content,
                avatarURL: item.avatarurl.flatMap(Self.secureURL),
                likedCount: item.praisenum ?? 0,
                timeText: date.map(Self.commentTimeText87(from:)) ?? "")
        }
    }

    /// 歌单详情。实测：GET /api/netease/playlist/detail?id=19723756（飙升榜）→ 200。
    func fetchPlaylistDetail(playlistId: String) async throws -> NeteasePlaylistDetail {
        let resp = try await requestJSON(
            provider: .netease,
            path: "/playlist/detail",
            queryItems: [URLQueryItem(name: "id", value: playlistId)],
            as: NeteasePlaylistDetailResponse.self
        )
        guard let playlist = resp.playlist else { throw EdgeOneError.invalidResponse }
        return playlist
    }

    /// 歌曲详情批量取（歌单页补齐曲目元数据）。实测 2026-11-16：
    /// GET /api/netease/song/detail?ids=1973665667,186016 → 200，songs[] 含
    /// ar / al（含 picUrl）/ dt。按 200 首分片并发取，按入参顺序拼回。
    func fetchSongDetails(ids: [Int]) async throws -> [FoliaTrack] {
        guard !ids.isEmpty else { return [] }
        // 分片并行取（3.4）：顺序分片在几百首的歌单上要串行等多个往返，
        // TaskGroup 并发后总时长≈最慢的一片。
        let chunkSize = 100
        let chunks: [[Int]] = stride(from: 0, to: ids.count, by: chunkSize).map {
            Array(ids[$0..<min($0 + chunkSize, ids.count)])
        }
        var byId: [Int: FoliaTrack] = [:]
        try await withThrowingTaskGroup(of: [SongDetailDTO].self) { group in
            for chunk in chunks {
                group.addTask {
                    let resp = try await self.requestJSON(
                        provider: .netease,
                        path: "/song/detail",
                        queryItems: [URLQueryItem(name: "ids", value: chunk.map(String.init).joined(separator: ","))],
                        as: NeteaseSongDetailResponse.self
                    )
                    return resp.songs ?? []
                }
            }
            for try await songs in group {
                for song in songs {
                    byId[song.id] = song.toFoliaTrack()
                }
            }
        }
        // 保持歌单原序；接口没回的 id 直接跳过（已下架等）。
        return ids.compactMap { byId[$0] }
    }

    /// 推荐歌单（免登录）。实测 2026-11-16：GET /api/netease/personalized?limit= → 200。
    func fetchPersonalizedPlaylists(limit: Int = 30) async throws -> [PlaylistSummary] {
        let resp = try await requestJSON(
            provider: .netease,
            path: "/personalized",
            queryItems: [URLQueryItem(name: "limit", value: "\(limit)")],
            as: NeteasePersonalizedResponse.self
        )
        return (resp.result ?? []).map {
            PlaylistSummary(id: $0.id, name: $0.name,
                            coverURL: $0.picUrl.flatMap(Self.secureURL),
                            trackCount: $0.trackCount ?? 0,
                            playCount: $0.playCount,
                            copywriter: $0.copywriter)
        }
    }

    /// 排行榜（免登录）。实测 2026-11-16：GET /api/netease/toplist → 200，
    /// list[] 的 id 可直接喂 fetchPlaylistDetail。
    func fetchToplist() async throws -> [PlaylistSummary] {
        let resp = try await requestJSON(
            provider: .netease,
            path: "/toplist",
            queryItems: [],
            as: NeteaseToplistResponse.self
        )
        return (resp.list ?? []).map {
            PlaylistSummary(id: $0.id, name: $0.name,
                            coverURL: $0.coverImgUrl.flatMap(Self.secureURL),
                            trackCount: $0.trackCount ?? 0,
                            playCount: $0.playCount,
                            updateFrequency: $0.updateFrequency,
                            toplistType: $0.ToplistType)
        }
    }

    // MARK: - 探索页货架（neteaseExplore 映射，2026-11-16 移植）

    /// 网易云首页 blocks 第一页（/homepage/block/page）。映射 folia-major
    /// neteaseExplore.shelvesOf：剔除榜单块（排行榜另有分区）与听歌记录块
    /// （RECENT/HISTORY 或标题以「最近」开头），块内条目按 key 去重；
    /// 资源种类只认 song/list/album，其余（播客/视频/数字专辑）跳过。
    /// 后续 blocks 页（cursor 翻页）本轮未映射，见移植报告偏差清单。
    func fetchHomeBlockSections() async throws -> [ExploreFeedSection] {
        let resp = try await requestJSON(
            provider: .netease,
            path: "/homepage/block/page",
            queryItems: [URLQueryItem(name: "refresh", value: "false")],
            as: NeteaseHomeBlocksResponse.self
        )
        var sections: [ExploreFeedSection] = []
        var usedIds = Set<String>()
        for block in resp.data?.blocks ?? [] {
            let code = block.blockCode ?? ""
            let title = block.uiElement?.subTitle?.title ?? block.uiElement?.mainTitle?.title ?? ""
            if code == "HOMEPAGE_BLOCK_TOPLIST" { continue }
            if code.contains("RECENT") || code.contains("HISTORY") || title.hasPrefix("最近") { continue }
            var seen = Set<String>()
            var items: [ExploreItem] = []
            for creative in block.creatives ?? [] {
                for resource in creative.resources ?? [] {
                    guard let item = Self.exploreItem(of: resource) else { continue }
                    if seen.contains(item.id) { continue }
                    seen.insert(item.id)
                    items.append(item)
                }
            }
            if items.isEmpty || title.isEmpty { continue }
            var sectionId = "netease-block-\(code)"
            var suffix = 2
            while usedIds.contains(sectionId) {
                sectionId = "netease-block-\(code)-\(suffix)"
                suffix += 1
            }
            usedIds.insert(sectionId)
            sections.append(ExploreFeedSection(id: sectionId, title: title, items: items))
        }
        return sections
    }

    /// 首页 block 的一条资源 → 探索条目（对应源码 itemOf）。
    private static func exploreItem(of resource: HomeBlockResourceDTO) -> ExploreItem? {
        let info = resource.resourceExtInfo
        if resource.resourceType == "song" {
            guard var dto = info?.songData ?? info?.song, dto.id != 0 else { return nil }
            // 歌曲自带封面缺失时用资源图（源码同规则）。
            if dto.album?.picUrl == nil, let cover = resource.uiElement?.image?.imageUrl {
                dto = dto.withAlbumCover(cover)
            }
            return .song(dto.toFoliaTrack())
        }
        guard let rawId = resource.resourceId?.value, rawId > 0,
              let name = resource.uiElement?.mainTitle?.title, !name.isEmpty else { return nil }
        let cover = resource.uiElement?.image?.imageUrl.flatMap(Self.secureURL)
        if resource.resourceType == "list" {
            return .collection(ExploreCollection(
                kind: .playlist, id: rawId, name: name, coverURL: cover,
                subtitle: "歌单"))
        }
        if resource.resourceType == "album" {
            let artists = (info?.artists ?? []).map(\.name).filter { !$0.isEmpty }.joined(separator: ", ")
            return .collection(ExploreCollection(
                kind: .album, id: rawId, name: name, coverURL: cover,
                subtitle: artists.isEmpty ? "专辑" : artists))
        }
        return nil
    }

    /// 新歌速递（/top/song?type=0，一次回约 100 首旧格式歌曲）。
    /// 对应 neteaseExplore 的 NEW_SONGS 货架（listShelf 整表分批）。
    func fetchNewSongs() async throws -> [FoliaTrack] {
        let resp = try await requestJSON(
            provider: .netease,
            path: "/top/song",
            queryItems: [URLQueryItem(name: "type", value: "0")],
            as: NeteaseTopSongResponse.self
        )
        return (resp.data ?? []).map { $0.toFoliaTrack() }
    }

    /// 新碟上架（/album/new 分页）。对应 neteaseExplore 的 NEW_ALBUMS 分页货架。
    /// 返回本页专辑与总数（hasMore 由调用方按 offset+count < total 判定）。
    func fetchNewAlbums(limit: Int, offset: Int) async throws -> (albums: [ExploreCollection], total: Int) {
        let resp = try await requestJSON(
            provider: .netease,
            path: "/album/new",
            queryItems: [
                URLQueryItem(name: "limit", value: "\(limit)"),
                URLQueryItem(name: "offset", value: "\(offset)")
            ],
            as: NeteaseNewAlbumsResponse.self
        )
        let albums = (resp.albums ?? []).map { dto in
            let artists = (dto.artists ?? []).map(\.name).filter { !$0.isEmpty }.joined(separator: ", ")
            return ExploreCollection(
                kind: .album, id: dto.id, name: dto.name,
                coverURL: dto.picUrl.flatMap(Self.secureURL),
                subtitle: artists.isEmpty ? "专辑" : artists)
        }
        return (albums, resp.total ?? 0)
    }

    /// 相似歌曲（/simi/song）。对应 neteaseExplore 的相似货架数据源（每首约 5 首）。
    func fetchSimilarSongs(songId: Int) async throws -> [FoliaTrack] {
        let resp = try await requestJSON(
            provider: .netease,
            path: "/simi/song",
            queryItems: [URLQueryItem(name: "id", value: "\(songId)")],
            as: NeteaseSimilarResponse.self
        )
        return (resp.songs ?? []).map { $0.toFoliaTrack() }
    }

    /// 专辑详情（/album?id=）：专辑信息 + 全部曲目一次回。
    func fetchAlbumDetail(albumId: String) async throws -> NeteaseAlbumDetail {
        let resp = try await requestJSON(
            provider: .netease,
            path: "/album",
            queryItems: [URLQueryItem(name: "id", value: albumId)],
            as: NeteaseAlbumDetailResponse.self
        )
        guard let album = resp.album else { throw EdgeOneError.invalidResponse }
        return NeteaseAlbumDetail(info: album, tracks: (resp.songs ?? []).map { $0.toFoliaTrack() })
    }

    /// http → https + URL 化（网易云图片 CDN 地址归一化）。
    private static func secureURL(_ text: String) -> URL? {
        URL(string: text.replacingOccurrences(of: "http://", with: "https://"))
    }

    // MARK: - QQ / 酷狗（M1 仅留 raw 逃生口，类型化方法待 M3 核对）

    /// QQ/酷狗搜索原始数据（不解码）。已知：/api/qq/search 用当前参数回 400，
    /// 参数待核对；/api/kugou/search 曾回 200 但响应体形状未核对。
    /// TODO(M3)：核对参数与形状后接类型化 DTO，再开放给 QueueManager。
    func searchRaw(provider: AudioSourceType, keywords: String, limit: Int = 30) async throws -> Data {
        try await requestData(
            provider: provider,
            path: "/search",
            queryItems: [
                URLQueryItem(name: "keywords", value: keywords),
                URLQueryItem(name: "limit", value: "\(limit)"),
                URLQueryItem(name: "type", value: "1")
            ]
        )
    }

    // MARK: - 流地址探测（delegate，收到响应头即 cancel，不拉整首歌）

    /// 探测音频流是否支持 HTTP 206 Partial Content：
    /// - 206 → 直连 AVPlayer，性能最佳；
    /// - 200（网关吞 Range）→ 改走 folia-stream 自定义 Scheme，
    ///   由 RangeStreamResourceLoader 做 200→206 切片代理。
    /// 302 跟随策略：m801.music.126.net 实测直连通，无需特殊 header/cookie，
    /// 默认跟随（不盲抄拒绝跟随；平台流地址若以 302 分发到 CDN，拒绝跟随会被误判）。
    /// Range 支持探测结果按主机缓存（3.6 (3)）：同一 CDN 主机的探测结论
    /// 全程复用，不再每首歌都先打一发探测请求（最长 4 秒）才开始备播——
    /// 这是切歌慢的一个固定成本。探测失败（超时）按不支持缓存，避免反复
    /// 在坏网络上重试探测；结论错了也只是多走一遍自定义加载器，不致命。
    private static var rangeSupportCache: [String: Bool] = [:]
    private static let rangeSupportCacheLock = NSLock()

    func resolvePlayableURL(rawStreamURL: URL) async -> URL {
        let host = rawStreamURL.host ?? ""
        let supportsRange: Bool
        Self.rangeSupportCacheLock.lock()
        let cached = Self.rangeSupportCache[host]
        Self.rangeSupportCacheLock.unlock()
        if let cached {
            supportsRange = cached
        } else {
            supportsRange = await probeRangeSupport(url: rawStreamURL)
            Self.rangeSupportCacheLock.lock()
            Self.rangeSupportCache[host] = supportsRange
            Self.rangeSupportCacheLock.unlock()
        }
        if supportsRange { return rawStreamURL }
        var comps = URLComponents(url: rawStreamURL, resolvingAgainstBaseURL: false)
        comps?.scheme = RangeStreamResourceLoader.customScheme
        return comps?.url ?? rawStreamURL
    }

    /// 只读缓存版（DS26：Range 探测后置）：host 的 Range 支持已探明
    /// 才返回改写结果；未探明返回 nil，调用方先按原地址起播、后台
    /// 跑 resolvePlayableURL 把缓存探热，不让探测挡起播。
    func cachedRangeResolvedURL(rawStreamURL: URL) -> URL? {
        let host = rawStreamURL.host ?? ""
        Self.rangeSupportCacheLock.lock()
        let cached = Self.rangeSupportCache[host]
        Self.rangeSupportCacheLock.unlock()
        guard let supportsRange = cached else { return nil }
        if supportsRange { return rawStreamURL }
        var comps = URLComponents(url: rawStreamURL, resolvingAgainstBaseURL: false)
        comps?.scheme = RangeStreamResourceLoader.customScheme
        return comps?.url ?? rawStreamURL
    }

    /// delegate 探测：收到响应头判定 206/200 后立即 cancel，禁止 data(for:) 拉整首歌。
    private func probeRangeSupport(url: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            var probe = URLRequest(url: url)
            probe.httpMethod = "GET"
            probe.setValue("bytes=0-1", forHTTPHeaderField: "Range")
            probe.timeoutInterval = 4.0

            let delegate = RangeProbeDelegate(continuation: continuation)
            let probeSession = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
            delegate.session = probeSession
            let task = probeSession.dataTask(with: probe)
            task.resume()
        }
    }
}

// MARK: - 探测 delegate（收到响应头即判定 + cancel）

private final class RangeProbeDelegate: NSObject, URLSessionDataDelegate {
    private var continuation: CheckedContinuation<Bool, Never>?
    private var resumed = false
    var session: URLSession?

    init(continuation: CheckedContinuation<Bool, Never>) {
        self.continuation = continuation
    }

    private func finish(_ value: Bool) {
        guard !resumed else { return }
        resumed = true
        continuation?.resume(returning: value)
        continuation = nil
        // 探测 session 用后即 invalidate（与流式 session 同型问题，不留累积）。
        session?.finishTasksAndInvalidate()
        session = nil
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        // 206 = 原生支持 Range；200 = 网关吞 Range，需走本地切片代理。
        let supportsRange = (response as? HTTPURLResponse)?.statusCode == 206
        completionHandler(.cancel)
        dataTask.cancel()
        finish(supportsRange)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // 超时 / 网络失败 / 被 cancel 后走到这里：按不支持 Range 处理。
        finish(false)
    }
}

// MARK: - 网易云响应 DTO（按 2026-11-14 实测形状；旧键仅作回退）

private struct NeteaseSearchResponse: Decodable {
    let result: SearchResult?
    struct SearchResult: Decodable {
        let songs: [SongDTO]?
    }
    struct SongDTO: Decodable {
        let id: Int
        let name: String
        let duration: Int?      // 实测键：毫秒
        let dt: Int?            // 旧键回退：毫秒
        let artists: [ArtistDTO]?
        let ar: [ArtistDTO]?    // 旧键回退
        let album: AlbumDTO?
        let al: AlbumDTO?       // 旧键回退
        let fee: Int?

        struct ArtistDTO: Decodable { let name: String }
        struct AlbumDTO: Decodable {
            let name: String
            let picUrl: String?
        }

        func toFoliaTrack() -> FoliaTrack {
            let artistList = artists ?? ar ?? []
            let artistNames = artistList.map(\.name).joined(separator: " / ")
            let albumInfo = album ?? al
            let secureArt = albumInfo?.picUrl?.replacingOccurrences(of: "http://", with: "https://")
            let durationMs = duration ?? dt ?? 0
            return FoliaTrack(
                id: "ncm_\(id)",
                sourceType: .netease,
                title: name,
                artist: artistNames.isEmpty ? "未知歌手" : artistNames,
                album: albumInfo?.name ?? "",
                duration: Double(durationMs) / 1000.0,
                artworkURL: secureArt.flatMap { URL(string: $0) },
                fee: fee
            )
        }
    }
}

private struct NeteaseSongURLResponse: Decodable {
    let data: [Item]?
    struct Item: Decodable {
        let id: Int?
        let url: String?
        let code: Int?
    }
}

private struct NeteaseLyricResponse: Decodable {
    let lrc: LrcBody?
    struct LrcBody: Decodable { let lyric: String? }
}

/// /lyric/new 响应：lrc 与 yrc 同构（{version, lyric}），只取文本。
/// nolyric（3.7 (64)）：源头纯音乐标记，缺失按 false。
private struct NeteaseLyricNewResponse: Decodable {
    let lrc: NeteaseLyricResponse.LrcBody?
    let yrc: NeteaseLyricResponse.LrcBody?
    let nolyric: Bool?
}

/// 酷狗 /search/lyric 响应（2026-11-21 抽样实测形状）：candidates[]
/// 每项带 id（数字或字符串两形态都收，统一成串）与 accesskey。
private struct KugouLyricSearchResponse: Decodable {
    let candidates: [Candidate]?
    struct Candidate: Decodable {
        let id: String
        let accesskey: String?

        enum CodingKeys: String, CodingKey { case id, accesskey }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if let number = try? container.decode(Int.self, forKey: .id) {
                id = "\(number)"
            } else {
                id = try container.decode(String.self, forKey: .id)
            }
            accesskey = try? container.decode(String.self, forKey: .accesskey)
        }
    }
}

/// 酷狗 /lyric 响应：content 为 base64 编码的 LRC 文本。
private struct KugouLyricResponse: Decodable {
    let content: String?
}

/// QQ /lyric 假设形状（函数端未实装，见 fetchQQLyricText 注释）：
/// {lrc:{lyric}} 与 {lyric} 两键兼容。
private struct QQLyricResponse: Decodable {
    let lrc: NeteaseLyricResponse.LrcBody?
    let lyric: String?
}

private struct NeteasePlaylistDetailResponse: Decodable {
    let code: Int?
    let playlist: NeteasePlaylistDetail?
}

/// 歌单详情（id / 名称 / 封面 / 曲目 id 列表 + 接口顺带回的首批完整曲目）。
struct NeteasePlaylistDetail: Decodable {
    let id: Int
    let name: String
    let coverImgUrl: String?
    let trackIds: [TrackId]?
    let tracks: [SongDetailDTO]?
    let trackCount: Int?
    let playCount: Int?
    let description: String?
    let creator: CreatorDTO?

    struct TrackId: Decodable { let id: Int }
    struct CreatorDTO: Decodable {
        let nickname: String?
        let avatarUrl: String?
    }

    var trackIdList: [Int] { trackIds?.map(\.id) ?? [] }

    /// 接口在 detail 里顺带回的首批完整曲目（通常前若干首），可省一次详情请求。
    var prefetchedTracks: [FoliaTrack] { (tracks ?? []).map { $0.toFoliaTrack() } }

    // 注：不要把 .flatMap 直接链在 ?. 后面——可选链会把 flatMap 吃进链内
    // 落到 String 的 Sequence.flatMap 上（元素是 Character），编译不过；
    // 先 guard 取出原文再构造 URL。
    var coverURL: URL? {
        guard let raw = coverImgUrl else { return nil }
        return URL(string: raw.replacingOccurrences(of: "http://", with: "https://"))
    }
    var creatorAvatarURL: URL? {
        guard let raw = creator?.avatarUrl else { return nil }
        return URL(string: raw.replacingOccurrences(of: "http://", with: "https://"))
    }
}

/// 歌单摘要（推荐歌单 / 排行榜共用）。
struct PlaylistSummary: Identifiable {
    let id: Int
    let name: String
    let coverURL: URL?
    let trackCount: Int
    var playCount: Int? = nil
    /// 榜单更新频率文案（「每天更新」），探索页榜单卡的副文本。
    var updateFrequency: String? = nil
    /// 官方榜标记（neteaseExplore 以 ToplistType 挑官方四榜做歌曲货架）。
    var toplistType: String? = nil
    var copywriter: String? = nil
}

private struct NeteasePersonalizedResponse: Decodable {
    let result: [Item]?
    struct Item: Decodable {
        let id: Int
        let name: String
        let picUrl: String?
        let trackCount: Int?
        let playCount: Int?
        let copywriter: String?
    }
}

private struct NeteaseToplistResponse: Decodable {
    let list: [Item]?
    struct Item: Decodable {
        let id: Int
        let name: String
        let coverImgUrl: String?
        let trackCount: Int?
        let playCount: Int?
        let updateFrequency: String?
        let ToplistType: String?
    }
}

private struct NeteaseSongDetailResponse: Decodable {
    let songs: [SongDetailDTO]?
}

/// /song/detail 的单曲形状（ar / al / dt，与搜索实测形状同族）。
struct SongDetailDTO: Decodable {
    let id: Int
    let name: String
    let dt: Int?
    let ar: [ArtistDTO]?
    let al: AlbumDTO?
    let fee: Int?

    struct ArtistDTO: Decodable { let name: String }
    struct AlbumDTO: Decodable {
        let name: String
        let picUrl: String?
    }

    func toFoliaTrack() -> FoliaTrack {
        let artistNames = (ar ?? []).map(\.name).joined(separator: " / ")
        let secureArt = al?.picUrl?.replacingOccurrences(of: "http://", with: "https://")
        return FoliaTrack(
            id: "ncm_\(id)",
            sourceType: .netease,
            title: name,
            artist: artistNames.isEmpty ? "未知歌手" : artistNames,
            album: al?.name ?? "",
            duration: Double(dt ?? 0) / 1000.0,
            artworkURL: secureArt.flatMap { URL(string: $0) },
            fee: fee
        )
    }
}

// MARK: - 探索页 DTO（形状随 folia-major netease.ts 的归一化前原始响应）

/// 宽松歌曲形状：新旧两套键都认（artists/ar、album/al、duration/dt）。
/// /top/song 与 /simi/song 与首页 block 的 songData 都走这个形状。
struct FlexibleSongDTO: Decodable {
    let id: Int
    let name: String
    let duration: Int?
    let dt: Int?
    let artists: [NameDTO]?
    let ar: [NameDTO]?
    let album: AlbumDTO?
    let al: AlbumDTO?
    let fee: Int?

    struct NameDTO: Decodable { let name: String }
    struct AlbumDTO: Decodable {
        let name: String
        let picUrl: String?
    }

    /// 换一张专辑封面（首页 block 歌曲缺封面时用资源图补，源码 itemOf 同规则）。
    func withAlbumCover(_ picUrl: String) -> FlexibleSongDTO {
        FlexibleSongDTO(
            id: id, name: name, duration: duration, dt: dt,
            artists: artists, ar: ar,
            album: AlbumDTO(name: album?.name ?? al?.name ?? "", picUrl: picUrl),
            al: al, fee: fee)
    }

    func toFoliaTrack() -> FoliaTrack {
        let artistNames = (artists ?? ar ?? []).map(\.name).joined(separator: " / ")
        let albumInfo = album ?? al
        let secureArt = albumInfo?.picUrl?.replacingOccurrences(of: "http://", with: "https://")
        return FoliaTrack(
            id: "ncm_\(id)",
            sourceType: .netease,
            title: name,
            artist: artistNames.isEmpty ? "未知歌手" : artistNames,
            album: albumInfo?.name ?? "",
            duration: Double(duration ?? dt ?? 0) / 1000.0,
            artworkURL: secureArt.flatMap { URL(string: $0) },
            fee: fee
        )
    }
}

/// resourceId 在 block 里时而数字时而字符串，两边都收。
struct FlexibleID: Decodable {
    let value: Int?
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Int.self) {
            value = number
        } else if let text = try? container.decode(String.self) {
            value = Int(text)
        } else {
            value = nil
        }
    }
}

private struct NeteaseHomeBlocksResponse: Decodable {
    let data: DataBody?
    struct DataBody: Decodable {
        let blocks: [BlockDTO]?
        let hasMore: Bool?
    }
    struct BlockDTO: Decodable {
        let blockCode: String?
        let uiElement: UIElementDTO?
        let creatives: [CreativeDTO]?
    }
    struct CreativeDTO: Decodable {
        let resources: [HomeBlockResourceDTO]?
    }
    struct UIElementDTO: Decodable {
        let mainTitle: TitleDTO?
        let subTitle: TitleDTO?
    }
    struct TitleDTO: Decodable { let title: String? }
}

struct HomeBlockResourceDTO: Decodable {
    let resourceType: String?
    let resourceId: FlexibleID?
    let uiElement: ResourceUIElementDTO?
    let resourceExtInfo: ExtInfoDTO?

    struct ResourceUIElementDTO: Decodable {
        let mainTitle: TitleDTO?
        let image: ImageDTO?
    }
    struct TitleDTO: Decodable { let title: String? }
    struct ImageDTO: Decodable { let imageUrl: String? }
    struct ExtInfoDTO: Decodable {
        let songData: FlexibleSongDTO?
        let song: FlexibleSongDTO?
        let playCount: Int?
        let artists: [FlexibleSongDTO.NameDTO]?
    }
}

private struct NeteaseTopSongResponse: Decodable {
    let data: [FlexibleSongDTO]?
}

private struct NeteaseSimilarResponse: Decodable {
    let songs: [FlexibleSongDTO]?
}

private struct NeteaseNewAlbumsResponse: Decodable {
    let total: Int?
    let albums: [AlbumItemDTO]?
    struct AlbumItemDTO: Decodable {
        let id: Int
        let name: String
        let picUrl: String?
        let artists: [FlexibleSongDTO.NameDTO]?
        let size: Int?
    }
}

/// 专辑详情（信息 + 曲目）。publishTime 为毫秒时间戳。
struct NeteaseAlbumDetail {
    let info: AlbumInfoDTO
    let tracks: [FoliaTrack]

    struct AlbumInfoDTO: Decodable {
        let id: Int
        let name: String
        let picUrl: String?
        let artist: ArtistDTO?
        let artists: [ArtistDTO]?
        let publishTime: Int64?
        let company: String?
        let description: String?
        let size: Int?

        struct ArtistDTO: Decodable { let name: String }
    }

    var coverURL: URL? {
        guard let raw = info.picUrl else { return nil }
        return URL(string: raw.replacingOccurrences(of: "http://", with: "https://"))
    }
    var artistLabel: String {
        let names = (info.artists ?? []).map(\.name).filter { !$0.isEmpty }
        if !names.isEmpty { return names.joined(separator: ", ") }
        return info.artist?.name ?? ""
    }
    var publishDateText: String? {
        guard let ms = info.publishTime, ms > 0 else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date(timeIntervalSince1970: Double(ms) / 1000.0))
    }
}

private struct NeteaseAlbumDetailResponse: Decodable {
    let album: NeteaseAlbumDetail.AlbumInfoDTO?
    let songs: [SongDetailDTO]?
}

// MARK: - (87) 评论 DTO（三家形状均经 2026-11-25 curl 实测，见 fetch*Comments87 注）

/// 评论统一模型：三家原始响应在 EdgeOneAPIClient.fetchComments87
/// 里归一化到此形状，timeText 在解析时已格式化（相对时间/日期）。
struct FoliaComment87 {
    let nickname: String
    let content: String
    let avatarURL: URL?
    let likedCount: Int
    let timeText: String
}

private struct NeteaseComments87Response: Decodable {
    let hotComments: [Item]?
    let comments: [Item]?
    struct Item: Decodable {
        let content: String?
        let likedCount: Int?
        let time: Int64?
        let user: UserDTO?
        struct UserDTO: Decodable {
            let nickname: String?
            let avatarUrl: String?
        }
    }
}

private struct KugouPrivilege87Response: Decodable {
    let data: [Item]?
    struct Item: Decodable {
        let album_audio_id: Int?
    }
}

private struct KugouComments87Response: Decodable {
    let list: [Item]?
    struct Item: Decodable {
        let content: String?
        let user_name: String?
        let user_pic: String?
        let addtime: String?
        let like: LikeDTO?
        struct LikeDTO: Decodable {
            let count: Int?
            let likenum: Int?
        }
    }
}

private struct QQSearch87Response: Decodable {
    let data: DataBody?
    struct DataBody: Decodable {
        let song: SongBody?
    }
    struct SongBody: Decodable {
        let list: [Item]?
    }
    struct Item: Decodable {
        let songmid: String?
        let songid: Int?
    }
}

private struct QQComments87Response: Decodable {
    let data: DataBody?
    struct DataBody: Decodable {
        let comment: CommentBody?
    }
    struct CommentBody: Decodable {
        let commentlist: [Item]?
    }
    struct Item: Decodable {
        let rootcommentcontent: String?
        let nick: String?
        let avatarurl: String?
        let praisenum: Int?
        let time: Int64?
    }
}
