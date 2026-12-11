import Foundation

/// 歌词共享仓库（3.7 (23)，DS R49 Q3 对账）：API 客户端层的
/// 单一歌词缓存——墙面展开卡 / 原生舞台 / Web 详情桥此前各
/// 自 fetchLyric、互不共享：同一首歌墙面取过后开舞台还要再
/// 向 EdgeOne 现拉一次（真机约 3s「暂无歌词」，audit-3723
/// §5.2）；舞台实例级缓存随实例生灭、每次开台必重付。
///
/// 口径：
/// - 键 = songId；值 = 解析后行表（墙面合并表 LyricLineData，
///   舞台经 LyricParser.stageLines 派生）+ 原始 LRC 文本
///   （Web 桥的快照 lrc 字段用）。
/// - 取数链与墙面 (20) 口径逐字一致：先 /lyric/new 双表合并
///   （LyricParsing.mergeLyricLines），失败回落 /lyric LRC；
///   两路皆空/皆失败 = 负结果。
/// - 策略（R49 拍板）：内存 LRU 64 首或估算 8MB 取小者；
///   正缓存会话内 30 分钟；负缓存 5 分钟（到期可重试，不再
///   像旧 VC 缓存那样把空结果钉死一整个会话）；同 songId
///   并发请求合并为一次在途 Task。磁盘持久化本轮不做。
final class LyricRepository {

    static let shared = LyricRepository()

    struct Entry {
        /// 合并后行表（翻行源由 LyricTiming.flipSource 决定，
        /// 现行默认 LRC 时刻 + YRC 逐字扫光）。
        let lines: [LyricLineData]
        /// 原始 LRC 文本（bundle 路径取 bundle.lrc，回落路径
        /// 取 /lyric 原文；负结果为空串）。
        let lrcText: String
        /// 来源标记（面包屑对账用）：lrc+yrc / lrc / yrc /
        /// lrc-fallback / none。
        let source: String
        /// 实际翻行源标记：lrc / yrc。
        let flip: String
        /// 演唱跨度压缩比 r（3.7 (43) 路3）：无逐字戳行的逐字
        /// 时刻表按 span×r 排（行尾气口不再摊进每个字）；由
        /// 本曲有戳行标定（中位）。3.7 (46) 跨曲学习：本曲无
        /// 戳时改取 SingingRatioPool 的跨曲标定中位数（有戳歌
        /// 逐曲入池），池空才落缺省 0.8。墙面 lineDuration 与
        /// 舞台均分共用此值（同一 r 源）。
        let singingRatio: Double
        /// 负结果（无歌词/取数失败）：lines 为空、短 TTL。
        let isNegative: Bool
        /// 纯音乐识别（3.7 (64)，审计 A-6/R-4）：源头无正文歌
        /// 词且带「纯音乐」标记或仅 JSON 名单行——与「没取到」
        /// 在 UI 上分开说。
        let isInstrumental: Bool
        /// 平台歌词通路未接入（3.7 (64)，审计 R-2）：QQ 函数端
        /// 歌词路由未实装（501），App 侧通路已接、函数补齐前
        /// QQ 歌恒带此标，UI 明示「该平台歌词暂未接入」。
        let platformPending: Bool
        /// 请求失败型负结果（3.7 (64)，审计 A-3/R-3）：双腿皆
        /// 抛错（函数瞬时 500/超时）而非源头无词——负缓存 TTL
        /// 按此分级（30 秒 vs 源头无词 5 分钟），不再把一次抖
        /// 动钉成 5 分钟无词。
        let transientFailure: Bool
        let fetchedAt: Date
        /// LRU 内存估算（文本 UTF-16 字节 + 逐字戳开销）。
        let estimatedBytes: Int

        /// 空态文案（3.7 (64)）：三类负结果分开说，消费端不再
        /// 笼统一句「暂无歌词」。
        var emptyStateText: String {
            if isInstrumental { return "纯音乐，无歌词" }
            if platformPending { return "该平台歌词暂未接入" }
            return "暂无歌词"
        }
    }

    private static let maxEntries = 64
    private static let maxBytes = 8 * 1024 * 1024
    private static let positiveTTL: TimeInterval = 30 * 60
    private static let negativeTTL: TimeInterval = 5 * 60
    /// 请求失败型负结果的短 TTL（3.7 (64)）：瞬时失败不钉死，
    /// 30 秒后即可重新取词；源头无词仍走 negativeTTL。
    private static let transientNegativeTTL: TimeInterval = 30

    private let lock = NSLock()
    private var cache: [String: Entry] = [:]
    /// LRU 顺序（最久未用在前）：命中与写入都把 key 挪到末尾。
    private var lruOrder: [String] = []
    private var totalBytes = 0
    private var inFlight: [String: Task<Entry, Never>] = [:]

    private init() {}

    // MARK: - 同步读（墙面逐帧 tick 用）

    /// 已缓存且未过期的条目；未命中/已过期返回 nil（过期即
    /// 淘汰）。负条目在 TTL 内同样返回（lines 为空），调用方
    /// 据此不再重复发起请求。负 TTL 分级（3.7 (64)）：请求失
    /// 败型 30 秒、源头无词型 5 分钟。
    func cachedEntry(for songId: String) -> Entry? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = cache[songId] else { return nil }
        let ttl: TimeInterval
        if entry.isNegative {
            ttl = entry.transientFailure ? Self.transientNegativeTTL : Self.negativeTTL
        } else {
            ttl = Self.positiveTTL
        }
        guard Date().timeIntervalSince(entry.fetchedAt) < ttl else {
            removeLocked(songId)
            return nil
        }
        touchLocked(songId)
        return entry
    }

    // MARK: - 异步取（舞台/桥/墙面预取用）

    /// 缓存命中直接返回；未命中走在途合并——同 songId 并发
    /// 只发一次网络请求，其余调用方等同一个 Task。
    func entry(for songId: String) async -> Entry {
        if let hit = cachedEntry(for: songId) { return hit }
        lock.lock()
        if let existing = inFlight[songId] {
            lock.unlock()
            return await existing.value
        }
        let task = Task<Entry, Never> { [weak self] in
            guard let self else {
                return Entry(lines: [], lrcText: "", source: "none",
                             flip: "lrc", singingRatio: 0.8, isNegative: true,
                             isInstrumental: false, platformPending: false,
                             transientFailure: true,
                             fetchedAt: Date(), estimatedBytes: 0)
            }
            let fetched = await self.fetch(songId: songId)
            self.store(fetched, for: songId)
            self.lock.lock()
            self.inFlight[songId] = nil
            self.lock.unlock()
            return fetched
        }
        inFlight[songId] = task
        lock.unlock()
        return await task.value
    }

    // MARK: - 取数（与墙面 (20) ensureLyrics 同链）

    /// 取词分发（3.7 (64)，审计 A-1）：按 id 前缀分来源——此
    /// 前不分来源全走网易云，qq_/kg_ 被原样喂网易云端点必空
    /// （QQ/酷狗来源 100% 无歌词）、local_ 先白发两轮远端请
    /// 求才轮到本地兜底。ncm_ 与裸 id 走网易云链。
    private func fetch(songId: String) async -> Entry {
#if STORE_EDITION
        // 商店版取词（v1.3）：本地伴随/内嵌歌词优先 →
        // LRCLIB → 无词降级（fetchStoreEntry）。三平台
        // 远端链在商店版不存在（EdgeOne 客户端为桩），
        // 不许 am_/navi_ 曲目落进 fetchRemoteEntry 白跑。
        return await fetchStoreEntry(songId: songId)
#endif
        // (110) F：kg_/qq_ 前缀在分发层就短路——这两家没有
        // /lyric/new 逐字通路（客户端只接了行级腿），「逐字
        // 没走」对它们是结构事实而非故障，落痕明示防误判。
#if !STORE_EDITION
        if songId.hasPrefix("kg_") {
            Breadcrumbs.log("p110 lyric new track=\(songId) sent=0 skip=platformRoute")
            return await fetchKugouEntry(songId: songId)
        }
        if songId.hasPrefix("qq_") {
            Breadcrumbs.log("p110 lyric new track=\(songId) sent=0 skip=platformRoute")
            return await fetchQQEntry(songId: songId)
        }
#endif
        if songId.hasPrefix("local_") { return fetchLocalEntry(songId: songId) }
        return await fetchRemoteEntry(songId: songId)
    }

    /// EdgeOne 双腿结果（bundle 优先、text 回落、双腿皆败）。
    /// (110) F：bundle 携带通路诊断（HTTP 状态/响应字节/命中
    /// 节点），供 fetchNeteaseEntry 在解析后与逐字行数同行落
    /// `p110 lyric new`——失败侧诊断在 fetchEdgeOneLyric 内即
    /// 时落痕（失败时无解析行数可等）。
    private struct RemoteBundle {
        let lrc: String
        let yrc: String?
        let nolyric: Bool
        let httpStatus: Int
        let responseBytes: Int
        let node: Int
    }

    private enum RemoteLyricResult {
        case bundle(RemoteBundle)
        case text(String)
        case failed
    }

    /// EdgeOne 双腿＋失败重试 1 次（3.7 (64) R-3，审计 A-3）：
    /// bundle 抛错才试 text（与旧链同序）；任一腿拿到响应
    /// （哪怕空文本）即定型——空响应是源头无词语义不重试；
    /// 双腿皆抛错（函数瞬时 500/超时，抽样首轮命中率 2.8%）
    /// 短退避后整段重发一次，仍败回 .failed（请求失败型负
    /// 结果，短 TTL），不再被 5 分钟负缓存钉死。
    private static func fetchEdgeOneLyric(songId: String) async -> RemoteLyricResult {
        for attempt in 0...1 {
            // (110) F / DS 第 4 条排序 (a)：bundle 腿改走观测版
            // 取数——旧 `try? fetchLyricBundle` 把 HTTP 状态/
            // 超时/解码失败全吞成 nil，失败时零落痕，「/lyric/
            // new 为何没走」永远定不了性。本版：成功诊断随
            // RemoteBundle 带回、由消费方与解析行数同行落痕；
            // 失败在此即时落 `p110 lyric new … fail=<枚举>`＋
            // 回退点落痕，与成功行互斥出现即可定通路。
            let observed = await EdgeOneAPIClient.shared
                .fetchLyricBundleObserved110(songId: songId)
            if let bundle = observed.bundle {
                // (110) F：逐字通路判别落痕——bundle 腿命中时
                // yrc 原文长度直接判「源无 YRC」还是「解析丢
                // 失」（(108) 全会话 yrc=no 的定性缺口在此补）。
                Breadcrumbs.log("p110 lyric leg=bundle track=\(songId)"
                    + " lrcLen=\(bundle.lrc.count)"
                    + " yrcLen=\(bundle.yrc?.count ?? -1)"
                    + " nolyric=\(bundle.nolyric ? 1 : 0)")
                return .bundle(RemoteBundle(
                    lrc: bundle.lrc, yrc: bundle.yrc, nolyric: bundle.nolyric,
                    httpStatus: observed.status,
                    responseBytes: observed.bytes, node: observed.node))
            }
            let reason = observed.failure ?? "unknown"
            Breadcrumbs.log("p110 lyric new track=\(songId) sent=1"
                + " status=\(observed.status) bytes=\(observed.bytes)"
                + " fail=\(reason) attempt=\(attempt + 1)")
            Breadcrumbs.log("p110 lyric fallback track=\(songId)"
                + " point=bundle->text reason=\(reason)")
            if let text = try? await EdgeOneAPIClient.shared.fetchLyricText(songId: songId) {
                // (110) F：bundle 腿失败才落 text 腿（仅行级
                // /lyric）——若全会话走的是此腿，yrc=no 的根
                // 因即 bundle 腿失败（见上 fail 枚举），本行
                // 与 leg=bundle 互斥出现即可定性。
                Breadcrumbs.log("p110 lyric leg=text track=\(songId) len=\(text.count)")
                return .text(text)
            }
            if attempt == 0 {
                Breadcrumbs.log("lyric.retry track=\(songId)")
                try? await Task.sleep(nanoseconds: 600_000_000)
            } else {
                Breadcrumbs.log("p110 lyric fallback track=\(songId)"
                    + " point=text->failed reason=\(reason)")
            }
        }
        return .failed
    }

    private func fetchRemoteEntry(songId: String) async -> Entry {
        var parsed: [LyricLineData] = []
        var source = "none"
        var flip = "lrc"
        var lrcText = ""
        var mergeStats = LyricParsing.MergeStats()
        // (64) 链路标记：请求失败型负结果与 bundle 的 nolyric
        // 标志，随链写入、结尾入条目。
        var fetchFailed = false
        var bundleNolyric = false
        // 链头预判（与旧 if/else-if 链同序、同短路）：本地优先
        // 命中则不问自定义 API，两者皆空才走 EdgeOne 双腿。
        let localFirstHit = SettingsStore.localLyricPriority == "localFirst"
            ? Self.localLyricLines(songId: songId) : nil
        let customHit = localFirstHit == nil
            ? await Self.fetchCustomLyric(songId: songId) : nil
        let remoteHit = (localFirstHit == nil && customHit == nil)
            ? await Self.fetchEdgeOneLyric(songId: songId) : nil
        // (62) WB §4.6：本地歌词优先（localFirst）——钩子已注
        // 册且命中时整段替代远端链；未注册/未命中行为不变。
        if let local = localFirstHit {
            parsed = local.lines
            lrcText = local.text
            source = "local"
            flip = local.isWordTimed ? "yrc" : "lrc"
            // (110) F：短路点 ①——localFirst 且本地钩子命中
            // 时远端链整段不发，/lyric/new 请求从未发起。
            Breadcrumbs.log("p110 lyric new track=\(songId) sent=0 skip=localFirst")
            Breadcrumbs.log("lyric62.local hit track=\(songId) lines=\(parsed.count)")
        } else if let custom = customHit {
            // (62) WB §4.9：自定义歌词 API 基址非空时先试它，
            // 命中即用（形状与 EdgeOne /lyric 兼容：{lrc:{lyric}}）。
            parsed = custom.lines
            lrcText = custom.text
            source = "custom-api"
            flip = "lrc"
            // (110) F：短路点 ②——自定义歌词 API 命中时同理
            // 不发 /lyric/new（其响应只有行级形状）。
            Breadcrumbs.log("p110 lyric new track=\(songId) sent=0 skip=customAPI")
            Breadcrumbs.log("lyric62.customAPI hit track=\(songId) lines=\(parsed.count)")
        } else if let remote = remoteHit, case .bundle(let bundle) = remote {
            bundleNolyric = bundle.nolyric
            lrcText = bundle.lrc
            let lrcLines = LyricParsing.parseLRC(bundle.lrc)
            let yrcLines = bundle.yrc.map(LyricParsing.parseYRC) ?? []
            // (110) F / DS 第 4 条：/lyric/new 成功侧定性行——
            // 状态/字节/节点（观测版带回）＋双表解析行数同行
            // 落痕：yrc 原文非空但 yrcLines=0 = 解析丢弃；
            // yrcLines>0 但终表 wordSrc=uniform = 合并/设置层
            // 丢弃（autoBest 门在本行 autoBest 字段、keepWords
            // 丢戳在出口另有口径）；两行皆 0 = 源头无词。
            Breadcrumbs.log("p110 lyric new track=\(songId) sent=1"
                + " status=\(bundle.httpStatus) bytes=\(bundle.responseBytes)"
                + " node=\(bundle.node) lrcLines=\(lrcLines.count)"
                + " yrcLines=\(yrcLines.count)"
                + " autoBest=\(SettingsStore.autoBestLyricEnabled ? 1 : 0)")
            // (62) WB §4.6：自动最佳歌词关时不合并 YRC、恒行级。
            if !SettingsStore.autoBestLyricEnabled {
                parsed = lrcLines
                source = lrcLines.isEmpty ? "none" : "lrc"
                flip = "lrc"
                Breadcrumbs.log("lyric62.bestLyric off=1 track=\(songId)")
            } else {
                let merged = LyricParsing.mergeLyricLines(
                    lrcLines: lrcLines, yrcLines: yrcLines,
                    priority: SettingsStore.lyricMatchPriority)
                parsed = merged.lines
                source = merged.source
                flip = merged.flip
                mergeStats = merged.stats
                // 最佳策略后处理：lrcFirst 丢逐字退行级；
                // durationMatch 在两表末行时刻差 >2s 时以时
                // 刻更靠后的表为准（跨度更完整者胜出）。
                switch SettingsStore.bestLyricStrategy {
                case "lrcFirst":
                    parsed = parsed.map {
                        LyricLineData(time: $0.time, text: $0.text, words: nil)
                    }
                    flip = "lrc"
                case "durationMatch":
                    if let lrcLast = lrcLines.last?.time, let yrcLast = yrcLines.last?.time,
                       abs(lrcLast - yrcLast) > 2, yrcLast > lrcLast, !yrcLines.isEmpty {
                        parsed = yrcLines
                        source = "lrc+yrc"
                        flip = "yrc"
                    }
                default:
                    break
                }
            }
        } else if let remote = remoteHit, case .text(let text) = remote {
            lrcText = text
            parsed = LyricParsing.parseLRC(text)
            source = parsed.isEmpty ? "none" : "lrc-fallback"
            flip = "lrc"
        } else if remoteHit != nil {
            // EdgeOne 双腿两轮皆抛错：请求失败型负结果（短 TTL
            // 分级在 cachedEntry），与其后的本地兜底互不影响。
            fetchFailed = true
        }
        // (62) WB §4.6：platformFirst（默认）时本地钩子作远端
        // 皆空的兜底（localFirst 已在链头处理）。
        if parsed.isEmpty, SettingsStore.localLyricPriority == "platformFirst",
           let local = Self.localLyricLines(songId: songId) {
            parsed = local.lines
            lrcText = local.text
            source = "local"
            flip = local.isWordTimed ? "yrc" : "lrc"
            Breadcrumbs.log("lyric62.local fallback track=\(songId) lines=\(parsed.count)")
        }
        // (62) WB §4.6：保留平台逐字关 → 合并后丢 words 退行级。
        if !SettingsStore.keepPlatformWordLyrics {
            parsed = parsed.map { LyricLineData(time: $0.time, text: $0.text, words: nil) }
            flip = "lrc"
        }
        // (62) WB §4.6：歌词过滤正则（出口按行剔除）。
        parsed = LyricFilter62.apply66(to: parsed)
        // (110) F：兜底过滤（bad-time / align-fail 两规则，
        // 见 applyGarbageFilter110）——置于 AI 分词之前，伪
        // 影行不进估算铺开也不耗分词额度。
        parsed = Self.applyGarbageFilter110(parsed, songId: songId)
        // (62) WB §4.6 / D9：AI 分词——开且端点已配置时给无
        // 戳行补词戳（上限 60 行防长曲阻塞）；未配置时如实落
        // 面包屑，走现有均分＋跨曲标定，不冒充 AI。
        if SettingsStore.aiSegmentEnabled, !parsed.isEmpty {
            if AISegment62.isConfigured {
                parsed = await Self.applyAISegmentation(parsed)
            } else {
                Breadcrumbs.log("lyric62.aiSegment fallback=local-estimate reason=endpoint-empty track=\(songId)")
            }
        }
        // (64) R-4：纯音乐识别（在字节估算/标定/面包屑之前，
        // 让下游一律看到最终行表）：单行「纯音乐」标记行摘除
        // 不作歌词行展示，条目标 instrumental。
        let instrumentalCheck = Self.applyInstrumentalCheck(
            lrcText: lrcText, lines: parsed, nolyric: bundleNolyric)
        let instrumental = instrumentalCheck.instrumental
        parsed = instrumentalCheck.lines
        let bytes = Self.estimateBytes(lines: parsed, lrcText: lrcText)
        // r 三级来源（3.7 (46) 跨曲学习）：本曲有戳 → 同曲标定
        // 并入池（rSource=track）；本曲无戳 → 池中位数
        // （rSource=calibrated-pool）；池空 → 缺省 0.8
        // （rSource=default）。(45) 真机日志定级：全库多为无戳
        // LRC、r 恒落写死 0.8 是扫光普遍慢的主因之一——单曲
        // 标定救不了无戳歌，跨曲中位数把有戳歌的演唱跨度分
        // 布迁移给无戳歌。红线不变：不动 LyricTiming.lead、
        // 不动翻行链，r 只喂无戳行的逐字均分跨度。
        let ratio: Double
        let rSource: String
        if let calibrated = Self.singingCalibration(for: parsed) {
            ratio = calibrated
            rSource = "track"
            SingingRatioPool.record(songId: songId, ratio: calibrated)
        } else if let pooled = SingingRatioPool.median() {
            ratio = pooled
            rSource = "calibrated-pool"
        } else {
            ratio = 0.8
            rSource = "default"
        }
        // 逐字覆盖率面包屑（3.7 (43) 路3 埋点先行）：此前仓库
        // 零面包屑，一首歌有无 YRC 逐字戳无从判读、均分定案
        // 与否全靠猜。此行落盘后：withWords≈0 → 无戳均分行
        // 占全表（span×r 修复面）；withWords≈lines 仍慢 →
        // 转查 rebase 平移/动画层，勿动均分。
        let withWords = parsed.filter { $0.words != nil }.count
        // wordSrc（3.7 (50)，DS YRC50 评审）：真机一轮判死真戳
        // 是否生效——yrc=全行带真戳 / mixed=部分行 / uniform=
        // 全行均分（无 YRC 或全未配上）。yrcLines/yrcMatched/
        // yrcAmbiguous 为合并诊断（见 MergeStats）。
        let wordSrc = withWords == 0 ? "uniform"
            : (withWords == parsed.count ? "yrc" : "mixed")
        // (110) F：歌词原文＋解析行落痕（三平台共用收口）。
        Self.logLyricProbe110(songId: songId, source: source,
                              lrcText: lrcText, lines: parsed)
        Breadcrumbs.log("lrc source track=\(songId)"
            + " lines=\(parsed.count) withWords=\(withWords)"
            + " yrc=\(source.contains("yrc") ? "yes" : "no")"
            + " src=\(source) flip=\(flip)"
            + " r=\(String(format: "%.3f", ratio))"
            + " rSource=\(rSource) pool=\(SingingRatioPool.count)"
            + " yrcLines=\(mergeStats.yrcLineCount)"
            + " yrcMatched=\(mergeStats.yrcMatched)"
            + " yrcAmbiguous=\(mergeStats.yrcAmbiguous)"
            + " wordSrc=\(wordSrc)"
            + " inst=\(instrumental ? 1 : 0)"
            + " fail=\(fetchFailed ? 1 : 0)")
        return Entry(lines: parsed, lrcText: lrcText, source: source,
                     flip: flip, singingRatio: ratio,
                     isNegative: parsed.isEmpty,
                     isInstrumental: instrumental,
                     platformPending: false,
                     transientFailure: fetchFailed && parsed.isEmpty,
                     fetchedAt: Date(), estimatedBytes: bytes)
    }

    /// 纯音乐判定（3.7 (64) R-4，审计 A-6）：①正文仅一行且
    /// 该行含「纯音乐」标记 → 纯音乐且摘除该行（标记不是歌
    /// 词）；②正文为空时：响应带 nolyric 标志、或原文含「纯
    /// 音乐」标记、或原文只有 JSON 名单行（源头仅制作名单，
    /// 抽样 C-1 的 2 首形态）→ 纯音乐。正文非空（≥2 行或单
    /// 行正文）一律不动。
    private static func applyInstrumentalCheck(
        lrcText: String, lines: [LyricLineData], nolyric: Bool
    ) -> (instrumental: Bool, lines: [LyricLineData]) {
        if lines.count == 1, lines[0].text.contains("纯音乐") {
            return (true, [])
        }
        guard lines.isEmpty else { return (false, lines) }
        if nolyric || lrcText.contains("纯音乐") {
            return (true, lines)
        }
        let rawLines = lrcText.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if !rawLines.isEmpty, rawLines.allSatisfy({ $0.hasPrefix("{") }) {
            return (true, lines)
        }
        return (false, lines)
    }

#if !STORE_EDITION
    /// 酷狗取词（3.7 (64) R-1）：kg_<hash> 走客户端两步链；
    /// 抛错重试 1 次（与网易云链同口径），仍败 = 请求失败型
    /// 负结果（30 秒短 TTL）；拿到空文本 = 源头无词。
    private func fetchKugouEntry(songId: String) async -> Entry {
        let hash = String(songId.dropFirst(3))
        var text: String?
        var failed = false
        for attempt in 0...1 {
            do {
                text = try await EdgeOneAPIClient.shared.fetchKugouLyricText(hash: hash)
                failed = false
                break
            } catch {
                failed = true
                if attempt == 0 {
                    Breadcrumbs.log("lyric.retry track=\(songId)")
                    try? await Task.sleep(nanoseconds: 600_000_000)
                }
            }
        }
        let lrcText = text ?? ""
        var lines = LyricParsing.parseLRC(lrcText)
        var instrumental = false
        if !failed {
            let check = Self.applyInstrumentalCheck(
                lrcText: lrcText, lines: lines, nolyric: false)
            instrumental = check.instrumental
            lines = check.lines
        }
        if !SettingsStore.keepPlatformWordLyrics {
            lines = lines.map { LyricLineData(time: $0.time, text: $0.text, words: nil) }
        }
        lines = LyricFilter62.apply66(to: lines)
        // (110) F：兜底过滤（酷狗腿——base64 回退原文/源 LRC
        // 自带 hash 行的疑似伪影在此收口，规则见网易云腿注释）。
        lines = Self.applyGarbageFilter110(lines, songId: songId)
        let ratio = Self.singingCalibration(for: lines)
            ?? (SingingRatioPool.median() ?? 0.8)
        // (110) F：原文/解析落痕（酷狗 content 为 base64 解
        // 码后文本；解码失败按原文用——原文头若呈 base64
        // 串即此腿定性）。
        Self.logLyricProbe110(songId: songId, source: "kugou",
                              lrcText: lrcText, lines: lines)
        Breadcrumbs.log("lrc source track=\(songId) lines=\(lines.count)"
            + " src=kugou inst=\(instrumental ? 1 : 0) fail=\(failed ? 1 : 0)")
        return Entry(lines: lines, lrcText: lrcText,
                     source: lines.isEmpty ? "none" : "kugou",
                     flip: "lrc", singingRatio: ratio,
                     isNegative: lines.isEmpty,
                     isInstrumental: instrumental,
                     platformPending: false,
                     transientFailure: failed,
                     fetchedAt: Date(),
                     estimatedBytes: Self.estimateBytes(lines: lines, lrcText: lrcText))
    }

    /// QQ 取词（3.7 (64) R-2）：qq_<mid> 走客户端 QQ 通路。
    /// 函数端歌词路由未实装（501，外部依赖）——调用抛错时标
    /// platformPending（标准负 TTL，不高频重试未实装端点），
    /// UI 明示「该平台歌词暂未接入」；函数补齐后本通路自动
    /// 开始供词。拿到空文本（函数已通但源头无词）不标 pending。
    private func fetchQQEntry(songId: String) async -> Entry {
        let mid = String(songId.dropFirst(3))
        var text: String?
        var threw = false
        do {
            text = try await EdgeOneAPIClient.shared.fetchQQLyricText(songmid: mid)
        } catch {
            threw = true
        }
        let lrcText = text ?? ""
        var lines = LyricParsing.parseLRC(lrcText)
        if !SettingsStore.keepPlatformWordLyrics {
            lines = lines.map { LyricLineData(time: $0.time, text: $0.text, words: nil) }
        }
        lines = LyricFilter62.apply66(to: lines)
        // (110) F：兜底过滤（QQ 腿，同两规则）。
        lines = Self.applyGarbageFilter110(lines, songId: songId)
        let ratio = Self.singingCalibration(for: lines)
            ?? (SingingRatioPool.median() ?? 0.8)
        Breadcrumbs.log("lrc source track=\(songId) lines=\(lines.count)"
            + " src=qq pending=\(threw ? 1 : 0)")
        // (110) F：原文/解析落痕（QQ 腿）。
        Self.logLyricProbe110(songId: songId, source: "qq",
                              lrcText: lrcText, lines: lines)
        return Entry(lines: lines, lrcText: lrcText,
                     source: lines.isEmpty ? "none" : "qq",
                     flip: "lrc", singingRatio: ratio,
                     isNegative: lines.isEmpty,
                     isInstrumental: false,
                     platformPending: threw,
                     transientFailure: false,
                     fetchedAt: Date(),
                     estimatedBytes: Self.estimateBytes(lines: lines, lrcText: lrcText))
    }

#endif

    /// (110) F 兜底过滤（DS 第 4 条排序的最后一步，保守口径）：
    /// 只按两条规则剔除「将进入本地估算逐字铺开」的行——
    /// ①时间标签无效（解析后 time 非有限/为负：[nan:nan] 形
    /// 坏戳能过 Double 解析、污染排序与均分跨度）；②音节对
    /// 齐失败（无任何音节文字、每个空白分词都是单字符、且行
    /// 内混有数字/符号——「+ E 5 # 8 P L =」形源侧伪影的签
    /// 名）。**绝不按纯 ASCII/拉丁过滤**：含 CJK/谚文/假名
    /// 任一音节文字的行白名单保留；拉丁行只要有一个 ≥2 连
    /// 续字母的分词（真英文/罗马音歌词恒有）即保留；全单字
    /// 母但无数字/符号的行（如叠唱 "I I I"）同样保留。命中
    /// 逐行落痕（行内容截 60 字＋规则名）。
    private static func applyGarbageFilter110(_ lines: [LyricLineData],
                                              songId: String) -> [LyricLineData] {
        lines.filter { line in
            if !line.time.isFinite || line.time < 0 {
                Breadcrumbs.log("p110 lyric filter track=\(songId) rule=bad-time"
                    + " text=\(String(line.text.prefix(60)))")
                return false
            }
            if lineHasSyllabicScript110(line.text) { return true }
            let tokens = line.text.split(whereSeparator: { $0.isWhitespace })
            let hasWordToken = tokens.contains { token in
                var run = 0
                for ch in token {
                    if ch.isLetter {
                        run += 1
                        if run >= 2 { return true }
                    } else {
                        run = 0
                    }
                }
                return false
            }
            if hasWordToken { return true }
            let hasDigitOrSymbol = line.text.unicodeScalars.contains {
                CharacterSet.decimalDigits.contains($0)
                    || CharacterSet.symbols.contains($0)
                    || CharacterSet.punctuationCharacters.contains($0)
            }
            if tokens.count >= 3, hasDigitOrSymbol {
                Breadcrumbs.log("p110 lyric filter track=\(songId) rule=align-fail"
                    + " text=\(String(line.text.prefix(60)))")
                return false
            }
            return true
        }
    }

    /// 音节文字白名单：CJK 表意/扩展、谚文字节与字母、假名
    /// ——含任一即整行保留（单字成音节的文字不走拉丁分词判据）。
    private static func lineHasSyllabicScript110(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x1100...0x11FF, 0x3040...0x30FF, 0x3400...0x4DBF,
                 0x4E00...0x9FFF, 0xAC00...0xD7AF:
                return true
            default:
                return false
            }
        }
    }

    /// (110) F：歌词原文＋解析行落痕收口——(108) 图一副行
    /// 乱码「+ E 5 # 8 P L =」的定性缺口（旧日志从不落原
    /// 文，源自带/解析错位/渲染层三方无从判）。两段落痕：
    /// ①`p110 lyric raw` 源头原文前 200 字（换行转义）；
    /// ②`p110 lyric cmp` 原始返回前 5 行原文与解析后前 5
    /// 行逐行并排（每行截 60 字；两列各自取头部 5 行、不
    /// 按下标对齐——解析会丢名单/空行并按时间重排，对齐
    /// 关系看内容本身）。判读：cmp 的 raw 列出现该串＝源
    /// 侧自带（酷狗腿 raw 为 base64 解码后文本，解码失败
    /// 回退时 raw 列即 base64 原串、一眼可辨）；raw 列无、
    /// parsed 列有＝解析错位；两列皆无＝渲染层另查。乱码
    /// 若不在头部 5 行，raw 列至少能判源文件头形态（名单
    /// 行/hash 行/base64 串），配合 filter 落痕定位命中行。
    private static func logLyricProbe110(songId: String, source: String,
                                         lrcText: String,
                                         lines: [LyricLineData]) {
        let rawHead = String(lrcText.prefix(200))
            .replacingOccurrences(of: "\n", with: "⏎")
        Breadcrumbs.log("p110 lyric raw track=\(songId) src=\(source) head=\(rawHead)")
        let rawLines = lrcText.components(separatedBy: "\n")
        Breadcrumbs.log("p110 lyric cmp track=\(songId) src=\(source)"
            + " rawLines=\(rawLines.count) parsedLines=\(lines.count)")
        for i in 0..<5 {
            let raw = i < rawLines.count ? String(rawLines[i].prefix(60)) : "-"
            let parsed = i < lines.count ? String(lines[i].text.prefix(60)) : "-"
            Breadcrumbs.log("p110 lyric cmp track=\(songId) i=\(i)"
                + " raw=\(raw) || parsed=\(parsed)")
        }
    }

    /// 本地取词（3.7 (64)）：local_ 只走本地源（伴随文件＋内
    /// 嵌歌词，LocalLibrary62 经注册表供），不再白发网易云请
    /// 求（审计 A-1）。未注册/未命中 = 源头无词语义负结果
    /// （标准负 TTL；新导入文件的歌词靠导入时落盘＋仓库清
    /// 缓存/到期刷新）。
    private func fetchLocalEntry(songId: String) -> Entry {
        var parsed: [LyricLineData] = []
        var lrcText = ""
        var source = "none"
        var flip = "lrc"
        if let local = Self.localLyricLines(songId: songId) {
            parsed = local.lines
            lrcText = local.text
            source = "local"
            flip = local.isWordTimed ? "yrc" : "lrc"
            Breadcrumbs.log("lyric62.local hit track=\(songId) lines=\(parsed.count)")
        }
        if !SettingsStore.keepPlatformWordLyrics {
            parsed = parsed.map { LyricLineData(time: $0.time, text: $0.text, words: nil) }
            flip = "lrc"
        }
        parsed = LyricFilter62.apply66(to: parsed)
        // (110) F：兜底过滤（本地腿，同两规则）。
        parsed = Self.applyGarbageFilter110(parsed, songId: songId)
        let ratio = Self.singingCalibration(for: parsed)
            ?? (SingingRatioPool.median() ?? 0.8)
        Breadcrumbs.log("lrc source track=\(songId) lines=\(parsed.count)"
            + " src=\(source) flip=\(flip)")
        return Entry(lines: parsed, lrcText: lrcText, source: source,
                     flip: flip, singingRatio: ratio,
                     isNegative: parsed.isEmpty,
                     isInstrumental: false,
                     platformPending: false,
                     transientFailure: false,
                     fetchedAt: Date(),
                     estimatedBytes: Self.estimateBytes(lines: parsed, lrcText: lrcText))
    }

#if STORE_EDITION
    /// 商店版取词（v1.3）：local_ 先走既有本地通路
    /// （伴随 .lrc/.txt/.yrc＋内嵌歌词回填，fetchLocal-
    /// Entry 原样复用）；本地无词或 Apple Music / Navidrome
    /// 曲目走 LRCLIB（LRCLIB62，逐行 LRC、words 恒 nil，
    /// 网页侧 buildTimedWords 合成、原生舞台行级均分）。
    /// 元数据按 songId 从引擎当前曲/队列/本地库解析——
    /// 本仓库入口只有 id，解析不到即负结果不猜。
    private func fetchStoreEntry(songId: String) async -> Entry {
        if songId.hasPrefix("local_") {
            let local = fetchLocalEntry(songId: songId)
            if !local.isNegative { return local }
        }
        guard let track = await Self.storeTrack(songId: songId) else {
            Breadcrumbs.log("lrclib.skip track=\(songId) reason=no-metadata")
            return Self.storeNegativeEntry(transient: false)
        }
        switch await LRCLIB62.syncedLyrics(track: track) {
        case .hit(let text):
            var parsed = LyricParsing.parseLRC(text)
            parsed = LyricFilter62.apply66(to: parsed)
            parsed = Self.applyGarbageFilter110(parsed, songId: songId)
            let ratio = SingingRatioPool.median() ?? 0.8
            Breadcrumbs.log("lrc source track=\(songId)"
                + " lines=\(parsed.count) src=lrclib flip=lrc")
            return Entry(lines: parsed, lrcText: text, source: "lrclib",
                         flip: "lrc", singingRatio: ratio,
                         isNegative: parsed.isEmpty,
                         isInstrumental: false,
                         platformPending: false,
                         transientFailure: false,
                         fetchedAt: Date(),
                         estimatedBytes: Self.estimateBytes(
                            lines: parsed, lrcText: text))
        case .miss:
            return Self.storeNegativeEntry(transient: false)
        case .error:
            // 网络失败型负结果：仓库短 TTL（30 秒）后可
            // 重试，不把一次抖动钉成长期无词。
            return Self.storeNegativeEntry(transient: true)
        }
    }

    private static func storeNegativeEntry(transient: Bool) -> Entry {
        Entry(lines: [], lrcText: "", source: "none",
              flip: "lrc", singingRatio: 0.8, isNegative: true,
              isInstrumental: false, platformPending: false,
              transientFailure: transient,
              fetchedAt: Date(), estimatedBytes: 0)
    }

    /// songId → 曲目元数据（LRCLIB 查询键来源）：当前曲
    /// → 队列（下一首预拉/预备管线在此）→ 本地库。
    /// 三处均为 @Published 面，统一回主线程读。
    private static func storeTrack(songId: String) async -> FoliaTrack? {
        await MainActor.run {
            if let current = PlaybackEngine.shared.currentTrack,
               current.id == songId {
                return current
            }
            if let queued = QueueManager.shared.queue
                .first(where: { $0.id == songId }) {
                return queued
            }
            return LocalLibrary62.shared.tracks
                .first(where: { $0.id == songId })
        }
    }
#endif

    // MARK: - (62) WB 取词链扩展

    /// 本地歌词钩子查询：未注册返回 nil（行为不变）；命中按
    /// 格式（YRC/LRC）选解析器。注册方为 WC 的本地曲库。
    private static func localLyricLines(songId: String)
        -> (lines: [LyricLineData], text: String, isWordTimed: Bool)? {
        guard let source = LocalLyricSource62Registry.shared.source,
              let text = source.localLyricText(songId: songId), !text.isEmpty
        else { return nil }
        let isWordTimed = source.localLyricIsWordTimed(songId: songId)
        let lines = isWordTimed ? LyricParsing.parseYRC(text) : LyricParsing.parseLRC(text)
        return lines.isEmpty ? nil : (lines, text, isWordTimed)
    }

    /// 自定义歌词 API：GET {base}/lyric?id=<songId>，响应形
    /// 状与 EdgeOne /lyric 兼容（{lrc:{lyric}} 或纯文本）。
    /// 基址为空/失败/空结果返回 nil，调用方回落 EdgeOne。
    private static func fetchCustomLyric(songId: String) async
        -> (lines: [LyricLineData], text: String)? {
        let base = SettingsStore.lyricAPIBaseURL.trimmingCharacters(in: .whitespaces)
        guard !base.isEmpty, var components = URLComponents(string: base + "/lyric")
        else { return nil }
        components.queryItems = [URLQueryItem(name: "id", value: songId)]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else {
            if !base.isEmpty { Breadcrumbs.log("lyric62.customAPI miss track=\(songId)") }
            return nil
        }
        let text: String
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let lrc = (json["lrc"] as? [String: Any])?["lyric"] as? String {
            text = lrc
        } else if let plain = String(data: data, encoding: .utf8) {
            text = plain
        } else {
            return nil
        }
        let lines = LyricParsing.parseLRC(text)
        return lines.isEmpty ? nil : (lines, text)
    }

    /// AI 分词应用：逐行（上限 60）给无戳行补词戳；单行失败
    /// 保留原行（下游均分兜底）。
    private static func applyAISegmentation(_ lines: [LyricLineData]) async -> [LyricLineData] {
        var out = lines
        var applied = 0
        for index in out.indices where out[index].words == nil {
            if applied >= 60 { break }
            let line = out[index]
            let end = index + 1 < out.count ? out[index + 1].time : line.time + 5
            if let words = await AISegment62.fetchWords(text: line.text,
                                                         start: line.time, end: end) {
                out[index] = LyricLineData(time: line.time, text: line.text, words: words)
                applied += 1
            }
        }
        Breadcrumbs.log("lyric62.aiSegment applied=\(applied)")
        return out
    }

    /// 演唱跨度压缩比标定（3.7 (43) 路3）：人声唱完一行通常
    /// 早于下一行 start（行尾气口 G 常见 0.3–2.0s），无戳行
    /// 若按 [行 start, 下行 start] 全跨度均分逐字时刻，G 被
    /// 摊进每个字、扫光恒慢（lag(f)=f·G、行尾最重——审计
    /// folia43 路3 定案）。有戳行给出真演唱跨度：r 样本 =
    /// (末字 end − 行 start) / (下行 start − 行 start)，取全
    /// 曲中位；全曲无戳回缺省 0.8。结果夹 [0.3, 1]：防个别
    /// 行戳异常（rebase 边界夹取可把末字 end 顶到行界、样本
    /// =1，中位对此不敏感）把 r 标定失真。
    static func singingRatio(for lines: [LyricLineData]) -> Double {
        singingCalibration(for: lines) ?? 0.8
    }

    /// 同曲标定本体（3.7 (46) 拆分）：无可用样本返回 nil（与
    /// 「标定值恰为 0.8」区分——前者要走跨曲池兜底，后者是真
    /// 标定），供 fetch 决定 rSource 与是否入池。
    static func singingCalibration(for lines: [LyricLineData]) -> Double? {
        var samples: [Double] = []
        for i in lines.indices {
            guard let words = lines[i].words, let last = words.last,
                  i + 1 < lines.count else { continue }
            let span = lines[i + 1].time - lines[i].time
            let sung = last.start + last.duration - lines[i].time
            guard span > 0.3, sung > 0 else { continue }
            samples.append(min(max(sung / span, 0.3), 1))
        }
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted()
        let median = sorted[sorted.count / 2]
        return min(max(median, 0.3), 1)
    }

    private static func estimateBytes(lines: [LyricLineData], lrcText: String) -> Int {
        var total = lrcText.utf16.count * 2 + 256
        for line in lines {
            total += line.text.utf16.count * 2 + 64
            if let words = line.words {
                for word in words { total += word.text.utf16.count * 2 + 48 }
            }
        }
        return total
    }

    // MARK: - 缓存管理（3.7 (55) 协调者集成：设置页存储签消费）

    /// 当前缓存条目数与估算字节（设置页显示用）。
    var cacheStats: (count: Int, bytes: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (cache.count, totalBytes)
    }

    /// 清空全部内存歌词缓存（下次取词重新拉取）。
    func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        cache.removeAll()
        lruOrder.removeAll()
        totalBytes = 0
        Breadcrumbs.log("lyricRepo.clearAll")
    }

    // MARK: - 存储与 LRU（lock 内部版要求已持锁）

    private func store(_ entry: Entry, for songId: String) {
        lock.lock()
        defer { lock.unlock() }
        if let old = cache[songId] { totalBytes -= old.estimatedBytes }
        cache[songId] = entry
        totalBytes += entry.estimatedBytes
        touchLocked(songId)
        while (cache.count > Self.maxEntries || totalBytes > Self.maxBytes),
              let victim = lruOrder.first, victim != songId {
            removeLocked(victim)
        }
    }

    private func touchLocked(_ songId: String) {
        lruOrder.removeAll { $0 == songId }
        lruOrder.append(songId)
    }

    private func removeLocked(_ songId: String) {
        if let old = cache[songId] { totalBytes -= old.estimatedBytes }
        cache[songId] = nil
        lruOrder.removeAll { $0 == songId }
    }
}

/// 歌词文本解析（3.7 (23) 自 WallPrototypeViewController 搬家
/// 至此，函数体逐字不变）：LRC/YRC 解析、双表合并、逐字戳
/// 重标定、制作名单行识别。仓库取数链专用；LyricParser（舞
/// 台形状）是另一套输出形状，不在此合并。
enum LyricParsing {

    /// 合并诊断（3.7 (50)，DS YRC50 评审对账）：供仓库面包屑
    /// 判读匹配覆盖——yrcMatched=精确+折叠两级共匹配上的行
    /// 数；yrcAmbiguous=折叠级因候选不唯一被跳过的行数。
    struct MergeStats {
        var yrcLineCount: Int = 0
        var yrcMatched: Int = 0
        var yrcAmbiguous: Int = 0
    }

    /// 双表合并（3.7 (20)，DS R45 对账 + onset 实测拍板）：
    /// 翻行时刻源由 LyricTiming.flipSource 决定（默认 LRC）；
    /// YRC 逐字戳只做行内扫光。flip=lrc 且双表齐时逐行按文本
    /// 匹配（同文本多行按出现顺序消费）：行时刻取 LRC，逐字
    /// 戳经 rebaseWords 按 DS 法重标定；匹配不上的 LRC 行
    /// words=nil（行级扫光）。只有单表时该表即翻行源（flip
    /// 随之）；双表皆空返回空。flip=yrc 时恢复 (19) 口径
    /// （YRC 行时刻 + 原戳，不重标定）。
    ///
    /// 匹配两级（3.7 (50)，DS YRC50 评审定案「精确优先、折叠
    /// 兜底、歧义不配」）：一级沿用去空白精确键（行为不变）；
    /// 二级只对一级未配上的行，用折叠键（全角 ASCII→半角、
    /// 拉丁 A-Z→a-z，逐字 1:1 折叠，不用 lowercased()/NFKC
    /// 防字符数变化）在「未消费 YRC 行」中找候选——候选须唯
    /// 一且落在该行前后已匹配 YRC 下标之间（顺序单调），否
    /// 则计 yrcAmbiguous 并跳过（该行退均分，不错用他行词分
    /// 布）。实测动因：《孤勇者》LRC 半角括号 vs YRC 全角括
    /// 号一行漏配，折叠后该曲 57/57 全配（2026-11-20 真回包
    /// 复刻验证）。折叠只影响匹配键，显示文本仍用 LRC 原行。
    static func mergeLyricLines(lrcLines: [LyricLineData], yrcLines: [LyricLineData],
                                priority: String = "exactFirst")
        -> (lines: [LyricLineData], source: String, flip: String, stats: MergeStats) {
        var stats = MergeStats(yrcLineCount: yrcLines.count)
        if LyricTiming.flipSource == .yrc {
            if !yrcLines.isEmpty {
                stats.yrcMatched = yrcLines.count
                return (yrcLines, lrcLines.isEmpty ? "yrc" : "lrc+yrc", "yrc", stats)
            }
            return (lrcLines, lrcLines.isEmpty ? "none" : "lrc", "lrc", stats)
        }
        guard !lrcLines.isEmpty else {
            stats.yrcMatched = yrcLines.count
            return (yrcLines, yrcLines.isEmpty ? "none" : "yrc", "yrc", stats)
        }
        guard !yrcLines.isEmpty else {
            return (lrcLines, "lrc", "lrc", stats)
        }
        // 匹配键去掉全部空白：YRC 文本是逐字拼接（词间空格形
        // 式与 LRC 原行可能不同），LRC 文本经 trim——去空白后
        // 两边可比，显示文本仍用 LRC 原行。
        func matchKey(_ text: String) -> String {
            text.filter { !$0.isWhitespace }
        }
        // 折叠键：全角 ASCII（FF01–FF5E）→半角、拉丁大写→小
        // 写，逐标量 1:1 映射（多标量字素原样保留），字符数
        // 与精确键一致，折叠后同键即全文等价（标点宽度/拉丁
        // 大小写差异除外）。
        func foldedKey(_ text: String) -> String {
            var out = ""
            out.reserveCapacity(text.count)
            for ch in text {
                if ch.isWhitespace { continue }
                let scalars = ch.unicodeScalars
                guard scalars.count == 1, let scalar = scalars.first else {
                    out.append(ch)
                    continue
                }
                let v = scalar.value
                if v >= 0xFF01 && v <= 0xFF5E,
                   let half = Unicode.Scalar(v - 0xFEE0) {
                    out.append(Character(half))
                } else if v >= 0x41 && v <= 0x5A,
                          let lower = Unicode.Scalar(v + 0x20) {
                    out.append(Character(lower))
                } else {
                    out.append(ch)
                }
            }
            return out
        }
        // (62) WB §4.6 匹配优先级：一级键随 priority 切换——
        // foldedFirst 时一级直接用折叠键（折叠匹配优先于精
        // 确），其余口径与现行两级法不变。
        let level1Key: (String) -> String = priority == "foldedFirst" ? foldedKey : matchKey
        var yrcByText: [String: [Int]] = [:]
        for (i, line) in yrcLines.enumerated() {
            yrcByText[level1Key(line.text), default: []].append(i)
        }
        // 一级：精确键消费。matchedYrc[i] = 第 i 个 LRC 行配到
        // 的 YRC 下标（二级单调判定与消费记账共用）。
        var matchedYrc: [Int?] = Array(repeating: nil, count: lrcLines.count)
        var consumedYrc = Set<Int>()
        for (i, lrcLine) in lrcLines.enumerated() {
            let key = level1Key(lrcLine.text)
            if var queue = yrcByText[key], !queue.isEmpty {
                let idx = queue.removeFirst()
                yrcByText[key] = queue
                matchedYrc[i] = idx
                consumedYrc.insert(idx)
            }
        }
        // (62) WB §4.6：timeFirst 的二级——折叠键同文候选里
        // 取行时刻最近者（差 <2s 才配），不要求唯一。
        if priority == "timeFirst" {
            for i in lrcLines.indices where matchedYrc[i] == nil {
                let folded = foldedKey(lrcLines[i].text)
                let candidates = yrcLines.indices.filter {
                    !consumedYrc.contains($0) && foldedKey(yrcLines[$0].text) == folded
                }
                let nearest = candidates.min {
                    abs(yrcLines[$0].time - lrcLines[i].time)
                        < abs(yrcLines[$1].time - lrcLines[i].time)
                }
                if let idx = nearest,
                   abs(yrcLines[idx].time - lrcLines[i].time) < 2 {
                    matchedYrc[i] = idx
                    consumedYrc.insert(idx)
                }
            }
        }
        // 二级：折叠键兜底（候选唯一 + 顺序单调才配）。
        var yrcByFolded: [String: [Int]] = [:]
        for (i, line) in yrcLines.enumerated() where !consumedYrc.contains(i) {
            yrcByFolded[foldedKey(line.text), default: []].append(i)
        }
        for i in lrcLines.indices where matchedYrc[i] == nil {
            let candidates = (yrcByFolded[foldedKey(lrcLines[i].text)] ?? [])
                .filter { !consumedYrc.contains($0) }
            guard candidates.count == 1, let idx = candidates.first else {
                if candidates.count > 1 { stats.yrcAmbiguous += 1 }
                continue
            }
            let prev = (0..<i).reversed().compactMap { matchedYrc[$0] }.first ?? -1
            let next = ((i + 1)..<lrcLines.count).compactMap { matchedYrc[$0] }.first
                ?? Int.max
            guard idx > prev && idx < next else {
                stats.yrcAmbiguous += 1
                continue
            }
            matchedYrc[i] = idx
            consumedYrc.insert(idx)
        }
        var out: [LyricLineData] = []
        for (i, lrcLine) in lrcLines.enumerated() {
            var words: [LyricWordStamp]? = nil
            if let idx = matchedYrc[i] {
                stats.yrcMatched += 1
                let yrcLine = yrcLines[idx]
                if let yrcWords = yrcLine.words {
                    let boundary = i + 1 < lrcLines.count
                        ? lrcLines[i + 1].time : Double.infinity
                    words = rebaseWords(yrcWords,
                                        shift: lrcLine.time - yrcLine.time,
                                        boundary: boundary)
                }
            }
            out.append(LyricLineData(time: lrcLine.time, text: lrcLine.text, words: words))
        }
        return (out, "lrc+yrc", "lrc", stats)
    }

    /// 逐字戳重标定（DS R45 法，禁全行仿射拉伸）：整行平移
    /// shift（= LRC 行首 − YRC 行首，首字落 LRC 行首）、保留
    /// 字间相对间隔、下一 LRC 行首为硬边界；溢出时只压缩行
    /// 尾空白/尾字停留（末字时长夹到边界），起始已越界的字
    /// 截断丢弃，不压缩字间节奏。全部越界返回 nil（行级扫光）。
    static func rebaseWords(_ words: [LyricWordStamp], shift: Double,
                            boundary: Double) -> [LyricWordStamp]? {
        var out: [LyricWordStamp] = []
        for word in words {
            let start = word.start + shift
            if start >= boundary { break }
            out.append(LyricWordStamp(start: start,
                                      duration: min(word.duration, boundary - start),
                                      text: word.text))
        }
        return out.isEmpty ? nil : out
    }

    /// LRC 解析：[mm:ss.xx] 前缀行 → 行模型（words = nil）；多时间
    /// 戳行只取首个，空文本行丢弃，结果按时间升序。
    /// [offset:±ms] 全局偏移（3.7 (17)）：带此标签的文件要求把
    /// 全部行时间整体平移 offset 毫秒（正值 = 歌词延后呈现，
    /// 行时间 = 时间戳 + offset）；旧实现不认此标签、解析失败
    /// 直接丢弃，带 offset 的歌整首恒定偏移数百毫秒。
    static func parseLRC(_ raw: String) -> [LyricLineData] {
        var offsetSeconds = 0.0
        for line in raw.split(separator: "\n") {
            let s = line.trimmingCharacters(in: .whitespaces)
            guard s.lowercased().hasPrefix("[offset:") else { continue }
            let inner = s.dropFirst("[offset:".count).prefix { $0 != "]" }
            if let ms = Double(inner.trimmingCharacters(in: .whitespaces)) {
                offsetSeconds = ms / 1000
            }
        }
        var out: [LyricLineData] = []
        for line in raw.split(separator: "\n") {
            let s = String(line)
            guard s.hasPrefix("["), let close = s.firstIndex(of: "]") else { continue }
            let stamp = s[s.index(after: s.startIndex)..<close]
            let parts = stamp.split(separator: ":")
            guard parts.count == 2,
                  let minutes = Double(parts[0]),
                  let seconds = Double(parts[1]) else { continue }
            let text = String(s[s.index(after: close)...])
                .trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            out.append(LyricLineData(time: minutes * 60 + seconds + offsetSeconds,
                                     text: text, words: nil))
        }
        let sorted = out.sorted { $0.time < $1.time }
        // 制作名单行只在首个正文行之前过滤（3.7 (13) #2，DS30
        // 位置约束）：正文开始后出现的同形行是歌词本体，不动。
        return Array(sorted.drop(while: { isCreditLine($0.text) }))
    }

    /// YRC 解析（3.7 (19)）：行格式 [startMs,durMs](startMs,durMs,flag)字…
    /// 行起始取头戳、逐字取元组戳（毫秒 → 秒）；行文本 = 逐字文本
    /// 拼接。不以 [ 开头的行是 JSON 制作名单行（{"t":…,"c":…}），
    /// 与 LRC 路径同口径跳过；带时间戳的名单行同样只在正文开始
    /// 前按 isCreditLine 过滤。元组中途解析失败的行降级为行级
    /// （words = nil，文本取已拼接部分），整表为空时调用方回落
    /// LRC。YRC 是机器生成格式，实测（529319768）33 行元组全
    /// 为三元组、无异常。
    static func parseYRC(_ raw: String) -> [LyricLineData] {
        var out: [LyricLineData] = []
        for rawLine in raw.split(separator: "\n") {
            let line = String(rawLine)
            guard line.hasPrefix("["), let headEnd = line.firstIndex(of: "]") else { continue }
            let head = line[line.index(after: line.startIndex)..<headEnd]
            let headParts = head.split(separator: ",")
            guard headParts.count >= 2,
                  let startMs = Double(headParts[0].trimmingCharacters(in: .whitespaces))
            else { continue }
            var words: [LyricWordStamp] = []
            var text = ""
            var cursor = line.index(after: headEnd)
            var malformed = false
            while cursor < line.endIndex {
                guard line[cursor] == "(",
                      let close = line[cursor...].firstIndex(of: ")") else {
                    malformed = true
                    break
                }
                let tuple = line[line.index(after: cursor)..<close]
                let tp = tuple.split(separator: ",")
                guard tp.count >= 2,
                      let wordStart = Double(tp[0].trimmingCharacters(in: .whitespaces)),
                      let wordDur = Double(tp[1].trimmingCharacters(in: .whitespaces))
                else { malformed = true; break }
                let textStart = line.index(after: close)
                let textEnd = line[textStart...].firstIndex(of: "(") ?? line.endIndex
                let wordText = String(line[textStart..<textEnd])
                words.append(LyricWordStamp(start: wordStart / 1000,
                                             duration: wordDur / 1000,
                                             text: wordText))
                text += wordText
                cursor = textEnd
            }
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            out.append(LyricLineData(time: startMs / 1000, text: text,
                                     words: (malformed || words.isEmpty) ? nil : words))
        }
        let sorted = out.sorted { $0.time < $1.time }
        return Array(sorted.drop(while: { isCreditLine($0.text) }))
    }

    /// 制作名单行识别（3.7 (13) #2）：网易云 LRC 开头是制作名单
    /// （作词/作曲/制作人/监制/混音/母带…），时间戳挤在亚秒级，
    /// (12) 里被当歌词行逐行扫光。只认「名目 + 冒号」或英文
    /// "X by" 形状；叙事行（如「妈妈：…」）不在名目表里。
    private static let creditPrefixes = [
        "作词", "作曲", "编曲", "制作人", "监制", "混音", "母带",
        "录音", "和声", "配唱", "音乐总监", "出品", "发行",
        "统筹", "企划", "演唱", "原唱", "OP", "SP"
    ]

    static func isCreditLine(_ text: String) -> Bool {
        for prefix in creditPrefixes where text.hasPrefix(prefix) {
            // 冒号前可能带空格（「作词 : 林夕」），先削掉再判。
            let rest = text.dropFirst(prefix.count)
                .trimmingCharacters(in: .whitespaces)
            if rest.hasPrefix("：") || rest.hasPrefix(":") { return true }
        }
        let lower = text.lowercased()
        return lower.hasPrefix("lyrics by") || lower.hasPrefix("composed by")
            || lower.hasPrefix("produced by") || lower.hasPrefix("arranged by")
    }
}

/// 扫光 r 跨曲标定样本池（3.7 (46)）：每遇到一首有逐字戳的歌，
/// 把其同曲标定 r 按 songId 入池持久化（UserDefaults）；无戳歌
/// 取池中位数作 r。策略：同曲重标定覆盖旧样本（不重复计数）；
/// 上限 40 首，超限淘汰最旧；样本 90 天过期（读时清理）——r 分
/// 布随曲库构成缓慢漂移，过期与上限保证中位数反映近期曲库。
/// 读写经 NSLock 串行（fetch 在并发 Task 里跑）。
enum SingingRatioPool {

    private static let defaultsKey = "folia.lrc.singingRatioPool.v1"
    private static let maxSamples = 40
    private static let maxAge: TimeInterval = 90 * 24 * 3600
    private static let lock = NSLock()

    private struct Sample {
        var songId: String
        var ratio: Double
        var recordedAt: TimeInterval
    }

    private static func loadLocked() -> [Sample] {
        let raw = UserDefaults.standard.array(forKey: defaultsKey) ?? []
        let now = Date().timeIntervalSince1970
        return raw.compactMap { item -> Sample? in
            guard let dict = item as? [String: Any],
                  let id = dict["id"] as? String,
                  let r = dict["r"] as? Double,
                  let t = dict["t"] as? Double,
                  now - t < maxAge else { return nil }
            return Sample(songId: id, ratio: r, recordedAt: t)
        }
    }

    private static func saveLocked(_ samples: [Sample]) {
        let raw: [[String: Any]] = samples.map {
            ["id": $0.songId, "r": $0.ratio, "t": $0.recordedAt]
        }
        UserDefaults.standard.set(raw, forKey: defaultsKey)
    }

    static func record(songId: String, ratio: Double) {
        lock.lock()
        defer { lock.unlock() }
        var samples = loadLocked()
        samples.removeAll { $0.songId == songId }
        samples.append(Sample(songId: songId, ratio: ratio,
                              recordedAt: Date().timeIntervalSince1970))
        if samples.count > maxSamples {
            samples.removeFirst(samples.count - maxSamples)
        }
        saveLocked(samples)
    }

    /// 池中位数（夹 [0.3, 1] 与单曲标定同口径）；池空返回 nil。
    static func median() -> Double? {
        lock.lock()
        defer { lock.unlock() }
        let samples = loadLocked()
        guard !samples.isEmpty else { return nil }
        let sorted = samples.map { $0.ratio }.sorted()
        return min(max(sorted[sorted.count / 2], 0.3), 1)
    }

    static var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return loadLocked().count
    }
}
