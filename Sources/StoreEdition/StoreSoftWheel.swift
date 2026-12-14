#if STORE_EDITION
import UIKit

/// 右上角玻璃滑槽。拖动主钮展开，点按执行原有功能。
final class StoreSoftWheelView: UIView {

    private let hub = UIButton(type: .system)
    private let tray = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
    private var origin: CGFloat = 0
    private var open = false
    private static let items: [(icon: String, name: String, action: String)] = [
        ("photo.on.rectangle", "切换墙面", "wall-style"),
        ("folder", "本地", "local"),
        ("book", "日记", "diary"),
        ("magnifyingglass", "搜索", "search"),
        ("gearshape", "设置", "settings"),
        ("ellipsis", "更多", "more"),
        ("music.note.list", "控制台", "console"),
        ("heart.fill", "我喜欢的音乐", "liked"),
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        hub.frame = CGRect(x: 0, y: 0, width: 36, height: 36)
        styleGlass(hub)
        hub.setImage(Self.hubIcon(), for: .normal)
        hub.tintColor = UIColor(red: 0.15, green: 0.15, blue: 0.17, alpha: 0.92)
        hub.accessibilityLabel = "设置台"
        hub.addTarget(self, action: #selector(hubTapped), for: .touchUpInside)
        hub.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(slide(_:))))
        addSubview(hub)
        tray.frame = CGRect(x: -148, y: 44, width: 184, height: 96)
        tray.layer.cornerRadius = 25
        tray.layer.cornerCurve = .continuous
        tray.clipsToBounds = true
        addSubview(tray)
        for (i, item) in Self.items.enumerated() {
            let button = UIButton(type: .system)
            button.frame = CGRect(x: 4 + 44 * (i % 4), y: 4 + 44 * (i / 4), width: 44, height: 44)
            button.setImage(UIImage(systemName: item.icon), for: .normal)
            button.tintColor = .label
            button.accessibilityLabel = item.name
            button.addAction(UIAction { [weak self] _ in
                self?.settle(false)
                StoreFunctionCard.handler?(item.action)
            }, for: .touchUpInside)
            tray.contentView.addSubview(button)
        }
        render(0)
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

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled else { return nil }
        if hub.frame.insetBy(dx: -4, dy: -4).contains(point) { return hub }
        return open ? tray.hitTest(convert(point, to: tray), with: event) : nil
    }

    private func render(_ p: CGFloat) {
        tray.alpha = p
        tray.transform = UIAccessibility.isReduceMotionEnabled ? .identity :
            CGAffineTransform(translationX: 0, y: (p - 1) * 32).scaledBy(x: 1, y: 0.4 + 0.6 * p)
    }

    @objc private func hubTapped() { settle(!open) }

    @objc private func slide(_ pan: UIPanGestureRecognizer) {
        let distance = pan.translation(in: self).y
        switch pan.state {
        case .began:
            Breadcrumbs.log("store.tray begin")
            origin = CGFloat(tray.layer.presentation()?.opacity ?? tray.layer.opacity)
            tray.layer.removeAllAnimations()
            render(origin)
        case .changed:
            render(min(1, max(0, origin + distance / 96)))
        case .ended:
            settle(origin + (distance + 0.15 * pan.velocity(in: self).y) / 96 > 0.5)
        case .cancelled, .failed:
            Breadcrumbs.log("store.tray cancel")
            settle(open)
        default: break
        }
    }

    private func settle(_ show: Bool) {
        if show != open && StorePrefs.bool("feedback", true) {
            UISelectionFeedbackGenerator().selectionChanged()
        }
        open = show
        hub.accessibilityValue = show ? "展开" : "收起"
        Breadcrumbs.log("store.tray open=\(show)")
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0.12 : 0.36,
                       delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0,
                       options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.render(show ? 1 : 0)
        }
    }
}
#endif
