#if STORE_EDITION
import UIKit

/// 商店版设置页（v1.4，样板 v3 结构）：Pro 卡 + 分组行层级。
/// 旧 SettingsViewController 商店版入口统一改道本页（见其
/// viewDidLoad 栅栏），不两套并存。每行真交互、真生效、持久化。
final class StoreSettingsViewController: UIViewController {

    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var proExpanded = false
    private var proDetail: UIStackView?

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = StorePrefs.bool("darkMode", true)
            ? .dark : .unspecified
        view.backgroundColor = UIColor(white: 0.05, alpha: 1)
        EdgeBack101.install(on: self, page: "store-settings") { [weak self] in
            self?.dismiss(animated: true)
        }
        let title = UILabel()
        title.text = "设置"
        title.font = .systemFont(ofSize: 28, weight: .bold)
        title.textColor = .white
        title.translatesAutoresizingMaskIntoConstraints = false
        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)),
            for: .normal)
        close.tintColor = UIColor.white.withAlphaComponent(0.5)
        close.translatesAutoresizingMaskIntoConstraints = false
        close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        view.addSubview(title); view.addSubview(close)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        stack.axis = .vertical; stack.spacing = 22
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            title.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor,
                                       constant: 14),
            close.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            close.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            close.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
            close.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 12),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor,
                                           constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor,
                                            constant: -16),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor,
                                       constant: 4),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor,
                                          constant: -32),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor,
                                         constant: -32),
        ])
        build()
        // 07 弹簧交错流：分组逐个弹入
        for (i, s) in stack.arrangedSubviews.enumerated() {
            s.alpha = 0
            s.transform = CGAffineTransform(translationX: 0, y: 18)
            UIView.animate(withDuration: 0.55, delay: Double(i) * 0.06,
                           usingSpringWithDamping: 0.85, initialSpringVelocity: 0.3) {
                s.alpha = 1; s.transform = .identity
            }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        StoreLog.page("settings", "enter")
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isBeingDismissed { StoreLog.page("settings", "exit") }
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    // MARK: 构建

    private func build() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        stack.addArrangedSubview(proCard())
        stack.addArrangedSubview(group("资料库", count: 6, rows: [
            choiceRow("arrow.up.arrow.down", "排序方式", "墙面专辑与歌单的排列",
                      options: ["最近添加", "名称", "艺人"],
                      get: { StorePrefs.int("sort", 0) },
                      set: { StorePrefs.setInt("sort", $0) }),
            switchRow("square.stack.3d.up", "包含 EP 与单曲", "资料库计数 3",
                      get: { StorePrefs.bool("includeEP", true) },
                      set: { StorePrefs.setBool("includeEP", $0) }),
            switchRow("music.note.list", "显示歌单", "PRO · 计数 1",
                      get: { StorePrefs.bool("showPlaylists", true) },
                      set: { StorePrefs.setBool("showPlaylists", $0) }),
            actionRow("square.and.arrow.down", "本地导入管理",
                      "导入文件或文件夹到本地库") { [weak self] in
                let local = WorkbenchLocalViewController()
                local.modalPresentationStyle = .fullScreen
                self?.present(local, animated: true)
            },
            actionRow("photo.on.rectangle.angled", "封面诊断",
                      StoreCoverDiag.summary) { [weak self] in
                self?.alert("封面诊断", StoreCoverDiag.summary
                    + "\n\n判读：mk=MusicKit 直取、mp=本地媒体库、"
                    + "cat=Catalog 补图、无=三路皆空；下载败多且"
                    + "最近失败为 HTTP 即尺寸段被拒（已自动降档"
                    + "重试）；artwork空多即资料库条目本身无图。")
            },
            actionRow("music.note", "Apple Music",
                      "连接状态：\(Self.amStateText())") { [weak self] in
                self?.alert("Apple Music",
                            "状态：\(Self.amStateText())。资料库专辑与歌单会出现在墙面上。")
            },
        ]))
        stack.addArrangedSubview(group("播放", count: 5, rows: [
            actionRow("speaker.wave.2", "播放方式",
                      "Apple Music 走系统播放，与系统音乐 App 同步") { [weak self] in
                self?.alert("播放方式",
                            "Apple Music 曲目由系统播放器播放，锁屏与控制中心归系统管；本地文件由 Virelai 播放。")
            },
            choiceRow("repeat", "播放顺序", "队列推进方式",
                      options: ["列表循环", "单曲循环", "随机", "不循环"],
                      get: { Self.playModeIndex() },
                      set: { Self.setPlayMode($0) }),
            switchRow("hand.tap", "双击播放", "双击墙面封面直接起播",
                      get: { StorePrefs.bool("doubleTapPlay", true) },
                      set: { StorePrefs.setBool("doubleTapPlay", $0) }),
            choiceRow("circle.dotted", "进度把手",
                      "20 种形态，点按把手切换",
                      options: StorePrefs.knobNames,
                      get: { StorePrefs.knobStyle },
                      set: { StorePrefs.knobStyle = $0 }),
            switchRow("eye.slash", "播放台自动隐藏", "5 秒无操作收成细条",
                      get: { StorePrefs.autoHide },
                      set: { StorePrefs.autoHide = $0 }),
        ]))
        stack.addArrangedSubview(group("特效", count: 8, rows: [
            switchRow("iphone.radiowaves.left.and.right", "震动", "滑槽与唱片触感",
                      get: { StorePrefs.bool("feedback", true) },
                      set: { StorePrefs.setBool("feedback", $0) }),
            switchRow("square.3.layers.3d", "图层", "墙面立体投影",
                      get: { StorePrefs.bool("depth", true) },
                      set: { StorePrefs.setBool("depth", $0) }),
            switchRow("waveform", "样式", "水波纹 / 霓虹",
                      get: { StorePrefs.bool("neon", false) },
                      set: { StorePrefs.setBool("neon", $0) }),
            switchRow("moon.stars", "夜晚", "调暗墙面灯光",
                      get: { !WallLight82.isOn },
                      set: { WallLight82.setOn(!$0, source: "store.settings") }),
            switchRow("sparkles", "歌词特效总开关", "关掉后舞台特效覆层消失",
                      get: { SettingsStore.miniPlayerThemeEffectsEnabled },
                      set: { SettingsStore.miniPlayerThemeEffectsEnabled = $0
                             StorePrefs.setBool("lyricFx", $0)
                             Breadcrumbs.log("store.fx lyric=\($0 ? 1 : 0)") }),
            choiceRow("wand.and.stars", "环境特效", "墙面氛围覆层",
                      options: ["关", "花火", "飘雪", "雾笺"],
                      get: { StorePrefs.int("ambientFx", 0) },
                      set: { StorePrefs.setInt("ambientFx", $0) }),
            switchRow("circle.dotted", "墙面呼吸光晕", "正在播放封面的光晕与 EQ",
                      get: { StorePrefs.bool("wallGlow", true) },
                      set: { StorePrefs.setBool("wallGlow", $0) }),
            // v1.9：在线歌词设备直连可关停（隐私政策口径）。
            switchRow("text.quote", "在线歌词",
                      "无本地歌词时直连 LRCLIB 匹配，关停后只用本地歌词",
                      get: { StorePrefs.bool("lyricOnline", true) },
                      set: { StorePrefs.setBool("lyricOnline", $0)
                             Breadcrumbs.log("store.lyric online=\($0 ? 1 : 0)") }),
        ]))
        stack.addArrangedSubview(group("外观", count: 4, rows: [
            choiceRow("rectangle.3.group", "页面样式", "首页排列",
                      options: ["照片墙", "列表", "拍立得", "海报"],
                      get: { StoreFunctionCard.homeMode },
                      set: { StoreFunctionCard.handler?("layout\($0)") }),
            choiceRow("paintpalette", "主题", "界面主色",
                      options: ["靛蓝夜", "墨黑", "紫雾"],
                      get: { StorePrefs.int("theme", 0) },
                      set: { StorePrefs.setInt("theme", $0) }),
            choiceRow("square.grid.2x2", "墙面密度", "海报墙 / 歌单墙 / 拼贴",
                      options: ["海报墙", "歌单墙", "拼贴"],
                      get: { StorePrefs.int("wallDensity", 0) },
                      set: { StorePrefs.setInt("wallDensity", $0) }),
            switchRow("moon", "深色模式", "设置页与播放台深色外观",
                      get: { StorePrefs.bool("darkMode", true) },
                      set: { [weak self] v in
                          StorePrefs.setBool("darkMode", v)
                          self?.overrideUserInterfaceStyle = v ? .dark : .unspecified
                      }),
        ]))
        stack.addArrangedSubview(group("诊断", count: 1, rows: [
            actionRow("doc.text.magnifyingglass", "桥日志",
                      "全链路面包屑：分类过滤、复制与分享导出") { [weak self] in
                let log = StoreBridgeLogViewController()
                log.modalPresentationStyle = .fullScreen
                self?.present(log, animated: true)
            },
        ]))
        stack.addArrangedSubview(group("关于", count: 4, rows: [
            actionRow("info.circle", "版本", "Virelai 3.7 (1) 商店版") { [weak self] in
                self?.alert("版本", "Virelai 3.7 (1) 商店版")
            },
            // v1.9 合规三页：隐私政策 / 致谢与署名（CC-BY
            // 可见）/ 开源许可证（全文进包）。
            actionRow("hand.raised", "隐私政策",
                      "音乐与日记只留在你的设备上") { [weak self] in
                self?.present(StoreLegalPageViewController(page: .privacy),
                              animated: true)
            },
            actionRow("heart.text.square", "致谢与署名",
                      "圣诞小镇模型与字体署名") { [weak self] in
                self?.present(StoreLegalPageViewController(page: .credits),
                              animated: true)
            },
            actionRow("doc.text", "开源许可证",
                      "字体与开源组件许可证全文") { [weak self] in
                self?.present(StoreLegalPageViewController(page: .licenses),
                              animated: true)
            },
        ]))
        let hint = UILabel()
        hint.text = "点按进度把手切换花朵/星星/满月/雪花 · 右滑或下拉关闭设置"
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = UIColor.white.withAlphaComponent(0.4)
        hint.textAlignment = .center
        stack.addArrangedSubview(hint)
    }

    private static func amStateText() -> String {
        switch AppleMusicService.shared.state {
        case .ready(_): return "已连接"
        case .loading: return "读取中"
        case .notDetermined: return "未授权"
        case .denied, .restricted: return "未开启"
        case .noSubscription: return "无订阅"
        case .emptyLibrary: return "资料库为空"
        case .failed(_): return "读取失败"
        }
    }
    private static func playModeIndex() -> Int {
        switch QueueManager.shared.playMode {
        case .loopAll: return 0
        case .repeatOne: return 1
        case .shuffle: return 2
        case .off: return 3
        }
    }
    private static func setPlayMode(_ i: Int) {
        QueueManager.shared.playMode =
            [.loopAll, .repeatOne, .shuffle, .off][min(max(i, 0), 3)]
        StorePrefs.setInt("playMode", i)
    }

    private func alert(_ t: String, _ m: String) {
        let a = UIAlertController(title: t, message: m, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "好", style: .default))
        present(a, animated: true)
    }

    // MARK: Pro 卡（¥28 占位待定）

    private func proCard() -> UIView {
        let card = UIView()
        card.layer.cornerRadius = 20
        card.clipsToBounds = true
        let grad = CAGradientLayer()
        grad.colors = [UIColor(red: 0.16, green: 0.13, blue: 0.45, alpha: 1).cgColor,
                       UIColor(red: 0.38, green: 0.16, blue: 0.62, alpha: 1).cgColor]
        grad.startPoint = CGPoint(x: 0, y: 0); grad.endPoint = CGPoint(x: 1, y: 1)
        grad.frame = CGRect(x: 0, y: 0, width: 800, height: 400)
        card.layer.addSublayer(grad)
        let title = UILabel()
        title.text = "Virelai Pro"
        title.font = .systemFont(ofSize: 22, weight: .bold)
        title.textColor = .white
        let sub = UILabel()
        sub.text = "歌词舞台特效 · 海报墙 · 日记本 · 圣诞小镇"
        sub.font = .systemFont(ofSize: 13)
        sub.textColor = UIColor.white.withAlphaComponent(0.8)
        sub.numberOfLines = 0
        let price = UILabel()
        price.text = "¥28（占位，待定价）"
        price.font = .systemFont(ofSize: 15, weight: .semibold)
        price.textColor = .white
        let detail = UIStackView()
        detail.axis = .vertical; detail.spacing = 8
        detail.isHidden = !proExpanded
        for line in ["全部歌词舞台特效（含世界景观舞台）",
                     "海报墙与拼贴墙全视图",
                     "音乐日记本（打印与分享卡）",
                     "圣诞小镇与节日贺卡联动"] {
            let l = UILabel()
            l.text = "✓  " + line
            l.font = .systemFont(ofSize: 14)
            l.textColor = UIColor.white.withAlphaComponent(0.9)
            detail.addArrangedSubview(l)
        }
        let restore = UIButton(type: .system)
        restore.setTitle("恢复购买", for: .normal)
        restore.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        restore.setTitleColor(.white, for: .normal)
        restore.backgroundColor = UIColor.white.withAlphaComponent(0.18)
        restore.layer.cornerRadius = 16
        restore.heightAnchor.constraint(equalToConstant: 40).isActive = true
        restore.addTarget(self, action: #selector(restoreTapped), for: .touchUpInside)
        detail.addArrangedSubview(restore)
        proDetail = detail
        let col = UIStackView(arrangedSubviews: [title, sub, price, detail])
        col.axis = .vertical; col.spacing = 6
        col.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(col)
        NSLayoutConstraint.activate([
            col.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            col.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -18),
            col.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            col.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
        ])
        let tap = UITapGestureRecognizer(target: self, action: #selector(proTapped))
        card.addGestureRecognizer(tap)
        card.isUserInteractionEnabled = true
        return card
    }
    @objc private func proTapped() {
        proExpanded.toggle()
        UIView.animate(withDuration: 0.5, delay: 0,
                       usingSpringWithDamping: 0.86, initialSpringVelocity: 0.2) {
            self.proDetail?.isHidden = !self.proExpanded
            self.view.layoutIfNeeded()
        }
    }
    @objc private func restoreTapped() {
        alert("恢复购买", "商店版内购尚未开通（价格待定），开通后可在此恢复。")
    }

    // MARK: 分组与行

    private func group(_ name: String, count: Int, rows: [UIView]) -> UIView {
        let head = UIStackView()
        head.axis = .horizontal
        let l = UILabel()
        l.text = name
        l.font = .systemFont(ofSize: 15, weight: .semibold)
        l.textColor = UIColor.white.withAlphaComponent(0.85)
        let c = UILabel()
        c.text = "\(count)"
        c.font = .systemFont(ofSize: 12, weight: .semibold)
        c.textColor = UIColor.white.withAlphaComponent(0.45)
        head.addArrangedSubview(l)
        head.addArrangedSubview(UIView())
        head.addArrangedSubview(c)
        let card = UIView()
        card.backgroundColor = UIColor.white.withAlphaComponent(0.06)
        card.layer.cornerRadius = 18
        let col = UIStackView()
        col.axis = .vertical
        col.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(col)
        card.clipsToBounds = true
        let bottom = col.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        bottom.priority = .defaultHigh
        NSLayoutConstraint.activate([
            col.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            col.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            col.topAnchor.constraint(equalTo: card.topAnchor),
            bottom,
        ])
        for (i, r) in rows.enumerated() {
            col.addArrangedSubview(r)
            if i < rows.count - 1 {
                let hair = UIView()
                hair.backgroundColor = UIColor.white.withAlphaComponent(0.08)
                hair.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
                let wrap = UIView()
                wrap.addSubview(hair)
                hair.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    hair.leadingAnchor.constraint(equalTo: wrap.leadingAnchor,
                                                  constant: 58),
                    hair.trailingAnchor.constraint(equalTo: wrap.trailingAnchor),
                    hair.topAnchor.constraint(equalTo: wrap.topAnchor),
                    hair.bottomAnchor.constraint(equalTo: wrap.bottomAnchor),
                ])
                col.addArrangedSubview(wrap)
            }
        }
        let outer = UIStackView(arrangedSubviews: [head, card])
        outer.axis = .vertical; outer.spacing = 8
        let fold = UIButton(type: .system)
        fold.setImage(UIImage(systemName: "chevron.down"), for: .normal)
        fold.accessibilityLabel = name
        fold.tintColor = .white
        fold.addAction(UIAction { [weak outer, weak card, weak fold] _ in
            guard let card, let fold else { return }
            let hide = !card.isHidden
            fold.accessibilityValue = hide ? "已收拢" : "已展开"
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.36, delay: 0,
                           usingSpringWithDamping: 0.9, initialSpringVelocity: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                card.isHidden = hide
                fold.transform = hide ? CGAffineTransform(rotationAngle: -.pi/2) : .identity
                outer?.superview?.layoutIfNeeded()
            }
        }, for: .touchUpInside)
        head.addArrangedSubview(fold)
        fold.widthAnchor.constraint(equalToConstant:44).isActive = true
        fold.heightAnchor.constraint(equalToConstant:44).isActive = true
        return outer
    }

    private func rowBase(_ icon: String, _ title: String,
                         _ sub: String) -> (UIView, UIStackView) {
        let row = UIView()
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 60).isActive = true
        let iv = UIImageView(image: UIImage(systemName: icon,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 17)))
        iv.tintColor = .systemPurple
        iv.contentMode = .center
        iv.translatesAutoresizingMaskIntoConstraints = false
        iv.widthAnchor.constraint(equalToConstant: 30).isActive = true
        let t = UILabel()
        t.text = title
        t.font = .systemFont(ofSize: 16)
        t.textColor = .white
        let s = UILabel()
        s.text = sub
        s.font = .systemFont(ofSize: 12.5)
        s.textColor = UIColor.white.withAlphaComponent(0.5)
        s.numberOfLines = 2
        let texts = UIStackView(arrangedSubviews: [t, s])
        texts.axis = .vertical; texts.spacing = 2
        let h = UIStackView(arrangedSubviews: [iv, texts])
        h.axis = .horizontal; h.spacing = 12; h.alignment = .center
        h.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(h)
        NSLayoutConstraint.activate([
            h.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            h.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            h.topAnchor.constraint(equalTo: row.topAnchor, constant: 8),
            h.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -8),
        ])
        return (row, h)
    }

    private func switchRow(_ icon: String, _ title: String, _ sub: String,
                           get: @escaping () -> Bool,
                           set: @escaping (Bool) -> Void) -> UIView {
        let (row, h) = rowBase(icon, title, sub)
        let sw = StoreGlassSwitch(get(), title: title)
        sw.addAction(UIAction { [weak sw] _ in
            if let sw { set(sw.isOn) }
        }, for: .valueChanged)
        h.addArrangedSubview(sw)
        return row
    }

    private func choiceRow(_ icon: String, _ title: String, _ sub: String,
                           options: [String],
                           get: @escaping () -> Int,
                           set: @escaping (Int) -> Void) -> UIView {
        let (row, h) = rowBase(icon, title, sub)
        let value = UILabel()
        value.text = options[min(max(get(), 0), options.count - 1)]
        value.font = .systemFont(ofSize: 14)
        value.textColor = UIColor.white.withAlphaComponent(0.6)
        let chev = UIImageView(image: UIImage(systemName: "chevron.up.chevron.down",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 11)))
        chev.tintColor = UIColor.white.withAlphaComponent(0.4)
        h.addArrangedSubview(value)
        h.addArrangedSubview(chev)
        let menu = UIMenu(children: options.enumerated().map { i, name in
            UIAction(title: name, state: i == get() ? .on : .off) { _ in
                set(i); value.text = name
            }
        })
        let btn = UIButton(type: .system)
        btn.menu = menu
        btn.showsMenuAsPrimaryAction = true
        btn.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(btn)
        NSLayoutConstraint.activate([
            btn.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            btn.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            btn.topAnchor.constraint(equalTo: row.topAnchor),
            btn.bottomAnchor.constraint(equalTo: row.bottomAnchor),
        ])
        return row
    }

    private func actionRow(_ icon: String, _ title: String, _ sub: String,
                           action: @escaping () -> Void) -> UIView {
        let (row, h) = rowBase(icon, title, sub)
        let chev = UIImageView(image: UIImage(systemName: "chevron.right",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 12)))
        chev.tintColor = UIColor.white.withAlphaComponent(0.4)
        h.addArrangedSubview(chev)
        let btn = UIButton(type: .system)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.addAction(UIAction { _ in action() }, for: .touchUpInside)
        row.addSubview(btn)
        NSLayoutConstraint.activate([
            btn.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            btn.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            btn.topAnchor.constraint(equalTo: row.topAnchor),
            btn.bottomAnchor.constraint(equalTo: row.bottomAnchor),
        ])
        return row
    }
}
#endif
