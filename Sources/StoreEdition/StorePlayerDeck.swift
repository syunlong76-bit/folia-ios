#if STORE_EDITION
import UIKit
import Combine
import QuartzCore

/// 商店版偏好。v1.11（Miller 2026-12-12 02:45 验收进包）：
/// 旧概念四款播放台整套删除，换液态玻璃播放台（样板
/// liquid-deck-sample 验收版）；把手四款花/星星/满月/雪花。
enum StorePrefs {
    static let changed = Notification.Name("StorePrefsChanged14")
    private static func post() {
        NotificationCenter.default.post(name: changed, object: nil)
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
    /// 进度把手四款（Miller 点名序）：0 花朵/1 星星/2 满月/3 雪花。
    /// 点按把手循环切换，设置页同选。
    static var knobStyle: Int {
        get { min(max(int("knobStyle11", 0), 0), 3) }
        set { setInt("knobStyle11", min(max(newValue, 0), 3)) }
    }
    static let knobNames = ["花朵", "星星", "满月", "雪花"]
}

/// 液态玻璃播放台（v1.11，蓝本 liquid-deck-sample 验收版）：
/// 清透白玻璃胶囊（去饱和 backdrop＋rim 高光），左侧旋转
/// 圆封面、歌名/艺人/细进度条，右侧只有极简暂停与下一首
/// 两钮（圆角三角、柔线）。进度把手花/星星/满月/雪花细线
/// 图标带同色柔光晕呼吸，点按循环切换。
/// 收起态 134×5 细条与苹果小白线同尺寸，落在小白线上方，
/// 把手骑在细条上、下缘与小白线留小圆点距离；点细条展开，
/// 5 秒无操作收回（设置可关）。点封面进歌词舞台。
final class StorePlayerDeckView: UIView, UIGestureRecognizerDelegate {

    var onLyricsTapped: (() -> Void)?

    private enum Form { case thin, expanded }
    private var form: Form = .thin
    private var landscape = false

    private let blur = UIVisualEffectView(
        effect: UIBlurEffect(style: .systemThinMaterial))
    private let tint = CAGradientLayer()
    private let rim = CAShapeLayer()
    private let content = UIView()
    private var widthC: NSLayoutConstraint!
    private var heightC: NSLayoutConstraint!
    private var cancellables = Set<AnyCancellable>()
    private var idleWork: DispatchWorkItem?
    private var tick: Timer?

    private let coverView = UIImageView()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let progress = StoreLiquidProgressView()
    private let playButton = StoreDeckIconButton(kind: .pause)
    private let nextButton = StoreDeckIconButton(kind: .next)
    private let thinTrack = UIView()
    private let thinFill = UIView()
    private let thinKnob = StoreKnobView()
    private var lastTrackId: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 18
        layer.shadowOffset = CGSize(width: 0, height: 6)

        blur.translatesAutoresizingMaskIntoConstraints = false
        blur.clipsToBounds = true
        addSubview(blur)
        tint.startPoint = CGPoint(x: 0, y: 0)
        tint.endPoint = CGPoint(x: 1, y: 1)
        tint.colors = [UIColor.white.withAlphaComponent(0.42).cgColor,
                       UIColor.white.withAlphaComponent(0.18).cgColor]
        blur.contentView.layer.addSublayer(tint)
        rim.fillColor = UIColor.clear.cgColor
        rim.strokeColor = UIColor.white.withAlphaComponent(0.75).cgColor
        rim.lineWidth = 1
        blur.contentView.layer.addSublayer(rim)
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
        buildContent()

        let tap = UITapGestureRecognizer(target: self, action: #selector(deckTapped))
        tap.delegate = self
        addGestureRecognizer(tap)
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

        applyForm(animated: false)
        refresh(trackChanged: true)
        tick = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) {
            [weak self] _ in self?.tickProgress()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    deinit { tick?.invalidate(); idleWork?.cancel() }

    private func buildContent() {
        coverView.contentMode = .scaleAspectFill
        coverView.clipsToBounds = true
        coverView.backgroundColor = UIColor(white: 0.85, alpha: 1)
        coverView.isUserInteractionEnabled = true
        coverView.addGestureRecognizer(UITapGestureRecognizer(
            target: self, action: #selector(coverTapped)))
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = UIColor(red: 0.10, green: 0.10, blue: 0.12, alpha: 1)
        titleLabel.lineBreakMode = .byTruncatingTail
        artistLabel.font = .systemFont(ofSize: 12)
        artistLabel.textColor = UIColor(red: 0.42, green: 0.42, blue: 0.46, alpha: 1)
        artistLabel.lineBreakMode = .byTruncatingTail
        progress.onSeek = { [weak self] f in
            self?.poke()
            let e = PlaybackEngine.shared
            if e.duration > 0 { e.seek(to: f * e.duration) }
        }
        progress.onKnobTap = { [weak self] in self?.cycleKnob() }
        playButton.addTarget(self, action: #selector(playTapped),
                             for: .touchUpInside)
        nextButton.addTarget(self, action: #selector(nextTapped),
                             for: .touchUpInside)
        thinTrack.backgroundColor = UIColor.black.withAlphaComponent(0.22)
        thinTrack.layer.cornerRadius = 2.5
        thinFill.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        thinFill.layer.cornerRadius = 2.5
        thinKnob.isUserInteractionEnabled = true
        thinKnob.addGestureRecognizer(UITapGestureRecognizer(
            target: self, action: #selector(thinKnobTapped)))
        [coverView, titleLabel, artistLabel, progress,
         playButton, nextButton, thinTrack, thinFill, thinKnob]
            .forEach { content.addSubview($0) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        tint.frame = bounds
        let radius = form == .thin ? bounds.height / 2 : 34
        blur.layer.cornerRadius = radius
        rim.path = UIBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                                cornerRadius: radius).cgPath
        rim.frame = bounds
        if form == .thin {
            let barY = bounds.height - 5
            thinTrack.frame = CGRect(x: 0, y: barY, width: 134, height: 5)
            layoutThinFill()
        } else {
            let cover: CGFloat = 48
            coverView.frame = CGRect(x: 10, y: (bounds.height - cover) / 2,
                                     width: cover, height: cover)
            coverView.layer.cornerRadius = cover / 2
            let btn: CGFloat = 44
            nextButton.frame = CGRect(x: bounds.width - btn - 6,
                                      y: (bounds.height - btn) / 2,
                                      width: btn, height: btn)
            playButton.frame = CGRect(x: nextButton.frame.minX - btn,
                                      y: (bounds.height - btn) / 2,
                                      width: btn, height: btn)
            let textX = coverView.frame.maxX + 12
            let textW = max(playButton.frame.minX - textX - 4, 40)
            titleLabel.frame = CGRect(x: textX, y: 10, width: textW, height: 20)
            artistLabel.frame = CGRect(x: textX, y: 30, width: textW, height: 16)
            progress.frame = CGRect(x: textX, y: 46, width: textW, height: 20)
        }
    }

    private func layoutThinFill() {
        let e = PlaybackEngine.shared
        let f = e.duration > 0
            ? CGFloat(min(max(e.currentTime / e.duration, 0), 1)) : 0
        let barY = bounds.height - 5
        thinFill.frame = CGRect(x: 0, y: barY, width: 134 * f, height: 5)
        // v1.12：把手钳在细条内整只展示，不被两端裁掉。
        thinKnob.frame = CGRect(x: min(max(134 * f - 10, 0), 114),
                                 y: barY + 2.5 - 10,
                                 width: 20, height: 20)
    }

    // MARK: 形态

    private func targetSize() -> (CGFloat, CGFloat) {
        let hostW = superview?.bounds.width ?? 390
        if form == .thin { return (134, 24) }
        let wide = landscape ? min(max(hostW - 48, 280), 520)
                             : min(max(hostW - 32, 280), 366)
        return (wide, 68)
    }

    /// 底部锚点随形态：展开态底距安全区 30；收起态细条
    /// 底边距屏底 27（小白线底距 8、高 5，把手下缘与
    /// 小白线上缘留约 6.5 小圆点距离）。
    private func adjustBottomAnchor() {
        guard let host = superview else { return }
        let inset = window?.safeAreaInsets.bottom ?? host.safeAreaInsets.bottom
        let constant = form == .thin ? inset - 27 : -30
        for c in host.constraints
        where (c.firstItem as? UIView) === self
            && c.firstAttribute == .bottom {
            c.constant = constant
        }
    }

    private func applyForm(animated: Bool = true) {
        landscape = (superview?.bounds.width ?? 390)
            > (superview?.bounds.height ?? 844)
        let (w, h) = targetSize()
        widthC.constant = w
        heightC.constant = h
        let thin = form == .thin
        blur.effect = thin ? nil
            : UIBlurEffect(style: .systemThinMaterial)
        blur.clipsToBounds = !thin
        content.clipsToBounds = false
        if !thin { content.bringSubviewToFront(nextButton) }
        tint.isHidden = thin
        rim.isHidden = thin
        layer.shadowOpacity = thin ? 0 : 0.18
        [coverView, titleLabel, artistLabel, progress,
         playButton, nextButton].forEach { $0.isHidden = thin }
        [thinTrack, thinFill, thinKnob].forEach { $0.isHidden = !thin }
        adjustBottomAnchor()
        setNeedsLayout()
        let work = { self.superview?.layoutIfNeeded(); self.layoutIfNeeded() }
        if animated {
            UIView.animate(withDuration: 0.55, delay: 0,
                           usingSpringWithDamping: 0.82,
                           initialSpringVelocity: 0.2,
                           options: [.allowUserInteraction, .beginFromCurrentState],
                           animations: work)
        } else { work() }
        scheduleIdle()
    }

    func setExpanded(_ expanded: Bool) {
        form = expanded ? .expanded : .thin
        isHidden = false
        alpha = 1
        superview?.bringSubviewToFront(self)
        Breadcrumbs.log("store.deck.show expanded=\(expanded) liquid=1")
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
    @objc private func prefsChanged() {
        progress.knobStyle = StorePrefs.knobStyle
        thinKnob.style = StorePrefs.knobStyle
    }

    func gestureRecognizer(_ g: UIGestureRecognizer,
                           shouldReceive touch: UITouch) -> Bool {
        var v: UIView? = touch.view
        while let cur = v, cur !== self {
            if cur is UIControl || cur is StoreLiquidProgressView
                || cur is StoreKnobView || cur === coverView {
                return false
            }
            v = cur.superview
        }
        return true
    }

    @objc private func deckTapped() {
        form = form == .thin ? .expanded : .thin
        applyForm()
    }
    @objc private func deckSwipedDown() {
        guard form == .expanded else { return }
        form = .thin
        applyForm()
    }
    @objc private func coverTapped() { poke(); onLyricsTapped?() }
    @objc private func thinKnobTapped() { cycleKnob() }
    private func cycleKnob() {
        poke()
        StorePrefs.knobStyle = (StorePrefs.knobStyle + 1) % 4
        Breadcrumbs.log("store.deck knob=\(StorePrefs.knobNames[StorePrefs.knobStyle])")
        for knob in [progress.knob, thinKnob] {
            knob.transform = CGAffineTransform(scaleX: 0.4, y: 0.4)
            UIView.animate(withDuration: 0.45, delay: 0,
                           usingSpringWithDamping: 0.5,
                           initialSpringVelocity: 0.6,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                knob.transform = .identity
            }
        }
    }

    private func refresh(trackChanged: Bool) {
        let e = PlaybackEngine.shared
        let track = e.currentTrack
        isHidden = track == nil
        titleLabel.text = track?.title ?? "未在播放"
        artistLabel.text = track?.artist ?? ""
        coverView.image = e.currentArtwork
        if trackChanged, track?.id != lastTrackId {
            lastTrackId = track?.id
            poke()
        }
        playButton.kind = e.isPlaying ? .pause : .play
        if e.isPlaying {
            if coverView.layer.animation(forKey: "spin") == nil {
                let spin = CABasicAnimation(keyPath: "transform.rotation.z")
                spin.fromValue = 0
                spin.toValue = CGFloat.pi * 2
                spin.duration = 14
                spin.repeatCount = .infinity
                coverView.layer.add(spin, forKey: "spin")
            }
            coverView.layer.speed = 1
        } else {
            coverView.layer.speed = 0
        }
        tickProgress()
    }

    private func tickProgress() {
        let e = PlaybackEngine.shared
        let f = e.duration > 0 ? e.currentTime / e.duration : 0
        progress.setFraction(f)
        if form == .thin { layoutThinFill() }
    }

    @objc private func playTapped() {
        poke(); PlaybackEngine.shared.togglePlayPause()
    }
    @objc private func nextTapped() {
        poke(); QueueManager.shared.playNext(manual: true)
    }
}

/// 极简柔线图标钮：暂停双圆头竖线 / 播放圆角三角 /
/// 下一首圆角三角加竖线，深墨色，按压果冻缩放。
final class StoreDeckIconButton: UIControl {
    enum Kind { case pause, play, next }
    var kind: Kind { didSet { setNeedsDisplay() } }
    init(kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        addTarget(self, action: #selector(down), for: .touchDown)
        addTarget(self, action: #selector(up),
                  for: [.touchUpInside, .touchUpOutside, .touchCancel])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    @objc private func down() {
        UIView.animate(withDuration: 0.12, delay: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = CGAffineTransform(scaleX: 0.86, y: 1.06)
        }
    }
    @objc private func up() {
        UIView.animate(withDuration: 0.45, delay: 0,
                       usingSpringWithDamping: 0.55, initialSpringVelocity: 0.6,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = .identity
        }
    }
    override func draw(_ rect: CGRect) {
        let ink = UIColor(red: 0.15, green: 0.15, blue: 0.17, alpha: 0.92)
        ink.setStroke()
        let cx = rect.midX, cy = rect.midY
        switch kind {
        case .pause:
            for dx in [-5.5, 5.5] as [CGFloat] {
                let p = UIBezierPath()
                p.move(to: CGPoint(x: cx + dx, y: cy - 9))
                p.addLine(to: CGPoint(x: cx + dx, y: cy + 9))
                p.lineWidth = 2.6
                p.lineCapStyle = .round
                p.stroke()
            }
        case .play, .next:
            let ox: CGFloat = kind == .next ? -4 : 0
            let tri = UIBezierPath()
            let a = CGPoint(x: cx - 7 + ox, y: cy - 10)
            let b = CGPoint(x: cx + 9 + ox, y: cy)
            let c = CGPoint(x: cx - 7 + ox, y: cy + 10)
            let r: CGFloat = 3.2
            tri.move(to: CGPoint(x: a.x, y: a.y + r))
            tri.addQuadCurve(to: CGPoint(x: a.x + r * 0.9, y: a.y + r * 0.55),
                             controlPoint: a)
            tri.addLine(to: CGPoint(x: b.x - r, y: b.y - r * 0.55))
            tri.addQuadCurve(to: CGPoint(x: b.x - r, y: b.y + r * 0.55),
                             controlPoint: b)
            tri.addLine(to: CGPoint(x: a.x + r * 0.9, y: c.y - r * 0.55))
            tri.addQuadCurve(to: CGPoint(x: a.x, y: c.y - r), controlPoint: c)
            tri.close()
            tri.lineWidth = 2.2
            tri.lineJoinStyle = .round
            if kind == .next { ink.setFill(); tri.fill() }
            tri.stroke()
            if kind == .next {
                let p = UIBezierPath()
                p.move(to: CGPoint(x: cx + 10, y: cy - 10))
                p.addLine(to: CGPoint(x: cx + 10, y: cy + 10))
                p.lineWidth = 2.6
                p.lineCapStyle = .round
                p.stroke()
            }
        }
    }
}

/// 进度把手四款细线图标带柔光晕呼吸（花/星星/满月/雪花）。
final class StoreKnobView: UIView {
    var style: Int = StorePrefs.knobStyle {
        didSet { setNeedsDisplay(); updateGlow() }
    }
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        updateGlow()
        let breath = CABasicAnimation(keyPath: "shadowOpacity")
        breath.fromValue = 0.45
        breath.toValue = 0.95
        breath.duration = 1.3
        breath.autoreverses = true
        breath.repeatCount = .infinity
        layer.add(breath, forKey: "breath")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    private var glowColor: UIColor {
        switch style {
        case 0: return UIColor(red: 0.95, green: 0.55, blue: 0.68, alpha: 1)
        case 1: return UIColor(red: 0.92, green: 0.72, blue: 0.28, alpha: 1)
        case 2: return UIColor(red: 0.88, green: 0.72, blue: 0.36, alpha: 1)
        default: return UIColor(red: 0.45, green: 0.72, blue: 0.95, alpha: 1)
        }
    }
    private func updateGlow() {
        layer.shadowColor = glowColor.cgColor
        layer.shadowRadius = 6
        layer.shadowOffset = .zero
        layer.shadowOpacity = 0.8
    }
    override func draw(_ rect: CGRect) {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let ink = glowColor
        ink.setStroke()
        switch style {
        case 0: // 花朵五瓣加圆心
            for i in 0..<5 {
                let ang = CGFloat(i) * 2 * .pi / 5 - .pi / 2
                let p = CGPoint(x: c.x + cos(ang) * 4.6,
                                y: c.y + sin(ang) * 4.6)
                let petal = UIBezierPath(ovalIn: CGRect(
                    x: p.x - 3.4, y: p.y - 3.4, width: 6.8, height: 6.8))
                petal.lineWidth = 1.4
                petal.stroke()
            }
            UIBezierPath(ovalIn: CGRect(x: c.x - 1.8, y: c.y - 1.8,
                                        width: 3.6, height: 3.6)).stroke()
        case 1: // 星星圆角五角
            let star = UIBezierPath()
            for i in 0..<10 {
                let ang = CGFloat(i) * .pi / 5 - .pi / 2
                let rad: CGFloat = i % 2 == 0 ? 8 : 3.6
                let p = CGPoint(x: c.x + cos(ang) * rad,
                                y: c.y + sin(ang) * rad)
                if i == 0 { star.move(to: p) } else { star.addLine(to: p) }
            }
            star.close()
            star.lineWidth = 1.5
            star.lineJoinStyle = .round
            star.stroke()
        case 2: // 满月加月坑
            let moon = UIBezierPath(ovalIn: CGRect(
                x: c.x - 7.5, y: c.y - 7.5, width: 15, height: 15))
            moon.lineWidth = 1.5
            moon.stroke()
            for (dx, dy, r) in [(-2.5, -2.0, 1.7), (2.8, 1.2, 1.3),
                                (-0.8, 3.4, 1.1)] as [(CGFloat, CGFloat, CGFloat)] {
                UIBezierPath(ovalIn: CGRect(x: c.x + dx - r, y: c.y + dy - r,
                                            width: r * 2, height: r * 2)).stroke()
            }
        default: // 雪花六枝
            for i in 0..<6 {
                let ang = CGFloat(i) * .pi / 3
                let end = CGPoint(x: c.x + cos(ang) * 8,
                                  y: c.y + sin(ang) * 8)
                let p = UIBezierPath()
                p.move(to: c)
                p.addLine(to: end)
                for s in [-0.7, 0.7] as [CGFloat] {
                    let base = CGPoint(x: c.x + cos(ang) * 5,
                                       y: c.y + sin(ang) * 5)
                    p.move(to: base)
                    p.addLine(to: CGPoint(
                        x: base.x + cos(ang + s) * 3,
                        y: base.y + sin(ang + s) * 3))
                }
                p.lineWidth = 1.4
                p.lineCapStyle = .round
                p.stroke()
            }
        }
    }
}

/// 展开态细进度条：2.5 轨＋深色填充＋把手，拖动 seek，
/// 点把手切款（热区 44 只露 20 图形）。
final class StoreLiquidProgressView: UIView {
    var onSeek: ((Double) -> Void)?
    var onKnobTap: (() -> Void)?
    let knob = StoreKnobView()
    var knobStyle: Int {
        get { knob.style }
        set { knob.style = newValue }
    }
    private let track = UIView()
    private let fill = UIView()
    private var fraction: Double = 0
    private var scrubbing = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        track.backgroundColor = UIColor.black.withAlphaComponent(0.16)
        track.layer.cornerRadius = 1.25
        fill.backgroundColor = UIColor.black.withAlphaComponent(0.72)
        fill.layer.cornerRadius = 1.25
        addSubview(track)
        addSubview(fill)
        addSubview(knob)
        knob.isUserInteractionEnabled = true
        knob.addGestureRecognizer(UITapGestureRecognizer(
            target: self, action: #selector(knobTapped)))
        addGestureRecognizer(UIPanGestureRecognizer(
            target: self, action: #selector(panned(_:))))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    @objc private func knobTapped() { onKnobTap?() }
    override func layoutSubviews() {
        super.layoutSubviews()
        track.frame = CGRect(x: 0, y: bounds.height / 2 - 1.25,
                             width: bounds.width, height: 2.5)
        applyFraction()
    }
    private func applyFraction() {
        let f = CGFloat(min(max(fraction, 0), 1))
        fill.frame = CGRect(x: 0, y: bounds.height / 2 - 1.25,
                            width: bounds.width * f, height: 2.5)
        knob.frame = CGRect(x: bounds.width * f - 10,
                            y: bounds.height / 2 - 10, width: 20, height: 20)
    }
    func setFraction(_ f: Double) {
        if !scrubbing { fraction = f; applyFraction() }
    }
    @objc private func panned(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began, .changed:
            scrubbing = true
            fraction = Double(min(max(
                g.location(in: self).x / max(bounds.width, 1), 0), 1))
            applyFraction()
        case .ended, .cancelled:
            scrubbing = false
            onSeek?(fraction)
        default: break
        }
    }
}

/// 唱臂（手撕落针复用绘制，旧播放台删除后保留此件）。
final class StoreTonearmView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    override func draw(_ rect: CGRect) {
        let w = rect.width, h = rect.height
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x / 74 * w, y: y / 118 * h)
        }
        let metal = UIColor(red: 0.78, green: 0.78, blue: 0.82, alpha: 1)
        let dark = UIColor(red: 0.16, green: 0.16, blue: 0.18, alpha: 1)
        let arm = UIBezierPath()
        arm.move(to: p(62, 14))
        arm.addLine(to: p(18, 96))
        arm.lineWidth = max(w * 0.045, 2)
        arm.lineCapStyle = .round
        metal.setStroke()
        arm.stroke()
        let pivot = UIBezierPath(ovalIn: CGRect(
            x: p(62, 14).x - w * 0.13, y: p(62, 14).y - w * 0.13,
            width: w * 0.26, height: w * 0.26))
        dark.setFill()
        pivot.fill()
        metal.setFill()
        UIBezierPath(ovalIn: CGRect(
            x: p(62, 14).x - w * 0.05, y: p(62, 14).y - w * 0.05,
            width: w * 0.10, height: w * 0.10)).fill()
        let head = UIBezierPath(roundedRect: CGRect(
            x: p(18, 96).x - w * 0.09, y: p(18, 96).y - h * 0.02,
            width: w * 0.18, height: h * 0.11), cornerRadius: 3)
        dark.setFill()
        head.fill()
    }
}
#endif
