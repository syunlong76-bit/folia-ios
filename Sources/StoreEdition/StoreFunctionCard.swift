#if STORE_EDITION
import Combine
import UIKit

/// v1.6 功能海报卡（Miller 2026-12-11 18:30 批注：缝的功能
/// 板块图标全都搬到一个海报展示面）：商店版取消中缝列，
/// 缝上全部功能图标排进墙上一张固定功能海报卡，点按真
/// 功能。动作经静态 handler 回宿主（HomeWall 装配时注入，
/// 与原缝回调同一落点，不新造通路）。
enum StoreFunctionCard {
    static let entryId = "store_function_card"
    /// 动作键：local/diary/search/settings/queue/more/console/
    /// layout0..3（网格/列表/拍立得/海报）/prev/play/next。
    static var handler: ((String) -> Void)?
}

final class StoreFunctionCardView: UIView {

    private var playButton: UIButton?
    private var cancellable: AnyCancellable?
    private var layoutButtons: [UIButton] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.10, green: 0.10,
                                  blue: 0.16, alpha: 1)
        layer.cornerRadius = 8
        clipsToBounds = true
        let grad = CAGradientLayer()
        grad.colors = [UIColor(red: 0.16, green: 0.13, blue: 0.45, alpha: 1).cgColor,
                       UIColor(red: 0.38, green: 0.16, blue: 0.62, alpha: 1).cgColor]
        grad.startPoint = CGPoint(x: 0, y: 0)
        grad.endPoint = CGPoint(x: 1, y: 1)
        grad.frame = CGRect(x: 0, y: 0, width: 600, height: 900)
        layer.addSublayer(grad)
        build()
        cancellable = PlaybackEngine.shared.$isPlaying
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshPlayState() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    private func makeButton(icon: String, title: String,
                            action: String) -> UIButton {
        let b = UIButton(type: .system)
        var cfg = UIButton.Configuration.plain()
        cfg.image = UIImage(systemName: icon,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 17))
        cfg.title = title
        cfg.imagePlacement = .top
        cfg.imagePadding = 4
        cfg.baseForegroundColor = .white
        cfg.titleTextAttributesTransformer =
            UIConfigurationTextAttributesTransformer { attrs in
                var a = attrs
                a.font = .systemFont(ofSize: 11, weight: .medium)
                return a
            }
        b.configuration = cfg
        b.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        b.layer.cornerRadius = 14
        b.accessibilityLabel = title
        b.addAction(UIAction { _ in
            Breadcrumbs.log("store.funccard tap=\(action)")
            StoreFunctionCard.handler?(action)
        }, for: .touchUpInside)
        return b
    }

    private func build() {
        let title = UILabel()
        title.text = "书库"
        title.font = .systemFont(ofSize: 20, weight: .bold)
        title.textColor = .white
        let sub = UILabel()
        sub.text = "Virelai 功能"
        sub.font = .systemFont(ofSize: 12)
        sub.textColor = UIColor.white.withAlphaComponent(0.65)

        // 缝功能全集（与 v1.5 缝内可见项逐项对应）：
        // 本地页签 / 日记本入口 / 搜索 / 设置 / 队列 / 更多 /
        // 控制台 / 视图四形态 / 上一首·播放·下一首。
        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = 8
        grid.distribution = .fillEqually
        let rows: [[(String, String, String)]] = [
            [("folder", "本地", "local"),
             ("book", "日记", "diary"),
             ("magnifyingglass", "搜索", "search")],
            [("gearshape", "设置", "settings"),
             ("list.bullet", "队列", "queue"),
             ("ellipsis", "更多", "more")],
            [("music.note.list", "控制台", "console"),
             ("square.grid.2x2", "网格", "layout0"),
             ("list.bullet.rectangle", "列表", "layout1")],
            [("photo.on.rectangle", "拍立得", "layout2"),
             ("photo", "海报", "layout3"),
             ("backward.fill", "上一首", "prev")],
        ]
        for row in rows {
            let h = UIStackView()
            h.axis = .horizontal
            h.spacing = 8
            h.distribution = .fillEqually
            for (icon, name, action) in row {
                let b = makeButton(icon: icon, title: name, action: action)
                if action.hasPrefix("layout") { layoutButtons.append(b) }
                h.addArrangedSubview(b)
            }
            grid.addArrangedSubview(h)
        }
        let transport = UIStackView()
        transport.axis = .horizontal
        transport.spacing = 8
        transport.distribution = .fillEqually
        let play = makeButton(icon: "play.fill", title: "播放", action: "play")
        playButton = play
        transport.addArrangedSubview(play)
        transport.addArrangedSubview(
            makeButton(icon: "forward.fill", title: "下一首", action: "next"))

        let col = UIStackView(arrangedSubviews: [title, sub, grid, transport])
        col.axis = .vertical
        col.spacing = 8
        col.translatesAutoresizingMaskIntoConstraints = false
        addSubview(col)
        NSLayoutConstraint.activate([
            col.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            col.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            col.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            col.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            grid.heightAnchor.constraint(
                greaterThanOrEqualTo: heightAnchor, multiplier: 0.52),
            transport.heightAnchor.constraint(equalToConstant: 52),
        ])
        refreshPlayState()
        refreshLayoutSelection()
    }

    private func refreshPlayState() {
        let playing = PlaybackEngine.shared.isPlaying
        var cfg = playButton?.configuration
        cfg?.image = UIImage(systemName: playing ? "pause.fill" : "play.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 17))
        cfg?.title = playing ? "暂停" : "播放"
        playButton?.configuration = cfg
    }

    /// 视图四形态选中态与歌单页同一持久键（foliaPlaylistLayout91
    /// 0 网格/1 列表/2 拍立得，3 海报为叠加态单独记）。
    func refreshLayoutSelection() {
        let mode = UserDefaults.standard.integer(
            forKey: "store.playlistViewMode16")
        for (i, b) in layoutButtons.enumerated() {
            b.backgroundColor = i == mode
                ? UIColor.white.withAlphaComponent(0.34)
                : UIColor.white.withAlphaComponent(0.12)
        }
    }
}
#endif
