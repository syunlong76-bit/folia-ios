#if STORE_EDITION
import UIKit
import QuartzCore

/// v1.13 心态图标（Miller 2026-12-12 审定 mood-icons-v6）：
/// 保留首批八种轮廓，扩展至二十种，
/// 哑光、大眼、无嘴、无外圈。休息闭眼睡觉、播放与光粒子
/// 玩耍蹦跳、暂停发呆。暖金光粒子环绕；点击粒子聚拢贴满
/// 覆盖当前形状，旋变成下一个形态后散去继续环绕。
final class StoreKnobView: UIView {
    enum Mood { case sleep, playing, idle }
    var style: Int = StorePrefs.knobStyle {
        didSet { icon.style = style }
    }
    var mood: Mood = .idle {
        didSet {
            if mood != oldValue {
                icon.mood = mood; updateEmitter()
            }
        }
    }
    /// 图标本体子视图，压在环绕粒子之上——粒子只在外圈
    /// 环绕，永不盖住图标（v1.13 真机粒子糊满图标修复）。
    private let icon = StoreKnobIconView()
    private let emitter = CAEmitterLayer()
    private let burst = CAEmitterLayer()
    private let zzz = UILabel()
    private var link: CADisplayLink?
    private var phase: CGFloat = 0
    private var morphing = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        zzz.text = "z"
        zzz.font = .systemFont(ofSize: 9, weight: .semibold)
        zzz.textColor = UIColor(red: 0.45, green: 0.55, blue: 0.75, alpha: 0.9)
        zzz.isHidden = true
        setupEmitter(emitter, birth: 6)
        setupEmitter(burst, birth: 0)
        layer.addSublayer(emitter)
        icon.style = style
        icon.isUserInteractionEnabled = false
        addSubview(icon)
        layer.addSublayer(burst)
        addSubview(zzz)
        NotificationCenter.default.addObserver(self, selector: #selector(syncMotion),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        syncMotion()
    }

    var active = true { didSet { if active != oldValue { syncMotion() } } }
    @objc private func syncMotion() {
        let run = active && window != nil && !UIAccessibility.isReduceMotionEnabled
        emitter.isHidden = !run
        burst.isHidden = !run
        guard run else {
            link?.invalidate()
            link = nil
            transform = .identity
            return
        }
        guard link == nil else { return }
        link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link?.add(to: .main, forMode: .common)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    deinit { link?.invalidate() }

    private func dotImage() -> CGImage? {
        let s = CGSize(width: 8, height: 8)
        return UIGraphicsImageRenderer(size: s).image { _ in
            UIColor(red: 1, green: 0.82, blue: 0.45, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: 2, y: 2, width: 4, height: 4)).fill()
        }.cgImage
    }
    private func setupEmitter(_ e: CAEmitterLayer, birth: Float) {
        e.emitterShape = .circle
        e.emitterMode = .outline
        e.renderMode = .additive
        let cell = CAEmitterCell()
        cell.contents = dotImage()
        cell.birthRate = birth
        cell.lifetime = 1.7
        cell.velocity = 5
        cell.velocityRange = 2.5
        cell.emissionRange = .pi * 2
        cell.scale = 0.30
        cell.scaleRange = 0.14
        cell.alphaSpeed = -0.55
        cell.spin = 0.6
        e.emitterCells = [cell]
    }
    private func updateEmitter() {
        let cell = emitter.emitterCells?.first
        switch mood {
        case .playing: cell?.birthRate = 11; cell?.velocity = 8
        case .idle: cell?.birthRate = 6; cell?.velocity = 5
        case .sleep: cell?.birthRate = 3; cell?.velocity = 3
        }
        zzz.isHidden = mood != .sleep
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        icon.frame = bounds
        for e in [emitter, burst] {
            e.frame = bounds
            e.emitterPosition = CGPoint(x: bounds.midX, y: bounds.midY)
        }
        // 环绕粒子出生在图标外圈（直径 1.28 倍），向外漂散，
        // 不进图标本体；爆发粒子出生圈收在图标轮廓上做贴满。
        emitter.emitterSize = CGSize(width: bounds.width * 1.28,
                                     height: bounds.height * 1.28)
        burst.emitterSize = CGSize(width: bounds.width * 0.86,
                                   height: bounds.height * 0.86)
        zzz.frame = CGRect(x: bounds.width - 8, y: -4, width: 10, height: 12)
    }
    @objc private func tick(_ l: CADisplayLink) {
        guard window != nil, !isHidden else { return }
        phase += CGFloat(l.duration) * (mood == .playing ? 2.2 : 1)
        if mood == .playing, !morphing {
            let b = abs(sin(phase * 3)) * 0.10
            transform = CGAffineTransform(scaleX: 1 - b * 0.5, y: 1 + b)
                .translatedBy(x: 0, y: -b * 18)
        } else if mood == .sleep {
            let b = sin(phase * 1.4) * 0.03
            transform = CGAffineTransform(scaleX: 1 + b, y: 1 - b)
            zzz.alpha = 0.45 + 0.55 * abs(sin(phase * 1.4))
        } else if !morphing {
            transform = CGAffineTransform(
                rotationAngle: sin(phase * 0.8) * 0.05)
        }
        icon.phase = phase
        if mood == .idle, Int(phase * 10) % 6 == 0 { icon.setNeedsDisplay() } // 视线游移降频省内存/电量
    }

    /// 点击变形：粒子聚拢贴满覆盖→换形态→散去环绕。
    func morphToNext() {
        guard active, window != nil, !UIAccessibility.isReduceMotionEnabled else { style = StorePrefs.knobStyle; return }
        guard !morphing else { return }
        morphing = true
        let cell = burst.emitterCells?.first
        cell?.birthRate = 130
        cell?.lifetime = 0.9
        cell?.velocity = -12 // 向心聚拢贴满
        cell?.scale = 0.45
        UIView.animate(withDuration: 0.38, delay: 0,
                       options: [.allowUserInteraction]) {
            self.icon.alpha = 0.12
            self.icon.transform = CGAffineTransform(scaleX: 0.78, y: 0.78)
        } completion: { _ in
            self.style = StorePrefs.knobStyle
            cell?.velocity = 22 // 散去
            UIView.animate(withDuration: 0.55, delay: 0.08,
                           usingSpringWithDamping: 0.55,
                           initialSpringVelocity: 0.6,
                           options: [.allowUserInteraction]) {
                self.icon.alpha = 1
                self.icon.transform = .identity
            } completion: { _ in
                cell?.birthRate = 0
                self.style = StorePrefs.knobStyle
                self.morphing = false
            }
        }
    }

}

/// 图标本体绘制（哑光二十形态＋大眼无嘴），独立子视图
/// 保证压在环绕粒子之上完整露出。
final class StoreKnobIconView: UIView {
    var style: Int = 0 { didSet { setNeedsDisplay() } }
    var mood: StoreKnobView.Mood = .idle { didSet { setNeedsDisplay() } }
    var phase: CGFloat = 0
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    private var palette: (UIColor, UIColor) {
        switch style {
        case 0: return (.init(red: 0.93, green: 0.58, blue: 0.65, alpha: 1),
                        .init(red: 0.72, green: 0.31, blue: 0.42, alpha: 1))
        case 1: return (.init(red: 0.64, green: 0.78, blue: 0.53, alpha: 1),
                        .init(red: 0.36, green: 0.54, blue: 0.27, alpha: 1))
        case 2: return (.init(red: 0.90, green: 0.54, blue: 0.40, alpha: 1),
                        .init(red: 0.66, green: 0.31, blue: 0.18, alpha: 1))
        case 3: return (.init(red: 0.93, green: 0.78, blue: 0.50, alpha: 1),
                        .init(red: 0.72, green: 0.54, blue: 0.23, alpha: 1))
        case 4: return (.init(red: 0.78, green: 0.85, blue: 0.49, alpha: 1),
                        .init(red: 0.52, green: 0.59, blue: 0.24, alpha: 1))
        case 5: return (.init(red: 0.93, green: 0.53, blue: 0.40, alpha: 1),
                        .init(red: 0.71, green: 0.29, blue: 0.19, alpha: 1))
        case 6: return (.init(red: 0.90, green: 0.68, blue: 0.78, alpha: 1),
                        .init(red: 0.68, green: 0.41, blue: 0.54, alpha: 1))
        default: return (.init(red: 0.89, green: 0.93, blue: 0.96, alpha: 1),
                         .init(red: 0.56, green: 0.69, blue: 0.80, alpha: 1))
        }
    }

    private func shapePath(center c: CGPoint, r: CGFloat) -> UIBezierPath {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: c.x + x * r, y: c.y + y * r)
        }
        let path = UIBezierPath()
        switch style {
        case 0: // 爱心（底尖修圆）
            path.move(to: p(0, 0.72))
            path.addCurve(to: p(-0.82, -0.18), controlPoint1: p(-0.55, 0.38),
                          controlPoint2: p(-0.95, 0.05))
            path.addCurve(to: p(0, -0.42), controlPoint1: p(-0.78, -0.78),
                          controlPoint2: p(-0.28, -0.82))
            path.addCurve(to: p(0.82, -0.18), controlPoint1: p(0.28, -0.82),
                          controlPoint2: p(0.78, -0.78))
            path.addCurve(to: p(0, 0.72), controlPoint1: p(0.95, 0.05),
                          controlPoint2: p(0.55, 0.38))
        case 1: // 叶子斜置
            path.move(to: p(-0.62, 0.62))
            path.addCurve(to: p(0.72, -0.72), controlPoint1: p(-0.75, -0.25),
                          controlPoint2: p(0.05, -0.72))
            path.addCurve(to: p(-0.62, 0.62), controlPoint1: p(0.55, 0.35),
                          controlPoint2: p(0.05, 0.72))
        case 2: // 蘑菇帽+柄
            path.move(to: p(-0.88, 0.05))
            path.addCurve(to: p(0.88, 0.05), controlPoint1: p(-0.85, -0.85),
                          controlPoint2: p(0.85, -0.85))
            path.addCurve(to: p(0.42, 0.30), controlPoint1: p(0.55, 0.22),
                          controlPoint2: p(0.48, 0.22))
            path.addLine(to: p(0.38, 0.72))
            path.addCurve(to: p(-0.38, 0.72), controlPoint1: p(0.2, 0.88),
                          controlPoint2: p(-0.2, 0.88))
            path.addLine(to: p(-0.42, 0.30))
            path.addCurve(to: p(-0.88, 0.05), controlPoint1: p(-0.48, 0.22),
                          controlPoint2: p(-0.55, 0.22))
        case 3: // 铃铛
            path.move(to: p(-0.28, -0.78))
            path.addCurve(to: p(0.28, -0.78), controlPoint1: p(-0.1, -0.95),
                          controlPoint2: p(0.1, -0.95))
            path.addCurve(to: p(0.72, 0.48), controlPoint1: p(0.55, -0.45),
                          controlPoint2: p(0.55, 0.15))
            path.addCurve(to: p(-0.72, 0.48), controlPoint1: p(0.35, 0.68),
                          controlPoint2: p(-0.35, 0.68))
            path.addCurve(to: p(-0.28, -0.78), controlPoint1: p(-0.55, 0.15),
                          controlPoint2: p(-0.55, -0.45))
        case 4: // 梨子
            path.move(to: p(0, -0.62))
            path.addCurve(to: p(0.78, 0.42), controlPoint1: p(0.42, -0.55),
                          controlPoint2: p(0.88, -0.05))
            path.addCurve(to: p(-0.78, 0.42), controlPoint1: p(0.65, 0.88),
                          controlPoint2: p(-0.65, 0.88))
            path.addCurve(to: p(0, -0.62), controlPoint1: p(-0.88, -0.05),
                          controlPoint2: p(-0.42, -0.55))
        case 5: // 灯笼
            path.addArc(withCenter: c, radius: r * 0.80,
                        startAngle: 0, endAngle: .pi * 2, clockwise: true)
        case 6: // 贝壳扇形
            path.move(to: p(0, 0.78))
            path.addCurve(to: p(-0.85, -0.35), controlPoint1: p(-0.55, 0.45),
                          controlPoint2: p(-0.95, 0.05))
            path.addCurve(to: p(0.85, -0.35), controlPoint1: p(-0.45, -0.92),
                          controlPoint2: p(0.45, -0.92))
            path.addCurve(to: p(0, 0.78), controlPoint1: p(0.95, 0.05),
                          controlPoint2: p(0.55, 0.45))
        case 8,9,11:
            let petals: CGFloat = style == 8 ? 6 : style == 9 ? 5 : 10
            for n in 0..<120 {
                let a = CGFloat(n) * .pi / 60
                let radius = 0.83 + 0.16*cos(a*petals)
                let point = p(radius*sin(a), -radius*cos(a))
                if n == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        case 10,13,17:
            let x: CGFloat = style == 17 ? 1 : 0.82
            let y: CGFloat = style == 17 ? 0.65 : 0.82
            return UIBezierPath(roundedRect: CGRect(origin:p(-x,-y),size:CGSize(width:2*r*x,height:2*r*y)),
                                cornerRadius:r*(style == 13 ? 0.26 : y))
        case 12,16,19:
            let vertices: [CGPoint]
            if style == 12 { vertices = [p(0,-1),p(0.97,0.7),p(-0.97,0.7)] }
            else if style == 16 { vertices = [p(0,-1),p(1,0),p(0,1),p(-1,0)] }
            else { vertices = [p(-1,-0.75),p(-0.45,-0.38),p(0,-1),p(0.45,-0.38),p(1,-0.75),p(0.75,0.68),p(-0.75,0.68)] }
            path.move(to:vertices[0])
            for point in vertices.dropFirst() { path.addLine(to:point) }
        case 14,18:
            for x: CGFloat in [-0.42,0.42] {
                for y: CGFloat in [-0.4,0.4] where style == 18 || y > 0 {
                    path.append(UIBezierPath(ovalIn:CGRect(origin:p(x-0.53,y-0.53),size:CGSize(width:r*1.06,height:r*1.06))))
                }
            }
            if style == 14 { path.append(UIBezierPath(ovalIn:CGRect(origin:p(-0.64,-0.72),size:CGSize(width:r*1.28,height:r*1.38)))) }
        case 15:
            path.move(to:p(0,-1))
            path.addCurve(to:p(0,0.93),controlPoint1:p(-0.55,-0.3),controlPoint2:p(-1.38,0.75))
            path.addCurve(to:p(0,-1),controlPoint1:p(1.38,0.75),controlPoint2:p(0.55,-0.3))
        default: // 雪人双圆
            path.addArc(withCenter: p(0, -0.38), radius: r * 0.52,
                        startAngle: 0, endAngle: .pi * 2, clockwise: true)
            path.move(to: p(0.68, 0.42))
            path.addArc(withCenter: p(0, 0.42), radius: r * 0.68,
                        startAngle: 0, endAngle: .pi * 2, clockwise: true)
        }
        path.close()
        return path
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2 * 0.94
        let path = shapePath(center: c, r: r)
        let (light, deep) = palette
        ctx.saveGState()
        path.addClip()
        let colors = [light.cgColor, deep.cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(grad,
                start: CGPoint(x: c.x - r * 0.4, y: c.y - r),
                end: CGPoint(x: c.x + r * 0.3, y: c.y + r), options: [])
        }
        // 哑光顶部柔光（无镜面高光）
        UIColor.white.withAlphaComponent(0.20).setFill()
        UIBezierPath(ovalIn: CGRect(x: c.x - r * 0.62, y: c.y - r * 0.92,
                                    width: r * 1.1, height: r * 0.62)).fill()
        ctx.restoreGState()
        // 细节：蘑菇斑点 / 灯笼帽檐 / 雪人围巾（减线条）
        if style == 2 {
            UIColor(red: 1, green: 0.96, blue: 0.90, alpha: 0.85).setFill()
            for (dx, dy, rr) in [(-0.45, -0.45, 0.16), (0.42, -0.58, 0.13),
                                 (0.05, -0.78, 0.11)] as [(CGFloat, CGFloat, CGFloat)] {
                UIBezierPath(ovalIn: CGRect(
                    x: c.x + (dx - rr) * r, y: c.y + (dy - rr) * r,
                    width: rr * 2 * r, height: rr * 2 * r)).fill()
            }
        } else if style == 5 {
            deep.setFill()
            UIBezierPath(roundedRect: CGRect(
                x: c.x - r * 0.42, y: c.y - r * 0.98,
                width: r * 0.84, height: r * 0.20),
                cornerRadius: r * 0.09).fill()
            UIBezierPath(roundedRect: CGRect(
                x: c.x - r * 0.42, y: c.y + r * 0.78,
                width: r * 0.84, height: r * 0.20),
                cornerRadius: r * 0.09).fill()
        } else if style == 7 {
            UIColor(red: 0.85, green: 0.38, blue: 0.38, alpha: 1).setFill()
            UIBezierPath(roundedRect: CGRect(
                x: c.x - r * 0.52, y: c.y + r * 0.02,
                width: r * 1.04, height: r * 0.22),
                cornerRadius: r * 0.11).fill()
        }
        drawFace(center: c, r: r)
    }

    private func drawFace(center c: CGPoint, r: CGFloat) {
        let faceY: CGFloat = style == 7 ? -0.42 : (style == 2 ? -0.30 : -0.02)
        let eyeY = c.y + faceY * r
        let eyeDX = r * 0.30
        let ink = UIColor(red: 0.16, green: 0.14, blue: 0.15, alpha: 0.92)
        // 腮红
        UIColor(red: 0.96, green: 0.55, blue: 0.55, alpha: 0.45).setFill()
        for s in [-1, 1] as [CGFloat] {
            UIBezierPath(ovalIn: CGRect(
                x: c.x + s * r * 0.52 - r * 0.13, y: eyeY + r * 0.16,
                width: r * 0.26, height: r * 0.15)).fill()
        }
        ink.setStroke()
        ink.setFill()
        switch mood {
        case .sleep: // 宽闭眼弧，无嘴
            for s in [-1, 1] as [CGFloat] {
                let p = UIBezierPath()
                p.addArc(withCenter: CGPoint(x: c.x + s * eyeDX, y: eyeY - r * 0.06),
                         radius: r * 0.16, startAngle: .pi * 0.15,
                         endAngle: .pi * 0.85, clockwise: true)
                p.lineWidth = max(r * 0.09, 1.4)
                p.lineCapStyle = .round
                p.stroke()
            }
        case .playing: // 大开心弧
            for s in [-1, 1] as [CGFloat] {
                let p = UIBezierPath()
                p.addArc(withCenter: CGPoint(x: c.x + s * eyeDX, y: eyeY + r * 0.08),
                         radius: r * 0.17, startAngle: .pi * 1.12,
                         endAngle: .pi * 1.88, clockwise: true)
                p.lineWidth = max(r * 0.10, 1.5)
                p.lineCapStyle = .round
                p.stroke()
            }
        case .idle: // 大竖椭圆眼＋双高光＋视线游移
            let gaze = sin(phase * 0.7) * r * 0.05
            for s in [-1, 1] as [CGFloat] {
                UIBezierPath(ovalIn: CGRect(
                    x: c.x + s * eyeDX + gaze - r * 0.11,
                    y: eyeY - r * 0.20, width: r * 0.22, height: r * 0.40)).fill()
                UIColor.white.setFill()
                UIBezierPath(ovalIn: CGRect(
                    x: c.x + s * eyeDX + gaze - r * 0.05,
                    y: eyeY - r * 0.14, width: r * 0.09, height: r * 0.09)).fill()
                ink.setFill()
            }
        }
    }
}
#endif
