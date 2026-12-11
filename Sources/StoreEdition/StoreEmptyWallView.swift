#if STORE_EDITION
import UIKit

/// 商店版空墙引导（v1.1 起，v1.2 接 Apple Music 状态机）：
/// 墙无卡时居中引导卡——导入本地音乐（真入口，present 本地
/// 分区）＋ Apple Music 状态钮（文案与动作随授权/订阅/资料
/// 库状态走，任何状态都有下一步，不留死胡同）。卡外区域触摸
/// 穿透给墙面，不吞手势；横竖屏均居中，宽度上限 340。
final class StoreEmptyWallView: UIView {

    var onImportTapped: (() -> Void)?
    var onAppleMusicTapped: (() -> Void)?

    private let card = UIView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let appleButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear

        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = UIColor(white: 0.12, alpha: 0.92)
        card.layer.cornerRadius = 20
        card.layer.borderWidth = 0.5
        card.layer.borderColor = UIColor(white: 1, alpha: 0.14).cgColor
        addSubview(card)

        titleLabel.text = "墙面还是空的"
        titleLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        titleLabel.textColor = .white
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0

        subtitleLabel.text = "导入你自己的音乐，封面就会上墙。"
        subtitleLabel.font = .systemFont(ofSize: 14)
        subtitleLabel.textColor = UIColor(white: 1, alpha: 0.65)
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 0

        let importButton = UIButton(type: .system)
        importButton.setTitle("导入本地音乐", for: .normal)
        importButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        importButton.setTitleColor(.black, for: .normal)
        importButton.backgroundColor = .white
        importButton.layer.cornerRadius = 22
        importButton.addTarget(self, action: #selector(importTapped),
                               for: .touchUpInside)

        appleButton.setTitle("连接 Apple Music", for: .normal)
        appleButton.titleLabel?.font = .systemFont(ofSize: 16)
        appleButton.setTitleColor(UIColor(white: 1, alpha: 0.85), for: .normal)
        appleButton.backgroundColor = UIColor(white: 1, alpha: 0.12)
        appleButton.layer.cornerRadius = 22
        appleButton.addTarget(self, action: #selector(appleTapped),
                              for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [
            titleLabel, subtitleLabel, importButton, appleButton])
        stack.axis = .vertical
        stack.spacing = 14
        stack.setCustomSpacing(20, after: subtitleLabel)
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

    /// 按 Apple Music 状态机刷新文案（动作分发在宿主）。
    func configure(state: StoreMusicState) {
        switch state {
        case .loading:
            titleLabel.text = "正在读取资料库"
            subtitleLabel.text = "把你的 Apple Music 专辑和歌单铺上墙面…"
            appleButton.setTitle("读取中…", for: .normal)
            appleButton.isEnabled = false
        case .notDetermined:
            titleLabel.text = "墙面还是空的"
            subtitleLabel.text = "连接 Apple Music，你资料库里的专辑和歌单封面就会铺满墙面。"
            appleButton.setTitle("连接 Apple Music", for: .normal)
            appleButton.isEnabled = true
        case .denied:
            titleLabel.text = "还没拿到资料库权限"
            subtitleLabel.text = "Virelai 需要读取你的 Apple Music 资料库才能上墙。去系统设置里打开媒体与 Apple Music 权限，再回来。"
            appleButton.setTitle("去设置开启", for: .normal)
            appleButton.isEnabled = true
        case .restricted:
            titleLabel.text = "资料库访问受限"
            subtitleLabel.text = "这台设备的访问限制不允许读取 Apple Music 资料库。可以先导入本地音乐。"
            appleButton.setTitle("去设置查看", for: .normal)
            appleButton.isEnabled = true
        case .noSubscription:
            titleLabel.text = "需要 Apple Music 订阅"
            subtitleLabel.text = "资料库里的歌需要有效的 Apple Music 订阅才能播放。订阅后回来，封面就会上墙。"
            appleButton.setTitle("去订阅 Apple Music", for: .normal)
            appleButton.isEnabled = true
        case .emptyLibrary:
            titleLabel.text = "资料库还是空的"
            subtitleLabel.text = "去 Apple Music 把喜欢的专辑和歌单加进资料库，回来点刷新，封面就会上墙。"
            appleButton.setTitle("刷新资料库", for: .normal)
            appleButton.isEnabled = true
        case .ready:
            titleLabel.text = "墙面还是空的"
            subtitleLabel.text = "导入你自己的音乐，封面就会上墙。"
            appleButton.setTitle("刷新资料库", for: .normal)
            appleButton.isEnabled = true
        case .failed(let message):
            titleLabel.text = "资料库读取失败"
            subtitleLabel.text = "\(message)\n可以重试，或先导入本地音乐。"
            appleButton.setTitle("重试", for: .normal)
            appleButton.isEnabled = true
        }
    }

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
