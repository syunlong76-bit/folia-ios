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
    static var homeMode: Int {
        get { min(3, max(0, UserDefaults.standard.integer(forKey: "store.homeViewMode"))) }
        set { UserDefaults.standard.set(newValue, forKey: "store.homeViewMode") }
    }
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
        // v1.8 Miller 判词：深紫块与墙面彩色封套不和谐、突兀。
        // 改浅色毛玻璃＋粉彩渐变，与墙面占位色系同族。
        backgroundColor = UIColor(red: 0.93, green: 0.90,
                                  blue: 0.96, alpha: 1)
        layer.cornerRadius = 8
        clipsToBounds = true
        isUserInteractionEnabled = true
        let grad = CAGradientLayer()
        grad.colors = [UIColor(red: 0.96, green: 0.90, blue: 0.94, alpha: 1).cgColor,
                       UIColor(red: 0.86, green: 0.90, blue: 0.96, alpha: 1).cgColor,
                       UIColor(red: 0.88, green: 0.94, blue: 0.90, alpha: 1).cgColor]
        grad.startPoint = CGPoint(x: 0, y: 0)
        grad.endPoint = CGPoint(x: 1, y: 1)
        grad.frame = CGRect(x: 0, y: 0, width: 600, height: 900)
        layer.addSublayer(grad)
        build()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    /// v1.8：只要图标不要文字（Miller 判词）；按下当帧弹性
    /// 缩放＋触觉，松手弹簧回弹（ui-motion：按压 response
    /// 0.3、ζ0.85，按下即响应、只动 transform）。
    private func makeButton(icon: String, title: String,
                            action: String) -> UIButton {
        let b = UIButton(type: .system)
        var cfg = UIButton.Configuration.plain()
        // v1.10.3（Miller）：设置图标极简柔线——两条横线加
        // 两颗实心圆钮（上行靠右、下行靠左，与软轮盘主钮
        // 同族），齿轮退役；其余图标细线化（light 字重）。
        cfg.image = action == "settings"
            ? Self.minimalSettingsIcon()
            : UIImage(systemName: icon,
                withConfiguration: UIImage.SymbolConfiguration(
                    pointSize: 20, weight: .light))
        cfg.baseForegroundColor = UIColor(red: 0.24, green: 0.22,
                                          blue: 0.34, alpha: 1)
        b.configuration = cfg
        b.backgroundColor = UIColor.white.withAlphaComponent(0.55)
        b.layer.cornerRadius = 14
        b.layer.shadowColor = UIColor.black.cgColor
        b.layer.shadowOpacity = 0.06
        b.layer.shadowRadius = 4
        b.layer.shadowOffset = CGSize(width: 0, height: 1)
        b.accessibilityLabel = title
        b.addAction(UIAction { [weak b] _ in
            guard let b else { return }
            UIView.animate(withDuration: 0.12, delay: 0,
                           options: [.allowUserInteraction,
                                     .beginFromCurrentState]) {
                b.transform = CGAffineTransform(scaleX: 0.86, y: 0.86)
            }
        }, for: .touchDown)
        b.addAction(UIAction { [weak b] _ in
            guard let b else { return }
            UIView.animate(withDuration: 0.45, delay: 0,
                           usingSpringWithDamping: 0.55,
                           initialSpringVelocity: 0.6,
                           options: [.allowUserInteraction,
                                     .beginFromCurrentState]) {
                b.transform = .identity
            }
        }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
        b.addAction(UIAction { _ in
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            // layout-cycle 由下方专用动作算下一形态，不重复发。
            guard action != "layout-cycle" else { return }
            Breadcrumbs.log("store.funccard tap=\(action)")
            StoreFunctionCard.handler?(action)
        }, for: .touchUpInside)
        return b
    }

    /// 极简设置图标（原创手绘，24 画布）：两条圆头横线
    /// （y 9/15、x 4.5–19.5、线宽 1.6）＋两颗实心圆钮
    /// （r 2.6，上行 x 15.5 靠右、下行 x 8.5 靠左，线头
    /// 收进圆钮不露截）。模板图，tint 由按钮前景色决定。
    private static func minimalSettingsIcon() -> UIImage {
        let size = CGSize(width: 24, height: 24)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { _ in
            UIColor.black.setStroke()
            UIColor.black.setFill()
            for (cy, cx) in [(9, 15.5), (15, 8.5)] as [(CGFloat, CGFloat)] {
                let line = UIBezierPath()
                line.move(to: CGPoint(x: 4.5, y: cy))
                line.addLine(to: CGPoint(x: 19.5, y: cy))
                line.lineWidth = 1.6
                line.lineCapStyle = .round
                line.stroke()
                UIBezierPath(ovalIn: CGRect(
                    x: cx - 2.6, y: cy - 2.6,
                    width: 5.2, height: 5.2)).fill()
            }
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    private func build() {
        let items: [(String, String, String)] = [
            ("folder", "本地", "local"),
            ("book", "日记", "diary"),
            ("magnifyingglass", "搜索", "search"),
            ("slider.horizontal.3", "设置", "settings"),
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
        let layout = makeButton(icon: Self.layoutIcons[0],
                                title: "视图", action: "layout-cycle")
        // 通用 handler 发 layout-cycle，宿主算下一形态。
        layout.addAction(UIAction { [weak self] _ in
            let cur = StoreFunctionCard.homeMode
            let next = (cur + 1) % 4
            Breadcrumbs.log("store.funccard tap=layout\(next)")
            StoreFunctionCard.handler?("layout\(next)")
            self?.refreshLayoutSelection()
        }, for: .touchUpInside)
        layoutButton = layout
        addSubview(layout)
        refreshLayoutSelection()
    }

    /// 手动帧布局 4 列×2 行（v1.10 修图标挤兑：Miller
    /// 截图卡面被墙几何拉成竖长条，旧版钮宽高各随卡面
    /// 拉伸，八钮变长胶囊挤在一起）。新口径：钮恒为正
    /// 方形，边长取格子短边并封顶 64，整组网格在卡面
    /// 内居中——卡面任意比例（竖长/横宽）钮不变形、
    /// 图标居中、热区不小于格子短边。
    override func layoutSubviews() {
        super.layoutSubviews()
        let pad: CGFloat = 8, gap: CGFloat = 6
        let cols = 4, rows = 2
        let cellW = max((bounds.width - pad * 2
                         - gap * CGFloat(cols - 1)) / CGFloat(cols), 1)
        let cellH = max((bounds.height - pad * 2
                         - gap * CGFloat(rows - 1)) / CGFloat(rows), 1)
        let side = min(min(cellW, cellH), 64)
        let gridW = side * CGFloat(cols) + gap * CGFloat(cols - 1)
        let gridH = side * CGFloat(rows) + gap * CGFloat(rows - 1)
        let originX = (bounds.width - gridW) / 2
        let originY = (bounds.height - gridH) / 2
        let all = buttons.map(\.button)
            + (layoutButton.map { [$0] } ?? [])
        for (i, b) in all.enumerated() {
            let col = CGFloat(i % cols), row = CGFloat(i / cols)
            b.frame = CGRect(x: originX + col * (side + gap),
                             y: originY + row * (side + gap),
                             width: side, height: side)
            b.layer.cornerRadius = min(14, side * 0.28)
        }
    }

    /// 首页形态独立于歌单内的布局选择。
    func refreshLayoutSelection() {
        let mode = StoreFunctionCard.homeMode
        var cfg = UIButton.Configuration.plain()
        cfg.image = UIImage(systemName: Self.layoutIcons[mode],
            withConfiguration: UIImage.SymbolConfiguration(
                pointSize: 20, weight: .medium))
        cfg.baseForegroundColor = UIColor(red: 0.24, green: 0.22,
                                          blue: 0.34, alpha: 1)
        layoutButton?.configuration = cfg
        layoutButton?.accessibilityLabel = "视图：" + Self.layoutNames[mode]
    }
}
#endif
