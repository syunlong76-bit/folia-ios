#if STORE_EDITION
import UIKit

/// 软轮盘（v1.11，蓝本 soft-wheel-sample 验收版）：右上角
/// 36 小主钮（v1.12 缩小腾空间贴角落）（两线两圆极简滑杆，清透液态玻璃），点按扇形
/// 展开八功能钮向左下（双环错角），设置项极简齿轮；再点
/// 主钮或点钮后收回。动作走 StoreFunctionCard.handler 同
/// 落点（本地/日记/搜索/设置/队列/更多/控制台/视图）。
final class StoreSoftWheelView: UIView {

    private let hub = UIButton(type: .system)
    private var buttons: [UIButton] = []
    private var open = false
    private static let items: [(icon: String, name: String, action: String)] = [
        ("photo.on.rectangle", "切换墙面", "wall-style"),
        ("folder", "本地", "local"),
        ("book", "日记", "diary"),
        ("magnifyingglass", "搜索", "search"),
        ("gearshape", "设置", "settings"),
        ("list.bullet", "队列", "queue"),
        ("ellipsis", "更多", "more"),
        ("music.note.list", "控制台", "console"),
        ("square.grid.2x2", "视图", "layout-cycle"),
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        hub.frame = CGRect(x: 0, y: 0, width: 36, height: 36)
        styleGlass(hub)
        hub.setImage(Self.hubIcon(), for: .normal)
        hub.tintColor = UIColor(red: 0.15, green: 0.15, blue: 0.17, alpha: 0.92)
        hub.accessibilityLabel = "功能"
        hub.addTarget(self, action: #selector(hubTapped), for: .touchUpInside)
        addSubview(hub)
        for item in Self.items {
            let b = UIButton(type: .system)
            b.frame = CGRect(x: 3, y: 3, width: 30, height: 30)
            styleGlass(b)
            b.setImage(UIImage(systemName: item.icon,
                withConfiguration: UIImage.SymbolConfiguration(
                    pointSize: 13, weight: .light)), for: .normal)
            b.tintColor = UIColor(red: 0.15, green: 0.15, blue: 0.17, alpha: 0.92)
            b.accessibilityLabel = item.name
            b.alpha = 0
            b.isUserInteractionEnabled = false
            b.addAction(UIAction { [weak self] _ in
                self?.fire(item.action)
            }, for: .touchUpInside)
            buttons.append(b)
            addSubview(b)
        }
        bringSubviewToFront(hub)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    private func styleGlass(_ b: UIButton) {
        b.backgroundColor = UIColor.white.withAlphaComponent(0.55)
        b.layer.cornerRadius = b.bounds.width / 2
        b.layer.borderWidth = 1
        b.layer.borderColor = UIColor.white.withAlphaComponent(0.8).cgColor
        b.layer.shadowColor = UIColor.black.cgColor
        b.layer.shadowOpacity = 0.14
        b.layer.shadowRadius = 10
        b.layer.shadowOffset = CGSize(width: 0, height: 4)
    }

    /// 主钮极简图标：两条横线加两颗实心圆钮（上右下左）。
    private static func hubIcon() -> UIImage {
        let size = CGSize(width: 24, height: 24)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.black.setStroke()
            UIColor.black.setFill()
            for (cy, cx) in [(9, 15.5), (15, 8.5)] as [(CGFloat, CGFloat)] {
                let line = UIBezierPath()
                line.move(to: CGPoint(x: 4.5, y: cy))
                line.addLine(to: CGPoint(x: 19.5, y: cy))
                line.lineWidth = 1.6
                line.lineCapStyle = .round
                line.stroke()
                UIBezierPath(ovalIn: CGRect(x: cx - 2.6, y: cy - 2.6,
                                            width: 5.2, height: 5.2)).fill()
            }
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if hub.frame.insetBy(dx: -6, dy: -6).contains(point) { return true }
        guard open else { return false }
        return buttons.contains { $0.frame.insetBy(dx: -4, dy: -4).contains(point) }
    }

    @objc private func hubTapped() {
        open.toggle()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Breadcrumbs.log("store.wheel open=\(open ? 1 : 0)")
        // v1.13 批注挤兑优化：钮 32→30、双环 66/116 拉开，
        // 9 钮（含进总设置台的墙面样式切换）角度均布无重叠。
        let angles: [CGFloat] = [84, 56, 28, 0, 88, 68, 48, 28, 8]
        let radii: [CGFloat] = [66, 66, 66, 66, 116, 116, 116, 116, 116]
        for (i, b) in buttons.enumerated() {
            let target: CGPoint
            if open {
                let rad = angles[i] * .pi / 180
                target = CGPoint(x: 18 - cos(rad) * radii[i],
                                 y: 18 + sin(rad) * radii[i])
            } else {
                target = CGPoint(x: 18, y: 18)
            }
            b.isUserInteractionEnabled = open
            UIView.animate(withDuration: 0.5,
                           delay: open ? Double(i) * 0.015 : 0,
                           usingSpringWithDamping: 0.72,
                           initialSpringVelocity: 0.4,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                b.center = target
                b.alpha = self.open ? 1 : 0
                b.transform = self.open
                    ? .identity
                    : CGAffineTransform(scaleX: 0.5, y: 0.5)
            }
        }
        UIView.animate(withDuration: 0.45, delay: 0,
                       usingSpringWithDamping: 0.7, initialSpringVelocity: 0.4,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.hub.transform = self.open
                ? CGAffineTransform(rotationAngle: .pi / 2) : .identity
        }
    }

    private func fire(_ action: String) {
        if open { hubTapped() }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if action == "layout-cycle" {
            let cur = UserDefaults.standard.integer(
                forKey: "store.playlistViewMode16")
            let next = (cur + 1) % 4
            Breadcrumbs.log("store.wheel tap=layout\(next)")
            StoreFunctionCard.handler?("layout\(next)")
            return
        }
        Breadcrumbs.log("store.wheel tap=\(action)")
        StoreFunctionCard.handler?(action)
    }
}
#endif
