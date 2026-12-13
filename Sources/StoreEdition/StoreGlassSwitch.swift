#if STORE_EDITION
import UIKit

final class StoreGlassSwitch: UIControl {
    private let rail = UIView()
    private let thumb = UIView()
    private let feedback = UISelectionFeedbackGenerator()
    private var origin: CGFloat = 0
    private var moved = false
    private var position: CGFloat = 0
    private(set) var isOn = false
    override var intrinsicContentSize: CGSize { CGSize(width: 58, height: 44) }

    init(_ value: Bool, title: String) {
        super.init(frame: .zero)
        isOn = value
        accessibilityLabel = title
        isAccessibilityElement = true
        accessibilityTraits = .button
        setContentCompressionResistancePriority(.required, for: .horizontal)
        rail.frame = CGRect(x: 0, y: 6, width: 58, height: 32)
        rail.layer.cornerRadius = 16
        thumb.frame = CGRect(x: 3, y: 3, width: 26, height: 26)
        thumb.layer.cornerRadius = 13
        thumb.backgroundColor = UIColor.white.withAlphaComponent(0.42)
        for part in [rail, thumb] {
            part.isUserInteractionEnabled = false
            part.layer.borderWidth = part === thumb ? 1.5 : 0.5
            part.layer.borderColor = UIColor.white.withAlphaComponent(0.66).cgColor
        }
        let glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
        glass.frame = rail.bounds
        glass.alpha = 0.42
        rail.clipsToBounds = true
        rail.addSubview(glass)
        thumb.layer.shadowOpacity = 0.24
        thumb.layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(rail)
        rail.addSubview(thumb)
        settle(value, animated: false)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func drawPosition(_ p: CGFloat) {
        position = p
        thumb.center.x = 16 + 26 * p
        rail.backgroundColor = UIColor(red: 0.07 + 0.28*p, green: 0.08 + 0.61*p,
                                       blue: 0.11 + 0.49*p, alpha: 0.4 + 0.6*p)
    }
    private func settle(_ value: Bool, animated: Bool = true) {
        let changed = value != isOn
        isOn = value
        accessibilityValue = value ? "开" : "关"
        UIView.animate(withDuration: animated && !UIAccessibility.isReduceMotionEnabled ? 0.32 : 0,
                       delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0,
                       options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.drawPosition(value ? 1 : 0)
        }
        if changed { sendActions(for: .valueChanged) }
    }
    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        Breadcrumbs.log("v4.switch.begin")
        origin = touch.location(in: self).x
        moved = false
        feedback.prepare()
        return true
    }
    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let dx = touch.location(in: self).x - origin
        if moved || abs(dx) >= 4 {
            moved = true
            let p = min(1, max(0, (isOn ? 1 : 0) + dx / 26))
            if (p > 0.5) != (position > 0.5), StorePrefs.bool("feedback", true) { feedback.selectionChanged() }
            drawPosition(p)
        }
        return true
    }
    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        Breadcrumbs.log("v4.switch.end")
        if !moved, StorePrefs.bool("feedback", true) { feedback.selectionChanged() }
        settle(moved ? position > 0.5 : !isOn)
    }
    override func cancelTracking(with event: UIEvent?) {
        Breadcrumbs.log("v4.switch.cancel")
        settle(isOn)
    }
    override func accessibilityActivate() -> Bool { settle(!isOn); return true }
}
#endif
