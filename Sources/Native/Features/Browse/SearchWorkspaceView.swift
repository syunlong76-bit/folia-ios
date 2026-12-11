import SwiftUI
import UIKit

/// 搜索结果中的集合条目（专辑 / 歌单）。点整行经 onOpenCollection 交协调者开集合页，
/// 本视图不直接管导航。
struct SearchCollection: Identifiable {
    enum Kind {
        case album
        case playlist
    }

    let id: Int
    let kind: Kind
    let name: String
    let coverURL: URL?
    /// 专辑 = 歌手名；歌单 = 创建者昵称。
    let ownerName: String
    /// 专辑 = 发行年份；歌单 = nil。
    let year: Int?
    /// 歌单 = 播放量（原始计数）；专辑 = nil。
    let playCount: Int?
    let trackCount: Int
    /// v1.9 商店版集合键（am_album_/am_playlist_/local_*）：
    /// 呈现器据此开商店歌单页；内测版恒 nil、行为不变。
    var storeKey: String? = nil
}

/// 搜索页（SearchWorkspace）原生移植（移植规格 port-spec-search-player.md 第一节）。
///
/// 形态（2026-11-27 换设计 A 拍立得版，Miller 点选
/// design-samples-92/search-design-a.png）：暖黑底、圆角填充搜索框、
/// 平台胶囊排（选中奶油填充）、文字页签 + 金色短下划线、结果为
/// 2–4 列错落拍立得卡（奶油白边卡面 + 封面 + 题注区歌名/歌手、
/// 轻微不规则倾斜、第二列下沉）。功能通路与旧排版完全一致：
/// 三平台勾选聚合（(62) 模型，(108) 回滚 (107) 单选后恢复）、单曲/专辑/歌单三页签、请求与数据流、点卡播放/
/// 开集合均不变（锚点见各段注释）。专辑 / 歌单走代理 /search
/// 的 type=10 / 1000（实测支持，见交付报告）。
/// 点单曲行 = 以当前结果整列为队列播放该曲：默认实现直接调 QueueManager（沿现有
/// 搜索页 SearchView 的接法），协调者也可注入 onPlaySong 覆盖。
struct SearchWorkspaceView: View {
    var onClose: () -> Void = {}
    var onPlaySong: (FoliaTrack, [FoliaTrack]) -> Void = { song, queue in
        QueueManager.shared.setQueue(
            queue, startingAt: queue.firstIndex { $0.id == song.id } ?? 0)
    }
    var onOpenCollection: (SearchCollection) -> Void = { _ in }

    private enum SearchKind: Int, CaseIterable {
        case song, album, playlist

        var label: String {
            switch self {
            case .song: return "单曲"
            case .album: return "专辑"
            case .playlist: return "歌单"
            }
        }

        var placeholder: String {
            switch self {
            case .song: return "搜索歌曲..."
            case .album: return "搜索专辑..."
            case .playlist: return "搜索歌单..."
            }
        }

#if !STORE_EDITION
        /// 网易云 /search 的 type 参数（cloudsearch 口径：1 单曲 / 10 专辑 / 1000 歌单）。
        var apiType: Int {
            switch self {
            case .song: return 1
            case .album: return 10
            case .playlist: return 1000
            }
        }
#endif
    }

    private struct SongItem: Identifiable {
        let track: FoliaTrack
        /// status < 0（已下架）：整行 opacity 0.5 禁点，标签「已下架」。
        let isUnavailable: Bool
        /// mvid != 0：标签「MV」。
        let hasVideo: Bool
        var id: String { track.id }
    }

    /// 日记本（(53) 工作流 D）：行尾按钮的已收/未收视觉态随它刷新。
    @ObservedObject private var sketchbookStore = SketchbookStore.shared
    @State private var query = ""
    @State private var submittedQuery = ""
    @State private var kind: SearchKind = .song
    @State private var songs: [SongItem] = []
    @State private var collections: [SearchCollection] = []
    @State private var totalCount = 0
    @State private var hasSearched = false
    @State private var isSearching = false
    @State private var isLoadingMore = false
    @State private var searchFailed = false
    /// 行入场动画开关（从左滑入、按序 32ms 递延、上限 12 行）。
    @State private var entered = false
    /// 搜索代际：快速连搜时过期结果直接丢弃。
    @State private var searchGeneration = 0
    /// (98) 第 7 条：喜欢刷新代次——订阅 .foliaLikesChanged91
    /// 后自增，强制卡重算 LikesStore 显态（全 App 同一喜欢源）。
    @State private var likeRefreshTick98 = 0
    /// (98) 第 7 条：单击展开的卡 id（卡内详情：大播放钮＋
    /// 收藏到歌单/进日记本/我喜欢）；双击直接进详情播放页。
    @State private var expandedId98: String?
    /// 「收藏到歌单」弹层的目标歌曲（(55) 工作流 F）：加号点按
    /// 置入后由 sheet 呈 AddToPlaylistViewController。
#if !STORE_EDITION
    @State private var addTarget: SongItem?
#endif
    /// (62) §3 来源范围：网易云恒开，QQ/酷狗为多选开关
    /// （SettingsStore 两键持久化）。(108) 回滚：(107) 的
    /// 平台单选（provider107 / folia.search.provider107
    /// 持久化键）退役、不再读取，恢复本聚合模型；聚合
    /// 失败注记不进界面（(107) 第 4 项④口径保留），只
    /// 进面包屑。
#if !STORE_EDITION
    @State private var qqEnabled62 = SettingsStore.searchProviderQQEnabled62
    @State private var kugouEnabled62 = SettingsStore.searchProviderKugouEnabled62
    /// (110) 追加（Miller 15:06 点名）：平台菜单开合——系统
    /// SwiftUI Menu 的呈现层是系统实心卡（浅色主题下纯白），
    /// 压在毛玻璃搜索页上突兀且无 API 可改材质；改自绘毛
    /// 玻璃下拉（(112) 改三胶囊 providerCapsules112），
    /// 开合走本状态。
    @State private var providerMenuOpen110 = false
#endif
    /// (62) §7 批量收进：多选态与已选集（行长按进入）。
    @State private var selecting62 = false
    @State private var selectedIds62: Set<String> = []

    @FocusState private var fieldFocused: Bool

    /// (99) 第 5 项：横屏判定（iPhone 横屏 verticalSizeClass
    /// 为 .compact），页眉/搜索区据此收紧垂直占用。
    @Environment(\.verticalSizeClass) private var verticalSizeClass99
    private var isLandscape99: Bool { verticalSizeClass99 == .compact }

    private let pageSize = 30

    // 设计 A 色令牌：paper = 暖黑底 #171310、cardCream = 拍立得
    // 卡面奶油白 #F6F0E1、cardInk / cardSub = 卡面题注深字 / 灰褐
    // 副字、gold = 页签下划线与封面角标的金 #D9A441；ink 仍走
    // FoliaTheme.primary（深底文字）、accent 归金（加载形/页签下划线）。
    /// (101) 第 2 项：页面 chrome 文字色随主台主题深浅翻
    /// 转——浅底主题（花海/雪景）用卡面深字，深底（星空/
    /// 海浪/无主题）用浅字。拍立得卡面自带奶油底深字，
    /// 不走本色。
    private var ink: Color { stageLight101 ? cardInk : FoliaTheme.primary }
    private var accent: Color { gold }
    private var paper: Color { Color(red: 0x17 / 255, green: 0x13 / 255, blue: 0x10 / 255) }
    private var hairline: Color { ink.opacity(0.09) }
    private var cardCream: Color { Color(red: 0xF6 / 255, green: 0xF0 / 255, blue: 0xE1 / 255) }
    private var cardInk: Color { Color(red: 0x21 / 255, green: 0x1D / 255, blue: 0x18 / 255) }
    private var cardSub: Color { Color(red: 0x8A / 255, green: 0x7D / 255, blue: 0x6B / 255) }
    private var gold: Color { Color(red: 0xD9 / 255, green: 0xA4 / 255, blue: 0x41 / 255) }

    /// (101) 第 2 项：主题联动——搜索页不设独立主题，进
    /// 场读播放台（主台）当前主题 MiniPlayerTheme
    /// .effective，订阅 .foliaMiniPlayerThemeChanged 跟随
    /// （长按播放台切主题/设置页开关均经该通知）。
    @State private var stageTheme101: MiniPlayerTheme = MiniPlayerTheme.effective
    private var stageLight101: Bool {
        stageTheme101 == .meadow || stageTheme101 == .snow
    }
    private var sub101: Color {
        // (102) 第 4 项修复：(101) else 分支误写自引用 sub101，
        // 深色主题（star/ocean/none）求值即无限递归被尾调用
        // 压成死循环卡死。改回 FoliaTheme.secondary。
        stageLight101 ? cardInk.opacity(0.55) : FoliaTheme.secondary
    }
    private var field101: Color {
        stageLight101 ? Color.black.opacity(0.06) : FoliaTheme.field
    }
    /// 全页毛玻璃的主题色层：饱和主题色低透叠在 material
    /// 之上透出主题色，不用灰色层洗灰。
    private var glassTint101: Color {
        switch stageTheme101 {
        case .ocean:
            return Color(red: 0x1B / 255, green: 0x3A / 255, blue: 0x6B / 255).opacity(0.5)
        case .star:
            return Color(red: 0x14 / 255, green: 0x1D / 255, blue: 0x4E / 255).opacity(0.55)
        case .meadow:
            return Color(red: 0xD9 / 255, green: 0xE8 / 255, blue: 0xCB / 255).opacity(0.5)
        case .snow:
            return Color(red: 0xEA / 255, green: 0xEF / 255, blue: 0xEC / 255).opacity(0.55)
        case .none:
            return paper.opacity(0.55)
        }
    }

    private func logStageTheme101(_ via: String) {
        Breadcrumbs.log("p101 search theme stage=\(String(describing: stageTheme101))"
            + " light=\(stageLight101 ? 1 : 0) via=\(via)")
    }

    var body: some View {
        ZStack {
            // (99) 第 5 项：页面背景改真毛玻璃——ultraThinMaterial
            // 打底（与 CollectionView 同口径：material + 低透色层），
            // 暖黑纸色层由 0.94 降到 0.55，让下层墙面模糊透出；
            // 旧 0.94 几乎不透光、玻璃等于没生效。
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            // (101) 第 2 项：色层改主台主题色（透主题色不洗
            // 灰），无主题时回落 (99) 暖黑纸色 0.55。
            glassTint101.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 20)
                    // (99) 第 5 项：横屏页眉顶部 padding 16→8。
                    .padding(.top, isLandscape99 ? 8 : 16)

                GeometryReader { geo in
                    let cols = columnCount(for: geo.size.width)
                    resultsArea(columnCount: cols,
                                columnWidth: columnWidth(for: geo.size.width,
                                                         count: cols))
                        // (110) E：点结果区空白收键盘（Miller
                        // (108)：搜索键盘收不下来）。手势只挂
                        // 结果区——搜索框在页眉、不在此域，点
                        // 框照常弹键盘；卡片/按钮自有手势先行
                        // 消费，落到本手势的只有空白点按。
                        .onTapGesture {
                            if fieldFocused {
                                fieldFocused = false
                                Breadcrumbs.log("p110 search kb dismiss")
                            }
                        }
                        // (107) 第 4 项①自证：容器宽/列数/列宽
                        // 同行落盘，下轮日志免像素量测判列宽账。
                        .task(id: geo.size.width) {
                            Breadcrumbs.log("p107 search grid"
                                + " w=\(Int(geo.size.width)) cols=\(cols)"
                                + " colw=\(String(format: "%.1f", columnWidth(for: geo.size.width, count: cols)))")
                        }
                }
                .padding(.horizontal, 20)
                // (99) 第 5 项：横屏结果区顶部间距 14→8。
                .padding(.top, isLandscape99 ? 8 : 14)
            }

            // (110) 追加→(112) 改版：平台展开层——透明命中
            // 层在下（点任意处收起、含再点胶囊本体），展开
            // 体在其上锚头部右缘：顶距＝头部顶 padding＋胶囊
            // 高 40＋间隙 6，右距与头部横 padding 同 20。
            // (112) Miller 改版令（覆盖 (111) 油画菜单面）：
            // 展开体改三条独立胶囊（见 providerCapsules112），
            // 弹出/收起走系统弹簧＋缩放淡入（iOS 交互口径）。
#if !STORE_EDITION
            if providerMenuOpen110 {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.spring(response: 0.32,
                                               dampingFraction: 0.85)) {
                            providerMenuOpen110 = false
                        }
                        logSearchPlatform112(event: "collapse")
                    }
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Spacer()
                        providerCapsules112
                    }
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, (isLandscape99 ? 8 : 16) + 46)
                .transition(.opacity.combined(
                    with: .scale(scale: 0.92, anchor: .topTrailing)))
            }
#endif

            // (62) §7 多选底栏：收进日记本（addBatch）/ 加入
            // 队列 / 取消。收进后退出多选态并 toast 回执。
            if selecting62 {
                VStack {
                    Spacer()
                    HStack(spacing: 18) {
                        Text("已选 \(selectedIds62.count) 首")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(FoliaTheme.primary)
                        Spacer()
                        Button("收进日记本") {
                            let picked = songs.map(\.track)
                                .filter { selectedIds62.contains($0.id) }
                            let added = sketchbookStore.addBatch(picked, source: "search")
                            Breadcrumbs.log("search62.batch sketchbook added=\(added)")
                            NativePlaybackFailureToast.show(
                                message: "已收进日记本 \(added) 首")
                            selecting62 = false
                            selectedIds62 = []
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(FoliaTheme.primary)
                        Button("加入队列") {
                            let picked = songs.map(\.track)
                                .filter { selectedIds62.contains($0.id) }
                            QueueManager.shared.appendToQueue(picked)
                            NativePlaybackFailureToast.show(message: "已加入播放队列")
                            selecting62 = false
                            selectedIds62 = []
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(FoliaTheme.primary)
                        Button("取消") {
                            selecting62 = false
                            selectedIds62 = []
                        }
                        .font(.system(size: 13))
                        .foregroundColor(FoliaTheme.secondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(paper.opacity(0.97))
                    .overlay(Rectangle().fill(hairline).frame(height: 1),
                             alignment: .top)
                }
            }
        }
        .preferredColorScheme(stageLight101 ? .light : .dark)
        .onReceive(NotificationCenter.default.publisher(for: .foliaLikesChanged91)) { _ in
            likeRefreshTick98 += 1
        }
        // (101) 第 2 项：主台主题变更即跟随重读。
        .onReceive(NotificationCenter.default.publisher(for: .foliaMiniPlayerThemeChanged)) { _ in
            stageTheme101 = MiniPlayerTheme.effective
            logStageTheme101("notify")
        }
#if !STORE_EDITION
        .sheet(item: $addTarget) { item in
            AddToPlaylistSheet(track: item.track)
        }
#endif
        .onAppear {
            // (101) 第 2 项：进场读取主台当前主题（面包屑
            // 自证搜索页确实读了主台主题值）。
            stageTheme101 = MiniPlayerTheme.effective
            logStageTheme101("enter")
            fieldFocused = true
        }
    }

    /// (99) 第 5 项／(108) 恢复：平台开关切换——切换 +
    /// SettingsStore 持久化 + 已搜重搜的通路与 (62) 胶囊
    /// 完全一致（(107) 单选时曾退役，(108) 按 (106) 原样
    /// 恢复）。
#if !STORE_EDITION
    private func toggleQQ99() {
        qqEnabled62.toggle()
        SettingsStore.searchProviderQQEnabled62 = qqEnabled62
        Breadcrumbs.log("p108 search prov qq=\(qqEnabled62 ? 1 : 0)")
        if !submittedQuery.isEmpty { submitSearch() }
    }

    private func toggleKugou99() {
        kugouEnabled62.toggle()
        SettingsStore.searchProviderKugouEnabled62 = kugouEnabled62
        Breadcrumbs.log("p108 search prov kg=\(kugouEnabled62 ? 1 : 0)")
        if !submittedQuery.isEmpty { submitSearch() }
    }

    /// (108) 平台胶囊：与 (106) 的唯一显示差异——收起态
    /// 只显示「网易云」＋下拉箭头，不再拼启用中的平台名
    /// （(106) 为 providerSummary99 拼接）。胶囊形保留
    /// (107) 的 Capsule＋同高 40＋同材质 field101。点开
    /// 菜单＝(106) 三行构成：网易云恒勾选不可点、QQ音乐/
    /// 酷狗按开关状态勾选，点击切换开关。
    private var providerMenu108: some View {
        // (110) 追加：胶囊本体不变（收起恒显「网易云」＋箭
        // 头、Capsule＋高 40＋field101），点按改开自绘毛玻
        // 璃展开层（(112) 三胶囊，本体在 body 顶层锚
        // 右上），不再走系统 Menu 实心卡。
        Button {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                providerMenuOpen110.toggle()
            }
            if providerMenuOpen110 {
                // (112) 改版：展开三胶囊（providerCapsules112），
                // 落痕改 p112 search platform（展开态＋聚合源数）。
                Breadcrumbs.log("p108 search prov menu open"
                    + " qq=\(qqEnabled62 ? 1 : 0) kg=\(kugouEnabled62 ? 1 : 0)")
                logSearchPlatform112(event: "expand")
            }
        } label: {
            HStack(spacing: 4) {
                Text("网易云")
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundColor(ink)
            .padding(.horizontal, 10)
            .frame(height: 40)
            .background(Capsule().fill(field101))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("搜索平台：网易云")
    }

    /// (112) 平台三胶囊（Miller (111) 验收改版令，覆盖
    /// (110) 下拉与 (111) 油画菜单面）：网易云／QQ音乐／
    /// 酷狗各一条独立胶囊、毛玻璃材质；底色随**搜索页主题
    /// 背景颜色**——面材与全页背景同构（ultraThinMaterial
    /// ＋glassTint101 主题背景色层），不是点播台油画、不
    /// 是主题画作。开关语义不变：网易云恒开（在态显示、
    /// 不可点）、QQ/酷狗多选切换（(108) 聚合口径，toggle
    /// 通路不变、点后不收起以便连改两源）。勾选态＝同色
    /// 系加深＋勾＋全不透明，未选态退半透。弹出/收起由
    /// 宿主转场（弹簧＋右上锚缩放淡入）承担，点单条胶囊
    /// 本体另有按压回弹（buttonStyle）。
    /// (113) 改竖排（Miller (112) 真机改令）：展开时纵向
    /// 一列三条（网易云/QQ音乐/酷狗自上而下），锚在右上
    /// 平台入口胶囊下方——宿主容器已右锚（HStack＋
    /// Spacer），本列 alignment=.trailing 逐条右对齐；
    /// iOS 弹簧弹出/收起（宿主转场 topTrailing 锚缩放淡
    /// 入不变）、底色随搜索页主题背景、毛玻璃、三源聚
    /// 合多选语义全不变（网易云恒开不可点、QQ/酷狗
    /// toggle＋持久化）。横竖屏成立，竖列高 3×36＋2×8
    /// ＝124pt、锚顶距沿宿主口径（头部顶 padding＋46），
    /// 不遮搜索框与页签（展开层在头部行下方）。
    private var providerCapsules112: some View {
        VStack(alignment: .trailing, spacing: 8) {
            providerCapsule112(title: "网易云", checked: true,
                               enabled: false) {}
            providerCapsule112(title: "QQ音乐", checked: qqEnabled62,
                               enabled: true) {
                toggleQQ99()
                logSearchPlatform112(event: "toggle")
            }
            providerCapsule112(title: "酷狗", checked: kugouEnabled62,
                               enabled: true) {
                toggleKugou99()
                logSearchPlatform112(event: "toggle")
            }
        }
    }

    private func providerCapsule112(title: String, checked: Bool,
                                    enabled: Bool,
                                    action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                // (114) 第 6 条：勾位恒占位——未勾选只隐
                // 勾、不删位，三条胶囊尺寸恒等（旧制 if
                // checked 才加勾＋横 padding 自适应，宽随
                // 文案/勾选态变，(113) 定源）。
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .opacity(checked ? 1 : 0)
            }
            .foregroundColor(ink)
            // (114) 第 6 条：固定等宽等高定版——宽 88 由
            // 最长文案「QQ音乐」（13pt semibold ≈44pt）
            // ＋勾位 10＋间距 5＋两侧留白实测取整；高 36
            // 沿 (112) 定版。选中态只变底色/勾显隐。
            .frame(width: 88, height: 36)
            .background(
                ZStack {
                    Capsule().fill(.ultraThinMaterial)
                    Capsule().fill(glassTint101.opacity(
                        checked ? 0.9 : 0.45))
                })
            .overlay(Capsule()
                .stroke(Color.white.opacity(0.30), lineWidth: 1))
            .clipShape(Capsule())
            .opacity(enabled ? 1 : 0.8)
        }
        .buttonStyle(ProviderCapsulePressStyle112())
        .disabled(!enabled)
    }

    /// (112) 平台胶囊落痕：三胶囊态＋聚合源数（网易云恒
    /// 1＋QQ/酷狗开关），展开/收起/切换同行可判读。
    /// (113) 续编：同点加 p113 行（layout=vertical 自证）。
    private func logSearchPlatform112(event: String) {
        let sources = 1 + (qqEnabled62 ? 1 : 0) + (kugouEnabled62 ? 1 : 0)
        Breadcrumbs.log("p112 search platform event=\(event)"
            + " open=\(providerMenuOpen110 ? 1 : 0)"
            + " ne=1 qq=\(qqEnabled62 ? 1 : 0)"
            + " kg=\(kugouEnabled62 ? 1 : 0)"
            + " sources=\(sources)")
        Breadcrumbs.log("p113 search platform event=\(event)"
            + " layout=vertical"
            + " open=\(providerMenuOpen110 ? 1 : 0)"
            + " ne=1 qq=\(qqEnabled62 ? 1 : 0)"
            + " kg=\(kugouEnabled62 ? 1 : 0)"
            + " sources=\(sources)")
    }
#endif

    // MARK: - 头部（(101) 定版一行：搜索框 40 + 页签并排 + 平台胶囊）

    private var header: some View {
        // (101) 第 2 项：定版头部一行——小搜索框 40pt＋单曲/
        // 专辑/歌单页签并排＋平台小胶囊；面包屑行与圆形 ✕ 撤
        // 除（关闭走右滑退出，宿主 onClose 通路不变），无平
        // 台图标行。状态行保留（信息行、非图标行）；(62) 注
        // 记行已于 (107) 第 4 项④整行删除（曾露内部文案）。
        VStack(alignment: .leading, spacing: 10) {
            // (104) 搜索线③：顶部一行挤兑修复——旧法页签文字
            // 无单行/定宽约束，被弹性搜索框压成「单/曲」两行、
            // 平台胶囊文案被截断。改：页签与胶囊 fixedSize 保
            // 自然宽、单行不折，弹性只由搜索框吸收；间距收紧
            // （行内 10→8、页签间 14→10、胶囊内距 12→10）。
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(sub101)
                    TextField(kind.placeholder, text: $query)
                        .font(.system(size: 15))
                        .foregroundColor(ink)
                        .focused($fieldFocused)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                        .onSubmit { submitSearch() }
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                // (107) 第 5 项：搜索框改与平台胶囊同款胶囊
                // 形（Capsule 全圆角＋同高 40＋同材质）。
                .background(Capsule().fill(field101))

                // 页签并排同行：文字签 + 选中金色短下划线，
                // 切换 kind + 已搜重搜的通路不变。
                HStack(spacing: 10) {
                    ForEach(SearchKind.allCases, id: \.self) { item in
                        Button {
                            guard item != kind else { return }
                            kind = item
                            if !submittedQuery.isEmpty { submitSearch() }
                        } label: {
                            VStack(spacing: 3) {
                                Text(item.label)
                                    .font(.system(size: 15, weight: item == kind ? .bold : .regular))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                RoundedRectangle(cornerRadius: 1)
                                    .fill(item == kind ? gold : Color.clear)
                                    .frame(width: 20, height: 2)
                            }
                            .foregroundColor(item == kind ? ink : sub101)
                        }
                        .buttonStyle(.plain)
                    }
                }

#if !STORE_EDITION
                providerMenu108
#endif
            }
            // (107) 第 4 项④／(108) 保留：(62) 聚合注记行不
            // 恢复——「后端未通」类内部状态文案不许以用户
            // 可见文案回来；聚合失败/无结果静默（注记只进
            // 面包屑），只剩下方状态行的来源名＋计数。

            // 状态行（11px 等宽：来源名 + 结果数 + 发丝线延伸，信息保留）。
            HStack(spacing: 12) {
#if !STORE_EDITION
                Text("网易云")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .tracking(11 * 0.1)
#endif
                if hasSearched, !isSearching, totalCount > 0 {
                    Text("共 \(totalCount) 条")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .tracking(11 * 0.1)
                }
                Rectangle().fill(hairline).frame(height: 1)
            }
            .foregroundColor(ink.opacity(0.6))
        }
    }

    // MARK: - 结果区

    /// 结果列数（横竖屏自适应）：窄屏 2 列（设计 A 竖屏口径）、
    /// 中屏 3 列、宽屏 4 列。
    private func columnCount(for width: CGFloat) -> Int {
        if width >= 900 { return 4 }
        if width >= 560 { return 3 }
        return 2
    }

    /// 列间距（列阵 HStack 与列宽公式共用单源）。
    private let columnSpacing107: CGFloat = 14

    /// (107) 第 4 项①：列宽显式均分——（容器宽 − 列间距
    /// 总和）/ 列数。旧制列 VStack 只写 frame(maxWidth:
    /// .infinity)，实际宽由卡内容最小宽顶出：题注动作行
    /// 最小宽（时长 46＋三钮 44×3＋间距 ≈184）＋卡边距 20
    /// ≈ 204pt，两列合计 ≈422pt 远超竖屏可用 353pt，
    /// HStack 按内容宽布局、右列被屏幕右缘切掉（(106)
    /// 真机图实证卡宽 ≈205pt）。改列宽公式收进安全宽度
    /// 后两列完整显示；题注行最小宽同步收进列内预算
    /// （见 songCard 题注段 (107) 注）。
    private func columnWidth(for width: CGFloat, count: Int) -> CGFloat {
        (width - columnSpacing107 * CGFloat(count - 1)) / CGFloat(count)
    }

    /// 拍立得卡的不规则倾斜角（按结果序循环取，-1.8°…+1.5°，设计 A 口径）。
    private func cardTilt(_ index: Int) -> Double {
        let tilts: [Double] = [-1.4, 0.9, -0.7, 1.2, -1.0, 0.6, -1.8, 1.5]
        return tilts[index % tilts.count]
    }

    @ViewBuilder
    private func resultsArea(columnCount: Int, columnWidth: CGFloat) -> some View {
        if isSearching {
            // 搜索中：加载动画整体替换列表（分支优先级与旧版一致；
            // 加载更多不置 isSearching，不受影响）。
            // (110) 追加：旧「加载三形」（橙方块/黑圆/灰条，网页
            // CSS loader 移植）真机读作半成品几何形，Miller 点
            // 名删除——换歌单加载 P1 定版同口径：捂脸哭小猫真
            // 动效贴纸（cat-live APNG 原帧循环、72pt），全 App
            // 加载态只此一种长相。
            StickerViewRepresentable(asset: "cat-live", mode: .loop)
                .frame(width: 72, height: 72)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onAppear { Breadcrumbs.log("p110 search loader=cat-live") }
        } else if searchFailed && currentResultCount == 0 {
            voidState(text: "搜索失败，请重试。", showRetry: true)
        } else if currentResultCount == 0 {
            // 含未搜初始态：空态（贴纸口径不变：真搜过无结果才出猫）。
            voidState(text: "未找到相关结果", showRetry: false, sticker: hasSearched)
        } else {
            ScrollView {
                VStack(spacing: 10) {
                    if kind == .song {
                        songColumns(columnCount, columnWidth: columnWidth)
                    } else {
                        collectionColumns(columnCount, columnWidth: columnWidth)
                    }

                    if canLoadMore {
                        loadMoreButton
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
        }
    }

    /// 单曲卡列阵：结果按序轮分到各列，第二列下沉 30pt（设计 A
    /// 错落）、第三列下沉 12pt；列内纵距 18、列距 14。
    /// (99) 第 5 项：列内由 LazyVStack 改普通 VStack——懒栈对
    /// 卡高动态变化（单击展开详情）不重排，展开卡会压住邻卡；
    /// 普通栈里展开内容进正常布局流、把后续卡推开让位。
    private func songColumns(_ columnCount: Int, columnWidth: CGFloat) -> some View {
        HStack(alignment: .top, spacing: columnSpacing107) {
            ForEach(0..<columnCount, id: \.self) { column in
                VStack(spacing: 18) {
                    ForEach(songs.indices.filter { $0 % columnCount == column }, id: \.self) { index in
                        songCard(index: index, item: songs[index])
                    }
                }
                // (107) 第 4 项①：列宽显式钉死公式值，不再
                // 由卡内容最小宽顶出（见 columnWidth 注）。
                .frame(width: columnWidth)
                .padding(.top, column == 1 ? 30 : (column == 2 ? 12 : 0))
            }
        }
    }

    /// 集合卡列阵：与单曲同列阵口径（(99) 同步改普通 VStack，
    /// 布局流口径与单曲列一致）。
    private func collectionColumns(_ columnCount: Int, columnWidth: CGFloat) -> some View {
        HStack(alignment: .top, spacing: columnSpacing107) {
            ForEach(0..<columnCount, id: \.self) { column in
                VStack(spacing: 18) {
                    ForEach(collections.indices.filter { $0 % columnCount == column }, id: \.self) { index in
                        collectionCard(index: index, item: collections[index])
                    }
                }
                .frame(width: columnWidth)
                .padding(.top, column == 1 ? 30 : (column == 2 ? 12 : 0))
            }
        }
    }

    private var currentResultCount: Int {
        kind == .song ? songs.count : collections.count
    }

    private var canLoadMore: Bool {
        hasSearched && !isSearching && currentResultCount > 0 && currentResultCount < totalCount
    }

    private var loadMoreButton: some View {
        Button {
            guard !isLoadingMore else { return }
            isLoadingMore = true
            let generation = searchGeneration
            let offset = currentResultCount
            Task { await performSearch(generation: generation, offset: offset) }
        } label: {
            HStack(spacing: 10) {
                if isLoadingMore {
                    ProgressView().tint(ink)
                }
                Text("加载更多")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(ink)
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 40)
            .overlay(Capsule().stroke(ink.opacity(0.45), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }

    /// 空 / 错误态：中央标记为 App 6 号图标原图（(107) 换，
    /// (110) 改原图本体 AppIconMark110，88pt）。
    /// sticker 为真时（3.7 (24) 新增，搜索无结果专用）在标记上方
    /// 出 cat-02（举手无果）90pt，播一次停末帧；错误态不传。
    private func voidState(text: String, showRetry: Bool, sticker: Bool = false) -> some View {
        VStack(spacing: 24) {
            if sticker {
                StickerViewRepresentable(asset: "cat-02", mode: .once(holdLast: true))
                    .frame(width: 90, height: 90)
            }
            // (107) 第 4 项③：空态中央标记换 App 定版 6 号
            // 图标（当时为同规格程序绘制近似）。
            // (110) C5：Miller (108) 点名「须与 App 图标一
            // 致」——程序绘制近似退役，改用 AppIcon-1024
            // 原图本体：同一 PNG 另存普通 imageset
            // （AppIconMark110，字节与 appiconset 内原图一
            // 致），圆角按系统图标比例 0.227 裁切。尺寸 88。
            Image("AppIconMark110")
                .resizable()
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 20,
                                            style: .continuous))
            Text(text)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(ink.opacity(showRetry ? 0.7 : 0.6))
            if showRetry {
                Button { submitSearch() } label: {
                    Text("重试")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(ink)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 40)
                        .overlay(Rectangle().stroke(ink, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 单曲拍立得卡

    /// (98) 第 7 条：展开详情内的语义动作小钮（图标＋11pt 标签）。
    private func expandedAction98(icon: String, label: String,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 15))
                Text(label)
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundColor(cardInk)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(Color.black.opacity(0.05)))
        }
        .buttonStyle(.plain)
    }

    private func songCard(index: Int, item: SongItem) -> some View {
        let track = item.track
        // 读一次喜欢代次，把 .foliaLikesChanged91 的刷新依赖挂到卡渲染上。
        _ = likeRefreshTick98
        return VStack(alignment: .leading, spacing: 0) {
            // 封面区：卡面内缩 10pt、圆角 4；右下角标承接旧行尾的
            // MV / 已下架标签（落在设计 A 的封面角标位）；多选态
            // 的选中标移封面左上（旧行首圆标的通路保留）。
            NativeCoverView(url: track.artworkURL, targetPixels: 300)
                .aspectRatio(1.22, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(alignment: .topTrailing) {
                    if let tag = item.isUnavailable ? "已下架" : (item.hasVideo ? "MV" : nil) {
                        Text(tag)
                            .font(.system(size: 11, weight: .bold))   // (95) 集成：字号下限 11pt 硬线，角标由 9 抬到 11
                            .foregroundColor(gold)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 5)
                                .fill(Color.black.opacity(0.72)))
                            .padding(6)
                    }
                }
                // (98) 第 7 条：封面右下毛玻璃播放角标（原右下
                // MV/已下架标签移右上让位）。
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(.ultraThinMaterial))
                        .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 0.5))
                        .padding(6)
                }
                .overlay(alignment: .topLeading) {
                    if selecting62 {
                        Image(systemName: selectedIds62.contains(item.id)
                              ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20))
                            .foregroundColor(selectedIds62.contains(item.id)
                                             ? gold : Color.white.opacity(0.85))
                            .padding(6)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 10)

            // 题注区：歌名（衬线粗 15）/ 歌手·专辑（灰褐 12）/
            // 时长 + 动作排（旧行尾三钮通路原样保留；(96) D：
            // 命中框由 30 扩到 44，视觉字形仍 14 不变；
            // (107) 第 4 项①命中框宽改 36，账见下方动作行注）。
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.system(size: 15, weight: .bold, design: .serif))
                    .foregroundColor(cardInk)
                    .lineLimit(1)
                Text(track.album.isEmpty ? track.artist : "\(track.artist) / \(track.album)")
                    .font(.system(size: 12))
                    .foregroundColor(cardSub)
                    .lineLimit(1)
                // (107) 第 4 项①：题注行最小宽收进列内预算——
                // 竖屏列宽 169.5、卡内可用 149.5；旧账时长 46
                // ＋三钮 44×3＋间距 ≈184 顶爆列宽即右列切边
                // 的成因。改：行间距 0（钮间视觉间隙由 36 宽
                // 框自带）、时长定宽 34（11pt 等宽数字 5 字
                // ≈33pt 仍单行，(98) 单行定宽口径不变）、三
                // 钮命中框宽 44→36（高 44 不变、字形 14 不
                // 变）：最小行宽 34＋108＝142 ≤ 149.5。
                HStack(spacing: 0) {
                    Text(searchFormatDuration(track.duration))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundColor(cardSub)
                        .lineLimit(1)
                        .frame(width: 34, alignment: .leading)   // (98) 第 7 条：时长单行定宽，不许被动作钮挤成竖排
                    Spacer(minLength: 0)
                    // 日记本（(53) 工作流 D）：点按收进/移出，视觉态随已收切换。
                    let inSketchbook = sketchbookStore.contains(trackId: track.id)
                    Button {
                        if inSketchbook {
                            sketchbookStore.remove(trackId: track.id, source: "search")
                        } else {
                            sketchbookStore.add(track, source: "search")
                        }
                    } label: {
                        Image(systemName: inSketchbook ? "checkmark.circle.fill" : "note.text")
                            .font(.system(size: 14))
                            .foregroundColor(inSketchbook ? cardInk : cardSub)
                            .frame(width: 36, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    // (98) 第 7 条：星标删除——收藏语义全 App 统一
                    // 到爱心「我喜欢」（LikesStore 唯一真源）。
                    let liked98 = LikesStore.shared.isLiked(track.id)
                    Button {
                        let on = LikesStore.shared.toggle(track.id)
                        Breadcrumbs.log("p98 search like id=\(track.id) on=\(on ? 1 : 0)")
                    } label: {
                        Image(systemName: liked98 ? "heart.fill" : "heart")
                            .font(.system(size: 14))
                            .foregroundColor(liked98
                                ? Color(red: 0xC8 / 255, green: 0x10 / 255, blue: 0x2E / 255)
                                : cardSub)
                            .frame(width: 36, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(liked98 ? "取消喜欢" : "我喜欢")

                    // 加号（(55) F）：点按开「收藏到歌单」弹层，长按追加队列。
                    Image(systemName: "plus")
                        .font(.system(size: 14))
                        .foregroundColor(cardInk)
                        .frame(width: 36, height: 44)
                        .contentShape(Rectangle())
#if !STORE_EDITION
                        .onTapGesture {
                            Breadcrumbs.log("search.row.addtoplaylist id=\(track.id)")
                            addTarget = item
                        }
#endif
                        .onLongPressGesture(minimumDuration: 0.5) {
                            QueueManager.shared.appendToQueue([track])
                            Breadcrumbs.log("search.row.queue.longpress id=\(track.id)")
                            NativePlaybackFailureToast.show(message: "已加入播放队列")
                        }
#if !STORE_EDITION
                        .accessibilityLabel("添加到歌单，长按加入播放队列")
#else
                        .accessibilityLabel("长按加入播放队列")
#endif
                        .accessibilityAddTraits(.isButton)
                }

                // (98) 第 7 条：单击展开的卡内详情——大播放钮
                // ＋三枚语义动作（收藏到歌单/进日记本/我喜欢）。
                // (113) §三.2 改令（覆盖 (98)「起播后回墙」旧
                // 设计，log-112-analysis §四定源）：播放钮不
                // 再 onClose() dismiss 搜索容器——点播后就地
                // 在搜索页弹胶囊台播放：setQueue 经
                // SearchHostPresenter 漏斗起播，容器内
                // SearchDeck104 订阅 currentTrack 变化自动
                // 弹台（trackChanged→setVisible），deck claim
                // 本就在位、页面不跳转、全局队列单源同步。
                if expandedId98 == item.id {
                    VStack(spacing: 10) {
                        Button {
                            guard !item.isUnavailable else { return }
                            Breadcrumbs.log("p98 search play id=\(track.id)")
                            onPlaySong(track, songs.map(\.track))
                            Breadcrumbs.log("p113 search play"
                                + " id=\(track.id)"
                                + " deckHost=search dismissed=0")
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 15, weight: .bold))
                                Text("播放")
                                    .font(.system(size: 15, weight: .bold))
                            }
                            .foregroundColor(cardInk)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(RoundedRectangle(cornerRadius: 10).fill(gold))
                        }
                        .buttonStyle(.plain)
                        HStack(spacing: 8) {
#if !STORE_EDITION
                            expandedAction98(icon: "plus.circle", label: "收藏到歌单") {
                                Breadcrumbs.log("search.row.addtoplaylist id=\(track.id)")
                                addTarget = item
                            }
#endif
                            expandedAction98(
                                icon: sketchbookStore.contains(trackId: track.id)
                                    ? "checkmark.circle.fill" : "note.text",
                                label: "进日记本") {
                                if sketchbookStore.contains(trackId: track.id) {
                                    sketchbookStore.remove(trackId: track.id, source: "search")
                                } else {
                                    sketchbookStore.add(track, source: "search")
                                }
                            }
                            expandedAction98(
                                icon: LikesStore.shared.isLiked(track.id)
                                    ? "heart.fill" : "heart",
                                label: "我喜欢") {
                                let on = LikesStore.shared.toggle(track.id)
                                Breadcrumbs.log("p98 search like id=\(track.id) on=\(on ? 1 : 0)")
                            }
                        }
                    }
                    .padding(.top, 6)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 6)
        }
        // (107) 第 4 项①：卡宽随列宽公式撑满列（背景/阴影
        // 挂在本 frame 之外，整卡即列宽，不再由内容顶宽）。
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 8).fill(cardCream))
        .shadow(color: Color.black.opacity(0.35), radius: 10, x: 0, y: 5)
        // (99) 第 5 项：展开态回正倾斜角——高卡带倾斜时四角
        // 位移最大，视觉上最容易蹭到邻卡；收起恢复设计 A 倾斜。
        .rotationEffect(.degrees(expandedId98 == item.id ? 0 : cardTilt(index)))
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onTapGesture(count: 2) {
            // (98) 第 7 条：双击＝进入详情播放页（起播＋开
            // 全屏播放页＋收搜索页回墙）。
            if selecting62 || item.isUnavailable { return }
            Breadcrumbs.log("p98 search dbl id=\(track.id)")
            onPlaySong(track, songs.map(\.track))
            NativeBrowseView.openFullPlayer()
            onClose()
        }
        .onTapGesture {
            // (62) 多选态下点按改切换选中，不起播。
            if selecting62 {
                if selectedIds62.contains(item.id) {
                    selectedIds62.remove(item.id)
                } else {
                    selectedIds62.insert(item.id)
                }
                return
            }
            guard !item.isUnavailable else { return }
            // (98) 第 7 条：单击＝卡内展开/收起歌曲详情
            // （与墙面展开逻辑对齐，不再直接起播）。
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                expandedId98 = expandedId98 == item.id ? nil : item.id
            }
            Breadcrumbs.log("p98 search exp id=\(track.id) on=\(expandedId98 == item.id ? 1 : 0)")
        }
        // (62) §7：卡长按进多选态（批量收进日记本/加入队列，
        // 底栏承接；加号钮自身的长按加队列语义不动）。
        .onLongPressGesture(minimumDuration: 0.5) {
            if !selecting62 {
                selecting62 = true
                selectedIds62 = [item.id]
                Breadcrumbs.log("search62.multiselect enter")
            }
        }
        .opacity(item.isUnavailable ? 0.55 : 1)
        // 入场：淡入 + 上移 10pt、按序 32ms 递延（上限 12 卡）、
        // 系统弹簧曲线（旧行 easeOut 口径按 iOS 系统动效规矩升级）。
        .opacity(entered || index >= 12 ? 1 : 0)
        .offset(y: entered || index >= 12 ? 0 : 10)
        .animation(.spring(response: 0.35, dampingFraction: 0.85)
            .delay(Double(min(index, 12)) * 0.032), value: entered)
    }

    // MARK: - 集合拍立得卡（专辑 / 歌单）

    private func collectionCard(index: Int, item: SearchCollection) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            NativeCoverView(url: item.coverURL, targetPixels: 300)
                .aspectRatio(1.22, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .padding(.horizontal, 10)
                .padding(.top, 10)

            // 题注区：名称 / 副题（歌手·年份 或 创建者·播放量）/
            // 曲数 + 右上箭头（旧集合行的信息与开页通路不变）。
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.system(size: 15, weight: .bold, design: .serif))
                    .foregroundColor(cardInk)
                    .lineLimit(1)
                Text(collectionSubtitle(item))
                    .font(.system(size: 12))
                    .foregroundColor(cardSub)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text("\(item.trackCount) 首")
                        .font(.system(size: 11))
                        .foregroundColor(cardSub)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11))
                        .foregroundColor(cardSub)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 8)
        }
        // (107) 第 4 项①：与单曲卡同口径，卡宽撑满列宽。
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 8).fill(cardCream))
        .shadow(color: Color.black.opacity(0.35), radius: 10, x: 0, y: 5)
        .rotationEffect(.degrees(cardTilt(index)))
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onTapGesture { onOpenCollection(item) }
        // 入场：与单曲卡同口径（淡入 + 上移 stagger、系统弹簧）。
        .opacity(entered || index >= 12 ? 1 : 0)
        .offset(y: entered || index >= 12 ? 0 : 10)
        .animation(.spring(response: 0.35, dampingFraction: 0.85)
            .delay(Double(min(index, 12)) * 0.032), value: entered)
    }

    /// 专辑 = 「歌手 / 年份」；歌单 = 「创建者 / 播放量」。
    private func collectionSubtitle(_ item: SearchCollection) -> String {
        switch item.kind {
        case .album:
            if let year = item.year { return "\(item.ownerName) / \(year)" }
            return item.ownerName
        case .playlist:
            if let playCount = item.playCount {
                return "\(item.ownerName) / \(searchFormatPlayCount(playCount)) 次播放"
            }
            return item.ownerName
        }
    }

    // MARK: - 搜索执行

    private func submitSearch() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        submittedQuery = trimmed
        searchGeneration += 1
        isSearching = true
        isLoadingMore = false
        searchFailed = false
        entered = false
        let generation = searchGeneration
        Task { await performSearch(generation: generation, offset: 0) }
    }

    private func performSearch(generation: Int, offset: Int) async {
#if !STORE_EDITION
        // (108) 落痕：搜索发起（首面）时记聚合开关态。
        // (117) 耗时埋点：begin/done 与 fetchSongPage 的 req/
        // detail 段、聚合 qq/kg 段、land 落表行成套，下一包
        // 真机日志逐段读数（(116) 日志里搜索零耗时落痕）。
        let searchT0 = Date()
        if offset == 0 {
            Breadcrumbs.log("p108 search agg"
                + " qq=\(qqEnabled62 ? 1 : 0) kg=\(kugouEnabled62 ? 1 : 0)")
            Breadcrumbs.logSync("p117 search begin gen=\(generation)"
                + " qq=\(qqEnabled62 ? 1 : 0) kg=\(kugouEnabled62 ? 1 : 0)")
        }
        do {
            switch kind {
            case .song:
                if offset == 0 {
                    // (117) 并行化：QQ/酷狗聚合与网易云页同时
                    // 在飞（旧口径串行四段 req→detail→qq→kg，
                    // 总耗时为四段之和、结果三波落表）。网易云
                    // 先落地（呈现顺序与 total 口径不变），聚
                    // 合两路随后在合并点一次性并入（一波落表，
                    // 不再分两波 append 两度重排）。去重口径与
                    // 旧聚合一致：QQ 按曲 id、酷狗按标题+歌手
                    // （对网易云＋已并入的 QQ 一并去重）。
                    async let qqItems = fetchQQItems62()
                    async let kgItems = fetchKugouItems62()
                    let page = try await fetchSongPage(keywords: submittedQuery, offset: offset)
                    guard generation == searchGeneration else { return }
                    songs = page.items
                    totalCount = page.total
                    Breadcrumbs.logSync("p117 search land wave=ne"
                        + " n=\(page.items.count) total=\(page.total)"
                        + " ms=\(Int(Date().timeIntervalSince(searchT0) * 1000))")
                    let qq = await qqItems
                    let kgResult = await kgItems
                    guard generation == searchGeneration else { return }
                    var merged: [SongItem] = []
                    let knownIds = Set(songs.map { $0.track.id })
                    merged.append(contentsOf: qq.filter {
                        !knownIds.contains($0.track.id)
                    })
                    let knownKeys = Set((songs + merged).map {
                        "\($0.track.title.lowercased())|\($0.track.artist.lowercased())"
                    })
                    let kgFresh = kgResult.items.filter {
                        !knownKeys.contains(
                            "\($0.track.title.lowercased())|\($0.track.artist.lowercased())")
                    }
                    merged.append(contentsOf: kgFresh)
                    if !merged.isEmpty {
                        songs.append(contentsOf: merged)
                    }
                    // (108) 酷狗落痕口径保留：n = 去重后并入数
                    // （取数失败时不发本行、只留 kg failed 行）。
                    if kugouEnabled62 && kgResult.ok {
                        Breadcrumbs.log("p108 search agg kg n=\(kgFresh.count)")
                    }
                    Breadcrumbs.logSync("p117 search land wave=agg"
                        + " qq=\(qq.count) kg=\(kgFresh.count)"
                        + " total=\(songs.count)"
                        + " ms=\(Int(Date().timeIntervalSince(searchT0) * 1000))")
                } else {
                    let page = try await fetchSongPage(keywords: submittedQuery, offset: offset)
                    guard generation == searchGeneration else { return }
                    let known = Set(songs.map(\.id))
                    songs.append(contentsOf: page.items.filter { !known.contains($0.id) })
                    totalCount = page.total
                }
            case .album, .playlist:
                // (108) 恢复 (106)：专辑/歌单页签走网易云通路。
                let page = try await fetchCollectionPage(kind: kind, keywords: submittedQuery, offset: offset)
                guard generation == searchGeneration else { return }
                if offset == 0 {
                    collections = page.items
                } else {
                    let known = Set(collections.map(\.id))
                    collections.append(contentsOf: page.items.filter { !known.contains($0.id) })
                }
                totalCount = page.total
            }
            hasSearched = true
            searchFailed = false
            if offset == 0 {
                // 结果落地后放行入场动画。
                Task {
                    try? await Task.sleep(nanoseconds: 30_000_000)
                    if generation == searchGeneration { entered = true }
                }
            }
        } catch {
            guard generation == searchGeneration else { return }
            if offset == 0 {
                searchFailed = true
                hasSearched = true
                songs = []
                collections = []
                totalCount = 0
            }
        }
        if generation == searchGeneration {
            isSearching = false
            isLoadingMore = false
            if offset == 0 {
                Breadcrumbs.logSync("p117 search done gen=\(generation)"
                    + " ms=\(Int(Date().timeIntervalSince(searchT0) * 1000))"
                    + " n=\(kind == .song ? songs.count : collections.count)"
                    + " failed=\(searchFailed ? 1 : 0)")
            }
        }
#else
        // v1.9 搜索换源：Apple Music Catalog＋资料库＋本地
        // 三源（StoreSearch19），结果形状与页面语义不变。
        guard offset == 0 else {
            isSearching = false
            isLoadingMore = false
            return
        }
        let term = submittedQuery
        switch kind {
        case .song:
            let tracks = await StoreSearch19.searchSongs(term: term)
            guard generation == searchGeneration else { return }
            songs = tracks.map {
                SongItem(track: $0, isUnavailable: false, hasVideo: false)
            }
            totalCount = songs.count
        case .album, .playlist:
            let items = await StoreSearch19.searchCollections(
                term: term, album: kind == .album)
            guard generation == searchGeneration else { return }
            collections = items
            totalCount = items.count
        }
        hasSearched = true
        searchFailed = false
        isSearching = false
        isLoadingMore = false
        Task {
            try? await Task.sleep(nanoseconds: 30_000_000)
            if generation == searchGeneration { entered = true }
        }
        Breadcrumbs.log("store.search done kind=\(kind.label) "
            + "n=\(kind == .song ? songs.count : collections.count)")
#endif
    }

    /// (62) §3 来源聚合取数（首面、单曲页）：QQ 真发请求——
    /// 失败只记面包屑不塞假结果；酷狗按实测形状宽松解析
    /// （data.lists：FileHash/OriSongName/SingerName/
    /// AlbumName/Duration，2026-11-21 本机实测）。(108)
    /// 与 (106) 的口径差异：原聚合注记（曾含「后端未通」
    /// 类内部文案）不进界面、只进面包屑（(107) 第 4 项
    /// ④保留）。
    /// (117) 拆分：本组函数只取数＋解析＋分段计时，不碰结
    /// 果表；并入与去重在 performSearch 的合并点一次性做
    /// （与旧串行版口径一致：QQ 按曲 id、酷狗按标题+歌手）。
    /// 未启用/失败一律回空数组。
#if !STORE_EDITION
    private func fetchQQItems62() async -> [SongItem] {
        guard qqEnabled62 else { return [] }
        let segT0 = Date()
        do {
            let data = try await EdgeOneAPIClient.shared.searchRaw(
                provider: .qq, keywords: submittedQuery, limit: pageSize)
            // QQ 形状未实测核对：宽松解析 data.song.list，
            // 解不出即不并入（防假结果），只记面包屑。
            let items = Self.parseQQSearch62(data)
            Breadcrumbs.logSync("p117 search seg qq"
                + " ms=\(Int(Date().timeIntervalSince(segT0) * 1000))"
                + " n=\(items.count) ok=1")
            if items.isEmpty {
                Breadcrumbs.log("p108 search agg qq empty")
            } else {
                Breadcrumbs.log("p108 search agg qq n=\(items.count)")
            }
            return items
        } catch {
            Breadcrumbs.logSync("p117 search seg qq"
                + " ms=\(Int(Date().timeIntervalSince(segT0) * 1000)) ok=0")
            Breadcrumbs.log("p108 search agg qq failed")
            return []
        }
    }

    private func fetchKugouItems62() async -> (items: [SongItem], ok: Bool) {
        guard kugouEnabled62 else { return ([], true) }
        let segT0 = Date()
        do {
            let data = try await EdgeOneAPIClient.shared.searchRaw(
                provider: .kugou, keywords: submittedQuery, limit: pageSize)
            let items = Self.parseKugouSearch62(data)
            Breadcrumbs.logSync("p117 search seg kg"
                + " ms=\(Int(Date().timeIntervalSince(segT0) * 1000))"
                + " n=\(items.count) ok=1")
            return (items, true)
        } catch {
            Breadcrumbs.logSync("p117 search seg kg"
                + " ms=\(Int(Date().timeIntervalSince(segT0) * 1000)) ok=0")
            Breadcrumbs.log("p108 search agg kg failed")
            return ([], false)
        }
    }

    /// QQ 搜索宽松解析（形状未核对，QQMusicApi 常见形状
    /// data.song.list：songmid/name/singer[].name/albumname/
    /// interval）：解不出即空，调用方只记面包屑、不并入。
    private static func parseQQSearch62(_ data: Data) -> [SongItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataObj = root["data"] as? [String: Any],
              let song = dataObj["song"] as? [String: Any],
              let list = song["list"] as? [[String: Any]] else { return [] }
        return list.compactMap { entry in
            guard let mid = entry["songmid"] as? String, !mid.isEmpty else { return nil }
            let title = (entry["name"] as? String) ?? (entry["songname"] as? String) ?? ""
            guard !title.isEmpty else { return nil }
            let singers = (entry["singer"] as? [[String: Any]])?
                .compactMap { $0["name"] as? String } ?? []
            let duration = (entry["interval"] as? NSNumber)?.doubleValue ?? 0
            let track = FoliaTrack(
                id: "qq_\(mid)", sourceType: .qq, title: title,
                artist: singers.joined(separator: " / "),
                album: (entry["albumname"] as? String) ?? "",
                duration: duration, artworkURL: nil, fee: nil)
            return SongItem(track: track, isUnavailable: false, hasVideo: false)
        }
    }

    /// 酷狗搜索宽松解析（形状实测，见上）：解析不了即空。
    private static func parseKugouSearch62(_ data: Data) -> [SongItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataObj = root["data"] as? [String: Any],
              let lists = dataObj["lists"] as? [[String: Any]] else { return [] }
        return lists.compactMap { entry in
            guard let hash = entry["FileHash"] as? String, !hash.isEmpty else { return nil }
            let title = (entry["OriSongName"] as? String)
                ?? (entry["SongName"] as? String) ?? ""
            guard !title.isEmpty else { return nil }
            let artist = (entry["SingerName"] as? String) ?? ""
            let album = (entry["AlbumName"] as? String) ?? ""
            let duration = (entry["Duration"] as? NSNumber)?.doubleValue ?? 0
            let track = FoliaTrack(
                id: "kg_\(hash)", sourceType: .kugou, title: title,
                artist: artist, album: album, duration: duration,
                artworkURL: nil, fee: nil)
            return SongItem(track: track, isUnavailable: false, hasVideo: false)
        }
    }

    /// 单曲页（网易云）：走代理 /search 原始响应（要 status /
    /// mvid / songCount 做标签与分页，类型化 searchSongs 不带
    /// 这些字段），再用 /song/detail 批量补封面（/search 的
    /// album 不带 picUrl，只有 picId）。补封面失败则回退无封
    /// 面行，不整页失败。
    private func fetchSongPage(keywords: String, offset: Int) async throws -> (items: [SongItem], total: Int) {
        // (117) 分段计时：req = /search 往返＋解码，detail =
        // /song/detail 批量补封面往返（旧串行链的第 1、2 段）。
        let reqT0 = Date()
        let data = try await EdgeOneAPIClient.shared.requestData(
            provider: .netease,
            path: "/search",
            queryItems: [
                URLQueryItem(name: "keywords", value: keywords),
                URLQueryItem(name: "limit", value: "\(pageSize)"),
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "type", value: "\(SearchKind.song.apiType)")
            ]
        )
        let response = try JSONDecoder().decode(SearchSongResponse.self, from: data)
        let rawSongs = response.result?.songs ?? []
        Breadcrumbs.logSync("p117 search seg req"
            + " ms=\(Int(Date().timeIntervalSince(reqT0) * 1000))"
            + " off=\(offset) n=\(rawSongs.count)")

        var detailedById: [Int: FoliaTrack] = [:]
        if !rawSongs.isEmpty {
            let detT0 = Date()
            let detailed = try? await EdgeOneAPIClient.shared.fetchSongDetails(ids: rawSongs.map(\.id))
            Breadcrumbs.logSync("p117 search seg detail"
                + " ms=\(Int(Date().timeIntervalSince(detT0) * 1000))"
                + " n=\(detailed?.count ?? -1)")
            if let detailed {
                for track in detailed {
                    detailedById[searchNumericId(of: track)] = track
                }
            }
        }

        let items = rawSongs.map { raw in
            SongItem(
                track: detailedById[raw.id] ?? raw.toFoliaTrack(),
                isUnavailable: (raw.status ?? 0) < 0,
                hasVideo: (raw.mvid ?? 0) != 0
            )
        }
        return (items, response.result?.songCount ?? items.count)
    }

    /// 专辑 / 歌单页：代理 /search 的 type=10 / 1000（2026-11-16 实测支持，形状见 DTO）。
    private func fetchCollectionPage(kind: SearchKind, keywords: String, offset: Int) async throws -> (items: [SearchCollection], total: Int) {
        // (117) 集合页同样落一段计时，与单曲链对读。
        let collT0 = Date()
        let data = try await EdgeOneAPIClient.shared.requestData(
            provider: .netease,
            path: "/search",
            queryItems: [
                URLQueryItem(name: "keywords", value: keywords),
                URLQueryItem(name: "limit", value: "\(pageSize)"),
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "type", value: "\(kind.apiType)")
            ]
        )
        switch kind {
        case .album:
            let response = try JSONDecoder().decode(SearchAlbumResponse.self, from: data)
            let items = (response.result?.albums ?? []).map { album in
                SearchCollection(
                    id: album.id,
                    kind: .album,
                    name: album.name,
                    coverURL: album.picUrl.flatMap(searchSecureURL),
                    ownerName: album.artist?.name
                        ?? (album.artists ?? []).map(\.name).joined(separator: " / "),
                    year: album.publishTime.map(searchYear(fromEpochMilliseconds:)),
                    playCount: nil,
                    trackCount: album.size ?? 0
                )
            }
            Breadcrumbs.logSync("p117 search seg coll"
                + " ms=\(Int(Date().timeIntervalSince(collT0) * 1000))"
                + " kind=album n=\(items.count)")
            return (items, response.result?.albumCount ?? items.count)
        case .playlist:
            let response = try JSONDecoder().decode(SearchPlaylistResponse.self, from: data)
            let items = (response.result?.playlists ?? []).map { playlist in
                SearchCollection(
                    id: playlist.id,
                    kind: .playlist,
                    name: playlist.name,
                    coverURL: playlist.coverImgUrl.flatMap(searchSecureURL),
                    ownerName: playlist.creator?.nickname ?? "",
                    year: nil,
                    playCount: playlist.playCount,
                    trackCount: playlist.trackCount ?? 0
                )
            }
            Breadcrumbs.logSync("p117 search seg coll"
                + " ms=\(Int(Date().timeIntervalSince(collT0) * 1000))"
                + " kind=playlist n=\(items.count)")
            return (items, response.result?.playlistCount ?? items.count)
        case .song:
            // 单曲不走集合页（performSearch 已分流），到这里返回空页。
            return ([], 0)
        }
    }
#endif
}

/// 「收藏到歌单」弹层的 SwiftUI 挂载（(55) 工作流 F）：UIKit 本体
/// AddToPlaylistViewController 包一层导航控制器以 pageSheet 呈出
/// （系统下拉关闭 + 导航栏 ✕ 双通道），关闭后回搜索结果原位。
#if !STORE_EDITION
private struct AddToPlaylistSheet: UIViewControllerRepresentable {
    let track: FoliaTrack

    func makeUIViewController(context: Context) -> UINavigationController {
        UINavigationController(rootViewController: AddToPlaylistViewController(track: track))
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}
}

/// (110) 追加：旧「加载三形」（橙方块/黑圆/灰条）整组删除——
/// 加载态改用捂脸哭小猫 cat-live（歌单加载 P1 定版同口径，
/// 见 resultsArea 的 isSearching 分支），此处不留任何几何
/// 占位组件。

/// (112) 平台胶囊按压样式：按下 0.94 缩放、松手系统
/// 弹簧回弹（iOS 交互口径，与全 App 玻璃圆钮同语言）。
private struct ProviderCapsulePressStyle112: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7),
                       value: configuration.isPressed)
    }
}
#endif

// MARK: - 网易云 /search 原始响应 DTO（按 2026-11-16 实测形状；新旧键互为回退）

#if !STORE_EDITION
private struct SearchSongResponse: Decodable {
    let result: Result?
    struct Result: Decodable {
        let songs: [Song]?
        let songCount: Int?
    }
    struct Song: Decodable {
        let id: Int
        let name: String
        let duration: Int?
        let dt: Int?
        let artists: [Artist]?
        let ar: [Artist]?
        let album: Album?
        let al: Album?
        let status: Int?
        let mvid: Int?

        struct Artist: Decodable { let name: String }
        struct Album: Decodable {
            let name: String
            let picUrl: String?
        }

        func toFoliaTrack() -> FoliaTrack {
            let artistNames = (artists ?? ar ?? []).map(\.name).joined(separator: " / ")
            let albumInfo = album ?? al
            return FoliaTrack(
                id: "ncm_\(id)",
                sourceType: .netease,
                title: name,
                artist: artistNames.isEmpty ? "未知歌手" : artistNames,
                album: albumInfo?.name ?? "",
                duration: Double(duration ?? dt ?? 0) / 1000.0,
                artworkURL: albumInfo?.picUrl.flatMap(searchSecureURL)
            )
        }
    }
}

private struct SearchAlbumResponse: Decodable {
    let result: Result?
    struct Result: Decodable {
        let albums: [Album]?
        let albumCount: Int?
    }
    struct Album: Decodable {
        let id: Int
        let name: String
        let picUrl: String?
        let size: Int?
        let publishTime: Int?
        let artist: Artist?
        let artists: [Artist]?

        struct Artist: Decodable { let name: String }
    }
}

private struct SearchPlaylistResponse: Decodable {
    let result: Result?
    struct Result: Decodable {
        let playlists: [Playlist]?
        let playlistCount: Int?
    }
    struct Playlist: Decodable {
        let id: Int
        let name: String
        let coverImgUrl: String?
        let trackCount: Int?
        let playCount: Int?
        let creator: Creator?

        struct Creator: Decodable { let nickname: String }
    }
}
#endif

// MARK: - 小工具

/// http → https + URL 化（与 EdgeOneAPIClient 的归一化同口径）。
#if !STORE_EDITION
private func searchSecureURL(_ text: String) -> URL? {
    URL(string: text.replacingOccurrences(of: "http://", with: "https://"))
}

private func searchNumericId(of track: FoliaTrack) -> Int {
    Int(track.id.replacingOccurrences(of: "ncm_", with: "")) ?? -1
}

private func searchYear(fromEpochMilliseconds ms: Int) -> Int {
    Calendar.current.component(.year, from: Date(timeIntervalSince1970: Double(ms) / 1000.0))
}
#endif

/// mm:ss（与 SearchResultRow 的 formatDuration 同口径：四舍五入到秒）。
private func searchFormatDuration(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds > 0 else { return "0:00" }
    let total = Int(seconds.rounded())
    return String(format: "%d:%02d", total / 60, total % 60)
}

/// 播放量紧凑格式（万 / 亿，一位小数、去尾零）。
private func searchFormatPlayCount(_ count: Int) -> String {
    if count >= 100_000_000 {
        return searchTrimZero(Double(count) / 100_000_000) + "亿"
    }
    if count >= 10_000 {
        return searchTrimZero(Double(count) / 10_000) + "万"
    }
    return "\(count)"
}

private func searchTrimZero(_ value: Double) -> String {
    let text = String(format: "%.1f", value)
    return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
}

// MARK: - (110) 空态标记

/// (107) 的程序绘制近似（SearchEmptyAppIcon107 /
/// SearchAppNoteGlyph107）已于 (110) C5 退役：空态标记
/// 改用 AppIcon-1024 原图 imageset（AppIconMark110），
/// 见 voidState。
