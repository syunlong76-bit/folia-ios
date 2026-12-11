#if STORE_EDITION
import Foundation

/// 商店版封面墙几何（v1.10 原创重写，Miller 2026-12-11 22:02 令）。
///
/// 名称：拼贴墙（Mosaic Wall），替代原作命名。
/// 算法为本项目自研的「种子切分拼贴」：每块面板（12×8 格）
/// 由面板坐标播种的确定性伪随机递归切分（guillotine split）
/// 切成 12 片不规则矩形，叶最小 2×2 格；相邻面板种子不同，
/// 拼贴纹样不重复。展开时被点卡放大到 6×6 并靠最近角，
/// 其余 7 片在剩余 L 形区域内以同一切分法重排。
/// 不使用 Folia 的模板表/让位表/定向反射数据与代码；
/// 对外类型与函数签名与墙布局层既有调用保持兼容
/// （WallMetrics/WallRectD/QueueInstance/LatticeGeometry/
/// WallGeometry），内测版仍走原 Core/Wall 实现，零变化。

struct WallMetrics: Equatable {
    var cellSize: Double = 128
    var gap: Double = 0 // v1.11 A版无缝
    var pitch: Double { cellSize + gap }
}

struct WallRectD: Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var left: Double { x }
    var right: Double { x + width }
    var top: Double { y }
    var bottom: Double { y + height }
    func overlaps(_ other: WallRectD) -> Bool {
        left < other.right && right > other.left
            && top < other.bottom && bottom > other.top
    }
}

struct QueueInstance: Equatable {
    let instanceId: String
    let queueIndex: Int
    let cellSlot: Int
    let repeatX: Int
    let repeatY: Int
    let rect: WallRectD
}

struct LatticeGeometry: Equatable {
    let blocksPerRow: Int
    let blockRows: Int
    let cellSlots: Int
    let cellWidth: Double
    let cellHeight: Double
    let blockWidth: Double
    let blockHeight: Double
}

struct BlockSlot: Equatable {
    let x: Int
    let y: Int
    let cols: Int
    let rows: Int
}

/// 有限队列墙跨度序（自研切分面板的叶跨度，替代原模板表引用）。
enum WallTables {
    static let templates: [[BlockSlot]] = [
        MosaicWall.panelSlots(column: 0, row: 0)
    ]
}

enum WallGeometry {
    static let blockCols = 12
    static let blockRows = 8
    static let slotsPerBlock = 8
    static let maxRenderedInstances = 400

    static func floorDiv(_ a: Int, _ b: Int) -> Int {
        let q = a / b
        return (a % b != 0 && ((a < 0) != (b < 0))) ? q - 1 : q
    }

    static func latticeGeometry(totalEntries: Int,
                                metrics: WallMetrics) -> LatticeGeometry {
        let pitch = metrics.pitch
        let blockWidth = Double(blockCols) * pitch
        let blockHeight = Double(blockRows) * pitch
        let panels = max(1, Int(ceil(Double(max(0, totalEntries))
                                     / Double(slotsPerBlock))))
        // 面板排布：目标宽高比约 1.9 的近方阵，纯算术取整。
        let perRow = panels <= 1 ? 1
            : max(1, Int((Double(panels) * 1.9
                          * Double(blockRows) / Double(blockCols))
                         .squareRoot().rounded()))
        let rows = Int(ceil(Double(panels) / Double(perRow)))
        return LatticeGeometry(
            blocksPerRow: perRow, blockRows: rows,
            cellSlots: perRow * rows * slotsPerBlock,
            cellWidth: Double(perRow) * blockWidth,
            cellHeight: Double(rows) * blockHeight,
            blockWidth: blockWidth, blockHeight: blockHeight)
    }

    static func buildInstance(geometry: LatticeGeometry, totalEntries: Int,
                              absoluteColumn: Int, absoluteRow: Int,
                              slotIndex: Int,
                              metrics: WallMetrics) -> QueueInstance {
        let repeatX = floorDiv(absoluteColumn, geometry.blocksPerRow)
        let repeatY = floorDiv(absoluteRow, geometry.blockRows)
        let localColumn = absoluteColumn - repeatX * geometry.blocksPerRow
        let localRow = absoluteRow - repeatY * geometry.blockRows
        let cellSlot = (localRow * geometry.blocksPerRow + localColumn)
            * slotsPerBlock + slotIndex
        let slot = MosaicWall.panelSlots(column: localColumn,
                                         row: localRow)[slotIndex]
        let pitch = metrics.pitch
        let rect = WallRectD(
            x: Double(repeatX) * geometry.cellWidth
                + Double(localColumn) * geometry.blockWidth
                + Double(slot.x) * pitch,
            y: Double(repeatY) * geometry.cellHeight
                + Double(localRow) * geometry.blockHeight
                + Double(slot.y) * pitch,
            width: Double(slot.cols) * pitch - metrics.gap,
            height: Double(slot.rows) * pitch - metrics.gap)
        return QueueInstance(
            instanceId: "\(cellSlot):\(repeatX):\(repeatY)",
            queueIndex: totalEntries > 0 ? cellSlot % totalEntries : 0,
            cellSlot: cellSlot, repeatX: repeatX, repeatY: repeatY,
            rect: rect)
    }

    static func instanceBlock(geometry: LatticeGeometry,
                              instance: QueueInstance)
        -> (column: Int, row: Int, slotIndex: Int) {
        let panelInCell = instance.cellSlot / slotsPerBlock
        return (column: instance.repeatX * geometry.blocksPerRow
                    + panelInCell % geometry.blocksPerRow,
                row: instance.repeatY * geometry.blockRows
                    + panelInCell / geometry.blocksPerRow,
                slotIndex: instance.cellSlot % slotsPerBlock)
    }

    static func layoutLattice(geometry: LatticeGeometry, totalEntries: Int,
                              bounds: WallRectD, overscan: Double,
                              metrics: WallMetrics) -> [QueueInstance] {
        guard totalEntries > 0, geometry.blockWidth > 0,
              geometry.blockHeight > 0 else { return [] }
        let view = WallRectD(x: bounds.x - overscan,
                             y: bounds.y - overscan,
                             width: bounds.width + overscan * 2,
                             height: bounds.height + overscan * 2)
        let fromColumn = Int((view.left / geometry.blockWidth).rounded(.down))
        let toColumn = Int((view.right / geometry.blockWidth).rounded(.down))
        let fromRow = Int((view.top / geometry.blockHeight).rounded(.down))
        let toRow = Int((view.bottom / geometry.blockHeight).rounded(.down))
        guard fromRow <= toRow, fromColumn <= toColumn else { return [] }
        var result: [QueueInstance] = []
        for row in fromRow...toRow {
            for column in fromColumn...toColumn {
                for slotIndex in 0..<slotsPerBlock {
                    let instance = buildInstance(
                        geometry: geometry, totalEntries: totalEntries,
                        absoluteColumn: column, absoluteRow: row,
                        slotIndex: slotIndex, metrics: metrics)
                    if instance.rect.overlaps(view) {
                        result.append(instance)
                        if result.count >= maxRenderedInstances {
                            return result
                        }
                    }
                }
            }
        }
        return result
    }

    static func layoutExpandedBlock(geometry: LatticeGeometry,
                                    totalEntries: Int,
                                    active: QueueInstance,
                                    metrics: WallMetrics)
        -> [String: WallRectD] {
        var result: [String: WallRectD] = [:]
        guard totalEntries > 0 else { return result }
        let block = instanceBlock(geometry: geometry, instance: active)
        let localColumn = block.column
            - active.repeatX * geometry.blocksPerRow
        let localRow = block.row - active.repeatY * geometry.blockRows
        let slots = MosaicWall.expandedSlots(column: localColumn,
                                             row: localRow,
                                             expanded: block.slotIndex)
        let pitch = metrics.pitch
        let originX = Double(active.repeatX) * geometry.cellWidth
            + Double(localColumn) * geometry.blockWidth
        let originY = Double(active.repeatY) * geometry.cellHeight
            + Double(localRow) * geometry.blockHeight
        let panelInCell = localRow * geometry.blocksPerRow + localColumn
        for slotIndex in 0..<slotsPerBlock {
            let slot = slots[slotIndex]
            let cellSlot = panelInCell * slotsPerBlock + slotIndex
            result["\(cellSlot):\(active.repeatX):\(active.repeatY)"] =
                WallRectD(x: originX + Double(slot.x) * pitch,
                          y: originY + Double(slot.y) * pitch,
                          width: Double(slot.cols) * pitch - metrics.gap,
                          height: Double(slot.rows) * pitch - metrics.gap)
        }
        return result
    }

    static func locateNearestInstance(geometry: LatticeGeometry,
                                      totalEntries: Int, queueIndex: Int,
                                      pointX: Double, pointY: Double,
                                      metrics: WallMetrics)
        -> QueueInstance? {
        guard totalEntries > 0, queueIndex >= 0,
              queueIndex < totalEntries else { return nil }
        var best: QueueInstance?
        var bestDistance = Double.infinity
        var cellSlot = queueIndex
        while cellSlot < geometry.cellSlots {
            let panelInCell = cellSlot / slotsPerBlock
            let localColumn = panelInCell % geometry.blocksPerRow
            let localRow = panelInCell / geometry.blocksPerRow
            let slotIndex = cellSlot % slotsPerBlock
            let base = buildInstance(
                geometry: geometry, totalEntries: totalEntries,
                absoluteColumn: localColumn, absoluteRow: localRow,
                slotIndex: slotIndex, metrics: metrics)
            let repeatX = Int(((pointX - base.rect.x - base.rect.width / 2)
                               / geometry.cellWidth + 0.5).rounded(.down))
            let repeatY = Int(((pointY - base.rect.y - base.rect.height / 2)
                               / geometry.cellHeight + 0.5).rounded(.down))
            let candidate = buildInstance(
                geometry: geometry, totalEntries: totalEntries,
                absoluteColumn: repeatX * geometry.blocksPerRow + localColumn,
                absoluteRow: repeatY * geometry.blockRows + localRow,
                slotIndex: slotIndex, metrics: metrics)
            let dx = candidate.rect.x + candidate.rect.width / 2 - pointX
            let dy = candidate.rect.y + candidate.rect.height / 2 - pointY
            let distance = dx * dx + dy * dy
            if distance < bestDistance {
                bestDistance = distance
                best = candidate
            }
            cellSlot += totalEntries
        }
        return best
    }
}

/// 种子切分拼贴本体。确定性：同面板坐标恒同纹样，
/// 无状态、无缓存，单面板切分 O(叶数)，性能与查表同级。
enum MosaicWall {
    static let panelCols = 12
    static let panelRows = 8
    static let leafCount = 8
    private static let minLeaf = 2

    /// xorshift64* 确定性伪随机，种子由面板坐标混合。
    private struct Rng {
        var state: UInt64
        mutating func next() -> UInt64 {
            state ^= state >> 12
            state ^= state << 25
            state ^= state >> 27
            return state &* 0x2545F4914F6CDD1D
        }
        mutating func below(_ n: Int) -> Int {
            n <= 1 ? 0 : Int(next() % UInt64(n))
        }
    }

    private static func rng(column: Int, row: Int,
                            salt: UInt64) -> Rng {
        var s = UInt64(bitPattern: Int64(column &* 0x9E3779B1))
            ^ UInt64(bitPattern: Int64(row &* 0x85EBCA6B)) ^ salt
        if s == 0 { s = 0x9E3779B97F4A7C15 }
        var r = Rng(state: s)
        _ = r.next(); _ = r.next()
        return r
    }

    /// 区域能否容纳 count 片最小叶（每片至少 2×2）。
    private static func fits(_ w: Int, _ h: Int, _ count: Int) -> Bool {
        w >= minLeaf && h >= minLeaf && w * h >= minLeaf * minLeaf * count
            && max(w / minLeaf, 1) * max(h / minLeaf, 1) >= count
    }

    /// 递归切分：把矩形切成 count 片，追加到 out。
    private static func split(x: Int, y: Int, w: Int, h: Int,
                              count: Int, rng: inout Rng,
                              out: inout [BlockSlot]) {
        if count <= 1 {
            out.append(BlockSlot(x: x, y: y, cols: w, rows: h))
            return
        }
        // 候选切法：方向 × 切位 × 左片数，全部可行者随机取一。
        var options: [(vertical: Bool, cut: Int, leftCount: Int)] = []
        if w >= minLeaf * 2 {
            for cut in minLeaf...(w - minLeaf) {
                for left in 1..<count
                where fits(cut, h, left) && fits(w - cut, h, count - left) {
                    options.append((true, cut, left))
                }
            }
        }
        if h >= minLeaf * 2 {
            for cut in minLeaf...(h - minLeaf) {
                for left in 1..<count
                where fits(w, cut, left) && fits(w, h - cut, count - left) {
                    options.append((false, cut, left))
                }
            }
        }
        guard !options.isEmpty else {
            // 理论不可达（fits 守卫）；兜底整片返回防崩。
            out.append(BlockSlot(x: x, y: y, cols: w, rows: h))
            return
        }
        // 偏好切出大小悬殊的片，拼贴感更强：按面积比加权抽样
        // 近似——随机抽 4 个候选，取悬殊度最高者。
        var pick = options[rng.below(options.count)]
        var pickScore = -1.0
        for _ in 0..<4 {
            let o = options[rng.below(options.count)]
            let leftArea = o.vertical ? o.cut * h : w * o.cut
            let total = w * h
            let share = Double(leftArea) / Double(total)
            let countShare = Double(o.leftCount) / Double(count)
            let score = abs(share - countShare)
            if score > pickScore { pickScore = score; pick = o }
        }
        if pick.vertical {
            split(x: x, y: y, w: pick.cut, h: h,
                  count: pick.leftCount, rng: &rng, out: &out)
            split(x: x + pick.cut, y: y, w: w - pick.cut, h: h,
                  count: count - pick.leftCount, rng: &rng, out: &out)
        } else {
            split(x: x, y: y, w: w, h: pick.cut,
                  count: pick.leftCount, rng: &rng, out: &out)
            split(x: x, y: y + pick.cut, w: w, h: h - pick.cut,
                  count: count - pick.leftCount, rng: &rng, out: &out)
        }
    }

    /// 面板 8 片拼贴 A 大封面主导（Miller 2026-12-12 定版）：
    /// 主封面占面板六成宽、小封面环绕、无缝；相邻面板镜像
    /// 主封面左右，纹样不单调。下标即槽位序，首片恒主封面。
    static func panelSlots(column: Int, row: Int) -> [BlockSlot] {
        let base = [
            BlockSlot(x: 0, y: 0, cols: 7, rows: 5),
            BlockSlot(x: 7, y: 0, cols: 5, rows: 2),
            BlockSlot(x: 7, y: 2, cols: 5, rows: 3),
            BlockSlot(x: 0, y: 5, cols: 3, rows: 3),
            BlockSlot(x: 3, y: 5, cols: 2, rows: 3),
            BlockSlot(x: 5, y: 5, cols: 2, rows: 3),
            BlockSlot(x: 7, y: 5, cols: 3, rows: 3),
            BlockSlot(x: 10, y: 5, cols: 2, rows: 3),
        ]
        if (column + row) % 2 == 0 { return base }
        return base.map {
            BlockSlot(x: panelCols - $0.x - $0.cols, y: $0.y,
                      cols: $0.cols, rows: $0.rows)
        }
    }

    /// 展开态：被点片 6×6 靠最近角，其余 7 片切分剩余区域。
    /// 剩余区域 = 侧条（6×8，5 片）＋底/顶条（6×2，2 片）。
    static func expandedSlots(column: Int, row: Int,
                              expanded: Int) -> [BlockSlot] {
        let base = panelSlots(column: column, row: row)
        let focus = base[expanded]
        let leftSide = focus.x + focus.cols / 2 < panelCols / 2
        let topSide = focus.y + focus.rows / 2 < panelRows / 2
        let bigX = leftSide ? 0 : panelCols - 6
        let bigY = topSide ? 0 : panelRows - 6
        var r = rng(column: column, row: row,
                    salt: 0xE7037ED1A0B428DB ^ UInt64(expanded + 1))
        var rest: [BlockSlot] = []
        // 侧条：与大片横向相对的 6×8 区切 8 片。
        let sideX = leftSide ? 6 : 0
        split(x: sideX, y: 0, w: 6, h: panelRows,
              count: 5, rng: &r, out: &rest)
        // 横条：大片同侧剩余 6×2 区切 3 片。
        let stripY = topSide ? 6 : 0
        split(x: bigX, y: stripY, w: 6, h: 2,
              count: 2, rng: &r, out: &rest)
        var result: [BlockSlot] = []
        result.reserveCapacity(leafCount)
        var restIndex = 0
        for i in 0..<leafCount {
            if i == expanded {
                result.append(BlockSlot(x: bigX, y: bigY,
                                        cols: 6, rows: 6))
            } else {
                result.append(rest[restIndex])
                restIndex += 1
            }
        }
        return result
    }
}
#endif
