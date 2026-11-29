import UIKit

/// (101) 第 1 项：歌单页排版构图定版数值（样板 Space
/// ge-dan-ye-pai-ban-yang-ban 的最终 CSS 即规格蓝本，逐项
/// 对应移植；与原生现状冲突处以样板为准）。
/// - 缝宽：竖屏窄屏（maxW ≤ 520）132；横屏宽屏（minW ≥
///   640）252；其余 clamp(132, 48vw, 330)。（(106) 覆盖：
///   样板 v9 定版竖屏 188，原 (101) 的 148 作废；原生 120
///   书脊档自 (106) 起歌单页不再使用——缝只在网格视图以
///   展开档常驻，其余视图无缝。）（(107) 第 7 项覆盖：
///   竖屏 188→132 改窄，横屏 252 不变；clamp 下限同步
///   188→132，不许大于竖屏定版。）
/// - 内容头：标题 20 粗 / 总数 15。
/// - 网格：2 列（内容宽 ≥ 560 时 3 列）、行距 20 / 列距
///   14、封面圆角 18、卡名 15/600、歌手 13。
/// - 列表行：min 高 72、序号宽 26、缩略图 54 圆角 10、行
///   名 16、歌手 13.5、爱心/加号钮 40。
/// - 拍立得卡：#f4f1ea、圆角 6、内距 8/8/12、奇偶旋转
///   ∓1.1°、封面圆角 3。
/// - 胶囊台：高 88（窄屏 84，已由 MiniBarQuickRowView
///   .expandedBarHeight=84 单源承接）、圆角 高/2、碟 58
///   （窄 46）、歌名 16.5/700、歌手 13.5、控制钮 46 毛玻
///   璃（主钮 54）、进度条左右内缩 26、高 3、填充金
///   #f5c95e、花朵点 17。
/// - 竖屏开缝两行紧凑：左 = 缝宽+8、右 8、高 120、圆角
///   30、碟 36、控制行整行 space-between、内容底距 150。
enum PlaylistLayout101 {

    /// 书脊（收起）档：样板未描绘，原生既有 120 保留。
    static let seamSpineWidth: CGFloat = 120

    /// 展开档缝宽（样板 .app{--seam} 媒体查询三档；
    /// (106) v9 定版：竖屏 188 / 横屏 252；
    /// (107) 第 7 项：竖屏改窄 132、横屏 252 不变）。
    /// (110) C：Miller (108) 点名「132 仍太宽，须与主页缝
    /// 等宽」——改走主页缝宽档单源（SeamState85
    /// .homeSeamWideWidth110＝120），横竖屏同值（主页缝本
    /// 身不分朝向）；旧三档分叉退役。缝内排版由母版缝视
    /// 图按 bounds 宽自适应（成组分布 distributesGroups107
    /// 随宽收口），台左锚 seamW+8 随本值自动跟随。
    static func seamExpandedWidth(viewWidth: CGFloat,
                                  viewHeight: CGFloat) -> CGFloat {
        SeamState85.homeSeamWideWidth110
    }

    /// 内容头字号。
    static let contentTitleFont: CGFloat = 20
    static let contentCountFont: CGFloat = 15

    /// 网格。
    static let gridRowGap: CGFloat = 20
    static let gridColumnGap: CGFloat = 14
    static let gridCoverCorner: CGFloat = 18
    static func gridColumns(contentWidth: CGFloat) -> Int {
        contentWidth >= 560 ? 3 : 2
    }

    /// 列表行。
    static let listRowMinHeight: CGFloat = 72
    static let listIndexWidth: CGFloat = 26
    static let listThumbSize: CGFloat = 54
    static let listThumbCorner: CGFloat = 10

    /// 拍立得卡。
    static let polaroidPaper = UIColor(red: 0xF4 / 255, green: 0xF1 / 255,
                                       blue: 0xEA / 255, alpha: 1)
    static let polaroidCorner: CGFloat = 6
    static let polaroidCoverCorner: CGFloat = 3
    static let polaroidTiltDegrees: CGFloat = 1.1

    /// 胶囊台进度填充金（样板 .fill 渐变起色）。
    static let progressGold = UIColor(red: 0xF5 / 255, green: 0xC9 / 255,
                                      blue: 0x5E / 255, alpha: 1)

    /// 竖屏开缝两行紧凑排布是否成立（样板 body.seam-open
    /// 且竖屏媒体查询）。
    static func capsuleTwoRowActive(viewWidth: CGFloat,
                                    viewHeight: CGFloat,
                                    seamExpanded: Bool) -> Bool {
        seamExpanded && viewWidth <= 520 && viewHeight >= viewWidth
    }
    static let capsuleTwoRowHeight: CGFloat = 120
    static let capsuleTwoRowCorner: CGFloat = 30
    static let capsuleTwoRowCoverSize: CGFloat = 36
    static let capsuleTwoRowContentBottom: CGFloat = 150
    /// 两行排：上行（封面/歌名）中心偏移、下行（控制钮整
    /// 行）中心偏移（相对台中心）。
    static let capsuleRowTopOffset: CGFloat = -27
    static let capsuleRowBottomOffset: CGFloat = 25

    // MARK: (106) 歌单页顶行与样式菜单（样板 v9 定版）

    /// 顶行：左歌单名 17/600＋计数 13（纯文字无底）；右
    /// 搜索/样式两钮 40×40 裸字形（字形 21＋投影）。
    static let topTitleFont: CGFloat = 17
    static let topCountFont: CGFloat = 13
    static let topButtonSide: CGFloat = 40
    static let topButtonGlyph: CGFloat = 21
    static let topInset: CGFloat = 12
    static let topOffsetY: CGFloat = 10

    /// 样式菜单：宽 176、内距 6、圆角 18、行高 44（字形
    /// 20＋名 15）、选中行白 0.13 底＋600 字重。
    static let styleMenuWidth: CGFloat = 176
    static let styleMenuPadding: CGFloat = 6
    static let styleMenuCorner: CGFloat = 18
    static let styleMenuRowHeight: CGFloat = 44
    static let styleMenuRowCorner: CGFloat = 12
    static let styleMenuGlyph: CGFloat = 20
    static let styleMenuFont: CGFloat = 15
    /// 菜单顶距（安全区顶起算，样板 58）。(107) 第 3 项
    /// 覆盖：菜单锚样式图标正下方——图标顶偏移 2＋高 40
    /// ＝底边 42，下留 6 → 48。
    static let styleMenuTop: CGFloat = 48

    // MARK: (107) 歌单线四项数值

    /// 顶行底边（安全区顶起算）：样式/搜索钮顶偏移 2＋
    /// 高 40 ＝ 42。顶行收起位移与列表顶 inset 共用此源。
    static let topBarHeight: CGFloat = 42
    /// (107) 第 1 项：列表内容顶 inset（安全区相对）＝顶
    /// 行底边 42＋呼吸 8，静止在顶时首行不被顶行压住。
    static let listContentTopInset: CGFloat = 50
    /// (107) 第 1 项：顶行随滚动收起的行程（位移达此值
    /// 全隐；回顶随位移反向展开，松手近端弹簧吸附）。
    static let listBarHideDistance: CGFloat = 56

    /// (107) 第 2 项：拍立得纵向密排网格——侧距 16、列
    /// 距 12、行距 14；列数按目标卡宽 118 推（竖屏 393
    /// → 3 列、卡宽 ≈112，一屏 ≥6 张）。
    static let polaroidGridSideInset: CGFloat = 16
    static let polaroidGridColumnGap: CGFloat = 12
    static let polaroidGridRowGap: CGFloat = 14
    static let polaroidCardTargetWidth: CGFloat = 118
    /// 拍立得纸面内距：上/左/右 8、底 12（(101) 定版
    /// 8/8/12）；题注（名 16＋间 3＋歌手 13）落在封面
    /// 下、纸面下沿内，封面与题注间 5。
    static let polaroidInset: CGFloat = 8
    static let polaroidBottomInset: CGFloat = 12
    static let polaroidCaptionGap: CGFloat = 5
    static let polaroidTitleHeight: CGFloat = 16
    static let polaroidArtistHeight: CGFloat = 13
    /// 卡高＝上距 8＋封面（宽−16）＋题注间 5＋名 16＋
    /// 间 3＋歌手 13＋底距 12 ＝ 卡宽＋41。
    static func polaroidCardHeight(cardWidth: CGFloat) -> CGFloat {
        polaroidInset + (cardWidth - polaroidInset * 2)
            + polaroidCaptionGap + polaroidTitleHeight + 3
            + polaroidArtistHeight + polaroidBottomInset
    }
}
