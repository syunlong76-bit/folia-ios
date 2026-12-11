#if STORE_EDITION
import UIKit

/// v1.6 功能海报卡（Miller 2026-12-11 18:30 批注：缝的功能
/// 板块图标全都搬到一个海报展示面）；v1.7 重排（18:xx 真机
/// 判词：14 图标塞一张小卡全挤在一起重叠、点了没反应）。
///
/// 账面：真机卡面约 208×128pt。14 钮 44pt 热区需 4 列×4 行
/// ＝176pt 高，物理上装不下，旧版 stack fillEqually 把行高
/// 压到约 10pt，图标文字全叠、按钮实际帧细条化，点按落到
/// 面板背景被墙面吞掉——重叠与没反应是同一个根。
///
/// v1.7 取舍：卡面只留 8 钮 4 列×2 行手动帧布局（钮约
/// 44×52，热区达标）：本地/日记/搜索/设置/队列/更多/
/// 控制台/视图。视图四形态合并为一个循环钮（钮面显示当前
/// 形态名，点按 网格→列表→拍立得→海报 循环，歌单页顶行
/// 菜单仍可直选）。上一首/播放/下一首撤出卡面：底部细条
/// 点按展开的四款播放台已有完整播放控制，卡内三键纯冗余，
/// 撤掉换热区。标题/副标题撤掉，卡面全给按钮。
/// 动作经静态 handler 回宿主，与原缝回调同一落点。
enum StoreFunctionCard {
    static let entryId = "store_function_card"
    /// 动作键：local/diary/search/settings/queue/more/console/
    /// layout0..3（网格/列表/拍立得/海报，视图循环钮发出）。
    static var handler: ((String) -> Void)?
}

final class StoreFunctionCardView: UIView {

    private var buttons: [(action: String, button: UIButton)] = []
    private var layoutButton: UIButton?
    private static let layoutNames = ["网格", "列表", "拍立得", "海报"]
    private static let layoutIcons = ["square.grid.2x2",
                                      "list.bullet.rectangle",
                                      "photo.on.rectangle", "photo"]

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.10, green: 0.10,
                                  blue: 0.16, alpha: 1)
        layer.cornerRadius = 8
        clipsToBounds = true
        isUserInteractionEnabled = true
        let grad = CAGradientLayer()
        grad.colors = [UIColor(red: 0.16, green: 0.13, blue: 0.45, alpha: 1).cgColor,
                       UIColor(red: 0.38, green: 0.16, blue: 0.62, alpha: 1).cgColor]
        grad.startPoint = CGPoint(x: 0, y: 0)
        grad.endPoint = CGPoint(x: 1, y: 1)
        grad.frame = CGRect(x: 0, y: 0, width: 600, height: 900)
        layer.addSublayer(grad)
        build()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    private func makeButton(icon: String, title: String,
                            action: String) -> UIButton {
        let b = UIButton(type: .system)
        var cfg = UIButton.Configuration.plain()
        cfg.image = UIImage(systemName: icon,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 16))
        cfg.title = title
        cfg.imagePlacement = .top
        cfg.imagePadding = 3
        cfg.baseForegroundColor = .white
        cfg.titleTextAttributesTransformer =
            UIConfigurationTextAttributesTransformer { attrs in
                var a = attrs
                a.font = .systemFont(ofSize: 10.5, weight: .medium)
                return a
            }
        b.configuration = cfg
        b.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        b.layer.cornerRadius = 12
        b.accessibilityLabel = title
        b.addAction(UIAction { _ in
            Breadcrumbs.log("store.funccard tap=\(action)")
            StoreFunctionCard.handler?(action)
        }, for: .touchUpInside)
        return b
    }

    private func build() {
        let items: [(String, String, String)] = [
            ("folder", "本地", "local"),
            ("book", "日记", "diary"),
            ("magnifyingglass", "搜索", "search"),
            ("gearshape", "设置", "settings"),
            ("list.bullet", "队列", "queue"),
            ("ellipsis", "更多", "more"),
            ("music.note.list", "控制台", "console"),
        ]
        for (icon, name, action) in items {
            let b = makeButton(icon: icon, title: name, action: action)
            buttons.append((action, b))
            addSubview(b)
        }
        // 视图循环钮：钮面＝当前形态，点按切下一形态。
        let layout = UIButton(type: .system)
        layout.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        layout.layer.cornerRadius = 12
        layout.addAction(UIAction { [weak self] _ in
            let cur = UserDefaults.standard.integer(
                forKey: "store.playlistViewMode16")
            let next = (cur + 1) % 4
            Breadcrumbs.log("store.funccard tap=layout\(next)")
            StoreFunctionCard.handler?("layout\(next)")
            self?.refreshLayoutSelection()
        }, for: .touchUpInside)
        layoutButton = layout
        addSubview(layout)
        refreshLayoutSelection()
    }

    /// 手动帧布局 4 列×2 行：钮宽＝(卡宽−2×8−3×6)/4，
    /// 208pt 卡面钮宽 43.5、钮高 (128−16−6)/2＝53，热区
    /// 约 44×53 不重叠；卡面更小时等比收缩不叠压。
    override func layoutSubviews() {
        super.layoutSubviews()
        let pad: CGFloat = 8, gap: CGFloat = 6
        let cols = 4, rows = 2
        let w = max((bounds.width - pad * 2 - gap * CGFloat(cols - 1))
                    / CGFloat(cols), 1)
        let h = max((bounds.height - pad * 2 - gap * CGFloat(rows - 1))
                    / CGFloat(rows), 1)
        let all = buttons.map(\.button)
            + (layoutButton.map { [$0] } ?? [])
        for (i, b) in all.enumerated() {
            let col = CGFloat(i % cols), row = CGFloat(i / cols)
            b.frame = CGRect(x: pad + col * (w + gap),
                             y: pad + row * (h + gap),
                             width: w, height: h)
        }
    }

    /// 视图形态选中态与歌单页同一持久键（store.playlistViewMode16）。
    func refreshLayoutSelection() {
        let mode = min(max(UserDefaults.standard.integer(
            forKey: "store.playlistViewMode16"), 0), 3)
        var cfg = UIButton.Configuration.plain()
        cfg.image = UIImage(systemName: Self.layoutIcons[mode],
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 16))
        cfg.title = Self.layoutNames[mode]
        cfg.imagePlacement = .top
        cfg.imagePadding = 3
        cfg.baseForegroundColor = .white
        cfg.titleTextAttributesTransformer =
            UIConfigurationTextAttributesTransformer { attrs in
                var a = attrs
                a.font = .systemFont(ofSize: 10.5, weight: .medium)
                return a
            }
        layoutButton?.configuration = cfg
        layoutButton?.accessibilityLabel = "视图：" + Self.layoutNames[mode]
    }
}
#endif
