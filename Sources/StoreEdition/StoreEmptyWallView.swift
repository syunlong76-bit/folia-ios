#if STORE_EDITION
import UIKit

/// 商店版空墙引导（v1.1）：墙无卡时居中引导卡——导入本地
/// 音乐（真入口，present 本地分区）＋ Apple Music 占位钮
/// （点了给提示，不崩）。卡外区域触摸穿透给墙面，不吞手势；
/// 横竖屏均居中，宽度上限 340。
final class StoreEmptyWallView: UIView {

    var onImportTapped: (() -> Void)?
    var onAppleMusicTapped: (() -> Void)?

    private let card = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = UIColor(white: 0.12, alpha: 0.92)
        card.layer.cornerRadius = 20
        card.layer.borderWidth = 0.5
        card.layer.borderColor = UIColor(white: 1, alpha: 0.14).cgColor
        addSubview(card)

        let title = UILabel()
        title.text = "墙面还是空的"
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        title.textColor = .white
        title.textAlignment = .center

        let subtitle = UILabel()
        subtitle.text = "导入你自己的音乐，封面就会上墙。\nApple Music 资料库接入正在路上。"
        subtitle.font = .systemFont(ofSize: 14)
        subtitle.textColor = UIColor(white: 1, alpha: 0.65)
        subtitle.textAlignment = .center
        subtitle.numberOfLines = 0

        let importButton = UIButton(type: .system)
        importButton.setTitle("导入本地音乐", for: .normal)
        importButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        importButton.setTitleColor(.black, for: .normal)
        importButton.backgroundColor = .white
        importButton.layer.cornerRadius = 22
        importButton.addTarget(self, action: #selector(importTapped),
                               for: .touchUpInside)

        let appleButton = UIButton(type: .system)
        appleButton.setTitle("Apple Music（即将接入）", for: .normal)
        appleButton.titleLabel?.font = .systemFont(ofSize: 16)
        appleButton.setTitleColor(UIColor(white: 1, alpha: 0.85), for: .normal)
        appleButton.backgroundColor = UIColor(white: 1, alpha: 0.12)
        appleButton.layer.cornerRadius = 22
        appleButton.addTarget(self, action: #selector(appleTapped),
                              for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [
            title, subtitle, importButton, appleButton])
        stack.axis = .vertical
        stack.spacing = 14
        stack.setCustomSpacing(20, after: subtitle)
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: centerXAnchor),
            card.centerYAnchor.constraint(equalTo: centerYAnchor),
            card.widthAnchor.constraint(lessThanOrEqualToConstant: 340),
            card.leadingAnchor.constraint(
                greaterThanOrEqualTo: leadingAnchor, constant: 24),
            card.trailingAnchor.constraint(
                lessThanOrEqualTo: trailingAnchor, constant: -24),
            stack.topAnchor.constraint(
                equalTo: card.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(
                equalTo: card.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(
                equalTo: card.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(
                equalTo: card.trailingAnchor, constant: -24),
            importButton.heightAnchor.constraint(equalToConstant: 44),
            appleButton.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    @objc private func importTapped() { onImportTapped?() }
    @objc private func appleTapped() { onAppleMusicTapped?() }

    /// 卡外穿透：墙面平移/点按不被引导层吞掉。
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01 else { return nil }
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}
#endif
