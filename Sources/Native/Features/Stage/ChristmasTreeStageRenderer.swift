import UIKit
import QuartzCore

// 圣诞树 christmas（(103) 全量重做）：过审网页样板（slug
// sheng-dan-guang-li-zi-yang-ban，新管线 GLB 小镇＋光粒子树）
// 的 Metal 原生移植。路线由 Miller 2026-11-29 拍板「走 Metal」
// （自研 GLB 加载器），DS 对抗评审对账存 folia-deploy/
// ds-review-2026-11-29-christmas-metal.md。
//
// 本类只做宿主协议适配（类名/注册面不变）：
//  - 场景/渲染全部在 ChristmasScene103/（XmasGLB103 加载器、
//    XmasBake103 烘焙、XmasParticles103 池/雪/歌词状态机、
//    XmasMetalEngine103 引擎、XmasShaders103 着色器库）。
//  - 旧 (93)–(100) 的 2D 精灵实现（XmasMetal97）自本版起不再
//    被引用，文件保留备查（任务书口径：可停用、不删）。
// 时钟纪律不变：只消费宿主 frameTick，不自建 CADisplayLink。

extension Notification.Name {
    /// (110) B：圣诞上屏自检失败（引擎判定黑屏/无 presented，
    /// 宿主舞台据此换回默认样式，不留黑屏）。
    static let foliaXmasPresentFail110 =
        Notification.Name("folia.xmas.presentFail110")
}

final class ChristmasTreeStageRenderer: LyricStageRenderer {

    let view: UIView
    let capabilities = LyricStageCapabilities(
        supportsWordSync: false, requiresSpectrum: false, supportsLineSeek: false)

    private let engine = XmasMetalEngine103()
    private var context: LyricStageContext?
    private var builtTrackId: String? = nil
    private var builtLineCount = -1

    init() {
        view = engine.view
        // (110) B：引擎上屏自检失败 → 转通知交舞台宿主退回。
        engine.onPresentFail110 = { reason in
            NotificationCenter.default.post(
                name: .foliaXmasPresentFail110, object: nil,
                userInfo: ["reason": reason])
        }
    }

    func mount(context: LyricStageContext) {
        self.context = context
        // (110) 内存落点「进场前」＋墙缓存主动腾退（手段①）。
        let fpBefore = Breadcrumbs.footprintMB97()
        Breadcrumbs.log("p110 xmas mem point=before fp=\(fpBefore) limit=450 over=\(fpBefore > 450 ? 1 : 0)")
        NativeCoverLoader.shared.evictForXmas110()
        engine.assemble()
        Breadcrumbs.log("p107 xmas on fp=\(Breadcrumbs.footprintMB97())")
    }

    func applySnapshot(_ snapshot: LyricStageSnapshot) {
        if snapshot.track?.id != builtTrackId || snapshot.lines.count != builtLineCount {
            builtTrackId = snapshot.track?.id
            builtLineCount = snapshot.lines.count
        }
        engine.setSnapshot(lines: snapshot.lines, trackId: snapshot.track?.id)
    }

    func setLifecycle(_ state: LyricStageLifecycleState, active: Bool) {
        engine.setActive(active && state != .destroyed)
    }

    func frameTick(position: TimeInterval) {
        engine.tick(position: position)
    }

    func unmount() {
        engine.teardown()
        context = nil
    }

    // MARK: (110) 旋转重建（协议 v3）

    private(set) var rotationRebuildToken = 0

    /// 遮面下按新 bounds×scale 重建：引擎显式钉 scale、
    /// 帧落新 bounds、按新 aspect 重置画幅档/rig、RT 整链
    /// 下一帧按新 drawableSize 重建（见引擎
    /// rebuildForRotation110）；token 在重建指令完成递增。
    func rebuildForRotation(bounds: CGRect, scale: CGFloat) {
        _ = engine.rebuildForRotation110(size: bounds.size, scale: scale)
        rotationRebuildToken += 1
    }

    /// 取证：纹理 = MTKView 实际 drawableSize（呈现侧现
    /// 值）。字形为粒子聚字、无字形纹理面，glyph 恒 nil；
    /// 黑边由宿主对 Metal 层不做像素采样（layer.render 抓
    /// 不到 CAMetalLayer），替代证据 = drawableSize 与新
    /// bounds×scale 的等式（全幅 final pass 无 letterbox
    /// 路径）＋引擎 probe 非黑占比（宿主落痕 note 字段）。
    func rotationProof110() -> LyricStageRotationProof110 {
        LyricStageRotationProof110(texPixelSize: engine.view.drawableSize)
    }

    /// 宿主落痕 note 用：引擎最近一轮 probe 非黑占比 %。
    var xmasProbeLitPct110: Double { engine.lastProbeLitPct110Value }
}
