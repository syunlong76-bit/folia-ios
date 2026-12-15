import Combine
import UIKit

/// 回程票链已整链退役（3.7 (51)）：WallReturnTicket /
/// WallReturnTicketStore 定义删除。关原生舞台 = 纯 dismiss 回墙；
/// 网页舞台改为叠加 present 在原生舞台之上（WebStageHostViewController），
/// 关闭后 dismiss 回原生舞台，不再靠票据重建墙。前端 stageClosed 的
/// 通知名 foliaStageClosed 随桥收尾迁至 WebEffectBridge.swift 定义。

/// 歌词行（统一行模型）：time = 翻行时刻（秒），来源由
/// LyricTiming.flipSource 决定（3.7 (20) 起默认 LRC：onset
/// 实测 LRC 无系统偏差、YRC 系统性偏晚，见 LyricTiming 注释；
/// (19) 曾以 YRC 头戳为行时刻)。words 非 nil = 该行带逐字戳
/// （扫光按真戳推进；双表合并时已按 LRC 行窗重标定）；nil =
/// 行级路径（扫光线性插值）。
struct LyricLineData {
    let time: Double
    let text: String
    let words: [LyricWordStamp]?
}

/// M1 阶段 3：单墙原型（队列墙几何 + 真实歌单数据）。入口：主界面
/// 设置齿轮长按（壳级调试入口，不影响正常使用）。只验证三件事：
/// 自由平移的帧率与手感、封面按档出图、点按展开的同块重排。
/// 不是正式表面：无播放焦点、无详情交接、无标题分区（探索墙的
/// lot 系统与 Bravais 的 rank 系统在阶段 4 各自接入）。
final class WallPrototypeViewController: UIViewController,
    UICollectionViewDataSource, UICollectionViewDelegate,
    UICollectionViewDataSourcePrefetching {

    struct Entry {
        let id: String
        let title: String
        let picUrl: String?
        /// 副行（如歌单的「歌单 · 285」）；曲目墙不用。
        var subtitle: String? = nil
    }

    private let playlistId: String
    /// 切入氛围底用的歌单名/封面（由主页墙点按时传入；原型入口可缺省）。
    private let playlistTitle: String?
    private let playlistCoverUrl: String?
    private var entries: [Entry] = []
    /// 详情 MVP：与 entries 平行的完整曲目模型 + 全量 id 骨架
    /// （队列按 trackIds 建、元数据按已加载曲目填，未加载的占位）。
    private var nativeTracks: [NativeTrack] = []
    private var allTrackIds: [String] = []
    private var playbackCancellables = Set<AnyCancellable>()
    /// 进度逐帧插值（13.4）：台面与展开卡的进度线由它推；
    /// 歌词窗口已移交 lyricClockDriver 逐帧推进（包一 P2/P3）。
    private let progressDriver = StageProgressDriver()
    private let lyricClockDriver = LyricClockDriver()
    /// 翻行事件锚定（3.7 (21)）：行界注册到引擎 active 轨的
    /// boundary observer，翻行只认事件；lyricClockDriver 退为
    /// 只驱动扫光/进度。注册失败降级时（driver.isDegraded）本
    /// VC 回落时钟逐帧比对（(20) 口径）。
    private let lyricFlipDriver = LyricBoundaryFlipDriver()
    private var lyricOverlay: LyricWindowView?
    private var lyricSessionTrackId: String?
    private var firstAudioTrackId: String?
    /// 台内主题层（13.5 定版形态）：画与动画收进台内，替代
    /// 13.4 被否的台上方主题带；长按台身循环切换、UserDefaults
    /// 持久化（见 MiniPlayerTheme）。
    private var miniThemeLayer: MiniPlayerThemeLayer?
    private var miniTheme: MiniPlayerTheme = MiniPlayerTheme.effective
    private var miniKnobSkin: UIView?
    // (99) 第 3 条③：(95) 把手内嵌花图（恒保留并回顶层、压
    // 住逐主题皮肤）整套已摘除，圆点恢复逐主题皮肤原样。
    /// 玻璃高光两件（顶部亮线 + 极淡白罩）：buildMiniBar 建时
    /// 存引用，供收起态去背景时与主题层/毛玻璃一并隐藏
    /// （3.7 (22)，见 setMiniBarForm）。
    private var miniRimLight: UIView?
    private var miniGlassTint: UIView?
    /// (118) 第 2 项：壳层隐藏时序收口件（见 DeckShellHider118）。
    private let shellHider118 = DeckShellHider118()
    /// (119) ②：形态 morph 的可打断 animator 与在飞旗标
    /// （setMiniBarForm 据此把壳层收口切到进度驱动版）。
    private var miniMorphAnimator119: UIViewPropertyAnimator?
    private var miniMorphInFlight119 = false
    /// 播放三态（DS26）：原生点播在途的曲目 id，起播确认或失败即清。
    private var pendingTrackId: String?
    /// 原生点播失败的曲目与短文案（展开卡失败条用）。
    private var failedPlayback: (id: String, message: String)?
    /// 滚动歌词取数在途集（3.7 (23) 起只防本 VC 重复起 Task；
    /// 缓存与网络合并归 LyricRepository 共享层，墙面逐帧 tick
    /// 同步读仓库 cachedEntry）。
    private var lyricFetchInFlight: Set<String> = []
    /// 歌词窗口去重与滑入判定：同曲且索引恰好 +1 才滑入，其余 snap。
    private var lastLyricTrackId: String?
    private var lastLyricIndex: Int?
    /// (97) 第 10 条：封面横带亮度判定缓存（trackId → 是否
    /// 浅封面）与在途/节流表（采样走后台队列、每曲只算一次）。
    private var bandLumCache97: [String: Bool] = [:]
    private var bandLumPending97 = Set<String>()
    private var bandLumLastTry97: [String: CFTimeInterval] = [:]
    /// 前奏预告态去重（3.7 (13) #2）：同 idx 下 active 翻转要重下发。
    private var lastLyricActive = true
    /// 翻行分段埋点（3.7 (23)）：judge 判定提交翻行后记
    /// (行号, 提交单调时刻)，下一帧 tick 顶部落「判定→呈现」
    /// 段耗时（lrc flip present dt=），与 boundary 校准源的
    /// 回调延迟分开量——audit-3723 未确认的 +0.3s 内部构成分
    /// 段靠它定案。
    private var pendingFlipPresent: (idx: Int, wall: CFTimeInterval)?
    /// seek 边沿跟踪（3.7 (23)）：seek 在途不提交翻行；落定
    /// 后首帧清去重态、按 judge 直接重算当前行（不滑行、不
    /// 补翻）。
    private var wasSeekPendingLyric = false
    /// 歌词帧锚定（3.7 (17)）：当前锚定的播放曲实例 id（hysteresis
    /// 保持，见 updateLyricOverlayFrame）+ 帧面包屑去重串（锚 id 与
    /// 40pt 网格化原点，未变不重复落盘）。
    private var lyricAnchorInstanceId: String?
    private var lastLyricOverlayCrumb: String?
    /// (62) 尾波第 4 组：歌词条跟随三压——锚下标缓存（稳态
    /// O(1) 校验、身份变化才全量重找）、base frame＋transform
    /// 平移跟随（拖动期不改 frame、不进歌词窗
    /// layoutSubviews）、didScroll/tick 双路同输入去重。
    private var lyricAnchorItemCache: Int?
    private var lyricFollowExpandedId: String?
    private var lyricOverlayBaseFrame: CGRect?
    private var lastLyricFollowKey: String?
    private var lastLyricFollowOutcome: LyricAnchorOutcome = .noCandidate
    /// 锚出窗隐藏态（3.7 (19)）：原锚滑出 overscan 窗口后歌词
    /// 淡出隐藏（不跨实例重锚、不清行窗），回窗淡入恢复；
    /// 状态翻转由 setLyricAnchorHidden 落面包屑供真机对账。
    private var lyricAnchorHidden = false
    /// 展开卡打点去重：组串未变时跳过重复 log。
    private var lastExpandedCellCrumb: String?
    private var lastDetailCrumb89: String?
    private let wallLayout = WallLayout()
    /// hero 飞行在途引用（(67) 独立审查修复）：飞行未完又触
    /// 发展开/收起时先把旧飞行瞬时收尾（复原真卡 alpha），防
    /// 对已藏的卡再截空快照与双飞行层叠加。
    private var activeHeroFlight67: HeroFlight67?
    /// (119) ①：hero 飞行＋布局共用的全程托管 animator。
    /// 飞行中再点按/收起时 stopAnimation(true) 在当前演示
    /// 态接管（进度接续），不再 finishImmediately 瞬时收尾。
    private var heroAnimator119: UIViewPropertyAnimator?
    /// 滚动帧统计（(58) 定稿③）：逐秒 wall.scroll 面包屑。
    private let scrollMetrics = WallScrollMetrics(wallName: "tracks")
    /// (83) 黑屏定案②：方向预取节流戳（同主页墙）。
    private var lastPrefetch83: TimeInterval = 0
    /// 旋转代际（(58) 补旋转冻结，与主页墙同款）：中途反向再
    /// 转时只有最新一代的 completion 才收尾解冻。
    private var wallRotationGeneration = 0
    private var collectionView: UICollectionView!
    /// port91（任务 8）：歌单三版式状态（0 现行墙／1 A 杂志
    /// 式／2 B 唱片架式），持久化键 foliaPlaylistLayout91。
    private var playlistLayout91 =
        UserDefaults.standard.integer(forKey: "foliaPlaylistLayout91")
    /// (92) 任务 7：A/B 定点刷新的基线（上次已知的在播 id 与
    /// 歌单头签名）；全量重刷（reloadAltPlaylist91）后同步。
    private var altCurrentId92: String?
    private var altHeaderSignature92 = ""
    /// (94) 94-5：版式切换三步序的在途标志与 bounce 暂存。
    /// 切换中手势不冻结吞没：交叉淡化全程 allowUserInteraction、
    /// 不加任何拦截层，本标志只防切换重入，结束即复原 bounce。
    private var p94WallSwitchInFlight = false
    private var p94SavedBounces: [(UIScrollView, Bool)] = []
    /// (96) B：版式互换守卫的单次重试与延期标志——重试只许一
    /// 次（p96LayoutRetryUsed91，本轮内有效，成功互换或最终
    /// 守卫 return 时清零）；守卫曾拦下目标视图时置位
    /// （p96GuardDeferred91），数据到达重验成功互换后清零。
    private var p96LayoutRetryUsed91 = false
    private var p96GuardDeferred91 = false
    /// (98) 第 2 条：entries 为空时切版式的待切登记旗——不互换、不回滚改键，数据到达补切一次后清旗。
    private var pendingLayoutMode98: Int?
    /// (99) 第 2 条：待切登记时刻（首个登记点写入、补切收口
    /// 清零）——进页空窗计时自证（p99 lay wait），空窗大头
    /// 是种子网络往返，本计时只量不掩。
    private var p99LayoutPendT0: CFTimeInterval = 0
    /// (99) 第 2 条：熔断面包屑节流时刻（delta 钳制落痕用）。
    private var p99FuseLogAt: CFTimeInterval = 0
    /// (97) 第 11 条：排版切换计时（begin 落点 switch 入口、
    /// end 收口 p94EndWallSwitch）。
    private var p97LayoutT0: CFTimeInterval = 0
    private var p97LayoutFrom = -1
    private var p97LayoutTo = -1
    /// (97) 第 11 条：数据落地时墙（mode 0）隐藏而跳过其
    /// reloadData 的待办旗——切回 mode 0 时由 p94Reanchor-
    /// Wall 补刷（与 identity 变更的 reload 条件取或）。
    private var wallReloadPending97 = false
    /// port91 顶部段控成员（layoutSwitch91/layoutSwitchButtons91）
    /// 已随 (92) 任务 11 撤除：版式切换移主页缝，见 installPlaylistLayout91。
    private var magazineTable91: UITableView?
    private var shelfView91: UIView?
    private var shelfCollection91: UICollectionView?
    private var shelfHeaderTitle91: UILabel?
    private var shelfHeaderCount91: UILabel?
    // 顶部行动胶囊已整段撤除（3.7 (54) 工作流 L）：原 statusLabel
    // 及其 showStatusNotice/statusTapped 一并删除——未登录入口归
    // 主页侧栏账户区、失败重试归失败贴纸点按、定位瞬时提示归窗口
    // 级 toast（NativePlaybackFailureToast.show(message:)）。
    private var backdrop: LoadingBackdropView?
    /// (62) 追加三：歌单页同款导航台（缝合工具条）。
    private var playlistSeamToolbar: SeamToolbarView?
    /// (75) 工具条双向约束组（竖屏绕岛带／横屏 (74) 侧锚），
    /// 与主页墙同构（applySeamBandOrientation 二选一激活）。
    private var seamBandPortrait: [NSLayoutConstraint] = []
    private var seamBandLandscape: [NSLayoutConstraint] = []
    private var seamBandIsPortrait: Bool?
    private var didCenterCamera = false
    private var isWrapping = false

    // 丝滑切入（3.7 (8)）：预加载 + 等首批数据再 present 的信号。
    private(set) var seedReady = false
    /// (62) 尾波第 5 组：主页墙封面单击打开本墙时置 true——
    /// 种子落地且本墙已呈现（或呈现时种子已到）后自动定位并
    /// 展开正在播放的卡（locateCurrentTrack），消费一次即清。
    var locateCurrentTrackWhenReady = false
    private var seedWaiters: [CheckedContinuation<Bool, Never>] = []
    // 加载胶囊已随 (53) L 组提示条删除退役（加载反馈归拍立得
    // 背板 + 小猫贴纸），原 pillShownAt 防闪记账一并删除。
    /// 首屏波次入场：种子落地时刻 + 已发出的波次序号。
    private var waveStart: Date?
    private var waveCount = 0
    /// 加载失败重试（3.7 (13) #3）：自动重试一次，之后点按重试。
    private var loadAttempts = 0
    private var loadFailed = false {
        // 贴纸层（3.7 (24)，纯新增）：只驱动失败陪衬贴纸显隐。
        didSet { stickerFailureStateChanged() }
    }

    // 贴纸层状态（3.7 (24)，纯新增视图层）：加载失败陪衬、
    // 空歌单、切歌缓冲。视图懒建，方法全在文件尾 extension。
    private var stickerFailureView: StickerView?
    private var stickerFailureReplayTimer: Timer?
    private var stickerEmptyView: StickerView?
    private var stickerEmptyEpisode = 0
    private var stickerBufferView: StickerView?
    private var stickerBufferEpisode = 0
    private var stickerBufferVisible = false
    // 切歌缓冲改触发（3.7 (25)）：点切歌 5s 计时窗 + .waiting 兜底。
    private var stickerBufferTapDeadline: Date?
    private var stickerBufferHideTimer: Timer?
    private var stickerBufferWaiting = false
    // 跳过闪现（3.7 (28)）：令牌防旧的待发隐藏误伤新一轮显示。
    private var stickerSkipFlashToken = 0
    /// 底部播放台（3.7 (13) #7；13.1 改版）：网页风迷你播放器，
    /// 点封面定位、点台身进播放页、进度可拖（Miller 13.1 定版）。
    private var miniBar: UIView?
    /// 台面毛玻璃层（3.7 (20)）：入场时 effect 从 nil 渐入做
    /// 「显影」联动，须持有引用（原为 buildMiniBar 局部量）。
    private var miniBlurView: UIVisualEffectView?
    /// (84) 第 3 条：台身手势背景层（同主页墙）。
    private var miniDeckSurface84: UIView?
    /// 迷你台逻辑显隐（3.7 (20)）：动画边沿的唯一事实源，与
    /// isHidden（视觉落定态）分工，防进/退动画互相打架。
    private var miniBarPresented = false
    /// 迷你台尺寸约束（3.7 (21)）：宽度按竖屏定版居中（横屏
    /// 不拉伸，viewDidLayoutSubviews 按 min(宽,高) 更新）、
    /// 高度在完整/收起两形态间切换。
    private var miniBarWidthConstraint: NSLayoutConstraint?
    /// (101) 第 1 项：竖屏开缝两行胶囊台状态与约束（样板
    /// 定版：左 = 缝宽+8、右 8、高 120、圆角 30）。
    private var capsuleTwoRow101 = false
    private var miniBarLead101: NSLayoutConstraint?
    private var miniBarTrail101: NSLayoutConstraint?
    private var miniBarHeightConstraint: NSLayoutConstraint?
    private var miniBarBottomC: NSLayoutConstraint?
    private var miniTrackBottomConstraint: NSLayoutConstraint?
    /// (74) 小横线形态的轨道约束组（同主页墙口径）。
    private var miniTrackLeadC: NSLayoutConstraint?
    private var miniTrackTrailC: NSLayoutConstraint?
    private var miniTrackHeightC: NSLayoutConstraint?
    private var miniTrackCenterXC: NSLayoutConstraint?
    private var miniTrackWidthC: NSLayoutConstraint?
    /// 点播台附加功能行（3.7 (54) 工作流 H 建、(60) 第 7 条迁
    /// 浮层）：五钮行不再装进台本体，改住透明浮层
    /// （MiniBarQuickRowOverlayView）挂本 VC 的 view、锚台顶上
    /// 方 8pt；台高恢复 70。miniQuickRow 指向浮层内的行本体，
    /// 浮层显隐与台 5 秒闲置同钟、点台身空白区呼出、点浮层外
    /// 收起（见 buildMiniBar 与 quickrow overlay 段）。
    private var miniQuickRow: MiniBarQuickRowView?
    private var miniQuickRowOverlay: MiniBarQuickRowOverlayView?
    private var miniQuickRowHideWorkItem: DispatchWorkItem?
    private var miniMainCenterY: [NSLayoutConstraint] = []
    /// 迷你台收起态（3.7 (21)：5 秒无操作自动收成进度条）：
    /// 与 miniBarPresented 分工——后者管在不在场，本标志管
    /// 完整/细条形态。收起形态 (22) 定版：背景全去（主题层/
    /// 毛玻璃/玻璃高光隐藏），只剩轨道+填充+发光圆点步进，
    /// 内容淡出且按钮禁交互。
    private var miniBarCollapsed = false
    /// 点播台点按识别器组（3.7 (61) 第 7 条，与主页墙同构）：
    /// 展开态单击（require 双击+长按失败）/展开态双击/收起态
    /// 单击（无 require 链、即时展开）三件分工，启停由
    /// setMiniBarForm 按形态同步；进度带即时 seek 走 seekHit
    /// 自带识别器（miniSeekTapped），不进本组 require 链。
    private var miniBarTapRecognizer: UITapGestureRecognizer?
    private var miniBarDoubleTapRecognizer: UITapGestureRecognizer?
    private var miniBarCollapsedTapRecognizer: UITapGestureRecognizer?
    /// (78) 第 8 条：播放条根级认领（见 MiniBarRootTap78）。
    private var miniBarRootTap78: MiniBarRootTap78?
    /// 迷你台宠物层（3.7 (27)）：纯新增覆盖层，只经下面几处
    /// 一行钩子订阅台子的显隐/形态/切歌边沿，台子逻辑零改动。
    private var miniPetStage: MiniBarPetStage?
    private var miniIdleWorkItem: DispatchWorkItem?
    /// 上次 refreshMiniBar 同步的曲目 id：识别切歌（切歌先
    /// 完整形态再起计时）。
    private var miniLastTrackId: String?
    private var miniCover: UIImageView!
    private var miniTitle: UILabel!
    private var miniArtist: UILabel!
    private var miniPlayButton: UIButton!
    private var miniPrevButton: UIButton!
    private var miniNextButton: UIButton!
    /// (96) C 项：台钮最终渲染自证去重键（同主页墙 probeDeckRender94 口径）。
    private var deckRenderProbed94 = Set<String>()
    /// (96) C 项：deck 探针守卫自证去重键（同主页墙）。
    private var deckGuardLogged95 = Set<String>()
    /// (87) 主题四圆点（台面右上，与主页墙同件同位）。
    // port90（任务 13）：主题四圆点已撤除（长按台面循环主题手势保留）。
    /// (82) 第 7/8 条：控制台入口圆钮＋双时间标签（E 极简
    /// 台定版，与主页墙同构）。旧 mode/paw/heart/list 四
    /// 钮随旧台退役，职能全进控制台面板。
    /// (83) 第 6 条：网页版紧凑台重做——模式钮与列表钮回
    /// 台面（控制行两端），控制台入口移进度行右端。
    // (84) 第 1 条：模式钮/列表钮撤下台面（职能由控制台
    // 承接），台面只留播放/上一曲/下一曲/控制台入口。
    private var miniConsoleButton: UIButton!
    private var miniTimeElapsed: UILabel!
    private var miniTimeDuration: UILabel!
    private var miniTrackTopC: NSLayoutConstraint?
    private var miniSeekHit: UIView!
    /// (85) 第 1 条：歌单页世界缝（PlaylistSeam85View）＋
    /// 侧边竖标签＋开合补间（与主页缝同骨架、构成不同）。
    private var playlistSeam85: PlaylistSeam85View?
    /// (102) 第 1 项：海报视图本体（页头三件自 (106) 起
    /// 由顶行＋样式菜单接替，见下方 106 状态）。
    private var posterView102: PosterView102?
    private var posterActive102 = false
    private var searchButton102: UIButton?
    /// (106) 歌单页顶行＋样式菜单（样板 v9 定版）：左歌
    /// 单名/计数纯文字（网格视图隐去）、右搜索＋样式钮
    /// （钮面＝当前视图字形）、毛玻璃悬浮菜单＋点外收起
    /// 命中层。头像钮与中央视图胶囊（102）整组退役。
    private var topTitleLabel106: UILabel?
    private var topCountLabel106: UILabel?
    private var styleButton106: UIButton?
    private var styleMenu106: UIVisualEffectView?
    private var styleMenuRows106: [UIButton] = []
    private var styleMenuDismiss106: UIControl?
    private var styleMenuOpen106 = false
    /// (107) 第 1 项：列表顶行随滚动收起进度（0＝全显、
    /// 1＝全隐），纯由杂志表 contentOffset 驱动（随动）；
    /// 切版式/进海报时复位全显。hidden 态仅作落痕去重。
    private var listBarProgress107: CGFloat = 0
    private var listBarHidden107 = false
    /// (106) 缝门控（宿主本地态，不写共享持久键
    /// SeamState85.levelHidden——那是主页缝共用状态）：
    /// 网格视图开缝（常驻展开档）、其余视图/海报关缝。
    /// nil＝尚未结算。
    private var seamGateOpen106: Bool?
    private var seamEdgeTab85: SeamEdgeTab85View?
    private var seamPlanned85 = false
    private var seamExpanded85 = false
    private var seamTween85: CADisplayLink?
    private var seamTweenStart85: CFTimeInterval = 0
    private var seamTweenFromOrigin85: CGFloat = 0
    private var seamTweenToOrigin85: CGFloat = 0
    private var seamTweenFromWidth85: CGFloat = 0
    private var seamTweenToWidth85: CGFloat = 0
    private var seamTweenOrigin85 = false
    private var miniProgressFill: UIView!
    /// 进度拖动中：心跳不覆盖填充，松手 seek 后恢复。
    private var miniSeekDragging = false
    private var miniProgressTrack: UIView!
    private var miniProgressKnob: UIView!
    private var miniKnobLeading: NSLayoutConstraint?
    /// 定位动画（CADisplayLink 驱动，DS31）：起点/目标/时长/收尾。
    private var locateLink: CADisplayLink?
    private var locateStartOrigin: CGPoint = .zero
    private var locateStartTime: CFTimeInterval = 0
    private var locateTargetOrigin: CGPoint = .zero
    private var locateDuration: TimeInterval = 0.45
    private var locateCompletion: (() -> Void)?

    init(playlistId: String = "19723756", title: String? = nil, coverUrl: String? = nil) {
        self.playlistId = playlistId
        self.playlistTitle = title
        self.playlistCoverUrl = coverUrl
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    /// dismiss 统一拦截（3.7 (46)）：本墙 dismiss 若会带下其上
    /// 呈现的 canonical 舞台且无 StageExitGate 放行凭据、守卫
    /// 在期 → veto；只解墙自身之上盖层时闸门自动放行。
    override func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
        if StageExitGate.shared.shouldVetoDismiss(from: self) { return }
        super.dismiss(animated: flag, completion: completion)
    }

    /// (78) 第 7 条宠物登顶（Miller 00:31 拍板）：本页顶部
    /// 同挂岛镜像宠物带，隐藏状态栏（系统时间）让宠物占顶
    /// 部带完整显示。安全区顶恒 59pt（传感器 housing 决
    /// 定、与状态栏显隐无关），既有布局不跳位。
    override var prefersStatusBarHidden: Bool { true }

    /// (79) 第 9 条：系统边缘手势延迟——岛宠框压顶缘、
    /// 收起宠坐底部 Home/后台手势区，(78) 判读两处失败
    /// 均呈「触摸被系统整手拿走」签名且全仓零处置。本页
    /// 顶/底缘手势先让 app 内拖动，系统下拉/回主屏改走
    /// 二段式（先露小把手再拉），与 Miller 拍板的宠物
    /// 登顶口径一致。
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge {
        [.top, .bottom]
    }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        overrideUserInterfaceStyle = ThemeSystem62.interfaceStyleOverride() // (62) INT-1：明暗三段读主题系统，不再写死深色
        // 播放台特效总开关/主题变更（设置页）即时同步。
        NotificationCenter.default.addObserver(
            self, selector: #selector(miniPlayerThemeSettingsChanged),
            name: .foliaMiniPlayerThemeChanged, object: nil)
        // 点播台按钮槽位变更（3.7 (50)，设置页）即时同步。
        NotificationCenter.default.addObserver(
            self, selector: #selector(miniBarSlotsChanged),
            name: .foliaMiniBarSlotsChanged, object: nil)
        // 确定性不可播被自动跳过（3.7 (28)）：闪现提示贴纸。
        NotificationCenter.default.addObserver(
            self, selector: #selector(stickerTrackSkippedUnplayable),
            name: .foliaTrackSkippedUnplayable, object: nil)
        // 点播台面板通知接线（3.7 (55) 工作流 E 任务三）：工作
        // 流 C 的顶排面板/命令键 post 这两条通知（object
        // 为发出信号的 quick row 本身），本墙订阅后 present 工
        // 作流 D 的面板（类名定死，处理见 viewDidLoad 后
        // 的 miniBarPanel* 方法）。字幕键信号 .foliaMiniBar-
        // Subtitle 已随 (60) 第 11 条整组删除。
        NotificationCenter.default.addObserver(
            self, selector: #selector(miniBarPanelPanel),
            name: .foliaMiniBarPanel, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(miniBarPanelCommand),
            name: .foliaMiniBarCommand, object: nil)
        // (82) 第 7 条：主排模式钮随旧台退役（模式职能进
        // 控制台），原 $playMode 回刷订阅一并撤除。
        // (82) 第 9 条：灯光状态/焦点变化——重刷可见砖
        // （开灯走对角波浪、关灯即时压暗）。
        NotificationCenter.default.addObserver(
            self, selector: #selector(wallLightChanged82),
            name: .foliaWallLight82Changed, object: nil)

        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: wallLayout)
        collectionView.backgroundColor = .black
        // 双击进播放页（3.7 (13) #8b）：独立识别器，不给单击展开
        // 加 require(toFail:) 延迟。
        let doubleTap = UITapGestureRecognizer(
            target: self, action: #selector(wallDoubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        collectionView.addGestureRecognizer(doubleTap)
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.prefetchDataSource = self
        collectionView.showsVerticalScrollIndicator = false
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.decelerationRate = .fast
        collectionView.register(WallPosterCell.self, forCellWithReuseIdentifier: WallPosterCell.reuseId)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        // 顶部行动胶囊整段撤除（3.7 (54) 工作流 L，Miller 拍板
        // 按网页版收口）：墙面顶部彻底无条无胶囊。原胶囊三条
        // 路径的新归宿：未登录入口 → 主页侧栏账户区（本面无此
        // 路径）；最终失败重试 → 失败贴纸 cat-03 点按（见
        // stickerEnsureViews 的 failureStickerTapped）；定位
        // 瞬时提示 → 窗口级 toast。歌单加载反馈仍由
        // LoadingBackdropView 的拍立得 + 捂脸哭小猫承担。

        // (76) ⑧右上角 ✕ 关闭钮摘除（Miller 21:52 截图点
        // 名：钮太小难按、与上方工具条控制区干涉、④左缘返
        // 回落地后没必要）：原 (53) L 组 ✕ 毛玻璃圆钮整件
        // 撤除——不留视觉、不留空占位、不留命中区。关闭路
        // 径不缺失：统一走 ④ 左缘手势（EdgeBack76，落点 =
        // 本页既有 closeTapped：背板 requestClose 契约 +
        // dismiss，加载态同路）；背板自带 onPendingClose 与
        // 展开卡点卡外/下滑等既有关闭路径原样保留。入场动
        // 画页关闭钮是另一页的定版口径，不在此列、未动。
        Breadcrumbs.log("wall.chrome playlist close=removed76")

        // (74) 墙内独立设置齿轮撤除：设置入口统一收进缝合工
        // 具条齿轮（Miller 定：顶部工具条里已有设置，独立页
        // 面形态与独立入口都不要）。原 (53) L 组「本面唯一设
        // 置路径」的保留理由随工具条铺到本面而失效；本面工
        // 具条随之上移到顶部行（见 installPlaylistSeamToolbar）。

        // 氛围底（丝滑切入）：盖在空墙上、垫在胶囊/关闭键下；数据
        // 到达后淡出。封面来自内存缓存（主页墙刚显示过），零等待。
        let backdropView = LoadingBackdropView(title: playlistTitle)
        backdropView.onPendingClose = { [weak self] in
            self?.dismiss(animated: true)
        }
        backdropView.setCover(rawUrl: playlistCoverUrl)
        backdropView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(backdropView)
        NSLayoutConstraint.activate([
            backdropView.topAnchor.constraint(equalTo: view.topAnchor),
            backdropView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            backdropView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            backdropView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        backdrop = backdropView

        installPlaylistSeamToolbar()
        installPlaylistSeam85()
        // port91（任务 8）：歌单三版式切换器＋A/B 两套视图装配。
        installPlaylistLayout91()
        // (102) 海报视图本体＋(106) 顶行与样式菜单装配。
        installPlaylistChrome106()

        // (76) ④左缘滑动返回（与 ⑧ 摘 ✕ 互为前提、同批落
        // 地）：落点 = closeTapped 既有契约（背板在场时
        // requestClose 先行、加载态同路可退）；点播台条带
        // 内起手排除（防细条左端横拖被返回偷走）；墙面滚
        // 动 pan 须等左缘识别器失败才起（左缘起手先判返
        // 回、非左缘横滑照旧平移）。
        let edgeBack76 = EdgeBack76.install(on: self,
            shouldBeginAt: { [weak self] point in
                guard let self, let bar = self.miniBar,
                      !bar.isHidden else { return true }
                return !bar.frame.contains(point)
            },
            onDismiss: { [weak self] in
                self?.closeTapped()
            })
        if let edgePan = edgeBack76.pan {
            collectionView.panGestureRecognizer.require(toFail: edgePan)
        }

        // 转场落定：墙以 1.04 倍入场、viewDidAppear 里收回 1.0。
        collectionView.transform = CGAffineTransform(scaleX: 1.04, y: 1.04)

        // 播放态同步（详情 MVP）：切歌/播放暂停时只更新可见 cell
        // 的角标与展开卡控件，不整表刷新。
        PlaybackEngine.shared.$currentTrack
            .receive(on: DispatchQueue.main)
            .sink { [weak self] track in
                guard let self else { return }
                if let track, track.id == self.pendingTrackId {
                    self.pendingTrackId = nil
                }
                self.refreshVisiblePlaybackUI()
                self.refreshMiniBar()
            }
            .store(in: &playbackCancellables)
        PlaybackEngine.shared.$isPlaying
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshVisiblePlaybackUI()
                self?.refreshMiniBar()
            }
            .store(in: &playbackCancellables)
        // (69) P9：队列一变（装载/追加/删减/清空）即重配可见
        // cell 的「已在队列」角标，不许陈旧标记。
        QueueManager.shared.$queue
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshVisiblePlaybackUI()
            }
            .store(in: &playbackCancellables)
        // 贴纸层（3.7 (24)，纯新增订阅）：切歌缓冲态驱动缓冲
        // 贴纸显隐，只读引擎状态，不回写。
        PlaybackEngine.shared.$playbackState
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in self?.stickerBufferStateChanged(state) }
            .store(in: &playbackCancellables)
        // 原生点播失败落地（DS26 三态的失败支）：只认领自己在途的
        // 那次点播；网页侧发起的失败不归本墙管。
        QueueManager.shared.$lastError
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, QueueManager.shared.lastError != nil,
                      let pending = self.pendingTrackId else { return }
                self.pendingTrackId = nil
                // (64) U2：按 QueueManager 结构化分类选卡面文案，
                // 不再用 contains("VIP") 子串判定——旧 lastError
                // 恒含「VIP」，timeout/network/other 四类失败此前
                // 全被说成 VIP（取证 §3）。分类与文案成对写入、
                // 先类后文，此处读类时已就位。
                let banner: String
                switch QueueManager.shared.lastErrorClass {
                case "auth-missing":
#if !STORE_EDITION
                    banner = "VIP 或版权受限，点播放重试"
#else
                    banner = "播放失败，点播放重试"
#endif
                case "timeout-or-nodes", "timeout":
                    banner = "网络超时，点播放重试"
                case "network":
                    banner = "网络异常，点播放重试"
                default:
                    banner = "播放失败，点播放重试"
                }
                self.failedPlayback = (pending, banner)
                self.refreshVisiblePlaybackUI()
            }
            .store(in: &playbackCancellables)

        buildMiniBar()
        progressDriver.onFraction = { [weak self] fraction in
            guard let self else { return }
            if let bar = self.miniBar, !bar.isHidden, !self.miniSeekDragging {
                self.setMiniProgress(fraction)
            }
            self.updateExpandedCardProgress(fraction)
        }

        let overlay = LyricWindowView()
        overlay.isHidden = true
        overlay.clock = { [weak self] in
            self?.lyricClockDriver.interpolatedNow() ?? PlaybackEngine.shared.rawPlayhead()
        }
        if let bar = miniBar { view.insertSubview(overlay, belowSubview: bar) } else { view.addSubview(overlay) }
        lyricOverlay = overlay
        lyricClockDriver.onTick = { [weak self] now in self?.lyricSessionTick(now: now) }

        loadEntries()
    }

    // MARK: - 点播台面板通知（(55) E 任务三）与主排模式钮回显
    //
    // 顶排（工作流 C）post .foliaMiniBarPanel / Command，本墙
    // present 工作流 D 的面板（类名定死）；已有面板在呈时不
    // 叠开。字幕键与字幕面板已随 (60) 第 11 条整组删除。模式
    // 钮与主页墙同构：glyph 四档各异（顺序 list.bullet 与循
    // 环 repeat 区分开，防语义撞车），菜单四项与队列面板同
    // 名，写回同一 playMode 存储。

    @objc private func miniBarPanelPanel() {
        presentMiniBarPanel(PlaybackPanelViewController(initialTab: .cover), kind: "panel")
    }

    // (62) WB §4.8：海报墙 S 键打开命令窗口（外接键盘
    // UIKeyCommand，开关 posterWallSHotkeyEnabled 门控）。
    override var canBecomeFirstResponder: Bool { true }

    override var keyCommands: [UIKeyCommand]? {
        guard SettingsStore.posterWallSHotkeyEnabled else { return nil }
        return [UIKeyCommand(title: "命令面板", action: #selector(wb62OpenCommandPalette),
                             input: "s", modifierFlags: [])]
    }

    @objc private func wb62OpenCommandPalette() {
        Breadcrumbs.log("shortcuts62.sKey host=wallproto")
        miniBarPanelCommand()
    }

    @objc private func miniBarPanelCommand() {
        // (62) C2 做真：同 HomeWall——注入跨面回调，队列走
        // PlaybackPanel 队列页签，样式走本墙原生舞台内选择器。
        guard view.window != nil, presentedViewController == nil else {
            Breadcrumbs.log("wall.menu.panel skipped kind=command busy=1 wall=proto")
            return
        }
        Breadcrumbs.log("wall.menu.panel present kind=command62 wall=proto")
        CommandPaletteViewController.present(from: self) { [weak self] palette in
            palette.onOpenQueuePanel = { [weak self] in
                guard let self, self.presentedViewController == nil else { return }
                PlaybackPanelViewController.present(from: self, initialTab: .queue)
            }
            palette.onOpenStylePicker = { [weak self] in
                Breadcrumbs.log("wall62.command stylePicker viaStage=1 wall=proto")
                self?.openNativeStageFromWall()
            }
        }
    }

    private func presentMiniBarPanel(_ panel: UIViewController, kind: String) {
        guard view.window != nil, presentedViewController == nil else {
            Breadcrumbs.log("wall.menu.panel skipped kind=\(kind) busy=1 wall=proto")
            return
        }
        Breadcrumbs.log("wall.menu.panel present kind=\(kind) wall=proto")
        panel.modalPresentationStyle = .pageSheet
        present(panel, animated: true)
    }


    /// 底部播放台（3.7 (13) #7；13.1 改版，Miller 2026-11-18 亲定）：
    /// 封面缩略 + 标题/歌手 + 上一曲/播放暂停/下一曲 + 顶部可拖进度。
    /// 交互（3.7 (61) 第 7 条起改全台统一规格，见 miniBarTapped）：
    /// 单击（含封面）= 浮层开关、双击 = 进播放详情页、进度带单击
    /// 即时 seek/可拖动 seek、收起态单击即时展开；按键只管切歌播停。
    private func buildMiniBar() {
        // 3.7 (13.3) E 液态玻璃版（Miller 在 A–I 九款里点选 E）：
        // 全圆角玻璃胶囊——超薄系统材质 + 亮边描边 + 顶部高光线
        // 模拟 iOS 26 Liquid Glass 的折射 rim；封面改圆形；进度
        // 按 Miller 定版移到底部内缘：发光填充 + 发光圆钮把手，
        // 底部整带可拖可点。bar 本体只做容器与阴影，材质由第一
        // 层 UIVisualEffectView 承担并自裁圆角。
        let bar = MiniBarHitView()
        bar.backgroundColor = .clear
        // (95) 第 11 条：胶囊台身圆角 35→31（高 62 的 pill）。
        bar.layer.cornerRadius = DeckLayout82.expandedRadius102
        bar.layer.shadowColor = UIColor.black.cgColor
        bar.layer.shadowOpacity = 0.25
        bar.layer.shadowRadius = 20
        bar.layer.shadowOffset = CGSize(width: 0, height: 8)
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.isHidden = true
        view.addSubview(bar)
        miniBar = bar
        // (75) 点按到达自证（第 5 项②，同主页墙）。
        bar.onHitLanded = { [weak self, weak bar] in
            guard let self, let bar else { return }
            Breadcrumbs.log("minibar.touch75 host=wallproto"
                + " col=\(self.miniBarCollapsed ? 1 : 0)"
                + " h=\(Int(bar.bounds.height))")
        }
        // (76) ⑤派发段见证接线（(75) 日志判读改靶：到达
        // 环全登记而 expand/dead75 双零 = 死在识别器认领
        // 前）：取消与未认领各落 dead76、行内带当刻三识别
        // 器启停位，下轮日志据此分环（位错 / 中途取消 /
        // 识别饥饿）。未认领只在收起态落痕（展开态按键等
        // 子视图自理的点按不经台身识别器、免假阳性；收起
        // 态点中宠物的序列会与 pet.* 面包屑同刻出现、可
        // 对照剔除）。
        bar.onDispatchCancelled = { [weak self] in
            guard let self else { return }
            Breadcrumbs.log("minibar.dead76 host=wallproto at=cancel"
                + " recog=\(self.miniTapBits())")
        }
        bar.onDispatchUnclaimed = { [weak self] in
            guard let self, self.miniBarCollapsed else { return }
            Breadcrumbs.log("minibar.dead76 host=wallproto at=noRecog"
                + " recog=\(self.miniTapBits())")
        }
        // (77) ⑥认领/救援接线：认领痕在 MiniBarHitView 内
        // 落（claim77）；救援 = 静止短点被外部转场取消时
        // 直接派发展开（disp77 via=rescue 与 claim 对位）。
        bar.crumbHostTag = "wallproto"
        bar.onCancelledTapRescue = { [weak self] in
            guard let self, self.miniBarCollapsed else { return }
            Breadcrumbs.log("minibar.disp77 host=wallproto via=rescue")
            self.expandMiniBar()
        }
        // (86) 第 9 条：静止点兜底接线（同主页墙口径）。
        bar.onStationaryTap86 = { [weak self] in
            guard let self, self.miniBarCollapsed else { return }
            Breadcrumbs.log("minibar.disp86 host=wallproto via=stat86")
            self.expandMiniBar()
        }
        let petStage = MiniBarPetStage(bar: bar)
        view.addSubview(petStage)
        miniPetStage = petStage
        // (78) 第 8 条：根级认领（mb.claim78→mb.disp78→
        // expand），与主页同构——(77) 日志里本页正是细条点
        // 按全灭的现场之一（wallproto 3 次点按 1 次在此）。
        miniBarRootTap78 = MiniBarRootTap78(
            hostView: view, bar: bar, petStage: petStage,
            hostTag: "wallproto",
            isCollapsed: { [weak self] in self?.miniBarCollapsed ?? false },
            expand: { [weak self] in self?.expandMiniBar() })
        // (70) B2：点播台 4s 长按开启宠物手势整套已撤（与切
        // 主题长按同域打架、圆圈干扰操作，Miller 改令）——
        // 台上不再挂任何宠物相关识别器；宠物开关改全局右
        // 下角召唤钮（PetSummonButton70）＋设置开关，关闭
        // 另有长按宠物本体一路。

        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        blur.layer.cornerRadius = DeckLayout82.expandedRadius102
        // (104) 毛边修复：毛玻璃层边框撤除（与主题层边框
        // 同位叠加成毛边，见 MiniPlayerThemeLayer 注）；
        // 唯一边框移最上层 glassTint。
        blur.layer.borderWidth = 0
        blur.clipsToBounds = true
        blur.translatesAutoresizingMaskIntoConstraints = false
        // (84) 第 3 条：毛玻璃禁交互（命中结构，同主页墙）。
        blur.isUserInteractionEnabled = false
        bar.addSubview(blur)
        miniBlurView = blur
        NSLayoutConstraint.activate([
            blur.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            blur.topAnchor.constraint(equalTo: bar.topAnchor),
            blur.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
        ])

        // 台内主题层（13.5）：垫在玻璃材质之上、高光/文字/
        // 按钮之下，全幅圆角裁切；整层不拦手势。
        // (84) 第 3 条：台身手势背景层（按钮的兄弟层）。
        let deckSurface84 = UIView()
        deckSurface84.backgroundColor = .clear
        deckSurface84.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(deckSurface84)
        miniDeckSurface84 = deckSurface84
        NSLayoutConstraint.activate([
            deckSurface84.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            deckSurface84.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            deckSurface84.topAnchor.constraint(equalTo: bar.topAnchor),
            deckSurface84.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
        ])

        let themeLayer = MiniPlayerThemeLayer()
        themeLayer.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(themeLayer)
        miniThemeLayer = themeLayer
        // (84) 第 1 条：主题底复原（(82) E 毛玻璃恒隐藏退役）。
        NSLayoutConstraint.activate([
            themeLayer.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            themeLayer.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            themeLayer.topAnchor.constraint(equalTo: bar.topAnchor),
            themeLayer.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
        ])

        // 玻璃高光：顶部一条亮线 + 整体一层极淡白罩，模拟玻璃
        // 边缘的折射光。不拦手势。
        let rimLight = UIView()
        rimLight.backgroundColor = UIColor.white.withAlphaComponent(0.45)
        rimLight.layer.cornerRadius = 0.5
        rimLight.isUserInteractionEnabled = false
        rimLight.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(rimLight)
        miniRimLight = rimLight
        let glassTint = UIView()
        glassTint.backgroundColor = UIColor.white.withAlphaComponent(0.06)
        glassTint.layer.cornerRadius = DeckLayout82.expandedRadius102
        // (104) 毛边修复：全台唯一可见边框落本层（最上
        // 层罩，白 0.30 与旧两层同色同宽，只剩一条抗锯齿
        // 路径）；圆角由形态收口随台高回写、边框随行。
        glassTint.layer.borderWidth = 1
        glassTint.layer.borderColor = UIColor.white.withAlphaComponent(0.30).cgColor
        glassTint.isUserInteractionEnabled = false
        glassTint.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(glassTint)
        miniGlassTint = glassTint
        NSLayoutConstraint.activate([
            rimLight.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 30),
            rimLight.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -30),
            rimLight.topAnchor.constraint(equalTo: bar.topAnchor, constant: 1),
            rimLight.heightAnchor.constraint(equalToConstant: 1),
            glassTint.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            glassTint.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            glassTint.topAnchor.constraint(equalTo: bar.topAnchor),
            glassTint.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
        ])

        // 点播台附加功能浮层（3.7 (54) 工作流 H 建上排、(60) 第 7
        // 条迁浮层）：五钮行不再装进台本体，改住透明浮层挂本 VC
        // 的 view（z 序在台之上），底边锚台顶上方 8pt、横向与台
        // 同宽同边距；台高恢复 70（expandedBarHeight）。功能走
        // MiniBarQuickRowView 唯一实现（与舞台/主页墙同件）；点
        // 按先行回调重置无操作计时（浮层自动收起与台闲置同钟）。
        // 宠物层以台顶为地面、零改动。
        let overlay = MiniBarQuickRowOverlayView()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(overlay)
        miniQuickRowOverlay = overlay
        let quickRow = overlay.quickRow
        miniQuickRow = quickRow
        quickRow.onUserInteraction = { [weak self] in self?.resetMiniIdleTimer() }
        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            overlay.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -8),
            overlay.heightAnchor.constraint(equalToConstant: MiniBarQuickRowView.rowHeight),
        ])
        // 点浮层外立即收起（观察式点按，不消费触摸）。
        let overlayOutsideTap = UITapGestureRecognizer(
            target: self, action: #selector(miniQuickRowOutsideTapped(_:)))
        overlayOutsideTap.cancelsTouchesInView = false
        view.addGestureRecognizer(overlayOutsideTap)
        Breadcrumbs.log("minibar.webrow wallproto overlay attached h=\(Int(MiniBarQuickRowView.expandedBarHeight))")

        let progressTrack = UIView()
        progressTrack.backgroundColor = UIColor.white.withAlphaComponent(0.25)
        // (95) 第 11 条：展开轨高 3、圆角随之 1.5。
        progressTrack.layer.cornerRadius = 1.5
        progressTrack.clipsToBounds = true
        progressTrack.translatesAutoresizingMaskIntoConstraints = false
        // (84) 第 3 条：轨道纯视觉禁交互（同主页墙）。
        progressTrack.isUserInteractionEnabled = false
        bar.addSubview(progressTrack)
        miniProgressTrack = progressTrack
        let fill = UIView()
        fill.backgroundColor = .white
        fill.translatesAutoresizingMaskIntoConstraints = false
        fill.layer.anchorPoint = CGPoint(x: 0, y: 0.5)
        progressTrack.addSubview(fill)
        miniProgressFill = fill

        // (82) 第 7 条：把手改花朵图（DeckGlyph82，与主页
        // 墙同款）；位置由 setMiniProgress 按填充比例同步。
        // (83) 第 6 条：把手收成小圆点量级 20→14。
        let knob = UIView()
        // (95) 第 11 条：把手 14×14 圆角 7、内嵌花图铺满
        // （DeckGlyph82.flowerImage(size: 14)，与主页同值）；
        // 白底与发光影保留作花瓣衬底。
        knob.backgroundColor = .white
        knob.layer.cornerRadius = 7
        knob.layer.shadowColor = UIColor.white.cgColor
        knob.layer.shadowOpacity = 0.9
        knob.layer.shadowRadius = 4
        knob.layer.shadowOffset = .zero
        knob.isUserInteractionEnabled = false
        knob.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(knob)
        miniProgressKnob = knob
        // (99) 第 3 条③：(95) 内嵌花图已摘除（见属性处注），
        // knob 只挂逐主题皮肤。

        miniCover = UIImageView()
        miniCover.contentMode = .scaleAspectFill
        miniCover.clipsToBounds = true
        // (95) 第 11 条：封面 40×40 圆形（圆角 20）。
        miniCover.layer.cornerRadius = 20
        miniCover.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        miniCover.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(miniCover)
        // (84) 第 1 条：封面/歌手复原上台面（(80) 版式）。

        miniTitle = UILabel()
        // (87) 样片台：标题 15 bold。
        miniTitle.font = .systemFont(ofSize: 15, weight: .bold)
        miniTitle.textColor = .white
        miniTitle.lineBreakMode = .byTruncatingTail
        miniTitle.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(miniTitle)

        miniArtist = UILabel()
        miniArtist.font = .systemFont(ofSize: 12)
        miniArtist.textColor = UIColor.white.withAlphaComponent(0.6)
        miniArtist.lineBreakMode = .byTruncatingTail
        miniArtist.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(miniArtist)

        miniPlayButton = UIButton(type: .system)
        // (84) 第 1 条：播放钮复原 (80) 形态（白字形、无圆
        // 底）；字形仍走 DeckGlyph82 现行临时套。
        // (87) 样片台：播放钮改 42 圆玻璃底（白 0.13）。
        // (93) B1：钮径 42→38、圆角随之 21→19。
        miniPlayButton.tintColor = .white
        miniPlayButton.backgroundColor = .clear
        // (95) 第 11 条：播放钮 46×46、圆角 23。
        // (96) C 项：字形 19→21（回控制台传输行口径）。
        miniPlayButton.layer.cornerRadius = 23
        miniPlayButton.setImage(DeckGlyph82.image(.play, pointSize: 21), for: .normal)
        miniPlayButton.translatesAutoresizingMaskIntoConstraints = false
        miniPlayButton.addTarget(self, action: #selector(miniPlayTapped), for: .touchUpInside)
        miniPlayButton.addTarget(self, action: #selector(miniPlayDown84), for: .touchDown)
        bar.addSubview(miniPlayButton)
        // (96) C 项：播放钮整钮毛玻璃盘撤除（port90 任务 14
        // 旧制）——与 prev/next/console 三钮统一为 A4 渐变面；
        // A4Chrome91 渐变层保留（下行）。
        // port91（任务 3）：台面播放/控制台钮换 A4 玻璃面。
        // (95) 第 11 条：A4 面圆角随钮同步 23。
        A4Chrome91.apply(to: miniPlayButton, cornerRadius: 23)

        // (96) C 项：prev/next/console 三钮改 DeckHitButton96
        // （40pt 视觉不动、命中扩到 44）；播放钮 46 不用。
        miniPrevButton = DeckHitButton96(type: .system)
        miniPrevButton.tintColor = .white
        // (95) 第 11 条：上一曲补 A4 玻璃面（圆角 20）、字形维持 19。
        miniPrevButton.layer.cornerRadius = 20
        miniPrevButton.setImage(DeckGlyph82.image(.prev, pointSize: 19), for: .normal)
        miniPrevButton.translatesAutoresizingMaskIntoConstraints = false
        miniPrevButton.addTarget(self, action: #selector(miniPrevTapped), for: .touchUpInside)
        miniPrevButton.addTarget(self, action: #selector(miniPrevDown84), for: .touchDown)
        bar.addSubview(miniPrevButton)
        A4Chrome91.apply(to: miniPrevButton, cornerRadius: 20)

        miniNextButton = DeckHitButton96(type: .system)
        miniNextButton.tintColor = .white
        // (95) 第 11 条：下一曲补 A4 玻璃面（圆角 20）、字形维持 19。
        miniNextButton.layer.cornerRadius = 20
        miniNextButton.setImage(DeckGlyph82.image(.next, pointSize: 19), for: .normal)
        miniNextButton.translatesAutoresizingMaskIntoConstraints = false
        miniNextButton.addTarget(self, action: #selector(miniNextTapped), for: .touchUpInside)
        miniNextButton.addTarget(self, action: #selector(miniNextDown84), for: .touchDown)
        bar.addSubview(miniNextButton)
        A4Chrome91.apply(to: miniNextButton, cornerRadius: 20)

        // (84) 第 1 条：模式钮/列表钮不上台面（职能由控
        // 制台承接），refreshMiniModeButton83/miniList
        // Tapped83 随之删除。

        // (82) 第 7/8 条：控制台入口（纯图标圆钮）＋双时
        // 间标签。(83) 第 6 条：入口移进度行右端、收小
        // 为 30 圆钮（同主页墙）。
        miniConsoleButton = DeckHitButton96(type: .system)
        // (87) 样片台：控制台钮与播放钮同式 42 圆玻璃底。
        // (93) B1：钮径 42→38、圆角随之 21→19。
        miniConsoleButton.backgroundColor = UIColor.white.withAlphaComponent(0.13)
        // (95) 第 11 条：控制台钮 40×40、圆角 20。
        // (96) C 项：控制台入口字形 20→19，全行字号收为
        // 播放 21 / 其余 19 两档。
        miniConsoleButton.layer.cornerRadius = 20
        miniConsoleButton.setImage(DeckGlyph82.image(.consoleNotes, pointSize: 19), for: .normal)
        miniConsoleButton.tintColor = .white
        miniConsoleButton.accessibilityLabel = "控制台"
        miniConsoleButton.translatesAutoresizingMaskIntoConstraints = false
        miniConsoleButton.addTarget(self, action: #selector(miniConsoleTapped82), for: .touchUpInside)
        miniConsoleButton.addTarget(self, action: #selector(miniConsoleDown84), for: .touchDown)
        bar.addSubview(miniConsoleButton)
        // port91（任务 3）：控制台入口钮 A4 玻璃面（字形已换
        // gen3 双音符上下对称，见 DeckGlyph82.consoleNotes）。
        // (95) 第 11 条：A4 面圆角随钮同步 20。
        A4Chrome91.apply(to: miniConsoleButton, cornerRadius: 20)

        // port90：主题四圆点整件撤除，台面右上不再显示主题点。

        miniTimeElapsed = UILabel()
        // (89) §3-6 对齐网页 ProgressBar：时间标签 10px 等宽。
        miniTimeElapsed.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        miniTimeElapsed.textColor = UIColor.white.withAlphaComponent(0.85)
        miniTimeElapsed.text = "0:00"
        // (95) 第 11 条：双时间标签两形态均隐藏（对象与
        // setMiniProgress 刷新保留、仅不可见）。
        miniTimeElapsed.isHidden = true
        miniTimeElapsed.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(miniTimeElapsed)
        miniTimeDuration = UILabel()
        miniTimeDuration.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        miniTimeDuration.textColor = UIColor.white.withAlphaComponent(0.85)
        miniTimeDuration.textAlignment = .right
        miniTimeDuration.text = "0:00"
        miniTimeDuration.isHidden = true
        miniTimeDuration.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(miniTimeDuration)

        // 播放列表图标已删（3.7 (60) 第 10 条）：顶部 chrome 的
        // miniQueueButton 整钮移除，设置齿轮位置不补位；队列入
        // 口保留点播台面板页签与命令面板，QueuePanelViewController
        // 本体保留。面包屑留痕确认新包在跑。
        Breadcrumbs.log("minibar.queue wallproto removed=(60)")

        // 进度拖动手柄区：盖住底部进度条并向上放宽到 20pt 好按。
        let seekHit = UIView()
        seekHit.backgroundColor = .clear
        seekHit.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(seekHit)
        // (96) E 项：seek 带降到钮下（同主页墙口径，见该处注释）。
        bar.insertSubview(seekHit, aboveSubview: progressTrack)
        miniSeekHit = seekHit
        let seekPan = UIPanGestureRecognizer(target: self, action: #selector(miniSeekPanned(_:)))
        seekHit.addGestureRecognizer(seekPan)
        // 进度带单击即时 seek（3.7 (61) 第 7 条区域分域，与主
        // 页墙同构）：seekHit 自带无 require 链的点按识别器，
        // 点按当下即跳点；台身单击/双击对本带落点只做分域跳过。
        let seekTap = UITapGestureRecognizer(target: self, action: #selector(miniSeekTapped(_:)))
        seekHit.addGestureRecognizer(seekTap)

        // 宽度按竖屏定版（3.7 (21)）：居中 + 宽度约束存引用，
        // viewDidLayoutSubviews 按 min(宽,高)−24 更新——横屏时
        // 即竖屏布局宽，左右留白，不再拉伸满宽；高度存引用供
        // 收起形态切换（70↔16）。
        miniBarWidthConstraint = bar.widthAnchor.constraint(
            equalToConstant: min(UIScreen.main.bounds.width, UIScreen.main.bounds.height) - 24)
        miniBarHeightConstraint = bar.heightAnchor.constraint(
            equalToConstant: MiniBarQuickRowView.expandedBarHeight)
        miniBarWidthConstraint?.isActive = true
        miniBarHeightConstraint?.isActive = true
        // (74) 轨道约束存引用（收起态换居中小横线，同主页墙）。
        // (82) 第 7 条：展开态轨道夹在双时间标签之间。
        // (95) 第 11 条：展开轨脱离时间标签夹锚、改锚台身
        // 两端；展开高 6→3（收起态由 setMiniBarForm
        // 切回居中短轨、原值不动）。
        // (96) E 项：轨两端按胶囊圆角内收 ±24（旧 ±20 在轨
        // 底 y 处恰顶圆弧边界，见 S4-1；24 留 ≈4pt 余量）。
        miniTrackLeadC = progressTrack.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 24)
        miniTrackTrailC = progressTrack.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -24)
        miniTrackHeightC = progressTrack.heightAnchor.constraint(equalToConstant: 3)
        Breadcrumbs.log("port89 deck=track6/time10x32 host=wall")
        Breadcrumbs.log("p93 deck host=wall")
        miniTrackCenterXC = progressTrack.centerXAnchor.constraint(equalTo: bar.centerXAnchor)
        // (83) 第 5 条：收起宽 134→140（量测对齐，同主页墙）。
        miniTrackWidthC = progressTrack.widthAnchor.constraint(equalToConstant: 140)
        // (77) ②⑤：底锚存引用、按形态切换——展开 −10（窗
        // 口爪印退役后无需再让位 −54）；收起 +31.5 使轨道
        // 中心与 home indicator 中心重合（账见
        // applyMiniBarBottom77）。先按展开值装配。
        miniBarBottomC = bar.bottomAnchor.constraint(
            equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10)
        NSLayoutConstraint.activate([
            bar.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            bar.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 12),
            bar.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -12),
            miniBarBottomC!,

            miniTrackLeadC!,
            miniTrackTrailC!,
            miniTrackHeightC!,
            fill.leadingAnchor.constraint(equalTo: progressTrack.leadingAnchor),
            fill.topAnchor.constraint(equalTo: progressTrack.topAnchor),
            fill.bottomAnchor.constraint(equalTo: progressTrack.bottomAnchor),
            fill.widthAnchor.constraint(equalTo: progressTrack.widthAnchor),

            // (96) E 项：把手纵向钳制——中心锚台底 −8（14pt
            // 把手底边 = 台底 −1，不露胶囊下沿；旧锚轨心时
            // 底边出台底 3.5pt，见 S4-1）。收起态台高 16 时
            // 中心同为 8，与轨心重合、无形态差。
            knob.centerYAnchor.constraint(equalTo: progressTrack.centerYAnchor),
            knob.widthAnchor.constraint(equalToConstant: 14),
            knob.heightAnchor.constraint(equalToConstant: 14),

            // (95) 第 11 条：封面 leading 11、40×40 圆。
            miniCover.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 11),
            miniCover.widthAnchor.constraint(equalToConstant: 40),
            miniCover.heightAnchor.constraint(equalToConstant: 40),

            // (95) 第 11 条：歌名 leading 封面 +10、trailing
            // 上限锚上一曲钮 leading −10（字号不动）。
            miniTitle.leadingAnchor.constraint(equalTo: miniCover.trailingAnchor, constant: 10),
            miniTitle.trailingAnchor.constraint(lessThanOrEqualTo: miniPrevButton.leadingAnchor, constant: -10),
            miniTitle.topAnchor.constraint(equalTo: miniCover.topAnchor, constant: 5),

            miniArtist.leadingAnchor.constraint(equalTo: miniTitle.leadingAnchor),
            miniArtist.trailingAnchor.constraint(equalTo: miniTitle.trailingAnchor),
            miniArtist.topAnchor.constraint(equalTo: miniTitle.bottomAnchor, constant: 2),

            // (95) 第 11 条：钮簇自右链式等距 8——控制台居
            // 最右（trailing −10、40×40），向左依次下一曲
            // （40×40）、播放（46×46、废 centerX 锚）、上
            // 一曲（40×40），间距恒 8。
            miniConsoleButton.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -10),
            miniConsoleButton.widthAnchor.constraint(equalToConstant: 40),
            miniConsoleButton.heightAnchor.constraint(equalToConstant: 40),

            miniNextButton.trailingAnchor.constraint(equalTo: miniConsoleButton.leadingAnchor, constant: -8),
            miniNextButton.widthAnchor.constraint(equalToConstant: 40),
            miniNextButton.heightAnchor.constraint(equalToConstant: 40),

            miniPlayButton.trailingAnchor.constraint(equalTo: miniNextButton.leadingAnchor, constant: -8),
            miniPlayButton.widthAnchor.constraint(equalToConstant: 46),
            miniPlayButton.heightAnchor.constraint(equalToConstant: 46),

            miniPrevButton.trailingAnchor.constraint(equalTo: miniPlayButton.leadingAnchor, constant: -8),
            miniPrevButton.widthAnchor.constraint(equalToConstant: 40),
            miniPrevButton.heightAnchor.constraint(equalToConstant: 40),

            // (86) 第 6 条：双时间距台框 16→28（三宿主一致）。
            miniTimeElapsed.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 28),
            miniTimeElapsed.centerYAnchor.constraint(equalTo: progressTrack.centerYAnchor),
            // (85) 审计四(b)：时间定宽 34→40（同主页墙）。
            miniTimeElapsed.widthAnchor.constraint(equalToConstant: 32),

            miniTimeDuration.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -28),
            miniTimeDuration.centerYAnchor.constraint(equalTo: progressTrack.centerYAnchor),
            miniTimeDuration.widthAnchor.constraint(equalToConstant: 32),

            // (95) 第 11 条：seek 命中带改锚轨道区——左右
            // 随轨道两端、bottom=台底（seek 行为不动）。
            // (96) E 项：命中带顶改轨顶 −22；实高 27pt
            // （22＋轨 3＋轨底 2），恢复 (82) 的 27pt 下限。
            miniSeekHit.leadingAnchor.constraint(equalTo: progressTrack.leadingAnchor),
            miniSeekHit.trailingAnchor.constraint(equalTo: progressTrack.trailingAnchor),
            miniSeekHit.topAnchor.constraint(equalTo: progressTrack.topAnchor, constant: -22),
            miniSeekHit.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
        ])
        // (95) 第 11 条：把手 leading 常量随半径 14/2 → −7
        // （setMiniProgress 的步进式 clamped×trackWidth−7 同值）。
        miniKnobLeading = knob.leadingAnchor.constraint(
            equalTo: progressTrack.leadingAnchor, constant: -7)
        miniKnobLeading?.isActive = true
        // (84) 第 1 条：主排纵向复原 (80)——封面与四钮同组
        // 居台中心 −5，两形态同值。
        // (87) 样片台两行版式：主行恒 −14（台高 84）。
        // port91（任务 4）：三行构成——封面走顶行、控制钮
        // 走中行。(93) B1：台高 112 重排偏移 −30/＋20 →
        // −28/＋17（顶留 9、行间隔 6/7、钮→轨 6），数组
        // 序与 setMiniBarForm 的逐项回写一一对应。
        // (95) 第 11 条：五件组纵向统一居中（常量恒 0，
        // setMiniBarForm 回写同步 0）。
        miniMainCenterY = [miniCover, miniPlayButton, miniPrevButton,
                           miniNextButton, miniConsoleButton].map {
            $0.centerYAnchor.constraint(equalTo: bar.centerYAnchor, constant: 0)
        }
        NSLayoutConstraint.activate(miniMainCenterY)
        // (82) 第 7 条：轨道纵锚制（展开）/底锚（收起）由
        // setMiniBarForm 互斥切换。(83) 第 6 条：展开锚改
        // 台底 −14（封面行退役），先按展开装配。
        // (84) 第 1 条：展开轨底锚复原 (80) 的 −7。
        // (87) 样片台：展开轨底锚 −9（进度行独立成行）。
        // (95) 第 11 条：展开轨底锚 −7→−2（贴胶囊下沿）。
        miniTrackTopC = progressTrack.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -DeckLayout82.expandedTrackBottomInset102)
        miniTrackTopC?.isActive = true
        miniTrackBottomConstraint = progressTrack.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -5.5)
        miniTrackBottomConstraint?.isActive = false
        fill.transform = CGAffineTransform(scaleX: 0, y: 1)

        // 长按切主题（13.5）：tap 须等长按落空才触发（短点按
        // 时触摸抬起即判长按失败）；seek 拖动不与长按互斥（长
        // 按静止触发时拖动尚未产生位移，松手至多以长按点 seek
        // 一次，与点按跳点同义）。
        // 单击/双击统一规格（3.7 (61) 第 7 条，与主页墙同构）：
        // 展开态单击 require(toFail:) 双击与长按两环；双击进
        // 歌曲详情页；收起态细条走独立无链识别器即时展开。
        // 三件启停按形态在 setMiniBarForm 同步。宠物层手势不
        // 经台身、4s 开启手势仍挂台身链外，均不受影响。
        let longPress = UILongPressGestureRecognizer(
            target: self, action: #selector(miniBarLongPressed(_:)))
        longPress.minimumPressDuration = 0.55
        deckSurface84.addGestureRecognizer(longPress)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(miniBarDoubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.require(toFail: longPress)
        deckSurface84.addGestureRecognizer(doubleTap)
        miniBarDoubleTapRecognizer = doubleTap
        let tap = UITapGestureRecognizer(target: self, action: #selector(miniBarTapped(_:)))
        tap.require(toFail: longPress)
        tap.require(toFail: doubleTap)
        deckSurface84.addGestureRecognizer(tap)
        miniBarTapRecognizer = tap
        let collapsedTap = UITapGestureRecognizer(target: self, action: #selector(miniBarCollapsedTapped(_:)))
        collapsedTap.isEnabled = false
        deckSurface84.addGestureRecognizer(collapsedTap)
        miniBarCollapsedTapRecognizer = collapsedTap
        // (74) 第 4 项兜底识别器（同主页墙）：与形态无关、
        // 恒启用、无 require 链，几何细条时先纠标志再展开。
        let agnosticTap74 = UITapGestureRecognizer(
            target: self, action: #selector(miniBarAgnosticTapped74(_:)))
        // (79) 第 7/13 条仲裁改造（头像当机日志定案）：本识
        // 别器原无 require 链且 cancelsTouchesInView 缺省
        // true——每次点按抬手必认领并整手取消台身触摸，单击
        // 识别器被 require(toFail: 双击) 扣住等裁定、等到的
        // 却是取消（mb.tch78 c 率 100%、locate 从未被调用）。
        // 改：不取消他人触摸＋等双击裁定落空才认领（收起态
        // 双击识别器禁用、require 立即满足，细条展开不迟滞）；
        // 几何兜底语义不变。
        agnosticTap74.cancelsTouchesInView = false
        agnosticTap74.require(toFail: doubleTap)
        // (84) 第 3 条：识别器改挂背景手势层＋(82) delegate
        // 豁免接线整套退役（同主页墙）。
        deckSurface84.addGestureRecognizer(agnosticTap74)

        applyMiniTheme()
        applyMiniBarSlots()
        // (95) 第 11 条构建尾自证（deck host 口径同 p93 deck 行）。
        Breadcrumbs.log("p98 deck cap h=\(Int(MiniBarQuickRowView.expandedBarHeight)) host=wall")
    }

    /// (74) 第 4 项本面定案：Miller (67) 录屏与 (74) 截图
    /// 两度实报的都是本面（曲目墙）细条点不开——(67) 取证
    /// C① 已判「同步态路径成立、疑标志/识别器启停失同步」
    /// （(63) 前科），(70) 只把几何自愈挂在出现边沿，页面
    /// 存续期再失同步仍复发；(72) 的 MiniBarSingleHost 只
    /// 仲裁「谁能动形态」、不经手命中与识别器启停，故没治
    /// 到这一层。本识别器以台体实际高度为真值分发，失同步
    /// 时先落 heal 面包屑纠正标志再展开，与 expand 内的
    /// minibar expand 行成对构成「点中→展开」自证。
    @objc private func miniBarAgnosticTapped74(_ gesture: UITapGestureRecognizer) {
        // (76) ⑤派发段认领旗（同 miniBarTapped 等各回调）。
        (miniBar as? MiniBarHitView)?.noteRecognizerClaimed()
        guard let bar = miniBar else { return }
        // (75) 死点留痕（同主页墙）：几何守卫拒绝不再静默。
        guard bar.bounds.height <= 20 else {
            Breadcrumbs.log("minibar.dead75 host=wallproto at=geom"
                + " h=\(Int(bar.bounds.height))")
            return
        }
        if !miniBarCollapsed {
            Breadcrumbs.log("minibar.hit host=wallproto heal=flag74")
            miniBarCollapsed = true
            miniPetStage?.barFormChanged(collapsed: true)
        }
        Breadcrumbs.log("minibar.hit host=wallproto via=agnostic74")
        expandMiniBar()
    }

    /// 点播台槽位应用（3.7 (50)）：按 MiniBarSlotSettings 显隐
    /// prev/next 两键（queue 已迁顶部 chrome，见 (53) H 修正）；隐藏时把该键宽度约束置 0，相对链
    /// 上的其余键与标题自动收拢补位（链间距 2pt 残留可忽略）。
    /// 宽度约束经按钮自身 constraints 反查（widthAnchor 常量
    /// 约束归按钮所有），不改构建期的约束块。收起态的 alpha/
    /// 交互名单含隐藏键也无妨：isHidden 恒压过 alpha 与命中。
    private func applyMiniBarSlots() {
        // (95) 第 11 条：胶囊台四钮一行（样片 deck-layout-a
        // 定版）——上一曲/下一曲回台面（盖过 (87) 撤下口
        // 径），恒可见、宽 40 与构建约束同值；槽位设置仍
        // 不再驱动台面两钮显隐。
        guard let prev = miniPrevButton, let next = miniNextButton else { return }
        applySlot(prev, visible: true, width: 40)
        applySlot(next, visible: true, width: 40)
        // queue 键已迁顶部 chrome 排（(53) H 修正），不再受台面
        // 槽位显隐管辖。
    }

    private func applySlot(_ button: UIButton, visible: Bool, width: CGFloat) {
        button.isHidden = !visible
        if let constraint = button.constraints.first(where: {
            $0.firstAttribute == .width && $0.secondItem == nil
        }) {
            constraint.constant = visible ? width : 0
        }
    }

    @objc private func miniBarSlotsChanged() {
        applyMiniBarSlots()
    }

    /// 进度填充与发光圆钮的唯一步进点：心跳、拖动、点按跳点都走
    /// 这里，保证填充比例与圆钮位置永远一致。主题层的积雪/
    /// 鲨鳍/流星头位也在此转喂，同源同步。
    private func setMiniProgress(_ fraction: Double) {
        let clamped = CGFloat(min(max(fraction, 0), 1))
        miniProgressFill.transform = CGAffineTransform(scaleX: clamped, y: 1)
        let trackWidth = miniProgressTrack.bounds.width
        if trackWidth > 0 {
            // (83) 把手 14pt 宽，领先常量按半宽居中。
            miniKnobLeading?.constant = clamped * trackWidth - 7
        }
        miniThemeLayer?.setFraction(Double(clamped))
        // (82) 第 7 条：双时间标签随进度同刷。
        let engine = PlaybackEngine.shared
        miniTimeElapsed?.text = HomeWallViewController.formatDeckTime82(engine.currentTime)
        miniTimeDuration?.text = HomeWallViewController.formatDeckTime82(engine.duration)
    }

    /// 主题应用（13.5）：主题层换装 + 圆点皮肤 + 填充色，只
    /// 动视觉，不碰播放/进度/手势分发。皮肤/填充/圆点的最终
    /// 落色经 refreshMiniProgressChrome 按当前形态收口——
    /// 收起态（(22) 去背景）走对比度兜底口径。
    private func applyMiniTheme() {
        miniThemeLayer?.apply(theme: miniTheme)
        refreshMiniProgressChrome()
        // (82) 第 7 条：字形与主题解耦（DeckGlyph82 单套）。
        refreshDeckIcons82()
    }

    /// (82) 第 7 条：台面字形回刷——仅播/停态（与主页墙
    /// 同构）。旧 DeckIconSet81 随旧台退役。
    private func refreshDeckIcons82() {
        guard miniPlayButton != nil else { return }
        miniPlayButton.setImage(
            DeckGlyph82.image(
                PlaybackEngine.shared.playbackState == .playing ? .pause : .play,
                // (96) C 项：播放字形回刷同步 21（回控制台口径，(95) 曾改 19）。
                pointSize: 21),
            for: .normal)
        A4Chrome91.rehangGlyph(of: miniPlayButton)
        // (84) 第 1 条：模式钮已撤下台面（同主页墙）。
    }

    /// (96) C 项：cov 自证＋p95 deck guard 由主页墙原样移植
    /// （host 标识改成本宿主 wallproto；串名 p94 deck render /
    /// p95 deck guard 不变）。其余实现与 HomeWall probeDeck-
    /// Render94 / probeDeckButton94 逐行同构，见彼处注释。
    private func probeDeckRender94() {
        let deckWin95 = miniPlayButton?.window != nil
        guard miniBarPresented, !miniBarCollapsed,
              miniPlayButton != nil, miniPlayButton.window != nil,
              miniPlayButton.bounds.width > 0 else {
            let pres95 = miniBarPresented ? 1 : 0
            let coll95 = miniBarCollapsed ? 1 : 0
            let win95 = deckWin95 ? 1 : 0
            let combo95 = "\(pres95),\(coll95),\(win95)"
            if !deckGuardLogged95.contains(combo95) {
                deckGuardLogged95.insert(combo95)
                Breadcrumbs.log("p95 deck guard pres=\(pres95)"
                    + " coll=\(coll95) win=\(win95) host=wallproto")
            }
            return
        }
        let playing = PlaybackEngine.shared.playbackState == .playing
        probeDeckButton94(miniPlayButton, btn: "play",
                          glyph: playing ? "pause" : "play",
                          kind: playing ? .pause : .play)
        probeDeckButton94(miniPrevButton, btn: "prev", glyph: "prev", kind: nil)
        probeDeckButton94(miniNextButton, btn: "next", glyph: "next", kind: nil)
        probeDeckButton94(miniConsoleButton, btn: "console", glyph: "console", kind: nil)
    }

    private func probeDeckButton94(_ button: UIButton?, btn: String,
                                   glyph: String, kind: DeckGlyph82.Kind?) {
        guard let button, button.bounds.width > 0 else { return }
        let key = "\(btn):\(glyph)"
        guard !deckRenderProbed94.contains(key) else { return }
        deckRenderProbed94.insert(key)
        let ivTop = button.imageView.map {
            button.subviews.last === $0
        } ?? false
        A4Chrome91.rehangGlyph(of: button)
        button.layoutIfNeeded()
        let imgNil = button.image(for: .normal) == nil
        let format = UIGraphicsImageRendererFormat()
        format.scale = UIScreen.main.scale
        let snapshot = UIGraphicsImageRenderer(
            bounds: button.bounds, format: format).image { _ in
            button.drawHierarchy(in: button.bounds, afterScreenUpdates: false)
        }
        let cov = DeckGlyph82.snapshotCenterCoverage(snapshot)
        var fb = 0
        if let kind, cov < 0.005,
           let filled = DeckGlyph82.filledFallbackImage(kind, pointSize: 21) {
            button.setImage(filled, for: .normal)
            A4Chrome91.rehangGlyph(of: button)
            fb = 1
        }
        Breadcrumbs.log("p94 deck render btn=\(btn) cov=\(Int(cov * 1000))"
            + " img=\(imgNil ? "nil" : "ok") sub=\(button.subviews.count)"
            + " ivtop=\(ivTop ? 1 : 0) fb=\(fb) host=wallproto")
    }

    // (84) 第 1 条：refreshMiniModeButton83 与 miniListTapped83 已删（同主页墙）。

    /// 进度填充与圆点配色的形态收口（3.7 (22) 立、(23) 修）：
    /// 展开态 = 主题口径（皮肤 + 主题填充色）；收起态背景已
    /// 移除、只留极淡底轨，填充改强色兜底（miniCollapsedFillColor）。
    /// 圆点皮肤 (22) 曾在收起态一并摘掉改白色发光点，Miller
    /// 真机否决（「花海小圆点就是一朵花」）——(23) 恢复：收
    /// 起态与展开态同款挂 knobSkinView，有皮肤时 knob 底色
    /// 转清、关发光阴影；无主题（皮肤为 nil）才用白色发光
    /// 点兜底。主题变更（包括收起态下经设置页变更）与形态
    /// 切换都经此重算（收起态切主题/切歌经 applyMiniTheme /
    /// setMiniBarForm 回到这里重挂皮肤）；进度本身仍由
    /// setMiniProgress 唯一驱动。
    private func refreshMiniProgressChrome() {
        miniKnobSkin?.removeFromSuperview()
        miniKnobSkin = nil
        // 圆点皮肤：13pt 贴图居中压在既有 9pt knob 框上（knob
        // 不裁剪、贴图溢出显示，中心仍与轨道头位对齐，原
        // leading 公式 -4.5 不变）；皮肤层不拦截触摸
        // （knobSkinView 内已置 isUserInteractionEnabled=false）。
        if let skin = MiniPlayerThemeLayer.knobSkinView(for: miniTheme) {
            skin.translatesAutoresizingMaskIntoConstraints = false
            miniProgressKnob.addSubview(skin)
            NSLayoutConstraint.activate([
                skin.centerXAnchor.constraint(equalTo: miniProgressKnob.centerXAnchor),
                skin.centerYAnchor.constraint(equalTo: miniProgressKnob.centerYAnchor),
                // (87) 样片花朵把手 17pt（原 13pt 皮肤放大）。
                skin.widthAnchor.constraint(equalToConstant: 17),
                skin.heightAnchor.constraint(equalToConstant: 17),
            ])
            miniKnobSkin = skin
        }
        // (84) 第 1 条：把手复原 (80) 口径（同主页墙）。
        if miniKnobSkin != nil {
            miniProgressKnob.backgroundColor = .clear
            miniProgressKnob.layer.shadowOpacity = 0
        } else {
            miniProgressKnob.backgroundColor = .white
            miniProgressKnob.layer.shadowOpacity = 0.9
        }
        // (99) 第 3 条③：(95) 花图恒保留＋回顶层逻辑已随花
        // 图本体一并摘除。
        if miniBarCollapsed {
            // (82) 第 5 条：收起态改系统白系（填充纯白、
            // 轨道白 35%），对齐 home indicator 观感。
            miniProgressFill.backgroundColor = .white
            miniProgressTrack.backgroundColor = UIColor.white.withAlphaComponent(0.35)
        } else {
            // (79) 第 2 条进度配色：全条统一一色。
            let singleColor = Self.miniFillColor(for: miniTheme)
            miniProgressFill.backgroundColor = singleColor
            miniProgressTrack.backgroundColor = singleColor
        }
    }

    /// 收起态填充兜底色：只星空改强金（展开态的淡金在无
    /// 背景时易糊），其余沿用展开态主题填充色。
    private static func miniCollapsedFillColor(for theme: MiniPlayerTheme) -> UIColor {
        switch theme {
        case .star: return UIColor(red: 1, green: 0.80, blue: 0.28, alpha: 1)
        default: return miniFillColor(for: theme)
        }
    }

    private static func miniFillColor(for theme: MiniPlayerTheme) -> UIColor {
        switch theme {
        case .meadow: return UIColor(red: 0.96, green: 0.72, blue: 0.25, alpha: 1)
        case .star: return UIColor(red: 1, green: 0.91, blue: 0.62, alpha: 1)
        default: return .white
        }
    }

    /// 特效总开关/主题变更（设置页开关或另一台长按）后同步。
    @objc private func miniPlayerThemeSettingsChanged() {
        // 生效值没变就不重应用（长按方会自收自己的通知，防
        // 背景图重复解码，13.5 审查低-5）。
        let eff = MiniPlayerTheme.effective
        guard eff != miniTheme else { return }
        miniTheme = eff
        applyMiniTheme()
    }

    /// 长按台身循环切主题（13.5）：按键区长按不切换（与点按
    /// 分发一致，按键只管切歌播停）；切换即落盘，两台下次
    /// 打开同主题。特效总开关关着时停用（设置页一键全关）。
    @objc private func miniBarLongPressed(_ gesture: UILongPressGestureRecognizer) {
        // 收起态不切主题（3.7 (21)）：细条只认点按展开。
        // (70) B2：(60) 的宠物域隔离门控随 4s 开启手势整套
        // 撤除——台身长按只剩切主题一职，宠物开关态不再
        // 影响本识别器。
        guard gesture.state == .began, let bar = miniBar, !miniBarCollapsed,
              MiniPlayerTheme.effectsEnabled else { return }
        (miniBar as? MiniBarHitView)?.noteRecognizerClaimed()
        let point = gesture.location(in: bar)
        if miniPlayButton.frame.contains(point)
            || miniPrevButton.frame.contains(point)
            || miniNextButton.frame.contains(point)
            || miniConsoleButton.frame.contains(point) { return }
        // 附加功能行已迁浮层（(60) 第 7 条）：浮层不在台身内，
        // 其触摸不进本识别器，旧上排豁免随之退役。
        miniTheme = miniTheme.next
        MiniPlayerTheme.stored = miniTheme
        applyMiniTheme()
        NotificationCenter.default.post(name: .foliaMiniPlayerThemeChanged, object: nil)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        resetMiniIdleTimer()
    }

    // (84) 第 3 条：四钮 touchDown 见证（同主页墙）。
    @objc private func miniPlayDown84() {
        Tap84.log(host: "wallproto", btn: "play", ev: "down", view: miniPlayButton)
    }

    @objc private func miniPrevDown84() {
        Tap84.log(host: "wallproto", btn: "prev", ev: "down", view: miniPrevButton)
    }

    @objc private func miniNextDown84() {
        Tap84.log(host: "wallproto", btn: "next", ev: "down", view: miniNextButton)
    }

    @objc private func miniConsoleDown84() {
        Tap84.log(host: "wallproto", btn: "console", ev: "down", view: miniConsoleButton)
    }

    @objc private func miniPlayTapped() {
        Tap84.log(host: "wallproto", btn: "play", ev: "up", view: miniPlayButton)
        DeckTap82.log(host: "wall", zone: "play", view: miniPlayButton)
        resetMiniIdleTimer()
        PlaybackEngine.shared.togglePlayPause()
    }

    @objc private func miniPrevTapped() {
        Tap84.log(host: "wallproto", btn: "prev", ev: "up", view: miniPrevButton)
        DeckTap82.log(host: "wall", zone: "prev", view: miniPrevButton)
        resetMiniIdleTimer()
        stickerNoteTrackChangeTap()
        QueueManager.shared.playPrevious()
    }

    @objc private func miniNextTapped() {
        Tap84.log(host: "wallproto", btn: "next", ev: "up", view: miniNextButton)
        DeckTap82.log(host: "wall", zone: "next", view: miniNextButton)
        resetMiniIdleTimer()
        stickerNoteTrackChangeTap()
        QueueManager.shared.playNext(manual: true)
    }

    /// (82) 第 8 条：控制台入口——升起 ConsolePanel82。
    @objc private func miniConsoleTapped82() {
        Tap84.log(host: "wallproto", btn: "console", ev: "up", view: miniConsoleButton)
        DeckTap82.log(host: "wall", zone: "console", view: miniConsoleButton)
        resetMiniIdleTimer()
        ConsolePanel82.present(from: self)
    }

    /// (82) 第 9 条：灯光广播收口——开灯对角波浪点亮、
    /// 关灯即时压暗。
    @objc private func wallLightChanged82() {
        WallLight82.applyToVisibleCells(in: collectionView, wave: WallLight82.isOn)
    }

    /// 台面单击分发（曲目墙版，3.7 (61) 第 7 条规格＋(62)
    /// 尾波第 5 组手势合并）：本识别器已 require(toFail:)
    /// 双击与 0.55s 长按，触发即「双击失败后的单击」。按键
    /// 各自处理；进度带落点分域跳过（seek 已由 seekHit 自
    /// 带识别器即时完成，见 miniSeekTapped）；**封面区单击
    /// ＝回封面播放页（locateCurrentTrack 定位并展开正在播
    /// 放的卡）**，台身空白/标题区维持浮层开关（已开＝收
    /// 起、不重出；未开＝呼出）。双击仍进详情
    /// （miniBarDoubleTapped），识别器组与 require 链零改动。
    /// 注：宠物占位区的点按被宠物识别器整组接走，永远到不
    /// 了台身——双击须落在台身空白/封面/标题区（验收口径）。
    @objc private func miniBarTapped(_ gesture: UITapGestureRecognizer) {
        (miniBar as? MiniBarHitView)?.noteRecognizerClaimed()
        guard let bar = miniBar else { return }
        // 收起态点按本应走无链的 collapsedTap 即时展开；此处
        // 仅作识别器启停万一失同步时的兜底。
        // (63) 第 2 条几何自愈（与主页墙同构）：标志说展开但
        // 几何已是细条高（≤20）＝形态失同步，先按几何纠正
        // 标志再走既有展开流程，同步时行为不变。
        if miniBarCollapsed || bar.bounds.height <= 20 {
            if !miniBarCollapsed {
                Breadcrumbs.log("minibar.form host=wallproto heal=geom"
                    + " h=\(Int(bar.bounds.height)) flag=0")
                miniBarCollapsed = true
            }
            expandMiniBar()
            return
        }
        // 完整形态的任何点按都算操作，重置无操作计时。
        resetMiniIdleTimer()
        let point = gesture.location(in: bar)
        if miniPlayButton.frame.contains(point)
            || miniPrevButton.frame.contains(point)
            || miniNextButton.frame.contains(point)
            || miniConsoleButton.frame.contains(point) { return }
        // (97) 第 8 条：定位区扩为身份簇（封面＋标题＋歌手）
        // 并前置——旧判定只认标题文字帧，点封面落空走控制
        // 台、定位从未触发（与主页墙同修）；命中落 p97 自
        // 证，下游 locate82/locate86 续证。
        if miniCover.frame.contains(point)
            || miniTitle.frame.contains(point)
            || miniArtist.frame.contains(point) {
            Breadcrumbs.log("p97 locate tap host=wall")
            // (82) 第 3 条：与主页墙统一语义落痕——本墙有
            // 当前曲即本墙定位（via=self）。
            if let currentId = PlaybackEngine.shared.currentTrack?.id {
                Breadcrumbs.log("locate82 host=wall via=self id=\(currentId)")
            }
            Breadcrumbs.log("minibar.tap host=wallproto zone=cover action=locate")
            locateCurrentTrack()
            return
        }
        // 进度带分域（标题优先于进度带，与旧封面分发序一致）。
        if miniSeekHit.frame.contains(point), !miniTitle.frame.contains(point) {
            Breadcrumbs.log("minibar.tap host=wallproto zone=seekband action=skip")
            return
        }
        // (82) 第 8 条：台身空白单击改开控制台面板（旧浮
        // 层退役为入口，与主页墙同修）。
        if let bar = miniBar { DeckTap82.log(host: "wall", zone: "body", view: bar) }
        ConsolePanel82.present(from: self)
        Breadcrumbs.log("minibar.tap host=wallproto action=console82")
    }

    /// 台面双击分发（曲目墙版，3.7 (61) 第 7 条）：双击进歌
    /// 曲详情页——用本宿主既有路径 openNativeStageFromWall；
    /// 封面同规格参与。进度带分域：双击落带内不触发详情
    /// （每击已由 seekHit 识别器即时 seek）；按键区自理。
    /// 宠物占位区双击被宠物识别器接走、到不了台身。
    @objc private func miniBarDoubleTapped(_ gesture: UITapGestureRecognizer) {
        // (83) 第 2 条取证：双击全路径同步落盘（同主页墙）。
        DblTap83.step("wall", "recv")
        (miniBar as? MiniBarHitView)?.noteRecognizerClaimed()
        guard let bar = miniBar, !miniBarCollapsed else {
            DblTap83.step("wall", "guardform")
            return
        }
        resetMiniIdleTimer()
        let point = gesture.location(in: bar)
        if miniPlayButton.frame.contains(point)
            || miniPrevButton.frame.contains(point)
            || miniNextButton.frame.contains(point)
            || miniConsoleButton.frame.contains(point) {
            DblTap83.step("wall", "skipbtn")
            return
        }
        if miniSeekHit.frame.contains(point), !miniTitle.frame.contains(point), !miniCover.frame.contains(point), !miniArtist.frame.contains(point) {
            Breadcrumbs.log("minibar.doubletap host=wallproto zone=seekband action=skip")
            DblTap83.step("wall", "skipseek")
            return
        }
        Breadcrumbs.log("minibar.doubletap host=wallproto action=stage")
        // (63) DS R63 B0：分发边界同步落盘（同主页墙）。
        Breadcrumbs.logSync("tap.dispatch host=wallproto")
        DblTap83.arm("wall")
        DblTap83.step("wall", "call")
        openNativeStageFromWall()
    }

    /// 收起态细条单击（3.7 (61) 第 7 条，与主页墙同构）：独
    /// 立识别器、无任何 require 链，点按即时展开。
    @objc private func miniBarCollapsedTapped(_ gesture: UITapGestureRecognizer) {
        (miniBar as? MiniBarHitView)?.noteRecognizerClaimed()
        guard miniBarCollapsed else {
            Breadcrumbs.log("minibar.dead75 host=wallproto at=flag")
            return
        }
        Breadcrumbs.log("minibar.tap host=wallproto collapsed=1 action=expand")
        // (77) ⑥派发环自证：与 claim77（认领）/minibar
        // .expand（展开）三环同轴对位。
        Breadcrumbs.log("minibar.disp77 host=wallproto via=tap")
        expandMiniBar()
    }

    /// 进度带单击即时 seek（3.7 (61) 第 7 条，与主页墙同
    /// 构）：seekHit 自带识别器、无 require 链，触发即跳点
    /// （比例按轨道实际帧算——13.3 口径，点按跳点本为治
    /// 「没办法拖进度」反馈而设）。封面重叠落点归封面规格；
    /// 按键区自理；收起态不 seek。
    @objc private func miniSeekTapped(_ gesture: UITapGestureRecognizer) {
        (miniBar as? MiniBarHitView)?.noteRecognizerClaimed()
        guard let bar = miniBar, !miniBarCollapsed else { return }
        resetMiniIdleTimer()
        let point = gesture.location(in: bar)
        if miniPlayButton.frame.contains(point)
            || miniPrevButton.frame.contains(point)
            || miniNextButton.frame.contains(point)
            || miniConsoleButton.frame.contains(point) { return }
        // (97) 第 8 条：身份簇不 seek（同主页墙）。
        if miniCover.frame.contains(point)
            || miniTitle.frame.contains(point)
            || miniArtist.frame.contains(point) { return }
        guard miniSeekHit.frame.contains(point) else { return }
        let track = miniProgressTrack.frame
        let engine = PlaybackEngine.shared
        guard track.width > 0, engine.duration > 0 else { return }
        let fraction = min(max((point.x - track.minX) / track.width, 0), 1)
        setMiniProgress(Double(fraction))
        engine.seek(to: Double(fraction) * engine.duration)
        Breadcrumbs.log("minibar.seek host=wallproto via=seek-tap")
    }

    /// (76) 三识别器启停位（与 minibar.form 的 recog= 同
    /// 序：单击/双击/收起单击），派发段见证行内联用。
    private func miniTapBits() -> String {
        "\((miniBarTapRecognizer?.isEnabled ?? false) ? 1 : 0)"
            + "\((miniBarDoubleTapRecognizer?.isEnabled ?? false) ? 1 : 0)"
            + "\((miniBarCollapsedTapRecognizer?.isEnabled ?? false) ? 1 : 0)"
    }

    /// 点按识别器组按形态启停（3.7 (61) 第 7 条，与主页墙同
    /// 构）：全部形态切换都经 setMiniBarForm 收口到这里。
    private func syncMiniBarTapRecognizers(collapsed: Bool) {
        miniBarTapRecognizer?.isEnabled = !collapsed
        miniBarDoubleTapRecognizer?.isEnabled = !collapsed
        miniBarCollapsedTapRecognizer?.isEnabled = collapsed
    }

    /// 进度拖动（13.1）：拖动中只更新填充，松手才 seek（防拖动
    /// 途中连环跳秒）；轻点进度区同样跳到该位置。终结状态先复位
    /// 拖动标记再走任何守卫——拖动途中切歌使 duration 归零时，
    /// 守卫先行会让标记永不复位、进度填充从此冻结（独立审查中-2）。
    /// 封面/按键的上沿落在命中带里，那里起手不抢手势（低-3）。
    @objc private func miniSeekPanned(_ gesture: UIPanGestureRecognizer) {
        if gesture.state == .began {
            (miniBar as? MiniBarHitView)?.noteRecognizerClaimed()
        }
        guard miniSeekHit != nil, miniBar != nil else { return }
        let engine = PlaybackEngine.shared
        // 比例按轨道实际帧算（13.3）：轨道左右各内缩 24pt（(96) E 项由 20 内收），按整条
        // 台面宽算会让拖动位置与填充对不上。轨道尚未布局（宽为 0）
        // 时整体不处理：算不出比例硬走流程会把填充清零、松手把歌
        // 跳回开头（13.3 独立审查低-1）；终结态仍先复位拖动标记。
        let barPoint = gesture.location(in: miniBar)
        let track = miniProgressTrack.frame
        guard track.width > 0 else {
            if gesture.state == .ended || gesture.state == .cancelled
                || gesture.state == .failed {
                miniSeekDragging = false
                resetMiniIdleTimer()
            }
            return
        }
        let fraction = min(max((barPoint.x - track.minX) / track.width, 0), 1)
        switch gesture.state {
        case .began:
            // 收起态不响应拖动（3.7 (21)）：细条只认点按展开。
            if miniBarCollapsed { return }
            if miniTitle.frame.contains(barPoint)
                || miniCover.frame.contains(barPoint)
                || miniArtist.frame.contains(barPoint)
                || miniPlayButton.frame.contains(barPoint)
                || miniPrevButton.frame.contains(barPoint)
                || miniNextButton.frame.contains(barPoint)
                || miniConsoleButton.frame.contains(barPoint) { return }
            guard engine.duration > 0 else { return }
            miniSeekDragging = true
            // 拖动期间挂起无操作计时（3.7 (21)），松手后重置。
            cancelMiniIdleTimer()
            setMiniProgress(Double(fraction))
        case .changed:
            guard miniSeekDragging else { return }
            setMiniProgress(Double(fraction))
        case .ended:
            guard miniSeekDragging else { return }
            miniSeekDragging = false
            resetMiniIdleTimer()
            guard engine.duration > 0 else { return }
            engine.seek(to: Double(fraction) * engine.duration)
        case .cancelled, .failed:
            miniSeekDragging = false
            resetMiniIdleTimer()
        default:
            break
        }
    }

    /// 迷你台显隐边沿动画（3.7 (20)，audit-3720 §三规格；与
    /// 主页墙同构）：只认 miniBarPresented 的 false↔true 边沿
    /// ——内容刷新（播/停、切歌）每次都走 refreshMiniBar，但
    /// 动画只在 currentTrack nil→非 nil（入场）与非 nil→nil
    /// （退场）时播。入场：alpha 0→1 + 自下方 16pt 升起回落 +
    /// 缩放 0.98→1，系统弹簧 0.65s/damping 0.88；台面毛玻璃
    /// effect 从 nil 在同一段动画里渐入（系统交叉淡化）——
    /// 玻璃「显影」即像画慢慢铺开；封面以 0.05s 延迟做
    /// 0.92→1 次级缩放。退场对称：0.28s 淡出 + 下沉 8pt，
    /// 完成后才置 hidden。Reduce Motion 时降级为纯 alpha
    /// 淡化（0.2s、无位移缩放、effect 直接置位）。
    private func setMiniBarVisible(_ visible: Bool) {
        guard let bar = miniBar else { return }
        miniThemeLayer?.setBarVisible(visible)
        guard visible != miniBarPresented else { return }
        miniBarPresented = visible
        // 显隐边沿留痕（3.7 (29)）：guard 已保证 visible 与旧值
        // 相反，old 即 !visible；附当时宠物开关值便于对账。
        Breadcrumbs.log("minibar.visibility.edge requested=\(visible)"
            + " old=\(!visible) new=\(visible)"
            + " miniPets=\(StickerSettings.miniPetsEnabled)")
        miniPetStage?.barPresentationChanged(visible)
        if visible {
            // 形态复位（3.7 (21)）：收起态不跨显隐周期残留——
            // 每次出现先完整形态，再起无操作计时。
            if miniBarCollapsed { resetMiniBarFormInstant() }
            resetMiniIdleTimer()
        } else {
            cancelMiniIdleTimer()
            // 台退场时浮层立即收起（(60) 第 7 条），不许悬空残留。
            hideMiniQuickRowOverlay(reason: "bar-hidden")
        }
        bar.layer.removeAllAnimations()
        if visible {
            if FoliaMotion62.reduced(.microEffects) {
                miniBlurView?.effect = UIBlurEffect(style: .systemUltraThinMaterialDark)
                bar.transform = .identity
                bar.isHidden = false
                UIView.animate(withDuration: 0.2, animations: {
                    bar.alpha = 1
                })
                return
            }
            bar.alpha = 0
            bar.transform = CGAffineTransform(translationX: 0, y: 16)
                .scaledBy(x: 0.98, y: 0.98)
            miniBlurView?.effect = nil
            bar.isHidden = false
            miniCover.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
            miniCover.alpha = 0
            UIView.animate(withDuration: 0.65, delay: 0,
                           usingSpringWithDamping: 0.88, initialSpringVelocity: 0.15,
                           options: [.curveEaseOut, .allowUserInteraction]) {
                bar.alpha = 1
                bar.transform = .identity
                self.miniBlurView?.effect = UIBlurEffect(style: .systemUltraThinMaterialDark)
            }
            UIView.animate(withDuration: 0.65, delay: 0.05,
                           usingSpringWithDamping: 0.88, initialSpringVelocity: 0.15,
                           options: [.curveEaseOut, .allowUserInteraction]) {
                self.miniCover.transform = .identity
                self.miniCover.alpha = 1
            }
        } else {
            let duration = FoliaMotion62.reduced(.microEffects) ? 0.2 : 0.28
            UIView.animate(withDuration: duration, delay: 0,
                           options: [.curveEaseIn, .beginFromCurrentState], animations: {
                bar.alpha = 0
                if !FoliaMotion62.reduced(.microEffects) {
                    bar.transform = CGAffineTransform(translationX: 0, y: 8)
                }
            }, completion: { [weak self] _ in
                // 已被重入打断（逻辑态已翻回）则不落 hidden。
                guard let self, !self.miniBarPresented else { return }
                bar.isHidden = true
                bar.transform = .identity
                // 退场落定时形态静默复位（3.7 (21)）：下次出现
                // 必是完整形态（与出现边沿的复位双保险）。
                self.resetMiniBarFormInstant()
            })
        }
    }

    // MARK: - 迷你台收起（3.7 (21)：5 秒无操作自动收成进度条，与主页墙同构）

    /// 无操作收起延迟（Miller 17:01 定：5 秒）。
    private static let miniIdleCollapseDelay: TimeInterval = 5

    /// 重置无操作计时：在场、完整形态、非拖动中才起 5 秒倒
    /// 计时；任何对台的操作（点按/按键/长按切主题/seek 结束/
    /// 切歌/回墙）都经这里续命。
    private func resetMiniIdleTimer() {
        miniIdleWorkItem?.cancel()
        miniIdleWorkItem = nil
        // 浮层与台闲置同钟（(60) 第 7 条）：浮层在显时顺延其
        // 5 秒自动收起（与台收起同一时刻落点）。
        if miniQuickRowOverlay?.isShown == true {
            scheduleMiniQuickRowAutoHide()
        }
        guard miniBarPresented, !miniBarCollapsed, !miniSeekDragging else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.collapseMiniBarIdle()
        }
        miniIdleWorkItem = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + Self.miniIdleCollapseDelay, execute: work)
    }

    private func cancelMiniIdleTimer() {
        miniIdleWorkItem?.cancel()
        miniIdleWorkItem = nil
    }

    /// 收成细进度条：同位置同宽，高度 70→16、轨道居中，封面/
    /// 标题/歌手/按键淡出且按键禁交互；背景全去（3.7 (22)：
    /// 主题层/毛玻璃/玻璃高光隐藏），只保留轨道（极淡底轨）
    /// + 填充 + 发光圆点，由 setMiniProgress 继续步进。系统
    /// 弹簧 0.5s；Reduce Motion 降级为仅 alpha 淡化、几何
    /// 瞬时切换。
    private func collapseMiniBarIdle() {
        // (72) 单宿主仲裁：非最前宿主不许动形态（防双宿主同动）。
        guard MiniBarSingleHost.shared.isActive("wallproto") else { return }
        guard miniBarPresented, !miniBarCollapsed, !miniSeekDragging,
              let bar = miniBar else { return }
        miniBarCollapsed = true
        miniPetStage?.barFormChanged(collapsed: true)
        cancelMiniIdleTimer()
        // 台收成细条时浮层同钟收起（(60) 第 7 条）。
        hideMiniQuickRowOverlay(reason: "idle")
        Breadcrumbs.log("minibar collapse idle")
        setMiniBarContentsInteractive(false)
        if FoliaMotion62.reduced(.microEffects) {
            stopMiniBarMorph119()
            setMiniBarForm(collapsed: true)
            UIView.animate(withDuration: 0.2) { self.setMiniBarContentsAlpha(0) }
            return
        }
        animateMiniBarMorph119(collapsed: true, bar: bar)
    }

    /// 恢复完整形态（点细条/切歌触发）并重新计时。
    private func expandMiniBar() {
        // (72) 单宿主仲裁（同 collapseMiniBarIdle）。
        // (75) 死点留痕：仲裁拒绝不再静默。
        guard MiniBarSingleHost.shared.isActive("wallproto") else {
            Breadcrumbs.log("minibar.dead75 host=wallproto at=arb")
            return
        }
        guard miniBarCollapsed, let bar = miniBar else {
            resetMiniIdleTimer()
            return
        }
        miniBarCollapsed = false
        miniPetStage?.barFormChanged(collapsed: false)
        Breadcrumbs.log("minibar expand")
        setMiniBarContentsInteractive(true)
        if FoliaMotion62.reduced(.microEffects) {
            stopMiniBarMorph119()
            setMiniBarForm(collapsed: false)
            UIView.animate(withDuration: 0.2) { self.setMiniBarContentsAlpha(1) }
        } else {
            animateMiniBarMorph119(collapsed: false, bar: bar)
        }
        resetMiniIdleTimer()
    }

    /// (119) ② 形态 morph 执行体（与主页墙同构）：约束动
    /// 画＋壳层 alpha＋内容分段窗口挂同一条可打断
    /// UIViewPropertyAnimator（0.5s／damping 0.85）；在飞
    /// 反向调用先 stopAnimation(true) 停当前演示态再续跑
    /// （进度接续）。宠物地面逐帧读台子演示层帧（既有
    /// MiniBarPetStage 通路），自动同曲线同时长跟随；
    /// barFormChanged 离散切态保留原调用点不动。
    private func animateMiniBarMorph119(collapsed: Bool, bar: UIView) {
        if let running = miniMorphAnimator119, running.isRunning {
            running.stopAnimation(true)
            Breadcrumbs.log("p119 deck morph host=wall takeover=1")
        }
        miniMorphAnimator119 = nil
        Breadcrumbs.log("p119 deck morph host=wall start"
            + " collapsed=\(collapsed ? 1 : 0) pet=link")
        miniMorphInFlight119 = true
        let e: CGFloat = collapsed ? 0 : 1
        let animator = UIViewPropertyAnimator(duration: 0.5, dampingRatio: 0.85) {
            self.setMiniBarForm(collapsed: collapsed)
            bar.superview?.layoutIfNeeded()
        }
        animator.addAnimations({
            DeckMorph119.applyCover(expandedness: e, views: [self.miniCover])
        }, delayFactor: DeckMorph119.segmentDelay(
            collapsing: collapsed, window: DeckMorph119.coverWindow))
        animator.addAnimations({
            DeckMorph119.applyMeta(expandedness: e,
                                   views: [self.miniTitle, self.miniArtist,
                                           self.miniTimeElapsed, self.miniTimeDuration])
        }, delayFactor: DeckMorph119.segmentDelay(
            collapsing: collapsed, window: DeckMorph119.metaWindow))
        animator.addAnimations({
            DeckMorph119.applyButtons(expandedness: e,
                                      views: [self.miniPlayButton, self.miniPrevButton,
                                              self.miniNextButton, self.miniConsoleButton])
        }, delayFactor: DeckMorph119.segmentDelay(
            collapsing: collapsed, window: DeckMorph119.buttonWindow))
        animator.addCompletion { [weak self] position in
            guard let self else { return }
            self.miniMorphInFlight119 = false
            if self.miniMorphAnimator119 === animator {
                self.miniMorphAnimator119 = nil
            }
            if position == .end {
                self.shellHider118.settleProgress119(
                    hidden: collapsed,
                    layers: [self.miniThemeLayer, self.miniBlurView,
                             self.miniRimLight, self.miniGlassTint],
                    host: "wall")
                Breadcrumbs.log("p119 deck morph host=wall settle"
                    + " collapsed=\(collapsed ? 1 : 0)")
            }
        }
        miniMorphAnimator119 = animator
        animator.startAnimation()
    }

    /// (119) ② 在飞 morph 即时停机（减动效/边沿复位前）。
    private func stopMiniBarMorph119() {
        if let running = miniMorphAnimator119, running.isRunning {
            running.stopAnimation(true)
            Breadcrumbs.log("p119 deck morph host=wall takeover=stop")
        }
        miniMorphAnimator119 = nil
        miniMorphInFlight119 = false
    }

    /// 形态几何（高度/轨道底距/圆角）：在动画块内调用即随
    /// 动画走；显隐边沿复位与 Reduce Motion 时在动画块外
    /// 直接置位即瞬时生效。
    /// 形态/几何出现边沿重同步（3.7 (70) B3）：(63) 自愈只
    /// 挂 miniBarTapped——标志=展开、几何=细条的失同步态
    /// 下，收起态单击识别器已被 sync 关掉，点按落进展开
    /// 链的双击/长按判定里出不来、根本到不了自愈点（取证
    /// uitaps C① 候选机制，拼贴墙细条点不开）。本方法把
    /// 同一几何判读前移到出现边沿：以 bar 实际高度为真值
    /// （≤20＝细条；≥展开高−4＝展开；中间值是动画中途帧，
    /// 不干预），与标志不符时落 heal=geom、纠正标志并经
    /// setMiniBarForm 收口（识别器启停随之重同步、
    /// minibar.form 面包屑 recog= 三位同行落盘，供下次日
    /// 志一行定案）。首帧未布局（高=0）跳过、不误判。
    private func resyncMiniBarFormToGeometry70() {
        guard let bar = miniBar else { return }
        let height = bar.bounds.height
        guard height > 0 else { return }
        let settledCollapsed = height <= 20
        let settledExpanded = height >= MiniBarQuickRowView.expandedBarHeight - 4
        guard settledCollapsed || settledExpanded else { return }
        let geometryCollapsed = settledCollapsed
        guard geometryCollapsed != miniBarCollapsed else { return }
        Breadcrumbs.log("minibar.form host=wallproto heal=geom"
            + " h=\(Int(height)) flag=\(miniBarCollapsed ? 1 : 0) edge=appear")
        miniBarCollapsed = geometryCollapsed
        setMiniBarForm(collapsed: geometryCollapsed)
    }

    /// (77) ②底锚按形态落位：展开 −10（窗口爪印退役、不
    /// 再让位）；收起与 home indicator 严丝合缝重合——几
    /// 何账（iPhone 14 Pro）：安全区底 34、indicator
    /// 134×5、底边距屏底 ≈8、中心在屏底上方 ≈10.5；收起
    /// 轨道中心 = 台底 −8（台高 16、轨底 −5.5、轨高 5）。
    /// 台底锚（相对安全区底）C 使轨道中心落 indicator 中
    /// 心：C = 34 − 10.5 + 8 = +31.5。无 indicator 机型
    /// （安全区底 0）回落 −10 防台身出屏。宠物层按
    /// bar.frame 跟随（MiniBarPetStage.syncFrame），落位
    /// 变更自动带宠物、无需另动。
    /// (78) 第 1 条修正（与主页同账）：收起 31.5→24.5，整
    /// 条上抬 7pt——轨道带升至屏底上方 15–20，系统小白线
    /// （8–13）只落条身下部空白边距、不压轨道与宠物。
    /// (83) 第 5 条量测盖过：Miller 截图像素实测系统横线
    /// 带＝屏底上方 8–13pt，我方轨须与之逐项重合——容器
    /// 底距改公式 inset − 2.5（竖屏 34→31.5、横屏 21→
    /// 18.5），轨带（容器底 −5.5、高 5）恰落 8–13。(78)
    /// 「留空白边距」口径就此退役。
    private func applyMiniBarBottom77(collapsed: Bool) {
        guard let bottomC = miniBarBottomC else { return }
        let inset = view.window?.safeAreaInsets.bottom
            ?? view.safeAreaInsets.bottom
        // (84) 第 2 条：改回 (80) 形态公式（同主页墙）。
        bottomC.constant = collapsed
            ? DeckLayout84.collapsedBottomConstant(safeAreaBottom: inset) : -10
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        applyMiniBarBottom77(collapsed: miniBarCollapsed)
    }

    private func setMiniBarForm(collapsed: Bool) {
        // (72) 形态收口同步共享旗标（单宿主交接的对齐源）。
        MiniBarSingleHost.shared.sharedCollapsed = collapsed
        applyMiniBarBottom77(collapsed: collapsed)
        (miniBar as? MiniBarHitView)?.isCollapsedForm = collapsed
        miniBarHeightConstraint?.constant = collapsed ? 16 : MiniBarQuickRowView.expandedBarHeight
        // (84) 第 1 条：主排纵向复原 (80)——两形态恒同值。
        // (87) 样片台两行版式：恒 −14（台高 84）。
        // port91（任务 4）：三行位恒定。(93) B1：偏移 −28/＋17。
        // (95) 第 11 条：五件组两形态恒居中 0（与构建同值）。
        for constraint in miniMainCenterY {
            constraint.constant = 0
        }
        // (74) 第 5 项小横线（同主页墙口径）：收起态轨道换
        // 居中 134×5 小横线、圆点收起；台体容器与命中带不
        // 动。底距 −5.5 使 5pt 线在 16pt 容器内居中。展开
        // 侧底锚常量与 miniTrackTopC 同步 −2（该约束展开
        // 态未激活、仅账面一致）。
        miniTrackBottomConstraint?.constant = collapsed ? -5.5 : -DeckLayout82.expandedTrackBottomInset102
        // (81) 第 1 条两态口径（盖过 (79) 的恒 134，与主
        // 页墙同账）：收起态居中 134×5 短轨；展开态还原
        // 台内全宽长 seek 轨（lead/trail ±24（(96) E 项
        // 由 ±20 内收）、高 6、圆角
        // 3，(89) 对齐网页轨道高）。花朵圆点把手两态恒在场。
        if collapsed {
            miniTrackLeadC?.isActive = false
            miniTrackTrailC?.isActive = false
            miniTrackCenterXC?.isActive = true
            miniTrackWidthC?.isActive = true
            // (99) 第 3 条②：收起条几何单一常量源（同主页
            // 墙，DeckLayout82）。
            miniTrackHeightC?.constant = DeckLayout82.collapsedTrackHeight
            miniProgressTrack.layer.cornerRadius = DeckLayout82.collapsedCornerRadius
            // (82) 第 7 条：收起态轨道换底锚（顶锚撤）。
            miniTrackTopC?.isActive = false
            miniTrackBottomConstraint?.isActive = true
        } else {
            miniTrackCenterXC?.isActive = false
            miniTrackWidthC?.isActive = false
            miniTrackLeadC?.isActive = true
            miniTrackTrailC?.isActive = true
            // (95) 第 11 条：展开轨高 3、圆角 1.5。
            miniTrackHeightC?.constant = 3
            miniProgressTrack.layer.cornerRadius = 1.5
            // (82) 第 7 条：展开态轨道换顶锚（底锚撤）。
            miniTrackBottomConstraint?.isActive = false
            miniTrackTopC?.isActive = true
        }
        // (77) ②③：四主题小圆点恢复收起态在场——(74) 细
        // 条改素线时以 isHidden=collapsed 误删；皮肤在
        // refreshMiniProgressChrome 两形态同挂，圆点本体
        // 两形态恒可见（(22)/(23) 旧制：13pt 皮肤压 9pt
        // knob、溢出显示）。
        miniProgressKnob.isHidden = false
        // (84) 第 1 条：把手已复原 (80) 圆点/皮肤形态，收
        // 起态不再压平（同主页墙）。
        miniProgressKnob.transform = .identity
        // (102) 第 5 项：圆角四层同写单源值（同主页墙）。
        // (110) A：收口改走 DeckShell110（同主页墙）。
        // (113) §一.1：apply 加 host（剥离落痕归属）。
        DeckShell110.apply(bar: miniBar, blur: miniBlurView,
                           glass: miniGlassTint, theme: miniThemeLayer,
                           collapsed: collapsed, host: "wall")
        // (111) pres 落痕补齐 playlist 宿主：(110) 日志里出
        // 事的歌单详情页 pres 零采样——形态收口点同行打全
        // 套几何＋呈现值行，覆盖矩阵补上 playlist 一列。
        if let miniBar, let miniThemeLayer {
            DeckGeometry102.log(host: "playlist", bar: miniBar,
                                blur: miniBlurView, glass: miniGlassTint,
                                theme: miniThemeLayer,
                                knob: miniProgressKnob)
        }
        // 收起态命中带（3.7 (21.1)）：视觉仍 16pt，纵向命中
        // 扩到 44pt（上下各 14pt）；展开态归零，原分发不变。
        // 全部形态切换（收起/展开/边沿复位）都经此收口，开关
        // 与形态严格同步。
        (miniBar as? MiniBarHitView)?.hitExpansionY = collapsed ? 14 : 0
        // 收起态去背景（3.7 (22)，Miller 定版 + DS R48）：主题
        // 层、毛玻璃、玻璃高光/罩全部隐藏，只保留轨道（白
        // 0.25 极淡底轨，属进度条本体）+ 填充 + 发光圆点；
        // 展开态全部恢复。填充/圆点配色同步经形态收口重算
        // （对比度兜底）。
        // (84) 第 1 条：主题层复原 (80) 形态口径（同主页墙）。
        // (118) 第 2 项：壳层隐藏改走 DeckShellHider118——
        // 收缩动画中延迟到落定才隐（即时隐藏与帧弹簧时序
        // 错位＝台上沿毛边线）；展开/非动画语境仍即时。
        // (119) ②：morph 在飞时改走进度驱动版（壳层随同一
        // animator 弹簧 alpha 淡变、落定才真隐）；非 morph
        // 语境仍走 (118) 支。
        if miniMorphInFlight119 {
            shellHider118.applyProgress119(
                hidden: collapsed,
                layers: [miniThemeLayer, miniBlurView,
                         miniRimLight, miniGlassTint],
                host: "wall")
        } else {
            shellHider118.apply(hidden: collapsed,
                                layers: [miniThemeLayer, miniBlurView,
                                         miniRimLight, miniGlassTint],
                                host: "wall")
        }
        // 点按识别器组随形态启停（3.7 (61) 第 7 条）：收起态
        // 只认无链单击即时展开，展开态才挂双击判定链。
        syncMiniBarTapRecognizers(collapsed: collapsed)
        // (85) 第 3 条（审计四(a)，同主页墙）：收起态 seek
        // 命中带禁交互，堵其截走细条中央带展开点按的盲区。
        miniSeekHit.isUserInteractionEnabled = !collapsed
        Breadcrumbs.log("seek85 host=wall hit=\(collapsed ? 0 : 1)")
        // (97) 第 5 条自证：圆点与轨道中心距（同主页口径）。
        if let bar = miniBar {
            bar.layoutIfNeeded()
            let dy = abs(miniProgressKnob.center.y - miniProgressTrack.center.y)
            Breadcrumbs.log("p97 knob wall dy=\(String(format: "%.1f", dy))"
                + " col=\(collapsed ? 1 : 0)")
            // (102) 第 5 项自证：把手出台量＋四层圆角实测。
            // (113) §七.1b：pres 落痕加 page=playlist（本
            // VC 物理宿主 wall、页面恒歌单）。
            DeckGeometry102.log(host: "wall", page: "playlist",
                                bar: bar,
                                blur: miniBlurView, glass: miniGlassTint,
                                theme: miniThemeLayer,
                                knob: miniProgressKnob)
        }
        // (63) 第 2 条形态面包屑（与主页墙同构）：标志/几何
        // 高/三识别器启停位同行落盘，供失同步判读。
        Breadcrumbs.log("minibar.form host=wallproto collapsed=\(collapsed ? 1 : 0)"
            + " h=\(Int(miniBarHeightConstraint?.constant ?? -1))"
            + " tw=\(collapsed ? 140 : Int(miniBarWidthConstraint?.constant ?? 0) - 40)"
            + " recog=\((miniBarTapRecognizer?.isEnabled ?? false) ? 1 : 0)"
            + "\((miniBarDoubleTapRecognizer?.isEnabled ?? false) ? 1 : 0)"
            + "\((miniBarCollapsedTapRecognizer?.isEnabled ?? false) ? 1 : 0)")
        // (84) 第 2 条：小白条形态自证新口径（同主页墙）。
        let fmPortrait84 = view.bounds.width <= view.bounds.height
        if collapsed {
            miniTrackWidthC?.constant =
                DeckLayout84.collapsedTrackWidth(portrait: fmPortrait84)
        }
        Breadcrumbs.log("minibar.fm84 host=wall"
            + " col=\(collapsed ? 1 : 0)"
            + " tw=\(collapsed ? Int(DeckLayout84.collapsedTrackWidth(portrait: fmPortrait84)) : Int(miniBarWidthConstraint?.constant ?? 0) - 116)"
            + " th=\(collapsed ? 5 : 4)"
            + " gap=\(collapsed ? 2 : -1)"
            + " r=\(collapsed ? "2.5" : "2")"
            + " orient=\(fmPortrait84 ? "port" : "land")")
        refreshMiniProgressChrome()
        // (99) 第 3 条：形态收口复断言单实例可见性（见
        // MiniBarArbiter99）。
        MiniBarArbiter99.shared.enforce()
        // (112) 墙面宿主帧级复核：期望宽由布局单源外给
        // （竖屏定版 min(宽,高)−24、两行形态由左右锚治理
        // 传 nil），期望中心＝宿主中线——治 settle111 期
        // 望宽自比自的盲区（(111) 图证墙面台超宽/偏位）。
        // (113) §一.3：换 settle113 剥离式纠正（settle112
        // 已被 (112) 日志证伪）；本点在形态 morph 起点被
        // 调，morphDuration 传弹簧时长 0.5，postmorph 复
        // 读落在 morph 完成后（§七.1c）。
        // (114) 第 4 条④：换 settle114 只断言不写值，期
        // 望走 deckSpec114 约束单源；缝旗传实际呈现事实。
        if let miniBar {
            _ = DeckShell110.settle114(
                host: "wall", page: "playlist", bar: miniBar,
                blur: miniBlurView,
                glass: miniGlassTint, theme: miniThemeLayer,
                spec: deckSpec114(collapsed: collapsed),
                morphDuration: 0.5, seam: seamActuallyPresented114())
        }
    }

    /// (113) §1.5＋§七.1a：导航路径 deck 重断言——(112)
    /// 日志坐实 appear 时刻零检查、首次检查迟到 +5.3s 的
    /// 闲置收起 morph 才成形，畸形全程无人拦；代码侧坐
    /// 实加载态台先按 (101) 缝锚几何落位（左缘＝缝宽
    /// 132＋8）、viewWillAppear 路径无 settle。本点在
    /// viewWillAppear/viewDidAppear/歌单加载完成三处
    /// 调：重跑布局单源（applyCapsuleLayout101）→
    /// layoutIfNeeded → settle113 对账，期望宽/中心当刻
    /// 现算（落痕 src=live 自证，出现 cached 即缺陷）。
    /// (114) 第 9 条：旋转前/落定几何对账。修 (113) 探针两
    /// 缺陷：bounds 改读 collectionView 当刻真实帧（旧制读
    /// VC view.bounds，背景 VC/转场未落定时与布局实际使
    /// 用的帧脱节，post 行恒报旧竖屏值）；post 行 deferred
    /// 一个 runloop tick 后读（旧制 completion 当刻读可见
    /// 项恒 -1）。cols＝实例集不同 x 原点数、content＝布局
    /// contentSize、first＝首个可见项、scale＝cameraScale、
    /// covered＝实例集覆盖判定。
    private func playlistRotTrace114(phase: String, deferred: Bool = false) {
        let work = { [weak self] in
            guard let self else { return }
            let b = self.collectionView.bounds
            let cols = Set(self.wallLayout.instances
                .map { Int($0.rect.x.rounded()) }).count
            let cs = self.wallLayout.collectionViewContentSize
            let first = self.collectionView.indexPathsForVisibleItems
                .map(\.item).min() ?? -1
            Breadcrumbs.log("p114 playlist rot host=playlist"
                + " phase=\(phase) view=\(self.currentViewName106())"
                + " bounds=\(Int(b.width))x\(Int(b.height))"
                + " cols=\(cols)"
                + " content=\(Int(cs.width))x\(Int(cs.height))"
                + " first=\(first)"
                + " scale=\(String(format: "%.2f", self.wallLayout.cameraScale))"
                + " covered=\(self.wallLayout.coverageProbe113() ? 1 : 0)")
        }
        if deferred {
            DispatchQueue.main.async(execute: work)
        } else {
            work()
        }
    }

    /// (114) 第 9 条根修（VC 侧）：取景复验——appear 与旋转
    /// landed 共用。cameraScale 按当刻真实 bounds 重算（旧
    /// 制只在 centerCameraIfNeeded 首规划定一次＋(113)
    /// rotfix 在旋转 completion 用转场目标 size 重算；VC
    /// 不在前台/代际被顶替时 completion 不跑或 size 与真
    /// 实帧脱节，scale 滞留横屏 0.64 进竖屏、实例集形状
    /// 停在横屏窗口——(113) 真机日志 post 行 scale=0.64
    /// bounds=393x852 与竖屏截图互证）。scale 变才重居中
    /// contentOffset（与 centerCameraIfNeeded 同式）；无
    /// 论 scale 是否变都跑 refreshInstances——覆盖优先口
    /// 径（WallLayout (114) 改版）在其中实测覆盖、未覆
    /// 盖即 rebase，不留「没转/没滚就不查」的滞留态。
    private func revalidateWallFraming114(trigger: String) {
        guard didCenterCamera, wallLayout.totalEntries > 0,
              view.bounds.width > 0 else { return }
        let want = Self.cameraScale(forWidth: view.bounds.width)
        let old = wallLayout.cameraScale
        if abs(want - old) > 0.001 {
            wallLayout.cameraScale = want
            wallLayout.invalidateLayout()
            if wallLayout.refreshInstances() {
                collectionView.reloadData()
            }
            let cell = wallLayout.cellViewSize
            collectionView.contentOffset = CGPoint(x: cell.width, y: cell.height)
            Breadcrumbs.log("p114 wall frame host=playlist trig=\(trigger)"
                + " scale=\(String(format: "%.2f", old))->\(String(format: "%.2f", want))"
                + " bounds=\(Int(view.bounds.width))x\(Int(view.bounds.height))"
                + " covered=\(wallLayout.coverageProbe113() ? 1 : 0)")
        } else if wallLayout.refreshInstances() {
            collectionView.reloadData()
            Breadcrumbs.log("p114 wall frame host=playlist trig=\(trigger)"
                + " scale=\(String(format: "%.2f", want)) rebase=1"
                + " covered=\(wallLayout.coverageProbe113() ? 1 : 0)")
        }
    }

    /// (114) 第 9 条③：下半屏黑占比探针——appear/landed 落
    /// 定后对墙面本体（collectionView，不含台/宠物覆层）
    /// 采样：纵向 55%–90% 带（避开底部台区）内 RGB 全
    /// <12 的像素占比。截图病例该带 ≈1.0；阈值 0.35 以
    /// 上判负 ok=0（深色封面也是内容、不算黑）。
    /// (116) A⑨：采样加 trig 与 seed/inst 字段——(114)
    /// 4 个黑样本全在 appear+0.7s 且 cov=0，回查日志定
    /// 源为「条目网络播种未落地前实例集为空」（appear
    /// 17:46:22.985 → seed ok 17:46:26.765，空窗 3.78s；
    /// fetchPlaylistDetail 无本地缓存、单趟网络往返），
    /// 且采样只画 collectionView 本体、不计其上覆的
    /// LoadingBackdrop——采样黑 ≠ 用户所见黑。trig 与
    /// entries/inst 让下轮样本自分类（空窗/覆蓋丢失/
    /// 快滑），不再混判。
    private func scheduleWallBlackfrac114(trig: String = "appear") {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self, self.viewIfLoaded?.window != nil,
                  self.playlistLayout91 == 0, !self.posterActive102
            else { return }
            guard let cv = self.collectionView,
                  cv.bounds.width > 0 else { return }
            let sample = CGSize(width: 96, height: 208)
            let img = UIGraphicsImageRenderer(size: sample).image { _ in
                cv.drawHierarchy(in: CGRect(origin: .zero, size: sample),
                                 afterScreenUpdates: false)
            }
            guard let cg = img.cgImage,
                  let raw = cg.dataProvider?.data,
                  let ptr = CFDataGetBytePtr(raw) else {
                Breadcrumbs.log("p114 wall blackfrac host=playlist frac=-1")
                return
            }
            let bpr = cg.bytesPerRow
            let y0 = Int(Double(cg.height) * 0.55)
            let y1 = Int(Double(cg.height) * 0.90)
            var black = 0, total = 0
            for y in y0..<y1 {
                for x in 0..<cg.width {
                    let o = y * bpr + x * 4
                    if ptr[o] < 12 && ptr[o + 1] < 12 && ptr[o + 2] < 12 {
                        black += 1
                    }
                    total += 1
                }
            }
            let frac = total > 0 ? Double(black) / Double(total) : -1
            Breadcrumbs.log("p114 wall blackfrac host=playlist"
                + " orient=\(cv.bounds.width < cv.bounds.height ? "port" : "land")"
                + " frac=\(String(format: "%.3f", frac))"
                + " ok=\(frac >= 0 && frac < 0.35 ? 1 : 0)"
                + " cov=\(self.wallLayout.coverageProbe113() ? 1 : 0)"
                + " scale=\(String(format: "%.2f", self.wallLayout.cameraScale))"
                // (116) A⑨：样本自分类字段（见函数头注）。
                + " trig=\(trig)"
                + " entries=\(self.wallLayout.totalEntries)"
                + " inst=\(self.wallLayout.instances.count)"
                + " seed=\(self.seedReady ? 1 : 0)")
        }
    }

    /// (114) 第 4 条①：缝「实际呈现」事实源——门控开＋
    /// 无补间在飞＋渲染开口 >1pt＋缝视图未隐藏，四者全
    /// 立才算呈现。取代 seamExpanded85（门控意图）：旧
    /// 制意图一开就按两行几何落位，缝还在补间途中/被近
    /// 边收窄挤没时台已按缝宽左锚，(101) 缝锚约束与呈
    /// 现缝脱节即 (113) 判读的 pw=257 钉死源之一。两行
    /// 几何改读本事实：开缝补间落定后由 seamTweenStep85
    /// 完成点补调 applyCapsuleLayout101 启用、关缝同理
    /// 退出，补间途中保持旧形态。
    private func seamActuallyPresented114() -> Bool {
        guard seamGateOpen106 == true, seamTween85 == nil,
              let seam = playlistSeam85, !seam.isHidden else {
            return false
        }
        return wallLayout.seamGeometry85().width > 1
    }

    /// (114) 第 4 条②：歌单台期望几何单源——两行时直读
    /// 生效中的左右锚约束常量现算期望宽/中心（宽＝宿主
    /// 宽 − lead − (−trail)、中心＝lead＋宽/2），单行时
    /// 读宽度约束常量＋宿主中线；与布局共用同一组约束
    /// 对象，settle114 只对账。
    private func deckSpec114(collapsed: Bool) -> DeckLayoutSpec114 {
        let themeSpec = capsuleTwoRow101
            ? DeckThemeLayoutSpec.twoRow()
            : DeckThemeLayoutSpec.make(collapsed: collapsed)
        if capsuleTwoRow101, let lead = miniBarLead101,
           let trail = miniBarTrail101,
           lead.isActive, trail.isActive {
            let w = view.bounds.width - lead.constant + trail.constant
            return DeckLayoutSpec114(
                themeSpec: themeSpec, expectedWidth: w,
                expectedCenterX: lead.constant + w / 2,
                source: "wall-cons-tworow")
        }
        return DeckLayoutSpec114(
            themeSpec: themeSpec,
            expectedWidth: miniBarWidthConstraint?.constant
                ?? (min(view.bounds.width, view.bounds.height) - 24),
            expectedCenterX: miniBar?.superview?.bounds.midX,
            source: "wall-cons-width")
    }

    /// (114) 第 4 条④：导航路径 deck 断言（只读版）——
    /// 重跑布局单源→layoutIfNeeded→settle114 对账（不
    /// 写值）＋三层探针＋appear+5s 像素采样调度。取代
    /// (113) deckNavSettle113。
    private func deckNavAssert114(trigger: String) {
        guard miniBarPresented, let bar = miniBar else { return }
        applyCapsuleLayout101()
        view.layoutIfNeeded()
        let spec = deckSpec114(collapsed: miniBarCollapsed)
        Breadcrumbs.log("p114 deck nav host=wall page=playlist"
            + " trig=\(trigger) src=live")
        _ = DeckShell110.settle114(
            host: "wall", page: "playlist", bar: bar,
            blur: miniBlurView, glass: miniGlassTint,
            theme: miniThemeLayer, spec: spec,
            morphDuration: 0.1, seam: seamActuallyPresented114())
        DeckProbe114.schedulePixelProbe(
            host: "wall", page: "playlist", bar: bar,
            spec: spec.themeSpec, when: "appear5s", delay: 5)
        // (116) B⑦：整窗合成采样（appear5s 同点）。
        DeckProbe114.scheduleWindowBand116(
            host: "wall", page: "playlist", bar: bar,
            when: "appear5s", delay: 5)
    }

    /// (86) 第 5 条：旋转落定按新朝向重写收起轨宽（同主页
    /// 墙口径：写入时机修法，常数 218/140 不动，fm86 恒
    /// 落行保横屏样本）。
    private func refreshTrackWidth86(portrait: Bool) {
        let tw = DeckLayout84.collapsedTrackWidth(portrait: portrait)
        if miniBarCollapsed { miniTrackWidthC?.constant = tw }
        Breadcrumbs.log("fm86 host=wallproto"
            + " orient=\(portrait ? "port" : "land")"
            + " col=\(miniBarCollapsed ? 1 : 0) tw=\(Int(tw))")
    }

    private func setMiniBarContentsAlpha(_ alpha: CGFloat) {
        // 圆点不在淡出名单（3.7 (22)）：收起态保留发光圆点
        // 随进度步进，淡出的只有封面/标题/歌手/按键。
        // 附加功能行已迁浮层（(60) 第 7 条），不入台形态名单：
        // 台收起时浮层由 collapseMiniBarIdle 单独收起。
        let views: [UIView?] = [miniCover, miniTitle, miniArtist, miniPlayButton,
                                miniPrevButton, miniNextButton, miniConsoleButton,
                                miniTimeElapsed, miniTimeDuration]
        for view in views {
            view?.alpha = alpha
        }
    }

    private func setMiniBarContentsInteractive(_ interactive: Bool) {
        let buttons: [UIButton?] = [miniPlayButton, miniPrevButton, miniNextButton,
                                    miniConsoleButton]
        for button in buttons {
            button?.isUserInteractionEnabled = interactive
        }
    }

    // MARK: 世界缝（(85) 第 1 条，歌单页）

    /// 歌单页缝装配：书脊构成＝返回/折叠/竖排歌单名/竖排
    /// 计数/播放/展开（网页 BravaisSeamCollection 同骨
    /// 架）；展开档宽 300（完整条）。z 序：装配点在点播
    /// 台之前，台建成后自然在缝之上（底部中央与缝内容底
    /// 内边距已避台）。
    private func installPlaylistSeam85() {
        guard playlistSeam85 == nil else { return }
        let seam = PlaylistSeam85View()
        seam.isHidden = true
        view.addSubview(seam)
        seam.setPlaylist85(title: playlistTitle ?? "", count: entries.count)
        seam.onBack = { [weak self] in self?.closeTapped() }
        // (106) onFold/onExpandChange 解线：歌单缝无折叠/
        // 展开态，显隐由 refreshPlaylistSeamGate106 按视图
        // 门控（网格开、其余关）；母版折叠钮已隐藏、展开
        // 工具已撤，回调无触发源。
        seam.onPlayAll = { [weak self] in
            guard let self, !self.entries.isEmpty else { return }
            self.startQueueAt(queueIndex: 0)
        }
        seam.onAppendQueue = { [weak self] in self?.appendPlaylistToQueue85() }
        // (93) C3：歌单缝三段胶囊——写同一持久化键＋走交
        // 叉淡化切换（switchPlaylistLayout93，不整墙重刷）。
        seam.onLayoutMode93 = { [weak self] mode in
            // (110) 追加：胶囊第 4 段＝海报——mode 3 不写
            // playlistLayout91（海报是叠加态），直接进海报；
            // 0–2 段同旧路先退海报再切版式。
            if mode == 3 {
                self?.activatePoster102()
                Breadcrumbs.log("p110 seam capsule seg=3 poster")
                return
            }
            // (102) 第 1 项：缝内切版式同退海报形态。
            self?.deactivatePoster102()
            self?.switchPlaylistLayout93(mode)
        }
        // (93) C1：歌单缝展开档控制台入口——与台面控制台
        // 钮同一落点（ConsolePanel82.present）。
        seam.onConsole93 = { [weak self] in
            guard let self else { return }
            ConsolePanel82.present(from: self)
        }
        // (94) 94-4 集成接线：母版新槽位与主页缝同款落点
        // （云盘/日记本/Navidrome 空态/搜索/设置逐项对齐
        // HomeWall 的 seam 接线，不许歌单页一页一个样）。
#if !STORE_EDITION
        seam.onLiked = { [weak self] in self?.openLikedFromSeam94() }
        seam.onCloud = { [weak self] in
            guard let self else { return }
            let drive = CloudDriveViewController()
            drive.modalPresentationStyle = .fullScreen
            self.present(drive, animated: true)
        }
#endif
        seam.onDiary93 = { [weak self] in
            guard let self else { return }
            let diary = DiaryBookViewController99(tagged: nil)
            diary.modalPresentationStyle = .fullScreen
            // (101) 第 3 项：日记本补左缘右滑退出——从呈现
            // 方安装，不动 DiaryBookViewController99 本体
            // （开局动画冻结区）；关闭同其自有 dismiss 路。
            EdgeBack101.install(on: diary, page: "diary") { [weak diary] in
                diary?.dismiss(animated: true)
            }
            self.present(diary, animated: true)
        }
#if !STORE_EDITION
        seam.onNavidrome = { [weak self] in
            guard let self else { return }
            let empty = SeamNavidromeEmpty89ViewController()
            empty.modalPresentationStyle = .fullScreen
            self.present(empty, animated: true)
        }
#endif
        seam.onSearch94 = { [weak self] in
            guard let self else { return }
            SearchHostPresenter.presentSearch(from: self)
        }
        seam.onSettings94 = { [weak self] in
            guard let self else { return }
            let settings = SettingsViewController()
            settings.modalPresentationStyle = .overFullScreen
            self.present(settings, animated: false)
        }
        // port88：缝头像绑定位（(86) 第 3 条）＋账户同源回
        // 填随书脊头像摘除一并退役，本缝无头像位。
        playlistSeam85 = seam
        let tab = SeamEdgeTab85View()
        tab.isHidden = true
        view.addSubview(tab)
        // (106) 侧边标签不再接重开：缝显隐由视图门控决定，
        // 标签恒隐（updatePlaylistSeam85Frame 内收口）。
        seamEdgeTab85 = tab
        wallLayout.seamEnabled85 = true
        Breadcrumbs.log("seam85 on host=wall hidden=\(SeamState85.levelHidden ? 1 : 0)")
    }

    /// (106) 当前视图名（面包屑/门控共用）：海报优先，
    /// 其余按 playlistLayout91（wall/magazine/shelf 对外
    /// 名 grid/list/polaroid 与样板菜单同名）。
    private func currentViewName106() -> String {
        if posterActive102 { return "poster" }
        return ["grid", "list", "polaroid"][max(0, min(2, playlistLayout91))]
    }

    /// (106) 缝门控收口（样板 v9 定版）：缝只在网格视图
    /// 出现——常驻展开档（竖屏 188/横屏 252，单源
    /// PlaylistLayout101.seamExpandedWidth），无书脊/收起
    /// 态；列表/拍立得/海报下整缝关（开口补间到 0、缝视
    /// 图隐藏）。门控只写宿主本地 seamGateOpen106，不碰
    /// 共享持久键 SeamState85.levelHidden（主页缝状态不
    /// 许被歌单页串改）。调用点：首规划、版式切换提交收
    /// 口（p99SettleLayoutCommit）、海报进/出、旋转落定。
    /// 同态且宽度已达目标时不重复补间（旋转换档除外）。
    private func refreshPlaylistSeamGate106() {
        let open = !posterActive102 && playlistLayout91 == 0
        let target: CGFloat = open
            ? PlaylistLayout101.seamExpandedWidth(
                viewWidth: view.bounds.width,
                viewHeight: view.bounds.height)
            : 0
        let changed = seamGateOpen106 != open
        seamGateOpen106 = open
        seamExpanded85 = open
        playlistSeam85?.setExpanded85(open)
        if seamPlanned85,
           changed || abs(wallLayout.seamOpenWidth85 - target) > 0.5 {
            var originX: CGFloat?
            if open {
                let plan = wallLayout.seamPlan85(
                    openWidth: target, preferX: wallLayout.seamAnchorX85)
                wallLayout.seamAnchorX85 = plan.anchor
                originX = plan.originX
            }
            startSeamTween85(toWidth: target, toOriginX: originX)
        }
        if changed {
            Breadcrumbs.log("p106 layout view=\(currentViewName106())"
                + " seam=\(open ? "on" : "off")")
            // (107) 第 7 项：缝宽定版自证（竖屏 132/横屏 252）。
            if open {
                Breadcrumbs.log("p107 seam w=\(Int(target))")
                // (110) C：缝宽与主页缝同源自证（须恒 120）。
                Breadcrumbs.log("p110 seam w=\(Int(target)) src=home")
            }
        }
        applyCapsuleLayout101()
    }

    /// (101) 第 1 项：竖屏开缝时胶囊台两行紧凑排布（样板
    /// body.seam-open 竖屏定版）：台左 = 缝宽 + 8、右 8、
    /// 高 120、圆角 30、碟 36；封面/歌名走上行、控制钮整
    /// 行走下行（miniMainCenterY 数组序 = [封面, 播放,
    /// 上一曲, 下一曲, 控制台]，见构建处注释）。退出条件
    /// （收缝/横屏/收起形态）即整组复原单行定版。
    private func applyCapsuleLayout101() {
        guard let bar = miniBar else { return }
        // (114) 第 4 条①：两行判定改读缝实际呈现（不再
        // 读门控意图 seamExpanded85）。
        let want = PlaylistLayout101.capsuleTwoRowActive(
            viewWidth: view.bounds.width,
            viewHeight: view.bounds.height,
            seamExpanded: seamActuallyPresented114()) && !miniBarCollapsed
        guard want != capsuleTwoRow101 else { return }
        capsuleTwoRow101 = want
        let seamW = PlaylistLayout101.seamExpandedWidth(
            viewWidth: view.bounds.width, viewHeight: view.bounds.height)
        if want {
            // 横向改锚：撤居中、挂左 = 缝宽+8 / 右 8。
            if miniBarLead101 == nil {
                miniBarLead101 = bar.leadingAnchor.constraint(
                    equalTo: view.leadingAnchor, constant: seamW + 8)
                miniBarTrail101 = bar.trailingAnchor.constraint(
                    equalTo: view.trailingAnchor, constant: -8)
            }
            miniBarLead101?.constant = seamW + 8
            // 居中约束与右界守卫（trailing ≤ −12）与两行
            // 定版（右距 8）冲突，同批撤下、退出时整组恢复。
            for c in view.constraints where (c.firstItem as? UIView) == bar
                && c.isActive
                && (c.firstAttribute == .centerX
                    || (c.firstAttribute == .trailing
                        && c.relation == .lessThanOrEqual)) {
                c.isActive = false
            }
            miniBarWidthConstraint?.isActive = false
            miniBarLead101?.isActive = true
            miniBarTrail101?.isActive = true
            miniBarHeightConstraint?.constant =
                PlaylistLayout101.capsuleTwoRowHeight
            // (102) 第 5 项：两行形态四层同值（玻璃罩/主题
            // 层此前未随写、与台身 30 不共心）。
            // (110) A 改版：四层改走 DeckShell110 参数单源
            // 收口（spec=.twoRow，半径同为两行角）——主题层
            // 在收口内按 spec 生成自己的 mask（轮廓 rect 以
            // 壳 bounds 换算，同 DeckShell110 口径），本处
            // 不再逐层手写半径、不再直调 applyShellMask110。
            DeckShell110.apply(spec: DeckThemeLayoutSpec.twoRow(),
                               bar: bar, blur: miniBlurView,
                               glass: miniGlassTint,
                               theme: miniThemeLayer, host: "wall")
            for (index, c) in miniMainCenterY.enumerated() {
                c.constant = index == 0
                    ? PlaylistLayout101.capsuleRowTopOffset
                    : PlaylistLayout101.capsuleRowBottomOffset
            }
            for c in miniCover.constraints
            where c.firstAttribute == .width || c.firstAttribute == .height {
                c.constant = PlaylistLayout101.capsuleTwoRowCoverSize
            }
            miniCover.layer.cornerRadius =
                PlaylistLayout101.capsuleTwoRowCoverSize / 2
        } else {
            miniBarLead101?.isActive = false
            miniBarTrail101?.isActive = false
            miniBarWidthConstraint?.isActive = true
            for c in view.constraints where (c.firstItem as? UIView) == bar
                && !c.isActive
                && (c.firstAttribute == .centerX
                    || (c.firstAttribute == .trailing
                        && c.relation == .lessThanOrEqual)) {
                c.isActive = true
            }
            for c in miniCover.constraints
            where c.firstAttribute == .width || c.firstAttribute == .height {
                c.constant = 40
            }
            miniCover.layer.cornerRadius = 20
            // 高/圆角/行位由形态收口按单行定版整组回写。
            setMiniBarForm(collapsed: miniBarCollapsed)
        }
        Breadcrumbs.log("p101 capsule tworow=\(want ? 1 : 0)"
            + " h=\(Int(miniBarHeightConstraint?.constant ?? -1))"
            + " seam=\(Int(seamW))")
    }

    /// (110) 追加（14:47 图证）：视图切换收口强制重断言——
    /// 切到海报后天台卡死变形（挤在右下角的圆角块、暂停钮
    /// 压成竖椭圆、尺寸/位置全错）的根治口：每次视图切换
    /// 结束（网格/列表/拍立得/海报任意互切、海报进出），把
    /// 台的 transform/两行胶囊判定/形态收口从 DeckLayout
    /// 单源整组重断言一遍，前后 frame 对照落痕。ok 判据：
    /// 帧高与单源期望全等（±1）、transform 恒等、播放钮
    /// 宽高比 ∈ (0.9, 1.1)（竖椭圆即不过）。
    /// (110) A 改版（DS 裁决第 1 条③）：本函数三个调用点
    /// （poster-in/poster-out/layout-<mode>）全在转场
    /// completion 内——重断言只许在此做、不许在动画进行
    /// 时改；且断言的验收对象改为 presentationLayer：
    /// 本行 ok 只作辅助，呈现贴合以收口内同窗的
    /// p110 deck pres（presentationLayer 逐角/顶边/mask
    /// bbox/crop）为准。
    private func reassertDeckAfterViewSwitch110(_ tag: String) {
        guard let bar = miniBar else { return }
        let before = bar.frame
        bar.transform = .identity
        // 两行胶囊：强制重走判定分支（同值守卫先翻转再调，
        // 使整组约束/半径/行位无条件重写一次）。
        // (114) 第 4 条①：判定改读缝实际呈现。
        let wantTwo = PlaylistLayout101.capsuleTwoRowActive(
            viewWidth: view.bounds.width,
            viewHeight: view.bounds.height,
            seamExpanded: seamActuallyPresented114()) && !miniBarCollapsed
        if capsuleTwoRow101 == wantTwo {
            capsuleTwoRow101 = !wantTwo
        }
        applyCapsuleLayout101()
        setMiniBarForm(collapsed: miniBarCollapsed)
        view.layoutIfNeeded()
        let after = bar.frame
        let expectH = capsuleTwoRow101
            ? PlaylistLayout101.capsuleTwoRowHeight
            : (miniBarCollapsed ? DeckLayout82.collapsedHeight
               : MiniBarQuickRowView.expandedBarHeight)
        var ok = abs(after.height - expectH) < 1
            && bar.transform == .identity
        var btnRatio: CGFloat = -1
        if let play = miniPlayButton {
            btnRatio = play.bounds.height > 0
                ? play.bounds.width / play.bounds.height : -1
            ok = ok && btnRatio > 0.9 && btnRatio < 1.1
        }
        Breadcrumbs.log("p110 deck reassert switch=\(tag)"
            + " before=\(Int(before.width))x\(Int(before.height))@\(Int(before.minX)),\(Int(before.minY))"
            + " after=\(Int(after.width))x\(Int(after.height))@\(Int(after.minX)),\(Int(after.minY))"
            + " expectH=\(Int(expectH))"
            + " btn=\(String(format: "%.2f", btnRatio))"
            + " ok=\(ok ? 1 : 0)")
        // (111) 呈现层复核（补 (110) 只验模型帧的盲区——
        // 挤压态 w=257＋圆角 30 在 (110) 日志里有 7 条实证
        // 却全报 ok）：读 presentation 帧宽/圆角/三钮宽高
        // 比，不达标当场以 performWithoutAnimation 重收口
        // 并复读，结论落 p111 deck settle。
        let spec111 = capsuleTwoRow101
            ? DeckThemeLayoutSpec.twoRow()
            : DeckThemeLayoutSpec.make(collapsed: miniBarCollapsed)
        _ = DeckShell110.settle111(
            host: "playlist", bar: bar, blur: miniBlurView,
            glass: miniGlassTint, theme: miniThemeLayer,
            spec: spec111, expectedWidth: after.width,
            buttons: [miniPrevButton, miniPlayButton, miniNextButton]
                .compactMap { $0 })
    }

    // MARK: - (102) 海报视图本体＋(106) 歌单页顶行与样式菜单

    /// (106) 样式四视图字形（菜单行/钮面共用）：网格/列
    /// 表/拍立得/海报，与 (102) 胶囊同字形源。
    private func styleGlyph106(_ index: Int) -> UIImage? {
        // (110) C4：样式字形与主页缝排版胶囊同款同色——同
        // 一 SeamGlyph93 工厂（缝胶囊 capsuleGlyphs 同源），
        // 且一律模板渲染＋宿主钉 tint（缝胶囊口径：未选
        // 白 0.62／顶行白／选中白），杜绝字形图自带色或
        // 系统蓝介入（Miller (108) 第 5 项）。
        let size = PlaylistLayout101.styleMenuGlyph
        let base: UIImage?
        switch index {
        case 0: base = SeamGlyph93.image(.layoutGrid, pointSize: size)
        case 1: base = SeamGlyph93.image(.layoutList, pointSize: size)
        case 2: base = SeamGlyph93.image(.layoutAlbum, pointSize: size)
        // (110) 追加：海报字形并入 SeamGlyph93 单一工厂
        // （与缝胶囊第 4 段同字形同几何，PosterGlyph102 退
        // 为历史件不再被样式面引用）。
        default: base = SeamGlyph93.image(.layoutPoster, pointSize: size)
        }
        return base?.withRenderingMode(.alwaysTemplate)
    }

    /// 装配：海报层（台之下、墙之上）＋(106) 顶行（左歌
    /// 单名＋计数纯文字、右搜索＋样式钮）＋样式悬浮菜单
    /// 与点外收起层。(102) 的左上头像与中央视图胶囊整
    /// 组退役（头像按 Miller 02:34/02:53 定版删除、切换
    /// 统一走样式菜单）。
    private func installPlaylistChrome106() {
        let poster = PosterView102()
        poster.isHidden = true
        poster.translatesAutoresizingMaskIntoConstraints = false
        poster.onSettle = { [weak self] idx in
            // 胶囊台同步：原生台面显示源是播放引擎当前
            // 曲、无预览通道——落痕＋海报位即同步凭据，
            // 点播后引擎当前曲与海报位自然一致（见报告）。
            Breadcrumbs.log("p102 poster settle idx=\(idx)")
        }
        poster.onTapPlay = { [weak self] idx in
            guard let self, idx >= 0, idx < self.entries.count else { return }
            Breadcrumbs.log("p102 poster play idx=\(idx)")
            self.startQueueAt(queueIndex: idx)
        }
        if let bar = miniBar {
            view.insertSubview(poster, belowSubview: bar)
        } else {
            view.addSubview(poster)
        }
        NSLayoutConstraint.activate([
            poster.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            poster.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            poster.topAnchor.constraint(equalTo: view.topAnchor),
            poster.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        posterView102 = poster

        // 顶行左：歌单名（17/600）＋计数（13，60%）纯文字，
        // 直接落在页面背景上（投影保可读），无面板无底色。
        let title = UILabel()
        title.text = playlistTitle ?? "歌单"
        title.font = .systemFont(ofSize: PlaylistLayout101.topTitleFont,
                                 weight: .semibold)
        title.textColor = .white
        title.numberOfLines = 1
        title.layer.shadowColor = UIColor.black.cgColor
        title.layer.shadowOpacity = 0.5
        title.layer.shadowRadius = 5
        title.layer.shadowOffset = CGSize(width: 0, height: 1)
        title.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(title)
        topTitleLabel106 = title
        let count = UILabel()
        count.text = "\(entries.count) 首"
        count.font = .systemFont(ofSize: PlaylistLayout101.topCountFont)
        count.textColor = UIColor.white.withAlphaComponent(0.6)
        count.layer.shadowColor = UIColor.black.cgColor
        count.layer.shadowOpacity = 0.5
        count.layer.shadowRadius = 5
        count.layer.shadowOffset = CGSize(width: 0, height: 1)
        count.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(count)
        topCountLabel106 = count

        // 顶行右：搜索＋样式，两钮 40×40 裸字形（样板口
        // 径，无圆底），样式钮面＝当前视图字形。
        func topButton106() -> UIButton {
            let b = UIButton(type: .custom)
            b.tintColor = .white
            b.translatesAutoresizingMaskIntoConstraints = false
            b.layer.shadowColor = UIColor.black.cgColor
            b.layer.shadowOpacity = 0.5
            b.layer.shadowRadius = 3
            b.layer.shadowOffset = CGSize(width: 0, height: 1)
            view.addSubview(b)
            return b
        }
        let search = topButton106()
        search.setImage(SeamGlyph93.image(
            .search, pointSize: PlaylistLayout101.topButtonGlyph), for: .normal)
        search.accessibilityLabel = "搜索"
        search.addTarget(self, action: #selector(searchTapped102),
                         for: .touchUpInside)
        searchButton102 = search
        let style = topButton106()
        style.accessibilityLabel = "切换样式"
        style.addTarget(self, action: #selector(styleButtonTapped106),
                        for: .touchUpInside)
        styleButton106 = style
        // (110) C3：顶右两钮加载期先藏——内容就绪（种子落
        // 地）前不许提前单独弹出（Miller (108) 第 4 项）；
        // 就绪点见 revealTopChrome110（种子装配同帧调用）。
        // 注意 (107) 列表顶行收起变换也写这两钮的 alpha/
        // transform：本闸只管就绪前（alpha 0＋禁触），就绪
        // 后 alpha 交还既有收口（applyListBar107 按进度写）。
        search.alpha = 0
        style.alpha = 0
        search.isUserInteractionEnabled = false
        style.isUserInteractionEnabled = false

        let side = PlaylistLayout101.topButtonSide
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            title.topAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.topAnchor,
                constant: PlaylistLayout101.topOffsetY),
            title.trailingAnchor.constraint(
                lessThanOrEqualTo: search.leadingAnchor, constant: -16),
            count.leadingAnchor.constraint(
                equalTo: title.trailingAnchor, constant: 10),
            count.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            style.trailingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.trailingAnchor,
                constant: -PlaylistLayout101.topInset),
            style.topAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 2),
            style.widthAnchor.constraint(equalToConstant: side),
            style.heightAnchor.constraint(equalToConstant: side),
            search.trailingAnchor.constraint(
                equalTo: style.leadingAnchor, constant: -4),
            search.topAnchor.constraint(equalTo: style.topAnchor),
            search.widthAnchor.constraint(equalToConstant: side),
            search.heightAnchor.constraint(equalToConstant: side),
        ])

        // 点外收起命中层：菜单之下、内容之上，展开时才接
        // 命中（这次点按只收菜单、不落到选歌/播放上）。
        let dismiss = UIControl()
        dismiss.isHidden = true
        dismiss.translatesAutoresizingMaskIntoConstraints = false
        dismiss.addTarget(self, action: #selector(styleMenuDismissTapped106),
                          for: .touchUpInside)
        view.addSubview(dismiss)
        NSLayoutConstraint.activate([
            dismiss.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            dismiss.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            dismiss.topAnchor.constraint(equalTo: view.topAnchor),
            dismiss.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        styleMenuDismiss106 = dismiss

        // 样式菜单：毛玻璃悬浮层（宽 176、圆角 18），纵
        // 列四行（字形 20＋名 15、行高 44），当前项高亮。
        let menu = UIVisualEffectView(
            effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        // 圆角靠 clipsToBounds 收口（与样板 18 圆角一致）；
        // 阴影与 clips 互斥，本层不另挂阴影（深底上靠毛玻
        // 璃明度差分界，与控制台浮层同口径）。
        menu.clipsToBounds = true
        menu.layer.cornerRadius = PlaylistLayout101.styleMenuCorner
        // (110) 追加（全 App 弹出菜单统一毛玻璃）：描边与
        // 本文件胶囊台玻璃层同值（1pt 白 0.30，见台面
        // glassTint 描边），圆角沿用 styleMenuCorner=18；
        // 底无实心层——blur 本体＋其上 tint 黑 28/28/31
        // alpha 0.55 半透色层（透主题色），opaque=0。
        menu.layer.borderWidth = 1
        menu.layer.borderColor = UIColor.white
            .withAlphaComponent(0.30).cgColor
        menu.isHidden = true
        menu.alpha = 0
        // (107) 第 3 项：不再改 layer.anchorPoint——(106)
        // 真机实证：UIVisualEffectView 上 anchorPoint=(1,0)
        // 与自动布局冲突，布局按中心定位、图层按右上锚
        // 定，菜单整体偏移 (−w/2, +h/2) 弹到屏幕中央（图
        // A052019E 实测 x 117→293、y 211→399）。锚定改走
        // 约束（右缘与样式钮对齐、顶＝钮底＋6，见
        // styleMenuTop=48），右上角展开感由开启/收起变换
        // 的枢轴补偿实现（styleMenuFoldTransform107）。
        menu.translatesAutoresizingMaskIntoConstraints = false
        let tint = UIView()
        tint.backgroundColor = UIColor(red: 28 / 255, green: 28 / 255,
                                       blue: 31 / 255, alpha: 0.55)
        tint.isUserInteractionEnabled = false
        tint.translatesAutoresizingMaskIntoConstraints = false
        menu.contentView.addSubview(tint)
        NSLayoutConstraint.activate([
            tint.leadingAnchor.constraint(equalTo: menu.contentView.leadingAnchor),
            tint.trailingAnchor.constraint(equalTo: menu.contentView.trailingAnchor),
            tint.topAnchor.constraint(equalTo: menu.contentView.topAnchor),
            tint.bottomAnchor.constraint(equalTo: menu.contentView.bottomAnchor),
        ])
        view.addSubview(menu)
        styleMenu106 = menu
        let names = ["网格", "列表", "拍立得", "海报"]
        for i in 0..<4 {
            let row = UIButton(type: .custom)
            row.tag = i
            // (110) 追加（录屏 15s 图证）：菜单行字形在创建
            // 时刻即钉 tint（白系）——(109) 时行 tint 只靠
            // refresh 回写、首帧前默认系统蓝穿帮；创建钉＋
            // refresh 同钉双保险，imageView 同步钉。
            row.tintColor = UIColor.white.withAlphaComponent(0.62)
            row.imageView?.tintColor = row.tintColor
            row.setImage(styleGlyph106(i), for: .normal)
            row.setTitle(names[i], for: .normal)
            row.titleLabel?.font = .systemFont(
                ofSize: PlaylistLayout101.styleMenuFont)
            row.contentHorizontalAlignment = .left
            row.imageEdgeInsets = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 0)
            row.titleEdgeInsets = UIEdgeInsets(top: 0, left: 11, bottom: 0, right: 0)
            row.layer.cornerRadius = PlaylistLayout101.styleMenuRowCorner
            row.translatesAutoresizingMaskIntoConstraints = false
            row.addTarget(self, action: #selector(styleMenuRowTapped106(_:)),
                          for: .touchUpInside)
            menu.contentView.addSubview(row)
            styleMenuRows106.append(row)
            NSLayoutConstraint.activate([
                row.leadingAnchor.constraint(
                    equalTo: menu.contentView.leadingAnchor,
                    constant: PlaylistLayout101.styleMenuPadding),
                row.trailingAnchor.constraint(
                    equalTo: menu.contentView.trailingAnchor,
                    constant: -PlaylistLayout101.styleMenuPadding),
                row.heightAnchor.constraint(
                    equalToConstant: PlaylistLayout101.styleMenuRowHeight),
                row.topAnchor.constraint(
                    equalTo: i == 0 ? menu.contentView.topAnchor
                        : styleMenuRows106[i - 1].bottomAnchor,
                    constant: i == 0 ? PlaylistLayout101.styleMenuPadding : 0),
                i == 3 ? row.bottomAnchor.constraint(
                    equalTo: menu.contentView.bottomAnchor,
                    constant: -PlaylistLayout101.styleMenuPadding)
                    : row.bottomAnchor.constraint(
                        lessThanOrEqualTo: menu.contentView.bottomAnchor),
            ])
        }
        NSLayoutConstraint.activate([
            menu.trailingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.trailingAnchor,
                constant: -PlaylistLayout101.topInset),
            menu.topAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.topAnchor,
                constant: PlaylistLayout101.styleMenuTop),
            menu.widthAnchor.constraint(
                equalToConstant: PlaylistLayout101.styleMenuWidth),
            // 高度显式定死（内距 6×2＋行 44×4＝188），不依
            // 赖 contentView 内容驱动（毛玻璃层尺寸须稳）。
            menu.heightAnchor.constraint(
                equalToConstant: PlaylistLayout101.styleMenuPadding * 2
                    + PlaylistLayout101.styleMenuRowHeight * 4),
        ])
        syncPosterChrome102()
        refreshStyleChrome106()
        Breadcrumbs.log("p107 menu anchor=icon-below gap=6 right-aligned")
    }

    /// (107) 第 3 项：菜单收起态变换——以右上角为枢轴
    /// 的 0.9 缩放＋上移 6。anchorPoint 保持中心（布局
    /// 完整性），枢轴靠变换合成等价实现：先把右上角移
    /// 到中心、缩放、再移回，枢轴点在变换下不动，其余
    /// 点向枢轴收拢，与锚点在右上角的缩放逐点等价。
    private func styleMenuFoldTransform107() -> CGAffineTransform {
        let w = PlaylistLayout101.styleMenuWidth
        let h = PlaylistLayout101.styleMenuPadding * 2
            + PlaylistLayout101.styleMenuRowHeight * 4
        let px = w / 2, py = -h / 2
        var t = CGAffineTransform(translationX: -px, y: -py)
        t = t.concatenating(CGAffineTransform(scaleX: 0.9, y: 0.9))
        t = t.concatenating(CGAffineTransform(translationX: px, y: py))
        return t.translatedBy(x: 0, y: -6)
    }

    /// 顶行收口（沿用旧名，调用点不变）：缝门控按当前视
    /// 图结算（海报进出/版式提交后调用）＋顶行左文字显隐
    /// （网格隐、海报与列表/拍立得显）。
    private func syncPosterChrome102() {
        // (107) 第 1 项：海报进/出与装配收口——顶行收起
        // 态整组复位（海报/网格下顶行恒全显）。
        resetListBar107()
        refreshPlaylistSeamGate106()
        let gridMounted = !posterActive102 && playlistLayout91 == 0
        topTitleLabel106?.isHidden = gridMounted
        topCountLabel106?.isHidden = gridMounted
    }

    /// (110) C3：内容就绪收口——顶右搜索/样式钮放行显形。
    /// alpha/transform 不在此写死：交还 (107) 列表顶行收
    /// 起收口按当前进度结算（applyListBar107），避免与滚
    /// 动收起态打架。只放行一次。
    private var topChromeRevealed110 = false
    private func revealTopChrome110() {
        guard !topChromeRevealed110 else { return }
        topChromeRevealed110 = true
        searchButton102?.isUserInteractionEnabled = true
        styleButton106?.isUserInteractionEnabled = true
        applyListBar107(progress: listBarProgress107)
        Breadcrumbs.log("p110 top chrome ready entries=\(entries.count)")
    }

    /// 样式钮面字形＋菜单高亮＋顶行文字内容收口。
    private func refreshStyleChrome106() {
        let current = posterActive102 ? 3 : playlistLayout91
        styleButton106?.setImage(styleGlyph106(current), for: .normal)
        for (i, row) in styleMenuRows106.enumerated() {
            let selected = i == current
            row.backgroundColor = selected
                ? UIColor.white.withAlphaComponent(0.13) : .clear
            // (110) C4：行字形 tint 与字色同钉（与缝胶囊
            // 未选 0.62/选中全白同语言），不许系统蓝。
            row.tintColor = selected
                ? .white : UIColor.white.withAlphaComponent(0.62)
            row.imageView?.tintColor = row.tintColor
            row.setTitleColor(selected
                ? .white : UIColor.white.withAlphaComponent(0.6), for: .normal)
            row.titleLabel?.font = .systemFont(
                ofSize: PlaylistLayout101.styleMenuFont,
                weight: selected ? .semibold : .regular)
        }
        topTitleLabel106?.text = playlistTitle ?? "歌单"
        topCountLabel106?.text = "\(entries.count) 首"
    }

    // MARK: (107) 第 1 项：列表顶行随滚动收起（仅列表视图）

    /// 顶行四件（名/计数/搜索/样式）共用同一收起变换：
    /// 上移出屏＋淡出，位移与透明度同进度。网格视图下名/
    /// 计数本就 isHidden，变换无可见副作用；进度只由杂
    /// 志表 offset 驱动、且仅列表模式结算（其余视图顶行
    /// 行为不变，靠切版式收口复位）。
    private func applyListBar107(progress: CGFloat) {
        listBarProgress107 = progress
        let shift = view.safeAreaInsets.top
            + PlaylistLayout101.topBarHeight + 10
        let t = CGAffineTransform(translationX: 0, y: -progress * shift)
        let alpha = 1 - progress
        for v in [topTitleLabel106, topCountLabel106,
                  searchButton102, styleButton106] {
            v?.transform = t
            v?.alpha = alpha
        }
        let hidden = progress >= 1
        if hidden != listBarHidden107 {
            listBarHidden107 = hidden
            Breadcrumbs.log("p107 listbar \(hidden ? "hide" : "show")")
        }
    }

    /// 杂志表滚动结算：静止位（offset＝−adjustedInset）
    /// 为 0 点，下滑位移线性映射到 listBarHideDistance
    /// 行程；回顶（位移回落、含顶部回弹 overshoot）随动
    /// 展开——弹簧感由滚动面自身物理（回弹/减速）携带。
    private func updateListBar107(_ table: UIScrollView) {
        guard playlistLayout91 == 1, !posterActive102 else { return }
        let rest = -table.adjustedContentInset.top
        let dy = table.contentOffset.y - rest
        let p = min(1, max(0, dy / PlaylistLayout101.listBarHideDistance))
        if abs(p - listBarProgress107) > 0.001 {
            applyListBar107(progress: p)
        }
    }

    /// 顶行收起态整组复位（切版式/进海报收口调用）。
    private func resetListBar107() {
        guard listBarProgress107 != 0 || listBarHidden107 else { return }
        listBarProgress107 = 0
        listBarHidden107 = false
        for v in [topTitleLabel106, topCountLabel106,
                  searchButton102, styleButton106] {
            v?.transform = .identity
            v?.alpha = 1
        }
        Breadcrumbs.log("p107 listbar show")
    }

    /// 松手/减速收口：进度居中时弹簧吸附到近端（全显或
    /// 全隐）——以弹簧动画写表 contentOffset，滚动回调
    /// 同步驱动顶行，不另起变换动画、不与滚动打架。
    private func snapListBar107(_ table: UIScrollView) {
        let p = listBarProgress107
        guard p > 0.02, p < 0.98 else { return }
        let rest = -table.adjustedContentInset.top
        let target = rest + (p >= 0.5
            ? PlaylistLayout101.listBarHideDistance : 0)
        UIView.animate(withDuration: 0.45, delay: 0,
                       usingSpringWithDamping: 0.85,
                       initialSpringVelocity: 0,
                       options: [.allowUserInteraction,
                                 .beginFromCurrentState]) {
            table.contentOffset = CGPoint(x: table.contentOffset.x,
                                          y: target)
        }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView,
                                  willDecelerate decelerate: Bool) {
        // (107) 第 1 项：仅杂志表收口吸附；墙本体无此回调
        // 既有实现，不受影响。
        if scrollView === magazineTable91, !decelerate {
            snapListBar107(scrollView)
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        if scrollView === magazineTable91 {
            snapListBar107(scrollView)
        }
        // (116) A⑨：快滑黑屏补采样——(114) blackfrac 只
        // 在 appear/rot 落点采样，快滑路径零样本、归因未
        // 证实（判读 §2⑨）。墙本体减速停稳后 +0.7s 补一
        // 个 trig=fling 样本（内部自带模式守卫），与停滚
        // flush rebase 的结清时序对读：flush 后仍 cov=0
        // 才是覆盖丢失，flush 前黑属顺延窗。
        if scrollView === collectionView {
            scheduleWallBlackfrac114(trig: "fling")
        }
    }

    @objc private func searchTapped102() {
        SearchHostPresenter.presentSearch(from: self)
    }

    /// 样式菜单开/收：自右上角弹簧缩放展开（锚点右上、
    /// scale .9＋上移 6 起步），收起同曲线反向；命中层随
    /// 展开接管内容区点按。
    @objc private func styleButtonTapped106() {
        guard let menu = styleMenu106 else { return }
        if styleMenuOpen106 {
            setStyleMenuOpen106(false)
            return
        }
        styleMenuOpen106 = true
        refreshStyleChrome106()
        // (110) 追加：菜单去蓝自证——四行 tint 逐行读回，
        // 任一行带蓝色分量（b>r+0.05 且非白系）即 blue=1。
        var blueFlag = 0
        for row in styleMenuRows106 {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            if row.tintColor.getRed(&r, green: &g, blue: &b, alpha: &a),
               b > r + 0.05, !(r > 0.9 && g > 0.9) { blueFlag = 1 }
        }
        Breadcrumbs.log("p110 menu deblue rows=\(styleMenuRows106.count) blue=\(blueFlag)")
        // (110) 追加：毛玻璃口径落痕（材质/字色/底不透明
        // 与否），视觉效果本身待真机签收。
        Breadcrumbs.log("p110 menu glass host=playlist"
            + " material=systemUltraThinMaterialDark tint=#FFFFFF opaque=0")
        styleMenuDismiss106?.isHidden = false
        menu.isHidden = false
        // (107) 第 3 项：自右上角（样式钮正下方锚点）弹
        // 簧展开——枢轴补偿变换，见 styleMenuFoldTransform107。
        menu.transform = styleMenuFoldTransform107()
        menu.alpha = 0
        UIView.animate(withDuration: 0.38, delay: 0,
                       usingSpringWithDamping: 0.85,
                       initialSpringVelocity: 0,
                       options: [.allowUserInteraction]) {
            menu.transform = .identity
            menu.alpha = 1
        }
        Breadcrumbs.log("p106 layout menu open=1")
    }

    private func setStyleMenuOpen106(_ open: Bool) {
        guard let menu = styleMenu106, styleMenuOpen106 != open else { return }
        styleMenuOpen106 = open
        if open {
            styleButtonTapped106()
            return
        }
        styleMenuDismiss106?.isHidden = true
        UIView.animate(withDuration: 0.3, delay: 0,
                       usingSpringWithDamping: 0.9,
                       initialSpringVelocity: 0,
                       options: [.allowUserInteraction]) {
            // (107) 第 3 项：收起同枢轴反向（缩回样式钮处）。
            menu.transform = self.styleMenuFoldTransform107()
            menu.alpha = 0
        } completion: { _ in
            menu.isHidden = true
            menu.transform = .identity
        }
        Breadcrumbs.log("p106 layout menu open=0")
    }

    @objc private func styleMenuDismissTapped106() {
        setStyleMenuOpen106(false)
    }

    @objc private func styleMenuRowTapped106(_ sender: UIButton) {
        setStyleMenuOpen106(false)
        if sender.tag == 3 {
            activatePoster102()
        } else {
            deactivatePoster102()
            switchPlaylistLayout93(sender.tag)
            refreshStyleChrome106()
        }
    }

    /// 进海报形态：缝由门控关掉让位（(106)：syncPoster-
    /// Chrome102 内 refreshPlaylistSeamGate106 按
    /// posterActive102 结算）、台常驻（海报层本就在台之
    /// 下）、海报数据以当前 entries 装配、起始位对齐当
    /// 前播放序位（无则 0）。
    private func activatePoster102() {
        guard let poster = posterView102 else { return }
        posterActive102 = true
        refreshPosterItems102(force: true)
        poster.isHidden = false
        poster.alpha = 0
        // (110) C2：进海报同走系统弹簧口径（与三视图互换同曲线）。
        UIView.animate(withDuration: 0.45, delay: 0,
                       usingSpringWithDamping: 0.92,
                       initialSpringVelocity: 0,
                       options: [.allowUserInteraction]) {
            poster.alpha = 1
        } completion: { [weak self] _ in
            // (110) 追加：海报进入收口重断言台形态（14:47 图证
            // 的变形正发生在此路径）。
            self?.reassertDeckAfterViewSwitch110("poster-in")
        }
        if let current = PlaybackEngine.shared.currentTrack,
           let idx = entries.firstIndex(where: { $0.id == current.id }) {
            poster.scrollTo(index: idx, animated: false)
        }
        syncPosterChrome102()
        refreshStyleChrome106()
        Breadcrumbs.log("p102 poster on n=\(entries.count)")
    }

    private func deactivatePoster102() {
        guard posterActive102 else { return }
        posterActive102 = false
        // (110) C2：退海报改弹簧淡出后隐藏（旧同帧硬隐退役）。
        if let poster = posterView102 {
            UIView.animate(withDuration: 0.45, delay: 0,
                           usingSpringWithDamping: 0.92,
                           initialSpringVelocity: 0,
                           options: [.allowUserInteraction]) {
                poster.alpha = 0
            } completion: { [weak self] _ in
                poster.isHidden = true
                poster.alpha = 1
                // (110) 追加：海报退出收口重断言台形态（14:47）。
                self?.reassertDeckAfterViewSwitch110("poster-out")
            }
        }
        syncPosterChrome102()
        refreshStyleChrome106()
        Breadcrumbs.log("p102 poster off")
        Breadcrumbs.log("p110 view switch poster=off spring=0.45/0.92")
    }

    /// entries 变更后刷新海报数据（浏览中不打断：海报
    /// 激活态跳过，退出重进时 force 装配）。
    private func refreshPosterItems102(force: Bool = false) {
        guard let poster = posterView102 else { return }
        if posterActive102 && !force { return }
        poster.setItems(entries.map {
            PosterView102.Item(title: $0.title,
                               artist: $0.subtitle ?? "",
                               picUrl: $0.picUrl)
        })
    }

#if !STORE_EDITION
    /// (94) 94-4：歌单缝「我喜欢」落点——与主页缝同目的
    /// 地（喜欢歌单的照片墙）：登录态取 userId → 用户歌
    /// 单中 specialType=5 者 → 全屏开墙。未登录/未找到/
    /// 失败均给可见反馈，不静默吞。
    private func openLikedFromSeam94() {
        Task { [weak self] in
            guard let self else { return }
            do {
                let status = try await NativeDataClient.shared.fetchLoginStatus()
                guard status.loggedIn, let uid = status.userId else {
                    NativePlaybackFailureToast.show(message: "先登录网易云才能打开我喜欢")
                    Breadcrumbs.log("p94 seam liked miss src=wall login=0")
                    return
                }
                let lists = try await NativeDataClient.shared
                    .fetchUserPlaylists(userId: uid)
                guard let liked = lists.first(where: { $0.isLikedCollection }) else {
                    NativePlaybackFailureToast.show(message: "没找到我喜欢的音乐歌单")
                    Breadcrumbs.log("p94 seam liked miss src=wall login=1")
                    return
                }
                let wall = WallPrototypeViewController(
                    playlistId: liked.id, title: liked.name,
                    coverUrl: liked.coverUrl)
                wall.modalPresentationStyle = .fullScreen
                wall.modalTransitionStyle = .crossDissolve
                wall.startPreload()
                self.present(wall, animated: true)
                Breadcrumbs.log("p94 seam liked open src=wall")
            } catch {
                NativePlaybackFailureToast.show(message: "我喜欢歌单加载失败")
                Breadcrumbs.log("p94 seam liked miss src=wall err=1")
            }
        }
    }

#endif
    /// 加入队列：已加载曲目整单追加（QueueManager
    /// .appendToQueue）；未加载时给可见反馈。
    private func appendPlaylistToQueue85() {
        guard !nativeTracks.isEmpty else {
            NativePlaybackFailureToast.show(message: "歌单还没加载完")
            return
        }
        QueueManager.shared.appendToQueue(nativeTracks.map { foliaTrack(for: $0) })
        NativePlaybackFailureToast.show(message: "已加入队列（\(nativeTracks.count) 首）")
        Breadcrumbs.log("seam85 append host=wall n=\(nativeTracks.count)")
    }

    private func planPlaylistSeam85IfNeeded() {
        guard !seamPlanned85, didCenterCamera, playlistSeam85 != nil else { return }
        seamPlanned85 = true
        // (106) 首规划按视图门控：网格才开缝（展开档宽
        // 188/252），其余视图开口 0；不再读共享持久键
        // SeamState85.levelHidden（主页缝的折叠态与歌单页
        // 缝显隐自 (106) 起脱钩）。
        let open = !posterActive102 && playlistLayout91 == 0
        seamGateOpen106 = open
        seamExpanded85 = open
        playlistSeam85?.setExpanded85(open)
        guard open else {
            wallLayout.seamOpenWidth85 = 0
            updatePlaylistSeam85Frame()
            Breadcrumbs.log("p106 layout view=\(currentViewName106()) seam=off")
            return
        }
        let width = PlaylistLayout101.seamExpandedWidth(
            viewWidth: view.bounds.width, viewHeight: view.bounds.height)
        let plan = wallLayout.seamPlan85(openWidth: width, preferX: nil)
        wallLayout.seamAnchorX85 = plan.anchor
        wallLayout.worldOrigin.x = plan.originX
        wallLayout.seamOpenWidth85 = width
        _ = wallLayout.refreshInstances()
        collectionView.reloadData()
        updatePlaylistSeam85Frame()
        Breadcrumbs.log("seam85 plan host=wall anchor=\(Int(plan.anchor))")
        Breadcrumbs.log("p106 layout view=\(currentViewName106()) seam=on")
        applyCapsuleLayout101()
    }

    /// 缝开合补间（与主页缝同式：CADisplayLink、开口
    /// 0.36s/相机 0.42s、easeInOut，逐帧走帧重建路径）。
    private func startSeamTween85(toWidth: CGFloat, toOriginX: CGFloat?) {
        seamTween85?.invalidate()
        seamTweenStart85 = CACurrentMediaTime()
        seamTweenFromWidth85 = wallLayout.seamOpenWidth85
        seamTweenToWidth85 = toWidth
        seamTweenFromOrigin85 = wallLayout.worldOrigin.x
        seamTweenToOrigin85 = toOriginX ?? wallLayout.worldOrigin.x
        seamTweenOrigin85 = toOriginX != nil
        let link = CADisplayLink(target: self, selector: #selector(seamTweenStep85(_:)))
        link.add(to: .main, forMode: .common)
        seamTween85 = link
    }

    @objc private func seamTweenStep85(_ link: CADisplayLink) {
        let duration = seamTweenOrigin85 ? 0.42 : 0.36
        let t = min(1, (CACurrentMediaTime() - seamTweenStart85) / duration)
        let e = t * t * (3 - 2 * t)
        wallLayout.seamOpenWidth85 = seamTweenFromWidth85
            + (seamTweenToWidth85 - seamTweenFromWidth85) * CGFloat(e)
        if seamTweenOrigin85 {
            wallLayout.worldOrigin.x = seamTweenFromOrigin85
                + (seamTweenToOrigin85 - seamTweenFromOrigin85) * CGFloat(e)
        }
        _ = wallLayout.refreshInstances()
        wallLayout.invalidateLayout()
        updatePlaylistSeam85Frame()
        if t >= 1 {
            link.invalidate()
            if seamTween85 === link { seamTween85 = nil }
            // (114) 第 4 条①：缝补间落定点补跑两行判定——
            // 开缝落定才启用两行几何、关缝落定才退出（补
            // 间途中 applyCapsuleLayout101 读「实际呈现」
            // 恒为旧形态，见 seamActuallyPresented114）。
            applyCapsuleLayout101()
        }
    }

    /// 缝帧逐帧收口（滚动/布局/补间/数据共用）。
    private func updatePlaylistSeam85Frame() {
        guard let seam = playlistSeam85 else { return }
        planPlaylistSeam85IfNeeded()
        let geo = wallLayout.seamGeometry85()
        // (106) 隐藏判定改读宿主门控（网格开/其余关），不
        // 再读共享持久键 SeamState85.levelHidden；关缝补间
        // 在飞时保持可见随开口收窄（与样板宽度过渡同式），
        // 补间落定且开口 <1 才整缝隐藏。
        let hidden = geo.width < 1
            || (!(seamGateOpen106 ?? false) && seamTween85 == nil)
        if hidden || geo.width < 1 {
            seam.isHidden = true
        } else {
            seam.isHidden = false
            seam.frame = CGRect(
                x: geo.screenX - geo.width / 2, y: 0,
                width: geo.width, height: view.bounds.height)
            seam.contentTopInset = view.safeAreaInsets.top + 56
            // (101) 第 1 项：两行台形态下内容底距按样板
            // 定版 150，其余维持 116。
            seam.contentBottomInset = view.safeAreaInsets.bottom
                + (capsuleTwoRow101
                    ? PlaylistLayout101.capsuleTwoRowContentBottom : 116)
            // (106) 缝只有展开档：内容淡出基准恒为展开宽。
            seam.contentOpacity = SeamState85.contentOpacity(
                rendered: geo.width, content: PlaylistLayout101.seamExpandedWidth(
                    viewWidth: view.bounds.width,
                    viewHeight: view.bounds.height))
        }
        // (106) 侧边竖标签恒隐：缝显隐由视图门控决定，无
        // 「点标签重开」语义。
        seamEdgeTab85?.isHidden = true
    }

    // MARK: 附加功能浮层（3.7 (60) 第 7 条，曲目墙宿主）
    //
    // 触发 = 点台身空白区（miniBarTapped 末路）；收起 = 与台闲
    // 置同钟 5 秒、点浮层外立即收起、台收起/退场时随台收起。
    // 进出动画在 MiniBarQuickRowOverlayView.setShown 内（系统
    // 弹簧 0.85、自台顶滑入＋淡入）。宠物站位以台顶为地面，
    // 浮层零干涉；台身 0.55s 长按切主题挂在台身上、浮层不在
    // 台内，其触摸不进该识别器，不受影响。

    private func showMiniQuickRowOverlay() {
        guard let overlay = miniQuickRowOverlay, !overlay.isShown else { return }
        overlay.setShown(true)
        Breadcrumbs.log("quickrow.overlay show host=wallproto")
        scheduleMiniQuickRowAutoHide()
    }

    private func hideMiniQuickRowOverlay(reason: String) {
        miniQuickRowHideWorkItem?.cancel()
        miniQuickRowHideWorkItem = nil
        guard let overlay = miniQuickRowOverlay, overlay.isShown else { return }
        overlay.setShown(false)
        Breadcrumbs.log("quickrow.overlay hide host=wallproto reason=\(reason)")
    }

    private func scheduleMiniQuickRowAutoHide() {
        miniQuickRowHideWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.hideMiniQuickRowOverlay(reason: "idle")
        }
        miniQuickRowHideWorkItem = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + Self.miniIdleCollapseDelay, execute: work)
    }

    /// 点浮层外立即收起：观察式识别器（不消费触摸）——落点在
    /// 浮层胶囊或点播台之内都不算「外」。
    @objc private func miniQuickRowOutsideTapped(_ gesture: UITapGestureRecognizer) {
        guard let overlay = miniQuickRowOverlay, overlay.isShown,
              let bar = miniBar else { return }
        let point = gesture.location(in: view)
        if overlay.frame.contains(point) || bar.frame.contains(point) { return }
        hideMiniQuickRowOverlay(reason: "outside-tap")
    }

    /// 显隐边沿的形态无动画复位：收起态不跨显隐周期残留。
    private func resetMiniBarFormInstant() {
        // (119) ②：瞬时复位前先停在飞 morph，内容段以展开
        // 终态归一（alpha 1＋transform 恒等），不许把接管
        // 中途的 scale/位移残值带进稳态。
        stopMiniBarMorph119()
        miniBarCollapsed = false
        setMiniBarForm(collapsed: false)
        setMiniBarContentsAlpha(1)
        DeckMorph119.applyCover(expandedness: 1, views: [miniCover])
        DeckMorph119.applyMeta(expandedness: 1,
                               views: [miniTitle, miniArtist,
                                       miniTimeElapsed, miniTimeDuration])
        DeckMorph119.applyButtons(expandedness: 1,
                                  views: [miniPlayButton, miniPrevButton,
                                          miniNextButton, miniConsoleButton])
        setMiniBarContentsInteractive(true)
    }

    /// 播放台内容同步：有当前曲才显示；封面优先引擎现图，缺了走
    /// 封面链按当前曲 id 校验后补。
    private func refreshMiniBar() {
        guard miniBar != nil else { return }
        let engine = PlaybackEngine.shared
        guard let track = engine.currentTrack else {
            miniLastTrackId = nil
            setMiniBarVisible(false)
            return
        }
        setMiniBarVisible(true)
        if track.id != miniLastTrackId {
            miniLastTrackId = track.id
            miniPetStage?.setTrack(id: track.id)
            // 切歌（3.7 (21)）：收起态先展开回完整形态，未
            // 收起则重置无操作计时——新歌先以完整形态亮相。
            if miniBarCollapsed { expandMiniBar() } else { resetMiniIdleTimer() }
        }
        miniTitle.text = track.title
        miniArtist.text = track.artist
        miniPlayButton.setImage(
            DeckGlyph82.image(engine.playbackState == .playing ? .pause : .play,
                              // (96) C 项：播放字形同步 21（回控制台口径，(95) 曾改 19）。
                              pointSize: 21),
            for: .normal)
        // (95) 第 11 条：setImage 后字形层重挂回 A4 子层
        // 之上（94-3 同款定向修法；(96) C 项 blur 盘已撤）。
        A4Chrome91.rehangGlyph(of: miniPlayButton)
        if let art = engine.currentArtwork {
            miniCover.image = art
        } else if let url = track.artworkURL {
            let raw = url.absoluteString
            let tier = NativeCoverLoader.tier(forPixelExtent: 126)
            if let proxied = NativeCoverLoader.shared.proxiedURLString(raw, tier: tier) {
                if let cached = NativeCoverLoader.shared.cachedImage(for: proxied,tier:tier) {
                    miniCover.image = cached
                } else {
                    miniCover.image = nil
                    let trackId = track.id
                    Task { [weak self] in
                        let image = await NativeCoverLoader.shared.image(for: proxied, tier: tier)
                        await MainActor.run {
                            guard let self,
                                  PlaybackEngine.shared.currentTrack?.id == trackId
                            else { return }
                            self.miniCover.image = image
                        }
                    }
                }
            }
        } else {
            miniCover.image = nil
        }
    }

    /// 点播放台封面定位（3.7 (13) #7；13.1 改点封面）：相机平滑
    /// 移到当前曲最近的一份拷贝并展开（时长按距离缩放、展开步
    /// 交叉淡化，治 13 真机「衔接不丝滑」）；当前曲不在本歌单
    /// 时给人话提示。
    /// 定位目标冻结（3.7 (13.2)，DS34）：点按瞬间定格目标 id/标题/
    /// 下标，飞行、校验、纠正全程用冻结值——飞行途中若发生切歌，
    /// 实时 currentTrack 已是下一首，拿它校验会把纠正带偏。
    private var locateTargetId: String?
    private var locateTargetTitle: String?
    private var locateTargetIndex: Int?
    private var locateReflied = false
    /// 本次飞行要展开的实例（校验时与当前展开态比对，区分落点错与
    /// 用户已接管展开态——独立审查中-1）；代次防旧校验在新飞行途中
    /// 误触发（低-2）。
    private var locateFlightInstanceId: String?
    private var locateGeneration = 0

    /// P6 落点强调（3.7 (40) 项9）：飞行落定、展开交叉淡化
    /// 后，墙面以 1.02 蓄势经系统弹簧（0.5s / damping
    /// 0.85，与迷你台收起弹簧同参）落回 1.0，给落点弹性
    /// 收尾，替原「淡化完即硬停」；完成复位 transform、
    /// 无残留遮罩/缩放。展开本身仍走既有交叉淡化，不另
    /// 造 morph（(13) 已否伪 morph 与播放页动画打架）。
    private func emphasizeLocateLanding() {
        Breadcrumbs.log("locate land settle begin")
        guard !FoliaMotion62.reduced(.queueCollage) else {
            collectionView.transform = .identity
            Breadcrumbs.log("locate land settle end reduced=1")
            return
        }
        collectionView.transform = CGAffineTransform(scaleX: 1.02, y: 1.02)
        UIView.animate(withDuration: 0.5, delay: 0,
                       usingSpringWithDamping: 0.85, initialSpringVelocity: 0.1,
                       options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState]) {
            self.collectionView.transform = .identity
        } completion: { [weak self] _ in
            self?.collectionView.transform = .identity
            Breadcrumbs.log("locate land settle end")
        }
    }

    private func locateCurrentTrack(via: String = "cover") {
        // (85) 第 2 条：定位全程落痕；(86) 第 3 条见证升
        // locate86（via/result/fail）。
        // port88：via=avatar 入口（工具条/缝头像点按）随头
        // 像摘除退役，现行调用方只剩 cover（封面区/呈现后
        // 消费）；via 参数保留备查。
        Breadcrumbs.log("locate86 via=\(via) host=wall")
        locateGeneration += 1
        guard let current = PlaybackEngine.shared.currentTrack else {
            // (81) 第 2 条：无在播曲目不静默，给可见反馈。
            Breadcrumbs.log("locate miss81 fb=none")
            Breadcrumbs.log("locate86 result=none host=wall")
            NativePlaybackFailureToast.show(message: "现在没有正在播放的歌曲")
            return
        }
        let currentId = current.id
        // 全部匹配都数：id 若重复，firstIndex 会命中第一个而非本曲，
        // sameId>1 时面包屑立现（DS34 字段清单）。
        let matches = entries.indices.filter { entries[$0].id == currentId }
        locateTargetId = currentId
        locateTargetTitle = current.title
        locateTargetIndex = matches.first
        locateReflied = false
        Breadcrumbs.log("locate start target=\(currentId) title=\(current.title) "
            + "queueIndex=\(matches.first ?? -1) sameId=\(matches.count) "
            + "ui=\(miniTitle.text ?? "") entries=\(entries.count)/\(wallLayout.totalEntries)")
        guard let queueIndex = matches.first else {
            // (86) 第 3 条：miss 分支与 (85) 主页口径对齐——
            // 不许改开舞台冒充定位（(81) 的 fb=stage 改绑
            // 退役）：只给可见反馈＋locate86 fail 落痕。
            Breadcrumbs.log("locate miss81 fb=toast target=\(currentId)")
            Breadcrumbs.log("locate86 result=fail why=miss host=wall")
            NativePlaybackFailureToast.show(message: "正在播放的歌曲不在这个歌单里")
            return
        }
        let scale = wallLayout.cameraScale
        let viewWorldW = Double(collectionView.bounds.width) / scale
        let viewWorldH = Double(collectionView.bounds.height) / scale
        let centerX = Double(wallLayout.worldOrigin.x) + viewWorldW / 2
        let centerY = Double(wallLayout.worldOrigin.y) + viewWorldH / 2
        // (85) 审计三死点：locateNearestInstance 返回 nil
        // 不许静默 return——落 fail（旧版在此无声退出、
        // 「locate start」之后再无下文无法判读）；(86)
        // 见证名升 locate86。
        guard let target = WallGeometry.locateNearestInstance(
            geometry: wallLayout.geometry, totalEntries: wallLayout.totalEntries,
            queueIndex: queueIndex, pointX: centerX, pointY: centerY,
            metrics: wallLayout.metrics) else {
            Breadcrumbs.log("locate86 result=fail why=nilinst host=wall")
            NativePlaybackFailureToast.show(message: "定位失败：找不到这首歌的位置")
            return
        }
        if wallLayout.expandedInstanceId != nil {
            wallLayout.expandedInstanceId = nil
            wallLayout.refreshInstances()
            collectionView.reloadData()
        }
        let targetOrigin = CGPoint(
            x: CGFloat(target.rect.x + target.rect.width / 2 - viewWorldW / 2),
            y: CGFloat(target.rect.y + target.rect.height / 2 - viewWorldH / 2))
        // 时长按距离缩放：远距离仍是 0.45 秒会显得猛冲急停（13.1）。
        let distance = hypot(targetOrigin.x - wallLayout.worldOrigin.x,
                             targetOrigin.y - wallLayout.worldOrigin.y)
        let duration = min(0.85, max(0.45, Double(distance) * 0.00035))
        animateWorldOrigin(to: targetOrigin, duration: duration) { [weak self] in
            guard let self else { return }
            // 落点展开（(62) 尾波第 6 组：原 hero 快照放大已摘
            // 除，走 animateHeroExpansion 的非 hero 路径——布局
            // 弹簧重排落位）。
            self.wallLayout.expandedInstanceId = target.instanceId
            self.animateHeroExpansion(heroImage: nil, sourceFrame: nil,
                                      targetInstanceId: target.instanceId) { [weak self] in
                guard let self else { return }
                self.emphasizeLocateLanding()
                // 落点校验（3.7 (13.2)）：展开落定后核对展开的
                // 确实是冻结目标，不是就纠正/重飞，全程面包屑。
                self.locateFlightInstanceId = target.instanceId
                let gen = self.locateGeneration
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    self?.verifyLocateLanding(generation: gen)
                }
            }
        }
    }

    /// 落点校验与纠正（3.7 (13.2)）：展开实例的条目 id 与冻结目标
    /// 不符时，先在当前实例集里找同 queueIndex 的实例改展开；找不
    /// 到允许重飞一次；再失败记 FAIL 并给人话提示。
    private func verifyLocateLanding(generation: Int) {
        guard let targetId = locateTargetId,
              let targetIndex = locateTargetIndex else { return }
        // 代次过期（新定位已起飞）或展开态已被用户接管（收起/改展开
        // 了别的卡）：不判落点错，收手（独立审查中-1/低-2）。
        guard generation == locateGeneration,
              wallLayout.expandedInstanceId == locateFlightInstanceId else {
            Breadcrumbs.log("locate verify skipped gen=\(generation)/\(locateGeneration)")
            return
        }
        let expanded = wallLayout.instances.first {
            $0.instanceId == wallLayout.expandedInstanceId
        }
        let gotId = expanded.flatMap {
            $0.queueIndex < entries.count ? entries[$0.queueIndex].id : nil
        }
        if gotId == targetId {
            Breadcrumbs.log("locate ok target=\(targetId) queueIndex=\(targetIndex)")
            Breadcrumbs.log("locate86 result=ok host=wall")
            return
        }
        let gotTitle = expanded.flatMap {
            $0.queueIndex < entries.count ? entries[$0.queueIndex].title : nil
        }
        Breadcrumbs.log("locate verify FAIL expected=\(targetId) "
            + "got=\(gotId ?? "nil") expandedQueueIndex=\(expanded?.queueIndex ?? -1) "
            + "expectedTitle=\(locateTargetTitle ?? "") gotTitle=\(gotTitle ?? "nil")")
        // 纠正：同 queueIndex 的拷贝挑离视口中心最近的一份（低-1），
        // 改完复验 id，仍不符继续走重飞/失败路径，不静默收场。
        let scale = wallLayout.cameraScale
        let centerX = Double(wallLayout.worldOrigin.x)
            + Double(collectionView.bounds.width) / scale / 2
        let centerY = Double(wallLayout.worldOrigin.y)
            + Double(collectionView.bounds.height) / scale / 2
        let correct = wallLayout.instances
            .filter { $0.queueIndex == targetIndex }
            .min { a, b in
                let da = pow(a.rect.x + a.rect.width / 2 - centerX, 2)
                    + pow(a.rect.y + a.rect.height / 2 - centerY, 2)
                let db = pow(b.rect.x + b.rect.width / 2 - centerX, 2)
                    + pow(b.rect.y + b.rect.height / 2 - centerY, 2)
                return da < db
            }
        if let correct,
           correct.queueIndex < entries.count,
           entries[correct.queueIndex].id == targetId {
            wallLayout.expandedInstanceId = correct.instanceId
            locateFlightInstanceId = correct.instanceId
            wallLayout.refreshInstances()
            collectionView.reloadData()
            Breadcrumbs.log("locate corrected instance=\(correct.instanceId) entry=\(targetId)")
            return
        }
        if !locateReflied {
            locateReflied = true
            Breadcrumbs.log("locate refly target=\(targetId) queueIndex=\(targetIndex)")
            locateCurrentTrackFrozen()
            return
        }
        // 失败提示直接报双歌名（13.3，DS35 最小证据要求）：用户一张
        // 截图就能定案落点错在哪，不必再取日志。歌名各截 12 字防
        // 长名把胶囊撑截断（13.3 独立审查低-3），全名在面包屑里。
        let wantShort = String((locateTargetTitle ?? targetId).prefix(12))
        let gotShort = String((gotTitle ?? "未知").prefix(12))
        let failText = "定位失败：要找《\(wantShort)》，落到《\(gotShort)》"
        // 瞬时提示（3.7 (54) 工作流 L）：改走窗口级 toast，
        // 双歌名证据文案不变（全名仍在面包屑）。
        NativePlaybackFailureToast.show(message: failText)
    }

    /// 重飞（校验纠正专用）：目标已冻结，直接按冻结下标找最近拷贝，
    /// 不重读 currentTrack（防切歌竞态把目标带偏，DS34）。
    private func locateCurrentTrackFrozen() {
        locateGeneration += 1
        guard let targetIndex = locateTargetIndex else { return }
        let scale = wallLayout.cameraScale
        let viewWorldW = Double(collectionView.bounds.width) / scale
        let viewWorldH = Double(collectionView.bounds.height) / scale
        let centerX = Double(wallLayout.worldOrigin.x) + viewWorldW / 2
        let centerY = Double(wallLayout.worldOrigin.y) + viewWorldH / 2
        guard let target = WallGeometry.locateNearestInstance(
            geometry: wallLayout.geometry, totalEntries: wallLayout.totalEntries,
            queueIndex: targetIndex, pointX: centerX, pointY: centerY,
            metrics: wallLayout.metrics) else {
            // (85) 审计三死点：重飞路同一静默点补落痕；
            // (86) 见证名升 locate86。
            Breadcrumbs.log("locate86 result=fail why=nilinst host=wall src=frozen")
            return
        }
        if wallLayout.expandedInstanceId != nil {
            wallLayout.expandedInstanceId = nil
            wallLayout.refreshInstances()
            collectionView.reloadData()
        }
        let targetOrigin = CGPoint(
            x: CGFloat(target.rect.x + target.rect.width / 2 - viewWorldW / 2),
            y: CGFloat(target.rect.y + target.rect.height / 2 - viewWorldH / 2))
        let distance = hypot(targetOrigin.x - wallLayout.worldOrigin.x,
                             targetOrigin.y - wallLayout.worldOrigin.y)
        let duration = min(0.85, max(0.45, Double(distance) * 0.00035))
        animateWorldOrigin(to: targetOrigin, duration: duration) { [weak self] in
            guard let self else { return }
            // 落点展开：与 locateCurrentTrack 同口径，走
            // animateHeroExpansion 非 hero 路径（(62) 尾波第 6
            // 组已摘快照放大）。
            self.wallLayout.expandedInstanceId = target.instanceId
            self.animateHeroExpansion(heroImage: nil, sourceFrame: nil,
                                      targetInstanceId: target.instanceId) { [weak self] in
                guard let self else { return }
                self.emphasizeLocateLanding()
                self.locateFlightInstanceId = target.instanceId
                let gen = self.locateGeneration
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    self?.verifyLocateLanding(generation: gen)
                }
            }
        }
    }

    /// 世界原点插值动画（定位专用）：CADisplayLink 按屏幕刷新
    /// 驱动（DS31：Timer 与刷新不同步、真机易抖），逐帧走既有
    /// 折叠同款更新（refreshInstances + 身份变了才 reloadData）。
    private func animateWorldOrigin(to target: CGPoint, duration: TimeInterval,
                                    completion: @escaping () -> Void) {
        locateLink?.invalidate()
        locateStartOrigin = wallLayout.worldOrigin
        locateTargetOrigin = target
        locateDuration = duration
        locateStartTime = CACurrentMediaTime()
        locateCompletion = completion
        // P6 飞行起飞留痕（3.7 (40) 项9）：弹簧口径与参数供
        // 真机对账（damping 与全仓既有弹簧 0.85–0.88 同族）。
        Breadcrumbs.log("locate flight spring begin dur=\(String(format: "%.2f", duration)) damping=0.85")
        let link = CADisplayLink(target: self, selector: #selector(locateTick(_:)))
        link.add(to: .main, forMode: .common)
        locateLink = link
    }

    /// P6 弹簧进度（3.7 (40) 项9）：欠阻尼弹簧阶跃响应
    /// （ζ=0.85、归一化 ω=6），替原 easeInOut 三次曲线
    /// （raw<0.5 ? 2raw² : …）——原曲线中段近匀速、末端
    /// 硬停，是真机「近匀速长距离平移 + 突兀落点」的主因。
    /// 弹簧进度起步速度为零、中段快、末段自然减速收敛，
    /// 超调约 0.6%（不可见量级），raw≥1 由 tick 精确吸附
    /// 目标点。位置与缩放共用同一进度（见 locateTick 的
    /// 钟形缩放），不分段、不另起第二支动画。
    private static func locateSpringProgress(_ raw: Double) -> Double {
        guard raw > 0 else { return 0 }
        guard raw < 1 else { return 1 }
        let zeta = 0.85
        let omega = 6.0
        let omegaD = omega * (1 - zeta * zeta).squareRoot()
        let envelope = exp(-zeta * omega * raw)
        let ratio = zeta / (1 - zeta * zeta).squareRoot()
        return 1 - envelope * (cos(omegaD * raw) + ratio * sin(omegaD * raw))
    }

    @objc private func locateTick(_ link: CADisplayLink) {
        let raw = min((link.timestamp - locateStartTime) / locateDuration, 1)
        let eased = Self.locateSpringProgress(raw)
        wallLayout.worldOrigin = CGPoint(
            x: locateStartOrigin.x + (locateTargetOrigin.x - locateStartOrigin.x) * CGFloat(eased),
            y: locateStartOrigin.y + (locateTargetOrigin.y - locateStartOrigin.y) * CGFloat(eased))
        // 缩放同支弹簧（P6）：飞行中段轻微放大（钟形，峰值
        // 1.03、由同一弹簧进度驱动），落点回到 1.0——位置
        // 与缩放同曲线插值，无分段跳变；Reduce Motion 不缩放。
        if FoliaMotion62.reduced(.queueCollage) {
            collectionView.transform = .identity
        } else {
            let bell = CGFloat(eased * (1 - eased) * 4)
            collectionView.transform = CGAffineTransform(scaleX: 1 + 0.03 * bell,
                                                         y: 1 + 0.03 * bell)
        }
        // (58)：身份判定改用 refreshInstances 返回值（全序列
        // 对比，代指旧 setIdentity 首/尾/计数口径）。
        // (59) 工作流一同修：飞行逐 tick 只写 attributesCache
        // 时 CV 不重读、画面冻在起点（与滚动同病），身份未变
        // 时显式失效布局让本 tick 的帧上屏。
        if wallLayout.refreshInstances() {
            collectionView.reloadData()
        } else {
            wallLayout.invalidateLayout()
        }
        if raw >= 1 {
            link.invalidate()
            locateLink = nil
            // 落点定格干净：原点精确吸附目标、缩放复位，
            // 不留钟形缩放残值给后续展开/歌词锚定。
            wallLayout.worldOrigin = locateTargetOrigin
            wallLayout.refreshInstances()
            wallLayout.invalidateLayout()
            collectionView.transform = .identity
            Breadcrumbs.log("locate flight spring end")
            let done = locateCompletion
            locateCompletion = nil
            done?()
        }
    }

    /// 旋转冻结（3.7 (58) 定稿③补：曲目墙此前从不置冻结，旋转
    /// 期间每中间 bounds 都触发全量重算——与主页墙 (57) A2 同款
    /// 口径）：旋转开始即冻结（动画期间零重算、保留落定前最后
    /// 一套实例/属性随系统变换呈现），coordinator completion
    /// 一次性解冻收尾；中途反向再转只有最新一代 completion
    /// 收尾（代际守卫同主页墙）。
    override func viewWillTransition(to size: CGSize,
        with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        guard viewIfLoaded != nil, collectionView != nil else { return }
        let fromSize = view.bounds.size
        guard size != fromSize else { return }
        wallRotationGeneration += 1
        let generation = wallRotationGeneration
        wallLayout.setRotationFrozen(true)
        // (73) 岛层守护转场期暂停（同主页墙）。
        PetIslandLayer.setRefrontSuspended(true)
        Breadcrumbs.log("wall.rotate freeze gen=\(generation) wall=tracks"
            + " from=\(Int(fromSize.width))x\(Int(fromSize.height))"
            + " to=\(Int(size.width))x\(Int(size.height))")
        // (114) 第 9 条：旋转前几何对账（与 landed 的 post 行成对分判）。
        playlistRotTrace114(phase: "pre")
        coordinator.animate(alongsideTransition: { [weak self] _ in
            guard let self else { return }
            // (75) 工具条朝向组随转场首帧切换（同主页墙）。
            self.applySeamBandOrientation(portrait: size.width < size.height)
            // (73) 重排提前到转场首帧（同主页墙 (73) 注）：
            // 落定帧不再有旧布局→新布局的 snap。
            guard generation == self.wallRotationGeneration else { return }
            self.wallLayout.setRotationFrozen(false)
            self.wallLayout.invalidateLayout()
            // prepare 若因尺寸类别变化换了实例集，同步 reload。
            if self.wallLayout.lastIdentityChanged {
                self.collectionView.reloadData()
            }
        }) { [weak self] _ in
            guard let self else { return }
            PetIslandLayer.setRefrontSuspended(false)
            PetIslandLayer.shared.refrontIfNeeded()
            guard generation == self.wallRotationGeneration else {
                Breadcrumbs.log("wall.rotate superseded gen=\(generation) wall=tracks")
                return
            }
            Breadcrumbs.log("wall.rotate landed gen=\(generation) wall=tracks"
                + " size=\(Int(size.width))x\(Int(size.height))"
                + " instances=\(self.wallLayout.instances.count)"
                + " latticeComputes=\(self.wallLayout.latticeComputeCount)")
            // (86) 第 5 条：收起轨宽按新朝向重写（同点收尾）。
            self.refreshTrackWidth86(portrait: size.width < size.height)
            // (106) 缝宽按新朝向重结算（188↔252）：门控同态
            // 也重规划开口宽，落一条 p106 自证行。
            self.refreshPlaylistSeamGate106()
            Breadcrumbs.log("p106 layout view=\(self.currentViewName106())"
                + " seam=\((self.seamGateOpen106 ?? false) ? "on" : "off")"
                + " rot=1")
            // (114) 第 9 条：落定取景复验取代 (113) rotfix——
            // 先 layoutIfNeeded 落定真实帧，再按真实 bounds
            // 复验 scale＋覆盖（旧制用转场目标 size 定 scale、
            // 且只在 scale 变时才 refresh，覆盖无人复验，滞
            // 留态由此进静态页；判读见 revalidateWallFraming114
            // 注）。post 落痕 deferred 一 tick 读真值。
            self.view.layoutIfNeeded()
            self.revalidateWallFraming114(trigger: "rot")
            self.playlistRotTrace114(phase: "post", deferred: true)
            self.scheduleWallBlackfrac114(trig: "rot")
            // (112) 旋转落定帧级复核（墙面宿主）：期望宽按
            // 新尺寸单源（min(宽,高)−24）、期望中心＝新中线。
            // (114) 第 4 条④：换 settle114 只断言，期望走
            // deckSpec114 约束单源（completion 已落定，
            // morphDuration 传 0.1 走 100ms 下限）。
            if self.miniBarPresented, let bar = self.miniBar {
                _ = DeckShell110.settle114(
                    host: "wall", page: "playlist", bar: bar,
                    blur: self.miniBlurView,
                    glass: self.miniGlassTint,
                    theme: self.miniThemeLayer,
                    spec: self.deckSpec114(
                        collapsed: self.miniBarCollapsed),
                    morphDuration: 0.1,
                    seam: self.seamActuallyPresented114())
            }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // (92) 任务 11：版式键可能被主页缝开关改过，出现时重读对齐。
        refreshPlaylistLayoutFromDefaults92()
        // port88：(86) 第 3 条的缝头像账户态随出现刷新已退役。
        // (72) 单宿主认领：本页在前时迷你台形态归本宿主；
        // 形态与共享旗标不一致时无动画对齐一次（交接不跳变）。
        MiniBarSingleHost.shared.claim("wallproto")
        if miniBarPresented,
           miniBarCollapsed != MiniBarSingleHost.shared.sharedCollapsed {
            let target = MiniBarSingleHost.shared.sharedCollapsed
            miniBarCollapsed = target
            miniPetStage?.barFormChanged(collapsed: target)
            setMiniBarForm(collapsed: target)
            setMiniBarContentsAlpha(target ? 0 : 1)
            setMiniBarContentsInteractive(!target)
        }
        lyricClockDriver.start()
        progressDriver.start()
        miniThemeLayer?.setHostVisible(true)
        // (113) §1.5/§七.1a：appear 边沿 deck 重断言（治
        // 导航路径畸形——(112) 实测 appear 后零检查）。
        deckNavAssert114(trigger: "willAppear")
        // (70) B3：出现边沿先按几何核一次形态/识别器同步。
        resyncMiniBarFormToGeometry70()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // (72) 单宿主让位（底层宿主在自己的 appear 里接认领）。
        MiniBarSingleHost.shared.release("wallproto")
        lyricClockDriver.stop()
        // 翻行 observer 随墙消失解绑防泄漏（回墙后 tick 重新绑定）。
        lyricFlipDriver.unbind()
        // 迷你台无操作计时随墙消失取消（回墙 viewDidAppear 续命）。
        cancelMiniIdleTimer()
        setLyricOverlayVisible(false)
        progressDriver.stop()
        miniThemeLayer?.setHostVisible(false)
        locateLink?.invalidate()
        locateLink = nil
        locateCompletion = nil
        // P6 状态干净（3.7 (40) 项9）：飞行途中离墙时缩放
        // 必须复位，不许把钟形缩放残值带回下次露面。
        collectionView.transform = .identity
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // (99) 第 3 条：迷你台单实例仲裁认领（见
        // MiniBarArbiter99）——露面即成为唯一可见宿主。
        MiniBarArbiter99.shared.claim(host: "wallproto", bar: miniBar)
        // (70) B3：布局落定后再核一次（viewWillAppear 时帧
        // 可能仍是旧值），失同步在此收口。
        resyncMiniBarFormToGeometry70()
        // (113) §1.5：布局落定后 deck 再断言一次（帧已终值）。
        deckNavAssert114(trigger: "didAppear")
        // (114) 第 9 条：appear 取景复验＋下半屏黑占比探针
        // （治旋转滞留态在静态页永久存留——旧制 appear 不
        // 复验 scale/覆盖）。
        revalidateWallFraming114(trigger: "appear")
        scheduleWallBlackfrac114()
        // (75) 工具条首启定向兜底（同主页墙）。
        applySeamBandOrientation(portrait: view.bounds.width < view.bounds.height)
        Breadcrumbs.log("wall.appear kind=playlist")
        Breadcrumbs.log("tracks appear playlist=\(playlistId)")
        // (82) 第 4 条：岛中央簇强制重发（页态=wall）。
        PetIslandLayer.shared.forceResendCenter82(page: "wall")
        // (62) 尾波第 5 组：种子先于呈现落地时在此消费待定位
        // （种子后到则由 loadEntries 落点消费，标志只认一次）。
        if locateCurrentTrackWhenReady, !entries.isEmpty {
            locateCurrentTrackWhenReady = false
            locateCurrentTrack()
        }
        // (110) 追加：主页缝胶囊第 4 段（海报）的待办请求——
        // 主页侧只立旗（不写 playlistLayout91 键，海报是叠
        // 加态），歌单页露面时消费一次进海报。
        if UserDefaults.standard.bool(forKey: "foliaPosterRequest110") {
            UserDefaults.standard.removeObject(forKey: "foliaPosterRequest110")
            if !entries.isEmpty {
                activatePoster102()
                Breadcrumbs.log("p110 poster req consumed src=home-seam")
            }
        }
        Breadcrumbs.samplerStart()
        refreshMiniBar()
        // 迷你台无操作计时（3.7 (21)）：回墙即续命（在场且
        // 完整形态才起，resetMiniIdleTimer 内部把关）。
        resetMiniIdleTimer()
        // 转场落位（3.7 (40) 项8）：入场 1.04 蓄势的收回改系统
        // 弹簧（原为 0.35s curveEaseOut 非弹簧收尾，与主页侧
        // crossDissolve 叠化不在同一族、落点生硬）。与 (23)
        // 齿轮进主页的叠化直溶同族：交叉淡化（present 侧
        // .crossDissolve）+ 轻微缩放弹簧落位；完成复位
        // transform，不留残留缩放。Reduce Motion 直接落位。
        Breadcrumbs.log("transition poster settle begin playlist=\(playlistId)")
        if FoliaMotion62.reduced(.playlistExpand) {
            collectionView.transform = .identity
            Breadcrumbs.log("transition poster settle end reduced=1")
        } else {
            UIView.animate(withDuration: 0.55, delay: 0,
                           usingSpringWithDamping: 0.86, initialSpringVelocity: 0.12,
                           options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState]) {
                self.collectionView.transform = .identity
            } completion: { [weak self] _ in
                self?.collectionView.transform = .identity
                Breadcrumbs.log("transition poster settle end playlist=\(self?.playlistId ?? "-")")
            }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        Breadcrumbs.samplerStop()
        Breadcrumbs.log("tracks disappear playlist=\(playlistId)")
    }

    /// 失败态点按失败贴纸重试（3.7 (54) 工作流 L）：行动胶囊
    /// 撤除后，最终失败的重试入口落在失败陪衬贴纸 cat-03 上
    /// （stickerEnsureViews 给它开交互 + 本手势）——原胶囊
    /// statusTapped 的重置口径逐字保留（计数清零、重新加载）。
    @objc private func failureStickerTapped() {
        guard loadFailed else { return }
        Breadcrumbs.log("wallproto failure-sticker tap action=retry")
        loadFailed = false
        loadAttempts = 0
        loadEntries()
    }

    /// (75) 工具条朝向切换（与主页墙同构）。
    func applySeamBandOrientation(portrait: Bool) {
        guard seamBandIsPortrait != portrait,
              !seamBandPortrait.isEmpty, !seamBandLandscape.isEmpty else { return }
        seamBandIsPortrait = portrait
        NSLayoutConstraint.deactivate(portrait ? seamBandLandscape : seamBandPortrait)
        NSLayoutConstraint.activate(portrait ? seamBandPortrait : seamBandLandscape)
        Breadcrumbs.log("seam.wrap75 host=tracks portrait=\(portrait ? 1 : 0)")
    }

    /// 歌单页导航台装配（(62) 追加三、(74) 修订、(75) 再修）：
    /// 与主页同款缝合工具条。几何（先量后装、零重叠）：本
    /// 面顶部行有关闭键（safeArea.top+8 起 44 高、右缘内
    /// 44 宽），工具条整排内容宽 356pt——同高装配时右端让
    /// 关闭键只剩 317pt 装不下，故内容行仍落关闭键行下方
    /// 一排。(75) 竖屏改绕岛带：条体钉屏幕顶边全宽、高
    /// 165（凹口 0–56＋页眉空带＋内容行 115–159＋底衬 6，
    /// 内容行顶 115 与 (74) 的 safeArea.top+56 同位、与关
    /// 闭键纵向零交叠），关闭键容器提至带上层（展开态不
    /// 被毛玻璃盖）；横屏回 (74) 侧锚组（top = safeArea
    /// .top + 56、leading 贴安全区左缘避岛、trailing −12）。
    /// 动作语义（(75) 第 7 项修订）：全局面（设置/账户/
    /// 搜索/导播台）在本面就地展开（SeamToolbarForwarding
    /// .performInPlace）；主页墙状态动作（切段/布局/沉浸/
    /// Lattice/更多）才转发回主页执行（forward），不在本
    /// 面另造行为。
    /// (75) 加载页零帧：背板在场期间整条隐藏（见装配尾）。
    private func installPlaylistSeamToolbar() {
#if STORE_EDITION
        // v1.5 Miller 令：控制台整排删除（商店版极简化），
        // 本面不装工具条、不留命中垫；设置入口只留主页右
        // 上角齿轮。
        Breadcrumbs.log("store.console removed host=installPlaylistSeamToolbar")
        return
#endif
        let toolbar = SeamToolbarView()
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.wrapIslandEnabled = true
        toolbar.contentRowTop = 115
        view.addSubview(toolbar)
        let bandP: [NSLayoutConstraint] = [
            toolbar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: view.topAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 165),
        ]
        let bandL: [NSLayoutConstraint] = [
            toolbar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            toolbar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            toolbar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 56),
            toolbar.heightAnchor.constraint(equalToConstant: 44),
        ]
        seamBandPortrait = bandP
        seamBandLandscape = bandL
        applySeamBandOrientation(
            portrait: UIScreen.main.bounds.width < UIScreen.main.bounds.height)
        if let home = SeamToolbarForwarding.findHomeWall(from: self) {
            let state = home.seamToolbarInitialState
            toolbar.setSegment(state.segment)
            toolbar.setLayoutMode(grid: state.grid)
        }
        // port88：工具条账户态回填（applyAccountState）随头
        // 像摘除退役，本条建成即无头像（port88 bar 见证）。
        toolbar.onSegmentChanged = { [weak self] segment in
            guard let self else { return }
            SeamToolbarForwarding.forward("segment-\(segment.crumbName)", from: self)
        }
        // port88：(85) 第 2 条的工具条头像绑定位随头像摘除
        // 退役；locateCurrentTrack 只剩 cover 入口（封面区/
        // 呈现后消费）。账户卡入口只剩设置页账户组。
        toolbar.onSearchTapped = { [weak self] in
            guard let self else { return }
            SeamToolbarForwarding.performInPlace("search", from: self, toolbar: toolbar)
        }
        toolbar.onSettingsTapped = { [weak self] in
            guard let self else { return }
            SeamToolbarForwarding.performInPlace("settings", from: self, toolbar: toolbar)
        }
        toolbar.onGuideTapped = { [weak self] in
            guard let self else { return }
            SeamToolbarForwarding.performInPlace("guide", from: self, toolbar: toolbar)
        }
        toolbar.onLatticeTapped = { [weak self] in
            guard let self else { return }
            SeamToolbarForwarding.forward("lattice", from: self)
        }
        toolbar.onLayoutTapped = { [weak self] in
            guard let self else { return }
            SeamToolbarForwarding.forward("layout", from: self)
        }
        toolbar.onFullscreenTapped = { [weak self] in
            guard let self else { return }
            SeamToolbarForwarding.forward("fullscreen", from: self)
        }
        playlistSeamToolbar = toolbar
        // (75) 加载页零帧（Miller 20:29 点名）：拍立得背板
        // 在场期间工具条整条隐藏——收起横线与展开条都不许
        // 出现在加载页上；背板淡出完成（onFadedOut）才恢复。
        // 背板若在装配前已被 dismiss（快路径），其 fadeOut
        // 完成回调仍会触发恢复，隐藏不会残留。
        if let backdrop {
            toolbar.isHidden = true
            backdrop.onFadedOut = { [weak toolbar] in
                toolbar?.isHidden = false
                Breadcrumbs.log("seam.wrap75 loading=done bar=back")
            }
            Breadcrumbs.log("seam.wrap75 loading bar=hidden")
        }
        Breadcrumbs.log("wall.seam.playlist installed")
    }

    @objc private func closeTapped() {
        Breadcrumbs.log("wall.chrome.close kind=playlist")
        // 拍立得背板关闭契约（3.7 (24) 起）：旋转动画取消后
        // requestClose 恒放行，点关闭即收墙。
        if let backdrop, !backdrop.requestClose() { return }
        dismiss(animated: true)
    }

    // (76) ⑧：✕ 的按压反馈 closePressBegan/Ended 随钮一
    // 并撤除（作用对象 closeChromeView 已不存在）。

    // (74) wallSettingsTapped 已随墙内独立齿轮一并撤除：
    // 本面设置入口 = 工具条齿轮（转发回主页开设置面板）。

    // MARK: - 预加载（等首批数据再 present，DS 第二十四轮栈首）

    /// 提前触发 view 加载（连带 loadEntries 开跑）：主页墙点按时先
    /// 调它，再 awaitSeed 短等，命中就带内容 present。
    func startPreload() {
        loadViewIfNeeded()
    }

    /// 等种子（首批条目）落地；超时返回当前状态（多半 false），
    /// 调用方照常 present、由氛围底兜住剩余等待。
    func awaitSeed(timeout: TimeInterval) async -> Bool {
        if seedReady { return true }
        return await withCheckedContinuation { continuation in
            seedWaiters.append(continuation)
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                await MainActor.run { self?.flushSeedWaiters() }
            }
        }
    }

    /// 在主线程统一唤醒等待者（种子落地与超时共用，保证只唤醒一次）。
    private func flushSeedWaiters() {
        let waiters = seedWaiters
        seedWaiters.removeAll()
        waiters.forEach { $0.resume(returning: seedReady) }
    }

    // MARK: - 数据

    private func loadEntries() {
        loadAttempts += 1
        // 贴纸层（3.7 (24)，纯新增）：新一轮加载先收空态贴纸。
        stickerLoadStarted()
        Task { [weak self] in
            guard let self else { return }
            // (117) 种子分段计时：begin→detail 两行夹住首趟往
            // 返，与既有 p97 seed asm（装配段）拼出种子全程构
            // 成。(116) 实测 appear→seed ok 6.97s 而 asm 仅
            // 52ms，时间全在往返里；往返内部再由数据层
            // p117 seed seg detail 拆 cookie/http 两段。
            Breadcrumbs.logSync("p117 seed begin id=\(playlistId) attempt=\(loadAttempts)")
            let seedT0 = Date()
            do {
                // 3.7 (7) 单趟立墙（实测推翻分页必要性）：/playlist/
                // detail 的响应直接内嵌全部曲目对象（338/338 首全在，
                // 含 picUrl），一次往返数据全齐、封面立刻全量开取。
                // 3.7 (6) 的分页拼接只留作缺口兜底：超大歌单内嵌被
                // 截断时，从已得数量处继续分页补齐。
                // 加载文字条已删（3.7 (53) L 组）：原「600ms 未落
                // 地才显示加载胶囊」的延迟任务整段退役——加载期
                // 反馈只剩拍立得背板 + 小猫贴纸（LoadingBackdrop-
                // View 在位），种子等待者仍由 seedReady/flush-
                // SeedWaiters 原路收口，不受影响。
                let detail = try await NativeDataClient.shared.fetchPlaylistDetail(id: playlistId)
                Breadcrumbs.logSync("p117 seed detail"
                    + " ms=\(Int(Date().timeIntervalSince(seedT0) * 1000))"
                    + " tracks=\(detail.tracks.count) ids=\(detail.trackIds.count)"
                    + " total=\(detail.trackCount)")
                let total = detail.trackCount
                let seed = detail.tracks.map {
                    Entry(id: $0.id, title: $0.name, picUrl: $0.picUrl, subtitle: $0.artists)
                }
                await MainActor.run {
                    // (97) 第 11 条：种子装配主线程段计时自证。
                    let p97SeedT0 = CACurrentMediaTime()
                    self.nativeTracks = detail.tracks
                    self.allTrackIds = detail.trackIds
                    self.entries = seed
                    // (110) C3：内容就绪——顶右两钮同帧放行。
                    self.revealTopChrome110()
                    self.refreshPosterItems102()
                    self.wallLayout.totalEntries = total
                    // 数据变更点（(58)）：条目身份代指递增，实例
                    // 集缓存随之失效重算（与 totalEntries 同批）。
                    self.wallLayout.dataVersion += 1
                    // 提示条/胶囊均已删（(53) L 组删条、(54) L
                    // 撤胶囊）：种子落地无任何上屏文案，背板退场、
                    // 墙面即反馈。
                    self.wallLayout.refreshInstances()
                    // (97) 第 11 条优化（不改变行为）：A/B 版式
                    // 在场时墙本体隐藏——跳过其 reloadData（视
                    // 图侧全量重排是装配主线程大头之一），置待
                    // 办旗，切回 mode 0 时 p94ReanchorWall 补刷；
                    // 实例集已在上行刷新、定位/切换读的是数据
                    // 侧，不受影响。
                    if self.playlistLayout91 == 0 {
                        self.collectionView.reloadData()
                    } else {
                        self.wallReloadPending97 = true
                    }
                    self.reloadAltPlaylist91()
                    // (96) B-2：数据到达后重验——守卫曾因 vis==0
                    // 拦下目标视图时（p96GuardDeferred91），晚到
                    // 的数据须把列表点亮：整函数重跑验证＋互换；
                    // 未曾被守卫拦下时不重跑（装配期空表由本次
                    // reloadAltPlaylist91 的 reloadData 直接填）。
                    if self.p96GuardDeferred91 {
                        self.applyPlaylistLayout91()
                    }
                    // (98) 第 2 条：待切补切——数据已到，以登记
                    // mode 收口一次并清旗，落 redo 自证。
                    if let pend98 = self.pendingLayoutMode98 {
                        self.pendingLayoutMode98 = nil
                        if pend98 == self.playlistLayout91 {
                            self.applyPlaylistLayout91()
                        } else {
                            self.switchPlaylistLayout93(pend98, src95: "redo98")
                        }
                        Breadcrumbs.log("p98 layout redo mode=\(pend98) vis=\(self.p94VisibleCount94(for: pend98))")
                        // (99) 第 2 条：补切空窗计时收口＋坐标
                        // 系原子结算（switch 路已在 p94EndWall-
                        // Switch 内结算；apply 路在此补齐）。
                        if self.p99LayoutPendT0 > 0 {
                            Breadcrumbs.log("p99 lay wait ms=\(Int((CACurrentMediaTime() - self.p99LayoutPendT0) * 1000))")
                            self.p99LayoutPendT0 = 0
                        }
                        self.p99SettleLayoutCommit("redo")
                    }
                    self.centerCameraIfNeeded()
                    // (85) 第 1 条：缝计数随种子落地回填（总
                    // 数以 detail.trackCount 为准、与墙面计数
                    // 同源）。
                    self.playlistSeam85?.setPlaylist85(
                        title: self.playlistTitle ?? "", count: total)
                    // (106) 顶行名/计数随种子落地同步回填。
                    self.refreshStyleChrome106()
                    // 丝滑切入收口：唤醒等数据的 present、氛围底退场、
                    // 首屏波次从此刻起算。
                    self.loadAttempts = 0
                    self.loadFailed = false
                    Breadcrumbs.log("tracks seed ok n=\(seed.count)/\(total)")
                    // (97) 第 11 条：装配耗时收口（refresh/reload
                    // 等主线程段合计；与 p97 layout apply 对读）。
                    Breadcrumbs.log("p97 seed asm ms="
                        + "\(Int((CACurrentMediaTime() - p97SeedT0) * 1000))"
                        + " n=\(seed.count) mode=\(self.playlistLayout91)")
                    self.seedReady = true
                    // (116) A⑨：播种落地补一个 trig=seed 样
                    // 本——与 appear 样本对读，量空窗关闭后
                    // 的真实黑占比（分判采样黑与所见黑）。
                    self.scheduleWallBlackfrac114(trig: "seed")
                    self.flushSeedWaiters()
                    // (62) 尾波第 5 组：待定位且已呈现 → 此刻飞；
                    // 未呈现（预加载先行）时留给 viewDidAppear。
                    if self.locateCurrentTrackWhenReady, self.view.window != nil {
                        self.locateCurrentTrackWhenReady = false
                        self.locateCurrentTrack()
                    }
                    self.waveStart = Date()
                    self.backdrop?.dismiss()
                    // (113) §1.5：歌单加载完成点 deck 重断言
                    // ——加载态台按缝锚几何落位的收口点。
                    self.deckNavAssert114(trigger: "load")
                    // (83) 黑屏定案③：入墙预热——种子落地即
                    // 把在场实例环封面按已解码档批量喂缓存
                    // （pf83 src=warm）。
                    // (97) 第 11 条：预热推迟一轮 runloop——不
                    // 与装配同帧抢主线程/解码并发，首帧先落地；
                    // 预热本身是缓存优化、迟一拍不改变行为。
                    DispatchQueue.main.async { [weak self] in
                        self?.prefetchWall83(dirX: 0, dirY: 0, source: "warm")
                    }
                    // 贴纸层（3.7 (24)，纯新增）：空歌单出空态贴纸。
                    if total == 0 { self.stickerShowEmptyPlaylist() }
                }
                // 页大小 400（3.7 (7) 实测）：往返的固定开销占大头
                // （EdgeOne→网易云单次 4–9 秒、与页大小关系不大），
                // limit=400 一次拿全 338 首 9.0 秒 / 712KB；100 一页
                // 4.5–6.4 秒、四页并发两批也要 11 秒以上，且后页封面
                // 必须等数据页落地才能开取。≤400 首的歌单自此单趟
                // 到齐；更大的仍走下面的并发前缀拼接。
                let pageSize = 400
                var offset = seed.count
                while offset < total {
                    // 3 路并发取页；结果按 offset 收齐，只拼连续前缀：
                    // 中间页失败就在缺口处停下，下一轮从缺口重取，
                    // 绝不让序号错位。
                    let batchOffsets = Array(stride(from: offset, to: min(offset + pageSize * 3, total), by: pageSize))
                    var byOffset: [Int: [NativeTrack]] = [:]
                    await withTaskGroup(of: (Int, [NativeTrack]?).self) { group in
                        for pageOffset in batchOffsets {
                            group.addTask {
                                do {
                                    let tracks = try await NativeDataClient.shared.fetchPlaylistTracksPage(
                                        id: self.playlistId, limit: pageSize, offset: pageOffset)
                                    return (pageOffset, tracks)
                                } catch {
                                    return (pageOffset, nil)
                                }
                            }
                        }
                        for await (pageOffset, page) in group { byOffset[pageOffset] = page }
                    }
                    // 失败页不入表（字典赋 nil 即删键）：连续前缀在
                    // 失败页处自然停住，本轮不再前进（重进墙会重拉）。
                    var chunk: [NativeTrack] = []
                    var reachedEnd = false
                    while let page = byOffset[offset] {
                        chunk.append(contentsOf: page)
                        offset += page.count
                        if page.count < pageSize { reachedEnd = true; break }
                    }
                    let progressed = !chunk.isEmpty
                    await MainActor.run {
                        self.nativeTracks.append(contentsOf: chunk)
                        self.entries.append(contentsOf: chunk.map {
                            Entry(id: $0.id, title: $0.name, picUrl: $0.picUrl, subtitle: $0.artists)
                        })
                        self.refreshPosterItems102()
                        // 分页进度文案已删（3.7 (53) L 组）：拼接
                        // 照常推进，只刷新墙面，不再上屏计数。
                        // (97) 第 11 条：同种子落点——隐藏墙跳过
                        // reloadData、置待办旗（切回补刷）。
                        if self.playlistLayout91 == 0 {
                            self.collectionView.reloadData()
                        } else {
                            self.wallReloadPending97 = true
                        }
                        self.reloadAltPlaylist91()
                        // (96) B-2：分页续接同理——守卫曾拦下目标
                        // 时，新到的数据页也触发一次重验（见种子
                        // 落点同款条件与口径）。
                        if self.p96GuardDeferred91 {
                            self.applyPlaylistLayout91()
                        }
                        if let pend98 = self.pendingLayoutMode98 {
                            self.pendingLayoutMode98 = nil
                            if pend98 == self.playlistLayout91 {
                                self.applyPlaylistLayout91()
                            } else {
                                self.switchPlaylistLayout93(pend98, src95: "redo98")
                            }
                            Breadcrumbs.log("p98 layout redo mode=\(pend98) vis=\(self.p94VisibleCount94(for: pend98))")
                            if self.p99LayoutPendT0 > 0 {
                                Breadcrumbs.log("p99 lay wait ms=\(Int((CACurrentMediaTime() - self.p99LayoutPendT0) * 1000))")
                                self.p99LayoutPendT0 = 0
                            }
                            self.p99SettleLayoutCommit("redo")
                        }
                        // (83) 黑屏定案③：分页续接后新条目同
                        // 批预热（已缓存者自动跳过）。
                        // (97) 第 11 条：同种子落点，推迟一轮。
                        DispatchQueue.main.async { [weak self] in
                            self?.prefetchWall83(dirX: 0, dirY: 0, source: "warm")
                        }
                    }
                    if reachedEnd || !progressed { break }
                }
            } catch {
                // 原始错误只进日志，标签只给人话（3.7 (13) #3）；
                // 自动重试一次，之后点按重试。
                await MainActor.run {
                    FoliaBridgeLogStore.shared.write(
                        level: "error", module: "wall",
                        message: "tracks load failed playlist=\(self.playlistId) attempt=\(self.loadAttempts): \(error)")
                    Breadcrumbs.log("tracks load failed attempt=\(self.loadAttempts)")
                    if self.loadAttempts < 2 {
                        // 自动重试期不上屏：静默重拉。
                        self.flushSeedWaiters()
                        self.backdrop?.dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                            self?.loadEntries()
                        }
                    } else {
                        // 最终失败落定（3.7 (54) 工作流 L）：胶囊已
                        // 撤，loadFailed 置位即经 didSet 亮出失败
                        // 贴纸 cat-03，重试入口即贴纸点按
                        // （failureStickerTapped），墙面无文字条。
                        self.loadFailed = true
                        // (110) C3：加载最终失败也算「就绪落
                        // 定」——顶右钮放行（空态下仍可搜索/
                        // 切样式），不许永远藏死。
                        self.revealTopChrome110()
                        Breadcrumbs.log("wallproto entry-state failed reason=load-failed")
                        self.flushSeedWaiters()
                        self.backdrop?.dismiss()
                    }
                }
            }
        }
    }

    // MARK: - 相机

    static func cameraScale(forWidth width: CGFloat) -> Double {
        if width < 640 { return 0.52 }
        if width < 1100 { return 0.64 }
        return 0.76
    }

    private func centerCameraIfNeeded() {
        guard !didCenterCamera, wallLayout.totalEntries > 0 else { return }
        didCenterCamera = true
        wallLayout.cameraScale = Self.cameraScale(forWidth: collectionView.bounds.width)
        let cell = wallLayout.cellViewSize
        collectionView.contentOffset = CGPoint(x: cell.width, y: cell.height)
        wallLayout.invalidateLayout()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        centerCameraIfNeeded()
        updateLyricOverlayFrame()
        // (85) 第 1 条：缝首规划（相机居中后）＋逐布局落位。
        updatePlaylistSeam85Frame()
        // 迷你台宽度按竖屏定版（3.7 (21)）：min(宽,高) 即竖屏
        // 布局宽（横屏时宽高互换），减两侧各 12 边距；横竖屏
        // 同一宽度、居中，横屏左右留白。
        let portraitBarWidth = min(view.bounds.width, view.bounds.height) - 24
        // (101) 第 1 项：两行台形态横向由左右锚治理，本
        // 宽度写让路（applyCapsuleLayout101 状态机收口）。
        if !capsuleTwoRow101, let constraint = miniBarWidthConstraint,
           abs(constraint.constant - portraitBarWidth) > 0.5 {
            constraint.constant = portraitBarWidth
        }
        applyCapsuleLayout101()
        // (107) 第 2 项：拍立得密排卡尺寸按架层实际宽结算
        // （旋转/首布局同口，尺寸未变时内部跳过）。
        updateShelfGrid107()
        // 贴纸层（3.7 (24)，纯新增）：失败/空态/缓冲贴纸定位。
        stickerLayoutOverlays()
        // (96) C 项：布局收口后做台钮最终渲染自证（同主页墙 probeDeckRender94 口径，内部去重）。
        probeDeckRender94()
    }

    /// 相机增量折叠（3.7 (2) 修复）：3.7 (1) 的整格绕回模型有个致命
    /// 错误——属性帧 =（世界 − 原点）× scale + contentOffset，视觉位置
    /// = 帧 − offset 恒等于（世界 − 原点）× scale，与拖动无关：拖动时
    /// 画面纹丝不动，跨过绕回阈值才整格跳一次，真机录屏实证为 PPT。
    /// 改法：offset 恒钉在中心单元，任一滚动增量立即折进 worldOrigin
    /// 并把 offset 拉回中心——相机连续跟手，帧公式不变即成立。
    /// 实例集身份（首/尾 id + 计数）变了才 reloadData，否则只失效布局。
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        // (107) 第 1 项：杂志表滚动只驱动列表顶行收起
        // （随动收起/回顶展开），与墙相机互不相干，处理
        // 完即返回——不进下方墙逻辑（守 (99) 第 2 条口径）。
        if scrollView === magazineTable91 {
            updateListBar107(scrollView)
            return
        }
        // (99) 第 2 条根因修复：本 VC 同时是杂志表（mode 1）
        // 与唱片架（mode 2 内层架）的 delegate，旧实现不分
        // scrollView——滚 A/B 版式时把表的 contentOffset 增量
        // （相对墙 cell 中心的巨额偏差）折进墙 worldOrigin 并
        // 反手把表的 offset 钉回中心，表的回弹再生成新事件，
        // origin 以约 9 万点/秒单向飞出、rebase 反馈环同秒并
        // 发（(98) 真机日志：origin 飞到 −5,837,362、visible
        // =0 黑屏）。墙相机只认 collectionView 本体，其余滚
        // 动面一律不进本函数。
        guard scrollView === collectionView else { return }
        guard !isWrapping, didCenterCamera else { return }
        let cell = wallLayout.cellViewSize
        guard cell.width > 0, cell.height > 0 else { return }
        let center = CGPoint(x: cell.width, y: cell.height)
        var delta = CGPoint(
            x: scrollView.contentOffset.x - center.x,
            y: scrollView.contentOffset.y - center.y)
        guard delta.x != 0 || delta.y != 0 else { return }
        // (99) 第 2 条熔断一：单事件增量钳制——真手指/惯性单
        // 事件位移不可能超过滚动面跨度的 2 倍；超限必是异
        // 常事件源（如其他滚动面 offset 被钉回中心后的回弹
        // 阶跃），钳到界内并落痕，与根因修复双保险。
        let limX = max(scrollView.bounds.width, 1) * 2
        let limY = max(scrollView.bounds.height, 1) * 2
        if abs(delta.x) > limX || abs(delta.y) > limY {
            delta = CGPoint(x: min(max(delta.x, -limX), limX),
                            y: min(max(delta.y, -limY), limY))
            let nowF = CACurrentMediaTime()
            if nowF - p99FuseLogAt > 1 {
                p99FuseLogAt = nowF
                Breadcrumbs.log("p99 lay fuse ev=delta")
            }
        }
        // 滚动统计（(58) 定稿③）：本回调耗时计入逐秒 wall.scroll。
        let scrollStart = CACurrentMediaTime()
        isWrapping = true
        wallLayout.worldOrigin = CGPoint(
            x: wallLayout.worldOrigin.x + delta.x / CGFloat(wallLayout.cameraScale),
            y: wallLayout.worldOrigin.y + delta.y / CGFloat(wallLayout.cameraScale))
        // (99) 第 2 条熔断二：origin 硬域——周期墙面合法长滚
        // 也到不了百万量级（(98) 失控样本 −5.8M）；越界即原
        // 地结算锚点（实例集按新锚重算在下行 refreshInstances
        // 自然发生），把「飞出后 visible=0 持久黑屏」变成一
        // 帧自愈。正常路径永不触发，触发即落痕。
        if abs(wallLayout.worldOrigin.x) > 1_000_000
            || abs(wallLayout.worldOrigin.y) > 1_000_000 {
            Breadcrumbs.log("p99 lay fuse ev=origin"
                + " org=\(Int(wallLayout.worldOrigin.x)),\(Int(wallLayout.worldOrigin.y))")
            wallLayout.settleAnchor99()
        }
        scrollView.contentOffset = center
        // (58)：同键滚动只平移帧、身份不变 → 不 reload；身份
        // 变化（rebase/键变）才 reload（计数入 wall.scroll）。
        let identityChanged = wallLayout.refreshInstances()
        if identityChanged {
            scrollMetrics.noteIdentityChanged()
            collectionView.reloadData()
            scrollMetrics.noteReloadData()
        } else {
            // 平移呈现（3.7 (59) 工作流一，与主页墙同修）：同
            // 键新帧只写进 attributesCache、CV 不重读即冻结，
            // 须显式失效布局让本回合布局 pass 把帧换上屏
            // （只换帧不重配 cell，lattice 恒 0）。
            wallLayout.invalidateLayout()
        }
        isWrapping = false
        scrollMetrics.noteScrollActivity(
            layout: wallLayout,
            didScrollMs: (CACurrentMediaTime() - scrollStart) * 1000,
            panDelta: delta)
        // (83) 黑屏定案②：按滚动方向预取下一屏封面——
        // prefetch82 真接线（同主页墙）；身份变化即喂、
        // 否则 0.3s 节流。
        let now83 = CACurrentMediaTime()
        if identityChanged || now83 - lastPrefetch83 >= 0.3 {
            lastPrefetch83 = now83
            prefetchWall83(dirX: delta.x > 0 ? 1 : (delta.x < 0 ? -1 : 0),
                            dirY: delta.y > 0 ? 1 : (delta.y < 0 ? -1 : 0),
                            source: "scroll")
        }
        updateLyricOverlayFrame()
        // (85) 第 1 条：缝随相机同帧落位。
        updatePlaylistSeam85Frame()
    }

    /// (83) 黑屏定案②③：方向预取／入墙预热共用（与主页
    /// 墙同构）：相机世界视口为心、方向侧扩一屏、余侧
    /// 0.35 屏，实例环条目封面按 cell 同式 tier 喂
    /// prefetch82（计数落 pf83）。dir=(0,0) 为入墙预热。
    private func prefetchWall83(dirX: Int, dirY: Int, source: String) {
        guard !entries.isEmpty, wallLayout.cameraScale > 0 else { return }
        let viewSize = collectionView.bounds.size.width > 0
            ? collectionView.bounds.size : view.bounds.size
        guard viewSize.width > 0 else { return }
        let vw = Double(viewSize.width) / wallLayout.cameraScale
        let vh = Double(viewSize.height) / wallLayout.cameraScale
        var minX = Double(wallLayout.worldOrigin.x)
        var minY = Double(wallLayout.worldOrigin.y)
        var maxX = minX + vw
        var maxY = minY + vh
        minX -= dirX < 0 ? vw : vw * 0.35
        maxX += dirX > 0 ? vw : vw * 0.35
        minY -= dirY < 0 ? vh : vh * 0.35
        maxY += dirY > 0 ? vh : vh * 0.35
        var seen = Set<Int>()
        var items: [(raw: String, tier: Int, dist: Double)] = []
        // (86) 第 8 条：按距视口中心升序喂入（同主页墙）。
        let centerX = Double(wallLayout.worldOrigin.x) + vw / 2
        let centerY = Double(wallLayout.worldOrigin.y) + vh / 2
        for inst in wallLayout.instances {
            guard inst.queueIndex < entries.count,
                  seen.insert(inst.queueIndex).inserted else { continue }
            let r = inst.rect
            guard r.x + r.width >= minX, r.x <= maxX,
                  r.y + r.height >= minY, r.y <= maxY else { continue }
            guard let pic = entries[inst.queueIndex].picUrl else { continue }
            // (84) 修 a：像素量单源（同主页墙）。
            let pixelExtent = NativeCoverLoader.wallPixelExtent(
                worldExtent: max(r.width, r.height),
                cameraScale: Double(wallLayout.cameraScale))
            let dx = r.x + r.width / 2 - centerX
            let dy = r.y + r.height / 2 - centerY
            items.append((pic, NativeCoverLoader.wallTier(
                raw: pic, pixelExtent: pixelExtent), dx * dx + dy * dy))
        }
        guard !items.isEmpty else { return }
        items.sort { $0.dist < $1.dist }
        NativeCoverLoader.shared.prefetch82(
            items.map { (raw: $0.raw, tier: $0.tier) },
            source: source, wall: "tracks")
    }

    // MARK: - 数据源

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        // port91（任务 8）：B 唱片架走条目数，墙走实例数。
        if collectionView === shelfCollection91 { return entries.count }
        return wallLayout.instances.count
    }

#if STORE_EDITION
    // 预加载后可能错过灯光广播，上屏前按最新状态同步。
    func collectionView(_ collectionView: UICollectionView,
                        willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        (cell as? WallPosterCell)?.applyLight82(animated: false)
    }
#endif

    func collectionView(_ collectionView: UICollectionView,
                        cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        // port91（任务 8）：B 唱片架格（大封面＋爱心＋➕＋在播标识）。
        if collectionView === shelfCollection91 {
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: PlaylistShelfCell91.reuseId,
                for: indexPath) as! PlaylistShelfCell91
            let entry = entries[indexPath.item]
            cell.configure91(entry: entry,
                             isCurrent: PlaybackEngine.shared.currentTrack?.id == entry.id,
                             index: indexPath.item)
            return cell
        }
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: WallPosterCell.reuseId, for: indexPath) as! WallPosterCell
        let instance = wallLayout.instances[indexPath.item]
        // 渐进加载期：该序号的曲目可能还没补到，先给空占位（深灰砖），
        // 页落地 reloadData 后自然填上。
        guard instance.queueIndex < entries.count else {
            cell.configure(entry: Entry(id: "", title: "", picUrl: nil), tier: 512)
            cell.configurePlayback(expanded: false, isCurrent: false,
                                   isPlaying: false, liked: false, progress: 0)
            return cell
        }
        let entry = entries[instance.queueIndex]
        // (84) 修 a：配置侧单源（实例世界 rect，与预取侧同式同键）。
        let pixelExtent = NativeCoverLoader.wallPixelExtent(
            worldExtent: Double(max(instance.rect.width, instance.rect.height)),
            cameraScale: Double(wallLayout.cameraScale))
        let tier = entry.picUrl.map { NativeCoverLoader.wallTier(raw: $0, pixelExtent: pixelExtent) }
            ?? NativeCoverLoader.tier(forPixelExtent: pixelExtent)
        cell.configure(entry: entry, tier: tier)
        // 首屏波次（种子落地 0.9 秒内）：按出现序给递增延迟，
        // 总时长压在约 0.45 秒内（DS 第二十四轮 c 项上限）。
        var entranceDelay: TimeInterval = 0
        if let waveStart, Date().timeIntervalSince(waveStart) < 0.9 {
            entranceDelay = Double(min(waveCount, 12)) * 0.035
            waveCount += 1
        }
        cell.playEntranceIfNeeded(key: entry.id, delay: entranceDelay)
        applyPlaybackState(to: cell, instance: instance)
        if instance.instanceId == wallLayout.expandedInstanceId {
            let crumb = "\(indexPath.item)|\(instance.queueIndex)|\(tier)|\(!cell.hasCoverImage)|\(cell.hasPlaceholderCover)"
            if crumb != lastExpandedCellCrumb {
                lastExpandedCellCrumb = crumb
                Breadcrumbs.log("wall expanded cell item=\(indexPath.item) queueIndex=\(instance.queueIndex) tier=\(tier) imageNil=\(!cell.hasCoverImage) placeholder=\(cell.hasPlaceholderCover)")
            }
        }
        return cell
    }

    // MARK: 详情 MVP：展开卡播放 / 红心 / 播放态同步

    /// 把引擎实况刷到一个 cell：展开卡控件、当前曲角标、红心、进度。
    private func applyPlaybackState(to cell: WallPosterCell, instance: QueueInstance) {
        guard instance.queueIndex < entries.count else { return }
        let entry = entries[instance.queueIndex]
        let engine = PlaybackEngine.shared
        let isCurrent = engine.currentTrack?.id == entry.id
        let progress = isCurrent && engine.duration > 0
            ? engine.currentTime / engine.duration : 0
        let loadState: WallPlayLoadState
        if entry.id == pendingTrackId {
            loadState = .connecting
        } else if let failed = failedPlayback, failed.id == entry.id {
            loadState = .failed(failed.message)
        } else {
            loadState = .idle
        }
        cell.configurePlayback(
            expanded: wallLayout.expandedInstanceId == instance.instanceId,
            isCurrent: isCurrent,
            isPlaying: engine.isPlaying,
            liked: LikesStore.shared.isLiked(entry.id),
            progress: progress,
            loadState: loadState,
            inQueue: QueueManager.shared.containsTrack(id: entry.id))
        let queueIndex = instance.queueIndex
        cell.onPlayTap = { [weak self] in self?.playTapped(queueIndex: queueIndex) }
        cell.onLikeTap = { [weak self] in self?.likeTapped(queueIndex: queueIndex) }
        // port90（任务 8）：展开卡只留歌名（瘦身定版，覆盖 b-detail-card）。
        cell.configureDetail89(title: entry.title)
        if wallLayout.expandedInstanceId == instance.instanceId {
            let crumb = "detail89|\(entry.id)"
            if crumb != lastDetailCrumb89 {
                lastDetailCrumb89 = crumb
                Breadcrumbs.log("port90 detailcard=title-only/19pt")
            }
        }
    }

    /// 原生舞台入口（3.7 (14)，M2'）：迷你台台身与双击卡片改走
    /// 原生舞台。墙不退场——舞台全屏盖在墙上、关闭即纯 dismiss
    /// 回墙。跳网页舞台（未迁样式/回退）由舞台自身叠加 present
    /// 网页宿主（3.7 (51) 新链，见 StageViewController 的
    /// jumpToWebStage）；原 openStageFromWall 回程票套（存票+收
    /// 墙+凭票恢复）已随回程票链整链删除（3.7 (51)）。
    private func openNativeStageFromWall() {
        // (62) 尾波第 1 组：同 HomeWall——补呈现守卫＋present 面包屑，
        // 防呈现竞态下第二台覆盖 canonical 登记（双击闪退候选 2）。
        // (63) DS R63 B1：守卫判定同步落盘 guard.decision（带
        // pvc 类名＋闸门相位），begin 行改同步落盘（同主页墙）。
        let gate = StageExitGate.shared
        let gatePhase = gate.canonicalStage == nil ? "idle"
            : (gate.guardActive ? "guard" : "live")
        let pvcName = presentedViewController.map {
            String(describing: type(of: $0))
        } ?? "nil"
        guard view.window != nil, presentedViewController == nil else {
            Breadcrumbs.logSync("guard.decision host=wallproto go=0"
                + " pvc=\(pvcName) gate=\(gatePhase)")
            // (83) 第 2 条取证：双击链守卫拦截步（同步落盘）。
            DblTap83.step("wall", "guard0")
            Breadcrumbs.log("minibar.doubletap action=stage-skipped reason=busy host=wallproto")
            return
        }
        Breadcrumbs.logSync("guard.decision host=wallproto go=1"
            + " pvc=nil gate=\(gatePhase)")
        Breadcrumbs.log("stage open (native) from playlist wall")
        Breadcrumbs.logSync("stage.present.begin host=wallproto")
        let stage = StageViewController()
        stage.modalPresentationStyle = .fullScreen
        present(stage, animated: true) {
            Breadcrumbs.log("stage.present.done host=wallproto")
            // (83) 第 2 条取证：present 完成步同步落盘。
            DblTap83.step("wall", "done")
        }
    }

    /// 后台点入直达（3.7 (31)）：SceneDelegate 在「曾进后台 + 有活跃
    /// 队列 + 本墙正是顶层」时调用，与迷你台/双击卡同路进原生舞台，
    /// 不另造入口。
    func openNativeStageForBackgroundReturn() {
        openNativeStageFromWall()
    }

    /// 双击卡片进播放页（3.7 (13) #8b）：双击的不是当前曲时先切
    /// 队列再开页（原生队列同步落位，桥快照即新当前曲）；单击
    /// 展开保持原样、不等双击判定，第一击的展开是无害前置。
    @objc private func wallDoubleTapped(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: collectionView)
        guard let indexPath = collectionView.indexPathForItem(at: point),
              indexPath.item < wallLayout.instances.count else { return }
        var instance = wallLayout.instances[indexPath.item]
        // 命中加固（3.7 (13.2)）：第一击展开会重排布局，第二击的落点
        // 按新布局命中可能落到邻卡；落点若在已展开卡的框内，以展开
        // 卡为准——用户双击的只会是刚展开的那张。
        if let expandedId = wallLayout.expandedInstanceId,
           let expItem = wallLayout.instances.firstIndex(where: { $0.instanceId == expandedId }),
           let attrs = collectionView.layoutAttributesForItem(
               at: IndexPath(item: expItem, section: 0)),
           attrs.frame.contains(point),
           wallLayout.instances[expItem].queueIndex != instance.queueIndex {
            Breadcrumbs.log("wall double tap hit corrected expanded=\(wallLayout.instances[expItem].queueIndex) raw=\(instance.queueIndex)")
            instance = wallLayout.instances[expItem]
        }
        guard instance.queueIndex < entries.count else { return }
        Breadcrumbs.log("wall double tap queueIndex=\(instance.queueIndex) id=\(entries[instance.queueIndex].id) title=\(entries[instance.queueIndex].title)")
        if PlaybackEngine.shared.currentTrack?.id != entries[instance.queueIndex].id {
            startQueueAt(queueIndex: instance.queueIndex)
        }
        openNativeStageFromWall()
    }

    private func refreshVisiblePlaybackUI() {
        // port91（任务 8）：A/B 版式的在播标识随播放态同拍回刷。
        // (92) 任务 7：改走定点刷新（refreshAltPlaybackState92），
        // 不再全量 reloadData＋重建歌单头（A/B 点封面闪黑根因）。
        if playlistLayout91 != 0 { refreshAltPlaybackState92() }
        for case let cell as WallPosterCell in collectionView.visibleCells {
            guard let indexPath = collectionView.indexPath(for: cell),
                  indexPath.item < wallLayout.instances.count else { continue }
            applyPlaybackState(to: cell, instance: wallLayout.instances[indexPath.item])
        }
    }

    /// 展开卡进度线逐帧推进（progressDriver 回调）：只认展开中的
    /// 当前曲卡，与 lyricSessionTick 的歌词推进分工。
    private func updateExpandedCardProgress(_ fraction: Double) {
        guard let currentId = PlaybackEngine.shared.currentTrack?.id else { return }
        for case let cell as WallPosterCell in collectionView.visibleCells {
            guard let indexPath = collectionView.indexPath(for: cell),
                  indexPath.item < wallLayout.instances.count else { continue }
            let instance = wallLayout.instances[indexPath.item]
            guard instance.queueIndex < entries.count,
                  entries[instance.queueIndex].id == currentId,
                  wallLayout.expandedInstanceId == instance.instanceId else { continue }
            cell.updateProgress(fraction)
        }
    }

    /// 滚动歌词会话（包一 P2/P3）：歌词渲染在独立 overlay 上、
    /// 不绑 cell——展开实例不在 visibleCells、cell 被复用、展开
    /// 别的卡时都不再灭词。
    ///
    /// 翻行主路径（3.7 (23)，DS R49 改主推荐）：由呈现钟 judge
    /// 直驱——本 tick 的 now 即 lyricClockDriver 的 judge
    /// （rawPlayhead 锚定、与扫光同钟），逐帧按时间区间取最后
    /// 命中行，judge 跨行界即当帧提交行状态（高亮+扫光相位
    /// 经 setWindow 同帧下发），窗体滑行动画只动 transform、
    /// 随后落位，高亮不等落位。翻行与扫光同钟后，audit-3723
    /// 拍到的「同卡两钟不一致」（扫光已过半而行未翻）在结构
    /// 上不可能再出现。(21) 的 boundary 事件驱动降为校准源：
    /// lyricFlipDriver 照常 bind/tick（注册、护栏、延迟采样、
    /// 兜底状态机保留），其 currentIndex 不再决定 UI 当前行，
    /// 只供同行翻行时落 judge 与 boundary 两源 lag 之差对账。
    private func lyricSessionTick(now: Double) {
        // 翻行呈现段埋点（3.7 (23)）：上一帧提交的翻行在本帧
        // 顶部结算「判定→呈现」耗时——tick 由显示链驱动，本
        // 帧即提交后的首个呈现帧。
        if let pending = pendingFlipPresent {
            pendingFlipPresent = nil
            Breadcrumbs.log("lrc flip present idx=\(pending.idx) dt=\(String(format: "%.3f", CACurrentMediaTime() - pending.wall))")
        }
        let engine = PlaybackEngine.shared
        guard let track = engine.currentTrack, engine.duration > 0 else {
            setLyricOverlayVisible(false)
            return
        }
        if engine.isPlaying, engine.currentTime > 0, firstAudioTrackId != track.id {
            firstAudioTrackId = track.id
            Breadcrumbs.log("lrc first-audio track=\(track.id) mediaTime=\(String(format: "%.3f", engine.currentTime)) mono=\(String(format: "%.3f", CACurrentMediaTime()))")
        }
        if lyricSessionTrackId != track.id {
            lyricSessionTrackId = track.id
            lastLyricIndex = nil
            lyricAnchorInstanceId = nil
            // (62) 尾波第 4 组：跟随缓存随锚一并作废，新曲重锚。
            lyricAnchorItemCache = nil
            lyricFollowExpandedId = nil
            lyricOverlayBaseFrame = nil
            lastLyricFollowKey = nil
            // 切歌先解绑旧曲行界（新曲歌词到手后 tick 内重新绑定）。
            lyricFlipDriver.unbind()
            // 切歌重置锚隐藏态：淡出动画与 alpha 不许带进新曲。
            if lyricAnchorHidden {
                lyricAnchorHidden = false
                lyricOverlay?.layer.removeAllAnimations()
                lyricOverlay?.alpha = 1
            }
        }
        guard wallLayout.expandedInstanceId != nil else {
            setLyricOverlayVisible(false)
            return
        }
        guard let entry = LyricRepository.shared.cachedEntry(for: track.id) else {
            ensureLyrics(for: track.id)
            setLyricOverlayVisible(false)
            return
        }
        let lines = entry.lines
        guard !lines.isEmpty else {
            setLyricOverlayVisible(false)
            return
        }
        // 校准源推进（3.7 (23)）：boundary 驱动照常绑定与推进
        // 护栏状态机（注册/兜底/延迟采样保留），但不再决定翻
        // 行；其兜底状态仍供下方 lineActive 的事件兜底判据。
        lyricFlipDriver.bind(trackId: track.id, lines: lines)
        lyricFlipDriver.tick(rawNow: engine.rawPlayhead(),
                             isPlaying: engine.isPlaying,
                             seekPending: engine.isSeekPending)
        // seek 护栏（3.7 (23)）：在途不提交翻行（judge 在落点
        // 定案前是旧锚外推）；落定边沿清去重态，下一帧起按
        // judge 直接重算当前行、直落不滑行。
        if engine.isSeekPending {
            wasSeekPendingLyric = true
            return
        }
        if wasSeekPendingLyric {
            wasSeekPendingLyric = false
            lastLyricIndex = nil
            lastLyricActive = true
        }
        // 翻行判定（3.7 (23) 主路径）：judge 按时间区间取最后
        // 命中行（二分）。一帧内跨多界（密集行/主线程卡顿后
        // 恢复）只提交最终行——中间行不逐个补翻，即密集行合
        // 并；暂停时 judge 冻结（时钟驱动锚为暂停态），idx
        // 恒定不翻；恢复时时钟以 rawPlayhead 重锚，judge 即
        // 当前位置、直接落当前行不补翻。
        let idx = Self.judgeLineIndex(in: lines, at: now + LyricTiming.lead)
        // 前奏预告态（3.7 (13) #2）：还没唱到首行时窗口只预告，
        // 不点亮不扫光；active 翻转也要重下发（同 idx 不能被去重吞掉）。
        // 事件路径下当前行已被 boundary/代翻消费即视为已激活
        // （呈现 now (22) 起与媒体时刻同尺，此条只作事件路径
        // 的兜底判据）。
        let lineActive = lines[idx].time <= now + LyricTiming.lead
            || (lyricFlipDriver.isActive && idx <= lyricFlipDriver.consumedThrough)
        // 帧锚定（3.7 (17) 口径 + (19) 出窗策略）：歌词只在锚得
        // 到播放曲自己的封面卡时显示。.anchored / .outOfWindow
        // 的可见性由 updateLyricOverlayFrame 内的锚状态机管理
        // （出窗淡出隐藏、不清行窗，回窗淡入恢复）；只有
        // .noCandidate（窗内无播放曲实例且无原锚）走硬隐藏。
        let anchorOutcome = updateLyricOverlayFrame()
        if anchorOutcome == .noCandidate {
            setLyricOverlayVisible(false)
        }
        // (97) 第 10 条：封面明暗模式（采样当前曲封面横带亮
        // 度、缓存后下发 overlay；去重 return 之前跑，保证
        // 模式不被行去重吞掉）。
        updateCoverMode97(track: track)
        if lastLyricTrackId == track.id, lastLyricIndex == idx,
           lastLyricActive == lineActive { return }
        if lastLyricIndex != idx || lastLyricTrackId != track.id {
            Breadcrumbs.log("lrc line track=\(track.id) idx=\(idx) lineStart=\(String(format: "%.3f", lines[idx].time)) judge=\(String(format: "%.3f", now)) raw=\(String(format: "%.3f", engine.rawPlayhead())) engine=\(String(format: "%.3f", engine.currentTime)) delta=\(String(format: "%.3f", now - engine.currentTime)) outLat=\(String(format: "%.3f", lyricClockDriver.rawOutputLatency)) route=\(lyricClockDriver.currentRouteName)")
        }
        // 翻行提交埋点（3.7 (23)）：同曲行号变化 = 一次 judge
        // 翻行——落提交时刻（present 段在下一帧 tick 顶部结
        // 算）与两源对账：judgeLag = 本帧 judge 越过行界的量；
        // boundary 已翻到同一行时同记其回调 lag 与差值，未翻
        // 到记 na（下版日志据此看两源谁先谁后、差多少）。
        if lastLyricTrackId == track.id, let prev = lastLyricIndex, prev != idx {
            pendingFlipPresent = (idx: idx, wall: CACurrentMediaTime())
            let judgeLag = now - lines[idx].time
            if let boundary = lyricFlipDriver.lastBoundaryFlip, boundary.index == idx {
                Breadcrumbs.log("lrc flip src=judge track=\(track.id) idx=\(idx) judgeLag=\(String(format: "%.3f", judgeLag)) boundaryLag=\(String(format: "%.3f", boundary.lag)) delta=\(String(format: "%.3f", judgeLag - boundary.lag))")
            } else {
                Breadcrumbs.log("lrc flip src=judge track=\(track.id) idx=\(idx) judgeLag=\(String(format: "%.3f", judgeLag)) boundaryLag=na")
            }
        }
        // 当前行时长：有下一行按行距夹取，末行按字数估（DS27 定版）。
        // 3.7 (43) 路3：再乘演唱跨度压缩比 r（仓库标定，与舞
        // 台均分共用同一 r 源）——lineDuration 只喂扫光的行级
        // 回落路径（有逐字戳时 sweepTick 走真戳、不读它），
        // 乘 r 即把行尾气口从扫光跨度里摘掉，翻行判定不读
        // 此值、零触碰。
        let duration: Double
        if idx + 1 < lines.count {
            duration = min(max(lines[idx + 1].time - lines[idx].time, 0.8), 10)
                * entry.singingRatio
        } else {
            duration = min(max(Double(lines[idx].text.count) * 0.4, 2.5), 8)
                * entry.singingRatio
        }
        // 6 行窗口：当前行居中（行 2），行 5 是滑入预备行。
        let texts = (-2...3).map { offset -> String in
            let j = idx + offset
            return (j >= 0 && j < lines.count) ? lines[j].text : ""
        }
        // 最小驻留（3.7 (23)）：新行驻留短于滑行时长（0.18s）
        // 时不滑行——滑完之前又要翻行只会积压动画，直落呈现。
        let dwell = idx + 1 < lines.count
            ? lines[idx + 1].time - lines[idx].time : Double.infinity
        let slide = lastLyricTrackId == track.id && lastLyricIndex == idx - 1
            && dwell >= 0.18
        lastLyricTrackId = track.id
        lastLyricIndex = idx
        lastLyricActive = lineActive
        lyricOverlay?.setWindow(texts: texts, lineStart: lines[idx].time,
                                lineDuration: duration, slide: slide,
                                lineActive: lineActive,
                                lineWords: lines[idx].words)
    }

    /// judge 当前行判定（3.7 (23)）：按时间区间取最后一个行
    /// 界 ≤ t 的行（二分）；t 早于首行返回 0（前奏预告态由
    /// lineActive=false 表达）。行表按时间升序（解析器保证）。
    private static func judgeLineIndex(in lines: [LyricLineData], at t: Double) -> Int {
        var lo = 0
        var hi = lines.count - 1
        var result = 0
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= t {
                result = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return result
    }

    /// (97) 第 10 条：封面明暗模式维护——判定命中缓存即比
    /// 对下发；未命中且封面图已在引擎手里时后台采样一次
    /// （每曲一次、失败 2s 节流重试）。判定落 p97 面包屑。
    private func updateCoverMode97(track: FoliaTrack) {
        if let light = bandLumCache97[track.id] {
            if lyricOverlay?.coverLight97 != light {
                lyricOverlay?.applyCoverMode97(light: light)
            }
            return
        }
        guard !bandLumPending97.contains(track.id),
              let image = PlaybackEngine.shared.currentArtwork else { return }
        let now = CACurrentMediaTime()
        if let last = bandLumLastTry97[track.id], now - last < 2 { return }
        bandLumLastTry97[track.id] = now
        bandLumPending97.insert(track.id)
        let id = track.id
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let lum = Self.bandLuminance97(image: image)
            DispatchQueue.main.async {
                guard let self else { return }
                self.bandLumPending97.remove(id)
                guard let lum else { return }
                let light = lum >= 0.35
                self.bandLumCache97[id] = light
                Breadcrumbs.log("p97 lrc mode=\(light ? "light" : "dark")"
                    + " L=\(String(format: "%.3f", lum))")
                if PlaybackEngine.shared.currentTrack?.id == id {
                    self.lyricOverlay?.applyCoverMode97(light: light)
                }
            }
        }
    }

    /// (97) 第 10 条：封面歌词横带亮度采样（样板规则 1:1）
    /// ——封面按 3:4 cover 显示（position 50%/68%）绘入
    /// 300×400，取纵向 30%–80% 横带、sRGB 线性化后
    /// 0.2126R+0.7152G+0.0722B 的平均相对亮度；≥0.35 判浅。
    static func bandLuminance97(image: UIImage) -> Double? {
        guard let cg = image.cgImage else { return nil }
        let cw = 300, ch = 400
        let iw = Double(cg.width), ih = Double(cg.height)
        let s = max(Double(cw) / iw, Double(ch) / ih)
        let dw = iw * s, dh = ih * s
        let dx = (Double(cw) - dw) * 0.5, dy = (Double(ch) - dh) * 0.68
        var pixels = [UInt8](repeating: 0, count: cw * ch * 4)
        guard let ctx = CGContext(
            data: &pixels, width: cw, height: ch, bitsPerComponent: 8,
            bytesPerRow: cw * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.setFillColor(UIColor.black.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: cw, height: ch))
        // CG 原点左下：样板 canvas 自顶 68% 的 position 换算
        // 为自底起的绘制原点 y = ch − dy − dh。
        ctx.draw(cg, in: CGRect(x: dx, y: Double(ch) - dy - dh,
                                width: dw, height: dh))
        // 横带自顶 30%–80% ＝ 自底 20%–70%。
        let rowLo = Int(Double(ch) * 0.20), rowHi = Int(Double(ch) * 0.70)
        func lin(_ c: UInt8) -> Double {
            let v = Double(c) / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        var sum = 0.0, n = 0
        for row in rowLo..<rowHi {
            var i = (row * cw) * 4
            let rowEnd = i + cw * 4
            while i < rowEnd {
                sum += 0.2126 * lin(pixels[i])
                    + 0.7152 * lin(pixels[i + 1])
                    + 0.0722 * lin(pixels[i + 2])
                n += 1
                i += 16
            }
        }
        guard n > 0 else { return nil }
        return sum / Double(n)
    }

    private func setLyricOverlayVisible(_ show: Bool) {
        guard let overlay = lyricOverlay else { return }
        if show {
            overlay.isHidden = false
        } else {
            guard !overlay.isHidden else { return }
            overlay.isHidden = true
            overlay.clear()
            lastLyricIndex = nil
        }
    }

    /// 锚定结果三态（3.7 (19)）：.anchored 已锚上并可见；
    /// .outOfWindow 原锚出 overscan 窗口、已淡出隐藏（行窗保
    /// 持，回窗恢复）；.noCandidate 窗内无播放曲实例且无原锚
    /// （含无展开/无当前曲），由 tick 走硬隐藏。
    private enum LyricAnchorOutcome {
        case anchored, outOfWindow, noCandidate
    }

    /// overlay 帧锚定（3.7 (17) 口径，Miller 13:04 定版；(19)
    /// 出窗策略经 DS R44 对账）：歌词帧只锚「正在播放歌曲的封
    /// 面卡实例」在墙坐标系中的世界矩形，平移时随卡一起移动；
    /// 不停靠视口、不压别曲封面。
    ///
    /// 帧换算与相机折叠模型对齐：布局属性帧 =（世界 − 原点）×
    /// scale + contentOffset，视觉帧 = 属性帧 − contentOffset +
    /// collectionView 在 view 中的原点（本 VC 中 collectionView
    /// 铺满 view、原点为 0，仍按通式写）。取属性帧而非 cell 帧：
    /// 不依赖 cell 是否在场，消除 reload 间隙的贴合/停靠横跳；
    /// 展开中的播放曲实例自动取到展开块矩形。
    ///
    /// 候选集（3.7 (19) 收紧）：同曲多实例只允许两个候选——
    /// 展开中的播放曲实例（接管成为新原锚）与原锚本身。原锚
    /// 仍在实例窗口内就保持（hysteresis）；原锚滑出 overscan
    /// 窗口时**隐藏不重锚**——(17) 的旧行为是就近改锚到同曲
    /// 另一张平铺封面，歌词瞬移他卡（audit-3718 §三推测头号，
    /// R44 采纳修法）；原锚或展开实例回窗时淡入恢复，隐藏期
    /// 间 tick 照常推进行窗与扫光（不清行窗），恢复即是当前
    /// 行与当前相位、无闪。无原锚时首次锚定取窗内离视口中心
    /// 最近的实例成为原锚，此后不再跨实例。
    @discardableResult
    private func updateLyricOverlayFrame() -> LyricAnchorOutcome {
        // 双路去重（(62) 尾波第 4 组）：didScroll、viewDid-
        // LayoutSubviews 与歌词 tick 三路都会调本函数；输入
        // （曲目/展开/锚/原点/偏移/实例集代）未变时结论必同，
        // 直回上次结论，不重复全量 filter 与帧落位。
        let followKey = "\(PlaybackEngine.shared.currentTrack?.id ?? "-")"
            + "|\(wallLayout.expandedInstanceId ?? "-")"
            + "|\(wallLayout.worldOrigin.x),\(wallLayout.worldOrigin.y)"
            + "|\(collectionView.contentOffset.x),\(collectionView.contentOffset.y)"
            + "|\(wallLayout.dataVersion)|\(wallLayout.instances.count)"
            + "|\(lyricAnchorInstanceId ?? "-")"
        if followKey == lastLyricFollowKey { return lastLyricFollowOutcome }
        let outcome = updateLyricOverlayFrameImpl()
        lastLyricFollowKey = followKey
        lastLyricFollowOutcome = outcome
        return outcome
    }

    @discardableResult
    private func updateLyricOverlayFrameImpl() -> LyricAnchorOutcome {
        guard lyricOverlay != nil,
              wallLayout.expandedInstanceId != nil,
              let trackId = PlaybackEngine.shared.currentTrack?.id else { return .noCandidate }
        // 锚下标缓存快路（(62) 尾波第 4 组）：锚已定且展开态
        // 自上次全量判定后未变（接管决定仍成立）时，O(1) 校
        // 验缓存下标仍指向锚实例即直达帧落位，跳过 ≤400 实
        // 例的全量 filter。下标处实例易主（rebase/身份变化）
        // 校验不过，落回下方全量逻辑重找（含出窗隐藏判定）。
        if let anchorId = lyricAnchorInstanceId,
           wallLayout.expandedInstanceId == lyricFollowExpandedId,
           let item = lyricAnchorItemCache,
           wallLayout.instances.indices.contains(item),
           wallLayout.instances[item].instanceId == anchorId,
           let attrs = collectionView.layoutAttributesForItem(
               at: IndexPath(item: item, section: 0)) {
            applyLyricOverlayFrame(attrs: attrs, targetId: anchorId,
                                   restoreReason: "back-in-window")
            return .anchored
        }
        // 实例窗口 = 当前 instances 集（世界窗 + overscan 900）。
        let inWindow = wallLayout.instances.filter {
            $0.queueIndex < entries.count && entries[$0.queueIndex].id == trackId
        }
        let expanded = wallLayout.expandedInstanceId.flatMap { id in
            inWindow.first { $0.instanceId == id }
        }
        let currentAnchor = lyricAnchorInstanceId.flatMap { id in
            inWindow.first { $0.instanceId == id }
        }
        let target: QueueInstance?
        var restoreReason = "back-in-window"
        if let expanded, expanded.instanceId != lyricAnchorInstanceId {
            // 展开接管：展开的正是播放曲卡，它成为新原锚。
            target = expanded
            restoreReason = "expanded-takeover"
        } else if let currentAnchor {
            target = currentAnchor
        } else if lyricAnchorInstanceId != nil {
            // 原锚出窗：隐藏，不跨实例重锚。
            setLyricAnchorHidden(true, reason: "out-of-window")
            return .outOfWindow
        } else if let expanded {
            target = expanded
        } else if !inWindow.isEmpty {
            // 首次锚定：窗内离视口中心最近的实例成为原锚。
            let centerWorld = CGPoint(
                x: Double(wallLayout.worldOrigin.x) + Double(view.bounds.width) / wallLayout.cameraScale / 2,
                y: Double(wallLayout.worldOrigin.y) + Double(view.bounds.height) / wallLayout.cameraScale / 2)
            target = inWindow.min { a, b in
                let da = hypot(a.rect.left + a.rect.width / 2 - Double(centerWorld.x),
                               a.rect.top + a.rect.height / 2 - Double(centerWorld.y))
                let db = hypot(b.rect.left + b.rect.width / 2 - Double(centerWorld.x),
                               b.rect.top + b.rect.height / 2 - Double(centerWorld.y))
                return da < db
            }
            restoreReason = "initial-anchor"
        } else {
            // 窗内无播放曲实例且无原锚：无处可锚，帧不许停在旧
            // 视口坐标冒充锚定（(15) 的冻结帧正是此形态）。
            return .noCandidate
        }
        guard let target,
              let item = wallLayout.instances.firstIndex(where: { $0.instanceId == target.instanceId }),
              let attrs = collectionView.layoutAttributesForItem(at: IndexPath(item: item, section: 0))
        else {
            // 实例在集内但属性帧暂取不到（布局间隙）：按出窗
            // 处理，不冒充锚定。
            setLyricAnchorHidden(true, reason: "attrs-missing")
            return .outOfWindow
        }
        lyricAnchorInstanceId = target.instanceId
        lyricAnchorItemCache = item
        lyricFollowExpandedId = wallLayout.expandedInstanceId
        applyLyricOverlayFrame(attrs: attrs, targetId: target.instanceId,
                               restoreReason: restoreReason)
        return .anchored
    }

    /// 帧落位（(62) 尾波第 4 组）：目标帧由布局属性按帧公式
    /// 换算（与旧实现逐字一致）。锚/尺寸变化时落 base frame
    /// 并清 transform；尺寸不变的稳态跟随只写 transform 平
    /// 移——合成器直达、不改 frame、不触发 LyricWindowView
    /// 的 layoutSubviews 逐行重设，拖动期歌词条不再与滚动
    /// 处理抢主线程。帧面包屑口径不变（原点按 40pt 网格去
    /// 重），供真机对账锚定是否恒为播放曲实例、帧是否随卡走。
    private func applyLyricOverlayFrame(attrs: UICollectionViewLayoutAttributes,
                                        targetId: String, restoreReason: String) {
        guard let overlay = lyricOverlay else { return }
        let frame = CGRect(
            x: attrs.frame.minX - collectionView.contentOffset.x + collectionView.frame.minX,
            y: attrs.frame.minY - collectionView.contentOffset.y + collectionView.frame.minY,
            width: attrs.frame.width,
            height: attrs.frame.height)
        if let base = lyricOverlayBaseFrame, base.size == frame.size {
            let t = CGAffineTransform(translationX: frame.minX - base.minX,
                                      y: frame.minY - base.minY)
            if overlay.transform != t { overlay.transform = t }
        } else {
            overlay.transform = .identity
            if overlay.frame != frame { overlay.frame = frame }
            lyricOverlayBaseFrame = frame
        }
        // port90：歌词 clip 回默认（展开卡动作排已撤、无覆盖下发）。
        setLyricAnchorHidden(false, reason: restoreReason)
        let crumb = "\(targetId)|\(Int(frame.minX / 40))|\(Int(frame.minY / 40))"
        if crumb != lastLyricOverlayCrumb {
            lastLyricOverlayCrumb = crumb
            Breadcrumbs.log("lrc overlay anchor=\(targetId) frame=\(Int(frame.minX)),\(Int(frame.minY)),\(Int(frame.width))x\(Int(frame.height)) visible=\(!overlay.isHidden)")
        }
    }

    /// 锚出窗隐藏/恢复的视觉状态机（3.7 (19)）：隐藏走 0.2s
    /// 边缘淡出（不用硬切消失，与 iOS 动效口径一致）、动画完
    /// 成才置 isHidden；恢复淡入。隐藏期间不清行窗、不重置
    /// 行索引——tick 继续下发 setWindow，扫光按时钟自走，
    /// 恢复时即是当前行当前相位。状态每次翻转落一行面包屑
    /// （anchor-state=hide/restore + reason），供真机对账。
    private func setLyricAnchorHidden(_ hidden: Bool, reason: String) {
        guard let overlay = lyricOverlay else { return }
        if hidden {
            guard !lyricAnchorHidden else { return }
            lyricAnchorHidden = true
            Breadcrumbs.log("lrc overlay anchor-state=hide reason=\(reason) anchor=\(lyricAnchorInstanceId ?? "-")")
            UIView.animate(withDuration: 0.2, animations: {
                overlay.alpha = 0
            }, completion: { _ in
                // 动画期间若已恢复（flag 翻回），不许再藏。
                if self.lyricAnchorHidden { overlay.isHidden = true }
            })
        } else {
            if lyricAnchorHidden {
                lyricAnchorHidden = false
                Breadcrumbs.log("lrc overlay anchor-state=restore reason=\(reason) anchor=\(lyricAnchorInstanceId ?? "-")")
                overlay.isHidden = false
                UIView.animate(withDuration: 0.2) {
                    overlay.alpha = 1
                }
            } else if overlay.isHidden {
                // 硬隐藏（clear 路径）后的常规再现：直接显示。
                overlay.alpha = 1
                overlay.isHidden = false
            }
        }
    }

    /// 歌词预取（3.7 (23) 改经共享仓库）：取数链（/lyric/new
    /// 双表合并、失败回落 /lyric）与缓存策略（LRU/正负 TTL/
    /// 并发合并）全在 LyricRepository；本方法只防本 VC 重复
    /// 起 Task，到手后清去重态让 tick 按仓库行表重下发。面
    /// 包屑口径不变（lines/source/flip 供真机对账翻行源）。
    private func ensureLyrics(for trackId: String) {
        guard LyricRepository.shared.cachedEntry(for: trackId) == nil,
              !lyricFetchInFlight.contains(trackId) else { return }
        lyricFetchInFlight.insert(trackId)
        Breadcrumbs.log("lrc fetch start track=\(trackId)")
        Task { [weak self] in
            let entry = await LyricRepository.shared.entry(for: trackId)
            await MainActor.run {
                guard let self else { return }
                Breadcrumbs.log("lrc parsed track=\(trackId) lines=\(entry.lines.count) source=\(entry.source) flip=\(entry.flip)")
                self.lyricFetchInFlight.remove(trackId)
                self.lastLyricIndex = nil
            }
        }
    }

    /// 点播放：当前曲切换播放/暂停；否则按全量 trackIds 建队列
    /// （规格 v2.1：点行播放 = 全量队列，未加载曲目占位入队、取流
    /// 时按 id 解析），从点中曲目起播。
    private func playTapped(queueIndex: Int) {
        guard queueIndex < entries.count else { return }
        let tappedId = entries[queueIndex].id
        if PlaybackEngine.shared.currentTrack?.id == tappedId {
            PlaybackEngine.shared.togglePlayPause()
            return
        }
        startQueueAt(queueIndex: queueIndex)
    }

    /// 队列真源切换（playTapped 与双击进播放页共用）：按全量 id
    /// 骨架建队列、从目标曲起播，三态由订阅收尾。
    private func startQueueAt(queueIndex: Int) {
        guard queueIndex < entries.count else { return }
        let tappedId = entries[queueIndex].id
        let ids = allTrackIds.isEmpty ? nativeTracks.map(\.id) : allTrackIds
        guard let start = ids.firstIndex(of: tappedId) else { return }
        let meta = Dictionary(nativeTracks.map { ($0.id, $0) },
                              uniquingKeysWith: { first, _ in first })
        let queue: [FoliaTrack] = ids.map { tid in
            if let t = meta[tid] { return foliaTrack(for: t) }
#if !STORE_EDITION
            return FoliaTrack(id: tid, sourceType: .netease, title: "",
                              artist: "", duration: 0)
#else
            return FoliaTrack(id: tid, sourceType: .local, title: "",
                              artist: "", duration: 0)
#endif
        }
        // 贴纸层（3.7 (25)）：点歌起播 = 点切歌手势，缓冲贴纸
        // 计时窗由此开窗（状态机见文件尾 extension）。
        stickerNoteTrackChangeTap()
        // 三态入场：先亮连接中，起播确认（currentTrack 落地）或失败
        // （lastError）到达时由订阅清状态。
        pendingTrackId = tappedId
        failedPlayback = nil
        refreshVisiblePlaybackUI()
        QueueManager.shared.setQueue(queue, startingAt: start, source: "native-wall",
                                     sourcePlaylistId: playlistId)
    }

    /// NativeTrack → FoliaTrack 的唯一构造点（点播队列与预取共用）。
    private func foliaTrack(for track: NativeTrack) -> FoliaTrack {
#if !STORE_EDITION
        return FoliaTrack(
            id: track.id, sourceType: .netease, title: track.name,
            artist: track.artists, album: track.albumName ?? "",
            duration: Double(track.durationMs) / 1000,
            artworkURL: track.picUrl.flatMap { URL(string: $0) })
#else
        return FoliaTrack(
            id: track.id, sourceType: .local, title: track.name,
            artist: track.artists, album: track.albumName ?? "",
            duration: Double(track.durationMs) / 1000,
            artworkURL: track.picUrl.flatMap { URL(string: $0) })
#endif
    }

    /// 红心：本地真源乐观切换 → /like 同步账号，失败回滚本地与界面。
    private func likeTapped(queueIndex: Int) {
        guard queueIndex < entries.count else { return }
        let id = entries[queueIndex].id
        let newState = LikesStore.shared.toggle(id)
        // 贴纸层（3.7 (24)，纯新增）：点亮红心时展开卡上浮贴纸；
        // 取消收藏补依依不舍贴纸（3.7 (28)），同一落点成对。
        if newState { stickerCelebrateLike(queueIndex: queueIndex) }
        else { stickerUncelebrateLike(queueIndex: queueIndex) }
        refreshVisiblePlaybackUI()
        Task {
            do {
                _ = try await NativeDataClient.shared.setLike(trackId: id, like: newState)
            } catch {
                LikesStore.shared.toggle(id)
                await MainActor.run { self.refreshVisiblePlaybackUI() }
            }
        }
    }

    // MARK: - 预取（拖动闪黑对策：图先进内存缓存，cell 出现时同步上图）

    func collectionView(_ collectionView: UICollectionView,
                        prefetchItemsAt indexPaths: [IndexPath]) {
        for indexPath in indexPaths {
            prefetchInstance(at: indexPath)
        }
    }

    private func prefetchInstance(at indexPath: IndexPath) {
        guard indexPath.item < wallLayout.instances.count else { return }
        let instance = wallLayout.instances[indexPath.item]
        guard instance.queueIndex < entries.count else { return }
        let entry = entries[instance.queueIndex]
        guard let pic = entry.picUrl else { return }
        // (84) 修 a：单源（实例世界 rect，与配置侧同式）。
        let pixelExtent = NativeCoverLoader.wallPixelExtent(
            worldExtent: Double(max(instance.rect.width, instance.rect.height)),
            cameraScale: Double(wallLayout.cameraScale))
        let tier = NativeCoverLoader.wallTier(raw: pic, pixelExtent: pixelExtent)
        guard let urlString = NativeCoverLoader.shared.proxiedURLString(pic, tier: tier) else { return }
        if NativeCoverLoader.shared.cachedImage(for: urlString,tier:tier) != nil { return }
        // (72)：预取走低优先级——快滑时可见 cell 的取图恒
        // 排在预取前面（加载器调度），不再互相堵死。
        Task {
            _ = await NativeCoverLoader.shared.image(
                for: urlString, tier: tier, priority: .prefetch)
        }
    }

    private func prefetchExpandedNeighbors(queueIndex: Int) {
        var warmed = Set<Int>()
        for neighbor in [queueIndex - 1, queueIndex + 1] {
            guard entries.indices.contains(neighbor) else { continue }
            for (item, instance) in wallLayout.instances.enumerated()
            where instance.queueIndex == neighbor {
                guard warmed.insert(instance.queueIndex).inserted else { continue }
                prefetchInstance(at: IndexPath(item: item, section: 0))
            }
            if let pic = entries[neighbor].picUrl,
               let url = NativeCoverLoader.shared.proxiedURLString(pic, tier: 1024),
               NativeCoverLoader.shared.cachedImage(for: url,tier:1024) == nil {
                Task { _ = await NativeCoverLoader.shared.image(for: url, tier: 1024) }
            }
        }
    }

    // MARK: - 点按展开

    /// 最近一次展开的卡与时刻（双击第二击防误收起，13.2 审查中-2）。
    private var lastExpandInstanceId: String?
    private var lastExpandAt: CFTimeInterval = 0

    // MARK: 按压反馈（(60) 第 3 条①）

    func collectionView(_ collectionView: UICollectionView,
                        didHighlightItemAt indexPath: IndexPath) {
        (collectionView.cellForItem(at: indexPath) as? WallPosterCell)?
            .applyPressTransform(true)
    }

    func collectionView(_ collectionView: UICollectionView,
                        didUnhighlightItemAt indexPath: IndexPath) {
        (collectionView.cellForItem(at: indexPath) as? WallPosterCell)?
            .applyPressTransform(false)
    }

    /// 滚动开始即取消全部可见卡的按压态、交还滚动（(60) 第 3 条①）。
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        // (99) 第 2 条：同 scrollViewDidScroll 口径——本回调
        // 只服务墙本体，A/B 版式滚动面不触发墙 cell 收尾。
        guard scrollView === collectionView else { return }
        for cell in collectionView.visibleCells {
            (cell as? WallPosterCell)?.cancelPressForScroll()
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        // port91（任务 8）：B 唱片架点格即播（不走墙面展开通路）。
        if collectionView === shelfCollection91 {
            startQueueAt(queueIndex: indexPath.item)
            return
        }
        let instance = wallLayout.instances[indexPath.item]
        // (82) 第 9 条：关灯态首点只点亮该砖（消费＋粒子
        // 环/拖尾），已亮砖再点才走原动作（展开/播放）。
        if instance.queueIndex < entries.count {
            let entryId = entries[instance.queueIndex].id
            let previous = WallLight82.focusedId(wall: "tracks")
            if WallLight82.consumeTapIfNeeded(wall: "tracks", entryId: entryId) {
                WallLight82.playFocusTap(in: collectionView,
                                         entryId: entryId, previousFocus: previous)
                return
            }
        }
        Breadcrumbs.log("wall tap item=\(indexPath.item) queueIndex=\(instance.queueIndex)")
        // 突变前先清被点卡的按压态（bounce 0.96 的 transform/
        // 动画），展开弹簧从干净态起步。
        let sourceCell = collectionView.cellForItem(at: indexPath) as? WallPosterCell
        sourceCell?.contentView.layer.removeAllAnimations()
        sourceCell?.contentView.transform = .identity
        // hero 共享放大（3.7 (67) D 组立、(70) B1 重定）：
        // 飞行对象是封面图本身——突变前取被点卡已加载的
        // UIImage 与封面实际帧（VC 视图坐标），飞行层与布局
        // 弹簧同曲线把封面从原位长大到展开位（收起反向）。
        // (67) 飞整卡快照（连标题/控件拉伸＋落定硬换）是真
        // 机「整个框慢慢放大＋回程卡一下」的定级根因（取证
        // uitaps A）；图未加载到（占位态/cell 不在场）传
        // nil 走无飞行回退，展开本体不变。
        let heroImage = sourceCell?.coverImage
        let heroSourceFrame = sourceCell.map { $0.coverFrame(in: view) }
        // 3.7 (3)：不再跳切相机居中（那是生硬感主源）——原地弹簧重排：
        // 被点卡在原地长大、同块卡让位，镜头不动。
        if wallLayout.expandedInstanceId == instance.instanceId {
            // 展开后 0.4 秒内又点同一张：这是双击的第二击，不收起——
            // 先收起会让双击命中加固失去展开卡参照（独立审查中-2）。
            if lastExpandInstanceId == instance.instanceId,
               CACurrentMediaTime() - lastExpandAt < 0.4 {
                Breadcrumbs.log("wall tap collapse suppressed (double-tap second hit)")
                return
            }
            wallLayout.expandedInstanceId = nil
        } else {
            wallLayout.expandedInstanceId = instance.instanceId
            lastExpandInstanceId = instance.instanceId
            lastExpandAt = CACurrentMediaTime()
            // 展开即预取（DS26 深度 1）：只解这一首的播放地址入缓存，
            // 用户真点播放时少等一程取流。元数据未补到的序号跳过。
            if instance.queueIndex < nativeTracks.count {
                QueueManager.shared.prefetchStream(
                    for: foliaTrack(for: nativeTracks[instance.queueIndex]))
            }
            for q in [instance.queueIndex - 1, instance.queueIndex, instance.queueIndex + 1] {
                guard entries.indices.contains(q), let pic = entries[q].picUrl else { continue }
                let tileHit: Bool
                if let tileUrl = NativeCoverLoader.shared.proxiedURLString(pic, tier: NativeCoverLoader.wallTier(raw: pic, pixelExtent: 512)) {
                    tileHit = NativeCoverLoader.shared.cachedImage(for: tileUrl,tier:NativeCoverLoader.wallTier(raw:pic,pixelExtent:512)) != nil
                } else { tileHit = false }
                let hiHit: Bool
                if let hiUrl = NativeCoverLoader.shared.proxiedURLString(pic, tier: 1024) {
                    hiHit = NativeCoverLoader.shared.cachedImage(for: hiUrl,tier:1024) != nil
                } else { hiHit = false }
                Breadcrumbs.log("wall expand target queueIndex=\(q) cachedTile=\(tileHit) cached1024=\(hiHit)")
            }
            prefetchExpandedNeighbors(queueIndex: instance.queueIndex)
        }
        animateHeroExpansion(heroImage: heroImage,
                             sourceFrame: heroSourceFrame,
                             targetInstanceId: instance.instanceId,
                             sourceRadius: sourceCell?.coverCornerRadius)
    }

    /// 展开/收起衔接（3.7 (67) D 组重建 hero 共享放大，
    /// (70) B1 飞行对象改封面图本体）：点封面时飞行层
    /// （封面图）与布局弹簧共用同一条 UIViewPropertyAnimator
    /// （0.45s / damping 0.86）——封面从原位平滑长大到展开
    /// 位、其余卡同曲线让位；收起反向。落定走交叉淡化
    /// （HeroFlight67.finish），不再硬换。
    /// 围栏（(61)/(62) 旧失败模式）：①飞行层是纯叠加动画，
    /// 不碰实例集与 worldOrigin——展开态 rebase＋展开实例钉
    /// 入（WallLayout (62) 尾波第 2 组已落地）原样保留，飞
    /// 行中继续平移也不会与实例集脱节；②身份变化路径先
    /// reloadData＋layoutIfNeeded 落定最终帧再起飞，目标帧
    /// 恒取刷新后属性帧，不存在飞向空位/纯黑页；③封面图
    /// 未就绪（另两处定位落点调用恒传 nil）走原无飞行
    /// 路径，展开本体一字不变。按压 bounce 0.96 与定位落
    /// 点强调是另两套代码，不在此列、保留不动。
    private func animateHeroExpansion(heroImage: UIImage?,
                                      sourceFrame: CGRect?,
                                      targetInstanceId: String?,
                                      sourceRadius: CGFloat? = nil,
                                      completion: (() -> Void)? = nil) {
        // 身份判定改用 refreshInstances 返回值（展开/收起只换
        // expandedRects、实例序列不变）。
        let identityChanged = wallLayout.refreshInstances()
        if identityChanged {
            collectionView.reloadData()
            // hero 目标帧须以落定布局为准：身份变化时先强制
            // 一次布局（无 hero 的旧路径靠后续系统布局收尾，
            // 此处提前一帧不改变最终呈现）。
            collectionView.layoutIfNeeded()
        }
        // (119) ① 飞行接管：上一程 animator 尚在飞时，新一轮
        // 点按/收起不再 finishImmediately 瞬时收尾——
        // stopAnimation(true) 把飞行层与布局停在当前演示态
        // （completion 不触发），身份未变且本轮仍带 hero 图
        // 时复用同一飞行层改飞新目标帧（进度接续、同一弹簧
        // 可逆）；身份变化/无图路径不复用，停旧 animator 后
        // 才走旧瞬时收尾（防双层同屏的旧围栏不变）。
        var reusedFlight: HeroFlight67?
        if let running = heroAnimator119, running.isRunning {
            let frac = running.fractionComplete
            // 复用只限同一张卡的展开↔收起改向：换卡时飞行层
            // 里是旧卡的图、藏的是旧卡真卡，改飞新卡会飞错
            // 图＋双影，必须走停旧＋新建（下方 reused=0 支）。
            let canReuse = !identityChanged
                && heroImage != nil
                && !FoliaMotion62.reduced(.queueCollage)
                && activeHeroFlight67 != nil
                && targetInstanceId != nil
                && activeHeroFlight67?.instanceId == targetInstanceId
            running.stopAnimation(true)
            heroAnimator119 = nil
            if canReuse {
                reusedFlight = activeHeroFlight67
                Breadcrumbs.log("p119 hero takeover reused=1"
                    + " frac=\(String(format: "%.2f", frac))")
            } else {
                if let stale = activeHeroFlight67 {
                    activeHeroFlight67 = nil
                    stale.finishImmediately()
                }
                Breadcrumbs.log("p119 hero takeover reused=0"
                    + " frac=\(String(format: "%.2f", frac))")
            }
        } else if let stale = activeHeroFlight67 {
            // 旧飞行未落定先瞬时收尾（审查修复，(119) 保留
            // 为无 animator 在飞时的兜底）：复原被藏真卡、立
            // 即摘旧层，本轮呈现不被旧层干扰、也不会双层同屏。
            heroAnimator119 = nil
            activeHeroFlight67 = nil
            stale.finishImmediately()
        }
        var flight: HeroFlight67?
        if let reusedFlight {
            // 复用飞行层改飞新目标帧；改飞失败（目标帧算不
            // 出/与当前帧相同）退回新建路径。
            if retargetHeroFlight119(reusedFlight,
                                     targetInstanceId: targetInstanceId) {
                flight = reusedFlight
            } else {
                activeHeroFlight67 = nil
                reusedFlight.finishImmediately()
                flight = makeHeroFlight67(
                    image: heroImage, sourceFrame: sourceFrame,
                    targetInstanceId: targetInstanceId,
                    sourceRadius: sourceRadius)
            }
        } else {
            flight = makeHeroFlight67(
                image: heroImage, sourceFrame: sourceFrame,
                targetInstanceId: targetInstanceId,
                sourceRadius: sourceRadius)
        }
        if !identityChanged {
            if FoliaMotion62.reduced(.queueCollage) {
                // (62) 集成对账：减动效时布局重排不走 animator、
                // 直接落位；飞行层同口径不建（makeHeroFlight67
                // 内已按减动效返回 nil）。
                wallLayout.invalidateLayout()
                collectionView.layoutIfNeeded()
            } else {
                let animator = UIViewPropertyAnimator(duration: 0.45, dampingRatio: 0.86) {
                    self.wallLayout.invalidateLayout()
                    self.collectionView.layoutIfNeeded()
                }
                if let flight {
                    animator.addAnimations { flight.fly() }
                }
                animator.addCompletion { [weak self] position in
                    if position == .end, let flight {
                        flight.finish()
                        Breadcrumbs.log("p119 hero settle end=1")
                        if self?.activeHeroFlight67 === flight {
                            self?.activeHeroFlight67 = nil
                        }
                    }
                    if self?.heroAnimator119 === animator {
                        self?.heroAnimator119 = nil
                    }
                }
                heroAnimator119 = animator
                Breadcrumbs.log("p119 hero start flight=\(flight != nil ? 1 : 0)")
                animator.startAnimation()
            }
        } else if let flight {
            // 身份变化路径布局已瞬时落定：飞行层自带同一条
            // 弹簧曲线独飞，与新布局的终点帧严丝合缝。
            let animator = UIViewPropertyAnimator(duration: 0.45, dampingRatio: 0.86) {
                flight.fly()
            }
            animator.addCompletion { [weak self] position in
                if position == .end {
                    flight.finish()
                    Breadcrumbs.log("p119 hero settle end=1")
                    if self?.activeHeroFlight67 === flight {
                        self?.activeHeroFlight67 = nil
                    }
                }
                if self?.heroAnimator119 === animator {
                    self?.heroAnimator119 = nil
                }
            }
            heroAnimator119 = animator
            Breadcrumbs.log("p119 hero start flight=1 identity=1")
            animator.startAnimation()
        }
        refreshVisiblePlaybackUI()
        completion?()
    }

    /// (119) ① 复用飞行层改飞：目标帧与 makeHeroFlight67
    /// 同源（目标实例刷新后的最终属性帧，CV 坐标→VC 视图
    /// 坐标）；目标帧与飞行层当前帧相同/输入缺失返回 false
    /// 交回新建路径。终点圆角取目标 cell 封面的现行真实
    /// 半径（与 makeHeroFlight67 同口径）。
    private func retargetHeroFlight119(_ flight: HeroFlight67,
                                       targetInstanceId: String?) -> Bool {
        guard let targetInstanceId,
              let targetIndex = wallLayout.instances.firstIndex(
                where: { $0.instanceId == targetInstanceId }),
              let attrs = wallLayout.layoutAttributesForItem(
                at: IndexPath(item: targetIndex, section: 0))
        else { return false }
        let targetFrame = collectionView.convert(attrs.frame, to: view)
        guard targetFrame != flight.view.frame else { return false }
        let endRadius = (collectionView.cellForItem(
            at: IndexPath(item: targetIndex, section: 0)) as? WallPosterCell)?
            .coverCornerRadius ?? flight.endRadius
        flight.retarget(frame: targetFrame, endRadius: endRadius)
        return true
    }

    /// hero 飞行层装配：目标帧 = 目标实例刷新后的最终属性
    /// 帧（CV 坐标→VC 视图坐标）；源/目标是同一张卡（展开与
    /// 收起都然，实例身份不变、下标不变），飞行期间藏真卡
    /// 防双影、落定复原。任一输入缺失/减动效/源=目标时返回
    /// nil（走无飞行路径）。飞行视图以封面 UIImage 新建
    /// （.scaleAspectFill＋圆角 8，与 cell 封面同式）——飞的
    /// 是图本身，不是整卡位图（(70) B1）。
    private func makeHeroFlight67(image: UIImage?,
                                  sourceFrame: CGRect?,
                                  targetInstanceId: String?,
                                  sourceRadius: CGFloat? = nil) -> HeroFlight67? {
        guard let image, let sourceFrame, let targetInstanceId,
              !FoliaMotion62.reduced(.queueCollage),
              let targetIndex = wallLayout.instances.firstIndex(
                where: { $0.instanceId == targetInstanceId }),
              let attrs = wallLayout.layoutAttributesForItem(
                at: IndexPath(item: targetIndex, section: 0))
        else { return nil }
        let targetFrame = collectionView.convert(attrs.frame, to: view)
        guard targetFrame != sourceFrame else { return nil }
        // (119) ① 圆角插值端点取现行真实值：起点＝源 tile
        // 封面 layer.cornerRadius（点按处由 sourceCell 传入
        // coverCornerRadius）、终点＝展开卡封面同一读数——
        // 现行两端同为 WallPosterCell.imageView 的 8（同一
        // imageView 两态同式，见 coverFrame 注释），插值机
        // 制按两端实值走、不套样板的 12→18；日后任一端改
        // 半径，飞行自动跟随插值。
        let startRadius = sourceRadius ?? 8
        let targetCell = collectionView.cellForItem(
            at: IndexPath(item: targetIndex, section: 0)) as? WallPosterCell
        let endRadius = targetCell?.coverCornerRadius ?? startRadius
        let flightView = UIImageView(image: image)
        flightView.contentMode = .scaleAspectFill
        flightView.clipsToBounds = true
        flightView.layer.cornerRadius = startRadius
        flightView.isUserInteractionEnabled = false
        let flight = HeroFlight67(view: flightView, targetFrame: targetFrame,
                                  sourceFrame: sourceFrame,
                                  startRadius: startRadius,
                                  endRadius: endRadius,
                                  instanceId: targetInstanceId)
        flight.view.frame = sourceFrame
        view.addSubview(flight.view)
        activeHeroFlight67 = flight
        if let cell = collectionView.cellForItem(
            at: IndexPath(item: targetIndex, section: 0)) {
            cell.alpha = 0
            flight.hiddenCell = cell
        }
        Breadcrumbs.log("wall.hero from=\(Int(sourceFrame.width))x\(Int(sourceFrame.height))"
            + " to=\(Int(targetFrame.width))x\(Int(targetFrame.height))")
        return flight
    }
}

/// hero 飞行层（3.7 (67) D 组立、(70) B1 改飞封面图）：
/// 封面图视图从源帧飞到目标帧（与布局弹簧同一 animator
/// 曲线）；落定交叉淡化摘层并复原被藏的真卡。纯叠加
/// 动画，不持有任何布局状态。
private final class HeroFlight67 {
    let view: UIView
    private var targetFrame: CGRect
    /// (119) ①：源帧与两端圆角（接管改飞/半径插值用）。
    let sourceFrame: CGRect
    let startRadius: CGFloat
    private(set) var endRadius: CGFloat
    /// (119) ①：飞行所属卡（接管复用只限同卡改向）。
    let instanceId: String
    weak var hiddenCell: UICollectionViewCell?

    init(view: UIView, targetFrame: CGRect,
         sourceFrame: CGRect, startRadius: CGFloat, endRadius: CGFloat,
         instanceId: String) {
        self.view = view
        self.targetFrame = targetFrame
        self.sourceFrame = sourceFrame
        self.startRadius = startRadius
        self.endRadius = endRadius
        self.instanceId = instanceId
    }

    /// 飞行终态（在宿主 animator 的 animations 块内调用）：
    /// 帧到目标帧、圆角到终点半径——layer.cornerRadius 是
    /// 可动画属性，随同一弹簧进度与帧同步插值。
    func fly() {
        view.frame = targetFrame
        view.layer.cornerRadius = endRadius
    }

    /// (119) ① 接管改飞：换目标帧/终点半径（飞行层本体、
    /// 被藏真卡与源帧不变），由新一程 animator 的 fly()
    /// 从当前演示态续飞。
    func retarget(frame: CGRect, endRadius: CGFloat) {
        targetFrame = frame
        self.endRadius = endRadius
    }

    /// 落定交叉淡化（3.7 (70) B1）：真卡先复原就位（其封
    /// 面/控件已在终态），飞行层 0.12s easeOut 淡出再摘——
    /// 消灭 (67) finish() 的一帧硬换（取证 uitaps A：回程
    /// 末帧差 31.64→0.47 的截断收尾）。
    func finish() {
        hiddenCell?.alpha = 1
        let flying = view
        UIView.animate(withDuration: 0.12, delay: 0,
                       options: [.curveEaseOut, .beginFromCurrentState]) {
            flying.alpha = 0
        } completion: { _ in
            flying.removeFromSuperview()
        }
    }

    /// 瞬时收尾（新一轮展开抢占未落定旧飞行时）：无淡化
    /// 直接摘层＋复原真卡，不让旧层残影干扰新一轮呈现。
    func finishImmediately() {
        view.removeFromSuperview()
        hiddenCell?.alpha = 1
    }
}

/// 展开卡播放三态（DS26）：连接中转圈、失败出文案可重试，
/// 不再出现「点了 11 秒没反应」的静默态。
enum WallPlayLoadState {
    case idle
    case connecting
    case failed(String)

    var isConnecting: Bool { if case .connecting = self { return true }; return false }
    var isFailed: Bool { if case .failed = self { return true }; return false }
}

/// 墙海报 cell：封面 + 底部标题。圆角用图层裁切、阴影用 shadowPath
/// 挂在外层容器（规格 §4：禁止默认离屏渲染路径）。
/// (78) 第 6 条砖面量测：cell 配置结果计数——同步出图 /
/// 低档图占位 / 纯色占位（无图）三类，由 WallScrollMetrics
/// 逐秒冲刷成 wall.tile78，与加载器 wall.dec78 对读区分
/// 「砖未绘制」与「解码未完成」（判读口径见 NativeCover
/// Loader 的 dec78 注释）。全局计数（两面墙＋拼贴共用同
/// 一 cell 类），锁保护跨线程配置。
enum WallTileStats78 {
    private static let lock = NSLock()
    private static var syncImg = 0
    private static var phImg = 0
    private static var phBlank = 0
    /// (79) 第 3 条请求链计数：cfg=configure 总数、
    /// req=真发出取图请求数、noURL=URL 换算失败早退数
    /// （proxiedURLString 为 nil：本地服务 port=0 或地址
    /// 形态不识别——该分支原不计 tile78、且渲染纯黑，
    /// 是「砖未请求」侧的头号嫌疑，本包计数＋垫色＋重
    /// 试三件一并落，见 WallPosterCell.configure）。
    private static var cfg79 = 0
    private static var req79 = 0
    private static var noURL79 = 0

    static func note(sync: Bool, placeholderImage: Bool) {
        lock.lock()
        if sync { syncImg += 1 }
        else if placeholderImage { phImg += 1 }
        else { phBlank += 1 }
        lock.unlock()
    }

    /// (84) 第 4 条量测：分墙口径桶——(83) 前计数全局共
    /// 用、由先冲刷的那面墙领走，主页墙的 hit 窗口长期缺
    /// 席（(83) 判读：hit83 四窗全在歌单墙）。note84 与全
    /// 局 note 同拍记账（tile78 全局口径保留不断链），
    /// take(wall:) 按墙取走供 wall.hit84 分墙落窗。
    private static var byWall84: [String: (sync: Int, ph: Int, blank: Int)] = [:]

    static func note84(sync: Bool, placeholderImage: Bool, wall: String) {
        note(sync: sync, placeholderImage: placeholderImage)
        lock.lock()
        var bucket = byWall84[wall] ?? (0, 0, 0)
        if sync { bucket.sync += 1 }
        else if placeholderImage { bucket.ph += 1 }
        else { bucket.blank += 1 }
        byWall84[wall] = bucket
        lock.unlock()
    }

    /// (84) 按墙取走并清零（无样本返回 nil）。
    static func take84(wall: String) -> (sync: Int, phImg: Int, blank: Int)? {
        lock.lock()
        defer { lock.unlock() }
        guard let bucket = byWall84[wall],
              bucket.sync + bucket.ph + bucket.blank > 0 else { return nil }
        byWall84[wall] = nil
        return (sync: bucket.sync, phImg: bucket.ph, blank: bucket.blank)
    }

    static func noteCfg79() { lock.lock(); cfg79 += 1; lock.unlock() }
    static func noteReq79() { lock.lock(); req79 += 1; lock.unlock() }
    static func noteNoURL79() { lock.lock(); noURL79 += 1; lock.unlock() }

    /// 取走并清零（无样本返回 nil）。
    static func take() -> (sync: Int, phImg: Int, blank: Int)? {
        lock.lock()
        defer { lock.unlock() }
        guard syncImg + phImg + phBlank > 0 else { return nil }
        defer { syncImg = 0; phImg = 0; phBlank = 0 }
        return (syncImg, phImg, phBlank)
    }

    /// (79) 请求链计数取走（无样本返回 nil）。
    static func takeReq79() -> (cfg: Int, req: Int, noURL: Int)? {
        lock.lock()
        defer { lock.unlock() }
        guard cfg79 + req79 + noURL79 > 0 else { return nil }
        defer { cfg79 = 0; req79 = 0; noURL79 = 0 }
        return (cfg79, req79, noURL79)
    }
}

final class WallPosterCell: UICollectionViewCell {

    static let reuseId = "WallPosterCell"

    private let shadowView = UIView()
    /// (85) 审计二选项 B：封面容器层——layoutSubviews 只
    /// 布容器 frame（容器恒 identity），imageView 的 frame
    /// 只在容器尺寸变化时设一次，关灯放大 transform 挂
    /// imageView 本体，从此布局不再吃掉放大（(83) 的
    /// applyLightFocusZoom83 写在 imageView 上、被每拍
    /// layoutSubviews 的满幅 frame 重设覆盖，只亮不大）。
    private let coverContainer85 = UIView()
    private let imageView = UIImageView()
    /// (82) 第 9 条：灯光压暗层（盖封面、不盖标题——关灯时
    /// 砖暗而字仍可读）；alpha 由 WallLight82 按墙名＋条目
    /// id 决定，configure 与灯光广播时重刷。
    private let lightDimView82 = UIView()
    /// port90（任务 23）：封面右上 ➕（贴进日记本）——挂
    /// contentView（coverContainer85 关交互、挂它上面收不到
    /// 点按）；configure 时按条目回刷贴入态。
    private let diaryButton90 = DiaryAddButton90.make()
    private var diarySong90: DiarySong90?
    /// port91（任务 9）：封面左下爱心——24pt 毛玻璃圆片＋
    /// 15pt 心，真接 LikesStore（与各面同一源），Pulse
    /// Heart 时序（收缩→翻色→弹簧过冲）；与右上 ➕ 错开。
    static var heartPosLogged98 = false
    private let heartDisc91 = UIVisualEffectView(
        effect: UIBlurEffect(style: .systemThinMaterialDark))
    private let heartButton91 = UIButton(type: .custom)
    private var heartTrackId91: String?
    private var heartIsSong91 = false
    private var lightWall82 = "tracks"
    private var lightEntryId82: String?
    /// (82) 第 9 条：焦点拖尾找旧砖用（宿主辅助读）。
    var lightEntryId82Value: String? { lightEntryId82 }
    /// (83) 第 3 条：关灯焦点封面放大态（与 applyLight82
    /// 的压暗同拍维护，复用时清）。
    private var lightZoomed83 = false
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
#if STORE_EDITION
    /// v1.6 功能海报卡面板（合成条目特判，见 configure）。
    private var storeFunctionView: StoreFunctionCardView?
    /// v1.10 三类卡面区分角标：单曲=黑胶盘标、专辑=曲目
    /// 数角标、歌单=叠层标（Miller：混排分不清）。
    private let storeStackEdge = UIView()
    private var photoBinding: CALayer?
    var sleeveOrigin: CGRect { imageView.convert(imageView.bounds,to:nil) }
    var openAlbum: ((UIImage?, UIMenu) -> Void)?
    @objc private func holdAlbum(_ g: UILongPressGestureRecognizer) {
        switch g.state {
        case .began:
            Breadcrumbs.log("store.album.hold.begin")
            openAlbum?(imageView.image, musicActions())
        case .failed, .cancelled: Breadcrumbs.log("store.album.hold.cancel")
        case .ended: Breadcrumbs.log("store.album.hold.end")
        default: break
        }
    }
    private lazy var albumHold = UILongPressGestureRecognizer(target:self, action:#selector(holdAlbum))
    @objc private func updateDepth() { setNeedsLayout() }
    private let recordSpine = CAGradientLayer()
    @objc private func refreshLikedCover() {
        if lightEntryId82 == "store_liked" { imageView.image = StoreLikedCover.image }
    }
    /// v1.7：本砖当前是否功能卡（layoutSubviews 据此持续隐藏
    /// 标题/爱心/日记钮，不被通用布局复活盖住面板）。
    private var isStoreFunctionCard = false
    // 首页 flow 布局与照片墙共用复用池的卡片绘制逻辑。
    var storeHomeMode = 0 { didSet { setNeedsLayout() } }
#endif
    private var loadTask: Task<Void, Never>?
    /// (79) 第 3 条：URL 早退后的重配置重试计数（每次
    /// configure 成功走通即清零，见 configure）。
    private var noURLRetry79 = 0
    private var currentUrl: String?
    private var coverPlaceholder = false
    var hasPlaceholderCover: Bool { coverPlaceholder }
    var hasCoverImage: Bool { imageView.image != nil }

    /// 封面图本体（3.7 (70) B1）：hero 飞行对象改封面图本身，
    /// VC 取此图新建飞行视图（不再截整卡快照）。
    var coverImage: UIImage? { imageView.image }

    /// (119) ①：封面现行真实圆角（hero 飞行圆角插值的
    /// 端点读数源，源 tile 与展开卡同走此处）。
    var coverCornerRadius: CGFloat { imageView.layer.cornerRadius }

    /// 封面图在目标视图坐标系中的实际帧（3.7 (70) B1）：
    /// imageView 恒占满整卡（layoutSubviews 中 frame =
    /// shadowView.bounds、展开/收起两态同式），故封面帧即
    /// 整卡帧；换算走视图树转换，不假设嵌套层级。
    func coverFrame(in target: UIView) -> CGRect {
        imageView.convert(imageView.bounds, to: target)
    }

    // 展开卡控件（详情 MVP 第一刀）：播放/暂停、红心、迷你进度条；
    // 未展开只留「正在播放」角标。回调由 VC 按实例注入，普通卡
    // （主页墙歌单卡）永不配置、恒隐藏。
    var onPlayTap: (() -> Void)?
    var onLikeTap: (() -> Void)?
    // (89)B b-detail-card：展开卡文字块（左上标题/歌手）＋动作
    // 排（喜欢 44×44／播放／加入队列），只在展开态显示。
    // port90（任务 8）：展开卡只留 detailTitle89（歌名）；歌手行与
    // 喜欢/播放/加入队列动作排整组撤除（覆盖 (89)B b-detail-card）。
    private let detailTitle89 = UILabel()
    private var detailTitleText89 = ""
    private var detailLayoutKey89 = ""
    /// 动作排底缘（卡坐标），VC 据此下发歌词 clip 起点覆盖。
    private let playButton = UIButton(type: .system)
    private let likeButton = UIButton(type: .system)
    /// 「已在队列」角标（3.7 (69) P9，社区版借鉴 N4）：展开
    /// 卡控件行中央的覆层小片，不增卡高、不占标题带；显隐
    /// 由 configurePlayback 的 inQueue 驱动，队列变化经宿主
    /// $queue 订阅重配可见 cell，不许陈旧。
    private let queueBadge = UILabel()
    private var queueBadgeVisible = false
    private let progressTrack = UIView()
    private let progressFill = UIView()
    private let playingBadge = UIButton(type: .system)
    private let playSpinner = UIActivityIndicatorView(style: .medium)
    private let errorLabel = UILabel()
    private var controlsVisible = false
    private var progressValue: Double = 0

    // 贴纸层（3.7 (24)，纯新增）：无版权/VIP 失败时错误条上方
    // 居中出哭猫（轮换池见 showFailureSticker）；点亮红心时
    // 红心上方浮 dog-11。均为叠加视图，不改既有控件逻辑。
    private var failureSticker: StickerView?
    private var failureStickerShown = false
    private static var failureEpisode = 0
    private var likeSticker: StickerView?

    /// 入场淡入已播过的条目（按条目 id 去重、跨 cell 复用有效）：
    /// 同一面墙里平铺重复的同一条目只在首现时淡入，后续实例直接
    /// 显示，平移时不反复闪。
    private static var entranceSeen = Set<String>()

    override init(frame: CGRect) {
        super.init(frame: frame)
        shadowView.layer.shadowColor = UIColor.black.cgColor
        shadowView.layer.shadowOpacity = 0.35
        shadowView.layer.shadowRadius = 6
        shadowView.layer.shadowOffset = CGSize(width: 0, height: 2)
        contentView.addSubview(shadowView)

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = 8
        // 未出图占位用深灰而非近黑：拖动中未加载的卡读作灰砖，不读作黑洞。
        imageView.backgroundColor = UIColor(white: 0.13, alpha: 1)
        coverContainer85.isUserInteractionEnabled = false
        shadowView.addSubview(coverContainer85)
        coverContainer85.addSubview(imageView)

        // (82) 第 9 条：压暗层紧贴封面之上、标题之下。
        lightDimView82.backgroundColor = .black
        lightDimView82.alpha = 0
        lightDimView82.layer.cornerRadius = 8
        lightDimView82.isUserInteractionEnabled = false
        shadowView.addSubview(lightDimView82)

        // port90（任务 23）：➕ 钮挂 contentView 顶层（帧在
        // layoutSubviews 按卡宽右上落位），点按只切换日记本
        // 贴入态、不走卡面点播通路（钮自身吞触摸）。
        diaryButton90.addTarget(self, action: #selector(diaryTapped90), for: .touchUpInside)
        contentView.addSubview(diaryButton90)
        NotificationCenter.default.addObserver(
            self, selector: #selector(diaryChanged90), name: .foliaDiary90Changed, object: nil)

        // port91（任务 9）：爱心圆片（毛玻璃 disc＋描边）＋心钮。
        heartDisc91.layer.cornerRadius = 12
        heartDisc91.layer.borderWidth = 0.5
        heartDisc91.layer.borderColor = UIColor.white.withAlphaComponent(0.16).cgColor
        heartDisc91.clipsToBounds = true
        heartDisc91.isUserInteractionEnabled = false
        contentView.addSubview(heartDisc91)
        heartButton91.addTarget(self, action: #selector(heartTapped91), for: .touchUpInside)
        heartButton91.accessibilityLabel = "喜欢"
        contentView.addSubview(heartButton91)
        NotificationCenter.default.addObserver(
            self, selector: #selector(likesChanged91),
            name: .foliaLikesChanged91, object: nil)

#if STORE_EDITION
        addInteraction(UIContextMenuInteraction(delegate: self))
        albumHold.allowableMovement = 6
        albumHold.minimumPressDuration = 0.46
        addGestureRecognizer(albumHold)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshLikedCover),
                                               name: StoreLikedCover.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateDepth),
                                               name: StorePrefs.changed, object: nil)
        recordSpine.colors = [0.38,0.08,-0.06,-0.38,0.22,-0.65].map {
            UIColor(white: $0 < 0 ? 0 : 1, alpha: CGFloat(abs($0))).cgColor
        }
        recordSpine.locations = [0,0.07,0.5,0.9,0.94,1]
        shadowView.layer.insertSublayer(recordSpine, at: 0)
        storeStackEdge.layer.borderWidth = 1.5
        storeStackEdge.layer.borderColor =
            UIColor.white.withAlphaComponent(0.65).cgColor
        storeStackEdge.layer.cornerRadius = 8
        storeStackEdge.isUserInteractionEnabled = false
        storeStackEdge.isHidden = true
        contentView.addSubview(storeStackEdge)

#endif
        titleLabel.font = .systemFont(ofSize: 10, weight: .medium)
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 1
        titleLabel.layer.shadowColor = UIColor.black.cgColor
        titleLabel.layer.shadowOpacity = 0.8
        titleLabel.layer.shadowRadius = 2
        titleLabel.layer.shadowOffset = .zero
        shadowView.addSubview(titleLabel)

        subtitleLabel.font = .systemFont(ofSize: 9, weight: .regular)
        subtitleLabel.textColor = UIColor.white.withAlphaComponent(0.75)
        subtitleLabel.numberOfLines = 1
        subtitleLabel.layer.shadowColor = UIColor.black.cgColor
        subtitleLabel.layer.shadowOpacity = 0.8
        subtitleLabel.layer.shadowRadius = 2
        subtitleLabel.layer.shadowOffset = .zero
        shadowView.addSubview(subtitleLabel)

        playButton.tintColor = .white
        playButton.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        playButton.layer.cornerRadius = 15
        playButton.setImage(UIImage(systemName: "play.fill"), for: .normal)
        playButton.addTarget(self, action: #selector(playButtonTapped), for: .touchUpInside)
        playButton.isHidden = true
        shadowView.addSubview(playButton)

        likeButton.tintColor = .white
        likeButton.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        likeButton.layer.cornerRadius = 15
        likeButton.setImage(UIImage(systemName: "heart"), for: .normal)
        likeButton.addTarget(self, action: #selector(likeButtonTapped), for: .touchUpInside)
        likeButton.isHidden = true
        shadowView.addSubview(likeButton)

        queueBadge.text = "✓ 已在队列"
        queueBadge.font = .systemFont(ofSize: 11, weight: .medium)
        queueBadge.textColor = .white
        queueBadge.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        queueBadge.layer.cornerRadius = 8
        queueBadge.clipsToBounds = true
        queueBadge.textAlignment = .center
        queueBadge.isHidden = true
        queueBadge.isUserInteractionEnabled = false
        shadowView.addSubview(queueBadge)

        progressTrack.backgroundColor = UIColor.white.withAlphaComponent(0.28)
        progressTrack.isHidden = true
        shadowView.addSubview(progressTrack)
        progressFill.backgroundColor = .white
        progressTrack.addSubview(progressFill)

        // 角标退回纯指示（3.7 (13) #8b，Miller 定）：进播放页改走
        // 双击卡片，角标只表示「正在播放」、不可点。
        playingBadge.setImage(UIImage(systemName: "speaker.wave.2.fill"), for: .normal)
        playingBadge.tintColor = .white
        playingBadge.layer.shadowColor = UIColor.black.cgColor
        playingBadge.layer.shadowOpacity = 0.8
        playingBadge.layer.shadowRadius = 2
        playingBadge.layer.shadowOffset = .zero
        playingBadge.isUserInteractionEnabled = false
        playingBadge.isHidden = true
        shadowView.addSubview(playingBadge)

        playSpinner.color = .white
        playSpinner.hidesWhenStopped = true
        playSpinner.isHidden = true
        shadowView.addSubview(playSpinner)

        errorLabel.font = .systemFont(ofSize: 10, weight: .medium)
        errorLabel.textColor = .white
        errorLabel.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        errorLabel.layer.cornerRadius = 4
        errorLabel.clipsToBounds = true
        errorLabel.textAlignment = .center
        errorLabel.isHidden = true
        errorLabel.isUserInteractionEnabled = true
        errorLabel.addGestureRecognizer(
            UITapGestureRecognizer(target: self, action: #selector(playButtonTapped)))
        shadowView.addSubview(errorLabel)

        // (89)B b-detail-card：展开卡文字块与动作排（初始隐藏，
        // configurePlayback 按展开态显隐；排版在 layoutSubviews）。
        detailTitle89.textColor = .white
        // port90：不截断——多行按词换行、完整显示。
        detailTitle89.numberOfLines = 0
        detailTitle89.lineBreakMode = .byWordWrapping
        detailTitle89.layer.shadowColor = UIColor.black.cgColor
        detailTitle89.layer.shadowOpacity = 0.85
        detailTitle89.layer.shadowRadius = 3
        detailTitle89.layer.shadowOffset = .zero
        detailTitle89.isHidden = true
        shadowView.addSubview(detailTitle89)

    }

    @objc private func playButtonTapped() { onPlayTap?() }
    @objc private func likeButtonTapped() { onLikeTap?() }
    /// port90：展开卡文案只剩歌名（VC 在 applyPlaybackState 时下发）。
    func configureDetail89(title: String) {
        detailTitleText89 = title
        setNeedsLayout()
    }

    /// 播放态配置（VC 在 cellForItem 与播放状态变化时调用）：展开卡
    /// 显示控件行 + 进度，当前曲目显示角标，播放/暂停与红心按实况；
    /// loadState 驱动三态（连接中转圈盖住播放键、失败出文案条）。
    func configurePlayback(expanded: Bool, isCurrent: Bool, isPlaying: Bool,
                           liked: Bool, progress: Double,
                           loadState: WallPlayLoadState = .idle,
                           inQueue: Bool = false) {
        controlsVisible = expanded
        // port90（任务 8）：卡面播放/喜欢钮在展开态撤除（点按播放走卡面
        // 手势通路、不经此二钮）；二钮本就只在展开态显示，故恒隐。
        playButton.isHidden = true
        likeButton.isHidden = true
        detailTitle89.isHidden = !expanded
        progressTrack.isHidden = !expanded
        // port90：展开态不叠在播角标与「已在队列」角标。
        playingBadge.isHidden = !isCurrent || expanded
        queueBadgeVisible = false
        queueBadge.isHidden = true
        progressValue = progress
        playButton.setImage(
            UIImage(systemName: isCurrent && isPlaying ? "pause.fill" : "play.fill"),
            for: .normal)
        if loadState.isConnecting {
            playButton.setImage(nil, for: .normal)
            if expanded { playSpinner.startAnimating() }
        } else {
            playSpinner.stopAnimating()
        }
        playSpinner.isHidden = !(expanded && loadState.isConnecting)
        if case .failed(let message) = loadState {
            errorLabel.text = message
            errorLabel.isHidden = !expanded
        } else {
            errorLabel.isHidden = true
        }
        // 贴纸层（3.7 (24)，纯新增）：失败态进出只切贴纸显隐，
        // 同一失败回合内重复 configure 不重播。
        if case .failed = loadState, expanded {
            if !failureStickerShown { showFailureSticker() }
        } else if failureStickerShown {
            failureStickerShown = false
            failureSticker?.isHidden = true
            failureSticker?.pause()
        }
        setLiked(liked)
        setNeedsLayout()
    }

    /// 无版权/VIP 贴纸轮换（映射定案）：主选 cat-20（头部特写
    /// 甩泪）与轮换 cat-10（嚎哭趴倒）、cat-05 截段（f0–f17）
    /// 交替，序列 cat-20 → cat-10 → cat-20 → cat-05 循环，
    /// 保证主选占比且同一只不连着出现两遍。均播一次停末帧。
    /// 失败贴纸轮换取只（持久失败态与 (28) 跳过闪现共用同一
    /// 轮换序，保证同一只不连着出现两遍）。
    static func nextFailureStickerAsset() -> String {
        let pool = ["cat-20", "cat-10", "cat-20", "cat-05"]
        let asset = pool[failureEpisode % pool.count]
        failureEpisode += 1
        return asset
    }

    private func showFailureSticker() {
        failureStickerShown = true
        let asset = Self.nextFailureStickerAsset()
        let sticker: StickerView
        if let existing = failureSticker {
            sticker = existing
        } else {
            sticker = StickerView()
            shadowView.addSubview(sticker)
            failureSticker = sticker
        }
        sticker.crumbScene = "card-failure"
        sticker.setSticker(asset, mode: .once(holdLast: true))
        sticker.isHidden = false
        setNeedsLayout()
    }

    /// 点亮红心庆祝（映射定案）：dog-11 抱爱心在红心按钮上方
    /// 浮出，播 2 圈（约 2.6s）后淡出。由 VC 的 likeTapped 在
    /// 新状态为已收藏时调用。
    func showLikeCelebration() {
        let sticker: StickerView
        if let existing = likeSticker {
            sticker = existing
        } else {
            sticker = StickerView()
            shadowView.addSubview(sticker)
            likeSticker = sticker
        }
        sticker.alpha = 1
        sticker.isHidden = false
        // 轮廓柔光（3.7 (28)）：dog-11 线条型浅色主体，深色
        // 封面上靠一圈极淡亮边保轮廓可辨。
        sticker.silhouetteHaloEnabled = true
        sticker.crumbScene = "card-like"
        sticker.setSticker("dog-11", mode: .loops(2))
        sticker.onFinished = { [weak sticker] in
            UIView.animate(withDuration: 0.3) {
                sticker?.alpha = 0
            } completion: { _ in
                sticker?.isHidden = true
                sticker?.alpha = 1
            }
        }
        setNeedsLayout()
    }

    /// 取消收藏（3.7 (28) 新增，与收藏庆祝成对）：同一落点冒
    /// cat-04（单爪抹泪，映射里「取消收藏」场景的定案主选），
    /// 播一次停末帧、多停留 1.1s 再淡出。由 VC 的 likeTapped
    /// 在新状态为未收藏时调用。
    func showUnlikeSticker() {
        let sticker: StickerView
        if let existing = likeSticker {
            sticker = existing
        } else {
            sticker = StickerView()
            shadowView.addSubview(sticker)
            likeSticker = sticker
        }
        sticker.alpha = 1
        sticker.isHidden = false
        sticker.silhouetteHaloEnabled = false
        sticker.crumbScene = "card-like"
        sticker.setSticker("cat-04", mode: .once(holdLast: true))
        sticker.onFinished = { [weak sticker] in
            UIView.animate(withDuration: 0.3, delay: 1.1, options: []) {
                sticker?.alpha = 0
            } completion: { _ in
                sticker?.isHidden = true
                sticker?.alpha = 1
            }
        }
        setNeedsLayout()
    }

    // 跳过闪现（3.7 (28)）：独立视图，与持久失败贴纸同落点
    // （卡内左上角），不碰 failureStickerShown 状态机。
    private var skipSticker: StickerView?
    private var skipFlashWork: DispatchWorkItem?

    /// 确定性不可播被自动跳过时闪现一次无版权贴纸作提示。
    /// 持久失败贴纸在显时不叠加。
    func flashSkipSticker() {
        guard !failureStickerShown else { return }
        let sticker: StickerView
        if let existing = skipSticker {
            sticker = existing
        } else {
            sticker = StickerView()
            shadowView.addSubview(sticker)
            skipSticker = sticker
        }
        sticker.alpha = 1
        sticker.isHidden = false
        sticker.crumbScene = "card-skip"
        sticker.setSticker(Self.nextFailureStickerAsset(), mode: .once(holdLast: true))
        setNeedsLayout()
        skipFlashWork?.cancel()
        let work = DispatchWorkItem { [weak sticker] in
            UIView.animate(withDuration: 0.3) {
                sticker?.alpha = 0
            } completion: { _ in
                sticker?.isHidden = true
                sticker?.alpha = 1
            }
        }
        skipFlashWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
    }

    func setLiked(_ liked: Bool) {
        likeButton.setImage(
            UIImage(systemName: liked ? "heart.fill" : "heart"), for: .normal)
        // (68) A1 状态强可视化：已喜欢 = 整钮填充喜欢色＋白心；
        // 未喜欢维持现行（黑 45% 底＋白描边心）。
        likeButton.tintColor = .white
        likeButton.backgroundColor = liked
            ? UIColor(red: 1, green: 0.35, blue: 0.45, alpha: 0.95)
            : UIColor.black.withAlphaComponent(0.45)
    }

    /// 进度条热更新（VC 的 0.3 秒计时器只打这一处，不整表刷新）。
    func updateProgress(_ progress: Double) {
        progressValue = progress
        layoutProgressFill()
    }

    private func layoutProgressFill() {
        let w = progressTrack.bounds.width
        progressFill.frame = CGRect(
            x: 0, y: 0,
            width: w * CGFloat(max(0, min(1, progressValue))),
            height: progressTrack.bounds.height)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        shadowView.frame = contentView.bounds
        shadowView.layer.shadowPath = UIBezierPath(
            roundedRect: contentView.bounds, cornerRadius: 8).cgPath
        // (85) 审计二选项 B：容器 frame 每拍可设（恒
        // identity、无 transform 可吃）；imageView frame
        // 只在尺寸真变化时设——且若正处放大态，先摘
        // transform 设帧再原样挂回（对带 transform 视图设
        // frame 行为未定义，必须绕开）。
        coverContainer85.frame = shadowView.bounds
#if STORE_EDITION
        // 外扩部分也要压暗。旋转时共用同一几何，聚焦缩放期间不写 frame。
        let mode = isStoreFunctionCard ? 0 : storeHomeMode
        let list = mode == 1
        let paper = mode == 2
        let card = shadowView.bounds
        recordSpine.isHidden = !list
        recordSpine.frame = card
        shadowView.backgroundColor = paper ? UIColor(white: 0.97, alpha: 1)
            : list ? UIColor(white: 0.14, alpha: 1) : .clear
        let coverRect: CGRect
        if list {
            coverRect = CGRect(x: 0, y: 0, width: card.height, height: card.height)
        } else if paper {
            let side = max(1, card.width - 16)
            coverRect = CGRect(x: 8, y: 8, width: side, height: side)
        } else {
            coverRect = card.insetBy(dx: -1, dy: -1)
        }
        imageView.bounds.size = coverRect.size
        imageView.center = CGPoint(x: coverRect.midX, y: coverRect.midY)
        // 书脊贴可见卡边，保留封面外扩的 1pt 补缝区，随封面一起缩放。
        if mode == 0 && lightWall82 == "home" && !isStoreFunctionCard {
            let edge = photoBinding ?? SleeveBinding.attach(to: imageView)
            photoBinding = edge
            edge.isHidden = false
            SleeveBinding.fit(edge, imageView.bounds.insetBy(dx: 1, dy: 1))
        } else {
            photoBinding?.isHidden = true
        }
        lightDimView82.bounds.size = coverRect.size
        lightDimView82.center = imageView.center
#else
        if imageView.frame.size != coverContainer85.bounds.size {
            let zoom = imageView.transform
            imageView.transform = .identity
            imageView.frame = coverContainer85.bounds
            imageView.transform = zoom
        }
        lightDimView82.frame = shadowView.bounds
#endif
#if STORE_EDITION
        storeFunctionView?.frame = shadowView.bounds
        // v1.12 小缝隙打补丁：卡片直角＋封面四边各外扩
        // 1pt 与邻卡重叠（适配各形状的小布丁），圆角与投影
        // 造成的发丝缝/角缝全盖住，无缝满铺。
        imageView.layer.cornerRadius = 0
        lightDimView82.layer.cornerRadius = 0
        // 高低差立体感：按封面面积分四档高度——大封面抬高
        // （投影浓、偏移大、压在邻卡之上），小封面贴墙
        // （投影淡而近）；无缝满铺不变，阴影落到邻卡上
        // 形成层叠高低差。展开卡恒最高。
        let side = sqrt(max(contentView.bounds.width, 1)
                        * max(contentView.bounds.height, 1))
        let tier = side > 260 ? 3 : side > 180 ? 2 : side > 110 ? 1 : 0
        shadowView.layer.shadowColor = UIColor.black.cgColor
        shadowView.layer.shadowOpacity =
            StorePrefs.bool("depth",true) ? [0.22, 0.34, 0.45, 0.56][tier] : 0
        shadowView.layer.shadowRadius = [3, 6, 10, 15][tier]
        shadowView.layer.shadowOffset = CGSize(
            width: CGFloat(tier) * 1.6,
            height: 2 + CGFloat(tier) * 3.2)
        shadowView.layer.shadowPath = UIBezierPath(
            rect: contentView.bounds).cgPath
        layer.zPosition = controlsVisible ? 5 : CGFloat(tier) * 0.1
        storeStackEdge.frame = contentView.bounds.insetBy(dx: 3, dy: 3)
            .offsetBy(dx: 3, dy: -3)
#endif
        // port90（任务 23）：➕ 钮恒贴封面右上（距右/上 6）。
        diaryButton90.frame = CGRect(x: contentView.bounds.width - 30, y: 6,
                                     width: 24, height: 24)
        let bounds = shadowView.bounds
        // (66) 歌单卡片样式消费（playlistCardStyle62）：纯图
        // 片封面档隐藏标题/副行、封面独占卡面；拍立得卡片档
        // 为现行标题条形态。设置变更经宿主 reloadData 重排。
        let imageOnly = SettingsStore.playlistCardStyle62 == "image"
        // 展开卡底部让位：进度条 3 + 控件行 34，标题/副行整体上移。
        let bottomInset: CGFloat = controlsVisible ? 41 : 4
        let labelHeight: CGFloat = 16
        let hasSubtitle = !(subtitleLabel.text ?? "").isEmpty
        let titleY = bounds.height - bottomInset - labelHeight - (hasSubtitle ? 13 : 0)
        titleLabel.frame = CGRect(
            x: 6, y: titleY,
            width: bounds.width - 42, height: labelHeight)
        // port90：展开态卡底重复歌名/歌手行隐藏（封面只留顶部歌名）。
        titleLabel.isHidden = imageOnly || controlsVisible
        subtitleLabel.frame = CGRect(
            x: 6, y: bounds.height - bottomInset - 13,
            width: bounds.width - 42, height: 12)
        subtitleLabel.isHidden = imageOnly || !hasSubtitle || controlsVisible
        // port91（任务 9）：爱心钉封面左下（标题带上方 6pt；
        // 纯图档贴底 6pt），展开卡形态不挂（详情走卡内通路）。
        // (97) 第 7 条：Miller (96) 真机令爱心改右下角——x 自
        // 左 6 改右缘内 6（右上角 ➕ 日记本不动、不相撞：
        // 日记在顶行 y=6、爱心在底部标题带上方）。
        // (98) 第 5 条：heartY 两档统一底锚（卡高−30，右/底内距各 6）。
        let heartY = bounds.height - 30
        heartDisc91.frame = CGRect(x: bounds.width - 30, y: heartY, width: 24, height: 24)
        if !Self.heartPosLogged98 {
            Self.heartPosLogged98 = true
            Breadcrumbs.log("p98 heart pos host=wall r=\(Int(bounds.width - heartDisc91.frame.maxX)) b=\(Int(bounds.height - heartDisc91.frame.maxY))")
        }
        heartButton91.frame = heartDisc91.frame
#if STORE_EDITION
        // v1.10.1 极简：爱心加号常态不露，收进展开卡/长按菜单
        let heartHidden91 = true
        diaryButton90.isHidden = true
#else
        let heartHidden91 = controlsVisible || !heartIsSong91
#endif
        heartDisc91.isHidden = heartHidden91
        heartButton91.isHidden = heartHidden91
        if controlsVisible {
            // port90（任务 8 覆盖 b-detail-card）：封面只留歌名——
            // 19pt semibold、行高 1.15、宽＝卡宽−32、按词换行不截断，
            // 高上限 0.34×卡高（歌词窗默认 clip 自 0.40 起、不相撞）。
            let detailMargin: CGFloat = 16
            let detailTextWidth = bounds.width - detailMargin * 2
            let detailFontSize: CGFloat = 19
            if detailTitleText89 != detailLayoutKey89 {
                detailLayoutKey89 = detailTitleText89
                let style = NSMutableParagraphStyle()
                style.minimumLineHeight = detailFontSize * 1.15
                style.maximumLineHeight = detailFontSize * 1.15
                style.lineBreakMode = .byWordWrapping
                detailTitle89.attributedText = NSAttributedString(
                    string: detailTitleText89,
                    attributes: [.paragraphStyle: style,
                                 .font: UIFont.systemFont(ofSize: detailFontSize, weight: .semibold),
                                 .foregroundColor: UIColor.white])
            }
            let detailTitleHeight = min(
                detailTitle89.sizeThatFits(CGSize(
                    width: detailTextWidth,
                    height: .greatestFiniteMagnitude)).height,
                bounds.height * 0.34)
            detailTitle89.frame = CGRect(
                x: detailMargin, y: 14,
                width: detailTextWidth, height: detailTitleHeight)
            let barTop = bounds.height - 37
            playButton.frame = CGRect(x: 8, y: barTop + 2, width: 30, height: 30)
            likeButton.frame = CGRect(x: bounds.width - 38, y: barTop + 2, width: 30, height: 30)
            progressTrack.frame = CGRect(x: 0, y: bounds.height - 3, width: bounds.width, height: 3)
            layoutProgressFill()
            playSpinner.frame = playButton.frame
            // (69) P9：角标居控件行中央（播放/红心钮之间），
            // 固定高 22、宽按文案定尺，不挤标题带、不增卡高。
            if queueBadgeVisible {
                let badgeWidth: CGFloat = 76
                queueBadge.frame = CGRect(
                    x: (bounds.width - badgeWidth) / 2, y: barTop + 6,
                    width: badgeWidth, height: 22)
            }
            errorLabel.frame = CGRect(x: 6, y: barTop - 19,
                                      width: bounds.width - 12, height: 15)
            // 贴纸层穿模治理（3.7 (25)）：失败贴纸 64pt 移到
            // 卡内左上角纯封面区——避错误条（barTop-19）、标题
            // 带（titleY 起）、底部控件行与右上角播放角标；
            // 红心贴纸 64pt 仍居红心按钮正上方，但下沿抬到标题
            // 带上沿之上 4pt，长标题尾行也不被压。
            failureSticker?.frame = CGRect(
                x: 8, y: 8, width: 64, height: 64)
            skipSticker?.frame = CGRect(
                x: 8, y: 8, width: 64, height: 64)
            likeSticker?.frame = CGRect(
                x: bounds.width - 38 - 17,
                y: max(8, titleY - 4 - 64),
                width: 64, height: 64)
        }
        playingBadge.frame = CGRect(x: bounds.width - 30, y: 4, width: 24, height: 24)
#if STORE_EDITION
        titleLabel.textColor = paper ? .black : .white
        subtitleLabel.textColor = titleLabel.textColor.withAlphaComponent(0.75)
        titleLabel.layer.shadowOpacity = paper ? 0 : 0.8
        subtitleLabel.layer.shadowOpacity = paper ? 0 : 0.8
        titleLabel.font = .systemFont(ofSize: list ? 16 : paper ? 13 : 10, weight: .medium)
        subtitleLabel.font = .systemFont(ofSize: list ? 13 : paper ? 11 : 9)
        if (list || paper) && !controlsVisible {
            let x = list ? card.height + 14 : 8
            let y = list ? (card.height - (hasSubtitle ? 40 : 22)) / 2 : coverRect.maxY + 4
            titleLabel.frame = CGRect(x: x, y: y, width: max(0, card.width - x - 10), height: 22)
            subtitleLabel.frame = titleLabel.frame.offsetBy(dx: 0, dy: 19)
            titleLabel.isHidden = false
            subtitleLabel.isHidden = !hasSubtitle
        }
        if isStoreFunctionCard {
            // v1.7：功能卡砖标题/副行/爱心/日记钮持续隐藏，
            // 末尾统一压住，不被上方通用布局赋值复活盖面板。
            titleLabel.isHidden = true
            subtitleLabel.isHidden = true
            diaryButton90.isHidden = true
            heartButton91.isHidden = true
            heartDisc91.isHidden = true
            playingBadge.isHidden = true
        }
#endif
    }

    /// 按压反馈（(60) 第 3 条①，两面墙共用本 cell）：touch-down
    /// （isHighlighted 置真与 VC 的 didHighlightItemAt 同点）缩
    /// 0.96、touch-up/取消以系统弹簧回弹（约 0.25s）；滚动开始
    /// 时 VC 调 cancelPressForScroll 交还滚动、按压态即取消，
    /// 不与平移手势打架。
    override var isHighlighted: Bool {
        didSet { applyPressTransform(isHighlighted) }
    }

    func applyPressTransform(_ pressed: Bool) {
#if STORE_EDITION
        if albumHold.isEnabled && openAlbum != nil && UIAccessibility.isReduceMotionEnabled {
            contentView.transform = .identity
            return
        }
#endif
        UIView.animate(withDuration: pressed ? 0.18 : 0.25, delay: 0,
                       usingSpringWithDamping: pressed ? 0.8 : 0.65,
                       initialSpringVelocity: 0.2,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.contentView.transform = pressed
                ? CGAffineTransform(scaleX: 0.96, y: 0.96) : .identity
        }
    }

    /// 滚动接管时取消按压态：立即弹簧回弹，之后 touch 结束时
    /// isHighlighted 复位再调一次回弹为同目标、无副作用。
    func cancelPressForScroll() {
        guard isHighlighted || contentView.transform != .identity else { return }
        applyPressTransform(false)
    }

    func configure(entry: WallPrototypeViewController.Entry, tier: Int,
                   wall: String = "tracks") {
        WallTileStats78.noteCfg79()
        // (82) 第 9 条：登记本砖的墙名＋条目 id 并按当前灯
        // 光状态落压暗（重刷由宿主在广播时逐砖调本方法或
        // applyLight82）。
        lightWall82 = wall
        lightEntryId82 = entry.id
#if STORE_EDITION
        contentView.transform = .identity
        albumHold.isEnabled = openAlbum != nil && (entry.id.hasPrefix("am_album_")
            || entry.id.hasPrefix("am_song_") || entry.id.hasPrefix("am_playlist_"))
#endif
        applyLight82(animated: false)
        // port90（任务 23）：登记本砖歌曲并回刷 ➕ 贴入态。
        // 歌单形条目（副行「歌单 · N」）不是歌曲、不挂 ➕。
        diarySong90 = DiarySong90(id: entry.id, title: entry.title,
                                  artist: entry.subtitle ?? "", artwork: entry.picUrl)
        diaryButton90.isHidden = entry.subtitle?.hasPrefix("歌单") ?? false
        DiaryAddButton90.refresh(diaryButton90, songId: entry.id)
        // port91（任务 9）：爱心登记本砖歌曲并回刷（歌单形
        // 条目不挂）；任务 2：封面砖注册进 FxLinkage91 联动。
        heartTrackId91 = entry.id
        heartIsSong91 = !(entry.subtitle?.hasPrefix("歌单") ?? false)
        refreshHeart91()
        FxLinkage91.shared.registerTile(cover: imageView, container: coverContainer85)
        titleLabel.text = entry.title
        subtitleLabel.text = entry.subtitle
        setNeedsLayout()
        loadTask?.cancel()
#if STORE_EDITION
        // v1.6 功能海报卡：合成条目整卡换功能面板，标题/爱心/
        // 日记钮全隐，按钮真功能经 StoreFunctionCard.handler。
        if entry.id == StoreFunctionCard.entryId {
            isStoreFunctionCard = true
            if storeFunctionView == nil {
                let panel = StoreFunctionCardView()
                contentView.addSubview(panel)
                storeFunctionView = panel
            }
            storeFunctionView?.isHidden = false
            // v1.7 点按自证：面板恒置顶于 contentView，按钮
            // 帧由面板手动布局给满（旧版 stack 压行致帧细条
            // 化、点按落背景被墙吞）。handler 是否注入一并
            // 落痕，日志可判接线。
            if let panel = storeFunctionView {
                contentView.bringSubviewToFront(panel)
            }
            storeFunctionView?.refreshLayoutSelection()
            Breadcrumbs.log("store.funccard configure handler="
                + "\(StoreFunctionCard.handler != nil ? 1 : 0)")
            titleLabel.isHidden = true
            subtitleLabel.isHidden = true
            diaryButton90.isHidden = true
            heartButton91.isHidden = true
            heartDisc91.isHidden = true
            currentUrl = nil
            coverPlaceholder = false
            setNeedsLayout()
            return
        }
        isStoreFunctionCard = false
        storeFunctionView?.isHidden = true
#if STORE_EDITION
        // v1.12：墙卡类型小圆点撤掉（Miller 令）。
        storeStackEdge.isHidden = true
#endif
        titleLabel.isHidden = false
        subtitleLabel.isHidden = false
        heartButton91.isHidden = false
        heartDisc91.isHidden = false
#endif
#if STORE_EDITION
        if entry.id == "store_liked" {
            currentUrl = nil
            coverPlaceholder = false
            stopPlaceholderPulse()
            imageView.backgroundColor = .systemPink
            refreshLikedCover()
            return
        }
#endif
        guard let pic = entry.picUrl,
              let urlString = NativeCoverLoader.shared.proxiedURLString(pic, tier: tier) else {
            // (79) 第 3 条：早退分支原渲染纯黑（image=nil
            // ＋clear 底）且不计任何量测——拖动中本地服务
            // 掉线（port=0）时新配置的砖整片纯黑、正与
            // 「未请求」侧形态吻合。本版：计数＋垫主色/
            // 哈希色（不许露纯黑）＋port=0 时异步拉活本
            // 地服务后以同 entry 重配置一次（重试上限由
            // noURLRetry79 守，每次 configure 重置）。
            WallTileStats78.noteNoURL79()
            currentUrl = nil
            // (82) 第 1 条：早退分支同样画占位图，不露空图。
            coverPlaceholder = entry.picUrl != nil
            imageView.image = entry.picUrl.map {
                NativeCoverLoader.shared.placeholderImage(for: $0)
            }
            imageView.backgroundColor = entry.picUrl.map {
                NativeCoverLoader.shared.dominantColorAnyTier(raw: $0, excludingTier: tier)
                    ?? NativeCoverLoader.placeholderColor(for: $0)
            } ?? .clear
            stopPlaceholderPulse()
            if entry.picUrl != nil, LocalServer.shared.port == 0,
               noURLRetry79 < 2 {
                noURLRetry79 += 1
                let retryEntry = entry
                let retryTier = tier
                loadTask = Task { [weak self] in
                    let alive = await LocalServer.shared.ensureAlive(timeout: 3)
                    guard let self, alive else { return }
                    await MainActor.run {
                        // cell 已被复用给别的 entry（currentUrl
                        // 已立）时不许覆盖新内容。
                        guard self.currentUrl == nil else { return }
                        guard !Task.isCancelled, self.lightEntryId82 == retryEntry.id else { return }
                        self.configure(entry: retryEntry, tier: retryTier, wall: wall)
                    }
                }
            }
            return
        }
        noURLRetry79 = 0
        currentUrl = urlString
        // (84) pf84 转化登记：本砖请求键若曾被预取入队，
        // 记一次转化（口径见 NativeCoverLoader.noteConfigure84）。
        NativeCoverLoader.shared.noteConfigure84(urlString: urlString)
        // 缓存命中同步上图：reloadData/复用重建时不先清空、不异步等一帧，
        // 这是拖动闪黑的主修复。
        if let cached = NativeCoverLoader.shared.cachedImage(for: urlString,tier:tier) {
            coverPlaceholder = false
            stopPlaceholderPulse()
            imageView.backgroundColor = .clear
            imageView.image = cached
            WallTileStats78.note84(sync: true, placeholderImage: false, wall: wall)
            return
        }
        // (72) 主色占位：无目标档图时先垫色——任一档已解码图
        // 的主色优先，再无缓存按地址哈希给暗调色，加载中不
        // 许露纯黑（Miller (71)：歌单页滑快了还是黑屏）。
        imageView.backgroundColor =
            NativeCoverLoader.shared.dominantColorAnyTier(raw: pic, excludingTier: tier)
            ?? NativeCoverLoader.placeholderColor(for: pic)
        if let placeholder = NativeCoverLoader.shared.cachedImageAnyTier(raw: pic, excludingTier: tier) {
            coverPlaceholder = true
            stopPlaceholderPulse()
            imageView.image = placeholder
            WallTileStats78.note84(sync: false, placeholderImage: true, wall: wall)
        } else {
            // (82) 第 1 条：无任何缓存图时画占位图（主题色
            // 块＋音符）而非只垫近黑底色——(81) 判读定案旧
            // 占位在真机读作纯黑、blank 计数也落在此分支。
            // 占位图在场即计 phimg，blank 只剩 pic 为空的
            // 真无封面条目。
            coverPlaceholder = true
            stopPlaceholderPulse()
            imageView.image = NativeCoverLoader.shared.placeholderImage(for: pic)
            WallTileStats78.note84(sync: false, placeholderImage: true, wall: wall)
        }
        WallTileStats78.noteReq79()
        loadTask = Task { [weak self] in
            let image = await NativeCoverLoader.shared.image(for: urlString, tier: tier)
            guard let self else { return }
            await MainActor.run {
                guard self.currentUrl == urlString else { return }
                self.stopPlaceholderPulse()
                if let image {
                    self.coverPlaceholder = false
                    self.imageView.backgroundColor = .clear
                    self.imageView.image = image
                } else {
#if STORE_EDITION
                    // v1.6 下载失败二次兜底：MediaPlayer 本地封面
                    // 按专辑/歌名＋艺人直取上图（副行「专辑 ·
                    // 艺人」解析艺人），不再留占位等下轮。
                    let artist = entry.subtitle?
                        .components(separatedBy: " · ").last ?? ""
                    if let mp = StoreMediaCover.image(
                            albumTitle: entry.title, artist: artist)
                        ?? StoreMediaCover.image(
                            songTitle: entry.title, artist: artist) {
                        self.coverPlaceholder = false
                        self.imageView.backgroundColor = .clear
                        self.imageView.image = mp
                        Breadcrumbs.log("store.cover mp-cell-fallback ok")
                    }
#endif
                }
            }
        }
    }

    /// (82) 第 9 条：按当前灯光状态落压暗（开灯 0／关灯
    /// 焦点 0／关灯其余 0.78），animated 时走自然减速淡变。
    /// (83) 第 3 条：焦点态同拍维护封面放大（见下）。
    func applyLight82(animated: Bool) {
        guard let entryId = lightEntryId82 else {
            lightDimView82.alpha = 0
            applyLightFocusZoom83(focused: false, animated: false)
            return
        }
        let target = WallLight82.dimAlpha(wall: lightWall82, entryId: entryId)
        if animated {
            UIView.animate(withDuration: 0.45, delay: 0,
                           options: [.curveEaseOut, .allowUserInteraction]) {
                self.lightDimView82.alpha = target
            }
        } else {
            lightDimView82.layer.removeAnimation(forKey: "opacity")
            lightDimView82.alpha = target
        }
        let focused = !WallLight82.isOn && WallLight82.focusEnabled82
            && WallLight82.focusedId(wall: lightWall82) == entryId
        applyLightFocusZoom83(focused: focused, animated: animated)
    }

    /// port90（任务 23）：➕ 点按——只切换日记本贴入态。
    /// 关灯态下点砖本有「首点点亮」仲裁（宿主 didSelect 通
    /// 路），➕ 是钮自身触摸、不进宿主选择通路，两者不串。
    @objc private func diaryTapped90() {
        guard let song = diarySong90 else { return }
#if STORE_EDITION
        // v1.10 加号真落点：加资料库/加歌单/建歌单菜单
        // （单曲卡才有加号语义，专辑歌单卡不挂）。
        if song.id.hasPrefix("am_song_") || song.id.hasPrefix("am_") {
            StoreLikePlus.presentPlusMenu(
                entryId: song.id, title: song.title,
                from: diaryButton90)
            return
        }
#endif
        DiaryStore90.toggle(song)
        DiaryAddButton90.refresh(diaryButton90, songId: song.id)
    }

    @objc private func diaryChanged90() {
        DiaryAddButton90.refresh(diaryButton90, songId: diarySong90?.id)
    }

    /// port91（任务 9）：爱心回刷——未选白描边空心、已选
    /// 实心红 #FF5973（与样板爱心视图定版一致）。
    private func refreshHeart91() {
        let liked = heartTrackId91.map { LikesStore.shared.isLiked($0) } ?? false
        heartButton91.setImage(
            DeckGlyph82.image(liked ? .heartFill : .heart, pointSize: 15),
            for: .normal)
        heartButton91.tintColor = liked
            ? UIColor(red: 1, green: 0x59 / 255, blue: 0x73 / 255, alpha: 1) : .white
        heartButton91.accessibilityLabel = liked ? "取消喜欢" : "喜欢"
    }

    @objc private func likesChanged91(_ note: Notification) {
        guard let id = note.userInfo?["trackId"] as? String,
              id == heartTrackId91 else { return }
        refreshHeart91()
    }

    /// port91（任务 9）：爱心点按——LikesStore 本地先行（与
    /// 播放台/控制台同一源）＋云端同步失败回滚；Pulse
    /// Heart：收缩（0.45s×30%）→翻色→弹簧过冲 1.25→0.94→1。
    @objc private func heartTapped91() {
        guard let id = heartTrackId91 else { return }
        UIView.animate(withDuration: 0.135, delay: 0, options: [.curveEaseIn]) {
            self.heartButton91.transform = CGAffineTransform(scaleX: 0.3, y: 0.3)
            self.heartDisc91.transform = CGAffineTransform(scaleX: 0.3, y: 0.3)
        } completion: { _ in
            let newState = LikesStore.shared.toggle(id)
            self.refreshHeart91()
            UIView.animate(withDuration: 0.315, delay: 0,
                           usingSpringWithDamping: 0.45, initialSpringVelocity: 1.4,
                           options: [.allowUserInteraction]) {
                self.heartButton91.transform = .identity
                self.heartDisc91.transform = .identity
            }
#if STORE_EDITION
            // v1.10 爱心：本地我喜欢集合为主，点亮顺带加
            // 资料库，不冒充同步 Apple Music 最爱。
            NativePlaybackFailureToast.show(
                message: newState ? "已加入我喜欢" : "已取消喜欢")
            Breadcrumbs.log("store.likeplus heart on=\(newState ? 1 : 0)")
            if newState { StoreLikePlus.heartOn(entryId: id) }
            return
#else
            NativePlaybackFailureToast.show(message: newState ? "已喜欢" : "已取消喜欢")
            Breadcrumbs.log("p91 heart on=\(newState ? 1 : 0)")
#endif
            Task {
                do {
                    _ = try await NativeDataClient.shared.setLike(trackId: id, like: newState)
                    // (92) 任务 6：点亮且云端同步成功才触发宠
                    // 物反应（回滚支不触发，见 catch）；格子已
                    // 复用给别曲时只发全局宠物反应、不在本格
                    // 误炸烟花。
                    if newState {
                        await MainActor.run {
                            FxLinkage91.shared.petHeartReaction92()
                            if self.heartTrackId91 == id,
                               let host = self.heartButton91.superview {
                                PawFirework81.burst(
                                    in: host, at: self.heartButton91.center)
                            }
                            Breadcrumbs.log("p92 heart react=1")
                        }
                    }
                } catch {
                    LikesStore.shared.toggle(id)
                    Breadcrumbs.log("p92 heart react=0")
                }
            }
        }
    }

    /// (83) 第 3 条：关灯点亮时被点封面慢慢放大——曲线与
    /// 时长不另写一版：与曲目墙平时点按展开的共享弹簧同
    /// 参（animateHeroExpansion 的 UIViewPropertyAnimator
    /// 0.45s／damping 0.86，封面原地长大同一手感），落点
    /// 只动 imageView 本体（封面放大、不动整砖布局）；焦
    /// 点移走/开灯/复用即同曲线收回。放大期间本砖抬到邻
    /// 砖之上（zPosition 仅本类用、墙布局不用此字段）。
    private func applyLightFocusZoom83(focused: Bool, animated: Bool) {
        guard focused != lightZoomed83 else { return }
        lightZoomed83 = focused
        layer.zPosition = focused ? 10 : 0
        // (85) 审计二：倍率 1.1→1.15（与点按展开同量级
        // 感；容器层已根除 frame/transform 之争，见类头）。
        let target: CGAffineTransform = focused
            ? CGAffineTransform(scaleX: 1.15, y: 1.15) : .identity
        if animated {
            UIView.animate(withDuration: 0.45, delay: 0,
                           usingSpringWithDamping: 0.86,
                           initialSpringVelocity: 0.2,
                           options: [.allowUserInteraction,
                                     .beginFromCurrentState]) {
                self.imageView.transform = target
#if STORE_EDITION
                self.lightDimView82.transform = target
#endif
            }
        } else {
            imageView.transform = target
#if STORE_EDITION
            lightDimView82.transform = target
#endif
        }
        // (85) light85 存活见证：落定后 0.6s 读 transform
        // 实际值——仍为目标 scale＝放大存活；被布局吃掉
        // 则 sx 回 1.00。下轮日志直接判这条生死。
        if focused {
            let wall = lightWall82
            let entryId = lightEntryId82 ?? "-"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, self.lightZoomed83 else { return }
                let sx = self.imageView.transform.a
                Breadcrumbs.log("light85 zoom wall=\(wall) id=\(entryId)"
                    + " sx=\(String(format: "%.2f", sx))"
                    + " alive=\(abs(sx - 1.15) < 0.01 ? 1 : 0)")
            }
        }
    }

    /// (82) 第 9 条：开灯波浪点亮本砖时的闪光＋星尘（宿主
    /// 按对角波次逐砖调用）：白色闪光层一闪而过＋8 颗暖色
    /// 像素粒子自砖面迸出上漂。
    func playLightFlash82() {
        // (85) 容器层后：闪光层改插容器之上（imageView 已
        // 非 shadowView 直子，aboveSubview 须同级）。
        let flash = UIView(frame: coverContainer85.frame)
        flash.backgroundColor = .white
        flash.layer.cornerRadius = 8
        flash.alpha = 0.55
        flash.isUserInteractionEnabled = false
        shadowView.insertSubview(flash, aboveSubview: coverContainer85)
        UIView.animate(withDuration: 0.5, delay: 0, options: [.curveEaseOut]) {
            flash.alpha = 0
        } completion: { _ in flash.removeFromSuperview() }
        Particles82.burst(in: shadowView,
                          at: CGPoint(x: bounds.midX, y: bounds.midY),
                          colors: [UIColor(red: 1, green: 0.93, blue: 0.75, alpha: 1),
                                   UIColor(red: 1, green: 0.80, blue: 0.45, alpha: 1)],
                          count: 8, power: 42)
    }

    /// 未出图占位的呼吸微光（Miller 定：加载不能干等）：只在无图且
    /// 加载在途时跑；图片到达、加载失败（image 为 nil 时同样停）、
    /// cell 复用时都停，不留常驻动画。
    private func startPlaceholderPulse() {
        guard imageView.layer.animation(forKey: "foliaPulse") == nil else { return }
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 0.55
        pulse.toValue = 0.92
        pulse.duration = 1.05
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        imageView.layer.add(pulse, forKey: "foliaPulse")
    }

    private func stopPlaceholderPulse() {
        imageView.layer.removeAnimation(forKey: "foliaPulse")
    }

    /// 首现淡入（每条目每进程一次）：alpha + 0.97→1 轻缩放；
    /// delay 由 VC 的首屏波次调度给出（总时长 ≤0.45 秒）。
    func playEntranceIfNeeded(key: String, delay: TimeInterval = 0) {
        guard !key.isEmpty, !Self.entranceSeen.contains(key) else { return }
        Self.entranceSeen.insert(key)
        contentView.alpha = 0
        contentView.transform = CGAffineTransform(scaleX: 0.97, y: 0.97)
        UIView.animate(withDuration: 0.32, delay: delay, options: [.curveEaseOut]) {
            self.contentView.alpha = 1
            self.contentView.transform = .identity
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        // port91：联动注销（防复用砖残留雪檐/提亮/风摆）。
        FxLinkage91.shared.unregisterTile(cover: imageView)
        heartTrackId91 = nil
        loadTask?.cancel()
        loadTask = nil
        currentUrl = nil
        coverPlaceholder = false
        // (82) 第 9 条：复用先清灯光登记，configure 随即重落。
        lightEntryId82 = nil
        lightDimView82.alpha = 0
        // (83) 第 3 条：焦点放大态一并清（防复用砖带大图）。
        lightZoomed83 = false
        layer.zPosition = 0
        imageView.transform = .identity
#if STORE_EDITION
        lightDimView82.transform = .identity
#endif
        imageView.image = nil
        stopPlaceholderPulse()
        contentView.alpha = 1
        contentView.transform = .identity
        titleLabel.text = nil
        subtitleLabel.text = nil
        onPlayTap = nil
        onLikeTap = nil
        controlsVisible = false
        playButton.isHidden = true
        likeButton.isHidden = true
        progressTrack.isHidden = true
        playingBadge.isHidden = true
        playSpinner.stopAnimating()
        playSpinner.isHidden = true
        errorLabel.isHidden = true
        errorLabel.text = nil
        progressValue = 0
        // 贴纸层（3.7 (24)）：复用时收起两只贴纸。
        failureStickerShown = false
        failureSticker?.isHidden = true
        likeSticker?.isHidden = true
        likeSticker?.alpha = 1
        // 跳过闪现（3.7 (28)）：复用时一并收起并取消待发淡出。
        skipFlashWork?.cancel()
        skipFlashWork = nil
        skipSticker?.isHidden = true
        skipSticker?.alpha = 1
    }
}

// MARK: - 贴纸层（3.7 (24)，纯新增视图层）
//
// 场景（scene-mapping.md 终版）：
// - 断网/加载失败：最终失败态居中 cat-03（80pt，播一次；
//   失败持续存在时每 8 秒低频重播）——与主页墙同规。
// - 歌单为空：种子落地且 total == 0 时居中 90pt，按打开
//   回合轮换 cat-17（躺平，循环）/ cat-24（抱手机泪成滩，
//   循环）/ cat-14（蜷躺抱手机，播一次停末帧；外卖袋道具
//   文字为 Miller 破例可用，Q4 裁决）。
// - 切歌缓冲：与主页墙同规（dog-05 / cat-08 回合轮换，
//   迷你台封面角上方 58pt）。
// 全部只读既有状态，不回写任何状态机。

extension WallPrototypeViewController {

    private func stickerEnsureViews() {
        if stickerFailureView == nil {
            let failure = StickerView()
            failure.crumbScene = "wall-offline"
            failure.isHidden = true
            // 失败重试入口（3.7 (54) 工作流 L）：胶囊撤除后本
            // 贴纸是最终失败的唯一可点补救——StickerView 默认
            // 关交互，这里单独给失败贴纸开交互 + 点按手势；
            // 其余贴纸（空态/缓冲）保持不可点、不抢手势。
            failure.isUserInteractionEnabled = true
            failure.addGestureRecognizer(
                UITapGestureRecognizer(target: self, action: #selector(failureStickerTapped)))
            view.addSubview(failure)
            stickerFailureView = failure
        }
        if stickerEmptyView == nil {
            let empty = StickerView()
            empty.crumbScene = "wall-playlist-empty"
            empty.isHidden = true
            view.addSubview(empty)
            stickerEmptyView = empty
        }
        if stickerBufferView == nil {
            let buffer = StickerView()
            buffer.crumbScene = "wall-buffer"
            buffer.isHidden = true
            view.addSubview(buffer)
            stickerBufferView = buffer
        }
    }

    // MARK: 失败陪衬

    func stickerFailureStateChanged() {
        stickerEnsureViews()
        if loadFailed {
            stickerFailureView?.setSticker("cat-03", mode: .once(holdLast: true))
            stickerFailureView?.isHidden = false
            stickerLayoutOverlays()
            stickerFailureReplayTimer?.invalidate()
            stickerFailureReplayTimer = Timer.scheduledTimer(
                withTimeInterval: 8, repeats: true) { [weak self] _ in
                    guard let self, self.loadFailed,
                          self.view.window != nil else {
                        self?.stickerFailureReplayTimer?.invalidate()
                        self?.stickerFailureReplayTimer = nil
                        return
                    }
                    self.stickerFailureView?.restart()
                }
        } else {
            stickerFailureReplayTimer?.invalidate()
            stickerFailureReplayTimer = nil
            stickerFailureView?.isHidden = true
        }
    }

    // MARK: 空歌单

    func stickerLoadStarted() {
        stickerEmptyView?.isHidden = true
    }

    func stickerShowEmptyPlaylist() {
        stickerEnsureViews()
        guard let empty = stickerEmptyView else { return }
        stickerEmptyEpisode += 1
        switch stickerEmptyEpisode % 3 {
        case 1:
            empty.setSticker("cat-17", mode: .loop)
        case 2:
            empty.setSticker("cat-24", mode: .loop)
        default:
            empty.setSticker("cat-14", mode: .once(holdLast: true))
        }
        empty.isHidden = false
        stickerLayoutOverlays()
    }

    // MARK: 切歌缓冲（3.7 (25) 改触发，状态机与主页墙同构）
    //
    // - 点切歌（迷你台上下曲/点卡起播/双击起播）→ 立即出贴纸
    //   （回合轮换 dog-05/cat-08，均循环），开 5s 计时窗；窗内
    //   再点切歌 → 换回合贴纸并重置 5s；起播不提前收。
    // - 5s 到点：已非 .waiting → 淡出；仍 .waiting → 转兜底，
    //   待离开 .waiting 才收。
    // - 无计时窗时 .waiting 到来 → 兜底直显，离开即收。冲突
    //   以计时窗为准。

    func stickerNoteTrackChangeTap() {
        stickerEnsureViews()
        stickerBufferEpisode += 1
        stickerShowBufferSticker()
        stickerBufferTapDeadline = Date().addingTimeInterval(5)
        stickerBufferHideTimer?.invalidate()
        stickerBufferHideTimer = Timer.scheduledTimer(
            withTimeInterval: 5, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.stickerBufferTapDeadline = nil
            if !self.stickerBufferWaiting {
                self.stickerHideBufferSticker()
            }
        }
    }

    private func stickerShowBufferSticker() {
        guard let buffer = stickerBufferView else { return }
        let asset = stickerBufferEpisode % 2 == 1 ? "dog-05" : "cat-08"
        buffer.layer.removeAllAnimations()
        if buffer.assetName != asset || !stickerBufferVisible {
            buffer.onFinished = nil
            buffer.setSticker(asset, mode: .loop)
        }
        buffer.alpha = 1
        buffer.isHidden = false
        stickerBufferVisible = true
        stickerLayoutOverlays()
    }

    private func stickerHideBufferSticker() {
        guard let buffer = stickerBufferView, stickerBufferVisible else { return }
        stickerBufferVisible = false
        UIView.animate(withDuration: 0.3, animations: {
            buffer.alpha = 0
        }, completion: { _ in
            buffer.isHidden = true
            buffer.alpha = 1
        })
    }

    func stickerBufferStateChanged(_ state: PlaybackState) {
        stickerBufferWaiting = state == .waiting
        if state == .waiting {
            if stickerBufferTapDeadline == nil, !stickerBufferVisible,
               PlaybackEngine.shared.currentTrack != nil {
                stickerEnsureViews()
                stickerBufferEpisode += 1
                stickerShowBufferSticker()
            }
        } else if stickerBufferTapDeadline == nil {
            stickerHideBufferSticker()
        }
    }

    // MARK: 跳过闪现（3.7 (28)）

    /// 确定性不可播被自动跳过：迷你台落点 + 展开卡落点各闪现
    /// 一次无版权贴纸作提示（复用既有失败贴纸轮换与落点，
    /// 不新造 UI）。本墙不在屏上时不闪。
    @objc func stickerTrackSkippedUnplayable() {
        guard view.window != nil else { return }
        stickerFlashSkipAtMiniBar()
        if let expandedId = wallLayout.expandedInstanceId,
           let item = wallLayout.instances.firstIndex(where: {
               $0.instanceId == expandedId
           }),
           let cell = collectionView.cellForItem(
               at: IndexPath(item: item, section: 0)) as? WallPosterCell {
            cell.flashSkipSticker()
        }
    }

    /// 迷你台左上落点闪现：缓冲状态机忙时（点切歌 5s 窗 /
    /// .waiting 兜底在显）不抢视图——台面已有反馈；空闲时在
    /// 同一落点闪现 1.3s。令牌防待发隐藏误伤后续正常显示。
    private func stickerFlashSkipAtMiniBar() {
        guard !stickerBufferVisible, stickerBufferTapDeadline == nil,
              !stickerBufferWaiting else { return }
        stickerEnsureViews()
        guard let buffer = stickerBufferView else { return }
        stickerSkipFlashToken += 1
        let token = stickerSkipFlashToken
        buffer.layer.removeAllAnimations()
        buffer.onFinished = nil
        buffer.setSticker(WallPosterCell.nextFailureStickerAsset(),
                          mode: .once(holdLast: true))
        buffer.alpha = 1
        buffer.isHidden = false
        stickerLayoutOverlays()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self, weak buffer] in
            guard let self, self.stickerSkipFlashToken == token,
                  !self.stickerBufferVisible,
                  self.stickerBufferTapDeadline == nil else { return }
            buffer?.isHidden = true
        }
    }

    // MARK: 红心庆祝（展开卡）

    func stickerCelebrateLike(queueIndex: Int) {
        guard let expandedId = wallLayout.expandedInstanceId,
              let item = wallLayout.instances.firstIndex(where: {
                  $0.instanceId == expandedId && $0.queueIndex == queueIndex
              }),
              let cell = collectionView.cellForItem(
                  at: IndexPath(item: item, section: 0)) as? WallPosterCell
        else { return }
        cell.showLikeCelebration()
    }

    /// 取消收藏贴纸入口（3.7 (28)）：与 stickerCelebrateLike
    /// 同一展开卡定位，cell 内同落点冒 cat-04。
    func stickerUncelebrateLike(queueIndex: Int) {
        guard let expandedId = wallLayout.expandedInstanceId,
              let item = wallLayout.instances.firstIndex(where: {
                  $0.instanceId == expandedId && $0.queueIndex == queueIndex
              }),
              let cell = collectionView.cellForItem(
                  at: IndexPath(item: item, section: 0)) as? WallPosterCell
        else { return }
        cell.showUnlikeSticker()
    }

    // MARK: 定位

    func stickerLayoutOverlays() {
        let bounds = view.bounds
        guard bounds.width > 0 else { return }
        if let failure = stickerFailureView {
            failure.frame = CGRect(
                x: (bounds.width - 80) / 2, y: (bounds.height - 80) / 2 - 24,
                width: 80, height: 80)
        }
        if let empty = stickerEmptyView {
            empty.frame = CGRect(
                x: (bounds.width - 90) / 2, y: (bounds.height - 90) / 2 - 24,
                width: 90, height: 90)
        }
        if let buffer = stickerBufferView, let bar = miniBar {
            buffer.frame = CGRect(
                x: bar.frame.minX + 4, y: bar.frame.minY - 64,
                width: 58, height: 58)
        }
    }
}

// (84) 第 3 条：(82) 的 UIGestureRecognizerDelegate 豁免扩展已删（同主页墙）。

// MARK: - port91（任务 8）歌单三版式：现行墙／A 杂志式／B 唱片架式

extension WallPrototypeViewController: UITableViewDataSource, UITableViewDelegate {

    /// 切换器（顶部居中分段钮，样板歌单视图定版位）＋A/B
    /// 两套视图装配；现行版即既有照片墙、零改动。
    fileprivate func installPlaylistLayout91() {
        // (92) 任务 11：顶部段控撤下——版式切换移主页缝
        // （HomeSeam85View 的 layoutSwitch92），写同一持久化
        // 键 foliaPlaylistLayout91；本页出现时重读（viewWill-
        // Appear → refreshPlaylistLayoutFromDefaults92）。
        // A 杂志式：编号列表表（歌单头走 tableHeaderView）。
        let table = UITableView(frame: .zero, style: .plain)
        table.backgroundColor = .black
        table.separatorStyle = .none
        table.showsVerticalScrollIndicator = false
        // (101) 第 1 项：行高按样板列表定版 min-h 72（原 56）。
        table.rowHeight = PlaylistLayout101.listRowMinHeight
        table.dataSource = self
        table.delegate = self
        table.register(PlaylistMagazineCell91.self,
                       forCellReuseIdentifier: PlaylistMagazineCell91.reuseId)
        table.translatesAutoresizingMaskIntoConstraints = false
        table.isHidden = true
        view.addSubview(table)
        magazineTable91 = table

        // B 唱片架式：头行（标题＋计数）＋横滑大封面架层。
        let shelf = UIView()
        shelf.backgroundColor = .black
        shelf.translatesAutoresizingMaskIntoConstraints = false
        shelf.isHidden = true
        view.addSubview(shelf)
        shelfView91 = shelf
        let headTitle = UILabel()
        // (101) 第 1 项：内容头按样板定版 20 粗（原 17）。
        headTitle.font = .systemFont(ofSize: PlaylistLayout101.contentTitleFont, weight: .bold)
        headTitle.textColor = .white
        headTitle.translatesAutoresizingMaskIntoConstraints = false
        shelf.addSubview(headTitle)
        shelfHeaderTitle91 = headTitle
        let headCount = UILabel()
        // (101) 第 1 项：总数按样板定版 15（原 12.5）。
        headCount.font = .systemFont(ofSize: PlaylistLayout101.contentCountFont)
        headCount.textColor = UIColor.white.withAlphaComponent(0.5)
        headCount.translatesAutoresizingMaskIntoConstraints = false
        shelf.addSubview(headCount)
        shelfHeaderCount91 = headCount
        // (106) 样板 v9：拍立得视图无页内大头——歌单名/计
        // 数由顶行统一承载，架头两标签隐藏（布局占位保
        // 留，架层顶距不变）；文本回填照旧走 reloadAlt，
        // 隐藏不影响数据通路。
        headTitle.isHidden = true
        headCount.isHidden = true
        // (107) 第 2 项：横滑大封面架（150 巨卡、一屏两三
        // 张、下方整屏空）改纵向密排网格——小卡 3 列量级、
        // 纵向滚动看其余；卡尺寸由 updateShelfGrid107 按
        // 实际宽结算（装配期先给近似值占位）。
        let flow = UICollectionViewFlowLayout()
        flow.scrollDirection = .vertical
        flow.itemSize = CGSize(width: 112,
                               height: PlaylistLayout101.polaroidCardHeight(cardWidth: 112))
        flow.minimumLineSpacing = PlaylistLayout101.polaroidGridRowGap
        flow.minimumInteritemSpacing = PlaylistLayout101.polaroidGridColumnGap
        flow.sectionInset = UIEdgeInsets(
            top: 8, left: PlaylistLayout101.polaroidGridSideInset,
            bottom: 16, right: PlaylistLayout101.polaroidGridSideInset)
        let shelfCV = UICollectionView(frame: .zero, collectionViewLayout: flow)
        shelfCV.backgroundColor = .clear
        shelfCV.showsVerticalScrollIndicator = false
        // 末行不被胶囊台压住（与杂志表底 inset 120 同口径）。
        shelfCV.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 120, right: 0)
        shelfCV.dataSource = self
        shelfCV.delegate = self
        shelfCV.register(PlaylistShelfCell91.self,
                         forCellWithReuseIdentifier: PlaylistShelfCell91.reuseId)
        shelfCV.translatesAutoresizingMaskIntoConstraints = false
        shelf.addSubview(shelfCV)
        shelfCollection91 = shelfCV
        NSLayoutConstraint.activate([
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            shelf.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            shelf.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            shelf.topAnchor.constraint(equalTo: view.topAnchor),
            shelf.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            headTitle.leadingAnchor.constraint(equalTo: shelf.leadingAnchor, constant: 16),   // (106) 无缝全幅，起点回左边距 16
            headTitle.topAnchor.constraint(equalTo: shelf.safeAreaLayoutGuide.topAnchor, constant: 52),
            // (106) 计数改挂标题右侧成一行（原右缘位与顶行
            // 搜索/样式钮冲突；与样板顶行「名＋计数」同式）。
            headCount.leadingAnchor.constraint(equalTo: headTitle.trailingAnchor, constant: 10),
            headCount.centerYAnchor.constraint(equalTo: headTitle.centerYAnchor),
            shelfCV.leadingAnchor.constraint(equalTo: shelf.leadingAnchor),
            shelfCV.trailingAnchor.constraint(equalTo: shelf.trailingAnchor),
            shelfCV.topAnchor.constraint(equalTo: headTitle.bottomAnchor, constant: 14),
            // (107) 第 2 项：纵向滚动须吃满架层高度（旧高
            // 214 写死是下方整屏空置的来源）。
            shelfCV.bottomAnchor.constraint(equalTo: shelf.bottomAnchor),
        ])
        // (107) 第 1 项：顶 inset 与顶行高度对齐（顶行底
        // 边 42＋呼吸 8＝50，安全区由系统 adjustedInset
        // 另加），静止在顶时首行不被顶行压住、无叠印。
        table.contentInset = UIEdgeInsets(
            top: PlaylistLayout101.listContentTopInset,
            left: 0, bottom: 120, right: 0)
        applyPlaylistLayout91()
    }

    /// (107) 第 2 项：拍立得密排尺寸结算——列数按目标卡
    /// 宽 118 推（侧距/列距走 PlaylistLayout101 单源），
    /// 卡高由纸面构成公式给（封面＋纸面下沿题注）。竖屏
    /// 393 → 3 列 × 卡 112×153，视口内 ≥4 行 ≥12 张（定
    /// 版线：一屏至少 6 张）；横屏列数随宽增。尺寸未变
    /// 不重复写（viewDidLayoutSubviews 逐次调用须廉价）。
    private func updateShelfGrid107() {
        guard let shelfCV = shelfCollection91,
              let flow = shelfCV.collectionViewLayout
                as? UICollectionViewFlowLayout else { return }
        let width = shelfCV.bounds.width > 0
            ? shelfCV.bounds.width : view.bounds.width
        guard width > 0 else { return }
        let inset = PlaylistLayout101.polaroidGridSideInset
        let gap = PlaylistLayout101.polaroidGridColumnGap
        let target = PlaylistLayout101.polaroidCardTargetWidth
        // 列数按目标卡宽四舍五入推（截断取整会让 393 宽
        // 跌到 2 列、卡宽反涨回 174 巨卡）：393→3 列/112、
        // 852→6 列/126。
        let columns = max(2, Int(((width - inset * 2 + gap)
            / (target + gap)).rounded()))
        let cardW = ((width - inset * 2 - gap * CGFloat(columns - 1))
            / CGFloat(columns)).rounded(.down)
        let size = CGSize(
            width: cardW,
            height: PlaylistLayout101.polaroidCardHeight(cardWidth: cardW))
        if flow.itemSize != size {
            flow.itemSize = size
            Breadcrumbs.log("p107 shelf grid cols=\(columns)"
                + " card=\(Int(cardW))x\(Int(size.height))")
        }
    }

    /// (92) 任务 11：主页缝开关写键后，本页出现时重读对齐
    /// （同页内无其他改键入口）。
    /// (93) C3：本页缝胶囊选中态同步回刷（同值时也对齐）。
    fileprivate func refreshPlaylistLayoutFromDefaults92() {
        let mode = UserDefaults.standard.integer(forKey: "foliaPlaylistLayout91")
        if playlistSeam85?.layoutMode93 != mode {
            playlistSeam85?.layoutMode93 = mode
        }
        guard mode != playlistLayout91 else { return }
        // (95) 5：appear 旁路并轨——键值与当前模式不一致时
        // 不再走 applyPlaylistLayout91 直切（无停惯性/无重锚/
        // 无 visible 验证/无面包屑的黑屏旁路），改走与页内
        // 胶囊同一条 switchPlaylistLayout93 三步序实现，
        // 全套 p94 落行加 src=appear 字段自证来源。
        switchPlaylistLayout93(mode, src95: "appear")
    }

    /// (93) C3：歌单缝胶囊切换——写 foliaPlaylistLayout91
    /// 单一状态（主页缝 viewWillAppear 重读回显），切换走
    /// 交叉淡化：新版式视图先在旧视图之上备好数据（alt 走
    /// reloadAltPlaylist91、现行墙内容本就在位）再 0.25s
    /// 淡入、落定才隐藏旧视图——不走整墙 reloadData、不
    /// 露黑底。A/B 本体行为（定点刷新等）不动。
    fileprivate func switchPlaylistLayout93(_ mode: Int, src95: String = "seam") {
        // (110) 追加守卫：mode 3＝海报叠加态，永不写键、不
        // 进三视图互换（缝胶囊回调已拦截，此为纵深防线）。
        if mode == 3 {
            activatePoster102()
            Breadcrumbs.log("p110 layout sw=poster guard src=\(src95)")
            return
        }
        UserDefaults.standard.set(mode, forKey: "foliaPlaylistLayout91")
        Breadcrumbs.log("p93 layout sw=\(SeamGlyph93.layoutName93(mode))")
        guard mode != playlistLayout91 else { return }
        let oldMode = playlistLayout91
        // (97) 第 11 条：切换全程自证——入口落 begin（from/
        // to/src/entries），耗时由 p94EndWallSwitch 收口落
        // end（全出口共用）；排版卡退现场仍缺席，本包只补
        // 证、不宣称已修（待 (97) 真机日志定案）。
        p97LayoutT0 = CACurrentMediaTime()
        p97LayoutFrom = oldMode
        p97LayoutTo = mode
        Breadcrumbs.log("p97 layout begin from=\(oldMode) to=\(mode)"
            + " src=\(src95) entries=\(entries.count)")
        // (94) 94-5 ①：切版式入口即停机——停墙 fling/减速与
        // display link 驱动、禁 bounce 残余，并捕获当前可见
        // 锚点。(93) 日志的黑屏组合证据（identity 连变＋
        // origin 跑到负百万＋render.audit visible=0）指向：
        // 惯性未停时在旧虚拟坐标上继续滑，origin 被推出合
        // 法域——先停、再锚、验可见才淡化（见 p94 三步序）。
        let ctx94 = p94BeginWallSwitch(from: oldMode, to: mode, src95: src95)
        let oldView: UIView? = oldMode == 0 ? collectionView
            : oldMode == 1 ? magazineTable91 : shelfView91
        let newView: UIView? = mode == 0 ? collectionView
            : mode == 1 ? magazineTable91 : shelfView91
        playlistLayout91 = mode
        playlistSeam85?.layoutMode93 = mode
        // (107) 第 1 项：切版式后顶行收起态按目标重结算
        // ——进列表按表当前 offset 同步、其余视图整组复位。
        if mode == 1, let table = magazineTable91 {
            updateListBar107(table)
        } else {
            resetListBar107()
        }
        guard let oldView, let newView, oldView !== newView else {
            applyPlaylistLayout91()
            p94EndWallSwitch()
            return
        }
        // 新视图原地备数据＋首帧（不动 z 序：缝/台/歌词层
        // 的既有层级不许被版式切换打乱），旧视图全程在场
        // 承托，双向 alpha 交叉淡化后才隐藏旧视图。
        reloadAltPlaylist91()
        // (94) 94-5 ②：identity/reload/rebase 结算之后，按
        // 切换前锚点重锚 origin 并按新实例集覆盖域 clamp。
        p94ReanchorWall(ctx94)
        newView.isHidden = false
        newView.alpha = 0
        view.layoutIfNeeded()
        // (94) 94-5 ③：新版式 visible>0 验证通过才交叉淡化
        // （0.25s 维持）；为 0 先延一帧重锚重试，仍为 0 则
        // 禁止淡化、整单回滚旧版式（宁可留旧版式一帧）。
        // 验收线（94-5 定版）：切换全程 wall.render.audit 的
        // visible 不得连续 2 次为 0——重锚保证模式 0 落地即
        // 有可见砖，验证不过即不淡化、不露黑。
        let visible = p94VisibleCount94(for: mode)
        Breadcrumbs.log("p94 wall sw show visible=\(visible) src=\(src95)")
        // (98) 第 2 条：entries 为空时 visible 恒 0 是数据未到、
        // 不是版式坏——不淡化到空视图、不回滚改键：视图状态
        // 留在旧 mode（持久化键已在函数头写为用户点选），登记
        // pending 待数据到达补切。
        if visible == 0, entries.isEmpty {
            newView.isHidden = true
            newView.alpha = 1
            playlistLayout91 = oldMode
            playlistSeam85?.layoutMode93 = oldMode
            pendingLayoutMode98 = mode
            if p99LayoutPendT0 == 0 { p99LayoutPendT0 = CACurrentMediaTime() }
            Breadcrumbs.log("p98 layout pend mode=\(mode) entries=0")
            p94EndWallSwitch()
            return
        }
        if visible == 0, !entries.isEmpty {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.p94ReanchorWall(ctx94)
                self.view.layoutIfNeeded()
                let retry = self.p94VisibleCount94(for: mode)
                Breadcrumbs.log("p94 wall sw show visible=\(retry) retry=1 src=\(src95)")
                if retry > 0 {
                    self.p94CrossfadeWallSwitch(oldView: oldView, newView: newView)
                } else {
                    newView.isHidden = true
                    newView.alpha = 1
                    self.playlistLayout91 = oldMode
                    self.playlistSeam85?.layoutMode93 = oldMode
                    // (98) 第 2 条：回滚只回滚视图，不许改写持久化
                    // 键（键保留用户点选）；改登记 pending，数据/
                    // 布局就绪后由落点补切到用户选的 mode。
                    self.pendingLayoutMode98 = mode
                    if self.p99LayoutPendT0 == 0 { self.p99LayoutPendT0 = CACurrentMediaTime() }
                    Breadcrumbs.log("p98 layout pend mode=\(mode) entries=\(self.entries.count)")
                    self.p94EndWallSwitch()
                    Breadcrumbs.log("p94 wall sw abort mode=\(mode) back=\(oldMode) src=\(src95)")
                }
            }
            return
        }
        p94CrossfadeWallSwitch(oldView: oldView, newView: newView)
    }

    // MARK: - (94) 94-5 排版切换三步序（停机→重锚→验可见才淡化）

    /// 94-6 舞台旋转侧共用的停机口（静态入口）：同值
    /// setContentOffset(animated:false) 即取消 UIScrollView 的
    /// 减速与 bounce 回弹动画（系统既定语义）；94-5 墙本体与
    /// 94-6 旋转冻结都只许走这一口，不许另写一份。
    static func p94StopScrollMomentum(_ scrollView: UIScrollView) {
        scrollView.setContentOffset(scrollView.contentOffset, animated: false)
    }

    /// 一次版式切换的上下文：切换前锚点（实例 id＋世界中心）
    /// 与切换前 worldOrigin（重锚面包屑的 before 值）。
    private struct P94WallSwitch {
        let from: Int
        let to: Int
        let anchorId: String?
        let anchorCenter: CGPoint?
        let before: CGPoint
        // (95) 5：切换来源（seam＝页内胶囊／appear＝主页缝写键
        // 后本页出现重读），全套 p94 落行带 src 字段。
        let src95: String
    }

    /// 94-5 ①停机＋锚点捕获：三版式滚动面全停、定位/缝补间
    /// 两条 CADisplayLink 取消、bounce 暂关（结束复原）。
    private func p94BeginWallSwitch(from: Int, to: Int, src95: String = "seam") -> P94WallSwitch {
        let start = CACurrentMediaTime()
        let vel = collectionView.panGestureRecognizer.velocity(in: view)
        let speed = Int(hypot(vel.x, vel.y).rounded())
        let fling = collectionView.isDecelerating ? 1 : 0
        Breadcrumbs.log("p94 wall sw begin mode=\(from)->\(to) vel=\(speed) fling=\(fling) src=\(src95)")
        p94WallSwitchInFlight = true
        var scrolls: [UIScrollView] = [collectionView]
        if let table = magazineTable91 { scrolls.append(table) }
        if let shelf = shelfCollection91 { scrolls.append(shelf) }
        for sv in scrolls { Self.p94StopScrollMomentum(sv) }
        locateLink?.invalidate()
        locateLink = nil
        locateCompletion = nil
        seamTween85?.invalidate()
        seamTween85 = nil
        p94SavedBounces = scrolls.map { ($0, $0.bounces) }
        for (sv, _) in p94SavedBounces { sv.bounces = false }
        let dt = Int((CACurrentMediaTime() - start) * 1000)
        Breadcrumbs.log("p94 wall sw stop dt=\(dt) src=\(src95)")
        // 锚点：视口中心世界点命中的实例；无命中取中心距最近者。
        var anchorId: String?
        var anchorCenter: CGPoint?
        if wallLayout.cameraScale > 0, !wallLayout.instances.isEmpty {
            let scale = Double(wallLayout.cameraScale)
            let cx = Double(wallLayout.worldOrigin.x)
                + Double(collectionView.bounds.width) / scale / 2
            let cy = Double(wallLayout.worldOrigin.y)
                + Double(collectionView.bounds.height) / scale / 2
            var bestDist = Double.greatestFiniteMagnitude
            for inst in wallLayout.instances {
                let r = inst.rect
                let icx = r.x + r.width / 2
                let icy = r.y + r.height / 2
                if cx >= r.x, cx <= r.x + r.width,
                   cy >= r.y, cy <= r.y + r.height {
                    anchorId = inst.instanceId
                    anchorCenter = CGPoint(x: icx, y: icy)
                    break
                }
                let d = hypot(icx - cx, icy - cy)
                if d < bestDist {
                    bestDist = d
                    anchorId = inst.instanceId
                    anchorCenter = CGPoint(x: icx, y: icy)
                }
            }
        }
        return P94WallSwitch(from: from, to: to, anchorId: anchorId,
                             anchorCenter: anchorCenter,
                             before: wallLayout.worldOrigin,
                             src95: src95)
    }

    /// 94-5 ②重锚：先与滚动回调同路结算 identity/reload
    /// （身份变才 reloadData），再把 worldOrigin 移到「锚点
    /// 实例中心＝视口中心」，最后按实例集覆盖矩形 clamp——
    /// 视口中心不许落在覆盖域外，保证落地即有可见砖。仅
    /// 模式 0 墙本体有世界相机；A/B 无此步（可见性由 ③ 把关）。
    private func p94ReanchorWall(_ ctx: P94WallSwitch) {
        guard ctx.to == 0 else { return }
        // (97) 第 11 条：数据落地时隐藏墙跳过 reloadData 的
        // 待办在此补刷（refreshInstances 已在种子落点跑过、
        // identity 未变时原条件会漏掉这次补刷）。
        if wallLayout.refreshInstances() || wallReloadPending97 {
            collectionView.reloadData()
            wallReloadPending97 = false
        }
        guard let anchorCenter = ctx.anchorCenter,
              wallLayout.cameraScale > 0,
              !wallLayout.instances.isEmpty else {
            Breadcrumbs.log("p94 wall reanchor anchor=\(ctx.anchorId ?? "-")"
                + " before=\(Int(ctx.before.x)),\(Int(ctx.before.y))"
                + " after=\(Int(wallLayout.worldOrigin.x)),\(Int(wallLayout.worldOrigin.y)) clamped=0"
                + " src=\(ctx.src95)")
            return
        }
        let scale = Double(wallLayout.cameraScale)
        let vw = Double(collectionView.bounds.width) / scale
        let vh = Double(collectionView.bounds.height) / scale
        var covMinX = Double.greatestFiniteMagnitude
        var covMinY = Double.greatestFiniteMagnitude
        var covMaxX = -Double.greatestFiniteMagnitude
        var covMaxY = -Double.greatestFiniteMagnitude
        for inst in wallLayout.instances {
            covMinX = min(covMinX, inst.rect.x)
            covMinY = min(covMinY, inst.rect.y)
            covMaxX = max(covMaxX, inst.rect.x + inst.rect.width)
            covMaxY = max(covMaxY, inst.rect.y + inst.rect.height)
        }
        var targetCX = Double(anchorCenter.x)
        var targetCY = Double(anchorCenter.y)
        var clamped = 0
        let clX = min(max(targetCX, covMinX), covMaxX)
        let clY = min(max(targetCY, covMinY), covMaxY)
        if clX != targetCX || clY != targetCY {
            clamped = 1
            targetCX = clX
            targetCY = clY
        }
        wallLayout.worldOrigin = CGPoint(x: targetCX - vw / 2,
                                         y: targetCY - vh / 2)
        wallLayout.invalidateLayout()
        Breadcrumbs.log("p94 wall reanchor anchor=\(ctx.anchorId ?? "-")"
            + " before=\(Int(ctx.before.x)),\(Int(ctx.before.y))"
            + " after=\(Int(wallLayout.worldOrigin.x)),\(Int(wallLayout.worldOrigin.y)) clamped=\(clamped)"
            + " src=\(ctx.src95)")
    }

    /// 94-5 ③的可见计数：按目标版式取各自的可见 cell 数。
    private func p94VisibleCount94(for mode: Int) -> Int {
        switch mode {
        case 0: return collectionView.visibleCells.count
        case 1: return magazineTable91?.visibleCells.count ?? 0
        default: return shelfCollection91?.visibleCells.count ?? 0
        }
    }

    /// 交叉淡化本体（0.25s、双向 alpha、旧视图落定才隐藏，
    /// 与 (93) C3 同式）；完成复原 bounce 与在途标志。
    private func p94CrossfadeWallSwitch(oldView: UIView, newView: UIView) {
        UIView.animate(withDuration: 0.25, delay: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            newView.alpha = 1
            oldView.alpha = 0
        } completion: { [weak self] _ in
            oldView.isHidden = true
            oldView.alpha = 1
            newView.alpha = 1
            self?.p94EndWallSwitch()
        }
    }

    /// (99) 第 2 条：版式提交原子结算——三滚动面停机（防补
    /// 切瞬间残余惯性把旧坐标带进新版式）＋墙坐标系锚点与
    /// origin 一次对齐（WallLayout.settleAnchor99：drift 归
    /// 零、待办 rebase 清零、属性帧按现原点重建），提交与
    /// 结算同帧完成，不留「视图已换、坐标未对」的中间态。
    /// (98) 真机 redo 后黑屏的前置条件正是补切只换了视图、
    /// 坐标系基准未随提交对齐。
    private func p99SettleLayoutCommit(_ src: String) {
        var scrolls: [UIScrollView] = [collectionView]
        if let table = magazineTable91 { scrolls.append(table) }
        if let shelf = shelfCollection91 { scrolls.append(shelf) }
        for sv in scrolls { Self.p94StopScrollMomentum(sv) }
        wallLayout.settleAnchor99()
        Breadcrumbs.log("p99 lay settle src=\(src) mode=\(playlistLayout91)"
            + " org=\(Int(wallLayout.worldOrigin.x)),\(Int(wallLayout.worldOrigin.y))")
        // (106) 版式提交同帧结算缝门控＋顶行/样式钮态：
        // 网格开缝、其余关缝，顶行左文字随之显隐。
        syncPosterChrome102()
        refreshStyleChrome106()
    }

    private func p94EndWallSwitch() {
        // (99) 第 2 条：切换收口同帧做坐标系原子结算（见
        // p99SettleLayoutCommit），再走既有 bounce 复原序。
        p99SettleLayoutCommit("switch")
        for (sv, bounces) in p94SavedBounces { sv.bounces = bounces }
        p94SavedBounces = []
        p94WallSwitchInFlight = false
        // (97) 第 11 条：切换收口耗时（begin 在 switch 入口）。
        if p97LayoutT0 > 0 {
            let ms = Int((CACurrentMediaTime() - p97LayoutT0) * 1000)
            Breadcrumbs.log("p97 layout end from=\(p97LayoutFrom) to=\(p97LayoutTo)"
                + " mode=\(playlistLayout91) ms=\(ms)")
            p97LayoutT0 = 0
        }
    }

    fileprivate func applyPlaylistLayout91() {
        // (97) 第 11 条：装配/互换全程计时自证（出口在函数尾
        // p95 bypass 行后落 p97 layout apply 同行带 ms）。
        let p97ApplyT0 = CACurrentMediaTime()
        let mode = playlistLayout91
        // (95) 5：互换顺序改「先装载→验证→再互换」——旧序
        // 先揭目标视图（mode 1 为纯黑底 table）再 reload，
        // 数据未就位时整屏黑底直显。现先在目标仍隐藏时
        // reloadAltPlaylist91 装载，再以 alpha=0 临时解隐
        // 目标视图强制布局、数可见 cell 自证；验证不过且
        // 有数据时不揭目标（保持隐藏、alpha 复原），不许
        // 把黑底空表亮给用户。装配期（entries 为空）照常
        // 互换，与既有初始态一致。
        reloadAltPlaylist91()
        let targetView: UIView? = mode == 0 ? collectionView
            : mode == 1 ? magazineTable91 : shelfView91
        var vis = 0
        if let targetView {
            let savedAlpha = targetView.alpha
            targetView.isHidden = false
            targetView.alpha = 0
            view.layoutIfNeeded()
            vis = p94VisibleCount94(for: mode)
            if vis == 0, !entries.isEmpty {
                view.layoutIfNeeded()
                vis = p94VisibleCount94(for: mode)
            }
            if vis == 0, !entries.isEmpty {
                // (96) B-1：同步两次计数均为 0——先不判死刑：
                // 布局刚落地时 cell 尚未完成首次排布是已知抖动，
                // 主线程下一轮 runloop 再跑一次装载＋计数（整函
                // 数重验），只重试一次；仍为 0 才按现行守卫隐藏
                // 并 return，不把黑底空表亮给用户。本轮先按旧守
                // 卫原样复原（alpha 复原＋目标隐藏），重验由重入
                // 的本函数全权接管，不留 alpha=0 的悬空态。
                if !p96LayoutRetryUsed91 {
                    p96LayoutRetryUsed91 = true
                    p96GuardDeferred91 = true
                    Breadcrumbs.log("p95 wall bypass mode=\(mode) vis=\(vis) entries=\(entries.count) retry=1")
                    targetView.alpha = savedAlpha
                    targetView.isHidden = true
                    DispatchQueue.main.async { [weak self] in
                        self?.applyPlaylistLayout91()
                    }
                    if let seam = playlistSeam85 { view.bringSubviewToFront(seam) }
                    if let toolbar = playlistSeamToolbar { view.bringSubviewToFront(toolbar) }
                    syncPlaylistSeamHighlightToMountedView91()
                    return
                }
                targetView.alpha = savedAlpha
                targetView.isHidden = true
                p96GuardDeferred91 = true
                Breadcrumbs.log("p95 wall bypass mode=\(mode) vis=\(vis) entries=\(entries.count)")
                if let seam = playlistSeam85 { view.bringSubviewToFront(seam) }
                if let toolbar = playlistSeamToolbar { view.bringSubviewToFront(toolbar) }
                p96LayoutRetryUsed91 = false
                syncPlaylistSeamHighlightToMountedView91()
                return
            }
            targetView.alpha = savedAlpha
        }
        Breadcrumbs.log("p95 wall bypass mode=\(mode) vis=\(vis) entries=\(entries.count)")
        // (97) 第 11 条：apply 耗时收口（与 p95 行对读）。
        Breadcrumbs.log("p97 layout apply mode=\(mode) vis=\(vis)"
            + " entries=\(entries.count)"
            + " ms=\(Int((CACurrentMediaTime() - p97ApplyT0) * 1000))")
        // (98) 第 2 条：entries 为空时不做 isHidden 互换（互换只会
        // 亮出空布局）；目标 mode 与当前挂载 mode 不同则登记
        // pending，保持现视图不动，数据到达由落点补切。
        if entries.isEmpty {
            let mounted98 = !collectionView.isHidden ? 0
                : (magazineTable91?.isHidden == false ? 1
                : (shelfView91?.isHidden == false ? 2 : mode))
            if mode != mounted98 {
                pendingLayoutMode98 = mode
                if p99LayoutPendT0 == 0 { p99LayoutPendT0 = CACurrentMediaTime() }
                Breadcrumbs.log("p98 layout pend mode=\(mode) entries=0")
            }
            if let seam = playlistSeam85 { view.bringSubviewToFront(seam) }
            if let toolbar = playlistSeamToolbar { view.bringSubviewToFront(toolbar) }
            p96LayoutRetryUsed91 = false
            syncPlaylistSeamHighlightToMountedView91()
            return
        }
        // (110) C2：视图互换改 iOS 系统弹簧交叉淡入——旧
        // isHidden 同帧硬切退役（Miller (108)：「切换动画
        // 不流畅」）。目标视图自 alpha 0 弹簧淡入、旧视图
        // 同曲线淡出后才隐藏并复原 alpha（挂载判定
        // syncPlaylistSeamHighlight 按 alpha>0 读，动画收口
        // 再结算一次）；时长 0.45/damping 0.92 对系统
        // present/dismiss 弹簧口径，内容布局在验证段已强
        // 制落地（layoutIfNeeded），淡入期间无布局跳变。
        let swapViews110: [(UIView?, Int)] = [
            (collectionView, 0), (magazineTable91, 1), (shelfView91, 2)]
        let swapTarget110 = swapViews110.first { $0.1 == mode }?.0
        for (v, m) in swapViews110 {
            guard let v else { continue }
            if m == mode {
                v.isHidden = false
                v.alpha = 0
            }
        }
        UIView.animate(withDuration: 0.45, delay: 0,
                       usingSpringWithDamping: 0.92,
                       initialSpringVelocity: 0,
                       options: [.allowUserInteraction,
                                 .beginFromCurrentState]) {
            swapTarget110?.alpha = 1
            for (v, m) in swapViews110 where m != mode { v?.alpha = 0 }
        } completion: { [weak self] _ in
            for (v, m) in swapViews110 where m != mode {
                v?.isHidden = true
                v?.alpha = 1
            }
            swapTarget110?.alpha = 1
            self?.syncPlaylistSeamHighlightToMountedView91()
            // (110) 追加：切换收口强制重断言台形态（14:47）。
            self?.reassertDeckAfterViewSwitch110("layout-\(mode)")
        }
        Breadcrumbs.log("p110 view switch mode=\(mode) spring=0.45/0.92")
        // (99) 第 2 条：互换提交同帧坐标系原子结算（见
        // p99SettleLayoutCommit）。
        p99SettleLayoutCommit("apply")
        // 左侧缝（书脊导航）提至 A/B 视图之上，A/B 内容
        // leading 64 即为避缝留白。（(92) 任务 11：顶部段控
        // 已撤，不再有切换钮提序与段控态回刷。）
        if let seam = playlistSeam85 { view.bringSubviewToFront(seam) }
        if let toolbar = playlistSeamToolbar { view.bringSubviewToFront(toolbar) }
        p96GuardDeferred91 = false
        p96LayoutRetryUsed91 = false
        syncPlaylistSeamHighlightToMountedView91()
    }

    /// (96) B-3：缝胶囊高亮单一出处——高亮只认实际挂上的视图，
    /// 不认请求中的 playlistLayout91。判定用「未隐藏且 alpha>0」
    ///（验证期 alpha=0 的临时解隐不算挂上；交叉淡化中的半透明
    /// 态不经本函数判定）；无一视图在位时不改高亮、不撒谎，等
    /// 数据到达重验后再由本函数回写。写 layoutMode93 只经其
    /// didSet 重刷胶囊（notify:false），不回写持久化键、不触发
    /// onLayoutMode93 回调、不改 playlistLayout91——守卫只是暂
    /// 缓互换，不是废弃用户选的版式。
    private func syncPlaylistSeamHighlightToMountedView91() {
        let mounted: Int?
        // (110) 追加：海报在位时胶囊高亮第 4 段（海报是叠加
        // 态、三视图皆隐藏，旧判定落 nil 段高亮停在旧段）。
        if posterActive102, let poster = posterView102,
           !poster.isHidden, poster.alpha > 0 {
            mounted = 3
        } else if !collectionView.isHidden, collectionView.alpha > 0 {
            mounted = 0
        } else if magazineTable91?.isHidden == false, (magazineTable91?.alpha ?? 0) > 0 {
            mounted = 1
        } else if shelfView91?.isHidden == false, (shelfView91?.alpha ?? 0) > 0 {
            mounted = 2
        } else {
            mounted = nil
        }
        guard let mounted, let seam = playlistSeam85,
              seam.layoutMode93 != mounted else { return }
        seam.layoutMode93 = mounted
        Breadcrumbs.log("p96 seam mounted=\(mounted) req=\(playlistLayout91) entries=\(entries.count)")
    }

    fileprivate func reloadAltPlaylist91() {
        if playlistLayout91 == 1, let table = magazineTable91 {
            table.tableHeaderView = makeMagazineHeader91()
            table.reloadData()
        }
        if playlistLayout91 == 2 {
            shelfHeaderTitle91?.text = playlistTitle ?? "歌单"
            shelfHeaderCount91?.text = "\(entries.count) 首"
            shelfCollection91?.reloadData()
        }
        // (92) 任务 7：全量重刷后同步定点刷新基线，后续播放
        // 态变化只走 refreshAltPlaybackState92 定点路。
        altCurrentId92 = PlaybackEngine.shared.currentTrack?.id
        altHeaderSignature92 = "\(playlistTitle ?? "")|\(entries.count)"
    }

    /// (92) 任务 7：A/B 在播态定点刷新——只对新旧在播行/格
    /// reloadRows/reloadItems，歌单头仅在标题/计数签名真变
    /// 化时重建；一次点播零全量重刷（审计 Q9 的闪黑根因即
    /// 旧路每次点播 ≥2 次全量 reloadData＋重建黑底歌单头）。
    /// 结构变化（种子落地/分页拼接/版式切换）仍走 reloadAlt-
    /// Playlist91，不经此路；现行版式（mode 0）不经此路。
    fileprivate func refreshAltPlaybackState92() {
        guard playlistLayout91 != 0 else { return }
        let newId = PlaybackEngine.shared.currentTrack?.id
        let oldId = altCurrentId92
        altCurrentId92 = newId
        guard oldId != newId else { return }
        var touched = 0
        let signature = "\(playlistTitle ?? "")|\(entries.count)"
        if playlistLayout91 == 1, let table = magazineTable91 {
            var rows: [IndexPath] = []
            for id in [oldId, newId] {
                guard let id,
                      let row = entries.firstIndex(where: { $0.id == id })
                else { continue }
                rows.append(IndexPath(row: row, section: 0))
            }
            if !rows.isEmpty {
                table.reloadRows(at: rows, with: .none)
                touched = rows.count
            }
            if signature != altHeaderSignature92 {
                altHeaderSignature92 = signature
                table.tableHeaderView = makeMagazineHeader91()
            }
        }
        if playlistLayout91 == 2, let shelf = shelfCollection91 {
            var items: [IndexPath] = []
            for id in [oldId, newId] {
                guard let id,
                      let row = entries.firstIndex(where: { $0.id == id })
                else { continue }
                items.append(IndexPath(item: row, section: 0))
            }
            if !items.isEmpty {
                shelf.reloadItems(at: items)
                touched = items.count
            }
            if signature != altHeaderSignature92 {
                altHeaderSignature92 = signature
                shelfHeaderTitle91?.text = playlistTitle ?? "歌单"
                shelfHeaderCount91?.text = "\(entries.count) 首"
            }
        }
        Breadcrumbs.log("p92 alt refresh=targeted n=\(touched)")
    }

    /// A 杂志式歌单头：(106) 样板 v9 定版下列表视图无大
    /// 标题头——歌单名/计数由顶行统一承载（与样板 .list
    /// 只有顶行、无页内大头同式），原 26pt 大标题＋计数
    /// 行＋发丝线整组退役，只留 18 高垫片（表 contentInset
    /// .top 46 ＋ 18 ＝ 64，与样板列表顶距一致）。签名变
    /// 化时的重建（refreshAltPlaybackState92）走同一口，
    /// 重建垫片无副作用。
    private func makeMagazineHeader91() -> UIView {
        let width = max(view.bounds.width, 320)
        let header = UIView(frame: CGRect(x: 0, y: 0, width: width, height: 18))
        header.backgroundColor = .black
        return header
    }

    // MARK: A 杂志式表数据源

    func tableView(_ tableView: UITableView,
                   numberOfRowsInSection section: Int) -> Int {
        entries.count
    }

    func tableView(_ tableView: UITableView,
                   cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(
            withIdentifier: PlaylistMagazineCell91.reuseId,
            for: indexPath) as! PlaylistMagazineCell91
        let entry = entries[indexPath.row]
        cell.configure91(entry: entry, index: indexPath.row,
                         isCurrent: PlaybackEngine.shared.currentTrack?.id == entry.id)
        return cell
    }

    func tableView(_ tableView: UITableView,
                   didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        startQueueAt(queueIndex: indexPath.row)
    }
}

/// port91（任务 8/9）：A 杂志式行——编号＋44 封面＋标题/
/// 歌手＋爱心（18 圆片/11 心）＋➕；在播行左 3pt 琥珀条＋
/// 标题 semibold。爱心与墙砖同一 LikesStore 源。
final class PlaylistMagazineCell91: UITableViewCell {

    static let reuseId = "PlaylistMagazineCell91"

    private let accentBar = UIView()
    private let numberLabel = UILabel()
    private let coverView = UIImageView()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let heartDisc91 = UIView()
    private let heartButton91 = UIButton(type: .custom)
    private let diaryButton91 = DiaryAddButton90.make()
    private var coverTask: Task<Void, Never>?
    private var entryId91: String?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        accentBar.backgroundColor = ThemeSystem62.currentAccent
        accentBar.isHidden = true
        contentView.addSubview(accentBar)
        numberLabel.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .regular)
        numberLabel.textColor = UIColor.white.withAlphaComponent(0.35)
        numberLabel.textAlignment = .right
        contentView.addSubview(numberLabel)
        coverView.contentMode = .scaleAspectFill
        coverView.clipsToBounds = true
        // (101) 第 1 项：列表缩略图圆角按样板定版 10（原 6）。
        coverView.layer.cornerRadius = PlaylistLayout101.listThumbCorner
        coverView.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        contentView.addSubview(coverView)
        // (101) 第 1 项：行名/歌手按样板定版 16 / 13.5。
        titleLabel.font = .systemFont(ofSize: 16)
        titleLabel.textColor = UIColor.white.withAlphaComponent(0.92)
        titleLabel.lineBreakMode = .byTruncatingTail
        contentView.addSubview(titleLabel)
        artistLabel.font = .systemFont(ofSize: 13.5)
        artistLabel.textColor = UIColor.white.withAlphaComponent(0.5)
        artistLabel.lineBreakMode = .byTruncatingTail
        contentView.addSubview(artistLabel)
        heartDisc91.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        heartDisc91.layer.cornerRadius = 9
        heartDisc91.layer.borderWidth = 0.5
        heartDisc91.layer.borderColor = UIColor.white.withAlphaComponent(0.16).cgColor
        heartDisc91.isUserInteractionEnabled = false
        contentView.addSubview(heartDisc91)
        heartButton91.addTarget(self, action: #selector(heartTapped91), for: .touchUpInside)
        contentView.addSubview(heartButton91)
        diaryButton91.addTarget(self, action: #selector(diaryTapped91), for: .touchUpInside)
        contentView.addSubview(diaryButton91)
        NotificationCenter.default.addObserver(
            self, selector: #selector(likesChanged91),
            name: .foliaLikesChanged91, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(diaryChanged91),
            name: .foliaDiary90Changed, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = contentView.bounds.width, h = contentView.bounds.height
        accentBar.frame = CGRect(x: 0, y: 14, width: 3, height: h - 28)
        // (106) 列表视图无缝、全幅：整行左移 104 回全幅排
        // 版（编号 16 / 封面 52 / 文字 118），行内相对间距
        // 与 (95)/(101) 定版不变。
        numberLabel.frame = CGRect(x: 16, y: 0, width: 26, height: h)
        // (101) 第 1 项：缩略图按样板定版 54（原 44）。
        let thumb = PlaylistLayout101.listThumbSize
        coverView.frame = CGRect(x: 52, y: (h - thumb) / 2, width: thumb, height: thumb)
        // (101) 第 1 项：爱心/加号钮命中按样板定版 40（视
        // 觉盘 18 居中于命中框内）。
        diaryButton91.frame = CGRect(x: w - 52, y: (h - 40) / 2, width: 40, height: 40)
        heartButton91.frame = CGRect(x: w - 100, y: (h - 40) / 2, width: 40, height: 40)
        heartDisc91.frame = heartButton91.frame.insetBy(dx: 11, dy: 11)
        let textX: CGFloat = 118
        titleLabel.frame = CGRect(x: textX, y: h / 2 - 20,
                                  width: w - textX - 112, height: 20)
        artistLabel.frame = CGRect(x: textX, y: h / 2 + 3,
                                   width: w - textX - 112, height: 17)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        FxLinkage91.shared.unregisterTile(cover: coverView)
        coverTask?.cancel()
        coverView.image = nil
        entryId91 = nil
    }

    func configure91(entry: WallPrototypeViewController.Entry,
                     index: Int, isCurrent: Bool) {
        entryId91 = entry.id
        numberLabel.text = String(format: "%02d", index + 1)
        titleLabel.text = entry.title
        titleLabel.font = .systemFont(ofSize: 14,
                                      weight: isCurrent ? .semibold : .regular)
        artistLabel.text = entry.subtitle
        accentBar.isHidden = !isCurrent
        DiaryAddButton90.refresh(diaryButton91, songId: entry.id)
        refreshHeart91()
        FxLinkage91.shared.registerTile(cover: coverView, container: contentView, surface: "alt")
        coverTask?.cancel()
        coverView.image = nil
        guard let raw = entry.picUrl else { return }
        let loader = NativeCoverLoader.shared
        let proxy = loader.proxiedURLString(raw, tier: 256)
        if let key = proxy, let cached = loader.cachedImage(for: key) {
            coverView.image = cached
            return
        }
        if let cached = loader.cachedImageAnyTier(raw: raw, excludingTier: 256) {
            coverView.image = cached
            return
        }
        let id = entry.id
        coverTask = Task { [weak self] in
            let image = await loader.image(for: proxy ?? raw, tier: 256)
            guard let self, self.entryId91 == id, let image else { return }
            self.coverView.image = image
        }
    }

    private func refreshHeart91() {
        let liked = entryId91.map { LikesStore.shared.isLiked($0) } ?? false
        heartButton91.setImage(
            DeckGlyph82.image(liked ? .heartFill : .heart, pointSize: 11),
            for: .normal)
        heartButton91.tintColor = liked
            ? UIColor(red: 1, green: 0x59 / 255, blue: 0x73 / 255, alpha: 1) : .white
    }

    @objc private func likesChanged91(_ note: Notification) {
        guard let id = note.userInfo?["trackId"] as? String,
              id == entryId91 else { return }
        refreshHeart91()
    }

    @objc private func diaryChanged91() {
        DiaryAddButton90.refresh(diaryButton91, songId: entryId91)
    }

    @objc private func heartTapped91() {
        guard let id = entryId91 else { return }
        let newState = LikesStore.shared.toggle(id)
        refreshHeart91()
        heartButton91.transform = CGAffineTransform(scaleX: 0.3, y: 0.3)
        UIView.animate(withDuration: 0.45, delay: 0,
                       usingSpringWithDamping: 0.45, initialSpringVelocity: 1.4) {
            self.heartButton91.transform = .identity
        }
        Breadcrumbs.log("p91 heart on=\(newState ? 1 : 0)")
        Task {
            do {
                _ = try await NativeDataClient.shared.setLike(trackId: id, like: newState)
                // (92) 任务 6：点亮且云端同步成功才触发宠物
                // 反应（取消喜欢/回滚不触发）；格子已复用给
                // 别曲时只发全局宠物反应、不在本格误炸烟花。
                if newState {
                    await MainActor.run {
                        FxLinkage91.shared.petHeartReaction92()
                        if self.entryId91 == id,
                           let host = self.heartButton91.superview {
                            PawFirework81.burst(
                                in: host, at: self.heartButton91.center)
                        }
                        Breadcrumbs.log("p92 heart react=1")
                    }
                }
            } catch {
                LikesStore.shared.toggle(id)
                Breadcrumbs.log("p92 heart react=0")
            }
        }
    }

    @objc private func diaryTapped91() {
        guard let id = entryId91 else { return }
        DiaryStore90.toggle(DiarySong90(
            id: id, title: titleLabel.text ?? "",
            artist: artistLabel.text ?? "", artwork: nil))
        DiaryAddButton90.refresh(diaryButton91, songId: id)
    }
}

/// port91（任务 8/9）：B 唱片架格——封面＋标题/歌手
/// ＋爱心（18 圆片/11 心，封面右下）＋➕（封面右上）；在播
/// 态封面琥珀描边＋左上在播角标。
/// (107) 第 2 项：格面改拍立得纸面定版（(101) 口径此前
/// 只有常量、未落格面）——纸面 #f4f1ea/圆角 6、封面内
/// 距 8/圆角 3、题注（名/歌手深色字）落在纸面下沿内、
/// 奇偶倾斜 ∓1.1°；几何全尺寸相对（密排小卡 112 量级
/// 与旧 150 档共用同一套帧公式）。
final class PlaylistShelfCell91: UICollectionViewCell {

    static let reuseId = "PlaylistShelfCell91"

    private let paperView = UIView()
    private let coverView = UIImageView()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    static var heartPosLogged98 = false
    private let heartDisc91 = UIView()
    private let heartButton91 = UIButton(type: .custom)
    private let diaryButton91 = DiaryAddButton90.make()
    private let playingBadge91 = UIImageView()
    private var coverTask: Task<Void, Never>?
    private var entryId91: String?
    private var entryArtwork91: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        // (107) 第 2 项：纸面垫底（#f4f1ea、圆角 6）。
        paperView.backgroundColor = PlaylistLayout101.polaroidPaper
        paperView.layer.cornerRadius = PlaylistLayout101.polaroidCorner
        paperView.clipsToBounds = true
        contentView.addSubview(paperView)
        coverView.contentMode = .scaleAspectFill
        coverView.clipsToBounds = true
        // (107) 第 2 项：封面圆角改拍立得定版 3（原借网格
        // 18 与纸面口径不符）。
        coverView.layer.cornerRadius = PlaylistLayout101.polaroidCoverCorner
        coverView.layer.borderColor = ThemeSystem62.currentAccent.cgColor
        coverView.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        contentView.addSubview(coverView)
        playingBadge91.image = UIImage(systemName: "speaker.wave.2.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
        playingBadge91.tintColor = .white
        playingBadge91.contentMode = .center
        playingBadge91.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        playingBadge91.layer.cornerRadius = 9
        playingBadge91.clipsToBounds = true
        playingBadge91.isHidden = true
        contentView.addSubview(playingBadge91)
        heartDisc91.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        heartDisc91.layer.cornerRadius = 9
        heartDisc91.layer.borderWidth = 0.5
        heartDisc91.layer.borderColor = UIColor.white.withAlphaComponent(0.16).cgColor
        heartDisc91.isUserInteractionEnabled = false
        contentView.addSubview(heartDisc91)
        heartButton91.addTarget(self, action: #selector(heartTapped91), for: .touchUpInside)
        contentView.addSubview(heartButton91)
        diaryButton91.addTarget(self, action: #selector(diaryTapped91), for: .touchUpInside)
        contentView.addSubview(diaryButton91)
        // (107) 第 2 项：题注落在纸面下沿——深色字、居中
        // （纸面题注口径），字号随小卡收紧（原卡外白字
        // 15/13 是黑底网格口径、与纸面不符）。
        titleLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
        titleLabel.textColor = UIColor(white: 0.16, alpha: 1)
        titleLabel.textAlignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        contentView.addSubview(titleLabel)
        artistLabel.font = .systemFont(ofSize: 11)
        artistLabel.textColor = UIColor(white: 0.16, alpha: 0.55)
        artistLabel.textAlignment = .center
        artistLabel.lineBreakMode = .byTruncatingTail
        contentView.addSubview(artistLabel)
        NotificationCenter.default.addObserver(
            self, selector: #selector(likesChanged91),
            name: .foliaLikesChanged91, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(diaryChanged91),
            name: .foliaDiary90Changed, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // (107) 第 2 项：全尺寸相对帧（纸面满格、封面内距
        // 8、角标/爱心/➕按封面四角内缩 6/6/4、题注在封
        // 面下纸面内）——旧 150 写死帧随巨卡一并退役。
        let w = contentView.bounds.width
        let pad = PlaylistLayout101.polaroidInset
        paperView.frame = contentView.bounds
        let cover = CGRect(x: pad, y: pad,
                           width: w - pad * 2, height: w - pad * 2)
        coverView.frame = cover
        playingBadge91.frame = CGRect(x: cover.minX + 6, y: cover.minY + 6,
                                      width: 18, height: 18)
        diaryButton91.frame = CGRect(x: cover.maxX - 24 - 4, y: cover.minY + 4,
                                     width: 24, height: 24)
        // (97) 第 7 条：爱心右下角（封面内缩 6）。
        heartDisc91.frame = CGRect(x: cover.maxX - 18 - 6, y: cover.maxY - 18 - 6,
                                   width: 18, height: 18)
        heartButton91.frame = heartDisc91.frame
        if !Self.heartPosLogged98 {
            Self.heartPosLogged98 = true
            Breadcrumbs.log("p98 heart pos host=shelf r=\(Int(cover.maxX - heartDisc91.frame.maxX)) b=\(Int(cover.maxY - heartDisc91.frame.maxY))")
        }
        let captionY = cover.maxY + PlaylistLayout101.polaroidCaptionGap
        titleLabel.frame = CGRect(
            x: 6, y: captionY, width: w - 12,
            height: PlaylistLayout101.polaroidTitleHeight)
        artistLabel.frame = CGRect(
            x: 6, y: captionY + PlaylistLayout101.polaroidTitleHeight + 3,
            width: w - 12, height: PlaylistLayout101.polaroidArtistHeight)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        FxLinkage91.shared.unregisterTile(cover: coverView)
        coverTask?.cancel()
        coverView.image = nil
        entryId91 = nil
        // (107) 第 2 项：倾斜随格复用清零（configure 按序
        // 号奇偶重设）。
        contentView.transform = .identity
    }

    func configure91(entry: WallPrototypeViewController.Entry,
                     isCurrent: Bool, index: Int) {
        entryId91 = entry.id
        entryArtwork91 = entry.picUrl
        // (107) 第 2 项：奇偶倾斜 ∓1.1°（偶 −1.1°、奇
        // +1.1°，纸面定版）；倾斜角位移 ≈1pt、列距 12/
        // 行距 14 足量吸收，卡与卡不叠印。
        let tilt = PlaylistLayout101.polaroidTiltDegrees * .pi / 180
        contentView.transform = CGAffineTransform(
            rotationAngle: index % 2 == 0 ? -tilt : tilt)
        titleLabel.text = entry.title
        artistLabel.text = entry.subtitle
        playingBadge91.isHidden = !isCurrent
        coverView.layer.borderWidth = isCurrent ? 2 : 0
        DiaryAddButton90.refresh(diaryButton91, songId: entry.id)
        refreshHeart91()
        FxLinkage91.shared.registerTile(cover: coverView, container: contentView, surface: "alt")
        coverTask?.cancel()
        coverView.image = nil
        guard let raw = entry.picUrl else { return }
        let loader = NativeCoverLoader.shared
        let proxy = loader.proxiedURLString(raw, tier: 256)
        if let key = proxy, let cached = loader.cachedImage(for: key) {
            coverView.image = cached
            return
        }
        if let cached = loader.cachedImageAnyTier(raw: raw, excludingTier: 256) {
            coverView.image = cached
            return
        }
        let id = entry.id
        coverTask = Task { [weak self] in
            let image = await loader.image(for: proxy ?? raw, tier: 256)
            guard let self, self.entryId91 == id, let image else { return }
            self.coverView.image = image
        }
    }

    private func refreshHeart91() {
        let liked = entryId91.map { LikesStore.shared.isLiked($0) } ?? false
        heartButton91.setImage(
            DeckGlyph82.image(liked ? .heartFill : .heart, pointSize: 11),
            for: .normal)
        heartButton91.tintColor = liked
            ? UIColor(red: 1, green: 0x59 / 255, blue: 0x73 / 255, alpha: 1) : .white
    }

    @objc private func likesChanged91(_ note: Notification) {
        guard let id = note.userInfo?["trackId"] as? String,
              id == entryId91 else { return }
        refreshHeart91()
    }

    @objc private func diaryChanged91() {
        DiaryAddButton90.refresh(diaryButton91, songId: entryId91)
    }

    @objc private func heartTapped91() {
        guard let id = entryId91 else { return }
        let newState = LikesStore.shared.toggle(id)
        refreshHeart91()
        heartButton91.transform = CGAffineTransform(scaleX: 0.3, y: 0.3)
        UIView.animate(withDuration: 0.45, delay: 0,
                       usingSpringWithDamping: 0.45, initialSpringVelocity: 1.4) {
            self.heartButton91.transform = .identity
        }
        Breadcrumbs.log("p91 heart on=\(newState ? 1 : 0)")
        Task {
            do {
                _ = try await NativeDataClient.shared.setLike(trackId: id, like: newState)
                // (92) 任务 6：点亮且云端同步成功才触发宠物
                // 反应（取消喜欢/回滚不触发）；格子已复用给
                // 别曲时只发全局宠物反应、不在本格误炸烟花。
                if newState {
                    await MainActor.run {
                        FxLinkage91.shared.petHeartReaction92()
                        if self.entryId91 == id,
                           let host = self.heartButton91.superview {
                            PawFirework81.burst(
                                in: host, at: self.heartButton91.center)
                        }
                        Breadcrumbs.log("p92 heart react=1")
                    }
                }
            } catch {
                LikesStore.shared.toggle(id)
                Breadcrumbs.log("p92 heart react=0")
            }
        }
    }

    @objc private func diaryTapped91() {
        guard let id = entryId91 else { return }
        DiaryStore90.toggle(DiarySong90(
            id: id, title: titleLabel.text ?? "",
            artist: artistLabel.text ?? "", artwork: entryArtwork91))
        DiaryAddButton90.refresh(diaryButton91, songId: id)
    }
}


#if STORE_EDITION
// v1.10.1 长按菜单：爱心/加号收进此处，常态墙面只留封面歌名。
extension WallPosterCell: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard !isStoreFunctionCard, !albumHold.isEnabled else { return nil }
        return UIContextMenuConfiguration(identifier: nil,
            previewProvider: nil) { [weak self] _ in
            self?.musicActions()
        }
    }
    private func musicActions() -> UIMenu {
            let like = UIAction(title: "喜欢",
                image: UIImage(systemName: "heart")) { _ in
                self.heartTapped91()
            }
            let add = UIAction(title: "加入…",
                image: UIImage(systemName: "plus")) { _ in
                self.diaryTapped90()
            }
            return UIMenu(children: [like, add])
    }
}
#endif

