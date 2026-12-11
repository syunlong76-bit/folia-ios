#if STORE_EDITION
import UIKit
import AVFoundation
import AVKit
import Combine
import QuartzCore

/// 商店版播放台偏好（概念四款）：样式 + 自动隐藏，UserDefaults
/// 持久化，变更广播供墙面/舞台两台与设置页同步。存量 v4 值
/// 0...2 直接落概念 01...03。
enum StorePrefs {
    static let changed = Notification.Name("StorePrefsChanged14")
    private static func post() {
        NotificationCenter.default.post(name: changed, object: nil)
    }
    static var deckStyle: Int {
        get { min(max(UserDefaults.standard.integer(
            forKey: "store.deckStyle"), 0), 3) }
        set { let v = min(max(newValue, 0), 3)
              UserDefaults.standard.set(v, forKey: "store.deckStyle")
              Breadcrumbs.log("store.deck style=\(v) \(styleNames[v])")
              post() }
    }
    static var autoHide: Bool {
        get { UserDefaults.standard.object(forKey: "store.deckAutoHide") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "store.deckAutoHide"); post() }
    }
    static func bool(_ key: String, _ def: Bool) -> Bool {
        UserDefaults.standard.object(forKey: "store." + key) as? Bool ?? def
    }
    static func setBool(_ key: String, _ v: Bool) {
        UserDefaults.standard.set(v, forKey: "store." + key); post()
    }
    static func int(_ key: String, _ def: Int) -> Int {
        UserDefaults.standard.object(forKey: "store." + key) as? Int ?? def
    }
    static func setInt(_ key: String, _ v: Int) {
        UserDefaults.standard.set(v, forKey: "store." + key); post()
    }
    /// v1.6 进度把手形态：0 自动（随播放台）/1 花朵/2 星光/
    /// 3 雪/4 圆点。自动对应：01 黑胶玻璃→花朵、02 深色
    /// 频谱→星光、03 流体蓝玻璃→雪、04 轨道圆封面→星光。
    /// 皮肤复用 Virelai 原有 MiniPlayerThemeLayer.knobSkinView
    /// （花海雏菊/星空金星点/雪景雪花，程序绘制同源）。
    static var knobStyle: Int {
        get { min(max(int("knobStyle", 0), 0), 4) }
        set { setInt("knobStyle", min(max(newValue, 0), 4)) }
    }
    static func knobTheme(deckStyle: Int) -> MiniPlayerTheme? {
        switch knobStyle {
        case 1: return .meadow
        case 2: return .star
        case 3: return .snow
        case 4: return nil
        default:
            return [.meadow, .star, .snow, .star][min(max(deckStyle, 0), 3)]
        }
    }
    static let knobNames = ["自动（随播放台）", "花朵", "星光", "雪", "圆点"]
    static let styleNames = ["黑胶玻璃", "深色频谱", "流体蓝玻璃", "轨道圆封面"]
    static let styleDescs = ["黑胶盘面旋转，唱臂落针",
                             "层叠封面，细柱频谱律动",
                             "蓝紫丝带环绕玻璃面板",
                             "圆封面双轨道，小球环绕"]
}

/// 概念四款播放台（Miller 2026-12-11 17:46 拍板：之前的下掉，
/// 换概念图四款一模一样，长按切换；17:57 令白天黑夜开关删掉、
/// 做进包看正式效果）。蓝本 dock-concepts.html 样板数值：
/// 台高 192、宽 min(屏宽-32, 366)（横屏 560），左封面区
/// 152/126/116/132、右信息区歌名 18/700、歌手 13、进度
/// 2.5 轨道发光游标、控制键 32、播放键 46。02/03 标志位
/// 按 Miller 令留空（歌词入口放 02/04 右上小图标、AirPlay
/// 放 01/03 右上，均为真功能非标志）。
///
/// 收起态：134×5 细条与 Home Indicator 同尺寸带进度填充，
/// 点按展开；展开点非控件区/下滑/5 秒无操作收回（设置可关）。
/// 长按任意形态弹四款选择 sheet。点封面 3D 翻转看专辑信息。
/// 动画（盘面/频谱/丝带/轨道）只在展开态由一条
/// CADisplayLink 驱动，收起即停，守内存与帧率硬线。
final class StorePlayerDeckView: UIView, UIGestureRecognizerDelegate {

    var onLyricsTapped: (() -> Void)?

    private enum Form { case thin, expanded }
    private var form: Form = .thin
    private var style: Int { StorePrefs.deckStyle }
    private var landscape = false

    private let blur = UIVisualEffectView(
        effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let bgGradient = CAGradientLayer()
    private let sheen = CAGradientLayer()
    private let content = UIView()
    private var widthC: NSLayoutConstraint!
    private var heightC: NSLayoutConstraint!
    private var cancellables = Set<AnyCancellable>()
    private var idleWork: DispatchWorkItem?
    private var tick: Timer?
    private var displayLink: CADisplayLink?
    private var energy: CGFloat = 1
    private var orbitAngle: CGFloat = 0
    private var lastFrameTime: CFTimeInterval = 0

    // 重建后回填的活控件
    private var flipCover: StoreFlipCoverView?
    private var titleLabel: UILabel?
    private var artistLabel: UILabel?
    private var playButton: UIButton?
    private var likeButton: UIButton?
    private var shuffleButton: UIButton?
    private var repeatButton: UIButton?
    private var progress: StoreProgressView?
    private var spectrum: StoreSpectrumView?
    private var discGrooves: StoreVinylGrooveView?
    private var tonearm: UIView?
    private var ribbonLayers: [CAShapeLayer] = []
    private var spheres: [UIView] = []
    private var orbitZone: UIView?
    private var thinFillWidth: NSLayoutConstraint?
    private var thinKnob: UIView?
    private var thinKnobCenterX: NSLayoutConstraint?
    private var lastTrackId: String?
    private var coverFlipped = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.45
        layer.shadowRadius = 24
        layer.shadowOffset = CGSize(width: 0, height: 10)

        blur.translatesAutoresizingMaskIntoConstraints = false
        blur.clipsToBounds = true
        addSubview(blur)
        bgGradient.startPoint = CGPoint(x: 0, y: 0)
        bgGradient.endPoint = CGPoint(x: 1, y: 1)
        blur.contentView.layer.addSublayer(bgGradient)
        sheen.startPoint = CGPoint(x: 0, y: 0)
        sheen.endPoint = CGPoint(x: 0, y: 1)
        sheen.colors = [UIColor.white.withAlphaComponent(0.28).cgColor,
                        UIColor.clear.cgColor,
                        UIColor.black.withAlphaComponent(0.10).cgColor]
        sheen.locations = [0, 0.35, 1]
        blur.contentView.layer.addSublayer(sheen)
        content.translatesAutoresizingMaskIntoConstraints = false
        blur.contentView.addSubview(content)
        NSLayoutConstraint.activate([
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            blur.topAnchor.constraint(equalTo: topAnchor),
            blur.bottomAnchor.constraint(equalTo: bottomAnchor),
            content.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor),
            content.topAnchor.constraint(equalTo: blur.contentView.topAnchor),
            content.bottomAnchor.constraint(equalTo: blur.contentView.bottomAnchor),
        ])
        widthC = widthAnchor.constraint(equalToConstant: 134)
        heightC = heightAnchor.constraint(equalToConstant: 24)
        NSLayoutConstraint.activate([widthC, heightC])

        let tap = UITapGestureRecognizer(target: self, action: #selector(deckTapped(_:)))
        tap.delegate = self
        addGestureRecognizer(tap)
        let long = UILongPressGestureRecognizer(target: self,
                                                action: #selector(deckLongPressed(_:)))
        long.minimumPressDuration = 0.45
        long.delegate = self
        addGestureRecognizer(long)
        let swipe = UISwipeGestureRecognizer(target: self,
                                             action: #selector(deckSwipedDown))
        swipe.direction = .down
        addGestureRecognizer(swipe)

        let engine = PlaybackEngine.shared
        engine.$currentTrack.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh(trackChanged: true) }
            .store(in: &cancellables)
        engine.$isPlaying.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh(trackChanged: false) }
            .store(in: &cancellables)
        engine.$currentArtwork.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh(trackChanged: false) }
            .store(in: &cancellables)
        NotificationCenter.default.addObserver(
            self, selector: #selector(prefsChanged),
            name: StorePrefs.changed, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(likesChanged),
            name: .foliaLikesChanged91, object: nil)

        rebuild(animated: false)
        refresh(trackChanged: true)
        tick = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) {
            [weak self] _ in self?.tickProgress()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    deinit {
        tick?.invalidate(); idleWork?.cancel(); displayLink?.invalidate()
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            displayLink?.invalidate()
            displayLink = nil
        } else {
            updateDisplayLink()
        }
    }

    // MARK: 形态与形变

    private func targetSize() -> (CGFloat, CGFloat) {
        let hostW = superview?.bounds.width ?? 390
        if form == .thin { return (134, 24) }
        let wide = landscape ? min(max(hostW - 32, 280), 560)
                             : min(max(hostW - 32, 280), 366)
        return (wide, 192)
    }

    private func applyForm(animated: Bool = true) {
        let (w, h) = targetSize()
        widthC.constant = w
        heightC.constant = h
        rebuild(animated: animated)
        let work = { self.superview?.layoutIfNeeded(); self.layoutIfNeeded() }
        if animated {
            UIView.animate(withDuration: 0.55, delay: 0,
                           usingSpringWithDamping: 0.82,
                           initialSpringVelocity: 0.2,
                           options: [.allowUserInteraction, .beginFromCurrentState],
                           animations: work)
        } else { work() }
        scheduleIdle()
        updateDisplayLink()
    }

    func setExpanded(_ expanded: Bool) {
        form = expanded ? .expanded : .thin
        isHidden = false
        alpha = 1
        superview?.bringSubviewToFront(self)
        Breadcrumbs.log("store.deck.show expanded=\(expanded) style=\(style)")
        applyForm()
    }

    private func scheduleIdle() {
        idleWork?.cancel()
        guard StorePrefs.autoHide, form == .expanded else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.form == .expanded else { return }
            self.form = .thin
            self.applyForm()
        }
        idleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    private func poke() { scheduleIdle() }
    @objc private func prefsChanged() { applyForm() }
    @objc private func likesChanged() { refresh(trackChanged: false) }

    private func updateDisplayLink() {
        let need = form == .expanded && !isHidden
        if need, displayLink == nil {
            let link = CADisplayLink(target: self,
                                     selector: #selector(frameTick(_:)))
            link.preferredFramesPerSecond = 60
            link.add(to: .main, forMode: .common)
            displayLink = link
            lastFrameTime = 0
        } else if !need {
            displayLink?.invalidate()
            displayLink = nil
        }
    }

    @objc private func frameTick(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = lastFrameTime == 0 ? 0.016 : min(now - lastFrameTime, 0.05)
        lastFrameTime = now
        let playing = PlaybackEngine.shared.isPlaying
        energy += ((playing ? 1 : 0) - energy) * 0.045
        orbitAngle += CGFloat(dt) * 0.55 * (0.25 + energy * 0.75)
        if style == 1 {
            spectrum?.advance(time: now, energy: energy)
        } else if style == 2 {
            let sway = sin(now * 0.9) * 7 * (0.3 + energy * 0.7)
            if ribbonLayers.count == 2 {
                ribbonLayers[0].transform = CATransform3DMakeTranslation(
                    CGFloat(sway), 0, 0)
                ribbonLayers[1].transform = CATransform3DMakeTranslation(
                    CGFloat(-sway * 0.7),
                    CGFloat(cos(now * 0.76) * 5 * (0.3 + energy * 0.7)), 0)
            }
        } else if style == 3 {
            layoutSpheres()
        }
    }

    private func layoutSpheres() {
        guard let zone = orbitZone, spheres.count == 3 else { return }
        let cx = zone.bounds.width / 2
        let cy = zone.bounds.height / 2
        for (i, s) in spheres.enumerated() {
            let dir: CGFloat = i == 1 ? -1 : 1
            let ph = orbitAngle * dir + CGFloat(i) * 2.2
            let rx = 84 - CGFloat(i) * 7
            let ry = (i == 1 ? 43 : 31) - CGFloat(i) * 2
            let tilt = (i == 1 ? 14 : -16) * CGFloat.pi / 180
            let ex = cos(ph) * rx
            let ey = sin(ph) * ry
            let x = cx + ex * cos(tilt) - ey * sin(tilt)
            let y = cy + ex * sin(tilt) + ey * cos(tilt)
            let depth = (sin(ph) + 1) / 2
            let scale = 0.72 + depth * 0.42
            s.center = CGPoint(x: x, y: y)
            s.transform = CGAffineTransform(scaleX: scale, y: scale)
            s.alpha = 0.55 + depth * 0.45
            s.layer.zPosition = depth > 0.5 ? 4 : 1
        }
    }

    // MARK: 手势

    func gestureRecognizer(_ g: UIGestureRecognizer,
                           shouldReceive touch: UITouch) -> Bool {
        var v: UIView? = touch.view
        while let cur = v, cur !== self {
            if cur is UIControl || cur is StoreProgressView
                || cur is AVRoutePickerView { return false }
            v = cur.superview
        }
        return true
    }

    @objc private func deckTapped(_ g: UITapGestureRecognizer) {
        form = form == .thin ? .expanded : .thin
        applyForm()
    }

    @objc private func deckSwipedDown() {
        guard form == .expanded else { return }
        form = .thin
        applyForm()
    }

    @objc private func deckLongPressed(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began else { return }
        poke()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let picker = StoreDeckPickerViewController(current: style) { [weak self] picked in
            StorePrefs.deckStyle = picked
            self?.form = .expanded
            self?.applyForm()
        }
        picker.modalPresentationStyle = .pageSheet
        if let sheet = picker.sheetPresentationController {
            sheet.detents = [.medium()]
            sheet.prefersGrabberVisible = true
        }
        hostViewController()?.present(picker, animated: true)
    }

    private func hostViewController() -> UIViewController? {
        var r: UIResponder? = self
        while let cur = r {
            if let vc = cur as? UIViewController { return vc }
            r = cur.next
        }
        return nil
    }

    // MARK: 内容重建（概念四款，样板数值）

    private func rebuild(animated: Bool) {
        content.subviews.forEach { $0.removeFromSuperview() }
        ribbonLayers.forEach { $0.removeFromSuperlayer() }
        flipCover = nil; titleLabel = nil; artistLabel = nil
        playButton = nil; likeButton = nil; shuffleButton = nil
        repeatButton = nil; progress = nil; spectrum = nil
        discGrooves = nil; tonearm = nil; ribbonLayers = []
        spheres = []; orbitZone = nil; thinFillWidth = nil
        thinKnob = nil; thinKnobCenterX = nil
        coverFlipped = false
        // v1.10.1 修：content 在 blur.contentView 内，收起态隐藏
        // blur 会把细条一并藏掉（真机无播放条根因）。恒显示，
        // 收起态圆角收小成胶囊细条。
        blur.isHidden = false
        if form == .thin {
            // v1.10.2 修：细条只露轨道/把手，展开态玻璃渐变/
            // 边框/遮罩不得填充细条（真机怪异深色胶囊根因）。
            blur.effect = nil
            blur.layer.cornerRadius = 12
            blur.layer.mask = nil
            blur.layer.borderWidth = 0
            bgGradient.isHidden = true
            sheen.isHidden = true
        }
        layer.shadowOpacity = form == .thin ? 0 : 0.45
        if form == .thin {
            buildThin()
        } else {
            buildExpanded()
        }
        refresh(trackChanged: false)
        if animated {
            content.alpha = 0.35
            content.transform = CGAffineTransform(scaleX: 0.985, y: 0.985)
            UIView.animate(withDuration: 0.45, delay: 0,
                           usingSpringWithDamping: 0.9, initialSpringVelocity: 0.2,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.content.alpha = 1
                self.content.transform = .identity
            }
        }
    }

    /// v1.6 收起态改 Virelai 海报页式底部细进度条（Miller
    /// 图二）：细轨 134×3 灰底＋白色进度填充＋14pt 把手
    /// （花朵/星光/雪皮肤复用 MiniPlayerThemeLayer 原有
    /// knobSkinView，圆点为白圆发光），点按展开四款不变。
    private func buildThin() {
        let track = UIView()
        track.backgroundColor = UIColor.white.withAlphaComponent(0.32)
        track.layer.cornerRadius = 1.5
        track.layer.shadowColor = UIColor.black.cgColor
        track.layer.shadowOpacity = 0.35
        track.layer.shadowRadius = 5
        track.layer.shadowOffset = CGSize(width: 0, height: 2)
        track.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(track)
        let fill = UIView()
        fill.backgroundColor = .white
        fill.layer.cornerRadius = 1.5
        fill.translatesAutoresizingMaskIntoConstraints = false
        track.addSubview(fill)
        thinFillWidth = fill.widthAnchor.constraint(equalToConstant: 0)
        // 把手：白圆底＋皮肤图居中（皮肤 16pt 微溢出，与
        // Virelai 台面 knob 同口径）；圆点形态只有白圆发光。
        let knob = UIView()
        knob.backgroundColor = .white
        knob.layer.cornerRadius = 7
        knob.layer.shadowColor = UIColor.white.cgColor
        knob.layer.shadowOpacity = 0.9
        knob.layer.shadowRadius = 4
        knob.layer.shadowOffset = .zero
        knob.isUserInteractionEnabled = false
        knob.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(knob)
        if let theme = StorePrefs.knobTheme(deckStyle: style),
           let skin = MiniPlayerThemeLayer.knobSkinView(for: theme) {
            knob.backgroundColor = .clear
            knob.layer.shadowOpacity = 0
            skin.translatesAutoresizingMaskIntoConstraints = false
            knob.addSubview(skin)
            NSLayoutConstraint.activate([
                skin.centerXAnchor.constraint(equalTo: knob.centerXAnchor),
                skin.centerYAnchor.constraint(equalTo: knob.centerYAnchor),
                skin.widthAnchor.constraint(equalToConstant: 18),
                skin.heightAnchor.constraint(equalToConstant: 18),
            ])
        }
        thinKnob = knob
        thinKnobCenterX = knob.centerXAnchor.constraint(
            equalTo: track.leadingAnchor, constant: 0)
        NSLayoutConstraint.activate([
            track.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            track.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            track.widthAnchor.constraint(equalToConstant: 134),
            track.heightAnchor.constraint(equalToConstant: 3),
            fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            fill.topAnchor.constraint(equalTo: track.topAnchor),
            fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),
            thinFillWidth!,
            knob.widthAnchor.constraint(equalToConstant: 14),
            knob.heightAnchor.constraint(equalToConstant: 14),
            knob.centerYAnchor.constraint(equalTo: track.centerYAnchor),
            thinKnobCenterX!,
        ])
    }

    private func label(_ size: CGFloat, _ weight: UIFont.Weight,
                       _ alpha: CGFloat = 1) -> UILabel {
        let l = UILabel()
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = UIColor.white.withAlphaComponent(alpha)
        l.lineBreakMode = .byTruncatingTail
        if style == 0 || style == 2 {
            l.layer.shadowColor = UIColor(red: 0.2, green: 0.27,
                                          blue: 0.63, alpha: 0.45).cgColor
            l.layer.shadowOpacity = 1
            l.layer.shadowRadius = 5
            l.layer.shadowOffset = CGSize(width: 0, height: 1)
        }
        return l
    }

    private func iconButton(_ name: String, _ size: CGFloat,
                            action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setImage(UIImage(systemName: name,
                           withConfiguration: UIImage.SymbolConfiguration(
                            pointSize: size, weight: .regular)),
                   for: .normal)
        b.tintColor = .white
        b.addTarget(self, action: action, for: .touchUpInside)
        b.addTarget(self, action: #selector(pressDown(_:)), for: .touchDown)
        b.addTarget(self, action: #selector(pressUp(_:)),
                    for: [.touchUpInside, .touchUpOutside, .touchCancel])
        return b
    }

    @objc private func pressDown(_ b: UIButton) {
        UIView.animate(withDuration: 0.16) {
            b.transform = CGAffineTransform(scaleX: 0.9, y: 0.9) }
    }
    @objc private func pressUp(_ b: UIButton) {
        UIView.animate(withDuration: 0.4, delay: 0,
                       usingSpringWithDamping: 0.55, initialSpringVelocity: 0.6) {
            b.transform = .identity }
        poke()
    }

    /// 每款玻璃底色（样板渐变）与圆角、模糊材质明暗。
    private func applyGlass() {
        bgGradient.isHidden = false
        sheen.isHidden = false
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> CGColor {
            UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a).cgColor
        }
        switch style {
        case 0:
            blur.effect = UIBlurEffect(style: .systemUltraThinMaterialLight)
            bgGradient.colors = [c(255, 255, 255, 0.5), c(190, 205, 250, 0.38),
                                 c(110, 140, 235, 0.5)]
            blur.layer.cornerRadius = 38
            blur.layer.maskedCorners = [.layerMinXMinYCorner,
                                        .layerMinXMaxYCorner,
                                        .layerMaxXMinYCorner,
                                        .layerMaxXMaxYCorner]
            layer.shadowColor = UIColor(red: 70 / 255, green: 110 / 255,
                                        blue: 1, alpha: 1).cgColor
        case 1:
            blur.effect = UIBlurEffect(style: .systemUltraThinMaterialDark)
            bgGradient.colors = [c(44, 52, 86, 0.55), c(10, 13, 28, 0.72),
                                 c(16, 20, 42, 0.66)]
            blur.layer.cornerRadius = 36
            layer.shadowColor = UIColor.black.cgColor
        case 2:
            blur.effect = UIBlurEffect(style: .systemUltraThinMaterialLight)
            bgGradient.colors = [c(255, 255, 255, 0.42), c(170, 200, 250, 0.34),
                                 c(110, 155, 240, 0.44)]
            blur.layer.cornerRadius = 24
            layer.shadowColor = UIColor(red: 60 / 255, green: 95 / 255,
                                        blue: 200 / 255, alpha: 1).cgColor
        default:
            blur.effect = UIBlurEffect(style: .systemUltraThinMaterialDark)
            bgGradient.colors = [c(74, 70, 120, 0.55), c(28, 26, 58, 0.66),
                                 c(40, 36, 82, 0.6)]
            blur.layer.cornerRadius = 64
            layer.shadowColor = UIColor(red: 20 / 255, green: 16 / 255,
                                        blue: 60 / 255, alpha: 1).cgColor
        }
        blur.layer.borderWidth = 0.5
        blur.layer.borderColor = UIColor.white.withAlphaComponent(0.35).cgColor
    }

    private func buildExpanded() {
        applyGlass()
        let title = label(18, .bold)
        let artist = label(13, .regular, 0.78)
        titleLabel = title; artistLabel = artist
        content.addSubview(title)
        content.addSubview(artist)

        let prog = StoreProgressView()
        prog.onSeek = { [weak self] fraction in
            self?.poke()
            let e = PlaybackEngine.shared
            if e.duration > 0 { e.seek(to: fraction * e.duration) }
        }
        prog.onScrubbing = { [weak self] scrubbing in
            if scrubbing { self?.idleWork?.cancel() } else { self?.poke() }
        }
        progress = prog
        content.addSubview(prog)

        // 控制行按款（样板）：01 随机/上/播/下/循环，02 随机/上/
        // 播/下/队列，03 随机/上/播/下/AirPlay，04 上/播/下/喜欢。
        let prev = iconButton("backward.fill", 19, action: #selector(prevTapped))
        let play = iconButton("play.fill", 20, action: #selector(playTapped))
        let next = iconButton("forward.fill", 19, action: #selector(nextTapped))
        playButton = play
        play.layer.cornerRadius = 23
        switch style {
        case 0:
            play.backgroundColor = .white
            play.tintColor = UIColor(red: 42 / 255, green: 51 / 255,
                                     blue: 88 / 255, alpha: 1)
            play.layer.shadowColor = UIColor(red: 40 / 255, green: 60 / 255,
                                             blue: 160 / 255, alpha: 1).cgColor
            play.layer.shadowOpacity = 0.45
            play.layer.shadowRadius = 12
            play.layer.shadowOffset = CGSize(width: 0, height: 5)
        case 2:
            play.backgroundColor = UIColor.white.withAlphaComponent(0.92)
            play.tintColor = UIColor(red: 43 / 255, green: 74 / 255,
                                     blue: 158 / 255, alpha: 1)
            play.layer.shadowColor = UIColor(red: 50 / 255, green: 85 / 255,
                                             blue: 190 / 255, alpha: 1).cgColor
            play.layer.shadowOpacity = 0.45
            play.layer.shadowRadius = 12
            play.layer.shadowOffset = CGSize(width: 0, height: 5)
        default:
            play.backgroundColor = UIColor.white.withAlphaComponent(0.05)
            play.layer.borderWidth = 1.6
            play.layer.borderColor = UIColor.white.withAlphaComponent(0.92).cgColor
            play.layer.shadowColor = UIColor(red: 175 / 255, green: 180 / 255,
                                             blue: 1, alpha: 1).cgColor
            play.layer.shadowOpacity = 0.55
            play.layer.shadowRadius = 9
            play.layer.shadowOffset = .zero
        }
        var controls: [UIView] = []
        if style != 3 {
            let shuffle = iconButton("shuffle", 17,
                                     action: #selector(shuffleTapped))
            shuffle.alpha = 0.75
            shuffleButton = shuffle
            controls.append(shuffle)
        }
        controls += [prev, play, next]
        switch style {
        case 0:
            let rep = iconButton("repeat", 17, action: #selector(repeatTapped))
            rep.alpha = 0.75
            repeatButton = rep
            controls.append(rep)
        case 1:
            let queue = iconButton("list.bullet", 18,
                                   action: #selector(queueTapped))
            queue.alpha = 0.75
            controls.append(queue)
        case 2:
            controls.append(makeAirPlay())
        default:
            let like = iconButton("heart", 18, action: #selector(likeTapped))
            like.alpha = 0.9
            likeButton = like
            controls.append(like)
        }
        let ctrl = UIStackView(arrangedSubviews: controls)
        ctrl.axis = .horizontal
        ctrl.distribution = .equalSpacing
        ctrl.alignment = .center
        ctrl.tag = 7701
        content.addSubview(ctrl)
        for b in controls {
            let side: CGFloat = b === play ? 46 : 32
            b.widthAnchor.constraint(equalToConstant: side).isActive = true
            b.heightAnchor.constraint(equalToConstant: b === play ? 46 : 36).isActive = true
        }

        // 右上真功能小图标：01/03 AirPlay，02/04 歌词入口。
        if style == 0 {
            let air = makeAirPlay()
            air.tag = 7702
            content.addSubview(air)
        } else if style == 1 || style == 3 {
            let lyric = iconButton("text.quote", 17,
                                   action: #selector(lyricTapped))
            lyric.alpha = 0.92
            lyric.tag = 7702
            content.addSubview(lyric)
        }

        buildZone()
        setNeedsLayout()
    }

    private func makeAirPlay() -> AVRoutePickerView {
        let air = AVRoutePickerView()
        air.tintColor = .white
        air.activeTintColor = .white
        return air
    }

    private func makeFlipCover(radius: CGFloat) -> StoreFlipCoverView {
        let flip = StoreFlipCoverView(radius: radius)
        flip.addTarget(self, action: #selector(coverTapped),
                       for: .touchUpInside)
        flipCover = flip
        return flip
    }

    @objc private func coverTapped() {
        poke()
        coverFlipped.toggle()
        flipCover?.setFlipped(coverFlipped)
    }

    /// 左封面区按款构建（frame 在 layoutSubviews 落位）。
    private func buildZone() {
        switch style {
        case 0:
            let zone = UIView()
            zone.tag = 7700
            content.addSubview(zone)
            let grooves = StoreVinylGrooveView()
            discGrooves = grooves
            zone.addSubview(grooves)
            let flip = makeFlipCover(radius: 33)
            zone.addSubview(flip)
            let arm = StoreTonearmView()
            tonearm = arm
            zone.addSubview(arm)
        case 1:
            let zone = UIView()
            zone.tag = 7700
            content.addSubview(zone)
            for i in 0..<2 {
                let card = UIView()
                card.backgroundColor = UIColor(red: 35 / 255, green: 44 / 255,
                                               blue: 82 / 255, alpha: 0.9)
                card.layer.cornerRadius = 18
                card.layer.borderWidth = 0.5
                card.layer.borderColor = UIColor.white
                    .withAlphaComponent(0.16).cgColor
                card.layer.shadowColor = UIColor.black.cgColor
                card.layer.shadowOpacity = 0.5
                card.layer.shadowRadius = 16
                card.layer.shadowOffset = CGSize(width: 0, height: 8)
                card.tag = 7710 + i
                zone.addSubview(card)
            }
            // 流动光带（02 右上）
            let band = StoreFlowBandView()
            band.tag = 7703
            content.insertSubview(band, at: 0)
            zone.addSubview(makeFlipCover(radius: 18))
            let spec = StoreSpectrumView()
            spectrum = spec
            content.addSubview(spec)
        case 2:
            // 流体丝带两层（环绕穿插，呼吸漂移）
            for i in 0..<2 {
                let layer = CAShapeLayer()
                layer.fillColor = UIColor(red: 74 / 255, green: 134 / 255,
                                          blue: 240 / 255,
                                          alpha: i == 0 ? 0.5 : 0).cgColor
                layer.strokeColor = UIColor(red: 110 / 255, green: 165 / 255,
                                            blue: 1,
                                            alpha: i == 0 ? 0 : 0.75).cgColor
                layer.lineWidth = i == 0 ? 0 : 26
                layer.lineCap = .round
                content.layer.insertSublayer(layer, at: 0)
                ribbonLayers.append(layer)
            }
            let zone = UIView()
            zone.tag = 7700
            content.addSubview(zone)
            zone.addSubview(makeFlipCover(radius: 14))
        default:
            let zone = UIView()
            zone.tag = 7700
            orbitZone = zone
            content.addSubview(zone)
            for tilt in [-16.0, 14.0] {
                let ring = CAShapeLayer()
                ring.fillColor = UIColor.clear.cgColor
                ring.strokeColor = UIColor.white
                    .withAlphaComponent(tilt < 0 ? 0.85 : 0.6).cgColor
                ring.lineWidth = 1.2
                ring.setAffineTransform(CGAffineTransform(
                    rotationAngle: CGFloat(tilt) * .pi / 180))
                zone.layer.addSublayer(ring)
            }
            zone.addSubview(makeFlipCover(radius: 58))
            let sphereSpecs: [(CGFloat, UIColor, UIColor)] = [
                (17, UIColor(red: 184 / 255, green: 204 / 255, blue: 1, alpha: 1),
                 UIColor(red: 42 / 255, green: 50 / 255, blue: 112 / 255, alpha: 1)),
                (12, UIColor(red: 1, green: 216 / 255, blue: 184 / 255, alpha: 1),
                 UIColor(red: 122 / 255, green: 58 / 255, blue: 43 / 255, alpha: 1)),
                (9, UIColor(red: 248 / 255, green: 200 / 255, blue: 220 / 255, alpha: 1),
                 UIColor(red: 94 / 255, green: 43 / 255, blue: 77 / 255, alpha: 1)),
            ]
            for (side, hi, lo) in sphereSpecs {
                let s = UIView(frame: CGRect(x: 0, y: 0, width: side, height: side))
                let g = CAGradientLayer()
                g.type = .radial
                g.startPoint = CGPoint(x: 0.32, y: 0.28)
                g.endPoint = CGPoint(x: 1, y: 1)
                g.colors = [UIColor.white.cgColor, hi.cgColor, lo.cgColor]
                g.locations = [0, 0.4, 1]
                g.frame = s.bounds
                g.cornerRadius = side / 2
                s.layer.addSublayer(g)
                s.layer.shadowColor = UIColor.black.cgColor
                s.layer.shadowOpacity = 0.4
                s.layer.shadowRadius = 4
                s.layer.shadowOffset = CGSize(width: 0, height: 2)
                s.isUserInteractionEnabled = false
                zone.addSubview(s)
                spheres.append(s)
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        bgGradient.frame = blur.bounds
        sheen.frame = blur.bounds
        if let host = superview, host.bounds.width > 0 {
            let nowLandscape = host.bounds.width > host.bounds.height
            if nowLandscape != landscape {
                landscape = nowLandscape
                applyForm(animated: false)
                return
            }
        }
        guard form == .expanded else { tickProgress(); return }
        layoutExpanded()
        tickProgress()
    }

    private func layoutExpanded() {
        let w = bounds.width
        let h = bounds.height
        if style == 0 {
            // 01 左圆右方：左半圆半径 h/2，右圆角 38。
            let r = h / 2
            let path = UIBezierPath()
            path.move(to: CGPoint(x: r, y: 0))
            path.addLine(to: CGPoint(x: w - 38, y: 0))
            path.addArc(withCenter: CGPoint(x: w - 38, y: 38), radius: 38,
                        startAngle: -.pi / 2, endAngle: 0, clockwise: true)
            path.addLine(to: CGPoint(x: w, y: h - 38))
            path.addArc(withCenter: CGPoint(x: w - 38, y: h - 38), radius: 38,
                        startAngle: 0, endAngle: .pi / 2, clockwise: true)
            path.addLine(to: CGPoint(x: r, y: h))
            path.addArc(withCenter: CGPoint(x: r, y: r), radius: r,
                        startAngle: .pi / 2, endAngle: .pi * 1.5, clockwise: true)
            path.close()
            let mask = CAShapeLayer()
            mask.path = path.cgPath
            blur.layer.mask = mask
        } else {
            blur.layer.mask = nil
        }
        let padL: CGFloat = [14, 20, 20, 16][style]
        let padR: CGFloat = [20, 20, 20, 22][style]
        let padT: CGFloat = [14, 14, 18, 16][style]
        let padB: CGFloat = [14, 14, 18, 16][style]
        let zoneW: CGFloat = [152, 126, 116, 132][style]
        let gap: CGFloat = [6, 14, 14, 8][style]
        let infoX = padL + zoneW + gap
        let infoW = max(w - infoX - padR, 120)

        if let zone = content.viewWithTag(7700) {
            zone.frame = CGRect(x: padL, y: 0, width: zoneW, height: h)
            layoutZone(zone)
        }
        if let band = content.viewWithTag(7703) {
            band.frame = CGRect(x: w - 300, y: -34, width: 300, height: 150)
        }
        titleLabel?.frame = CGRect(x: infoX, y: padT + 4,
                                   width: infoW - 30, height: 22)
        artistLabel?.frame = CGRect(x: infoX, y: padT + 29,
                                    width: infoW - 30, height: 17)
        if let mark = content.viewWithTag(7702) {
            mark.frame = CGRect(x: w - padR - 32, y: padT, width: 32, height: 32)
        }
        let ctrlH: CGFloat = 46
        let ctrlY = h - padB - ctrlH
        if let ctrl = content.viewWithTag(7701) {
            ctrl.frame = CGRect(x: infoX, y: ctrlY, width: infoW, height: ctrlH)
        }
        let progH: CGFloat = 34
        let progY = ctrlY - 4 - progH
        progress?.frame = CGRect(x: infoX, y: progY, width: infoW, height: progH)
        if let spec = spectrum {
            spec.frame = CGRect(x: infoX, y: progY - 8 - 27,
                                width: infoW, height: 27)
        }
        if style == 2, ribbonLayers.count == 2 {
            layoutRibbons()
        }
    }

    private func layoutZone(_ zone: UIView) {
        let zw = zone.bounds.width
        let zh = zone.bounds.height
        switch style {
        case 0:
            let side: CGFloat = 152
            let discFrame = CGRect(x: (zw - side) / 2, y: (zh - side) / 2,
                                   width: side, height: side)
            discGrooves?.frame = discFrame
            flipCover?.frame = CGRect(x: discFrame.midX - 33,
                                      y: discFrame.midY - 33,
                                      width: 66, height: 66)
            if let arm = tonearm {
                arm.frame = CGRect(x: discFrame.maxX - 68,
                                   y: discFrame.minY - 8,
                                   width: 74, height: 118)
                arm.layer.anchorPoint = CGPoint(x: 62 / 74, y: 14 / 118)
                arm.center = CGPoint(x: discFrame.maxX - 68 + 62,
                                     y: discFrame.minY - 8 + 14)
            }
        case 1:
            let cw: CGFloat = 112, ch: CGFloat = 132
            let base = CGRect(x: 0, y: (zh - ch) / 2, width: cw, height: ch)
            if let s1 = zone.viewWithTag(7710) {
                s1.frame = base.offsetBy(dx: 13, dy: 3)
                s1.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
                s1.alpha = 0.75
            }
            if let s2 = zone.viewWithTag(7711) {
                s2.frame = base.offsetBy(dx: 25, dy: 6)
                s2.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
                s2.alpha = 0.45
            }
            flipCover?.frame = base
        case 2:
            flipCover?.frame = CGRect(x: 0, y: (zh - 132) / 2,
                                      width: 116, height: 132)
        default:
            flipCover?.frame = CGRect(x: (zw - 116) / 2, y: (zh - 116) / 2,
                                      width: 116, height: 116)
            let rings = (zone.layer.sublayers ?? [])
                .compactMap { $0 as? CAShapeLayer }
            for (i, ring) in rings.enumerated() {
                let rx: CGFloat = i == 0 ? 72 : 66
                let ry: CGFloat = i == 0 ? 27 : 37
                ring.frame = CGRect(x: zw / 2 - 86, y: zh / 2 - 86,
                                    width: 172, height: 172)
                ring.path = UIBezierPath(
                    ovalIn: CGRect(x: 86 - rx, y: 86 - ry,
                                   width: rx * 2, height: ry * 2)).cgPath
            }
            layoutSpheres()
        }
    }

    private func layoutRibbons() {
        let w = bounds.width
        let h = bounds.height
        let sx = (w + 60) / 426
        let sy = (h + 92) / 284
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x * sx - 30, y: y * sy - 46)
        }
        let path1 = UIBezierPath()
        path1.move(to: p(-10, 210))
        path1.addCurve(to: p(190, 252), controlPoint1: p(80, 130),
                       controlPoint2: p(60, 260))
        path1.addCurve(to: p(436, 60), controlPoint1: p(320, 244),
                       controlPoint2: p(300, 120))
        path1.addLine(to: p(436, 130))
        path1.addCurve(to: p(200, 284), controlPoint1: p(330, 180),
                       controlPoint2: p(350, 284))
        path1.addCurve(to: p(-10, 262), controlPoint1: p(70, 284),
                       controlPoint2: p(60, 240))
        path1.close()
        ribbonLayers[0].path = path1.cgPath
        let path2 = UIBezierPath()
        path2.move(to: p(120, 30))
        path2.addCurve(to: p(360, 70), controlPoint1: p(210, -30),
                       controlPoint2: p(330, 6))
        path2.addCurve(to: p(250, 150), controlPoint1: p(386, 126),
                       controlPoint2: p(320, 170))
        path2.addCurve(to: p(180, 130), controlPoint1: p(190, 60),
                       controlPoint2: p(270, 44))
        path2.addCurve(to: p(356, 116), controlPoint1: p(330, 32),
                       controlPoint2: p(370, 70))
        ribbonLayers[1].path = path2.cgPath
    }

    // MARK: 刷新

    private func refresh(trackChanged: Bool) {
        let e = PlaybackEngine.shared
        let track = e.currentTrack
        isHidden = track == nil
        if isHidden { displayLink?.invalidate(); displayLink = nil }
        titleLabel?.text = track?.title ?? "未在播放"
        artistLabel?.text = track?.artist ?? ""
        flipCover?.setCover(e.currentArtwork, title: track?.title ?? "",
                            album: track?.album ?? "")
        if trackChanged, track?.id != lastTrackId {
            lastTrackId = track?.id
            poke()
        }
        let playing = e.isPlaying
        playButton?.setImage(UIImage(
            systemName: playing ? "pause.fill" : "play.fill",
            withConfiguration: UIImage.SymbolConfiguration(
                pointSize: 20, weight: .semibold)), for: .normal)
        // 01 盘面旋转/唱臂落针随播放态
        if let grooves = discGrooves {
            if playing {
                if grooves.layer.animation(forKey: "spin") == nil {
                    let spin = CABasicAnimation(keyPath: "transform.rotation.z")
                    spin.fromValue = 0
                    spin.toValue = CGFloat.pi * 2
                    spin.duration = 7
                    spin.repeatCount = .infinity
                    grooves.layer.add(spin, forKey: "spin")
                }
                grooves.layer.speed = 1
            } else {
                grooves.layer.speed = 0
            }
        }
        if let arm = tonearm {
            UIView.animate(withDuration: 0.8, delay: 0,
                           usingSpringWithDamping: 0.8, initialSpringVelocity: 0.2,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                arm.transform = playing
                    ? .identity
                    : CGAffineTransform(rotationAngle: -13 * .pi / 180)
            }
        }
        let mode = QueueManager.shared.playMode
        let gold = UIColor(red: 1, green: 217 / 255, blue: 138 / 255, alpha: 1)
        shuffleButton?.tintColor = mode == .shuffle ? gold : .white
        shuffleButton?.alpha = mode == .shuffle ? 1 : 0.75
        repeatButton?.tintColor = mode == .repeatOne ? gold : .white
        repeatButton?.alpha = mode == .repeatOne ? 1 : 0.75
        if let id = track?.id, let like = likeButton {
            let liked = LikesStore.shared.isLiked(id)
            like.setImage(UIImage(
                systemName: liked ? "heart.fill" : "heart",
                withConfiguration: UIImage.SymbolConfiguration(
                    pointSize: 18, weight: .regular)), for: .normal)
            like.tintColor = liked
                ? UIColor(red: 1, green: 0x5c / 255, blue: 0x7a / 255, alpha: 1)
                : .white
        }
        tickProgress()
        updateDisplayLink()
    }

    private func tickProgress() {
        let e = PlaybackEngine.shared
        let fraction = e.duration > 0 ? e.currentTime / e.duration : 0
        progress?.setFraction(fraction, current: e.currentTime,
                              total: e.duration)
        let clamped = CGFloat(min(max(fraction, 0), 1))
        thinFillWidth?.constant = 134 * clamped
        thinKnobCenterX?.constant = 134 * clamped
    }

    // MARK: 动作（全真）

    @objc private func playTapped() { poke(); PlaybackEngine.shared.togglePlayPause() }
    @objc private func prevTapped() { poke(); QueueManager.shared.playPrevious() }
    @objc private func nextTapped() { poke(); QueueManager.shared.playNext(manual: true) }
    @objc private func shuffleTapped() {
        poke()
        QueueManager.shared.playMode =
            QueueManager.shared.playMode == .shuffle ? .loopAll : .shuffle
        refresh(trackChanged: false)
    }
    @objc private func repeatTapped() {
        poke()
        QueueManager.shared.playMode =
            QueueManager.shared.playMode == .repeatOne ? .loopAll : .repeatOne
        refresh(trackChanged: false)
    }
    @objc private func likeTapped() {
        poke()
        if let id = PlaybackEngine.shared.currentTrack?.id {
            LikesStore.shared.toggle(id)
        }
    }
    @objc private func lyricTapped() { poke(); onLyricsTapped?() }
    @objc private func queueTapped() {
        poke()
        if let host = hostViewController() {
            QueuePanelViewController.present(from: host)
        }
    }
}

/// 点封面 3D 翻转：正面真专辑图，背面专辑名/歌名。
final class StoreFlipCoverView: UIControl {
    private let front = UIImageView()
    private let back = UIView()
    private let backTitle = UILabel()
    private let backAlbum = UILabel()
    private var flipped = false

    init(radius: CGFloat) {
        super.init(frame: .zero)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.5
        layer.shadowRadius = 18
        layer.shadowOffset = CGSize(width: 0, height: 9)
        front.contentMode = .scaleAspectFill
        front.clipsToBounds = true
        front.layer.cornerRadius = radius
        front.backgroundColor = UIColor(white: 0.25, alpha: 1)
        front.layer.borderWidth = 0.5
        front.layer.borderColor = UIColor.white.withAlphaComponent(0.35).cgColor
        front.isUserInteractionEnabled = false
        addSubview(front)
        back.backgroundColor = UIColor(red: 32 / 255, green: 34 / 255,
                                       blue: 72 / 255, alpha: 1)
        back.layer.cornerRadius = radius
        back.clipsToBounds = true
        back.isHidden = true
        back.isUserInteractionEnabled = false
        addSubview(back)
        backTitle.font = .systemFont(ofSize: 14, weight: .bold)
        backTitle.textColor = .white
        backTitle.textAlignment = .center
        backTitle.numberOfLines = 2
        backAlbum.font = .systemFont(ofSize: 10)
        backAlbum.textColor = UIColor.white.withAlphaComponent(0.7)
        backAlbum.textAlignment = .center
        backAlbum.numberOfLines = 2
        back.addSubview(backTitle)
        back.addSubview(backAlbum)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        front.frame = bounds
        back.frame = bounds
        backTitle.frame = CGRect(x: 8, y: bounds.height / 2 - 26,
                                 width: bounds.width - 16, height: 34)
        backAlbum.frame = CGRect(x: 8, y: bounds.height / 2 + 10,
                                 width: bounds.width - 16, height: 28)
    }

    func setCover(_ image: UIImage?, title: String, album: String) {
        front.image = image
        backTitle.text = title
        backAlbum.text = album
    }

    func setFlipped(_ value: Bool) {
        guard value != flipped else { return }
        flipped = value
        UIView.transition(with: self, duration: 0.7,
                          options: [.transitionFlipFromRight,
                                    .allowUserInteraction]) {
            self.front.isHidden = value
            self.back.isHidden = !value
        }
    }
}

/// 01 黑胶盘面：沟纹同心圆＋对角反光楔，播放时整盘旋转。
final class StoreVinylGrooveView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        layer.shadowColor = UIColor(red: 10 / 255, green: 10 / 255,
                                    blue: 30 / 255, alpha: 1).cgColor
        layer.shadowOpacity = 0.55
        layer.shadowRadius = 18
        layer.shadowOffset = CGSize(width: 0, height: 9)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = rect.width / 2
        ctx.setFillColor(UIColor(red: 23 / 255, green: 23 / 255,
                                 blue: 28 / 255, alpha: 1).cgColor)
        ctx.fillEllipse(in: rect)
        var radius = r - 2
        var i = 0
        while radius > 36 {
            ctx.setStrokeColor(UIColor(white: i % 2 == 0 ? 0.16 : 0.09,
                                       alpha: 1).cgColor)
            ctx.setLineWidth(1.4)
            ctx.strokeEllipse(in: CGRect(x: c.x - radius, y: c.y - radius,
                                         width: radius * 2, height: radius * 2))
            radius -= 3.2
            i += 1
        }
        // 对角反光楔（conic 采样近似）
        for (start, sweep, alpha) in [(CGFloat(-0.6), CGFloat(0.7), CGFloat(0.20)),
                                      (CGFloat(2.4), CGFloat(0.45), CGFloat(0.12))] {
            let path = UIBezierPath()
            path.move(to: c)
            path.addArc(withCenter: c, radius: r - 1, startAngle: start,
                        endAngle: start + sweep, clockwise: true)
            path.close()
            ctx.setFillColor(UIColor.white.withAlphaComponent(alpha).cgColor)
            path.fill()
        }
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.14).cgColor)
        ctx.setLineWidth(1)
        ctx.strokeEllipse(in: rect.insetBy(dx: 0.5, dy: 0.5))
    }
}

/// 01 唱臂：枢轴圆＋杆＋唱头，锚点在枢轴，播放落针暂停抬起。
final class StoreTonearmView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.4
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: 3)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func draw(_ rect: CGRect) {
        // 样板坐标系 74×118，枢轴 (62,14)，针尖约 (17,108)。
        let sx = rect.width / 74
        let sy = rect.height / 118
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x * sx, y: y * sy)
        }
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.setStrokeColor(UIColor(red: 223 / 255, green: 230 / 255,
                                   blue: 244 / 255, alpha: 1).cgColor)
        ctx.setLineWidth(5)
        ctx.setLineCap(.round)
        ctx.move(to: p(62, 14))
        ctx.addLine(to: p(22, 92))
        ctx.strokePath()
        ctx.setStrokeColor(UIColor(red: 138 / 255, green: 150 / 255,
                                   blue: 184 / 255, alpha: 1).cgColor)
        ctx.setLineWidth(1.6)
        ctx.move(to: p(62, 14))
        ctx.addLine(to: p(22, 92))
        ctx.strokePath()
        let head = UIBezierPath()
        head.move(to: p(22, 92))
        head.addLine(to: p(13, 105))
        head.addLine(to: p(26, 110))
        head.addLine(to: p(32, 99))
        head.close()
        ctx.setFillColor(UIColor(red: 200 / 255, green: 210 / 255,
                                 blue: 232 / 255, alpha: 1).cgColor)
        head.fill()
        ctx.setFillColor(UIColor(red: 90 / 255, green: 106 / 255,
                                 blue: 148 / 255, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: p(17, 108).x - 2.6, y: p(17, 108).y - 2.6,
                                   width: 5.2, height: 5.2))
        ctx.setFillColor(UIColor(red: 232 / 255, green: 236 / 255,
                                 blue: 246 / 255, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: p(62, 14).x - 11, y: p(62, 14).y - 11,
                                   width: 22, height: 22))
        ctx.setStrokeColor(UIColor(red: 90 / 255, green: 100 / 255,
                                   blue: 140 / 255, alpha: 0.6).cgColor)
        ctx.setLineWidth(1)
        ctx.strokeEllipse(in: CGRect(x: p(62, 14).x - 11, y: p(62, 14).y - 11,
                                     width: 22, height: 22))
        ctx.setFillColor(UIColor(red: 154 / 255, green: 166 / 255,
                                 blue: 196 / 255, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: p(62, 14).x - 4.5, y: p(62, 14).y - 4.5,
                                   width: 9, height: 9))
    }
}

/// 02 右上流动光带：三条贝塞尔光线。
final class StoreFlowBandView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        clipsToBounds = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let sx = rect.width / 300
        let sy = rect.height / 150
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x * sx, y: y * sy)
        }
        let bands: [(CGFloat, CGFloat, CGFloat)] = [
            (1.3, 0.55, 0), (7, 0.30, 18), (14, 0.18, 32),
        ]
        for (width, alpha, dy) in bands {
            let path = UIBezierPath()
            path.move(to: p(-10, 128 + dy * 0.5))
            path.addCurve(to: p(310, 22 + dy),
                          controlPoint1: p(90, 40 + dy),
                          controlPoint2: p(190, 138 + dy * 0.5))
            ctx.setStrokeColor(UIColor(red: 200 / 255, green: 212 / 255,
                                       blue: 1, alpha: alpha).cgColor)
            ctx.setLineWidth(width)
            ctx.setLineCap(.round)
            path.stroke()
        }
    }
}

/// 02 模拟频谱：56 根细柱，渐变＋辉光，贴进度基线。
/// 系统播放器无音频采样，此为模拟律动（暂停能量缓降）。
final class StoreSpectrumView: UIView {
    private var bars = [CGFloat](repeating: 0.1, count: 56)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func advance(time: CFTimeInterval, energy: CGFloat) {
        for i in 0..<56 {
            let env = sin(CGFloat(i) / 55 * .pi) * 0.72 + 0.28
            let wave = abs(sin(time * 2.1 + Double(i) * 0.55) * 0.6
                           + sin(time * 3.7 + Double(i) * 1.3) * 0.4)
            let target = energy * env * (0.32 + 0.68 * CGFloat(wave))
            let rate: CGFloat = target > bars[i] ? 0.5 : 0.12
            bars[i] += (max(0.035, target) - bars[i]) * rate
        }
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), rect.width > 0 else { return }
        let bw = rect.width / 56
        ctx.setShadow(offset: .zero, blur: 5,
                      color: UIColor(red: 165 / 255, green: 185 / 255,
                                     blue: 1, alpha: 0.85).cgColor)
        for i in 0..<56 {
            let bh = max(2, bars[i] * (rect.height - 4))
            let barRect = CGRect(x: CGFloat(i) * bw + bw * 0.22,
                                 y: rect.height - bh,
                                 width: max(1.4, bw * 0.5), height: bh)
            let colors = [UIColor.white.withAlphaComponent(0.98).cgColor,
                          UIColor(red: 150 / 255, green: 175 / 255, blue: 1,
                                  alpha: 0.85).cgColor] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: colors, locations: [0, 1]) {
                ctx.saveGState()
                ctx.clip(to: barRect)
                ctx.drawLinearGradient(
                    grad,
                    start: CGPoint(x: barRect.midX, y: barRect.minY),
                    end: CGPoint(x: barRect.midX, y: rect.height),
                    options: [])
                ctx.restoreGState()
            }
        }
    }
}

/// 进度：2.5 轨道白 40%、白填充带光、11 发光游标；拖动磁吸
/// 0/25/50/75/100%，游标放大；时间读数 10.5 两端。
final class StoreProgressView: UIView {
    var onSeek: ((Double) -> Void)?
    var onScrubbing: ((Bool) -> Void)?

    private let trackView = UIView()
    private let fillView = UIView()
    private let knob = UIView()
    private let curLabel = UILabel()
    private let totLabel = UILabel()
    private var fraction: Double = 0
    private var scrubbing = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        trackView.backgroundColor = UIColor.white.withAlphaComponent(0.4)
        trackView.layer.cornerRadius = 1.25
        fillView.backgroundColor = .white
        fillView.layer.cornerRadius = 1.25
        fillView.layer.shadowColor = UIColor.white.cgColor
        fillView.layer.shadowOpacity = 0.8
        fillView.layer.shadowRadius = 4
        fillView.layer.shadowOffset = .zero
        knob.backgroundColor = .white
        knob.layer.cornerRadius = 5.5
        // v1.6 展开态进度把手同皮肤（花朵/星光/雪）。
        if let theme = StorePrefs.knobTheme(
                deckStyle: StorePrefs.deckStyle),
           let skin = MiniPlayerThemeLayer.knobSkinView(for: theme) {
            knob.backgroundColor = .clear
            skin.frame = CGRect(x: -3.5, y: -3.5, width: 18, height: 18)
            knob.addSubview(skin)
        }
        knob.layer.shadowColor = UIColor(red: 200 / 255, green: 210 / 255,
                                         blue: 1, alpha: 1).cgColor
        knob.layer.shadowOpacity = 0.9
        knob.layer.shadowRadius = 7
        knob.layer.shadowOffset = .zero
        [trackView, fillView, knob].forEach { addSubview($0) }
        curLabel.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        curLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        totLabel.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        totLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        totLabel.textAlignment = .right
        addSubview(curLabel)
        addSubview(totLabel)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        addGestureRecognizer(pan)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        addGestureRecognizer(tap)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        trackView.frame = CGRect(x: 0, y: 7, width: bounds.width, height: 2.5)
        curLabel.frame = CGRect(x: 0, y: 16, width: 60, height: 14)
        totLabel.frame = CGRect(x: bounds.width - 60, y: 16, width: 60, height: 14)
        applyFraction()
    }

    private func applyFraction() {
        let w = bounds.width
        let f = CGFloat(min(max(fraction, 0), 1))
        fillView.frame = CGRect(x: 0, y: 7, width: w * f, height: 2.5)
        knob.frame = CGRect(x: w * f - 5.5, y: 8.25 - 5.5, width: 11, height: 11)
    }

    func setFraction(_ f: Double, current: TimeInterval, total: TimeInterval) {
        if !scrubbing { fraction = f; applyFraction() }
        curLabel.text = Self.fmt(scrubbing ? fraction * total : current)
        totLabel.text = Self.fmt(total)
    }

    static func fmt(_ t: TimeInterval) -> String {
        guard t.isFinite, t >= 0 else { return "0:00" }
        let s = Int(t)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func fractionAt(_ x: CGFloat) -> Double {
        var f = Double(min(max(x / max(bounds.width, 1), 0), 1))
        for snap in [0.0, 0.25, 0.5, 0.75, 1.0] where abs(f - snap) < 0.018 {
            f = snap
        }
        return f
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began:
            scrubbing = true; onScrubbing?(true)
            UIView.animate(withDuration: 0.2) {
                self.knob.transform = CGAffineTransform(scaleX: 1.45, y: 1.45)
            }
            fallthrough
        case .changed:
            fraction = fractionAt(g.location(in: self).x)
            applyFraction()
            setFraction(fraction, current: 0,
                        total: PlaybackEngine.shared.duration)
        case .ended, .cancelled:
            scrubbing = false; onScrubbing?(false)
            UIView.animate(withDuration: 0.35, delay: 0,
                           usingSpringWithDamping: 0.6, initialSpringVelocity: 0.4) {
                self.knob.transform = .identity
            }
            onSeek?(fraction)
        default: break
        }
    }
    @objc private func tapped(_ g: UITapGestureRecognizer) {
        fraction = fractionAt(g.location(in: self).x)
        applyFraction()
        onSeek?(fraction)
    }
}

/// 长按选台：四款名称＋说明＋当前高亮，点选形变换台。
final class StoreDeckPickerViewController: UIViewController {
    private let current: Int
    private let onPick: (Int) -> Void
    init(current: Int, onPick: @escaping (Int) -> Void) {
        self.current = current
        self.onPick = onPick
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = UIColor(red: 28 / 255, green: 28 / 255,
                                       blue: 50 / 255, alpha: 0.98)
        let grab = UIView()
        grab.backgroundColor = UIColor.white.withAlphaComponent(0.28)
        grab.layer.cornerRadius = 2.5
        grab.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(grab)
        let title = UILabel()
        title.text = "播放台样式 · 长按切换"
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.textColor = .white
        title.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(title)
        let grid = UIStackView()
        grid.axis = .vertical; grid.spacing = 4
        grid.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(grid)
        NSLayoutConstraint.activate([
            grab.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            grab.topAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            grab.widthAnchor.constraint(equalToConstant: 36),
            grab.heightAnchor.constraint(equalToConstant: 5),
            title.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            title.topAnchor.constraint(equalTo: grab.bottomAnchor, constant: 14),
            grid.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            grid.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18),
            grid.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 14),
        ])
        let previewColors: [UIColor] = [
            UIColor(red: 150 / 255, green: 170 / 255, blue: 240 / 255, alpha: 0.55),
            UIColor(red: 30 / 255, green: 38 / 255, blue: 80 / 255, alpha: 0.95),
            UIColor(red: 110 / 255, green: 165 / 255, blue: 1, alpha: 0.6),
            UIColor(red: 74 / 255, green: 70 / 255, blue: 120 / 255, alpha: 0.8),
        ]
        for i in 0..<4 {
            let preview = UIView()
            preview.translatesAutoresizingMaskIntoConstraints = false
            preview.widthAnchor.constraint(equalToConstant: 52).isActive = true
            preview.heightAnchor.constraint(equalToConstant: 34).isActive = true
            preview.backgroundColor = previewColors[i]
            preview.layer.cornerRadius = i == 3 ? 17 : 10
            preview.layer.borderWidth = 0.5
            preview.layer.borderColor = UIColor.white
                .withAlphaComponent(0.25).cgColor
            let dot = UIView()
            dot.backgroundColor = UIColor.white.withAlphaComponent(0.75)
            dot.layer.cornerRadius = i == 0 || i == 3 ? 8 : 3
            dot.translatesAutoresizingMaskIntoConstraints = false
            preview.addSubview(dot)
            NSLayoutConstraint.activate([
                dot.leadingAnchor.constraint(
                    equalTo: preview.leadingAnchor, constant: 7),
                dot.centerYAnchor.constraint(equalTo: preview.centerYAnchor),
                dot.widthAnchor.constraint(
                    equalToConstant: i == 0 || i == 3 ? 16 : 13),
                dot.heightAnchor.constraint(
                    equalToConstant: i == 0 || i == 3 ? 16 : 18),
            ])
            let name = UILabel()
            name.text = "0\(i + 1) \(StorePrefs.styleNames[i])"
            name.font = .systemFont(ofSize: 16, weight: .semibold)
            name.textColor = .white
            let desc = UILabel()
            desc.text = StorePrefs.styleDescs[i]
            desc.font = .systemFont(ofSize: 13)
            desc.textColor = UIColor.white.withAlphaComponent(0.62)
            let texts = UIStackView(arrangedSubviews: [name, desc])
            texts.axis = .vertical; texts.spacing = 2
            let check = UIImageView(image: UIImage(systemName: "checkmark"))
            check.tintColor = .white
            check.isHidden = i != current
            let row = UIStackView(arrangedSubviews: [preview, texts, UIView(), check])
            row.axis = .horizontal; row.spacing = 14; row.alignment = .center
            row.translatesAutoresizingMaskIntoConstraints = false
            let card = UIView()
            card.backgroundColor = UIColor.white.withAlphaComponent(
                i == current ? 0.08 : 0)
            card.layer.cornerRadius = 16
            card.layer.borderWidth = i == current ? 1 : 0
            card.layer.borderColor = UIColor(red: 183 / 255, green: 166 / 255,
                                             blue: 1, alpha: 1).cgColor
            card.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(row)
            NSLayoutConstraint.activate([
                row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
                row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
                row.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
                row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
            ])
            let tap = UITapGestureRecognizer(target: self, action: #selector(picked(_:)))
            card.tag = i
            card.addGestureRecognizer(tap)
            card.isUserInteractionEnabled = true
            grid.addArrangedSubview(card)
        }
    }

    @objc private func picked(_ g: UITapGestureRecognizer) {
        guard let tag = g.view?.tag else { return }
        dismiss(animated: true) { [onPick] in onPick(tag) }
    }
}
#endif
