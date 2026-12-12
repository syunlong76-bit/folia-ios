import UIKit

/// M1 阶段 3：墙布局（规格 v2.1 §4 + R5）。UICollectionView 只做
/// cell 复用容器；几何全部来自 WallGeometry（已与原版 TS 数值对齐）。
///
/// 索引命名空间（R5 冻结）：indexPath.item 只代表实例槽位（当前窗口
/// 的 instances 数组下标），不代表内容位置；内容由槽位映射到周期
/// 平铺中的实例。numberOfItems = instances.count（≤400）。
///
/// 实例计算不依赖数据源时序：refreshInstances() 由 VC 在输入变化
/// （数据到达/绕回/展开/尺寸变化）时显式调用，prepare() 只在输入
/// 指纹变化时重算——两条路都安全，数据源读到的永远是最新窗口。
///
/// 旋转冻结（3.7 (57) 工作流 A2）：旋转期间 VC 经
/// setRotationFrozen(true) 冻结本布局——shouldInvalidateLayout
/// 恒 false、refreshInstances 直接保留既有实例/属性（首算未完成
/// 时不冻，见彼处守卫）；旋转落地后 VC 解冻并 invalidateLayout
/// 一次收尾。指纹不含 bounds 原始 W/H、只含尺寸类别（见
/// sizeClass），纯旋转（W/H 互换）在转置安全线内不重算 lattice。
///
/// 相机模型：contentSize = 3×3 个单元（cell）的视图空间；初始
/// contentOffset 停在中心单元。worldOrigin 是视口左上角的世界坐标，
/// 属性帧 = (世界坐标 − worldOrigin) × scale + contentOffset——视觉
/// 位置与 contentOffset 相消，滚动时由 VC 的绕回逻辑成对调整
/// contentOffset 与 worldOrigin，画面不跳。
///
/// 滚动平移化（3.7 (58) 定稿③，DS Pro 对账）：(57) 前指纹含
/// worldOrigin，滚动每事件指纹必变 → 全量 layoutLattice 重算＋
/// ≤400 属性重建、间或 reloadData，是滚动卡顿的架构主因。(58)
/// 改为：缓存键剔除 worldOrigin（原点只决定帧平移、不决定实例
/// 集），实例集按（dataVersion=条目身份代指/计数/缩放/尺寸类别/
/// 展开态）缓存于 anchorOrigin；同键下滚动只按帧公式重建属性
/// 帧——全集帧恒为同一刚体平移，与「容器 transform 平移」等价
/// （UICollectionView 无可变换的内容容器，帧算术即其落点），
/// lattice 零重算、实例身份零变化。漂移（worldOrigin 相对锚点）
/// 超过缓存覆盖（cacheOverscan − 安全边距）且未展开时，同帧
/// rebase：以当前原点为新锚全量重算一次（计数落 wall.cache
/// rebase、逐秒入 wall.scroll）。展开态禁 rebase（展开卡须视觉
/// 静止、其相邻 tile 不回收——定稿口径）。缓存 overscan 自适应
/// 放大（2400 起、枚举触顶 400 则降档 1600/900）：实测密度下
/// （pitch=136、单元 9792×5440）周期平铺的真周期是整个单元、
/// 远大于 overscan，逐 tile 回收不成立，覆盖深度即回收上限，
/// 按定稿「按实际 lattice 密度核定、不许静默超限」落此实现；
/// 标准验收 fling（≥1200pt/s×1.5s ≈ 2300 世界单位）全程在
/// 2400 覆盖内、零 rebase。
///
/// 呈现通路纠正（3.7 (59) 工作流一，(58) 真机证伪）：(58) 注释
/// 曾断言「同键只重建 attributesCache、帧算术即平移落点」——
/// 真机录屏证伪：主页墙静止约 4.5s 后一次性瞬移。定案机制：
/// UICollectionView 对已可见 cell 的属性帧只在布局失效
/// （invalidateLayout）或 reloadData 时才重读；同键路径既不
/// 失效也不 reload（身份恒不变），attributesCache 写得再新也
/// 没人读——画面冻结，直到漂移超限触发 rebase＋身份变化＋
/// reloadData 才整屏跳到当前位。(57) 是靠指纹含 worldOrigin、
/// 每事件重算滑窗集、首/尾/计数频繁变化带来的频繁 reloadData
/// 掩盖了这一点（代价是每事件全量 lattice 的卡顿）。(59) 修
/// 法：帧重建照旧（零 lattice），呈现改由 VC 滚动回调在同键
/// 路径显式 invalidateLayout() 承担——CV 本回合布局pass重读
/// 全部可见属性帧、只换帧不重配 cell（无 reloadData、无图
/// 像重载），位移同帧上屏；身份变化路径仍走 reloadData。
final class WallLayout: UICollectionViewLayout {

    var totalEntries: Int = 0
    var metrics = WallMetrics()
    /// 相机 scale（按视口宽断点：<640 → 0.52、<1100 → 0.64、其余 0.76）。
    var cameraScale: Double = 0.52
    /// 视口左上角的世界坐标（CAMERA_HOME 起点 34, 80）。
    var worldOrigin = CGPoint(x: 34, y: 80)
    /// 当前展开的实例 id（nil = 无展开）。
    var expandedInstanceId: String?

    // MARK: - 世界缝（(85) 第 1 条，网页 seamPlan/bravaisFrame 同式）
    //
    /// 缝锚：块边界中线的世界 x（块宽 12×pitch、界线在块左
    /// 缘前半个 gap 处，见 seamBoundaryX85）；nil = 本墙无缝。
    /// 缝是世界的一部分：平移时随相机同速移动，实例帧在
    /// rebuildAttributes 里按锚分左右两半各自让开（砖尺寸
    /// 不变），与网页 getSeamSplitOffsets 同式。
    var seamAnchorX85: Double?
    /// 缝的目标开口（屏幕 pt）：主页/歌单书脊 64、歌单展
    /// 开档 300；宿主开合时逐帧补间写本值（0.36s 量级），
    /// 渲染宽由 seamGeometry85 按近边规则收窄（与网页
    /// getSeamGeometry 同式：room = 离近边距离 − 14 边距，
    /// 渲染宽 = min(目标开口, room×2)，出界即 0＝关闭）。
    var seamOpenWidth85: CGFloat = 0
    /// 缝总开关（宿主装配后置 true；有限队列墙恒 false）。
    var seamEnabled85 = false

    /// 块边界中线（网页 getSeamBoundaryX：index×块宽 −
    /// gap/2；块宽 = 12 列 × pitch）。
    static func seamBoundaryX85(column: Int, pitch: Double, gap: Double) -> Double {
        Double(column) * 12 * pitch - gap / 2
    }

    /// 缝的当前渲染几何（屏幕 pt）：screenX = 缝中线屏幕
    /// 位、width = 近边收窄后的实际开口、collapsed = 本应
    /// 开着却被挤没（宿主据此出侧边竖标签）、side = 缝中
    /// 线在视口中线哪侧（−1 左 / +1 右，标签贴边用）。
    func seamGeometry85() -> (screenX: CGFloat, width: CGFloat, collapsed: Bool, side: Int) {
        guard seamEnabled85, let anchor = seamAnchorX85,
              let collectionView, cameraScale > 0 else {
            return (0, 0, false, -1)
        }
        let extent = collectionView.bounds.width
        guard extent > 0 else { return (0, 0, false, -1) }
        let screenX = CGFloat(anchor - Double(worldOrigin.x)) * CGFloat(cameraScale)
        let room = min(screenX, extent - screenX) - 14
        let width = max(0, min(seamOpenWidth85, room * 2))
        return (screenX, width,
                seamOpenWidth85 > 1 && width < 2,
                screenX < extent / 2 ? -1 : 1)
    }

    /// 开缝规划（网页 blockSeamPlan/planOnAxis 同式）：在
    /// 当前相机附近的三个块边界里选「相机让位最小＋离视
    /// 口中线近」的一条，返回锚与让位后的目标 worldOrigin.x
    /// （相机只让到整条缝恰好入屏、距边 ≥14）。preferX 给
    /// 定时只用该界（仅相机让位）。
    func seamPlan85(openWidth: CGFloat, preferX: Double?)
        -> (anchor: Double, originX: CGFloat) {
        let pitch = metrics.pitch
        let gap = metrics.gap
        let blockSpan = 12 * pitch
        let extent = Double(collectionView?.bounds.width ?? 0)
        let scale = max(cameraScale, 0.01)
        let line = extent / 2
        let camera = Double(worldOrigin.x) + line / scale
        let base = Int(((camera + gap / 2) / blockSpan).rounded())
        let candidates: [Double]
        if let preferX {
            candidates = [preferX]
        } else {
            candidates = [base - 1, base, base + 1].map {
                Self.seamBoundaryX85(column: $0, pitch: pitch, gap: gap)
            }
        }
        let need = Double(openWidth) / 2 + 14
        var best: (at: Double, camera: Double, score: Double)?
        for at in candidates {
            let screen = line + (at - camera) * scale
            let fit = max(need, min(extent - need, screen))
            let nextCamera = at - (fit - line) / scale
            let shift = abs(nextCamera - camera) * scale
            let score = shift + abs(fit - line) * 0.15
            if best == nil || score < best!.score {
                best = (at, nextCamera, score)
            }
        }
        guard let best else { return (camera, worldOrigin.x) }
        return (best.at, CGFloat(best.camera - line / scale))
    }

    /// 有限队列模式（3.7 (71) Lattice 队列拼贴，port-spec 第一节）：
    /// true 时实例集走有限有序场——一曲一实例、无周期拷贝，窗口
    /// 集是内容↔窗口槽位映射（枚举按落位矩形与可见域求交裁剪、
    /// 支持 >400 首）。仅 QueueLatticeViewController 置 true；
    /// 主页墙/曲目墙恒 false，其指纹（dataVersion/计数/缩放/尺寸
    /// 类别/展开态、不含 worldOrigin）与 rebase 纪律一字不变。
    /// 播放头 currentIndex 严禁入本类：VC 只对受影响 tile 定向刷牌。
    /// (89)B b-wall-mosaic：每砖尺寸由均匀 1 格方砖改拼贴模板
    /// 跨度（finitePlacements：WallTables.templates[0] 的跨度序
    /// 循环分配＋行流式排布，宽/高 = n×pitch−gap 与主页墙同
    /// 源）；span 决定点就在本类的有限求解三函数（finitePlace-
    /// ments / finiteRect / computeFiniteInstanceSet），周期墙
    /// 求解（layoutLattice）一字未动。
    var finiteQueueMode = false
    /// 有限网格最近一次计算的列数/场矩形（VC 定位与相机钳制用）。
    private(set) var finiteColumns = 0
    private(set) var finiteFieldRect = WallRectD(x: 0, y: 0, width: 0, height: 0)
    /// 条目身份代指（(58)）：VC 在数据变更点（与 totalEntries
    /// 同批赋值处）递增；实例集缓存键据此失效——条目被替换
    /// （同计数换内容）时实例的 queueIndex→条目映射随之作废。
    var dataVersion: Int = 0

    private(set) var instances: [QueueInstance] = []
    private var attributesCache: [UICollectionViewLayoutAttributes] = []
    /// 实例集缓存键（(58)：不含 worldOrigin，见类头注）。
    private var lastKey: String?
    /// (72) 数据键（键中去掉尺寸类别的部分）：旋转只换尺寸
    /// 类别、数据未变时走同键覆盖判定复用实例集，不全量重
    /// 算（增量旋转，见 refreshInstances）。有限模式（队列
    /// 拼贴墙）的场随 viewSize 变，不走此复用、仍按全键。
    private var lastDataKey: String?
    /// (72) 滚动期 rebase 延迟旗：滚动中漂移超限只记待办、
    /// 纯平移呈现，停滚后由 flush 一次性补 rebase（(71) 日
    /// 志实证滚动大帧与 rebase/reload 同秒相撞）。
    private var pendingRebase = false
    private var rebaseFlushWork: DispatchWorkItem?
    private var lastDeferLogAt: TimeInterval = 0
    /// 当前实例集的锚点原点（计算该集时的 worldOrigin）。
    private var anchorOrigin = CGPoint(x: 34, y: 80)
    /// 当前实例集计算时用的 overscan（覆盖深度，世界单位）。
    private var cacheOverscan: Double = 900
    /// layoutLattice 全量重算累计次数（面包屑对账用，只增不减）。
    private(set) var latticeComputeCount = 0
    /// 同帧 rebase 累计次数（(58)：覆盖耗尽时的锚点重置）。
    private(set) var rebaseCount = 0
    /// 最近一次 refreshInstances 的实例身份（instanceId 序列）
    /// 是否变化；prepare() 驱动的变化由 VC 在旋转收尾等点位
    /// 经此旗标补读（滚动路径直接用 refreshInstances 返回值）。
    private(set) var lastIdentityChanged = false
    /// 旋转冻结（(57) A2）：true 时不失效、不重算，保留落定前
    /// 最后一套实例/属性供系统旋转动画变换呈现；(58) 起主页墙
    /// 与曲目墙都在 viewWillTransition 期间置位。
    private var isRotationFrozen = false

    func setRotationFrozen(_ frozen: Bool) {
        isRotationFrozen = frozen
    }

    var geometry: LatticeGeometry {
        WallGeometry.latticeGeometry(totalEntries: totalEntries, metrics: metrics)
    }

    /// 一个单元的视图尺寸（断点/scale 变化时 VC 据此重对齐 offset）。
    var cellViewSize: CGSize {
        if finiteQueueMode, let collectionView {
            let field = finitePlacements(viewSize: collectionView.bounds.size).field
            // 短队列场小于视口时单元按视口兜底：contentSize 恒
            // ≥bounds，折叠中心不被滚动视图的偏移钳制顶偏（场
            // 本身的居中由 VC 相机钳制负责，与单元尺寸无关）。
            return CGSize(width: max(field.width * cameraScale,
                                     Double(collectionView.bounds.width)),
                          height: max(field.height * cameraScale,
                                      Double(collectionView.bounds.height)))
        }
        return CGSize(width: geometry.cellWidth * cameraScale, height: geometry.cellHeight * cameraScale)
    }

    // MARK: - 有限队列场（(71)；(89)B 改拼贴模板跨度落位）

    /// (89)B b-wall-mosaic：有限模式的拼贴落位表（纯函数）——
    /// 内容下标 → 世界矩形。跨度序列复用主页墙同源模板表
    /// WallTables.templates[0]（网页 blockTemplates 变体 0 的
    /// 12 槽跨度序：3×2/6×4/3×2/3×2/3×4/4×4/2×2/3×2/2×2/
    /// 2×2/2×2/2×2，跨度只有 2/3/4/6 格组合），按内容下标
    /// 循环分配；排布为行流式（shelf）：行内自左向右放、放不
    /// 下换行、行高取行内最大 rows。砖宽 = cols×pitch−gap、
    /// 砖高 = rows×pitch−gap（与主页墙 buildInstance 同公式）。
    /// 行宽（格数）按场目标宽高比（视口世界宽高比、钳
    /// 0.45–2.4）由跨度总面积开方取整、下限 6（最大跨度）；
    /// 场 = 实际占用格的外缘（尾格不带 gap）。旋转时尺寸类别
    /// 变化触发重算、落位随新比重排。落位只依赖（计数, 视口
    /// 比）——finiteRect / finiteField / computeFinite-
    /// InstanceSet 三处共用同一张表，定位与相机钳制口径不变；
    /// 每次调用 O(计数)，队列量级下可忽略。
    private func finitePlacements(viewSize: CGSize)
        -> (rects: [WallRectD], field: WallRectD, rowCells: Int) {
        let count = max(0, totalEntries)
        let emptyField = WallRectD(x: 0, y: 0, width: 0, height: 0)
        guard count > 0 else { return ([], emptyField, 0) }
        let spans = WallTables.templates[0]
        var aspect = 1.0
        if viewSize.width > 0, viewSize.height > 0 {
            aspect = min(max(Double(viewSize.width / viewSize.height), 0.45), 2.4)
        }
        var totalArea = 0
        for i in 0..<count {
            let slot = spans[i % spans.count]
            totalArea += slot.cols * slot.rows
        }
        var rowCells = max(6, Int((Double(totalArea) * aspect).squareRoot().rounded(.up)))
        rowCells = min(rowCells, max(6, totalArea))
        let pitch = metrics.pitch
        var rects: [WallRectD] = []
        rects.reserveCapacity(count)
        var cursorX = 0
        var cursorY = 0
        var shelfRows = 0
        var fieldCellsW = 0
        for i in 0..<count {
            let slot = spans[i % spans.count]
            if cursorX > 0, cursorX + slot.cols > rowCells {
                cursorX = 0
                cursorY += shelfRows
                shelfRows = 0
            }
            rects.append(WallRectD(
                x: Double(cursorX) * pitch, y: Double(cursorY) * pitch,
                width: Double(slot.cols) * pitch - metrics.gap,
                height: Double(slot.rows) * pitch - metrics.gap))
            cursorX += slot.cols
            shelfRows = max(shelfRows, slot.rows)
            fieldCellsW = max(fieldCellsW, cursorX)
        }
        let field = WallRectD(
            x: 0, y: 0,
            width: Double(fieldCellsW) * pitch - metrics.gap,
            height: Double(cursorY + shelfRows) * pitch - metrics.gap)
        return (rects, field, rowCells)
    }

    /// 有限模式：给定视口尺寸下的场矩形（VC 相机钳制/首帧定心用，
    /// 不依赖实例集是否已算）。
    func finiteField(viewSize: CGSize) -> WallRectD {
        finitePlacements(viewSize: viewSize).field
    }

    /// 有限模式：内容下标 → 世界矩形（未入窗也算得出，供定位
    /// 当前曲换算目标原点）。(89)B 起矩形为该曲的拼贴落位
    /// （跨度随下标循环模板序），不再是均匀 1 格。
    func finiteRect(forIndex index: Int, viewSize: CGSize) -> WallRectD? {
        guard finiteQueueMode, index >= 0, index < totalEntries else { return nil }
        let placed = finitePlacements(viewSize: viewSize)
        guard index < placed.rects.count else { return nil }
        return placed.rects[index]
    }

    /// 有限模式展开块：原格中心放大为 2 pitch − gap 的方块、
    /// 钳进场内（场更小时居中溢出）。网页 Lattice 展开是原位
    /// 放大＋大阴影（port-spec 第一节），不做邻块让位重排。
    /// (89)B：拼贴砖最小跨度 2×2 本就 = 264²、其余更大——原
    /// 砖两维都已 ≥ 展开边时展开矩形即原砖（防 6×4 等大砖被
    /// 「展开」反缩到 264²）；展开通路/chrome 行为不变。
    static func finiteGrownRect(active: WallRectD, field: WallRectD,
                                metrics: WallMetrics) -> WallRectD {
        let side = 2 * metrics.pitch - metrics.gap
        if active.width >= side, active.height >= side { return active }
        var x = active.x + active.width / 2 - side / 2
        var y = active.y + active.height / 2 - side / 2
        if field.width >= side {
            x = min(max(x, field.x), field.x + field.width - side)
        } else {
            x = field.x + (field.width - side) / 2
        }
        if field.height >= side {
            y = min(max(y, field.y), field.y + field.height - side)
        } else {
            y = field.y + (field.height - side) / 2
        }
        return WallRectD(x: x, y: y, width: side, height: side)
    }

    override var collectionViewContentSize: CGSize {
        let cell = cellViewSize
        return CGSize(width: cell.width * 3, height: cell.height * 3)
    }

    /// 尺寸类别（(57) A2，指纹/失效判定共用口径）：不取 bounds
    /// 原始 W/H，取长/短边的量级分档（128pt 一档，与方向无关的
    /// 规范形）——纯旋转 W/H 互换类别不变；档内小幅尺寸变化的
    /// 世界量差 ≤128/cameraScale，远小于 layoutLattice 的
    /// overscan=900，旧实例集仍完整覆盖新可见域（仅 overscan
    /// 外缘的预取实例可不同、不可见）。转置安全线：长短边世界
    /// 量差 (long−short)/cameraScale ≤ overscan(900) 时转置复用
    /// 成立（14 Pro：(852−393)/0.52≈882 ≤ 900）；超线机型类别
    /// 带方向位，旋转时类别变化、落地重算一次（仍不在旋转
    /// 动画期间算，冻结口径不变）。
    private func sizeClass(for size: CGSize) -> String {
        let shortEdge = Double(min(size.width, size.height))
        let longEdge = Double(max(size.width, size.height))
        let shortBucket = Int(shortEdge / 128)
        let longBucket = Int(longEdge / 128)
        let extentWorld = (longEdge - shortEdge) / max(cameraScale, 0.01)
        if extentWorld <= 900 {
            return "u\(shortBucket)-\(longBucket)"
        }
        let orient = size.width >= size.height ? "L" : "P"
        return "\(orient)\(shortBucket)-\(longBucket)"
    }

    /// 实例集缓存键（(58)）：只含决定「窗口里有哪些实例」的
    /// 输入——条目身份（dataVersion）/计数/缩放/尺寸类别/展开
    /// 态。**不含 worldOrigin**：原点只决定帧平移、不决定集
    /// （(57) 前含原点，滚动每事件必变、全量重算，定稿③主因）。
    private func cacheKey() -> String {
        guard let collectionView else { return "" }
        return [dataVersion, totalEntries].map { "\($0)" }.joined(separator: "|")
            + "|" + "\(cameraScale)"
            + "#" + sizeClass(for: collectionView.bounds.size)
            + "#" + (expandedInstanceId ?? "-")
    }

    /// (72) 数据键：cacheKey 去掉尺寸类别——旋转（纯尺寸变）
    /// 时数据键不变，refreshInstances 据此走覆盖复用而非全量
    /// 重算；数据/缩放/展开任一变，数据键变、照旧全量。
    private func cacheDataKey() -> String {
        [dataVersion, totalEntries].map { "\($0)" }.joined(separator: "|")
            + "|" + "\(cameraScale)"
            + "#" + (expandedInstanceId ?? "-")
    }

    /// (72) 可见世界窗是否仍被当前实例集完整覆盖（实例并集
    /// 矩形 ⊇ 可见窗）：漂移超限只是代理量，覆盖实测说了算
    /// ——覆盖仍足时旋转/滚动都不必 rebase，只前移锚点。
    /// (113) §五落痕探针：覆盖判定只读出口（内部判定函数
    /// 本体不外露，VC 侧 p113 playlist rot 落痕经此读）。
    func coverageProbe113() -> Bool {
        visibleRectCoveredByInstances()
    }

    private func visibleRectCoveredByInstances() -> Bool {        guard let collectionView, !instances.isEmpty else { return false }
        var minX = Double.greatestFiniteMagnitude
        var minY = Double.greatestFiniteMagnitude
        var maxX = -Double.greatestFiniteMagnitude
        var maxY = -Double.greatestFiniteMagnitude
        for instance in instances {
            minX = min(minX, instance.rect.x)
            minY = min(minY, instance.rect.y)
            maxX = max(maxX, instance.rect.x + instance.rect.width)
            maxY = max(maxY, instance.rect.y + instance.rect.height)
        }
        let visX = Double(worldOrigin.x)
        let visY = Double(worldOrigin.y)
        let visW = Double(collectionView.bounds.width) / max(cameraScale, 0.01)
        let visH = Double(collectionView.bounds.height) / max(cameraScale, 0.01)
        return minX <= visX && minY <= visY
            && maxX >= visX + visW && maxY >= visY + visH
    }

    /// (72) 停滚补 rebase：滚动期延迟的 rebase 在此结清——
    /// 仍在滚动则顺延再查；停稳后跑一次 refreshInstances
    /// （内部走覆盖判定/rebase 本路），身份变了由本布局直
    /// 接 reloadData（与 VC 在滚动回调里的处理同款）。
    private func scheduleRebaseFlush() {
        rebaseFlushWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.pendingRebase,
                  let collectionView = self.collectionView else { return }
            if collectionView.isDragging || collectionView.isDecelerating
                || collectionView.isTracking {
                self.scheduleRebaseFlush()
                return
            }
            self.pendingRebase = false
            if self.refreshInstances() {
                collectionView.reloadData()
            } else {
                self.invalidateLayout()
            }
        }
        rebaseFlushWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private var expandedRects: [String: WallRectD] = [:]

    /// 以给定锚点全量计算实例集（自适应 overscan：2400 起，
    /// 枚举触顶 maxRenderedInstances 时 layoutLattice 按行主序
    /// 截断、覆盖变不对称，降档 1600/900 重试；900 档触顶与
    /// (57) 前行为一致、接受）。每次调用 latticeComputeCount+1。
    private func computeInstanceSet(anchor: CGPoint)
        -> (list: [QueueInstance], rects: [String: WallRectD], overscan: Double) {
        if finiteQueueMode { return computeFiniteInstanceSet(anchor: anchor) }
        guard let collectionView else { return ([], [:], 900) }
        let viewSize = collectionView.bounds.size
        var overscan = 2400.0
        while true {
            latticeComputeCount += 1
            let worldBounds = WallRectD(
                x: Double(anchor.x), y: Double(anchor.y),
                width: Double(viewSize.width) / cameraScale,
                height: Double(viewSize.height) / cameraScale
            )
            let list = WallGeometry.layoutLattice(
                geometry: geometry, totalEntries: totalEntries,
                bounds: worldBounds, overscan: overscan, metrics: metrics
            )
            if list.count >= WallGeometry.maxRenderedInstances, overscan > 900 {
                overscan = overscan == 2400 ? 1600 : 900
                continue
            }
            var rects: [String: WallRectD] = [:]
            if let expandedId = expandedInstanceId,
               let active = list.first(where: { $0.instanceId == expandedId }) {
                rects = WallGeometry.layoutExpandedBlock(
                    geometry: geometry, totalEntries: totalEntries,
                    active: active, metrics: metrics
                )
            }
            return (list, rects, overscan)
        }
    }

    /// 按当前实例集与当前 worldOrigin/contentOffset 重建属性
    /// 帧（≤400 个矩形映射，纯算术）。滚动同键路径只走这里：
    /// 全集帧相对上一帧恒为同一刚体平移（帧公式对 worldOrigin
    /// 与 contentOffset 均线性），即定稿③的「平移」步。
    private func rebuildAttributes() {
        guard let collectionView else { attributesCache = []; return }
        let offset = collectionView.contentOffset
        // (85) 第 1 条：缝分裂偏移（网页 getSeamSplitOffsets
        // 同式）——渲染开口 width、pad = (gap/2)×scale×
        // min(1, width/16)；实例按其渲染矩形中心在锚左/右
        // 各让 ∓(width/2+pad) 屏幕 pt。只动帧、不动实例集
        // 与世界坐标（定位/预取等世界逻辑零感知）；开口为
        // 0（出界/折叠）时偏移恒 0、两半自动合拢。
        let seam85 = seamGeometry85()
        let seamPad85 = seam85.width > 0
            ? CGFloat(metrics.gap / 2) * CGFloat(cameraScale)
                * min(1, seam85.width / 16) : 0
        let seamLeft85 = -seam85.width / 2 - seamPad85
        let seamRight85 = seam85.width / 2 + seamPad85
        attributesCache = instances.enumerated().map { index, instance in
            let rect = expandedRects[instance.instanceId] ?? instance.rect
            var frameX = (rect.x - Double(worldOrigin.x)) * cameraScale + Double(offset.x)
            if seam85.width > 0, let anchor = seamAnchorX85 {
                frameX += Double(rect.x + rect.width / 2 < anchor
                    ? seamLeft85 : seamRight85)
            }
            let attrs = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: index, section: 0))
            attrs.frame = CGRect(
                x: frameX,
                y: (rect.y - Double(worldOrigin.y)) * cameraScale + Double(offset.y),
                width: rect.width * cameraScale,
                height: rect.height * cameraScale
            )
            attrs.zIndex = (instance.instanceId == expandedInstanceId) ? 1 : 0
            return attrs
        }
    }

    /// 有限队列模式的实例集（(71)）：窗口 = 锚点可见域 ±overscan
    /// （port-spec OVERSCAN 500；枚举触顶 400 时降档 300/150）。
    /// (89)B：砖尺寸不一后枚举不再是格索引算术——改为遍历
    /// finitePlacements 落位表、按矩形与可见域求交裁剪（落位
    /// 表本身 O(计数)，枚举同阶；千首队列仍同价量级）。展开
    /// 块走原位放大矩形。
    private func computeFiniteInstanceSet(anchor: CGPoint)
        -> (list: [QueueInstance], rects: [String: WallRectD], overscan: Double) {
        guard let collectionView, totalEntries > 0 else {
            finiteColumns = 0
            finiteFieldRect = WallRectD(x: 0, y: 0, width: 0, height: 0)
            return ([], [:], 500)
        }
        let viewSize = collectionView.bounds.size
        let placed = finitePlacements(viewSize: viewSize)
        finiteColumns = placed.rowCells
        finiteFieldRect = placed.field
        let viewWorld = WallRectD(
            x: Double(anchor.x), y: Double(anchor.y),
            width: Double(viewSize.width) / cameraScale,
            height: Double(viewSize.height) / cameraScale)
        var overscan = 500.0
        while true {
            latticeComputeCount += 1
            let view = WallRectD(
                x: viewWorld.x - overscan, y: viewWorld.y - overscan,
                width: viewWorld.width + overscan * 2,
                height: viewWorld.height + overscan * 2)
            let pitch = metrics.pitch
            var list: [QueueInstance] = []
            for (index, rect) in placed.rects.enumerated() {
                guard rect.overlaps(view) else { continue }
                list.append(QueueInstance(
                    instanceId: "q\(index)", queueIndex: index,
                    cellSlot: index,
                    repeatX: Int(rect.x / pitch), repeatY: Int(rect.y / pitch),
                    rect: rect))
                if list.count >= WallGeometry.maxRenderedInstances { break }
            }
            if list.count >= WallGeometry.maxRenderedInstances, overscan > 150 {
                overscan = overscan == 500 ? 300 : 150
                continue
            }
            var rects: [String: WallRectD] = [:]
            if let expandedId = expandedInstanceId,
               let active = list.first(where: { $0.instanceId == expandedId }) {
                rects[expandedId] = Self.finiteGrownRect(
                    active: active.rect, field: placed.field, metrics: metrics)
            }
            return (list, rects, overscan)
        }
    }

    /// 刷新实例集。返回实例身份（instanceId 序列）本次是否
    /// 变化——VC 据此决定 reloadData（身份不变不许 reload：
    /// 下标→实例映射仍成立、帧已由本方法更新；但帧更新只是
    /// 写进 attributesCache，VC 在同键滚动路径还须
    /// invalidateLayout 让 CV 重读上屏，见类头 (59) 注）。
    /// 三条路径：
    /// 键变 → 全量重算（数据/类别/展开/缩放事件，非滚动期）；
    /// 同键但漂移超覆盖 → 同帧 rebase（全量重算到新锚，展开
    /// 态把展开实例钉进新集，rebaseCount+1）；同键其余 → 纯帧平移（零 lattice
    /// 重算、零身份变化）。数据源计数与实例集的同步由 VC 在
    /// 身份变化点调 reloadData 保证。
    @discardableResult
    /// (99) 第 2 条：版式补切/互换提交时的坐标系原子结算——
    /// 锚点原点与当前 worldOrigin 一次对齐（drift 归零）、待办
    /// rebase 清零并取消其 flush 任务、按当前原点重建属性帧。
    /// 补切后第一下滚动不再从「实例集锚在旧原点、相机已在新
    /// 原点」的错位态起步（(98) 真机 redo 后 origin 失控飞出
    /// 的前置条件之一）。只移锚点基准、不动实例集身份，调用
    /// 方不得据此 reloadData。
    func settleAnchor99() {
        rebaseFlushWork?.cancel()
        rebaseFlushWork = nil
        pendingRebase = false
        anchorOrigin = worldOrigin
        rebuildAttributes()
        lastIdentityChanged = false
    }

    func refreshInstances() -> Bool {
        guard let collectionView, totalEntries > 0 else {
            let changed = !instances.isEmpty
            instances = []
            attributesCache = []
            expandedRects = [:]
            lastKey = nil
            lastDataKey = nil
            lastIdentityChanged = changed
            return changed
        }
        // 旋转冻结（(57) A2）：保留既有实例/属性整套不动，等
        // 落地解冻后的一次 invalidate 收尾。首算守卫：lastKey
        // 为 nil（冷启首排/数据清零后）时不冻——首排必算，不许
        // 被冻结误挡成空墙。
        if isRotationFrozen, lastKey != nil {
            lastIdentityChanged = false
            return false
        }
        let key = cacheKey()
        let dataKey = cacheDataKey()
        // (72) 增量旋转：键变但数据键不变（纯尺寸类别变，
        // 典型为旋转）且非有限模式 → 不全量重算，落到下方
        // 同键路径走覆盖判定（覆盖足只平移、不足才 rebase）。
        let sizeOnlyChange = key != lastKey && dataKey == lastDataKey
            && !finiteQueueMode
        if key != lastKey && !sizeOnlyChange {
            let oldIds = instances.map(\.instanceId)
            let result = computeInstanceSet(anchor: worldOrigin)
            instances = result.list
            expandedRects = result.rects
            anchorOrigin = worldOrigin
            cacheOverscan = result.overscan
            lastKey = key
            lastDataKey = dataKey
            Breadcrumbs.log("wall.cache compute overscan=\(Int(result.overscan)) instances=\(result.list.count)")
            rebuildAttributes()
            let changed = oldIds != instances.map(\.instanceId)
            lastIdentityChanged = changed
            return changed
        }
        lastKey = key
        // 同键：覆盖检查。漂移 = 当前原点相对锚点的位移；缓存
        // 集覆盖锚点可见窗 ±cacheOverscan，留 120 世界单位安
        // 全边距（布局查询rect 恒为可见域本身，边距只防浮点
        // 与档内尺寸微差）。展开态原禁 rebase（怕展开块凭空
        // 消失），但 (61) 真机黑页定因于此：展开后继续平移、
        // 漂移超覆盖时实例集永不重算，可见区落到实例窗外只
        // 剩边缘一条带。(62) 尾波第 2 组改：展开态同样
        // rebase，展开实例不在新集内时按其世界矩形强制钉入
        // 并重算 expandedRects——展开块世界位置固定，钉入不
        // 改变呈现位（不变式见下段）。
        // 呈现位不变式（(59) 代码级保证）：rebase 只换锚点与
        // 实例集，不写 worldOrigin、不写 contentOffset；而属
        // 性帧是（tile 世界矩形, worldOrigin, contentOffset）
        // 的纯函数（见 rebuildAttributes），故 rebase 前后同
        // 时在集内的 tile 帧逐位相同、屏幕位置不动；当前可见
        // tile 恒在新锚可见窗 ±900（最小 overscan 档）之内，
        // 必留集内——rebase 只增删不可见的预取实例，绝不移动
        // 任何可见内容。身份变化引发的 reloadData 因此只是换
        // 数据源映射，不是视觉跳变。
        let driftX = abs(worldOrigin.x - anchorOrigin.x)
        let driftY = abs(worldOrigin.y - anchorOrigin.y)
        let limit = CGFloat(cacheOverscan - 120)
        logRenderAudit(driftX: driftX, driftY: driftY, limit: limit)
        // (114) 第 9 条根修：覆盖优先于漂移代理量。旧制只有
        // 漂移超限才进下方分支查覆盖——窗口形状变化（旋转
        // 宽高互换、尺寸类别不变、scale 滞留）时漂移可以为
        // 零而覆盖已经穿底，实例集形状与当前窗口脱节的状
        // 态因此能在静态页永久滞留（(113) 真机竖屏截图：
        // 卡片只占顶部约 45%、下半屏纯黑，探针却报
        // covered=1——覆盖判定读的也是同一套旧窗口）。改
        // 为同键路径每次先实测覆盖（并集矩形判定，≤400
        // 个矩形、代价可忽略），未覆盖即进重算分支，与漂
        // 移超限同路。有限模式场本身可小于窗口、并集判定
        // 不适用，维持旧口径。
        let coveredNow114 = finiteQueueMode
            || visibleRectCoveredByInstances()
        if driftX > limit || driftY > limit || !coveredNow114 {
            // 仍有覆盖时延后漂移维护。越界则当次补齐，避免等到停滚。
            let scrolling = collectionView.isDragging || collectionView.isDecelerating
                || collectionView.isTracking
            if scrolling && coveredNow114 {
                if !pendingRebase {
                    pendingRebase = true
                    scheduleRebaseFlush()
                }
                let now = CACurrentMediaTime()
                if now - lastDeferLogAt >= 1 {
                    lastDeferLogAt = now
                    Breadcrumbs.log("wall.rebase.dfr drift=\(Int(max(driftX, driftY)))")
                }
                rebuildAttributes()
                lastIdentityChanged = false
                return false
            }
            // (72) 覆盖实测优先于漂移代理量：实例集仍完整覆
            // 盖可见窗（旋转后常见）时不重算，只前移锚点把
            // 漂移基准归零——旋转落地不再整墙重算 252 实例。
            if coveredNow114 && (!finiteQueueMode || visibleRectCoveredByInstances()) {
                anchorOrigin = worldOrigin
                rebuildAttributes()
                lastIdentityChanged = false
                return false
            }
            let started = CACurrentMediaTime()
            rebaseFlushWork?.cancel()
            rebaseFlushWork = nil
            pendingRebase = false
            let oldIds = instances.map(\.instanceId)
            let result = computeInstanceSet(anchor: worldOrigin)
            var newList = result.list
            var newRects = result.rects
            // (62) 尾波第 2 组：展开实例钉入新集（其世界矩形
            // 在旧集里取，展开块位置本就固定）；已在新集内时
            // computeInstanceSet 已算好 expandedRects，不重复。
            if let expandedId = expandedInstanceId,
               !newList.contains(where: { $0.instanceId == expandedId }),
               let pinned = instances.first(where: { $0.instanceId == expandedId }) {
                newList.append(pinned)
                if finiteQueueMode {
                    // (71) 有限模式：展开矩形走原位放大，不走周期
                    // 块让位表（layoutExpandedBlock 是平铺几何专用）。
                    newRects = [expandedId: Self.finiteGrownRect(
                        active: pinned.rect, field: finiteFieldRect, metrics: metrics)]
                } else {
                    newRects = WallGeometry.layoutExpandedBlock(
                        geometry: geometry, totalEntries: totalEntries,
                        active: pinned, metrics: metrics)
                }
                Breadcrumbs.log("wall.cache rebase pin expanded=\(expandedId)")
            }
            instances = newList
            expandedRects = newRects
            anchorOrigin = worldOrigin
            cacheOverscan = result.overscan
            rebaseCount += 1
            Breadcrumbs.log("wall.cache rebase n=\(rebaseCount) overscan=\(Int(result.overscan)) instances=\(newList.count)")
            rebuildAttributes()
            let changed = oldIds != instances.map(\.instanceId)
            lastIdentityChanged = changed
            if !finiteQueueMode {
                let elapsed = Int((CACurrentMediaTime() - started) * 1000)
                Breadcrumbs.log("wall.cover scrolling=\(scrolling ? 1 : 0) before=0"
                    + " after=\(visibleRectCoveredByInstances() ? 1 : 0)"
                    + " changed=\(changed ? 1 : 0) rebaseMs=\(elapsed)")
            }
            return changed
        }
        rebuildAttributes()
        lastIdentityChanged = false
        return false
    }

    private var lastRenderAuditAt: TimeInterval = 0

    /// (62) 尾波第 2 组：歌单黑页判别面包屑——同键路径节流
    /// 1s 一行。复现时 drift 超 limit 且 visible 只剩个位数即
    /// 候选 1（展开态禁 rebase 旧机制）坐实；drift 小而黑页
    /// 则是候选 2（属性帧 offset 错位），offset 一并记下对照。
    private func logRenderAudit(driftX: CGFloat, driftY: CGFloat, limit: CGFloat) {
        let now = CACurrentMediaTime()
        guard now - lastRenderAuditAt >= 1 else { return }
        lastRenderAuditAt = now
        let offset = collectionView?.contentOffset ?? .zero
        Breadcrumbs.log("wall.render.audit expanded=\(expandedInstanceId != nil ? 1 : 0)"
            + " drift=\(Int(max(driftX, driftY))) limit=\(Int(limit))"
            + " instances=\(instances.count) visible=\(collectionView?.visibleCells.count ?? -1)"
            + " origin=\(Int(worldOrigin.x)),\(Int(worldOrigin.y))"
            + " offset=\(Int(offset.x)),\(Int(offset.y))")
    }

    override func prepare() {
        super.prepare()
        refreshInstances()
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        attributesCache.filter { $0.frame.intersects(rect) }
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard indexPath.item >= 0, indexPath.item < attributesCache.count else { return nil }
        return attributesCache[indexPath.item]
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        // 旋转冻结期恒不失效（(57) A2）：旋转动画的每一中间
        // bounds 都不许触发 prepare/全量重算，落地由 VC 解冻后
        // 显式 invalidateLayout 一次收尾。
        if isRotationFrozen { return false }
        guard let collectionView else { return true }
        // 仅尺寸类别变化才失效：滚动只改 origin（类别不变）——
        // 滚动路径的属性刷新由 VC 折叠逻辑显式调
        // refreshInstances 承担（offset 恒钉中心单元、帧公式不
        // 依赖 bounds），此处不失效不丢帧；档内尺寸微调同理，
        // 覆盖论证见 sizeClass。
        return sizeClass(for: newBounds.size) != sizeClass(for: collectionView.bounds.size)
    }
}

/// 滚动帧统计（3.7 (58) 定稿③）：逐秒汇总面包屑 wall.scroll——
/// 帧间隔 p95/p99/max、hitch（>16.7ms）占比、scrollViewDidScroll
/// 单次耗时 max、窗口内 lattice 重算/rebase/reloadData 增量、
/// 身份变化旗标。VC 在滚动回调里 noteScrollActivity 喂入（首
/// 次喂入启动 CADisplayLink 与统计窗）；末次活动 2s 后冲刷尾
/// 窗并自停。基线口径：(57) 无此面包屑，其同口径基线为「每滚
/// 动事件 lattice 重算 1 次、reloadData 随身份变化间或」——
/// (58) 真机判读以本行 lattice=0（滚动窗内）/reload ≤1 次每
/// 10s 与 p99 ≤ max(16.7ms, 基线p99/2) 的绝对线为准（见交付
/// 报告判读指南）。
/// 平移连续性采样（3.7 (59) 工作流一）：同窗另落一行
/// wall.pan——窗口内 pan 事件数与折叠位移增量（屏幕点，
/// |dx|/|dy| 分轴累计）。折叠位移即本秒内经帧公式＋
/// invalidateLayout 实际呈现的内容位移：持续拖动时应逐秒
/// 都有 events>0 且位移平滑累积；(58) 的故障形态（事件在
/// 记、画面冻结后瞬移）在本行呈「多秒位移记账正常但
/// wall.scroll 的 max 间隔巨大」之外，更直接的对照是真机
/// 录屏——本行与 wall.scroll 同秒对读，证位移连续非阶梯。
final class WallScrollMetrics: NSObject {

    private let wallName: String
    private weak var layout: WallLayout?
    private var displayLink: CADisplayLink?
    private var lastTickTimestamp: CFTimeInterval = 0
    private var windowStart: CFTimeInterval = 0
    private var intervalsMs: [Double] = []
    private var didScrollMaxMs: Double = 0
    private var reloadCount = 0
    private var identityChangedInWindow = false
    private var latticeAtWindowStart = 0
    private var rebaseAtWindowStart = 0
    private var lastActivityAt: CFTimeInterval = 0
    private var active = false
    /// 平移采样（(59)）：窗口内 pan 事件数与折叠位移增量
    /// （屏幕点，分轴绝对值累计），随 flush 与 wall.scroll
    /// 同批落 wall.pan 并清零。
    private var panEventCount = 0
    private var panAbsDx: Double = 0
    private var panAbsDy: Double = 0
    /// (84) 第 4 条量测：窗口内滚动速度峰值（pt/s，按相邻
    /// noteScrollActivity 的位移/间隔折算）——wall.hit84 带
    /// pkV 与 fling 标记（峰值 >1500pt/s 记 fling=1），保
    /// 证判读时能把「猛滑窗」与温和窗分开（(83) 判读盲区：
    /// 抓到的四窗全是温和窗、主页墙猛滑窗缺席）。
    private var lastNoteAt84: CFTimeInterval = 0
    private var peakSpeed84: Double = 0
    /// (84) pf84 全局快照去重（两面墙 metrics 共用：入队数
    /// 未变不重复落行）。
    private static var lastPf84Enq = -1
    /// (86) pf86 全局快照去重（任一细分计数变化才落行）。
    private static var lastPf86Key = ""

    init(wallName: String) {
        self.wallName = wallName
        super.init()
    }

    /// 滚动回调每次调：登记活动与本次回调耗时；首次调启动
    /// 统计窗（快照 lattice/rebase 计数为窗口基线）。panDelta
    /// 是本次回调折叠的位移（屏幕点，offset 复位前的值）——
    /// (59) 起计入 wall.pan 采样（窗口未启动时也先累计，首
    /// 次喂入启动窗口后不清零、本窗一并落账）。
    func noteScrollActivity(layout: WallLayout, didScrollMs: Double, panDelta: CGPoint) {
        let now = CACurrentMediaTime()
        lastActivityAt = now
        if didScrollMs > didScrollMaxMs { didScrollMaxMs = didScrollMs }
        panEventCount += 1
        panAbsDx += abs(Double(panDelta.x))
        panAbsDy += abs(Double(panDelta.y))
        // (84) 速度峰值采样（相邻回调间隔折算）。
        if lastNoteAt84 > 0 {
            let dt = now - lastNoteAt84
            if dt > 0.001 {
                let speed = hypot(Double(panDelta.x), Double(panDelta.y)) / dt
                if speed > peakSpeed84 { peakSpeed84 = speed }
            }
        }
        lastNoteAt84 = now
        guard !active else { return }
        active = true
        self.layout = layout
        windowStart = now
        latticeAtWindowStart = layout.latticeComputeCount
        rebaseAtWindowStart = layout.rebaseCount
        intervalsMs = []
        lastTickTimestamp = 0
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    /// 滚动路径上的 reloadData 计数（数据到达等非滚动期
    /// reload 不经此口、不计）。
    func noteReloadData() {
        if active { reloadCount += 1 }
    }

    /// 滚动窗内发生过实例身份变化（refreshInstances 返回 true）。
    func noteIdentityChanged() {
        if active { identityChangedInWindow = true }
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        if lastTickTimestamp > 0 {
            intervalsMs.append((now - lastTickTimestamp) * 1000)
        }
        lastTickTimestamp = now
        if now - windowStart >= 1.0 {
            flush()
        }
        if now - lastActivityAt > 2.0 {
            if now - windowStart >= 0.5, !intervalsMs.isEmpty {
                flush()
            }
            displayLink?.invalidate()
            displayLink = nil
            active = false
        }
    }

    private func flush() {
        guard let layout else { return }
        let sorted = intervalsMs.sorted()
        func pct(_ p: Double) -> Double {
            guard !sorted.isEmpty else { return 0 }
            let idx = min(sorted.count - 1, Int((p * Double(sorted.count)).rounded(.up)))
            return sorted[idx]
        }
        let hitch = intervalsMs.isEmpty
            ? 0
            : Double(intervalsMs.filter { $0 > 16.7 }.count) / Double(intervalsMs.count) * 100
        Breadcrumbs.log("wall.scroll wall=\(wallName)"
            + " didScrollMax=\(Self.fmt(didScrollMaxMs))ms"
            + " p95=\(Self.fmt(pct(0.95)))ms p99=\(Self.fmt(pct(0.99)))ms"
            + " max=\(Self.fmt(sorted.last ?? 0))ms"
            + " hitch=\(Self.fmt(hitch))%"
            + " lattice=\(layout.latticeComputeCount - latticeAtWindowStart)"
            + " rebase=\(layout.rebaseCount - rebaseAtWindowStart)"
            + " reload=\(reloadCount)"
            + " identityChanged=\(identityChangedInWindow ? 1 : 0)")
        Breadcrumbs.log("wall.pan wall=\(wallName)"
            + " events=\(panEventCount)"
            + " dx=\(Self.fmt(panAbsDx))"
            + " dy=\(Self.fmt(panAbsDy))")
        // (78) 第 6 条：砖面占位计数同秒冲刷（与 wall.scroll
        // /wall.dec78 对读，判读口径见 NativeCoverLoader）。
        if let tile = WallTileStats78.take() {
            Breadcrumbs.log("wall.tile78 wall=\(wallName)"
                + " img=\(tile.sync) phimg=\(tile.phImg)"
                + " blank=\(tile.blank)")
            // (82) 第 1 条见证：同窗加载器命中增量＋砖空白
            // 数——验收口径 blank 趋零、hit 占比显著高于
            // (81) 会话的 2%。
            let stats = NativeCoverLoader.shared.takeStatsDelta82()
            Breadcrumbs.log("wall.ph82 wall=\(wallName)"
                + " hit=\(stats.hit) miss=\(stats.miss)"
                + " blank=\(tile.blank)")
            // (83) 第 1 条取证：同窗补解码队列深度（在途任
            // 务 fly／正在解码 dec）＋主线程帧耗时（本窗
            // max 与 didScrollMax）——快滑黑屏下轮判读三
            // 分流：fly 高＝任务排队、dec 高＝解码堵、都低
            // 而 fmax 高＝主线程绘制堵。只取证不改逻辑。
            let depth83 = NativeCoverLoader.shared.loadDepth83()
            Breadcrumbs.log("wall.q83 wall=\(wallName)"
                + " fly=\(depth83.fly) dec=\(depth83.dec)"
                + " fmax=\(Self.fmt(sorted.last ?? 0))ms"
                + " did=\(Self.fmt(didScrollMaxMs))ms")
            // (83) 黑屏定案④：命中率口径改 cell 同步命中
            // （tile78 的 img 口径：配置瞬间同步出真图的砖
            // 占比）——ph82 的 loader 口径按「发出的请求」
            // 计、异步回填也算 hit，结构性高估砖面真实到
            // 图率（(82) 窗 tile 同步命中仅 29% 而 loader
            // 口径读数高得多），自本版起判读以 hit83 为准、
            // ph82 只留作管线侧参考。
            let tot83 = tile.sync + tile.phImg + tile.blank
            if tot83 > 0 {
                Breadcrumbs.log("wall.hit83 wall=\(wallName)"
                    + " rate=\(tile.sync * 100 / tot83)"
                    + " sync=\(tile.sync) tot=\(tot83)")
            }
        }
        // (84) 第 4 条量测：分墙 hit 口径窗——两面墙各自成
        // 窗（take84 按墙取，不再被另一面墙的冲刷领走），
        // 带滚动速度峰值与 fling 标记，主页墙猛滑必有窗。
        if let tile84 = WallTileStats78.take84(wall: wallName) {
            let tot84 = tile84.sync + tile84.phImg + tile84.blank
            if tot84 > 0 {
                Breadcrumbs.log("wall.hit84 wall=\(wallName)"
                    + " rate=\(tile84.sync * 100 / tot84)"
                    + " sync=\(tile84.sync) tot=\(tot84)"
                    + " pkv=\(Int(peakSpeed84))"
                    + " fling=\(peakSpeed84 > 1500 ? 1 : 0)")
            }
        }
        // (84) pf84 转化见证：预取入队键被 configure 真实
        // 命中的比例（累计口径，入队数变化时才落行）。
        let pf84 = NativeCoverLoader.shared.takePf84()
        if pf84.enq > 0, pf84.enq != Self.lastPf84Enq {
            Self.lastPf84Enq = pf84.enq
            Breadcrumbs.log("pf84 enq=\(pf84.enq) conv=\(pf84.conv)"
                + " rate=\(pf84.conv * 100 / pf84.enq) drp=\(pf84.drp)")
        }
        // (86) 第 8 条：pf86 丢弃原因细分（与 pf84 同冲刷
        // 点，任一计数变化才落行）。
        let pf86 = NativeCoverLoader.shared.takePf86()
        let pf86Key = "\(pf86.cap)/\(pf86.dup)/\(pf86.nourl)/\(pf86.cached)"
        if pf86Key != Self.lastPf86Key {
            Self.lastPf86Key = pf86Key
            Breadcrumbs.log("pf86 cap=\(pf86.cap) dup=\(pf86.dup)"
                + " nourl=\(pf86.nourl) cached=\(pf86.cached)")
        }
        // (84) dec84 见证：各优先级网络槽等待最大值＋解码
        // 闸峰值（与 (83) dec78 wait 最大 1922ms 对照）。
        let wallName84 = wallName
        Task {
            let d84 = await NativeCoverLoader.shared.takeDec84()
            if d84.vis + d84.pre + d84.warm + d84.dqpk > 0 {
                Breadcrumbs.log("wall.dec84 wall=\(wallName84)"
                    + " wv=\(d84.vis) wp=\(d84.pre) ww=\(d84.warm)"
                    + " dqpk=\(d84.dqpk)")
            }
        }
        // (79) 第 3 条：请求发起链同秒冲刷——cfg 与 req
        // 的差＝没发出请求的配置数，noURL 单列早退因。
        if let req = WallTileStats78.takeReq79() {
            Breadcrumbs.log("wall.req79 wall=\(wallName)"
                + " cfg=\(req.cfg) req=\(req.req)"
                + " nourl=\(req.noURL)")
        }
        windowStart = CACurrentMediaTime()
        intervalsMs = []
        didScrollMaxMs = 0
        reloadCount = 0
        identityChangedInWindow = false
        latticeAtWindowStart = layout.latticeComputeCount
        rebaseAtWindowStart = layout.rebaseCount
        panEventCount = 0
        panAbsDx = 0
        panAbsDy = 0
        peakSpeed84 = 0
        lastNoteAt84 = 0
    }

    private static func fmt(_ v: Double) -> String {
        String(format: "%.1f", v)
    }
}
