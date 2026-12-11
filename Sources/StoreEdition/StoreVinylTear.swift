#if STORE_EDITION
import UIKit
import QuartzCore

/// 商店版黑胶手撕拆封仪式（Miller 令，样板 v3
/// store-console-sample/vinyl-wall.html 五段移植）：
/// 呈现放大 → 手撕塑封 → 膜落 → 开口抽片 → 划入播放台落针，
/// 全程约 3.29s；已拆封 / 减动效跳过手撕约 1.8s。
///
/// 纯 UIKit/CoreAnimation 自绘，无第三方。弹簧积分器与样板同参
/// （response/zeta），逐帧 CADisplayLink 驱动：可打断（点按任意
/// 处直接完成）、横拖跟随撕进度松手续撕、横竖屏 bounds 自适应
/// 重算几何。塑封斜反光/热封线/齿孔撕条/hype 贴、抽象指尖光影
/// （不做卡通手）、撕口锯齿＋膜卷曲＋飘带、阻力节奏慢-顿-快、
/// 内袋圆窗露标、唱片沟纹反光＋中心标真专辑图、划入 dockRect
/// 落位＋唱臂落针（复用播放台 StoreTonearmView 同源绘制）。
///
/// 接线约定：调用方先起播并展开播放台（deck.setExpanded(true)
/// ＋ layoutIfNeeded），再 present 本覆盖层——播放台在无曲目时
/// isHidden，dockRect 必须取展开落位后的帧。dockRect 传唱片
/// 落位方框，或直接传播放台整帧（宽高比 > 1.4 时按当前
/// StorePrefs.deckStyle 推导左封面区落点）；传 .zero 则按播放台
/// 几何公式（宽 min(屏宽-32, 366/横屏 560)、高 192、底部安全区
/// 上 6）自算，旋转时亦按此重算。completion 在落针完成（或点按
/// 打断）时恰好回调一次，调用方在此记已拆封状态。
final class StoreVinylTearView: UIView, UIGestureRecognizerDelegate {

    // MARK: 公开 API

    /// 呈现拆封仪式覆盖层并返回它（可 cancel 打断）。
    /// - coverImage: 真专辑图（封套＋唱片中心标同源），nil 走占位渐变。
    /// - alreadyUnsealed: 已拆封过则无膜无 hype，直接抽片。
    /// - dockRect: 唱片落位框或播放台整帧（host 坐标系），.zero 自算。
    /// - sourceRect: 被点卡片帧（host 坐标系），有则从卡面放大呈现。
    @discardableResult
    static func present(coverImage: UIImage?, title: String,
                        alreadyUnsealed: Bool, in host: UIView,
                        dockRect: CGRect, sourceRect: CGRect? = nil,
                        completion: @escaping () -> Void)
        -> StoreVinylTearView {
        // 同 host 已有仪式在跑：先打断收口（其 completion 照常回调），
        // 再起新仪式，对应样板 redirect 改道不叠层。
        for sub in host.subviews {
            (sub as? StoreVinylTearView)?.finish(interrupted: true)
        }
        let v = StoreVinylTearView(coverImage: coverImage, title: title,
                                   alreadyUnsealed: alreadyUnsealed,
                                   dockRect: dockRect,
                                   sourceRect: sourceRect,
                                   completion: completion)
        v.frame = host.bounds
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(v)
        v.begin()
        return v
    }

    /// 打断并直接完成（与点按打断同路，completion 照常回调一次）。
    func cancel() { finish(interrupted: true) }

    // MARK: 状态

    private enum Phase { case zoom, tear, filmOff, extract, fly, done }
    private enum DockMode { case disc, deck, auto }

    private let coverImage: UIImage?
    private let title: String
    private let alreadyUnsealed: Bool
    private let reduced = UIAccessibility.isReduceMotionEnabled
    private var needsTear: Bool { !alreadyUnsealed && !reduced }
    private let dockInput: CGRect
    private let sourceRect: CGRect?
    private let dockMode: DockMode
    private var completion: (() -> Void)?

    private var phase: Phase = .zoom
    private var phaseT: TimeInterval = 0
    private var totalT: TimeInterval = 0
    private var tearT: TimeInterval = 0
    private var tearP: CGFloat = 0
    private var fingerO: CGFloat = 0
    private var filmOffT: TimeInterval = -1
    private var discRisen = false
    private var innerReturned = false
    private var armDropping = false
    private var dragStart: (x: CGFloat, p: CGFloat)?
    private var finished = false
    private var lastSize: CGSize = .zero
    private var link: CADisplayLink?
    private var lastStamp: CFTimeInterval = 0

    // 几何（bounds 变化时重算）
    private var size: CGFloat = 238        // 封套边长 S
    private var discSize: CGFloat = 209    // 内袋/唱片边长 ds = S*0.88
    private var shellTL = CGPoint.zero     // 封套呈现位左上
    private var dockDisc = CGRect.zero     // 唱片落位框
    private var f: CGFloat { size / 238 }  // 样板 px 缩放因子

    // MARK: 子视图

    private let blurView = UIVisualEffectView(
        effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let dimView = UIView()
    private let discView: VinylDiscView
    private let innerView = VinylInnerSleeveView()
    private let shellView = UIView()
    private let sleeveView: VinylSleeveView
    private let filmView = VinylFilmView()
    private let fingerView = VinylFingerView()
    private let armView = StoreTonearmView()

    private var shell: VinylEntity!
    private var inner: VinylEntity!
    private var disc: VinylEntity!
    private var dimS = VinylSpring(x: 0, response: 0.55, zeta: 1, eps: 0.01)
    private var armRot = VinylSpring(x: -13, response: 0.5, zeta: 0.8, eps: 0.2)
    private var armO = VinylSpring(x: 0, response: 0.4, zeta: 1, eps: 0.01)

    private init(coverImage: UIImage?, title: String,
                 alreadyUnsealed: Bool, dockRect: CGRect,
                 sourceRect: CGRect?,
                 completion: @escaping () -> Void) {
        self.coverImage = coverImage
        self.title = title
        self.alreadyUnsealed = alreadyUnsealed
        self.dockInput = dockRect
        self.sourceRect = sourceRect
        self.completion = completion
        if dockRect.isEmpty || dockRect.width <= 0 || dockRect.height <= 0 {
            dockMode = .auto
        } else if dockRect.width / max(dockRect.height, 1) > 1.4 {
            dockMode = .deck
        } else {
            dockMode = .disc
        }
        discView = VinylDiscView(coverImage: coverImage)
        sleeveView = VinylSleeveView(coverImage: coverImage, title: title,
                                     sealed: !alreadyUnsealed)
        super.init(frame: .zero)
        backgroundColor = .clear
        isAccessibilityElement = true
        accessibilityLabel = title
        accessibilityHint = "轻点跳过拆封动画"
        accessibilityTraits = .button

        dimView.backgroundColor = UIColor(red: 5 / 255, green: 5 / 255,
                                          blue: 9 / 255, alpha: 0.58)
        blurView.isUserInteractionEnabled = false
        dimView.isUserInteractionEnabled = false
        addSubview(blurView)
        addSubview(dimView)
        addSubview(discView)    // z1 唱片
        addSubview(innerView)   // z2 内袋
        shellView.layer.shadowColor = UIColor.black.cgColor
        shellView.layer.shadowOpacity = 0.65
        shellView.layer.shadowRadius = 30
        shellView.layer.shadowOffset = CGSize(width: 0, height: 13)
        shellView.addSubview(sleeveView)
        filmView.isHidden = !needsTear
        shellView.addSubview(filmView)  // 膜在封套之上、不裁剪卷边
        addSubview(shellView)           // z3 封套
        fingerView.isUserInteractionEnabled = false
        fingerView.alpha = 0
        addSubview(fingerView)          // z8 抽象指尖
        armView.isUserInteractionEnabled = false
        armView.alpha = 0
        addSubview(armView)             // 落针唱臂（与播放台同源绘制）

        let tap = UITapGestureRecognizer(target: self,
                                         action: #selector(tapped))
        tap.delegate = self
        addGestureRecognizer(tap)
        let pan = UIPanGestureRecognizer(target: self,
                                         action: #selector(panned(_:)))
        pan.delegate = self
        addGestureRecognizer(pan)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func accessibilityActivate() -> Bool {
        finish(interrupted: true)
        return true
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { link?.invalidate(); link = nil }
    }

    // MARK: 几何

    private func resp(_ r: CGFloat) -> CGFloat { reduced ? r * 0.4 : r }

    private func computeGeometry() {
        let w = bounds.width, h = bounds.height
        guard w > 0, h > 0 else { return }
        size = min(w * 0.58, h * 0.56, 238)
        discSize = size * 0.88
        let cx = (w - size) / 2
        var cy = h * 0.29 - size / 2
        cy = max(cy, safeAreaInsets.top + 8)
        cy = min(cy, max(safeAreaInsets.top + 8, h - size - 120))
        shellTL = CGPoint(x: cx, y: cy)
        dockDisc = resolveDockDisc()
    }

    private func resolveDockDisc() -> CGRect {
        switch dockMode {
        case .disc:
            let side = min(dockInput.width, dockInput.height)
            return CGRect(x: dockInput.midX - side / 2,
                          y: dockInput.midY - side / 2,
                          width: side, height: side)
        case .deck, .auto:
            let deck: CGRect
            if dockMode == .deck {
                deck = dockInput
            } else {
                let landscape = bounds.width > bounds.height
                let dw = landscape ? min(bounds.width - 32, 560)
                                   : min(bounds.width - 32, 366)
                deck = CGRect(x: (bounds.width - dw) / 2,
                              y: bounds.height - safeAreaInsets.bottom
                                 - 6 - 192,
                              width: dw, height: 192)
            }
            // 左封面区落点（StorePlayerDeckView.layoutExpanded/
            // layoutZone 数值）：01 盘 152、02 封面 112x132、
            // 03 封面 116x132、04 圆封面 116。
            switch StorePrefs.deckStyle {
            case 0:
                return CGRect(x: deck.minX + 14, y: deck.minY + 20,
                              width: 152, height: 152)
            case 1:
                return CGRect(x: deck.minX + 20, y: deck.minY + 40,
                              width: 112, height: 112)
            case 2:
                return CGRect(x: deck.minX + 20, y: deck.minY + 38,
                              width: 116, height: 116)
            default:
                return CGRect(x: deck.minX + 24, y: deck.minY + 38,
                              width: 116, height: 116)
            }
        }
    }

    private var showArm: Bool {
        dockMode == .disc || StorePrefs.deckStyle == 0
    }

    private func layoutEntities() {
        blurView.frame = bounds
        dimView.frame = bounds
        shellView.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        shellView.layer.shadowPath = UIBezierPath(
            roundedRect: shellView.bounds, cornerRadius: 6).cgPath
        sleeveView.frame = shellView.bounds
        let m = size * 0.24
        filmView.frame = shellView.bounds.insetBy(dx: -m, dy: -m)
        filmView.margin = m
        innerView.bounds = CGRect(x: 0, y: 0, width: discSize,
                                  height: discSize)
        discView.bounds = innerView.bounds
        let fs = min(max(f, 0.8), 1.15)
        fingerView.bounds = CGRect(x: 0, y: 0, width: 37 * fs,
                                   height: 102 * fs)
        fingerView.layer.anchorPoint = CGPoint(x: 0.5, y: 0.92)
        // 唱臂帧与播放台 layoutZone 同式按落位盘径缩放
        let k = dockDisc.width / 152
        armView.bounds = CGRect(x: 0, y: 0, width: 74 * k, height: 118 * k)
        armView.layer.anchorPoint = CGPoint(x: 62 / 74, y: 14 / 118)
        armView.center = CGPoint(x: dockDisc.maxX - 68 * k + 62 * k,
                                 y: dockDisc.minY - 8 * k + 14 * k)
        armView.setNeedsDisplay()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.size != lastSize else { return }
        let first = lastSize == .zero
        let oldBounds = lastSize
        lastSize = bounds.size
        computeGeometry()
        if !first, dockMode == .disc, oldBounds.width > 0 {
            // 方框落点旋转时按 bounds 比例平移（deck/auto 已重算）
            dockDisc.origin.x *= bounds.width / oldBounds.width
            dockDisc.origin.y *= bounds.height / oldBounds.height
        }
        layoutEntities()
        if !first, !finished, shell != nil {
            retargetForPhase()
            Breadcrumbs.log("store.vinyl resize "
                + "\(Int(bounds.width))x\(Int(bounds.height)) "
                + "phase=\(phaseName)")
            render()
        }
    }

    // MARK: 实体与相位目标

    private func makeEntity(_ view: UIView, center: CGPoint,
                            scale: CGFloat, alpha: CGFloat) -> VinylEntity {
        VinylEntity(view: view,
                    cx: VinylSpring(x: center.x, response: resp(1.05),
                                    zeta: 0.92),
                    cy: VinylSpring(x: center.y, response: resp(1.05),
                                    zeta: 0.92),
                    sx: VinylSpring(x: scale, response: resp(1.05),
                                    zeta: 0.92, eps: 0.003),
                    sy: VinylSpring(x: scale, response: resp(1.05),
                                    zeta: 0.92, eps: 0.003),
                    rot: VinylSpring(x: 0, response: resp(1.05),
                                     zeta: 0.92, eps: 0.2),
                    alpha: VinylSpring(x: alpha, response: resp(0.4),
                                       zeta: 1, eps: 0.01))
    }

    /// 相对封套呈现位左上的实体中心（样板 top-left 坐标换算）。
    private func center(tlX: CGFloat, tlY: CGFloat,
                        side: CGFloat) -> CGPoint {
        CGPoint(x: shellTL.x + tlX + side / 2,
                y: shellTL.y + tlY + side / 2)
    }

    private func begin() {
        layoutIfNeeded()
        computeGeometry()
        layoutEntities()
        let shellC = center(tlX: 0, tlY: 0, side: size)
        let discC = center(tlX: size * 0.06, tlY: size * 0.06,
                           side: discSize)
        if let src = sourceRect, src.width > 4, src.height > 4 {
            shell = makeEntity(shellView, center: CGPoint(x: src.midX,
                                                          y: src.midY),
                               scale: src.width / size, alpha: 1)
            shell.sy.x = src.height / size
            shell.sy.target = shell.sy.x
            shell.sy.from = shell.sy.x
            inner = makeEntity(innerView, center: CGPoint(x: src.midX,
                                                          y: src.midY),
                               scale: src.width * 0.88 / discSize, alpha: 1)
            disc = makeEntity(discView, center: CGPoint(x: src.midX,
                                                        y: src.midY),
                              scale: src.width * 0.88 / discSize, alpha: 1)
        } else {
            let start = CGPoint(x: shellC.x, y: shellC.y + 36 * f)
            shell = makeEntity(shellView, center: start, scale: 0.72,
                               alpha: 0)
            inner = makeEntity(innerView, center: start, scale: 0.72,
                               alpha: 0)
            disc = makeEntity(discView, center: start, scale: 0.72,
                              alpha: 0)
            _ = discC
        }
        Breadcrumbs.log("store.vinyl present sealed=\(needsTear ? 1 : 0) "
            + "unsealed=\(alreadyUnsealed ? 1 : 0) rm=\(reduced ? 1 : 0) "
            + "size=\(Int(size)) dock=\(Int(dockDisc.width)) "
            + "style=\(StorePrefs.deckStyle)")
        retargetForPhase()
        render()
        let l = CADisplayLink(target: self, selector: #selector(frame(_:)))
        l.preferredFramesPerSecond = 60
        l.add(to: .main, forMode: .common)
        link = l
    }

    /// 按当前相位落弹簧目标（begin 与旋转重算共用，不动时钟）。
    private func retargetForPhase() {
        switch phase {
        case .zoom, .tear, .filmOff:
            dimS.to(1, resp(0.55), 1)
            let shellC = center(tlX: 0, tlY: 0, side: size)
            shell.cx.to(shellC.x); shell.cy.to(shellC.y)
            shell.sx.to(1); shell.sy.to(1)
            shell.rot.to(reduced ? 0 : -2); shell.alpha.to(1)
            let c = center(tlX: size * 0.06, tlY: size * 0.06,
                           side: discSize)
            for e in [inner!, disc!] {
                e.cx.to(c.x); e.cy.to(c.y); e.sx.to(1); e.sy.to(1)
                e.alpha.to(1)
            }
        case .extract:
            let shellC = center(tlX: -54 * f, tlY: 0, side: size)
            shell.cx.to(shellC.x, resp(1.18), 0.88)
            shell.cy.to(shellC.y, resp(1.18), 0.88)
            shell.rot.to(reduced ? 0 : -5, resp(1.18), 0.88)
            if !innerReturned {
                let c = center(tlX: size * 0.36, tlY: size * 0.06,
                               side: discSize)
                inner.cx.to(c.x, resp(1.18), 0.88)
                inner.cy.to(c.y, resp(1.18), 0.88)
                inner.rot.to(reduced ? 0 : 4, resp(1.18), 0.88)
            }
            let rise: CGFloat = discRisen ? -size * 0.20 : 0
            let dc = center(tlX: size * 0.58, tlY: size * 0.06 + rise,
                            side: discSize)
            disc.cx.to(dc.x, resp(1.18), 0.88)
            disc.cy.to(dc.y, resp(1.18), 0.88)
            disc.rot.to(reduced ? 0 : 26, resp(1.18), 0.88)
        case .fly:
            dimS.to(0, resp(0.5), 1)
            let shellC = center(tlX: -124 * f, tlY: 0, side: size)
            shell.cx.to(shellC.x, resp(0.55), 0.9)
            shell.rot.to(reduced ? 0 : -9, resp(0.55), 0.9)
            shell.alpha.to(0, resp(0.45), 1)
            inner.alpha.to(0, resp(0.35), 1)
            disc.cx.to(dockDisc.midX, resp(0.95), 0.88)
            disc.cy.to(dockDisc.midY, resp(0.95), 0.88)
            let s = dockDisc.width / discSize
            disc.sx.to(s, resp(0.95), 0.88)
            disc.sy.to(s, resp(0.95), 0.88)
            disc.rot.to(reduced ? 0 : 150, resp(0.95), 0.88)
            if showArm { armO.to(1, resp(0.4), 1) }
        case .done:
            break
        }
    }

    private var phaseName: String {
        switch phase {
        case .zoom: return "zoom"
        case .tear: return "tear"
        case .filmOff: return "filmoff"
        case .extract: return "extract"
        case .fly: return "fly"
        case .done: return "done"
        }
    }

    private func enter(_ next: Phase) {
        phase = next
        phaseT = 0
        Breadcrumbs.log("store.vinyl phase=\(phaseName) "
            + "at=\(Int(totalT * 1000))ms")
        if next == .filmOff { filmOffT = 0 }
        if next == .extract, !needsTear {
            UIView.animate(withDuration: 0.3) {
                self.sleeveView.setHypeAlpha(0)
            }
        }
        retargetForPhase()
    }

    // MARK: 阻力曲线（样板 tearEase 原参：慢咬口—顿挫—顺势快撕）

    private func tearEase(_ tIn: CGFloat) -> CGFloat {
        let t = min(max(tIn, 0), 1)
        func smooth(_ u: CGFloat) -> CGFloat { u * u * (3 - 2 * u) }
        if t < 0.28 { return 0.15 * smooth(t / 0.28) }
        if t < 0.46 {
            return 0.15 + 0.06 * ((t - 0.28) / 0.18)
                + CGFloat(sin(Double(t) * 110)) * 0.0035
        }
        let u = (t - 0.46) / 0.54
        return min(max(0.21 + 0.79 * (smooth(u) * 0.35
                       + pow(u, 1.55) * 0.65), 0), 1)
    }

    private func invertTearEase(_ p: CGFloat) -> CGFloat {
        var lo: CGFloat = 0, hi: CGFloat = 1
        for _ in 0..<24 {
            let mid = (lo + hi) / 2
            if tearEase(mid) < p { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2
    }

    // MARK: 手势（点按打断 / 横拖跟撕）

    func gestureRecognizer(_ g: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other:
                           UIGestureRecognizer) -> Bool { true }

    @objc private func tapped() { finish(interrupted: true) }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        guard phase == .tear, !finished else { return }
        let x = g.location(in: self).x
        switch g.state {
        case .began:
            dragStart = (x, tearP)
            Breadcrumbs.log("store.vinyl drag begin p="
                + String(format: "%.2f", Double(tearP)))
        case .changed:
            guard let start = dragStart else { return }
            tearP = min(max(start.p + (start.x - x) / (size * 0.82),
                            0), 1)
        case .ended, .cancelled, .failed:
            if dragStart != nil {
                // 松手按当前进度反查时间轴续撕（样板同法）
                tearT = TimeInterval(invertTearEase(tearP)) * 1.25
                dragStart = nil
                Breadcrumbs.log("store.vinyl drag end p="
                    + String(format: "%.2f", Double(tearP)))
            }
        default:
            break
        }
    }

    // MARK: 逐帧

    @objc private func frame(_ l: CADisplayLink) {
        let dtRaw = lastStamp == 0 ? 0.016 : l.timestamp - lastStamp
        lastStamp = l.timestamp
        let dt = min(max(dtRaw, 0), 0.033)
        guard !finished, shell != nil else { return }
        totalT += dt
        phaseT += dt
        for e in [shell!, inner!, disc!] { e.step(dt) }
        dimS.step(dt); armRot.step(dt); armO.step(dt)

        switch phase {
        case .zoom:
            let zp = max(shell.cx.prog, shell.cy.prog, shell.sx.prog)
            if (zp >= 0.86 && phaseT > 0.5) || phaseT > 1.2 {
                if needsTear {
                    UIImpactFeedbackGenerator(style: .light)
                        .impactOccurred(intensity: 0.5)
                    enter(.tear)
                } else {
                    enter(.extract)
                }
            }
        case .tear:
            if dragStart == nil {
                tearT += dt
                tearP = tearEase(CGFloat(tearT / 1.25))
            }
            fingerO = min(fingerO + CGFloat(dt) * 3.2, 1)
            if tearP >= 0.999 || (dragStart == nil && phaseT > 2.0) {
                tearP = 1
                UIImpactFeedbackGenerator(style: .light)
                    .impactOccurred(intensity: 0.7)
                enter(.filmOff)
            }
        case .filmOff:
            if phaseT > 0.22 { enter(.extract) }
        case .extract:
            let prog = disc.cx.prog
            sleeveView.setLip(prog)
            if prog > 0.55, !discRisen {
                discRisen = true
                let dc = center(tlX: size * 0.58,
                                tlY: size * 0.06 - size * 0.20,
                                side: discSize)
                disc.cy.to(dc.y, resp(0.85), 0.88)
            }
            if prog > 0.72, !innerReturned {
                innerReturned = true
                let c = center(tlX: size * 0.02, tlY: size * 0.06,
                               side: discSize)
                inner.cx.to(c.x, resp(0.7), 0.9)
                inner.rot.to(0, resp(0.7), 0.9)
                inner.alpha.to(0, resp(0.55), 1)
            }
            if prog >= 0.82 || phaseT > 1.6 { enter(.fly) }
        case .fly:
            if showArm, !armDropping, disc.cx.prog > 0.6 {
                armDropping = true
                armRot.to(0, resp(0.5), 0.8)   // 唱臂落针
            }
            let landed = disc.cx.prog >= 0.985 && disc.cy.prog >= 0.985
                && abs(disc.cx.v) < 26
            if landed || phaseT > 1.8 {
                finish(interrupted: false)
                return
            }
        case .done:
            break
        }

        if filmOffT >= 0 { filmOffT += dt }
        render()
    }

    private func render() {
        blurView.alpha = dimS.x
        dimView.alpha = dimS.x
        for e in [disc!, inner!, shell!] {
            e.view.center = CGPoint(x: e.cx.x, y: e.cy.x)
            // 唱片旋转只走 rotor（反光楔静止），实体层只缩放
            let rot = e.view === discView ? 0 : e.rot.x
            e.view.transform = CGAffineTransform(
                rotationAngle: rot * .pi / 180)
                .scaledBy(x: e.sx.x, y: e.sy.x)
            e.view.alpha = e.alpha.x
        }
        discView.setRotorAngle(disc.rot.x)
        if needsTear {
            filmView.progress = tearP
            sleeveView.setHypeAlpha(1 - tearP)
            if filmOffT >= 0 {
                let u = min(max(CGFloat(filmOffT / 0.7), 0), 1)
                let fall = u * u          // 重力加速下落
                let sway = CGFloat(sin(Double(u) * 5.2)) * 7 * f * u
                filmView.transform = CGAffineTransform(
                    translationX: fall * 22 * f + sway,
                    y: fall * 92 * f)
                    .rotated(by: (u * 11 - 3) * .pi / 180)
                    .scaledBy(x: 1 - u * 0.05, y: 1 - u * 0.09)
                filmView.alpha = 1 - u * u
                fingerO = min(max(1 - u * 1.6, 0), 1)
            }
            renderFinger()
        }
        armView.alpha = armO.x
        armView.transform = CGAffineTransform(
            rotationAngle: armRot.x * .pi / 180)
    }

    /// 指尖捏拉头跟随撕口：顿挫段微颤、指腹微压（样板原参）。
    private func renderFinger() {
        let tx = size - tearP * size * 0.96
        let stripY = size * 0.15
        // 撕口在封套局部坐标 → 覆盖层坐标（计入封套缩放/旋转近似）
        let local = CGPoint(x: tx - size / 2, y: stripY - size / 2)
        let rot = shell.rot.x * .pi / 180
        let px = local.x * shell.sx.x, py = local.y * shell.sy.x
        let fx = shell.cx.x + px * cos(rot) - py * sin(rot)
        let fy = shell.cy.x + px * sin(rot) + py * cos(rot)
        let tremor: CGFloat = (tearP > 0.14 && tearP < 0.3)
            ? CGFloat(sin(CACurrentMediaTime() * 1000 / 26)) * 1.1 : 0
        fingerView.center = CGPoint(x: fx + 7.5 * f,
                                    y: fy + 5.8 * f + tremor)
        fingerView.transform = CGAffineTransform(
            rotationAngle: (26 - tearP * 11) * .pi / 180)
        fingerView.alpha = fingerO
    }

    // MARK: 收口

    private func finish(interrupted: Bool) {
        guard !finished else { return }
        finished = true
        let atPhase = phaseName
        phase = .done
        link?.invalidate()
        link = nil
        Breadcrumbs.log("store.vinyl \(interrupted ? "interrupt" : "land") "
            + "phase=\(atPhase) total=\(Int(totalT * 1000))ms "
            + "tearP=" + String(format: "%.2f", Double(tearP)))
        if !interrupted {
            UIImpactFeedbackGenerator(style: .medium)
                .impactOccurred(intensity: 0.8)
        }
        let cb = completion
        completion = nil
        cb?()
        // 落位后短淡出揭开播放台本体（盘/臂已在同位，交叉无跳变）
        UIView.animate(withDuration: interrupted ? 0.15 : 0.22,
                       delay: 0, options: [.beginFromCurrentState]) {
            self.alpha = 0
        } completion: { _ in
            self.removeFromSuperview()
        }
    }
}

// MARK: - 弹簧（样板 Spring 类移植：response/zeta 参数化）

private struct VinylSpring {
    var x: CGFloat
    var v: CGFloat = 0
    var target: CGFloat
    var from: CGFloat
    private var k: CGFloat
    private var c: CGFloat
    private let eps: CGFloat

    init(x: CGFloat, response: CGFloat, zeta: CGFloat, eps: CGFloat = 0.6) {
        self.x = x
        self.target = x
        self.from = x
        self.eps = eps
        let w = 2 * CGFloat.pi / max(response, 0.01)
        k = w * w
        c = 2 * zeta * w
    }

    mutating func to(_ t: CGFloat, _ response: CGFloat? = nil,
                     _ zeta: CGFloat? = nil) {
        if let r = response, let z = zeta {
            let w = 2 * CGFloat.pi / max(r, 0.01)
            k = w * w
            c = 2 * z * w
        }
        from = x
        target = t
    }

    mutating func step(_ dt: TimeInterval) {
        let n = max(1, Int(ceil(dt / 0.008)))
        let h = CGFloat(dt) / CGFloat(n)
        for _ in 0..<n {
            let a = -k * (x - target) - c * v
            v += a * h
            x += v * h
        }
    }

    var prog: CGFloat {
        let d = target - from
        if abs(d) < 1e-9 { return 1 }
        return min(max((x - from) / d, 0), 1.25)
    }
}

private final class VinylEntity {
    let view: UIView
    var cx: VinylSpring
    var cy: VinylSpring
    var sx: VinylSpring
    var sy: VinylSpring
    var rot: VinylSpring
    var alpha: VinylSpring

    init(view: UIView, cx: VinylSpring, cy: VinylSpring, sx: VinylSpring,
         sy: VinylSpring, rot: VinylSpring, alpha: VinylSpring) {
        self.view = view
        self.cx = cx; self.cy = cy; self.sx = sx; self.sy = sy
        self.rot = rot; self.alpha = alpha
    }

    func step(_ dt: TimeInterval) {
        cx.step(dt); cy.step(dt); sx.step(dt); sy.step(dt)
        rot.step(dt); alpha.step(dt)
    }
}

// MARK: - 封套（真专辑图＋开口唇边＋hype 贴＋已拆封淡光泽）

private final class VinylSleeveView: UIView {
    private let cover = UIImageView()
    private let placeholder = CAGradientLayer()
    private let lip = CAGradientLayer()
    private let bottomShade = CAGradientLayer()
    private let faintSheen = CAGradientLayer()
    private let titleLabel = UILabel()
    private let hype = VinylHypeView()
    private let sealed: Bool

    init(coverImage: UIImage?, title: String, sealed: Bool) {
        self.sealed = sealed
        super.init(frame: .zero)
        clipsToBounds = true
        layer.cornerRadius = 6
        isUserInteractionEnabled = false
        placeholder.colors = [
            UIColor(red: 43 / 255, green: 26 / 255, blue: 77 / 255,
                    alpha: 1).cgColor,
            UIColor(red: 122 / 255, green: 59 / 255, blue: 105 / 255,
                    alpha: 1).cgColor,
            UIColor(red: 232 / 255, green: 132 / 255, blue: 92 / 255,
                    alpha: 1).cgColor,
        ]
        placeholder.locations = [0, 0.58, 1]
        layer.addSublayer(placeholder)
        cover.image = coverImage
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        addSubview(cover)
        // 已拆封：塑封光泽退至 0.25（样板 .opened 语义）
        faintSheen.colors = [
            UIColor.white.withAlphaComponent(0).cgColor,
            UIColor.white.withAlphaComponent(0.20).cgColor,
            UIColor.white.withAlphaComponent(0.05).cgColor,
            UIColor.white.withAlphaComponent(0).cgColor,
            UIColor.white.withAlphaComponent(0.13).cgColor,
            UIColor.white.withAlphaComponent(0).cgColor,
        ]
        faintSheen.locations = [0.18, 0.34, 0.44, 0.56, 0.72, 0.84]
        faintSheen.startPoint = CGPoint(x: 0, y: 0)
        faintSheen.endPoint = CGPoint(x: 1, y: 1)
        faintSheen.opacity = sealed ? 0 : 0.25
        layer.addSublayer(faintSheen)
        // 开口唇边（右）：抽片时张开
        lip.colors = [
            UIColor.black.withAlphaComponent(0).cgColor,
            UIColor.black.withAlphaComponent(0.5).cgColor,
            UIColor.white.withAlphaComponent(0.28).cgColor,
            UIColor.black.withAlphaComponent(0.45).cgColor,
        ]
        lip.locations = [0, 0.62, 0.88, 1]
        lip.startPoint = CGPoint(x: 0, y: 0.5)
        lip.endPoint = CGPoint(x: 1, y: 0.5)
        lip.opacity = 0.55
        lip.anchorPoint = CGPoint(x: 1, y: 0.5)
        layer.addSublayer(lip)
        bottomShade.colors = [
            UIColor.black.withAlphaComponent(0).cgColor,
            UIColor.black.withAlphaComponent(0.30).cgColor,
            UIColor.white.withAlphaComponent(0.14).cgColor,
            UIColor.black.withAlphaComponent(0.4).cgColor,
        ]
        bottomShade.locations = [0, 0.6, 0.85, 1]
        layer.addSublayer(bottomShade)
        titleLabel.text = title
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.layer.shadowColor = UIColor.black.cgColor
        titleLabel.layer.shadowOpacity = 0.65
        titleLabel.layer.shadowRadius = 4
        titleLabel.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(titleLabel)
        hype.isHidden = !sealed
        addSubview(hype)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func setLip(_ prog: CGFloat) {
        let e = min(max(prog, 0), 1)
        lip.transform = CATransform3DMakeScale(1 + e * 1.7, 1, 1)
        lip.opacity = Float(0.55 + e * 0.4)
    }

    func setHypeAlpha(_ a: CGFloat) { hype.alpha = min(max(a, 0), 1) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds
        placeholder.frame = b
        cover.frame = b
        faintSheen.frame = b
        let lipW = max(9 * b.width / 238, 4)
        lip.bounds = CGRect(x: 0, y: 0, width: lipW, height: b.height)
        lip.position = CGPoint(x: b.width, y: b.height / 2)
        bottomShade.frame = CGRect(x: 0, y: b.height - 7, width: b.width,
                                   height: 7)
        titleLabel.frame = CGRect(x: 12, y: b.height - 36,
                                  width: b.width - 24, height: 22)
        let hs: CGFloat = 30
        hype.bounds = CGRect(x: 0, y: 0, width: hs, height: hs)
        hype.center = CGPoint(x: b.width - 10 - hs / 2, y: 10 + hs / 2)
        hype.transform = CGAffineTransform(rotationAngle: 9 * .pi / 180)
    }
}

/// hype 贴：金色圆贴 180 GRAM（样板 .hype 原参）。
private final class VinylHypeView: UIView {
    private let label = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.45
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: 3)
        label.text = "180\nGRAM"
        label.numberOfLines = 2
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 8.5, weight: .heavy)
        label.textColor = UIColor(red: 74 / 255, green: 50 / 255,
                                  blue: 0, alpha: 1)
        addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds
        setNeedsDisplay()
    }
    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let colors = [
            UIColor(red: 1, green: 233 / 255, blue: 168 / 255,
                    alpha: 1).cgColor,
            UIColor(red: 232 / 255, green: 185 / 255, blue: 62 / 255,
                    alpha: 1).cgColor,
            UIColor(red: 184 / 255, green: 134 / 255, blue: 11 / 255,
                    alpha: 1).cgColor,
        ] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: colors, locations: [0, 0.62, 1]) {
            ctx.saveGState()
            ctx.addEllipse(in: rect)
            ctx.clip()
            ctx.drawRadialGradient(
                g,
                startCenter: CGPoint(x: rect.width * 0.35,
                                     y: rect.height * 0.30),
                startRadius: 0,
                endCenter: CGPoint(x: rect.midX, y: rect.midY),
                endRadius: rect.width * 0.72,
                options: [.drawsAfterEndLocation])
            ctx.restoreGState()
        }
    }
}

// MARK: - 塑封膜（斜反光/热封线/齿孔撕条/锯齿撕口/卷曲顶膜/飘带/拉头）

private final class VinylFilmView: UIView {
    var progress: CGFloat = 0 { didSet { if progress != oldValue {
        setNeedsDisplay() } } }
    var margin: CGFloat = 0 { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    /// 种子抖动（样板 JIT 同式，逐帧同形不闪）。
    private func jit(_ i: Int) -> CGFloat {
        let v = sin(Double(i) * 12.9898) * 43758.5453
        return CGFloat(v.truncatingRemainder(dividingBy: 1))
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let m = margin
        let s = bounds.width - m * 2     // 封套边长
        guard s > 0 else { return }
        let u = s / 100                  // 样板 viewBox 单位
        let p = min(max(progress, 0), 1)
        let tx = m + s - p * 96 * u      // 撕口自右向左
        let y1 = m + 15 * u, y2 = m + 23 * u
        let curl = p * 10 * u

        // 主膜保留区：撕条上方右侧已分离，下方整幅保留
        let keep = UIBezierPath()
        keep.move(to: CGPoint(x: m, y: m))
        keep.addLine(to: CGPoint(x: tx, y: m))
        for i in 0...6 {
            let yy = m + (y2 - m) * CGFloat(i) / 6
            keep.addLine(to: CGPoint(
                x: tx + jit(i) * 1.5 * u
                    + CGFloat(sin(Double(i) * 1.7)) * 0.7 * u,
                y: yy))
        }
        keep.addLine(to: CGPoint(x: m + s, y: y2))
        keep.addLine(to: CGPoint(x: m + s, y: m + s))
        keep.addLine(to: CGPoint(x: m, y: m + s))
        keep.close()

        ctx.saveGState()
        keep.addClip()
        // 斜反光带（样板渐变停点），随撕进度退光泽变哑光
        let sheenAlpha = 1 - p * 0.72
        let stops: [(CGFloat, CGFloat)] = [(0.16, 0), (0.34, 0.34),
                                           (0.45, 0.06), (0.58, 0),
                                           (0.74, 0.20), (0.86, 0)]
        let colors = stops.map {
            UIColor.white.withAlphaComponent($0.1 * sheenAlpha).cgColor
        } as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: colors,
                              locations: stops.map { $0.0 }) {
            ctx.drawLinearGradient(g, start: CGPoint(x: m, y: m),
                                   end: CGPoint(x: m + s, y: m + s),
                                   options: [.drawsBeforeStartLocation,
                                             .drawsAfterEndLocation])
        }
        // 热封线双圈
        for (inset, color, lw) in [
            (1.2 * u, UIColor.white.withAlphaComponent(0.30), 0.7 * u),
            (2.6 * u, UIColor.black.withAlphaComponent(0.16), 0.5 * u),
        ] {
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(max(lw, 0.5))
            ctx.stroke(CGRect(x: m + inset, y: m + inset,
                              width: s - inset * 2, height: s - inset * 2))
        }
        // 皱纹随撕浮现
        if p > 0.02 {
            ctx.setStrokeColor(UIColor.white
                .withAlphaComponent(0.5 * p * 0.85).cgColor)
            ctx.setLineWidth(max(0.45 * u, 0.5))
            let wrinkles: [[CGPoint]] = [
                [CGPoint(x: 8, y: 34), CGPoint(x: 38, y: 30),
                 CGPoint(x: 66, y: 38), CGPoint(x: 98, y: 34)],
                [CGPoint(x: 4, y: 58), CGPoint(x: 34, y: 64),
                 CGPoint(x: 62, y: 56), CGPoint(x: 96, y: 62)],
                [CGPoint(x: 14, y: 82), CGPoint(x: 44, y: 76),
                 CGPoint(x: 78, y: 84)],
                [CGPoint(x: 88, y: 30), CGPoint(x: 80, y: 52),
                 CGPoint(x: 90, y: 76)],
            ]
            for pts in wrinkles {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: m + pts[0].x * u,
                                      y: m + pts[0].y * u))
                for i in 1..<pts.count {
                    let prev = pts[i - 1], cur = pts[i]
                    path.addQuadCurve(
                        to: CGPoint(x: m + cur.x * u, y: m + cur.y * u),
                        controlPoint: CGPoint(
                            x: m + (prev.x + cur.x) / 2 * u,
                            y: m + (prev.y + cur.y) / 2 * u))
                }
                path.stroke()
            }
        }
        // 齿孔撕条（未撕部分）：带面＋双齿孔线＋影线
        ctx.setFillColor(UIColor.white.withAlphaComponent(0.12).cgColor)
        ctx.fill(CGRect(x: m, y: y1, width: max(tx - m, 0), height: y2 - y1))
        func perfLine(_ y: CGFloat, _ color: UIColor, _ lw: CGFloat) {
            let path = UIBezierPath()
            path.move(to: CGPoint(x: m, y: y))
            path.addLine(to: CGPoint(x: tx, y: y))
            path.setLineDash([1.7 * u, 1.3 * u], count: 2, phase: 0)
            color.setStroke()
            path.lineWidth = max(lw, 0.5)
            path.stroke()
        }
        perfLine(y1, UIColor.white.withAlphaComponent(0.75), 0.8 * u)
        perfLine(y2, UIColor.white.withAlphaComponent(0.75), 0.8 * u)
        perfLine(y1 + 0.9 * u, UIColor.black.withAlphaComponent(0.22),
                 0.5 * u)
        ctx.restoreGState()

        guard p > 0.015 else { drawTab(ctx, tx: tx, y1: y1, y2: y2,
                                          u: u, p: p); return }
        // 顶膜翻卷：撕开部分上卷，左缘锯齿
        let flap = UIBezierPath()
        flap.move(to: CGPoint(x: tx, y: m))
        flap.addLine(to: CGPoint(x: m + s, y: m - curl))
        flap.addLine(to: CGPoint(x: m + s, y: y1 - curl * 0.55))
        for i in stride(from: 6, through: 0, by: -1) {
            let yy = m + (y1 - m) * CGFloat(i) / 6
            flap.addLine(to: CGPoint(
                x: tx + jit(i) * 1.5 * u
                    + CGFloat(sin(Double(i) * 1.7)) * 0.7 * u,
                y: yy - curl * (CGFloat(i) / 6) * 0.4))
        }
        flap.close()
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 3 * u),
                      blur: 5 * u,
                      color: UIColor.black.withAlphaComponent(0.35).cgColor)
        flap.addClip()
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [UIColor.white.withAlphaComponent(0.42).cgColor,
                     UIColor.white.withAlphaComponent(0.10).cgColor,
                     UIColor.white.withAlphaComponent(0.30).cgColor] as CFArray,
            locations: [0, 0.55, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: tx, y: m),
                end: CGPoint(x: m + s, y: y1), options: [])
        }
        ctx.restoreGState()
        UIColor.white.withAlphaComponent(0.65).setStroke()
        flap.lineWidth = max(0.5 * u, 0.5)
        flap.stroke()

        // 膜带 ribbon：从撕口卷曲飘向右上，波浪收窄
        let len = (16 + p * 30) * u
        let wy = y1 + 4 * u
        var pts: [(CGFloat, CGFloat, CGFloat)] = []
        for i in 0...9 {
            let t = CGFloat(i) / 9
            pts.append((tx + t * len,
                        wy - CGFloat(sin(Double(t) * 2.9)) * 4.6 * u * p
                            - t * t * 15 * u * p,
                        5.2 * u * (1 - t * 0.66)))
        }
        let ribbon = UIBezierPath()
        for (i, pt) in pts.enumerated() {
            let q = CGPoint(x: pt.0, y: pt.1 - pt.2)
            if i == 0 { ribbon.move(to: q) } else { ribbon.addLine(to: q) }
        }
        for pt in pts.reversed() {
            ribbon.addLine(to: CGPoint(x: pt.0, y: pt.1 + pt.2))
        }
        ribbon.close()
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2.5 * u),
                      blur: 4 * u,
                      color: UIColor.black.withAlphaComponent(0.30).cgColor)
        ribbon.addClip()
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [UIColor.white.withAlphaComponent(0.50).cgColor,
                     UIColor.white.withAlphaComponent(0.14).cgColor,
                     UIColor.white.withAlphaComponent(0.38).cgColor] as CFArray,
            locations: [0, 0.5, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: tx, y: wy),
                end: CGPoint(x: tx + len, y: wy - 15 * u), options: [])
        }
        ctx.restoreGState()
        UIColor.white.withAlphaComponent(0.8).setStroke()
        ribbon.lineWidth = max(0.5 * u, 0.5)
        ribbon.stroke()

        drawTab(ctx, tx: tx, y1: y1, y2: y2, u: u, p: p)
    }

    /// 拉头：撕条右端捏片＋防滑纹，随撕口走并微转。
    private func drawTab(_ ctx: CGContext, tx: CGFloat, y1: CGFloat,
                         y2: CGFloat, u: CGFloat, p: CGFloat) {
        if p > 0.985 { return }
        let w = 9 * u, h = (y2 - y1) + 3.2 * u
        let center = CGPoint(x: tx, y: (y1 + y2) / 2 - p * 3 * u)
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: -p * 16 * .pi / 180)
        let r = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
        let path = UIBezierPath(roundedRect: r, cornerRadius: 1.8 * u)
        UIColor.white.withAlphaComponent(0.30).setFill()
        path.fill()
        UIColor.white.withAlphaComponent(0.75).setStroke()
        path.lineWidth = max(0.6 * u, 0.5)
        path.stroke()
        UIColor.white.withAlphaComponent(0.8).setStroke()
        for dx in [-2.2, 0, 2.2] as [CGFloat] {
            let line = UIBezierPath()
            line.move(to: CGPoint(x: dx * u, y: -2.6 * u))
            line.addLine(to: CGPoint(x: dx * u, y: 2.6 * u))
            line.lineWidth = max(0.7 * u, 0.5)
            line.stroke()
        }
        ctx.restoreGState()
    }
}

// MARK: - 内袋（米白纸＋圆窗真挖孔露中心标）

/// 内袋外壳：阴影在外层（圆窗遮罩在内层，免阴影被 mask 裁掉）。
private final class VinylInnerSleeveView: UIView {
    private let content = VinylInnerDrawView()
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.5
        layer.shadowRadius = 19
        layer.shadowOffset = CGSize(width: 0, height: 8)
        addSubview(content)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    override func layoutSubviews() {
        super.layoutSubviews()
        content.frame = bounds
        layer.shadowPath = UIBezierPath(roundedRect: bounds,
                                        cornerRadius: 4).cgPath
    }
}

private final class VinylInnerDrawView: UIView {
    private let maskLayer = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        maskLayer.fillRule = .evenOdd
        layer.mask = maskLayer
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds
        let win = b.insetBy(dx: b.width * 0.31, dy: b.height * 0.31)
        let path = UIBezierPath(rect: b)
        path.append(UIBezierPath(ovalIn: win))
        maskLayer.path = path.cgPath
        maskLayer.frame = b
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let b = bounds
        let colors = [
            UIColor(red: 244 / 255, green: 236 / 255, blue: 218 / 255,
                    alpha: 1).cgColor,
            UIColor(red: 231 / 255, green: 220 / 255, blue: 194 / 255,
                    alpha: 1).cgColor,
            UIColor(red: 217 / 255, green: 203 / 255, blue: 166 / 255,
                    alpha: 1).cgColor,
        ] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: colors, locations: [0, 0.58, 1]) {
            ctx.drawLinearGradient(g, start: .zero,
                                   end: CGPoint(x: b.width, y: b.height),
                                   options: [.drawsBeforeStartLocation,
                                             .drawsAfterEndLocation])
        }
        // 纸纹
        ctx.setStrokeColor(UIColor(red: 138 / 255, green: 118 / 255,
                                   blue: 72 / 255, alpha: 0.10).cgColor)
        ctx.setLineWidth(0.6)
        var y: CGFloat = 0
        while y < b.height {
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: b.width, y: y))
            y += 3
        }
        ctx.strokePath()
        // 右开口影
        ctx.setFillColor(UIColor(red: 90 / 255, green: 70 / 255,
                                 blue: 35 / 255, alpha: 0.22).cgColor)
        ctx.fill(CGRect(x: b.width - 8, y: 0, width: 8, height: b.height))
        // 圆窗边环（孔外一圈压痕＋高光）
        let win = b.insetBy(dx: b.width * 0.31, dy: b.height * 0.31)
        ctx.setStrokeColor(UIColor(red: 90 / 255, green: 70 / 255,
                                   blue: 35 / 255, alpha: 0.45).cgColor)
        ctx.setLineWidth(2)
        ctx.strokeEllipse(in: win.insetBy(dx: -1, dy: -1))
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.55).cgColor)
        ctx.setLineWidth(1)
        ctx.strokeEllipse(in: win.insetBy(dx: -2.5, dy: -2.5))
    }
}

// MARK: - 唱片（沟纹＋静态反光楔＋中心标真专辑图＋中孔）

private final class VinylDiscView: UIView {
    private let rotor = UIView()
    private let grooves = VinylGrooveDrawView()
    private let label = UIImageView()
    private let hole = UIView()
    private let sheen = VinylDiscSheenView()

    init(coverImage: UIImage?) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.6
        layer.shadowRadius = 22
        layer.shadowOffset = CGSize(width: 0, height: 9)
        label.image = coverImage
        label.backgroundColor = UIColor(red: 200 / 255, green: 85 / 255,
                                        blue: 61 / 255, alpha: 1)
        label.contentMode = .scaleAspectFill
        label.clipsToBounds = true
        label.layer.borderColor = UIColor.white
            .withAlphaComponent(0.35).cgColor
        label.layer.borderWidth = 1
        hole.backgroundColor = UIColor(red: 10 / 255, green: 10 / 255,
                                       blue: 15 / 255, alpha: 1)
        hole.layer.borderColor = UIColor.white.withAlphaComponent(0.25)
            .cgColor
        hole.layer.borderWidth = 2
        rotor.addSubview(grooves)
        rotor.addSubview(label)
        rotor.addSubview(hole)
        addSubview(rotor)
        addSubview(sheen)   // 反光不随盘转（样板 .sheen 在 rotor 外）
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func setRotorAngle(_ deg: CGFloat) {
        rotor.transform = CGAffineTransform(rotationAngle: deg * .pi / 180)
        sheen.phase = -deg * 0.35   // 反光随盘转缓慢漂移
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds
        rotor.frame = b
        grooves.frame = b
        sheen.frame = b
        let labelSide = b.width * 0.34
        label.frame = CGRect(x: (b.width - labelSide) / 2,
                             y: (b.height - labelSide) / 2,
                             width: labelSide, height: labelSide)
        label.layer.cornerRadius = labelSide / 2
        let holeSide: CGFloat = 9
        hole.frame = CGRect(x: (b.width - holeSide) / 2,
                            y: (b.height - holeSide) / 2,
                            width: holeSide, height: holeSide)
        hole.layer.cornerRadius = holeSide / 2
    }
}

private final class VinylGrooveDrawView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = rect.width / 2
        ctx.setFillColor(UIColor(red: 21 / 255, green: 21 / 255,
                                 blue: 26 / 255, alpha: 1).cgColor)
        ctx.fillEllipse(in: rect)
        // v1.10.1 真黑胶密纹：细沟槽＋曲目间隔带（亮带）＋
        // 导入/导出纹，沟槽明暗随半径微变不做廉价等距环。
        var radius = r - 3
        var i = 0
        let step = max(1.1, r / 96)
        while radius > r * 0.37 {
            let band = (i % 23 == 0)   // 曲目间隔亮带
            let w: CGFloat = band ? 0.34 : (i % 2 == 0 ? 0.20 : 0.075)
            ctx.setStrokeColor(UIColor(white: w, alpha: 1).cgColor)
            ctx.setLineWidth(band ? step * 1.7 : step * 0.62)
            ctx.strokeEllipse(in: CGRect(x: c.x - radius, y: c.y - radius,
                                         width: radius * 2,
                                         height: radius * 2))
            radius -= step
            i += 1
        }
        // 边缘厚度：外圈暗边＋上缘高光弧＋下缘反光弧
        ctx.setStrokeColor(UIColor.black.withAlphaComponent(0.85).cgColor)
        ctx.setLineWidth(2.4)
        ctx.strokeEllipse(in: rect.insetBy(dx: 1.2, dy: 1.2))
        for (a0, a1, al, lw) in [(CGFloat.pi * 1.08, CGFloat.pi * 1.72, 0.55, 1.6),
                                 (CGFloat.pi * 0.18, CGFloat.pi * 0.62, 0.20, 1.2)] {
            let arc = UIBezierPath()
            arc.addArc(withCenter: c, radius: r - 1.1, startAngle: a0,
                       endAngle: a1, clockwise: true)
            UIColor.white.withAlphaComponent(al).setStroke()
            arc.lineWidth = lw
            arc.stroke()
        }
    }
}

private final class VinylDiscSheenView: UIView {
    var phase: CGFloat = 0 { didSet {
        if abs(phase - oldValue) > 0.6 { setNeedsDisplay() } } }
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    override func draw(_ rect: CGRect) {
        // v1.10.1 conic 光泽扫光：双楔逐片 alpha 钟形衰减，
        // 中心标区挖空，相位随盘转漂移（转动反光变化）。
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = rect.width / 2
        ctx.saveGState()
        let ring = UIBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
        ring.append(UIBezierPath(ovalIn: CGRect(
            x: c.x - r * 0.36, y: c.y - r * 0.36,
            width: r * 0.72, height: r * 0.72)).reversing())
        ring.addClip()
        let base = phase * .pi / 180
        for (start, sweep, peak) in [(CGFloat(-0.85), CGFloat(1.15), 0.30),
                                     (CGFloat(2.25), CGFloat(0.80), 0.17)] {
            let slices = 42
            for i in 0..<slices {
                let t = CGFloat(i) / CGFloat(slices)
                let bell = sin(Double(t) * .pi)
                let a = peak * CGFloat(bell * bell)
                guard a > 0.004 else { continue }
                let a0 = base + start + sweep * t
                let path = UIBezierPath()
                path.move(to: c)
                path.addArc(withCenter: c, radius: r - 1, startAngle: a0,
                            endAngle: a0 + sweep / CGFloat(slices) + 0.01,
                            clockwise: true)
                path.close()
                UIColor.white.withAlphaComponent(a).setFill()
                path.fill()
            }
        }
        ctx.restoreGState()
    }
}

// MARK: - 抽象指尖（柔边肤色渐变＋指甲高光＋接触阴影，不做卡通手）

private final class VinylFingerView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let w = rect.width, h = rect.height
        // 接触阴影（指腹下方柔边椭圆）
        let padRect = CGRect(x: w * 0.04, y: h * 0.90, width: w * 0.92,
                             height: h * 0.16)
        let padColors = [
            UIColor(red: 60 / 255, green: 32 / 255, blue: 14 / 255,
                    alpha: 0.42).cgColor,
            UIColor(red: 60 / 255, green: 32 / 255, blue: 14 / 255,
                    alpha: 0).cgColor,
        ] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: padColors, locations: [0, 1]) {
            ctx.saveGState()
            ctx.addEllipse(in: padRect)
            ctx.clip()
            ctx.drawRadialGradient(
                g, startCenter: CGPoint(x: padRect.midX, y: padRect.midY),
                startRadius: 0,
                endCenter: CGPoint(x: padRect.midX, y: padRect.midY),
                endRadius: padRect.width / 2,
                options: [.drawsAfterEndLocation])
            ctx.restoreGState()
        }
        // 指身：圆头长椭圆，横向肤色渐变＋边缘暗部
        let body = UIBezierPath(
            roundedRect: CGRect(x: w * 0.06, y: 0, width: w * 0.88,
                                height: h * 0.97),
            cornerRadius: w * 0.44)
        ctx.saveGState()
        body.addClip()
        let skin = [
            UIColor(red: 243 / 255, green: 205 / 255, blue: 166 / 255,
                    alpha: 1).cgColor,
            UIColor(red: 231 / 255, green: 178 / 255, blue: 133 / 255,
                    alpha: 1).cgColor,
            UIColor(red: 210 / 255, green: 154 / 255, blue: 107 / 255,
                    alpha: 1).cgColor,
            UIColor(red: 181 / 255, green: 122 / 255, blue: 78 / 255,
                    alpha: 1).cgColor,
            UIColor(red: 150 / 255, green: 96 / 255, blue: 58 / 255,
                    alpha: 1).cgColor,
        ] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: skin,
                              locations: [0, 0.30, 0.58, 0.84, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: h * 0.1),
                                   end: CGPoint(x: w, y: h * 0.2),
                                   options: [.drawsBeforeStartLocation,
                                             .drawsAfterEndLocation])
        }
        // 指节横纹柔影
        ctx.setFillColor(UIColor(red: 140 / 255, green: 84 / 255,
                                 blue: 44 / 255, alpha: 0.28).cgColor)
        ctx.fillEllipse(in: CGRect(x: w * 0.18, y: h * 0.32,
                                   width: w * 0.64, height: h * 0.07))
        // 左上高光
        ctx.setFillColor(UIColor(red: 255 / 255, green: 230 / 255,
                                 blue: 200 / 255, alpha: 0.35).cgColor)
        ctx.fillEllipse(in: CGRect(x: w * 0.10, y: h * 0.06,
                                   width: w * 0.34, height: h * 0.55))
        ctx.restoreGState()
        // 指甲（下端，捏拉头处）
        let nail = CGRect(x: w * 0.28, y: h * 0.72, width: w * 0.44,
                          height: h * 0.21)
        ctx.saveGState()
        ctx.addEllipse(in: nail)
        ctx.clip()
        let nailColors = [
            UIColor(red: 255 / 255, green: 243 / 255, blue: 232 / 255,
                    alpha: 0.97).cgColor,
            UIColor(red: 240 / 255, green: 200 / 255, blue: 172 / 255,
                    alpha: 0.92).cgColor,
            UIColor(red: 216 / 255, green: 160 / 255, blue: 126 / 255,
                    alpha: 0.94).cgColor,
        ] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: nailColors, locations: [0, 0.55, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: nail.minX,
                                                     y: nail.minY),
                                   end: CGPoint(x: nail.maxX,
                                                y: nail.maxY),
                                   options: [.drawsBeforeStartLocation,
                                             .drawsAfterEndLocation])
        }
        ctx.restoreGState()
        ctx.setStrokeColor(UIColor(red: 160 / 255, green: 100 / 255,
                                   blue: 64 / 255, alpha: 0.35).cgColor)
        ctx.setLineWidth(0.8)
        ctx.strokeEllipse(in: nail)
    }
}
#endif
