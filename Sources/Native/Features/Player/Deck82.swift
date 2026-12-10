import UIKit

/// (82) 新台字形工厂＋布局常量＋点按见证（单一出处）。
///
/// Miller 19:20 新令：上一曲/下一曲/播放/暂停/播放列表/队列
/// 图标另做 J/K/L/M 四套样板待挑——本工厂即替换位：台面与
/// 控制台的全部字形只经此处取图，布局代码不焊字形；定版后
/// 只改本文件的核心四字形绘制（prev/next/play/pause＋list），
/// 其余调用点零改动。次级字形走 SF Symbols（苹果风、与控
/// 制台极简口径一致）。
/// (88) 图标集定版 M（几何融合）已于 port91 退役：Miller
/// 2026-11-26 23:16 点选 A4 visionOS 悬浮系定版（样板
/// design-samples-91/icons/icon-set-a4.png，字形源
/// /tmp/iconbuild/gen2.py 的 A4 定义＋gen3.py 双音符），全
/// 仓图标统一换 A4 字形语言：细线条描边字形（play 三角描
/// 边、pause 双圆角矩形、prev/next 竖条＋三角描边、设置＝
/// 三横线＋三圆钮 sliders），钮面走 A4Chrome91 玻璃面
/// （160° 高光渐变＋白 .38 边＋字形柔光晕）。只换字形与
/// 钮面绘制，任何按钮位置/尺寸/布局/功能不动（port91 任务 3）。
enum DeckGlyph82 {

    enum Kind {
        case prev, next, play, pause
        case list, console, consoleNotes, modeRepeat, modeRepeatOne, modeSequence, shuffle
        case sparkles, paw, heart, heartFill, pencil, trash, help
        case layers, speaker, star, starFill, command, sliders
        // (92) 任务 4/11：控制台三格（主题/去处/播放器）与主
        // 页缝版式三态（现行/A 杂志/B 唱片架）的 A4 手绘字形。
        case themePalette92, destGrid92, playerDisc92
        case layoutWall92, layoutMag92, layoutShelf92
        // (87) 四特效钮字形：烟花/孔明灯 SF 无对应符号，手绘
        // 线条（照样片 SVG 路径简化）；雪/风走 SF。
        case fxFirework, fxLantern, fxSnow, fxWind
    }

    static func image(_ kind: Kind, pointSize: CGFloat) -> UIImage? {
        switch kind {
        case .prev, .next, .play, .pause, .list:
            return coreGlyph(kind, pointSize: pointSize)
        case .fxFirework, .fxLantern:
            return fxGlyph(kind, pointSize: pointSize)
        case .console, .sliders:
            // port91：控制台/设置字形换 A4 sliders（三横线＋三圆钮，
            // gen2 A4 settings 定义），SF slider.horizontal.3 退役。
            return slidersGlyph91(pointSize: pointSize)
        case .consoleNotes:
            return notesGlyph91(pointSize: pointSize)
        case .shuffle:
            // (93) B2：shuffle 改手绘路径字形（SF "shuffle"
            // 与同行 A4 手绘字形重量不一致、真机被点名），
            // 与 .list 同画布同线宽；mode 三字形仍走 SF 不动。
            return shuffleGlyph93(pointSize: pointSize)
        case .paw, .heart, .heartFill, .star, .starFill, .command:
            // (92) 任务 4：状态字形换 A4 手绘（SF pawprint/
            // heart/star/command 退役），与核心字形同语言
            // （24 画布、描边 1.4–1.5、round 连接）。
            return stateGlyph92(kind, pointSize: pointSize)
        case .themePalette92, .destGrid92, .playerDisc92,
             .layoutWall92, .layoutMag92, .layoutShelf92:
            // (92) 任务 4/11：控制台三格与版式三态的 A4 手绘。
            return utilityGlyph92(kind, pointSize: pointSize)
        case .fxSnow:
            let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
            return UIImage(systemName: "snowflake", withConfiguration: config)?
                .withRenderingMode(.alwaysTemplate)
        case .fxWind:
            let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
            return UIImage(systemName: "wind", withConfiguration: config)?
                .withRenderingMode(.alwaysTemplate)
        default:
            let name: String
            switch kind {
            case .modeRepeat: name = "repeat"
            case .modeRepeatOne: name = "repeat.1"
            case .modeSequence: name = "list.bullet"
            case .sparkles: name = "sparkles"
            case .paw: name = "pawprint.fill"
            case .heart: name = "heart"
            case .heartFill: name = "heart.fill"
            case .pencil: name = "pencil"
            case .trash: name = "trash"
            case .help: name = "questionmark.circle"
            case .layers: name = "square.3.layers.3d"
            case .speaker: name = "speaker.wave.2.fill"
            case .star: name = "star"
            case .starFill: name = "star.fill"
            case .command: name = "command"
            default: name = "circle"
            }
            let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
            return UIImage(systemName: name, withConfiguration: config)?
                .withRenderingMode(.alwaysTemplate)
        }
    }

    /// 核心五字形手绘（24×24 画布，模板图、白色由 tint 决定）。
    /// port91 A4 visionOS 定版：几何逐字形照 gen2.py 的 A4
    /// 定义（原 48 画布坐标 ÷2 落 24 画布）：play＝三角描边
    /// （线宽 1.7、round join、无填充）；pause＝双圆角矩形
    /// 描边（线宽 1.7、不填充；兜底才填旧双条 x 8.85/
    /// 12.65、y 7.8、w 2.5、h 8.4、rx 1.25）；
    /// prev＝左竖条圆角矩形（x 6.8、w 2.2）＋尖朝左三角描
    /// 边（线宽 1.7）；next 镜像。(96) C 项：四字形描边线
    /// 宽统一 1.7，实测 cov（21pt 栅格估算，千分值）play
    /// ≈56、pause ≈68、prev/next ≈91，同量级。list 无 A4 原定义，按同
    /// 语言补：三横细线（线宽 1.4、round cap）＋三实心圆点。
    private static var loggedIconA4 = false
    /// (93) B1：中央钮字形自证落痕去重（play/pause 各一次）。
    private static var loggedGlyph93 = Set<String>()

    private static func coreGlyph(_ kind: Kind, pointSize: CGFloat) -> UIImage? {
        if !loggedIconA4 {
            loggedIconA4 = true
            Breadcrumbs.log("p91 icon=A4")
        }
        let canvas: CGFloat = 24
        let scale = pointSize / canvas
        let size = CGSize(width: pointSize, height: pointSize)
        let renderer = UIGraphicsImageRenderer(size: size)
        func render93(_ filledPlay: Bool) -> UIImage {
        renderer.image { _ in
            UIColor.white.setFill()
            UIColor.white.setStroke()
            func triStroke(_ points: [(CGFloat, CGFloat)], w: CGFloat) {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: points[0].0 * scale, y: points[0].1 * scale))
                for p in points.dropFirst() {
                    path.addLine(to: CGPoint(x: p.0 * scale, y: p.1 * scale))
                }
                path.close()
                path.lineWidth = w * scale
                path.lineJoinStyle = .round
                path.stroke()
            }
            func rrect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, r: CGFloat) {
                UIBezierPath(roundedRect: CGRect(
                    x: x * scale, y: y * scale, width: w * scale, height: h * scale),
                    cornerRadius: r * scale).fill()
            }
            // (96) C 项：圆角矩形描边（与 triStroke 同语言，
            // 线宽由调用方给 1.7；不填充）。
            func rrectStroke(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
                             r: CGFloat, lw: CGFloat) {
                let path = UIBezierPath(roundedRect: CGRect(
                    x: x * scale, y: y * scale, width: w * scale, height: h * scale),
                    cornerRadius: r * scale)
                path.lineWidth = lw * scale
                path.lineJoinStyle = .round
                path.stroke()
            }
            switch kind {
            case .play:
                // A4 play（gen2 48 画布 M20,16.2 L34.6,24 L20,31.8 ÷2）。
                if filledPlay {
                    // (93) B1 兜底：描边渲染覆盖率过低时改填
                    // 充三角，保证中央钮字形不空（自证见下）。
                    let tri = UIBezierPath()
                    tri.move(to: CGPoint(x: 10 * scale, y: 8.1 * scale))
                    tri.addLine(to: CGPoint(x: 17.3 * scale, y: 12 * scale))
                    tri.addLine(to: CGPoint(x: 10 * scale, y: 15.9 * scale))
                    tri.close()
                    tri.fill()
                } else {
                    triStroke([(10, 8.1), (17.3, 12), (10, 15.9)], w: 1.7)
                }
            case .pause:
                // (96) C 项：双圆角矩形描边（线宽 1.7、不填
                // 充）——与 play/prev/next 同描边语言，全填
                // 充双条退役。矩形居中于旧填充条中心（x 中心
                // 9.9/14.1、h 8.4 不变），宽 1.7：描边外扩后
                // 外宽 3.4、两条间隙 0.8pt 不并条；兜底
                // （filledPlay）仍填旧双条（x 8.85/12.65、
                // w 2.5），见下文 cov 注释。
                if filledPlay {
                    rrect(8.85, 7.8, 2.5, 8.4, r: 1.25)
                    rrect(12.65, 7.8, 2.5, 8.4, r: 1.25)
                } else {
                    rrectStroke(9.05, 7.8, 1.7, 8.4, r: 0.85, lw: 1.7)
                    rrectStroke(13.25, 7.8, 1.7, 8.4, r: 0.85, lw: 1.7)
                }
            case .prev:
                // A4 prev：竖条（x13.6 w4.4 @48 ÷2）＋尖朝左三角描边。
                rrect(6.8, 8.2, 2.2, 7.6, r: 1.1)
                triStroke([(16.9, 8.2), (10.6, 12), (16.9, 15.8)], w: 1.7)
            case .next:
                // A4 next：prev 的水平镜像。
                rrect(15, 8.2, 2.2, 7.6, r: 1.1)
                triStroke([(7.1, 8.2), (13.4, 12), (7.1, 15.8)], w: 1.7)
            case .list:
                // A4 语言补形：三横细线＋三圆点（与 sliders 同族）。
                for y in [7.6, 12, 16.4] as [CGFloat] {
                    let line = UIBezierPath()
                    line.move(to: CGPoint(x: 8.6 * scale, y: y * scale))
                    line.addLine(to: CGPoint(x: 18.5 * scale, y: y * scale))
                    line.lineWidth = 1.4 * scale
                    line.lineCapStyle = .round
                    line.stroke()
                    UIBezierPath(ovalIn: CGRect(
                        x: (5.8 - 1.5) * scale, y: (y - 1.5) * scale,
                        width: 3 * scale, height: 3 * scale)).fill()
                }
            default:
                break
            }
        }
        }
        var image = render93(false)
        if kind == .play || kind == .pause {
            // (93) B1 中央钮无字形自证：图一实锤中央钮只剩
            // 毛玻璃空圆——字形丢失点在「工厂渲染→宿主
            // setImage」链上无任何落痕可判。本处在工厂出口
            // 实测 alpha 覆盖率：cov 以千分值落痕（每字形
            // 每进程一次）；play 覆盖率 <2% 判描边丢失、
            // 当场改填充三角重渲兜底（fb=1），下轮日志据
            // cov/fb 裁决丢失环。(96) C 项：pause 改描边双
            // 条后 cov ≈68（旧填充 ≈73，21pt 栅格估算）；
            // play ≈56、prev/next ≈91，四字形同量级。
            // (94) 94-3：兜底扩到 pause——(93) fb 只对 play
            // 生效是放大因素（DS 对账 B1）；pause cov 过低
            // 同样当场以填充双条重渲（render93(true) 的
            // pause 分支即旧填充双圆角矩形，只作兜底、与常
            // 规描边路径异形）。
            // 注：本处仍只是工厂出口自证，按钮最终渲染层的
            // cov 自证在 HomeWallViewController 的 p94 deck
            // render（94-3 主仪器），两层分工不混。
            let cov = glyphCoverage93(image)
            var fb = 0
            if cov < 0.02, kind == .play || kind == .pause {
                image = render93(true)
                fb = 1
            }
            let name = kind == .play ? "play" : "pause"
            if !loggedGlyph93.contains(name) {
                loggedGlyph93.insert(name)
                Breadcrumbs.log("p93 deck glyph=\(name)"
                    + " cov=\(Int(cov * 1000)) fb=\(fb)")
            }
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    /// (93) B1：字形 alpha 覆盖率实测（0–1）：模板图画进
    /// 位图上下文、数 alpha>8 的像素占比，供中央钮自证。
    private static func glyphCoverage93(_ image: UIImage) -> Double {
        guard let cg = image.cgImage, cg.width > 0, cg.height > 0
        else { return 0 }
        let w = cg.width, h = cg.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &data, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return 0 }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var hit = 0
        for i in stride(from: 3, to: data.count, by: 4) where data[i] > 8 {
            hit += 1
        }
        return Double(hit) / Double(w * h)
    }

    /// (94) 94-3：按钮最终渲染层快照的中心区域字形覆盖
    /// 率（0–1）——宿主对钮 layer 离屏渲染后调本函数，
    /// 只数中心 centerFraction×centerFraction 矩形内的
    /// 「近不透明亮白」像素占比（alpha>200 且 R>200，预
    /// 乘口径）：字形为白色模板 alpha 1 恒达标；A4 渐变
    /// 层 alpha ≤0.15、字形光晕 alpha ≤0.30、blur 离屏
    /// 无背景可采多呈透明/暗色，均达不到此门——故本值
    /// 只认字形本体，不被钮面玻璃层污染。
    static func snapshotCenterCoverage(_ image: UIImage,
                                       centerFraction: CGFloat = 0.6) -> Double {
        guard let cg = image.cgImage, cg.width > 0, cg.height > 0
        else { return 0 }
        let w = cg.width, h = cg.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &data, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return 0 }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let x0 = Int(CGFloat(w) * (1 - centerFraction) / 2)
        let x1 = w - x0
        let y0 = Int(CGFloat(h) * (1 - centerFraction) / 2)
        let y1 = h - y0
        guard x1 > x0, y1 > y0 else { return 0 }
        var hit = 0
        for y in y0..<y1 {
            var i = (y * w + x0) * 4
            for _ in x0..<x1 {
                if data[i + 3] > 200, data[i] > 200 { hit += 1 }
                i += 4
            }
        }
        return Double(hit) / Double((x1 - x0) * (y1 - y0))
    }

    /// (94) 94-3：填充路径字形直出——按钮最终渲染层 cov
    /// 过低时的当场兜底图（play＝填充三角、pause＝填充
    /// 双条，几何与 coreGlyph 的 A4 定义同源同画布），宿
    /// 主以此替换钮图，保证字形不依赖描边渲染链存活。
    /// 其余字形无填充兜底（返回 nil，宿主只落痕不替换）。
    static func filledFallbackImage(_ kind: Kind, pointSize: CGFloat) -> UIImage? {
        guard kind == .play || kind == .pause else { return nil }
        let scale = pointSize / 24
        let size = CGSize(width: pointSize, height: pointSize)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.white.setFill()
            if kind == .play {
                let tri = UIBezierPath()
                tri.move(to: CGPoint(x: 10 * scale, y: 8.1 * scale))
                tri.addLine(to: CGPoint(x: 17.3 * scale, y: 12 * scale))
                tri.addLine(to: CGPoint(x: 10 * scale, y: 15.9 * scale))
                tri.close()
                tri.fill()
            } else {
                for x in [8.85, 12.65] as [CGFloat] {
                    UIBezierPath(roundedRect: CGRect(
                        x: x * scale, y: 7.8 * scale,
                        width: 2.5 * scale, height: 8.4 * scale),
                        cornerRadius: 1.25 * scale).fill()
                }
            }
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    /// (93) B2：shuffle 手绘路径字形（24 画布、模板图）：
    /// 两条贝塞尔股线中心交叉、各右端带箭头（经典 shuffle
    /// 形）；线宽 1.4 与 .list 实查对齐（coreGlyph list 横
    /// 线 1.4）、圆头线帽＋圆连接，与同行 A4 手绘同重量。
    /// modeRepeat/modeRepeatOne/modeSequence 仍走 SF 不动。
    private static func shuffleGlyph93(pointSize: CGFloat) -> UIImage? {
        let scale = pointSize / 24
        let size = CGSize(width: pointSize, height: pointSize)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { _ in
            UIColor.white.setStroke()
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * scale, y: y * scale)
            }
            func strand(_ y0: CGFloat, _ y1: CGFloat) {
                let p = UIBezierPath()
                p.move(to: pt(3.8, y0))
                p.addCurve(to: pt(20.2, y1),
                           controlPoint1: pt(9.5, y0),
                           controlPoint2: pt(14.5, y1))
                p.lineWidth = 1.4 * scale
                p.lineCapStyle = .round
                p.stroke()
                // 箭头：尖端 (20.2, y1)＋两翼回折（股线末端
                // 切线近水平、两翼上下对称）。
                let head = UIBezierPath()
                head.move(to: pt(16.9, y1 - 2.9))
                head.addLine(to: pt(20.2, y1))
                head.addLine(to: pt(16.9, y1 + 2.9))
                head.lineWidth = 1.4 * scale
                head.lineCapStyle = .round
                head.lineJoinStyle = .round
                head.stroke()
            }
            strand(6.8, 17.2)   // 左上股 → 右下
            strand(17.2, 6.8)   // 左下股 → 右上（中心交叉）
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    /// port91 A4 设置字形（gen2 A4 settings，48 画布 ÷2）：
    /// 三横线（y 8.75/12/15.25、x 7–17、白 .85、线宽 1.4）
    /// ＋三圆钮（r 2、位于 (13.5,8.75)/(10,12)/(13,15.25)、
    /// 填充白 .30＋描边 1.15）。模板图的 alpha 层次在 tint
    /// 渲染下保留（半透部分以 tint 半透出）。
    private static func slidersGlyph91(pointSize: CGFloat) -> UIImage? {
        let scale = pointSize / 24
        let size = CGSize(width: pointSize, height: pointSize)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { _ in
            for (cy, cx) in [(8.75, 13.5), (12, 10), (15.25, 13)] as [(CGFloat, CGFloat)] {
                let line = UIBezierPath()
                line.move(to: CGPoint(x: 7 * scale, y: cy * scale))
                line.addLine(to: CGPoint(x: 17 * scale, y: cy * scale))
                line.lineWidth = 1.4 * scale
                line.lineCapStyle = .round
                UIColor.white.withAlphaComponent(0.85).setStroke()
                line.stroke()
                let knob = UIBezierPath(ovalIn: CGRect(
                    x: (cx - 2) * scale, y: (cy - 2) * scale,
                    width: 4 * scale, height: 4 * scale))
                UIColor.white.withAlphaComponent(0.30).setFill()
                knob.fill()
                UIColor.white.setStroke()
                knob.lineWidth = 1.15 * scale
                knob.stroke()
            }
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    /// (92) 任务 4：状态字形 A4 手绘（24 画布、模板图）：
    /// paw＝主垫＋四趾填充（爪印本体语义）；heart/star 描边
    /// 1.5/1.4、Fill 版同路径填充；command＝四角环＋中央方
    /// 的织纹近似（16pt 级可辨）。与核心字形同 round 纪律。
    private static func stateGlyph92(_ kind: Kind, pointSize: CGFloat) -> UIImage? {
        let scale = pointSize / 24
        let size = CGSize(width: pointSize, height: pointSize)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { _ in
            UIColor.white.setFill()
            UIColor.white.setStroke()
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * scale, y: y * scale)
            }
            func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
                UIBezierPath(ovalIn: CGRect(
                    x: x * scale, y: y * scale,
                    width: w * scale, height: h * scale)).fill()
            }
            switch kind {
            case .paw:
                oval(8.2, 13.4, 7.6, 6.2)          // 主垫
                oval(3.9, 8.9, 3.0, 3.9)           // 趾 ×4
                oval(7.7, 6.2, 3.0, 3.9)
                oval(13.3, 6.2, 3.0, 3.9)
                oval(17.1, 8.9, 3.0, 3.9)
            case .heart, .heartFill:
                let p = UIBezierPath()
                p.move(to: pt(12, 20.2))
                p.addCurve(to: pt(4.2, 10.6),
                           controlPoint1: pt(7.2, 16.4),
                           controlPoint2: pt(4.2, 13.6))
                p.addCurve(to: pt(8.4, 5.0),
                           controlPoint1: pt(4.2, 7.9),
                           controlPoint2: pt(5.9, 5.0))
                p.addCurve(to: pt(12, 7.6),
                           controlPoint1: pt(10.0, 5.0),
                           controlPoint2: pt(11.3, 6.1))
                p.addCurve(to: pt(15.6, 5.0),
                           controlPoint1: pt(12.7, 6.1),
                           controlPoint2: pt(14.0, 5.0))
                p.addCurve(to: pt(19.8, 10.6),
                           controlPoint1: pt(18.1, 5.0),
                           controlPoint2: pt(19.8, 7.9))
                p.addCurve(to: pt(12, 20.2),
                           controlPoint1: pt(19.8, 13.6),
                           controlPoint2: pt(16.8, 16.4))
                p.close()
                p.lineJoinStyle = .round
                if kind == .heartFill {
                    p.fill()
                } else {
                    p.lineWidth = 1.5 * scale
                    p.stroke()
                }
            case .star, .starFill:
                let p = UIBezierPath()
                let cx: CGFloat = 12, cy: CGFloat = 12
                let rO: CGFloat = 7.6, rI: CGFloat = 3.15
                for i in 0..<10 {
                    let r = i % 2 == 0 ? rO : rI
                    let a = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5
                    let point = pt(cx + r * cos(a), cy + r * sin(a))
                    if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
                }
                p.close()
                p.lineJoinStyle = .round
                if kind == .starFill {
                    p.fill()
                } else {
                    p.lineWidth = 1.4 * scale
                    p.stroke()
                }
            case .command:
                // 四角环（r 2.7）＋横竖织线＋中央方，描边 1.5。
                for (cx, cy) in [(7.2, 7.2), (16.8, 7.2),
                                 (7.2, 16.8), (16.8, 16.8)] as [(CGFloat, CGFloat)] {
                    let ring = UIBezierPath(ovalIn: CGRect(
                        x: (cx - 2.7) * scale, y: (cy - 2.7) * scale,
                        width: 5.4 * scale, height: 5.4 * scale))
                    ring.lineWidth = 1.5 * scale
                    ring.stroke()
                }
                let weave = UIBezierPath()
                for (x1, y1, x2, y2) in [
                    (9.9, 7.2, 14.1, 7.2), (9.9, 16.8, 14.1, 16.8),
                    (7.2, 9.9, 7.2, 14.1), (16.8, 9.9, 16.8, 14.1),
                ] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                    weave.move(to: pt(x1, y1))
                    weave.addLine(to: pt(x2, y2))
                }
                weave.lineWidth = 1.5 * scale
                weave.stroke()
                let box = UIBezierPath(rect: CGRect(
                    x: 9.45 * scale, y: 9.45 * scale,
                    width: 5.1 * scale, height: 5.1 * scale))
                box.lineWidth = 1.5 * scale
                box.stroke()
            default:
                break
            }
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    /// (92) 任务 4/11：功能字形 A4 手绘（24 画布、描边
    /// 1.4–1.5）：主题＝调色板圆盘＋三色点；去处＝2×2 圆角
    /// 格；播放器＝圆盘＋实心播三角；版式三态——现行＝不
    /// 规则拼贴四格、A 杂志＝方图＋文行、B 唱片架＝大方
    /// 盘＋唱芯＋基线，三态轮廓互不混同。
    private static func utilityGlyph92(_ kind: Kind, pointSize: CGFloat) -> UIImage? {
        let scale = pointSize / 24
        let size = CGSize(width: pointSize, height: pointSize)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { _ in
            UIColor.white.setFill()
            UIColor.white.setStroke()
            func rrectStroke(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat,
                             _ h: CGFloat, _ r: CGFloat, _ lw: CGFloat = 1.5) {
                let p = UIBezierPath(roundedRect: CGRect(
                    x: x * scale, y: y * scale,
                    width: w * scale, height: h * scale),
                    cornerRadius: r * scale)
                p.lineWidth = lw * scale
                p.stroke()
            }
            func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat,
                      _ lw: CGFloat = 1.4) {
                let p = UIBezierPath()
                p.move(to: CGPoint(x: x1 * scale, y: y1 * scale))
                p.addLine(to: CGPoint(x: x2 * scale, y: y2 * scale))
                p.lineWidth = lw * scale
                p.lineCapStyle = .round
                p.stroke()
            }
            func dot(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) {
                UIBezierPath(ovalIn: CGRect(
                    x: (cx - r) * scale, y: (cy - r) * scale,
                    width: 2 * r * scale, height: 2 * r * scale)).fill()
            }
            switch kind {
            case .themePalette92:
                let disc = UIBezierPath(ovalIn: CGRect(
                    x: 5 * scale, y: 5 * scale,
                    width: 14 * scale, height: 14 * scale))
                disc.lineWidth = 1.5 * scale
                disc.stroke()
                dot(9.2, 10, 1.3)
                dot(14.6, 9.2, 1.3)
                dot(10.6, 14.6, 1.3)
            case .destGrid92:
                rrectStroke(5, 5, 6.2, 6.2, 1.6)
                rrectStroke(12.8, 5, 6.2, 6.2, 1.6)
                rrectStroke(5, 12.8, 6.2, 6.2, 1.6)
                rrectStroke(12.8, 12.8, 6.2, 6.2, 1.6)
            case .playerDisc92:
                let disc = UIBezierPath(ovalIn: CGRect(
                    x: 4.6 * scale, y: 4.6 * scale,
                    width: 14.8 * scale, height: 14.8 * scale))
                disc.lineWidth = 1.5 * scale
                disc.stroke()
                let tri = UIBezierPath()
                tri.move(to: CGPoint(x: 10.2 * scale, y: 9.2 * scale))
                tri.addLine(to: CGPoint(x: 15.2 * scale, y: 12 * scale))
                tri.addLine(to: CGPoint(x: 10.2 * scale, y: 14.8 * scale))
                tri.close()
                tri.fill()
            case .layoutWall92:
                rrectStroke(4.5, 4.5, 7, 7, 1.6, 1.4)
                rrectStroke(12.5, 4.5, 7, 5.2, 1.4, 1.4)
                rrectStroke(4.5, 12.5, 5.2, 7, 1.4, 1.4)
                rrectStroke(10.7, 10.7, 8.8, 8.8, 1.6, 1.4)
            case .layoutMag92:
                rrectStroke(4.5, 5, 6, 6, 1.4, 1.4)
                line(12.3, 6.6, 19.5, 6.6)
                line(12.3, 9.8, 17.5, 9.8)
                line(4.5, 15.4, 19.5, 15.4)
                line(4.5, 18.6, 15, 18.6)
            case .layoutShelf92:
                rrectStroke(5.2, 3.8, 13.6, 13.6, 2, 1.4)
                let hub = UIBezierPath(ovalIn: CGRect(
                    x: 9.8 * scale, y: 8.4 * scale,
                    width: 4.4 * scale, height: 4.4 * scale))
                hub.lineWidth = 1.2 * scale
                hub.stroke()
                line(4, 20.4, 20, 20.4)
            default:
                break
            }
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    /// (87) 特效字形手绘（24×24 画布、描边模板图）：烟花＝
    /// 中心点＋8 条放射线＋底座两脚；孔明灯＝灯体轮廓＋顶
    /// 线＋灯口线＋中央小火芯（填充小水滴）。照样片控制台
    /// 四钮 SVG 的几何简化，线宽 1.7/24 比例。
    private static func fxGlyph(_ kind: Kind, pointSize: CGFloat) -> UIImage? {
        let scale = pointSize / 24
        let size = CGSize(width: pointSize, height: pointSize)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { _ in
            UIColor.white.setStroke()
            UIColor.white.setFill()
            func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, w: CGFloat = 1.4) {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: x1 * scale, y: y1 * scale))
                path.addLine(to: CGPoint(x: x2 * scale, y: y2 * scale))
                path.lineWidth = w * scale
                path.lineCapStyle = .round
                path.stroke()
            }
            switch kind {
            case .fxFirework:
                // 放射光丝（样片 fwBtn：上/左上/右上/左/右/左下/右下 7 线＋竖线）。
                line(12, 10.2, 12, 3.4)
                line(12, 10.2, 6.6, 5.6)
                line(12, 10.2, 17.4, 5.6)
                line(12, 10.2, 4.9, 9.7)
                line(12, 10.2, 19.1, 9.7)
                line(12, 10.2, 7.7, 14.9)
                line(12, 10.2, 16.3, 14.9)
                UIBezierPath(ovalIn: CGRect(x: 10.9 * scale, y: 9.1 * scale,
                                             width: 2.2 * scale, height: 2.2 * scale)).fill()
                // 底座。
                line(10.9, 20.8, 12, 16.3, w: 1.5)
                line(13.1, 20.8, 12, 16.3, w: 1.5)
            case .fxLantern:
                // 灯体：顶部横线起、两侧弧线收至灯口。
                line(8.4, 3.8, 15.6, 3.8)
                let body = UIBezierPath()
                body.move(to: CGPoint(x: 8.7 * scale, y: 3.8 * scale))
                body.addCurve(to: CGPoint(x: 9.5 * scale, y: 17.1 * scale),
                              controlPoint1: CGPoint(x: 7.2 * scale, y: 6.4 * scale),
                              controlPoint2: CGPoint(x: 6.3 * scale, y: 12.5 * scale))
                body.move(to: CGPoint(x: 15.3 * scale, y: 3.8 * scale))
                body.addCurve(to: CGPoint(x: 14.5 * scale, y: 17.1 * scale),
                              controlPoint1: CGPoint(x: 16.8 * scale, y: 6.4 * scale),
                              controlPoint2: CGPoint(x: 17.7 * scale, y: 12.5 * scale))
                body.lineWidth = 1.4 * scale
                body.lineCapStyle = .round
                body.stroke()
                line(9.5, 17.1, 14.5, 17.1)
                // 火芯：小水滴填充。
                let flame = UIBezierPath()
                flame.move(to: CGPoint(x: 12 * scale, y: 13.6 * scale))
                flame.addCurve(to: CGPoint(x: 12 * scale, y: 16.5 * scale),
                               controlPoint1: CGPoint(x: 13.1 * scale, y: 14.8 * scale),
                               controlPoint2: CGPoint(x: 13.1 * scale, y: 15.6 * scale))
                flame.addCurve(to: CGPoint(x: 12 * scale, y: 16.5 * scale),
                               controlPoint1: CGPoint(x: 10.9 * scale, y: 15.6 * scale),
                               controlPoint2: CGPoint(x: 10.9 * scale, y: 14.8 * scale))
                flame.close()
                flame.fill()
            default:
                break
            }
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    /// port91 控制台入口字形（Miller 23:11 定版）：双音符
    /// **上下对称**——单个实心八分音符（gen3.py 的 A4
    /// note_solid，48 画布 ÷2 落 24 画布）＋其绕画布中心
    /// (12,12) 旋转 180° 的副本，构成中心对称。单符几何：
    /// 符头椭圆心 (9.1,10.8)、rx 2.45/ry 1.8、倾 −16°；符
    /// 干 x 10.8、y 5.2–11.1、宽 1.25 圆角；符尾贝塞尔旗
    /// 面 M(12.05,5.2) C(14.3,5.9)(15.3,7.6)(15,10)
    /// C(14.5,8.2)(13.6,7.3)(12.05,6.7) Z。
    private static func notesGlyph91(pointSize: CGFloat) -> UIImage? {
        let scale = pointSize / 24
        let size = CGSize(width: pointSize, height: pointSize)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { context in
            let cg = context.cgContext
            UIColor.white.setFill()
            func note() {
                // 符头：倾斜椭圆。
                cg.saveGState()
                cg.translateBy(x: 9.1 * scale, y: 10.8 * scale)
                cg.rotate(by: -16 * .pi / 180)
                UIBezierPath(ovalIn: CGRect(
                    x: -2.45 * scale, y: -1.8 * scale,
                    width: 4.9 * scale, height: 3.6 * scale)).fill()
                cg.restoreGState()
                // 符干：圆角矩形。
                UIBezierPath(roundedRect: CGRect(
                    x: 10.8 * scale, y: 5.2 * scale,
                    width: 1.25 * scale, height: 5.9 * scale),
                    cornerRadius: 0.55 * scale).fill()
                // 符尾：贝塞尔旗面。
                let tail = UIBezierPath()
                tail.move(to: CGPoint(x: 12.05 * scale, y: 5.2 * scale))
                tail.addCurve(to: CGPoint(x: 15 * scale, y: 10 * scale),
                              controlPoint1: CGPoint(x: 14.3 * scale, y: 5.9 * scale),
                              controlPoint2: CGPoint(x: 15.3 * scale, y: 7.6 * scale))
                tail.addCurve(to: CGPoint(x: 12.05 * scale, y: 6.7 * scale),
                              controlPoint1: CGPoint(x: 14.5 * scale, y: 8.2 * scale),
                              controlPoint2: CGPoint(x: 13.6 * scale, y: 7.3 * scale))
                tail.close()
                tail.fill()
            }
            note()
            // 180° 中心对称副本（绕 (12,12)）。
            cg.saveGState()
            cg.translateBy(x: 12 * scale, y: 12 * scale)
            cg.rotate(by: .pi)
            cg.translateBy(x: -12 * scale, y: -12 * scale)
            note()
            cg.restoreGState()
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    /// 花朵进度把手（E 定版：白花瓣＋琥珀心），非模板图。
    static func flowerImage(size: CGFloat = 22) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { context in
            let cg = context.cgContext
            let center = CGPoint(x: size / 2, y: size / 2)
            // 六瓣白花瓣（椭圆绕中心 60° 一瓣）。
            UIColor.white.setFill()
            for i in 0..<6 {
                cg.saveGState()
                cg.translateBy(x: center.x, y: center.y)
                cg.rotate(by: CGFloat(i) * .pi / 3)
                let petal = UIBezierPath(ovalIn: CGRect(
                    x: -size * 0.115, y: -size * 0.46,
                    width: size * 0.23, height: size * 0.34))
                petal.fill()
                cg.restoreGState()
            }
            // 琥珀花心。
            UIColor(red: 0.96, green: 0.66, blue: 0.10, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(
                x: center.x - size * 0.13, y: center.y - size * 0.13,
                width: size * 0.26, height: size * 0.26)).fill()
        }
    }
}

/// (82) 台面布局常量（单一出处，四页同值）。
enum DeckLayout82 {
    /// 展开高单一出处在 MiniBarQuickRowView.expandedBarHeight
    /// （现值 84，(87) 换代定版）。(89) 清账：本枚举原有
    /// expandedHeight=70 死常数（(84) 复原值、未跟 (87)
    /// 改版、全仓零引用）已删除，防误读。
    static let collapsedHeight: CGFloat = 16
    /// 收起态小白条：(83) 第 5 条图像量测对齐系统 home
    /// indicator（量测账见 delivery-83-report：图三系统条
    /// 420×15px @3x、底边距屏底 24px、圆角约 7.5px）——
    /// 宽 140、高 5、底边距屏底 8、圆角 2.5（全胶囊）。
    /// (82) 的 134 系文档常数、与实测不符，本版盖过。
    /// (84) 第 2 条：尺寸口径不变（与该方向系统小白线一
    /// 致），变的只是纵向位置——见 DeckLayout84（条贴在
    /// 小白线上方、不重合，复原 (80) 锚法）。
    static let collapsedTrackWidth: CGFloat = 140
    static let collapsedTrackHeight: CGFloat = 5
    static let collapsedBottomGap: CGFloat = 8
    static let collapsedCornerRadius: CGFloat = 2.5
    static let deckCornerRadius: CGFloat = 35

    // MARK: (102) 第 5 项播放台根治——几何单源（全宿主同值）
    //
    // 病一（把手出台）：展开态轨道底锚（变量名 TrackTopC、
    // 实为 progressTrack.bottom = bar.bottom − 2）＋轨高 3
    // ＋把手心锚轨心 → 轨心距台底 3.5、14pt 把手底边恒出台
    // 底 3.5pt（(96) 已把修法写进注释、激活约束没落地）。
    // 根治：轨道底距由公式算死——把手底边距台底留
    // knobBottomClearance102：
    //   inset = clearance + knob/2 − track/2
    //         = 1.5 + 7 − 1.5 = 7。
    // 三宿主展开态轨道底锚一律写本常量，不许再写字面量。
    static let knobDiameter102: CGFloat = 14
    static let expandedTrackHeight102: CGFloat = 3
    static let knobBottomClearance102: CGFloat = 1.5
    static var expandedTrackBottomInset102: CGFloat {
        knobBottomClearance102 + knobDiameter102 / 2
            - expandedTrackHeight102 / 2
    }
    /// 按现行公式回算把手底边出台量（>0 即出台）：旧锚
    /// inset=2 时 = 7 − (2 + 1.5) = 3.5，与诊断逐点吻合；
    /// 新锚 inset=7 时 = −1.5（台内留白）。
    static func knobOverflowBelow102(trackBottomInset: CGFloat) -> CGFloat {
        knobDiameter102 / 2 - (trackBottomInset + expandedTrackHeight102 / 2)
    }

    // 病二（四层四圆角）：台身/毛玻璃/玻璃罩/主题层曾各
    // 写 36/36/42/35——形态收口只回写台身＋毛玻璃 36、玻
    // 璃罩停在构建初值 42、主题层自带硬编码 35，两条圆弧
    // 不共心即露边。根治：展开圆角恒为当前台高之半（胶囊
    // 定义）、收起圆角单源 8；四层每次写值都经本出处，
    // 主题层经 MiniPlayerThemeLayer.setCornerRadius 回写。
    static var expandedRadius102: CGFloat {
        MiniBarQuickRowView.expandedBarHeight / 2
    }
    static func radius102(collapsed: Bool, barHeight: CGFloat) -> CGFloat {
        collapsed ? collapsedBarRadius102 : barHeight / 2
    }
    static let collapsedBarRadius102: CGFloat = 8

    /// (110) A 旧口径（shellPath110 路径单源＋DeckShell110
    /// 「共用同一 mask」）已按 DS 对账裁决（2026-11-29 全量
    /// 评审第 1 条）废止：CALayer 的 mask 只能挂在一个
    /// layer 上，多宿主同场共用同一 mask 对象必然抢挂。
    /// 单源改在参数层——见 DeckThemeLayoutSpec：每宿主在
    /// 自己 layout 收口时从单源参数生成自己的 mask。
    /// 另注记 (109) 日志判读修正：旧「radii 42.0 vs 8.0」
    /// 是展开与细条跨形态误比、同形态四宿主半径一致，
    /// 不是半径双源实锤；真盲点是旧落痕只验 model 值
    /// （cornerRadius 读回＋帧等式＋clip 布尔），呈现层
    /// 实际值从未被验过——本版落痕改验 presentationLayer
    /// （DeckGeometry102.logPresentation110）。
}

/// (110) A 改版：播放台主题层几何参数单源（DS 裁决第 1
/// 条）——集中持有四角半径、顶边偏移、mask path 生成
/// 参数与内容裁切比例（按宿主形态：展开/细条/两行）。
/// 本结构只出参数、不持有任何 layer：每宿主从本单源
/// 生成并持有自己的 CAShapeLayer mask（见
/// MiniPlayerThemeLayer.applyShellMask110），不存在跨
/// 宿主共用的 mask 对象。
struct DeckThemeLayoutSpec {
    let cornerTopLeft: CGFloat
    let cornerTopRight: CGFloat
    let cornerBottomLeft: CGFloat
    let cornerBottomRight: CGFloat
    /// 主题层顶边相对胶囊壳顶边的偏移（现行装配恒 0：
    /// 主题层全幅钉壳四边）。
    let topOffset: CGFloat
    let collapsed: Bool
    let twoRow: Bool

    /// 四角期望值（落痕逐角比对顺序：TL/TR/BL/BR）。
    var corners: [CGFloat] {
        [cornerTopLeft, cornerTopRight,
         cornerBottomLeft, cornerBottomRight]
    }
    /// 现行三工厂的四角恒同值（胶囊定义），统一半径即
    /// 任一角；mask path 按此值生成。
    var uniformRadius: CGFloat { cornerTopLeft }
    var formName: String {
        twoRow ? "tworow" : (collapsed ? "thin" : "full")
    }

    /// 展开/细条形态工厂：半径走 radius102 单源（展开＝
    /// 台高之半、收起＝collapsedBarRadius102）。
    static func make(collapsed: Bool) -> DeckThemeLayoutSpec {
        let r = DeckLayout82.radius102(
            collapsed: collapsed,
            barHeight: MiniBarQuickRowView.expandedBarHeight)
        return DeckThemeLayoutSpec(
            cornerTopLeft: r, cornerTopRight: r,
            cornerBottomLeft: r, cornerBottomRight: r,
            topOffset: 0, collapsed: collapsed, twoRow: false)
    }

    /// 歌单两行胶囊形态工厂：半径走 PlaylistLayout101
    /// 两行角单源（30）。
    static func twoRow() -> DeckThemeLayoutSpec {
        let r = PlaylistLayout101.capsuleTwoRowCorner
        return DeckThemeLayoutSpec(
            cornerTopLeft: r, cornerTopRight: r,
            cornerBottomLeft: r, cornerBottomRight: r,
            topOffset: 0, collapsed: false, twoRow: true)
    }

    /// mask path 生成（参数单源出口）：半径钳到短边之半
    /// 后按 rect 生成圆角路径。各宿主以本函数＋自身
    /// bounds/rect 生成各自的 mask path，不共享对象。
    func maskPath(in rect: CGRect) -> CGPath {
        let r = max(0, min(uniformRadius,
                           min(rect.width, rect.height) / 2))
        return CGPath(roundedRect: rect, cornerWidth: r,
                      cornerHeight: r, transform: nil)
    }

    /// 内容裁切比例（细条 contentsRect 口径）：主题图
    /// scaleAspectFill 在 viewSize 内实际可见的源图归一
    /// 化 rect——与 UIImageView aspect-fill 的裁切数学
    /// 同式，供细条落痕验「裁切条而非拉伸」（宽高任一
    /// <1 即该轴有裁切；=1/1 为整图缩放、无裁切）。
    func aspectFillCropRect(imageSize: CGSize,
                            viewSize: CGSize) -> CGRect? {
        guard imageSize.width > 0, imageSize.height > 0,
              viewSize.width > 0, viewSize.height > 0 else { return nil }
        let scale = max(viewSize.width / imageSize.width,
                        viewSize.height / imageSize.height)
        let visibleW = viewSize.width / scale
        let visibleH = viewSize.height / scale
        return CGRect(x: (imageSize.width - visibleW) / 2 / imageSize.width,
                      y: (imageSize.height - visibleH) / 2 / imageSize.height,
                      width: visibleW / imageSize.width,
                      height: visibleH / imageSize.height)
    }
}

/// (113) §一.1＋§七.1d：动画按 keyPath 剥离——遍历 layer
/// 的 animationKeys()，凡 CAPropertyAnimation 的 keyPath
/// 命中目标集（含 CAAnimationGroup 展开子动画递归检查）
/// 一律移除。(111) 的 removeAnimation(forKey:"cornerRadius")
/// 按 key 定点清除对 group/异 key/系统生成 key 全部落空
/// （log-111-analysis §1.4）；(112) 日志又证实被钉死的不
/// 只 cornerRadius，还有帧宽（pw=257）与中心（pcx=256）
/// ——bounds/position 类动画同样残留（log-112-analysis
/// §七.1d，与 (111) DS 的 A2 互证）。剥离条数 >0 落
/// p113 deck strip；groups=1 表示被剥动画含动画组。
enum DeckAnimStrip113 {
    /// 帧/圆角类 keyPath 集（bar/blur/glass/theme 四层用）。
    static let frameKeyPaths: Set<String> = [
        "cornerRadius", "bounds", "position",
    ]

    /// 递归判动画（含组内子动画）是否命中 keyPath 集，
    /// 第二返回值＝路径上是否经过动画组。
    private static func matches(_ anim: CAAnimation,
                                keyPaths: Set<String>)
        -> (hit: Bool, viaGroup: Bool) {
        if let group = anim as? CAAnimationGroup {
            for sub in group.animations ?? [] {
                let r = matches(sub, keyPaths: keyPaths)
                if r.hit { return (true, true) }
            }
            return (false, true)
        }
        guard let prop = anim as? CAPropertyAnimation,
              let kp = prop.keyPath else { return (false, false) }
        return (keyPaths.contains(kp), false)
    }

    @discardableResult
    static func strip(layer: CALayer?, host: String, name: String,
                      keyPaths: Set<String> = frameKeyPaths) -> Int {
        guard let layer else { return 0 }
        var removed: [String] = []
        var groups = 0
        for key in layer.animationKeys() ?? [] {
            guard let anim = layer.animation(forKey: key)
            else { continue }
            let r = matches(anim, keyPaths: keyPaths)
            if r.hit {
                if r.viaGroup || anim is CAAnimationGroup {
                    groups = 1
                }
                layer.removeAnimation(forKey: key)
                removed.append(key)
            }
        }
        if !removed.isEmpty {
            Breadcrumbs.log("p113 deck strip host=\(host)"
                + " layer=\(name) n=\(removed.count)"
                + " keys=\(removed.joined(separator: ","))"
                + " groups=\(groups)")
        }
        return removed.count
    }

    /// (113) §一.2①：bar 层动画全量 dump——cornerOk=0 时
    /// 落 p113 deck anim，供「残留 vs 被重加 vs group」
    /// 分判（keyPath/toValue/fillMode/removedOnCompletion/
    /// beginTime 已过时长，group 展开）。
    static func dumpAnim113(host: String, page: String, bar: UIView) {
        let layer = bar.layer
        let keys = layer.animationKeys() ?? []
        var details: [String] = []
        func describe(_ anim: CAAnimation, _ prefix: String) {
            if let group = anim as? CAAnimationGroup {
                details.append("\(prefix):group")
                for (i, sub) in (group.animations ?? []).enumerated() {
                    describe(sub, "\(prefix).\(i)")
                }
                return
            }
            guard let prop = anim as? CAPropertyAnimation else {
                details.append("\(prefix):other")
                return
            }
            let elapsed = prop.beginTime > 0
                ? Int((CACurrentMediaTime() - prop.beginTime) * 1000)
                : -1
            let kp = prop.keyPath ?? "-"
            let to = (prop as? CABasicAnimation)
                .map { String(describing: $0.toValue) } ?? "-"
            let fill = prop.fillMode.rawValue
            let roc = prop.isRemovedOnCompletion ? 1 : 0
            var line = prefix + ":kp=" + kp
            line += ",to=" + to
            line += ",fill=" + fill
            line += ",roc=" + String(roc)
            line += ",el=" + String(elapsed)
            details.append(line)
        }
        for key in keys {
            if let anim = layer.animation(forKey: key) {
                describe(anim, key)
            }
        }
        Breadcrumbs.log("p113 deck anim host=\(host) page=\(page)"
            + " keys=\(keys.joined(separator: ","))"
            + " detail=\(details.joined(separator: ";"))")
    }
}

/// (110) A 改版：播放台四层几何收口唯一入口——按
/// DeckThemeLayoutSpec 参数单源写值：四层圆角同写 spec
/// 半径；主题层从 spec 生成自己的 mask（不与任何宿主
/// 共用 mask 对象）；全部写值包 CATransaction 禁隐式
/// 动画（防动画中间态被当成贴合结论或继续翻车）。
/// 阴影层与裁剪层分离：带阴影的台身（bar.layer
/// shadowOpacity>0 的三宿主）恒不裁（clipsToBounds=
/// false，阴影才出得来），裁剪只落在内容层（blur/
/// glass/theme 各自 clipsToBounds=true＋主题层自有
/// mask）；无阴影的搜索台本体保留其 (107) 兜底裁剪，
/// 不在此强改。
enum DeckShell110 {
    static func apply(bar: UIView?, blur: UIView?, glass: UIView?,
                      theme: MiniPlayerThemeLayer?, collapsed: Bool,
                      host: String = "?") {
        apply(spec: DeckThemeLayoutSpec.make(collapsed: collapsed),
              bar: bar, blur: blur, glass: glass, theme: theme,
              host: host)
    }

    static func apply(spec: DeckThemeLayoutSpec,
                      bar: UIView?, blur: UIView?, glass: UIView?,
                      theme: MiniPlayerThemeLayer?,
                      host: String = "?") {
        let radius = spec.uniformRadius
        // (114) 第 4 条③：morph 同 animator——本收口若被宿
        // 主在 UIView 动画块内调用（形态切换的弹簧块，块
        // 内还要 layoutIfNeeded 驱动约束帧动画），圆角不
        // 再摘除块上下文瞬时写值：四层半径以普通写值进同
        // 一动画上下文（backing layer 的隐式动画继承块的
        // 时长/弹簧曲线——(111) 已实证块内写 cornerRadius
        // 会挂隐式动画，本版反其道用之），与帧同 animator
        // 同步到达；主题 mask 的 path 不是 view 属性、块
        // 上下文带不动，单独挂 CABasicAnimation（path，
        // from 旧 path，时长＝块时长，曲线为系统弹簧控制
        // 点近似 (0.30, 1.35, 0.44, 1.0)——mask 曲线为近
        // 似、四层半径为精确继承，报告口径以此为准）。
        // 块外（appear/落定等静态收口）维持 (113) 瞬时路
        // 径一字不变。
        if UIView.inheritedAnimationDuration > 0 {
            bar?.layer.cornerRadius = radius
            if let bar, bar.layer.shadowOpacity > 0 {
                bar.clipsToBounds = false
            }
            blur?.layer.cornerRadius = radius
            blur?.clipsToBounds = true
            glass?.layer.cornerRadius = radius
            glass?.clipsToBounds = true
            if let theme {
                var rect: CGRect?
                if let bar, bar !== theme {
                    bar.layoutIfNeeded()
                    rect = theme.convert(bar.bounds, from: bar)
                }
                theme.applyShellMaskMorph114(spec, rect: rect)
                theme.assertThemeCrop110()
            }
            return
        }
        // (111) 圆角互串根治：本收口常被宿主在 UIView 弹簧
        // 动画块内调用（歌单页 collapse/expand 把 setMiniBar-
        // Form 放进 animate 块「随动画走」），块内上下文给
        // cornerRadius 挂上隐式动画——CATransaction 的
        // disableActions 压不住 UIView 块动画的继承，
        // presentationLayer 被采样到另一形态的插值（(110)
        // 日志 pres 28 条中 17 条 ok=0、full/thin 互串实证）。
        // 改：performWithoutAnimation 摘除块上下文＋逐层
        // removeAnimation(forKey:"cornerRadius") 清存量，
        // 半径写值即呈现值（形态切换的帧动画由宿主对 bar
        // 帧本身的弹簧负责，与圆角无关）。
        // (113) §一.1＋§七.1d：存量清理从「按 key 删」升级
        // 为「按 keyPath 剥离」——keyPath 集扩到
        // {cornerRadius, bounds, position}（(112) 实测帧宽
        // 与中心同样被动画终值钉死），四层＋主题 mask 层
        // （mask 只查 path 本体）在写值之前、同一
        // CATransaction 内剥离，剥离条数落 p113 deck strip。
        UIView.performWithoutAnimation {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        DeckAnimStrip113.strip(layer: bar?.layer, host: host, name: "bar")
        DeckAnimStrip113.strip(layer: blur?.layer, host: host, name: "blur")
        DeckAnimStrip113.strip(layer: glass?.layer, host: host, name: "glass")
        DeckAnimStrip113.strip(layer: theme?.layer, host: host, name: "theme")
        if let mask = theme?.layer.mask {
            DeckAnimStrip113.strip(layer: mask, host: host, name: "mask",
                                   keyPaths: ["path"])
        }
        bar?.layer.cornerRadius = radius
        if let bar, bar.layer.shadowOpacity > 0 {
            bar.clipsToBounds = false
        }
        blur?.layer.cornerRadius = radius
        blur?.clipsToBounds = true
        glass?.layer.cornerRadius = radius
        glass?.clipsToBounds = true
        // (110) 追加（14:43 图证）：主题层 mask 轮廓以壳
        // bounds 为参数源——把壳 bounds 换算进主题层本地
        // 坐标作路径 rect，主题层自身帧错位多少 mask 都
        // 只描壳轮廓（列表宿主竖屏顶边弧带的根治点）。
        // mask 本体由主题层在 applyShellMask110 内按 spec
        // 自行生成并持有（逐宿主一份）。
        if let theme {
            var rect: CGRect?
            if let bar, bar !== theme {
                bar.layoutIfNeeded()
                rect = theme.convert(bar.bounds, from: bar)
            }
            theme.applyShellMask110(spec, rect: rect)
            // 细条/展开同断言：主题图恒 aspect-fill 裁切。
            theme.assertThemeCrop110()
        }
        CATransaction.commit()
        }
    }

    /// (111) 呈现值复核＋强制纠正（视图切换 completion 专用）：
    /// 读 bar 呈现层帧宽与圆角、按钮宽高比，与期望逐项比对；
    /// 不达标即以 performWithoutAnimation 重收口并复读，
    /// 结论落 p111 deck settle。治「进列表播放台被挤压变
    /// 形」：切换弹簧的中间态（w=257＋圆角 30）不许落定。
    static func settle111(host: String, bar: UIView, blur: UIView?,
                          glass: UIView?, theme: MiniPlayerThemeLayer?,
                          spec: DeckThemeLayoutSpec,
                          expectedWidth: CGFloat?,
                          buttons: [UIView]) -> Bool {
        func check() -> (Bool, String) {
            let pres = bar.layer.presentation() ?? bar.layer
            var bad: [String] = []
            if abs(pres.cornerRadius - spec.uniformRadius) > 0.5 {
                bad.append("radius=\(String(format: "%.1f", pres.cornerRadius))")
            }
            if let w = expectedWidth,
               abs(pres.frame.width - w) > 1 {
                bad.append("w=\(Int(pres.frame.width))/exp\(Int(w))")
            }
            for (i, b) in buttons.enumerated() {
                let bp = b.layer.presentation() ?? b.layer
                if bp.frame.height > 0,
                   abs(bp.frame.width / bp.frame.height - 1) > 0.05 {
                    bad.append("btn\(i)=\(Int(bp.frame.width))x\(Int(bp.frame.height))")
                }
            }
            return (bad.isEmpty, bad.joined(separator: ","))
        }
        var result = check()
        var fixed = 0
        if !result.0 {
            apply(spec: spec, bar: bar, blur: blur, glass: glass,
                  theme: theme, host: host)
            fixed = 1
            result = check()
        }
        Breadcrumbs.log("p111 deck settle host=\(host)"
            + " ok=\(result.0 ? 1 : 0) fixed=\(fixed)"
            + (result.1.isEmpty ? "" : " bad=\(result.1)"))
        return result.0
    }

    /// (112) 帧级复核（补 settle111 的两处盲区，(111) 验收
    /// 图证 A51BA66F：墙面台超宽/偏位仍复现）：
    /// ① settle111 只在歌单视图切换 completion 跑（host=
    /// playlist），墙面宿主自身的形态收口/旋转落定没有
    /// 「验＋纠」只有被动落痕；② settle111 的期望宽取收口
    /// 后的 model 帧宽——约束若把 model 本身解错（超宽的
    /// 定义），自比自恒过。本函数期望宽/期望中心由调用方
    /// 从布局单源外给（墙＝min(宽,高)−24、中心＝宿主中线），
    /// 呈现帧宽/中心/圆角逐项对账，不达标当场重收口＋
    /// layoutIfNeeded 复读，结论落 p112 deck frame。
    /// 定源纪律：本行只报实测与期望的差，根因等 (111)
    /// 日志判读后由主聊天收口，本包不预判。
    static func settle112(host: String, bar: UIView, blur: UIView?,
                          glass: UIView?, theme: MiniPlayerThemeLayer?,
                          spec: DeckThemeLayoutSpec,
                          expectedWidth: CGFloat?,
                          expectedCenterX: CGFloat?) -> Bool {
        func check() -> (Bool, String) {
            let pres = bar.layer.presentation() ?? bar.layer
            let pf = pres.frame
            var bad: [String] = []
            if let ew = expectedWidth, abs(pf.width - ew) > 1 {
                bad.append("pw=\(Int(pf.width))/ew=\(Int(ew))")
            }
            if let ecx = expectedCenterX, abs(pf.midX - ecx) > 1 {
                bad.append("pcx=\(Int(pf.midX))/ecx=\(Int(ecx))")
            }
            if abs(pres.cornerRadius - spec.uniformRadius) > 0.5 {
                bad.append("pr=\(String(format: "%.1f", pres.cornerRadius))"
                    + "/er=\(String(format: "%.1f", spec.uniformRadius))")
            }
            return (bad.isEmpty, bad.joined(separator: ","))
        }
        var result = check()
        var fixed = 0
        if !result.0 {
            apply(spec: spec, bar: bar, blur: blur, glass: glass,
                  theme: theme, host: host)
            bar.superview?.layoutIfNeeded()
            fixed = 1
            result = check()
        }
        let pres = bar.layer.presentation() ?? bar.layer
        Breadcrumbs.log("p112 deck frame host=\(host)"
            + " pw=\(Int(pres.frame.width))"
            + " ew=\(expectedWidth.map { String(Int($0)) } ?? "-")"
            + " pcx=\(Int(pres.frame.midX))"
            + " ecx=\(expectedCenterX.map { String(Int($0)) } ?? "-")"
            + " ok=\(result.0 ? 1 : 0) fixed=\(fixed)"
            + (result.1.isEmpty ? "" : " bad=\(result.1)"))
        return result.0
    }

    /// (113) §一.3＋§七.1a/1b/1c：剥离式纠正——settle112 已
    /// 被 (112) 整段日志证伪（fixed 只写日志不改呈现：同
    /// 事件同毫秒呈现帧纹丝不动、同一坏值跨事件逐字复
    /// 发、thin 全段无全绿），其纠正动作只是重跑 apply、
    /// 剥不掉被动画终值钉死的 presentation。本函数纠正＝
    /// 「按 keyPath 剥离四层＋mask 动画（§一.1）→ 再
    /// apply → 当场复读 → morph 完成后复读」，两次复读
    /// 落 p113 deck settle recheck 并标注读数相位
    /// phase=immediate/postmorph（§七.1c：+100ms 固定复
    /// 读可能仍落在闲置收起 morph 时长内，复读延迟取
    /// max(100ms, morph 预计时长)）。主落痕 p113 deck
    /// frame 带 page 字段区分页面与物理宿主（§七.1b：
    /// (112) 歌单页事件全记在 wall 名下、host=playlist
    /// 的 settle 行为零）。
    /// morphDuration：调用点所处 morph 的预计时长（闲置
    /// 收起/展开弹簧 0.5；旋转 completion/appear 等已落
    /// 定点传 0.1，复读即走 100ms 下限）。
    static func settle113(host: String, page: String, bar: UIView,
                          blur: UIView?, glass: UIView?,
                          theme: MiniPlayerThemeLayer?,
                          spec: DeckThemeLayoutSpec,
                          expectedWidth: CGFloat?,
                          expectedCenterX: CGFloat?,
                          morphDuration: TimeInterval = 0.5) -> Bool {
        func check() -> (ok: Bool, bad: String, corner: CGFloat) {
            let pres = bar.layer.presentation() ?? bar.layer
            let pf = pres.frame
            var bad: [String] = []
            if let ew = expectedWidth, abs(pf.width - ew) > 1 {
                bad.append("pw=\(Int(pf.width))/ew=\(Int(ew))")
            }
            if let ecx = expectedCenterX, abs(pf.midX - ecx) > 1 {
                bad.append("pcx=\(Int(pf.midX))/ecx=\(Int(ecx))")
            }
            if abs(pres.cornerRadius - spec.uniformRadius) > 0.5 {
                bad.append("pr=\(String(format: "%.1f", pres.cornerRadius))"
                    + "/er=\(String(format: "%.1f", spec.uniformRadius))")
            }
            return (bad.isEmpty, bad.joined(separator: ","),
                    pres.cornerRadius)
        }
        func correct() {
            DeckAnimStrip113.strip(layer: bar.layer, host: host,
                                   name: "bar")
            DeckAnimStrip113.strip(layer: blur?.layer, host: host,
                                   name: "blur")
            DeckAnimStrip113.strip(layer: glass?.layer, host: host,
                                   name: "glass")
            DeckAnimStrip113.strip(layer: theme?.layer, host: host,
                                   name: "theme")
            if let mask = theme?.layer.mask {
                DeckAnimStrip113.strip(layer: mask, host: host,
                                       name: "mask", keyPaths: ["path"])
            }
            apply(spec: spec, bar: bar, blur: blur, glass: glass,
                  theme: theme, host: host)
            bar.superview?.layoutIfNeeded()
        }
        var result = check()
        var fixed = 0
        if !result.ok {
            correct()
            fixed = 1
            result = check()
            Breadcrumbs.log("p113 deck settle recheck host=\(host)"
                + " page=\(page) phase=immediate"
                + " ok=\(result.ok ? 1 : 0)"
                + " corner=\(String(format: "%.1f", result.corner))"
                + (result.bad.isEmpty ? "" : " bad=\(result.bad)"))
        }
        let pres0 = bar.layer.presentation() ?? bar.layer
        Breadcrumbs.log("p113 deck frame host=\(host) page=\(page)"
            + " pw=\(Int(pres0.frame.width))"
            + " ew=\(expectedWidth.map { String(Int($0)) } ?? "-")"
            + " pcx=\(Int(pres0.frame.midX))"
            + " ecx=\(expectedCenterX.map { String(Int($0)) } ?? "-")"
            + " ok=\(result.ok ? 1 : 0) fixed=\(fixed)"
            + (result.bad.isEmpty ? "" : " bad=\(result.bad)"))
        // morph 完成复读：已落定点（appear/旋转 completion）
        // 传小 morphDuration 时即 100ms 下限；形态收口点传
        // 弹簧时长，复读落在 morph 之后而非其中。
        let delay = max(0.1, morphDuration)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            var r = check()
            var fx = 0
            if !r.ok {
                correct()
                fx = 1
                r = check()
            }
            Breadcrumbs.log("p113 deck settle recheck host=\(host)"
                + " page=\(page) phase=postmorph"
                + " ok=\(r.ok ? 1 : 0)"
                + " corner=\(String(format: "%.1f", r.corner))"
                + " fixed=\(fx)"
                + (r.bad.isEmpty ? "" : " bad=\(r.bad)"))
        }
        return result.ok
    }

    /// (114) 第 4 条④＋第 5 条：settle 降级为只断言不写
    /// 值——呈现层读数（帧宽/中心/圆角）与 DeckLayout-
    /// Spec114 单源期望对账，不一致只落痕报警（fixed 恒
    /// 0），不再剥离/重写图层自证（(113) 已证：图层写值
    /// 7ms 即被布局层覆盖、双复读读 model 层等于自证）。
    /// 修法在布局层（第 4 条①②③），本函数只负责证明。
    /// 同点并发三层探针（DeckProbe114）：con 约束层当场
    /// 落、mask 层直读当场落、px 像素层按 morph 中点
    /// （morphDuration ≥0.4 时 +150ms）调度；appear 点
    /// 的 +5s 像素采样由宿主 deckNavAssert114 调度。
    static func settle114(host: String, page: String, bar: UIView,
                          blur: UIView?, glass: UIView?,
                          theme: MiniPlayerThemeLayer?,
                          spec: DeckLayoutSpec114,
                          morphDuration: TimeInterval = 0.5,
                          seam: Bool? = nil) -> Bool {
        func check() -> (ok: Bool, bad: String, corner: CGFloat) {
            let pres = bar.layer.presentation() ?? bar.layer
            let pf = pres.frame
            var bad: [String] = []
            if let ew = spec.expectedWidth, abs(pf.width - ew) > 1 {
                bad.append("pw=\(Int(pf.width))/ew=\(Int(ew))")
            }
            if let ecx = spec.expectedCenterX, abs(pf.midX - ecx) > 1 {
                bad.append("pcx=\(Int(pf.midX))/ecx=\(Int(ecx))")
            }
            if abs(pres.cornerRadius - spec.themeSpec.uniformRadius) > 0.5 {
                bad.append("pr=\(String(format: "%.1f", pres.cornerRadius))"
                    + "/er=\(String(format: "%.1f", spec.themeSpec.uniformRadius))")
            }
            return (bad.isEmpty, bad.joined(separator: ","),
                    pres.cornerRadius)
        }
        let r0 = check()
        let pres0 = bar.layer.presentation() ?? bar.layer
        Breadcrumbs.log("p114 deck frame host=\(host) page=\(page)"
            + " pw=\(Int(pres0.frame.width))"
            + " ew=\(spec.expectedWidth.map { String(Int($0)) } ?? "-")"
            + " pcx=\(Int(pres0.frame.midX))"
            + " ecx=\(spec.expectedCenterX.map { String(Int($0)) } ?? "-")"
            + " ok=\(r0.ok ? 1 : 0) fixed=0"
            + " src=\(spec.source) phase=immediate"
            + (r0.bad.isEmpty ? "" : " bad=\(r0.bad)"))
        DeckProbe114.logConstraints(host: host, page: page, bar: bar,
                                    spec: spec, seam: seam)
        DeckProbe114.logMask(host: host, page: page, bar: bar,
                             theme: theme, spec: spec.themeSpec)
        if morphDuration >= 0.4 {
            DeckProbe114.schedulePixelProbe(
                host: host, page: page, bar: bar,
                spec: spec.themeSpec, when: "morph-mid", delay: 0.15)
            // (116) B⑦：整窗合成采样同点调度（morph 中点）。
            DeckProbe114.scheduleWindowBand116(
                host: host, page: page, bar: bar,
                when: "morph-mid", delay: 0.15)
        }
        let delay = max(0.1, morphDuration)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            let r = check()
            Breadcrumbs.log("p114 deck frame host=\(host) page=\(page)"
                + " phase=postmorph"
                + " ok=\(r.ok ? 1 : 0) fixed=0"
                + " corner=\(String(format: "%.1f", r.corner))"
                + (r.bad.isEmpty ? "" : " bad=\(r.bad)"))
        }
        return r0.ok
    }
}

/// (118) 第 2 项毛边修复：壳层（毛玻璃／主题层／rim／玻璃
/// 罩）隐藏时序收口——四宿主形态收口共用。病灶（诊断见
/// 118-staging/burr-diagnosis.md）：旧制 isHidden=collapsed
/// 写在 0.5s 弹簧块内（搜索台写在块外、动画前），isHidden
/// 不可动画、块执行瞬间即翻转，台帧却按弹簧慢收——收缩
/// 期间台体尚未让出的区域先变透明，下层亮部无遮罩透出，
/// 在台上沿合成出横线（(116) 整窗探针方向性实证：收缩
/// stepCols 161–175/369、maxStep 70/126，展开 0/19；同刻
/// 台体隔离渲染 hard=0 soft=0）。本件只改隐藏时刻：收缩
/// 且正处 UIView 动画块内（inheritedAnimationDuration>0，
/// 或调用方显式给 duration）时，隐藏延迟到块动画落定时
/// 长后执行——壳层随帧／圆角／mask 同一弹簧收完才隐，
/// 稳态与旧制一字不差（细条仍无背景）；展开与一切非动
/// 画语境（Reduce Motion 瞬时切换／边沿复位／旋转重断
/// 言）维持即时置位。每次 apply 先取消上一轮未落定的延
/// 迟隐藏，防展开后被旧延迟误隐。落痕 p118 deck
/// shellhide（defer／landed）供真机复测对账。
final class DeckShellHider118 {
    private var pending: DispatchWorkItem?

    func apply(hidden: Bool, layers: [UIView?], host: String,
               duration: TimeInterval? = nil) {
        pending?.cancel()
        pending = nil
        let d = duration ?? UIView.inheritedAnimationDuration
        guard hidden, d > 0 else {
            // (119) ②：即时置位时同步把 alpha 归一到 1——
            // 进度驱动淡变（applyProgress119）被接管/打断后
            // 壳层可能停在中间 alpha，非动画语境（边沿复位/
            // 减动效/旋转重断言）走到这里必须复原不透明，
            // 不许把半透明残值带进稳态。
            for layer in layers {
                layer?.isHidden = hidden
                layer?.alpha = 1
            }
            return
        }
        Breadcrumbs.log("p118 deck shellhide host=\(host)"
            + " defer=1 d=\(Int(d * 1000))")
        let item = DispatchWorkItem {
            for layer in layers { layer?.isHidden = true }
            Breadcrumbs.log("p118 deck shellhide host=\(host) landed=1")
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + d,
                                      execute: item)
    }

    /// (119) ② 进度驱动版（DeckShellHider118 的演进，取代
    /// morph 语境下的延迟隐藏）：在宿主形态 animator 的
    /// animations 块内调用——本方法只写 alpha 终值，实际
    /// 插值由 animator 的弹簧进度连续驱动：展开先置
    /// isHidden=false 再随进度淡入；收起全程保持可见随
    /// 进度淡出，isHidden 只在 settleProgress119（animator
    /// completion 落定 .end）才真隐。毛边病灶（壳层在台帧
    /// 慢收途中先行消失露亮线）由此从「延迟到落定」升级
    /// 为「随进度淡变」，稳态与 (118) 一字不差（细条仍无
    /// 背景）。非 morph 语境仍走 apply（p118 探针保留兼容）。
    func applyProgress119(hidden: Bool, layers: [UIView?], host: String) {
        pending?.cancel()
        pending = nil
        for layer in layers {
            guard let layer else { continue }
            if !hidden { layer.isHidden = false }
            layer.alpha = hidden ? 0 : 1
        }
        Breadcrumbs.log("p119 deck shell host=\(host)"
            + " progress hidden=\(hidden ? 1 : 0)")
    }

    /// (119) ② morph 落定收口（宿主 animator completion
    /// 且 position == .end 时调用）：收起才真隐；alpha 复
    /// 位 1，使下轮展开的淡入从干净态起步、稳态壳层
    /// alpha 恒 1（与旧制呈现等价）。接管中断（completion
    /// 非 .end）不许调用——壳层保持在场随新 animator 续走。
    func settleProgress119(hidden: Bool, layers: [UIView?], host: String) {
        for layer in layers {
            guard let layer else { continue }
            if hidden { layer.isHidden = true }
            layer.alpha = 1
        }
        Breadcrumbs.log("p119 deck shell host=\(host)"
            + " settle hidden=\(hidden ? 1 : 0)")
    }
}

/// (119) ② 内容分段窗口（对齐样板 renderMorph 的分段
/// 口径）：封面 0.15–0.8／元信息 0.25–0.85／按钮组
/// 0.38–0.95（展开方向的 expandedness 进度窗）。落到
/// UIViewPropertyAnimator 上以 addAnimations(delayFactor:)
/// 实现：展开 delayFactor＝窗起点（段内淡入＋scale/位移
/// 随 animator 同一弹簧走完余下行程）；收起方向镜像——
/// delayFactor＝1−窗终点（按钮先退、封面最后退，与样板
/// 按 expandedness 反向求值同序）。已知偏差：段动画终点
/// 落在 morph 终点而非窗终点（0.8/0.85/0.95→1.0），窗
/// 口的「起始错峰」保真、「结束错峰」近似，报告已注明。
enum DeckMorph119 {
    static let coverWindow: (CGFloat, CGFloat) = (0.15, 0.8)
    static let metaWindow: (CGFloat, CGFloat) = (0.25, 0.85)
    static let buttonWindow: (CGFloat, CGFloat) = (0.38, 0.95)

    static func segmentDelay(collapsing: Bool,
                             window: (CGFloat, CGFloat)) -> CGFloat {
        collapsing ? 1 - window.1 : window.0
    }

    /// 封面段终态：alpha 随 expandedness、scale 0.55→1。
    static func applyCover(expandedness e: CGFloat, views: [UIView?]) {
        for view in views {
            view?.alpha = e
            view?.transform = CGAffineTransform(scaleX: 0.55 + 0.45 * e,
                                                y: 0.55 + 0.45 * e)
        }
    }

    /// 元信息段终态：alpha 随 expandedness、上移 6→0。
    static func applyMeta(expandedness e: CGFloat, views: [UIView?]) {
        for view in views {
            view?.alpha = e
            view?.transform = CGAffineTransform(translationX: 0,
                                                y: (1 - e) * 6)
        }
    }

    /// 按钮组段终态：alpha 随 expandedness、scale 0.7→1。
    static func applyButtons(expandedness e: CGFloat, views: [UIView?]) {
        for view in views {
            view?.alpha = e
            view?.transform = CGAffineTransform(scaleX: 0.7 + 0.3 * e,
                                                y: 0.7 + 0.3 * e)
        }
    }
}

/// (114) 第 4 条②：播放台期望几何单源——主题 spec 与期
/// 望宽/期望中心同包，期望值由宿主从「当刻生效的约束对
/// 象本身」现读（src 标注来源），布局与校验共用同一组
/// 常量/约束，不再出现 settle 自带期望口径与布局不同尺
/// 的旧病（(113) 判读：双行时 ew 被设计为 nil、ecx 与
/// 生效布局不同尺）。
struct DeckLayoutSpec114 {
    let themeSpec: DeckThemeLayoutSpec
    let expectedWidth: CGFloat?
    let expectedCenterX: CGFloat?
    let source: String
}

/// (114) 第 5 条：播放台三层探针（px/con/mask，缺一不
/// 许出包）——取代 (110)–(113) 的 model 层自证读数：
/// px 像素层把台身子树隔离渲染（台外即透明），逐像素
/// 算到 spec 圆角矩形的有符号距离，统计轮廓外仍有实
/// 像素的「毛边签名」；con 约束层在 layout 完成点对账
/// 生效约束常量＋布局帧＋缝呈现旗；mask 层直读主题层
/// mask 的 path 包围盒（终结四包 probe=blind）。
enum DeckProbe114 {

    /// 圆角矩形有符号距离（负=内、正=外，pt）。
    private static func sdRoundRect(_ p: CGPoint, rect: CGRect,
                                    radius: CGFloat) -> CGFloat {
        let r = min(radius, min(rect.width, rect.height) / 2)
        let qx = abs(p.x - rect.midX) - (rect.width / 2 - r)
        let qy = abs(p.y - rect.midY) - (rect.height / 2 - r)
        let ax = max(qx, 0), ay = max(qy, 0)
        return hypot(ax, ay) + min(max(qx, qy), 0) - r
    }

    static func schedulePixelProbe(host: String, page: String,
                                   bar: UIView,
                                   spec: DeckThemeLayoutSpec,
                                   when: String,
                                   delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            pixelProbe(host: host, page: page, bar: bar,
                       spec: spec, when: when)
        }
    }

    /// 像素层：渲染台身子树到透明底（呈现态），在轮廓
    /// 外带内采样：sd>1.5pt 且 alpha≥230 的像素记 hard
    /// （实心溢出＝毛边签名），sd>0.5 且 alpha>8 记 soft
    /// （阴影等半透成分单列、不判负）。逐角（角区边长
    /// =半径+2）＋总量落痕。
    static func pixelProbe(host: String, page: String, bar: UIView,
                           spec: DeckThemeLayoutSpec, when: String) {
        guard bar.window != nil, bar.bounds.width > 4,
              bar.bounds.height > 4 else {
            Breadcrumbs.log("p114 deck px host=\(host) page=\(page)"
                + " when=\(when) skip=nowindow")
            return
        }
        let pres = bar.layer.presentation() ?? bar.layer
        let size = pres.frame.size
        guard size.width > 4, size.height > 4 else {
            Breadcrumbs.log("p114 deck px host=\(host) page=\(page)"
                + " when=\(when) skip=nosize")
            return
        }
        let sampleScale: CGFloat = 0.5
        let pxSize = CGSize(width: size.width * sampleScale,
                            height: size.height * sampleScale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let img = UIGraphicsImageRenderer(size: pxSize,
                                          format: format).image { _ in
            bar.drawHierarchy(in: CGRect(origin: .zero, size: pxSize),
                              afterScreenUpdates: false)
        }
        guard let cg = img.cgImage, let raw = cg.dataProvider?.data,
              let ptr = CFDataGetBytePtr(raw) else {
            Breadcrumbs.log("p114 deck px host=\(host) page=\(page)"
                + " when=\(when) skip=nodata")
            return
        }
        let bpr = cg.bytesPerRow
        let rect = CGRect(origin: .zero, size: size)
        let radius = spec.uniformRadius
        var hard = 0, soft = 0
        var corners = [0, 0, 0, 0]  // TL TR BL BR（hard）
        let cornerSpan = radius + 2
        for j in 0..<cg.height {
            for i in 0..<cg.width {
                let pt = CGPoint(x: (CGFloat(i) + 0.5) / sampleScale,
                                 y: (CGFloat(j) + 0.5) / sampleScale)
                let sd = sdRoundRect(pt, rect: rect, radius: radius)
                if sd < -1.5 { continue }
                let o = j * bpr + i * 4
                let a = ptr[o + 3]
                guard a > 8 else { continue }
                if sd > 1.5 && a >= 230 {
                    hard += 1
                    if pt.x < cornerSpan || pt.x > rect.width - cornerSpan,
                       pt.y < cornerSpan || pt.y > rect.height - cornerSpan {
                        let cx = pt.x < rect.midX ? 0 : 1
                        let cy = pt.y < rect.midY ? 0 : 2
                        corners[cy + cx] += 1
                    }
                } else if sd > 0.5 {
                    soft += 1
                }
            }
        }
        Breadcrumbs.log("p114 deck px host=\(host) page=\(page)"
            + " when=\(when) hard=\(hard) soft=\(soft)"
            + " tl=\(corners[0]) tr=\(corners[1])"
            + " bl=\(corners[2]) br=\(corners[3])"
            + " r=\(String(format: "%.1f", radius))"
            + " ok=\(hard == 0 ? 1 : 0)")
    }

    static func scheduleWindowBand116(host: String, page: String,
                                      bar: UIView, when: String,
                                      delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            windowBandProbe116(host: host, page: page, bar: bar, when: when)
        }
    }

    /// (116) B⑦：整窗合成采样探针——(114) px 探针是台
    /// 身子树隔离渲染（台外透明），看不到台与下层内容
    /// （缝/墙面）合成后的接缝；Miller 图 3 的毛边横线
    /// 位于台体上沿、跨页面存在，正落在隔离口径盲区，
    /// (114) 三层探针全过仍未定源（判读 §2⑦）。本探
    /// 针改整窗渲染：取台身窗口帧上沿外侧 3pt 横带逐
    /// 列采样，算带内相邻行最大亮度阶跃——成片列出现
    /// 一致阶跃＝合成缝签名（soft fringe/缝背景透出/
    /// mask 合成缝下轮按阶跃形态分判）。落痕 p116
    /// deck win：cols 采样列数、stepCols 阶跃列数
    /// （>40/255）、maxStep 最大阶跃、meanTop/meanBot
    /// 带上下沿均亮（缝的明暗方向判读用）。
    static func windowBandProbe116(host: String, page: String,
                                   bar: UIView, when: String) {
        guard let window = bar.window, bar.bounds.width > 4 else {
            Breadcrumbs.log("p116 deck win host=\(host) page=\(page)"
                + " when=\(when) skip=nowindow")
            return
        }
        let barFrame = bar.convert(bar.bounds, to: window)
        let bandH: CGFloat = 3
        guard barFrame.minY > bandH + 1, barFrame.width > 8 else {
            Breadcrumbs.log("p116 deck win host=\(host) page=\(page)"
                + " when=\(when) skip=noband")
            return
        }
        let region = CGRect(x: barFrame.minX,
                            y: barFrame.minY - bandH,
                            width: barFrame.width, height: bandH + 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let img = UIGraphicsImageRenderer(size: region.size,
                                          format: format).image { ctx in
            ctx.cgContext.translateBy(x: -region.minX, y: -region.minY)
            window.drawHierarchy(in: window.bounds,
                                 afterScreenUpdates: false)
        }
        guard let cg = img.cgImage, let raw = cg.dataProvider?.data,
              let ptr = CFDataGetBytePtr(raw) else {
            Breadcrumbs.log("p116 deck win host=\(host) page=\(page)"
                + " when=\(when) skip=nodata")
            return
        }
        let bpr = cg.bytesPerRow
        func lum(_ x: Int, _ y: Int) -> Int {
            let o = y * bpr + x * 4
            return (Int(ptr[o]) * 299 + Int(ptr[o + 1]) * 587
                + Int(ptr[o + 2]) * 114) / 1000
        }
        var stepCols = 0, maxStep = 0
        var topSum = 0, botSum = 0
        for x in 0..<cg.width {
            var colMax = 0
            for y in 0..<(cg.height - 1) {
                colMax = max(colMax, abs(lum(x, y + 1) - lum(x, y)))
            }
            if colMax > 40 { stepCols += 1 }
            maxStep = max(maxStep, colMax)
            topSum += lum(x, 0)
            botSum += lum(x, cg.height - 1)
        }
        let cols = max(cg.width, 1)
        Breadcrumbs.log("p116 deck win host=\(host) page=\(page)"
            + " when=\(when) cols=\(cg.width) stepCols=\(stepCols)"
            + " maxStep=\(maxStep)"
            + " meanTop=\(topSum / cols) meanBot=\(botSum / cols)")
    }

    /// 约束层：layout 完成点读台身生效约束（宿主视图上
    /// 以台身为一端的 width/leading/trailing/centerX）
    /// ＋台身布局帧（model）＋缝呈现旗＋spec 来源。
    static func logConstraints(host: String, page: String, bar: UIView,
                               spec: DeckLayoutSpec114, seam: Bool?) {
        var parts: [String] = []
        if let sup = bar.superview {
            for c in sup.constraints where c.isActive {
                let first = c.firstItem as? UIView
                let second = c.secondItem as? UIView
                guard first == bar || second == bar else { continue }
                switch c.firstAttribute {
                case .width, .leading, .trailing, .centerX:
                    parts.append("\(c.firstAttribute.rawValue)"
                        + "=\(String(format: "%.1f", c.constant))")
                default:
                    break
                }
            }
        }
        let f = bar.frame
        Breadcrumbs.log("p114 deck con host=\(host) page=\(page)"
            + " frame=\(Int(f.minX)),\(Int(f.minY)),"
            + "\(Int(f.width))x\(Int(f.height))"
            + " cons=[\(parts.joined(separator: " "))]"
            + " seam=\(seam.map { $0 ? "1" : "0" } ?? "-")"
            + " src=\(spec.source)")
    }

    /// mask 层：直读主题层 mask（CAShapeLayer）的 path
    /// 包围盒＋mask 帧，与主题层 bounds 对账等式；无
    /// mask 时明写 mask=none 并落决定轮廓者（台身半径
    /// ＋裁剪链位），终结 probe=blind。
    static func logMask(host: String, page: String, bar: UIView,
                        theme: MiniPlayerThemeLayer?,
                        spec: DeckThemeLayoutSpec) {
        guard let theme else {
            Breadcrumbs.log("p114 deck mask host=\(host) page=\(page)"
                + " mask=none theme=nil")
            return
        }
        if let mask = theme.layer.mask as? CAShapeLayer,
           let path = mask.path {
            let bb = path.boundingBoxOfPath
            let tb = theme.bounds
            let ox = mask.frame.minX + bb.minX
            let oy = mask.frame.minY + bb.minY
            let eq = abs(ox) < 1 && abs(oy) < 1
                && abs(bb.width - tb.width) < 1
                && abs(bb.height - tb.height) < 1
            Breadcrumbs.log("p114 deck mask host=\(host) page=\(page)"
                + " kind=shape"
                + " bbox=\(Int(bb.minX)),\(Int(bb.minY)),"
                + "\(Int(bb.width))x\(Int(bb.height))"
                + " mframe=\(Int(mask.frame.minX)),\(Int(mask.frame.minY))"
                + " tbounds=\(Int(tb.width))x\(Int(tb.height))"
                + " eq=\(eq ? 1 : 0)")
        } else if theme.layer.mask != nil {
            Breadcrumbs.log("p114 deck mask host=\(host) page=\(page)"
                + " kind=other")
        } else {
            Breadcrumbs.log("p114 deck mask host=\(host) page=\(page)"
                + " mask=none contour=barRadius"
                + " r=\(String(format: "%.1f", bar.layer.cornerRadius))"
                + " barclip=\(bar.clipsToBounds ? 1 : 0)"
                + " themeclip=\(theme.clipsToBounds ? 1 : 0)")
        }
    }
}

/// (102) 第 5 项自证：形态收口后由三宿主各调一次——
/// deck.geo 报把手底边出台量（实测帧，须 ≤0）、deck.radii
/// 报四层圆角实测值与全等标志。判读口径预登记：真机展开
/// 台一次形态切换，日志须同窗出现两行且 overflowBelow
/// ≤0、eq=1，否则根治未达执行路径。
enum DeckGeometry102 {
    static func log(host: String, page: String? = nil, bar: UIView,
                    blur: UIView?,
                    glass: UIView?, theme: MiniPlayerThemeLayer?,
                    knob: UIView?) {
        bar.layoutIfNeeded()
        var overflow = -999.0
        if let knob {
            overflow = Double(knob.frame.maxY - bar.bounds.height)
        }
        let radii = [bar.layer.cornerRadius, blur?.layer.cornerRadius,
                     glass?.layer.cornerRadius, theme?.layer.cornerRadius]
        let vals = radii.map { $0.map { String(format: "%.1f", $0) } ?? "-" }
        let present = radii.compactMap { $0 }
        let eq = present.count == 4
            && present.allSatisfy { abs($0 - present[0]) < 0.01 } ? 1 : 0
        Breadcrumbs.log("deck.geo host=\(host)"
            + " overflowBelow=\(String(format: "%.1f", overflow))")
        Breadcrumbs.log("deck.radii host=\(host)"
            + " v=\(vals.joined(separator: "/")) eq=\(eq)")
        // (104) 毛边自证：三层边框宽（毛玻璃/主题层/玻璃
        // 罩）——修复后恒 0/0/1（唯一边框在最上层罩）。
        let bws = [blur, theme, glass].map {
            $0.map { String(format: "%.1f", $0.layer.borderWidth) } ?? "-"
        }
        Breadcrumbs.log("p104 deck fringe host=\(host)"
            + " bw=\(bws.joined(separator: "/"))")
        // (107) 第 6 项：背景层裁剪对账——主题层 frame 须与
        // 台面 bounds 恒等（原点 0、尺寸全等，bgeq=1）、台
        // 身与主题层的 clipsToBounds 位同行落盘。四宿主共
        // 用本收口（home/wall/stage 经各自形态收口调用、
        // search 自 (107) 起同调），下轮真机日志一次判清
        // 「背景层 frame 是否恒等于台面 bounds、裁剪链是
        // 否完整」。判读：bgeq=0 或 themeclip=0 即该宿主
        // 背景层仍可绘出台面轮廓。
        if let theme {
            let f = theme.frame
            let b = bar.bounds
            let eqF = abs(f.origin.x) < 0.5 && abs(f.origin.y) < 0.5
                && abs(f.width - b.width) < 0.5
                && abs(f.height - b.height) < 0.5
            Breadcrumbs.log("p107 deck clip host=\(host)"
                + " bgf=\(Int(f.width))x\(Int(f.height))"
                + " bounds=\(Int(b.width))x\(Int(b.height))"
                + " bgeq=\(eqF ? 1 : 0)"
                + " barclip=\(bar.clipsToBounds ? 1 : 0)"
                + " themeclip=\(theme.clipsToBounds ? 1 : 0)")
            // (110) A 改版：半径参数对账（辅助落痕，验收
            // 口径以同窗 p110 deck pres 的 presentationLayer
            // 值为准）——四层 cornerRadius 读回值＋主题层
            // 登记的 spec 半径/四角＋mask 路径 bbox 与台面
            // bounds 等式＋当刻台宽。w 即当刻台宽，横屏须
            // 见 852 级宽度行（(108) 日志横屏零覆盖的补口）。
            let spec = theme.shellSpec110
            let maskR = spec?.uniformRadius
            var maskBBoxEq = 0
            if let mask = theme.layer.mask as? CAShapeLayer,
               let path = mask.path {
                let bb = path.boundingBoxOfPath
                maskBBoxEq = (abs(bb.width - b.width) < 1
                    && abs(bb.height - b.height) < 1) ? 1 : 0
            }
            let maskRStr = maskR.map { String(format: "%.1f", $0) } ?? "-"
            let cornersStr = spec.map {
                $0.corners.map { String(format: "%.1f", $0) }
                    .joined(separator: "/")
            } ?? "-/-/-/-"
            Breadcrumbs.log("p110 deck mask host=\(host)"
                + " w=\(Int(b.width))"
                + " radii=\(vals.joined(separator: "/"))"
                + " maskR=\(maskRStr)"
                + " corners=\(cornersStr)"
                + " maskbbox=\(maskBBoxEq)")
            // (110) 追加（14:43 图证）：逐边对齐自证——不
            // 只验四角/宽高：主题层轮廓与 mask 路径轮廓逐
            // 边换算到台坐标，与壳 bounds 四边逐边比差，
            // 顶边中点单独出值（midX 对齐＋顶边差）。判读：
            // edgeEq=1（八个边差全 <1pt）才算贴合；顶边差
            // topT/topM 任一 ≥1 即 14:43 弧带复现路径未断。
            let tInBar = bar.convert(theme.bounds, from: theme)
            let dTheme: [CGFloat] = [tInBar.minX - b.minX, tInBar.minY - b.minY,
                                     tInBar.maxX - b.maxX, tInBar.maxY - b.maxY]
            var dMask: [CGFloat] = [.nan, .nan, .nan, .nan]
            var topMid: CGFloat = .nan
            if let mask = theme.layer.mask as? CAShapeLayer,
               let path = mask.path {
                let mb = theme.convert(path.boundingBoxOfPath, to: bar)
                dMask = [mb.minX - b.minX, mb.minY - b.minY,
                         mb.maxX - b.maxX, mb.maxY - b.maxY]
                topMid = mb.midX - b.midX
            }
            let all = (dTheme + dMask).filter { !$0.isNaN }
            let edgeEq = all.count == 8
                && all.allSatisfy { abs($0) < 1 } ? 1 : 0
            func fmt(_ v: CGFloat) -> String {
                v.isNaN ? "-" : String(format: "%.1f", v)
            }
            Breadcrumbs.log("p110 deck edge host=\(host)"
                + " dTheme=\(dTheme.map(fmt).joined(separator: ","))"
                + " dMask=\(dMask.map(fmt).joined(separator: ","))"
                + " topT=\(fmt(dMask[1])) topMidx=\(fmt(topMid))"
                + " edgeEq=\(edgeEq)")
            // (110) A 改版验收落痕：presentationLayer 实测。
            // (113) §七.1b：加 page 字段（缺省＝host）。
            logPresentation110(host: host, page: page ?? host,
                               bar: bar, theme: theme)
        }
    }

    /// (110) A 改版（DS 裁决第 1 条④）：落痕改验
    /// presentationLayer 实际呈现值——旧 p110 deck mask/
    /// edge 验的全是 model 值（自报已修的病根）。本行逐
    /// 宿主在既有收口点（形态切换/旋转 landed/视图切换
    /// completion 的重断言）打出，覆盖矩阵＝宿主{wall/
    /// stage/home/search}×朝向{port/land}×形态{full/
    /// thin/tworow}，由各宿主既有 DeckGeometry102.log
    /// 调用点天然覆盖，不新建测试页。
    /// 判据：corners 逐角与 spec 期望差 ≤0.5pt（cornerOk
    /// =1）；顶边差 topT 与顶边中点差 topMid 均 ≤1pt
    /// （topOk=1）；mask 路径 bbox 与台面 bounds 等式
    /// （宽高/原点差均 <1pt，maskbbox=1）；细条形态另
    /// 验 contentsRect 裁切比例 crop（aspect-fill 归一
    /// 化可见 rect，w/h∈（0,1] 且至少一轴 <1＝真裁切
    /// 非拉伸，cropOk=1）。ok=全判据与。src=pres 表示
    /// presentation() 取得呈现层；src=model 表示当刻无
    /// 呈现层、回落 model 值（该行只作参考、不作验收）。
    static func logPresentation110(host: String, page: String,
                                   bar: UIView,
                                   theme: MiniPlayerThemeLayer) {
        let spec = theme.shellSpec110
        let barPres = bar.layer.presentation()
        let src = barPres != nil ? "pres" : "model"
        let barLayer = barPres ?? bar.layer
        let presRadius = barLayer.cornerRadius
        let masked = barLayer.maskedCorners
        let cornerFlags: [CACornerMask] = [
            .layerMinXMinYCorner, .layerMaxXMinYCorner,
            .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        let presCorners: [CGFloat] = cornerFlags.map {
            masked.contains($0) ? presRadius : 0
        }
        var cornerOk = 0
        if let spec {
            cornerOk = zip(presCorners, spec.corners).allSatisfy { pair in
                abs(pair.0 - pair.1) <= 0.5
            } ? 1 : 0
        }
        let themePres = theme.layer.presentation()
        let themeLayer = themePres ?? theme.layer
        var maskBBoxEq = 0
        var topT: CGFloat = .nan
        var topMid: CGFloat = .nan
        // (113) §一.2②：mask 路径不可读＝探针盲区（(111)
        // P4），落 probe=blind 独立字段、不并入 ok=0。
        var blind = 1
        if let mask = themeLayer.mask as? CAShapeLayer,
           let path = mask.path {
            blind = 0
            let bb = path.boundingBoxOfPath
            let inBar = bb.offsetBy(dx: themeLayer.frame.minX,
                                    dy: themeLayer.frame.minY)
            let b = barLayer.bounds
            maskBBoxEq = (abs(inBar.width - b.width) < 1
                && abs(inBar.height - b.height) < 1
                && abs(inBar.minX - b.minX) < 1
                && abs(inBar.minY - b.minY) < 1) ? 1 : 0
            topT = inBar.minY - (b.minY + (spec?.topOffset ?? 0))
            topMid = inBar.midX - b.midX
        }
        let topOk = (!topT.isNaN && !topMid.isNaN
            && abs(topT) <= 1 && abs(topMid) <= 1) ? 1 : 0
        var cropStr = "-"
        var cropOk = 1
        if spec?.collapsed == true, theme.themeHasImage110 {
            cropOk = 0
            if let crop = theme.themeCropRect110() {
                cropStr = [crop.origin.x, crop.origin.y,
                           crop.width, crop.height]
                    .map { String(format: "%.3f", $0) }
                    .joined(separator: ",")
                cropOk = (crop.width > 0 && crop.width <= 1
                    && crop.height > 0 && crop.height <= 1
                    && (crop.width < 0.999 || crop.height < 0.999)) ? 1 : 0
            }
        }
        // (113)：盲区时 topOk/maskbbox 不可读、不判负——ok
        // 只由可读判据（圆角＋裁切）合成，行内 probe=blind
        // 自明该行不作全绿/全红验收。
        let ok = blind == 1
            ? ((cornerOk == 1 && cropOk == 1) ? 1 : 0)
            : ((cornerOk == 1 && topOk == 1
                && maskBBoxEq == 1 && cropOk == 1) ? 1 : 0)
        func fmt(_ v: CGFloat) -> String {
            v.isNaN ? "-" : String(format: "%.1f", v)
        }
        let orient = (bar.window?.bounds.width ?? 0)
            > (bar.window?.bounds.height ?? 0) ? "land" : "port"
        let cornersStr = presCorners.map(fmt).joined(separator: "/")
        let expStr = spec.map {
            $0.corners.map(fmt).joined(separator: "/")
        } ?? "-/-/-/-"
        Breadcrumbs.log("p110 deck pres host=\(host)"
            + " page=\(page)"
            + " form=\(spec?.formName ?? "-")"
            + " orient=\(orient)"
            + " w=\(Int(barLayer.bounds.width))"
            + " corners=\(cornersStr)"
            + " exp=\(expStr)"
            + " cornerOk=\(cornerOk)"
            + " topT=\(fmt(topT)) topMid=\(fmt(topMid)) topOk=\(topOk)"
            + " maskbbox=\(maskBBoxEq)"
            + " crop=\(cropStr)"
            + " src=\(src)"
            + (blind == 1 ? " probe=blind" : "")
            + " ok=\(ok)")
        // (113) §一.2①③：圆角判负时同窗补动画 dump（残留
        // vs 被重加 vs group 分判证据）＋角部采样（四角
        // mask 路径 bbox 角点与 bar presentation 帧角点
        // 差——(110)/(111) 两轮探针只测顶边中点的共同盲
        // 区，毛边机制正在角部）。
        if cornerOk == 0 {
            DeckAnimStrip113.dumpAnim113(host: host, page: page,
                                         bar: bar)
            if blind == 0 {
                logCorners113(host: host, page: page, bar: bar,
                              theme: theme)
            }
        }
    }

    /// (113) §一.2③：角部采样——mask 路径 bbox 四角（换
    /// 算到 bar 坐标）与 bar presentation 帧四角的差
    /// （dx,dy，pt）。四角全 ≈0＝两条轮廓共角，毛边无
    /// 角部来源；任一角显著非零＝轮廓在该角错位。
    static func logCorners113(host: String, page: String, bar: UIView,
                              theme: MiniPlayerThemeLayer) {
        let barLayer = bar.layer.presentation() ?? bar.layer
        let bf = barLayer.frame
        let themeLayer = theme.layer.presentation() ?? theme.layer
        guard let mask = themeLayer.mask as? CAShapeLayer,
              let path = mask.path else { return }
        let bb = path.boundingBoxOfPath
        let mb = CGRect(x: bb.minX + themeLayer.frame.minX,
                        y: bb.minY + themeLayer.frame.minY,
                        width: bb.width, height: bb.height)
        func d(_ a: CGFloat, _ b: CGFloat) -> String {
            String(format: "%.1f", a - b)
        }
        Breadcrumbs.log("p113 deck corner host=\(host) page=\(page)"
            + " dTL=\(d(mb.minX, bf.minX)),\(d(mb.minY, bf.minY))"
            + " dTR=\(d(mb.maxX, bf.maxX)),\(d(mb.minY, bf.minY))"
            + " dBL=\(d(mb.minX, bf.minX)),\(d(mb.maxY, bf.maxY))"
            + " dBR=\(d(mb.maxX, bf.maxX)),\(d(mb.maxY, bf.maxY))")
    }
}

/// (84) 第 2 条：收起条改回 (80) 形态——我方条贴在系统
/// 小白线**上方**（条底与线顶相接、不重叠），横竖屏下条
/// 尺寸与该方向小白线一致。纵向账（pt，屏底起算）：
/// 系统小白线带 = 底距 gap(8) + 高(5) → 线顶在 13；我方
/// 轨（高 5）在 16pt 容器内底距 5.5（既有装配），故容器
/// 底须落在 13 + join(2) − 5.5 = 9.5。容器底锚相对安全
/// 区底的常量 C 满足 inset − C = 9.5，即 **C = inset −
/// 9.5**：竖屏 inset 34 → C=24.5，与 (80) 的
/// applyMiniBarBottom77 收起常数逐点吻合（(80) 同账：
/// 轨带 15–20、线带 8–13、相接间隙 2）；横屏 inset 21
/// → C=11.5，同式成立（(83) 的 C=inset−2.5 使轨带落回
/// 8–13 与线重合，系 Miller ⑥点名的实根）。
/// 横屏条宽 218：(84) 的 209 系上一代机型惯例值、被
/// Miller (84)⑤ 点名仍小；(85) 审计五以 (84) 真机横屏
/// 图逐像素量测为准——系统线 ≈218pt（高 5.1、底距
/// 7.9），本版改 218（仅此一处常数，高度/底距/竖屏
/// 140/锚位公式全不动）。
enum DeckLayout84 {
    /// 收起轨宽（按朝向）：竖 140（实测）／横 218（(85) 实测量定）。
    static func collapsedTrackWidth(portrait: Bool) -> CGFloat {
        portrait ? 140 : 218
    }
    /// 收起底锚常量（相对安全区底）：C = inset − 9.5。
    static func collapsedBottomConstant(safeAreaBottom inset: CGFloat) -> CGFloat {
        inset > 0 ? inset - 9.5 : -10
    }
}

/// (84) 第 3 条点按见证（DS 定案配套）：台面四钮逐钮
/// touchDown 与 touchUpInside **分离落痕**，每行带该次点
/// 按的 hitTest 链摘要（自命中视图沿 superview 上溯的类
/// 名链，截断 6 层）——下轮判读口径预登记：真机点任一
/// 台面钮，tap84 须出现对应 down/up 两行；down 有 up 无
/// ＝触摸被取消（识别器/覆盖层）；双无＝命中没到按钮
/// （与台身原始触摸 mb.tch78 对位分环）。链摘要在
/// touchDown 时刻以钮中心点对 window 现做 hitTest 取
/// （与真实触摸同点同链）。
enum Tap84 {
    static func log(host: String, btn: String, ev: String, view: UIView) {
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        let point = view.convert(center, to: view.window)
        var chain = "?"
        if let window = view.window, let hit = window.hitTest(point, with: nil) {
            var names: [String] = []
            var node: UIView? = hit
            while let current = node, names.count < 6 {
                names.append(String(describing: type(of: current)))
                node = current.superview
            }
            chain = names.joined(separator: "<")
        }
        Breadcrumbs.log("tap84 host=\(host) btn=\(btn) ev=\(ev)"
            + " x=\(Int(point.x)) y=\(Int(point.y)) hit=\(chain)")
    }
}

/// (83) 第 2 条取证：双击播放台全路径同步落盘见证（只取
/// 证、不改双击逻辑）。双击闪退自 (63) 起无日志定案——本
/// 链把「识别器触发→分域判定→分发→present 守卫→present
/// 完成→舞台露面」每步以 logSync 写盘，崩在哪一步，下一
/// 次启动由 AppDelegate 扫上一会话尾巴（folia-prev-tail）
/// 把最后一步以 crash83 行带回新会话日志头。armed 旗由
/// 分发点置位、舞台露面消费，避免普通开台也冒充双击链。
enum DblTap83 {
    private static var armedHost: String?

    static func step(_ host: String, _ step: String) {
        Breadcrumbs.logSync("dbltap83 host=\(host) step=\(step)")
    }

    static func arm(_ host: String) { armedHost = host }

    /// 舞台露面消费点：仅双击链在飞时落 step=appear 并落旗。
    static func consumeAppear() {
        guard let host = armedHost else { return }
        armedHost = nil
        step(host, "appear")
    }
}

/// (87) 播放台换代共享口径（样片定版 2026-11-25 15:07）：
/// 主题四圆点（台面右上）与模式合并钮循环序的单一出处。
enum Deck87 {
    // port90（任务 13）：主题四圆点撤除后 dotThemes/dotColors 零引用，随之删除；
    // 主题切换仍走长按台面循环（MiniPlayerTheme.stored.next）与设置页。

    /// 模式合并钮单击循环序（87 定版）：随机→顺序→循环→单曲→随机。
    static func nextMode(after mode: QueueManager.PlayMode) -> QueueManager.PlayMode {
        switch mode {
        case .shuffle: return .off
        case .off: return .loopAll
        case .loopAll: return .repeatOne
        case .repeatOne: return .shuffle
        }
    }
}

/// port91 A4 钮面（样板 .t-a4 chrome）：160° 线性渐变
/// （白 .15 → 白 .04）＋边框白 .38/1pt＋内高光，渐变层以
/// 约束钉满钮面、圆角随钮；字形柔光晕由 apply 侧给
/// imageView 加白 .30 光晕（radius 6、offset (0,2)）。
/// 渐变层不接手势、恒在字形之下（insert at 0；调用方原有
/// 的 backgroundColor 状态色仍透过半透渐变可见）。
final class A4GradientView91: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    init(cornerRadius: CGFloat) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.cornerRadius = cornerRadius
        clipsToBounds = true
        let grad = layer as! CAGradientLayer
        grad.colors = [
            UIColor.white.withAlphaComponent(0.15).cgColor,
            UIColor.white.withAlphaComponent(0.04).cgColor,
        ]
        // 160°：自左上向右下。
        grad.startPoint = CGPoint(x: 0.15, y: 0)
        grad.endPoint = CGPoint(x: 0.85, y: 1)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }
}

enum A4Chrome91 {
    /// (94) 94-3：字形层重挂——把 UIButton 的 imageView
    /// 提到全部插入子视图（blur/A4 渐变）之上。UIButton
    /// 在 setImage/状态变化时内部重排，插入层与 imageView
    /// 的相对 z 序无任何代码在刷新后重申（主页墙
    /// refreshMiniBar/refreshDeckIcons82 只 setImage），
    /// 本函数即刷新后重挂的定向修法；无副作用、可重复调。
    static func rehangGlyph(of button: UIButton) {
        if let imageView = button.imageView {
            button.bringSubviewToFront(imageView)
        }
    }

    /// 给钮套 A4 玻璃面：渐变层＋边框＋字形光晕。重复调用
    /// 幂等（已套过的钮按 tag 标记跳过）。cornerRadius 应
    /// 与钮既有圆角一致（调用方在设好圆角后调用）。
    static func apply(to button: UIButton, cornerRadius: CGFloat) {
        if button.viewWithTag(910_411) != nil {
            // (94) 94-3：幂等早退不再整层跳过——渐变层已在
            // 场时仍重挂字形层（主题刷新后 apply 被再调到
            // 的路径靠此把 imageView 提回插入层之上）。
            rehangGlyph(of: button)
            return
        }
        let grad = A4GradientView91(cornerRadius: cornerRadius)
        grad.tag = 910_411
        grad.translatesAutoresizingMaskIntoConstraints = false
        button.insertSubview(grad, at: 0)
        NSLayoutConstraint.activate([
            grad.leadingAnchor.constraint(equalTo: button.leadingAnchor),
            grad.trailingAnchor.constraint(equalTo: button.trailingAnchor),
            grad.topAnchor.constraint(equalTo: button.topAnchor),
            grad.bottomAnchor.constraint(equalTo: button.bottomAnchor),
        ])
        button.layer.borderWidth = 1
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.38).cgColor
        if let imageView = button.imageView {
            imageView.layer.shadowColor = UIColor.white.cgColor
            imageView.layer.shadowOpacity = 0.30
            imageView.layer.shadowRadius = 6
            imageView.layer.shadowOffset = CGSize(width: 0, height: 2)
        }
        // (94) 94-3：渐变层 insert at 0 后再确认字形层在最上。
        rehangGlyph(of: button)
    }
}

/// (82) 第 2 条点按见证：新台/控制台每个按钮动作入口落一
/// 行，含 zone 与落点坐标（按钮中心，台/面板坐标系）——下
/// 一份日志必须能数出每次点按，与 (81)「接线齐全但落痕 0
/// 次」的断点对位。
enum DeckTap82 {
    static func log(host: String, zone: String, point: CGPoint) {
        Breadcrumbs.log("tap82 host=\(host) zone=\(zone)"
            + " x=\(Int(point.x)) y=\(Int(point.y))")
    }

    static func log(host: String, zone: String, view: UIView) {
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        let point = view.convert(center, to: view.window)
        log(host: host, zone: zone, point: point)
    }
}
