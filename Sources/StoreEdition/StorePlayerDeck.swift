#if STORE_EDITION
import UIKit
import Combine
import QuartzCore

/// 商店版偏好。v1.11（Miller 2026-12-12 02:45 验收进包）：
/// 旧概念四款播放台整套删除，换液态玻璃播放台（样板
/// liquid-deck-sample 验收版）；把手四款花/星星/满月/雪花。
enum StorePrefs {
    static let playFailed = Notification.Name("StoreMusicPlayFailed")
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
    /// v1.13 心态图标二十形态（mood-icons-v6 审定）：爱心/叶子/
    /// 蘑菇/铃铛/梨子/灯笼/贝壳/雪人，点按粒子贴满变形切换。
    static var knobStyle: Int {
        get { min(max(int("knobStyle13", 0), 0), knobNames.count - 1) }
        set { setInt("knobStyle13", min(max(newValue, 0), knobNames.count - 1)) }
    }
    static let knobNames = ["爱心", "叶子", "蘑菇", "铃铛",
                            "梨子", "灯笼", "贝壳", "雪人",
                            "花朵", "星星", "满月", "太阳", "三角", "方块",
                            "云朵", "水滴", "菱形", "胶囊", "四叶草", "皇冠"]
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
    private var rippleRings: [CAShapeLayer] = []
    private var albumTint = UIColor(red: 0.85, green: 0.88, blue: 0.82, alpha: 1)
    private var pausedSince: Date?
    private var pendingRippleTrackId: String?
    private var burstRings: [CAShapeLayer] = []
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
    private var lastHostSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        NotificationCenter.default.addObserver(self,selector:#selector(showPlaybackError),name:StorePrefs.playFailed,object:nil)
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
        // 台面水波纹（Miller 2026-12-12 改水波样式）：椭圆
        // 水面涟漪自台面中心一圈圈扩散、变细淡出，像水面
        // 被轻轻点开；背景随唱片颜色变，切歌时新色波纹动一次。
        for i in 0..<6 {
            let ring = CAShapeLayer()
            ring.fillColor = UIColor.clear.cgColor
            ring.strokeColor = UIColor.white.withAlphaComponent(0.5).cgColor
            ring.lineWidth = 1.0
            blur.contentView.layer.insertSublayer(ring, at: 1)
            rippleRings.append(ring)
            let anim = CABasicAnimation(keyPath: "transform.scale")
            anim.fromValue = 0.16
            anim.toValue = 1.75
            anim.duration = 3.6
            anim.timeOffset = Double(i) * 0.6
            anim.repeatCount = .infinity
            anim.timingFunction = CAMediaTimingFunction(
                controlPoints: 0.16, 0.72, 0.30, 1)
            ring.add(anim, forKey: "ripple")
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.65
            fade.toValue = 0
            fade.duration = 3.6
            fade.timeOffset = Double(i) * 0.6
            fade.repeatCount = .infinity
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            ring.add(fade, forKey: "rippleFade")
            let thin = CABasicAnimation(keyPath: "lineWidth")
            thin.fromValue = 1.6
            thin.toValue = 0.4
            thin.duration = 3.6
            thin.timeOffset = Double(i) * 0.6
            thin.repeatCount = .infinity
            ring.add(thin, forKey: "rippleThin")
        }
        for _ in 0..<3 {
            let ring = CAShapeLayer()
            ring.fillColor = UIColor.clear.cgColor
            ring.lineWidth = 1.6
            ring.opacity = 0
            blur.contentView.layer.addSublayer(ring)
            burstRings.append(ring)
        }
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

        NotificationCenter.default.addObserver(self, selector: #selector(prefsChanged),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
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
        // 横竖屏旋转：宿主尺寸变了就重算台宽与贴横线底距，
        // 所有页面（墙面/歌单/舞台）同一口径。
        if let host = superview, host.bounds.size != lastHostSize,
           host.bounds.width > 0 {
            lastHostSize = host.bounds.size
            DispatchQueue.main.async { [weak self] in
                self?.applyForm(animated: false)
            }
        }
        tint.frame = bounds
        // 水波椭圆：宽 0.62 倍台宽、高 0.86 倍台高，扩散时
        // 横向铺满台面、纵向不溢出，像水面涟漪。
        for ring in rippleRings + burstRings {
            let w = bounds.width * 0.62
            let h = bounds.height * 0.86
            ring.frame = CGRect(x: bounds.midX - w / 2,
                                y: bounds.midY - h / 2,
                                width: w, height: h)
            ring.path = UIBezierPath(ovalIn: CGRect(
                x: 1, y: 1, width: w - 2, height: h - 2)).cgPath
        }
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
            titleLabel.frame = CGRect(x: textX, y: 7, width: textW, height: 20)
            artistLabel.frame = CGRect(x: textX, y: 26, width: textW, height: 15)
            progress.frame = CGRect(x: textX, y: 33, width: textW, height: 34)
        }
    }

    private func layoutThinFill() {
        let e = PlaybackEngine.shared
        let f = e.duration > 0
            ? CGFloat(min(max(e.currentTime / e.duration, 0), 1)) : 0
        let barY = bounds.height - 5
        thinFill.frame = CGRect(x: 0, y: barY, width: 134 * f, height: 5)
        // v1.12：把手钳在细条内整只展示，不被两端裁掉。
        thinKnob.frame = CGRect(x: min(max(134 * f - 16, 0), 102),
                                 y: barY + 2.5 - 16,
                                 width: 32, height: 32)
    }

    // MARK: 形态

    private func targetSize() -> (CGFloat, CGFloat) {
        let hostW = superview?.bounds.width ?? 390
        if form == .thin { return (134, 24) }
        let wide = landscape ? min(max(hostW - 48, 280), 520)
                             : min(max(hostW - 32, 280), 366)
        return (wide, 68)
    }

    /// v1.13 批注：播放台贴苹果横线，横竖屏同口径——台底
    /// 距屏底 20（横线底距 8、高 5，间隙 7 只留小圆点距离），
    /// 展开/收起两态一致。
    private func adjustBottomAnchor() {
        guard let host = superview else { return }
        // 约束口径：deck.bottom = safeArea.bottom + constant，
        // 台底距屏底 = inset - constant，恒定 20 即贴苹果横线
        // （横线底距 8、高 5，间隙 7）。竖屏 inset 34、
        // 横屏 21、无横线机型 0，公式自动适配、所有页面一致。
        let inset = window?.safeAreaInsets.bottom ?? host.safeAreaInsets.bottom
        let constant = inset - 20
        for c in host.constraints
        where (c.firstItem as? UIView) === self
            && c.firstAttribute == .bottom
            && abs(c.constant - constant) > 0.5 {
            c.constant = constant
            Breadcrumbs.log(
                "store.deck anchor inset=\(Int(inset)) gap=20")
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { applyForm(animated: false) }
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        adjustBottomAnchor()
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
        progress.knob.active = !thin
        thinKnob.active = thin
        applyLight()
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
    private func applyLight() {
        let neon = StorePrefs.bool("neon", false)
        let hidden = form == .thin
        let color = UIColor(red: 0.17, green: 0.93, blue: 0.92, alpha: 1)
        layer.shadowColor = neon ? color.cgColor : UIColor.black.cgColor
        layer.shadowOffset = neon ? .zero : CGSize(width: 0, height: 6)
        layer.shadowOpacity = hidden ? 0 : (neon ? 0.76 : 0.18)
        rim.strokeColor = neon ? color.cgColor : UIColor.white.withAlphaComponent(0.75).cgColor
        rim.shadowColor = UIColor.systemPurple.cgColor
        rim.shadowOffset = .zero
        rim.shadowOpacity = neon ? 1 : 0
        rim.shadowRadius = 6
        rim.lineWidth = neon ? 2 : 1
        for ring in rippleRings + burstRings {
            ring.isHidden = hidden || neon || UIAccessibility.isReduceMotionEnabled
        }
        if neon && !hidden && !UIAccessibility.isReduceMotionEnabled {
            guard rim.animation(forKey: "breath") == nil else { return }
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 0.42
            pulse.toValue = 1
            pulse.autoreverses = true
            pulse.duration = 2.4
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            rim.add(pulse, forKey: "breath")
        } else { rim.removeAnimation(forKey: "breath") }
    }
    @objc private func showPlaybackError() {
        guard let host = window?.rootViewController else { return }
        var top = host
        while let presented = top.presentedViewController { top = presented }
        guard !(top is UIAlertController) else { return }
        let alert = UIAlertController(title:"Apple Music 无法播放这首歌",message:"请检查订阅、网络或曲目可用性。",preferredStyle:.alert)
        alert.addAction(UIAlertAction(title:"好",style:.default))
        top.present(alert,animated:true)
    }

    @objc private func prefsChanged() {
        applyLight()
        if progress.knobStyle != StorePrefs.knobStyle { progress.knob.morphToNext() }
        if thinKnob.style != StorePrefs.knobStyle { thinKnob.morphToNext() }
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
        StorePrefs.knobStyle = (StorePrefs.knobStyle + 1) % StorePrefs.knobNames.count
        Breadcrumbs.log("store.deck knob=\(StorePrefs.knobNames[StorePrefs.knobStyle])")
        // 粒子聚拢贴满覆盖→旋变下一个形态→散去环绕。
        pulseRipple()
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
            pendingRippleTrackId = track?.id
            poke()
        }
        playButton.kind = e.isPlaying ? .pause : .play
        if e.isPlaying { pausedSince = nil }
        else if pausedSince == nil { pausedSince = Date() }
        let mood: StoreKnobView.Mood = e.isPlaying ? .playing
            : (track == nil || Date().timeIntervalSince(pausedSince ?? Date()) > 30
               ? .sleep : .idle)
        progress.knob.mood = mood
        thinKnob.mood = mood
        if let art = e.currentArtwork {
            let newTint = Self.averageColor(art)
            let isSwitch = pendingRippleTrackId != nil
                && pendingRippleTrackId == track?.id
            if isSwitch {
                // 切歌：台面变色渐变过渡＋波纹动一次。
                let oldColors = tint.colors
                albumTint = newTint
                tint.colors = [albumTint.withAlphaComponent(0.55).cgColor,
                               UIColor.white.withAlphaComponent(0.28).cgColor,
                               albumTint.withAlphaComponent(0.35).cgColor]
                let colorAnim = CABasicAnimation(keyPath: "colors")
                colorAnim.fromValue = oldColors
                colorAnim.toValue = tint.colors
                colorAnim.duration = 0.65
                colorAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                tint.add(colorAnim, forKey: "albumTintSwitch")
                pendingRippleTrackId = nil
                rippleOnce()
                Breadcrumbs.log("store.deck switch-ripple track=\(track?.id ?? "none")")
            } else {
                albumTint = newTint
                tint.colors = [albumTint.withAlphaComponent(0.55).cgColor,
                               UIColor.white.withAlphaComponent(0.28).cgColor,
                               albumTint.withAlphaComponent(0.35).cgColor]
            }
            for ring in rippleRings {
                ring.strokeColor = albumTint.withAlphaComponent(0.55).cgColor
            }
        }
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

    /// 切歌波纹只动一次：三圈同心环以新唱片色依次扩散消退。
    private func rippleOnce() {
        layoutIfNeeded()
        for (i, ring) in burstRings.enumerated() {
            ring.strokeColor = albumTint.withAlphaComponent(0.85).cgColor
            ring.removeAllAnimations()
            let begin = CACurrentMediaTime() + Double(i) * 0.16
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.18; scale.toValue = 1.65
            scale.duration = 1.15; scale.beginTime = begin
            scale.timingFunction = CAMediaTimingFunction(name: .easeOut)
            scale.fillMode = .backwards
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.85; fade.toValue = 0
            fade.duration = 1.15; fade.beginTime = begin
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            fade.fillMode = .backwards
            ring.add(scale, forKey: "switchRippleScale")
            ring.add(fade, forKey: "switchRippleFade")
        }
    }
    private func pulseRipple() {
        for ring in rippleRings {
            ring.removeAnimation(forKey: "ripple")
            ring.removeAnimation(forKey: "rippleFade")
        }
        setNeedsLayout()
        layoutIfNeeded()
        for (i, ring) in rippleRings.enumerated() {
            let anim = CABasicAnimation(keyPath: "transform.scale")
            anim.fromValue = 0.2; anim.toValue = 1.7
            anim.duration = 2.4; anim.timeOffset = Double(i) * 0.6
            anim.repeatCount = .infinity
            anim.timingFunction = CAMediaTimingFunction(name: .easeOut)
            ring.add(anim, forKey: "ripple")
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.7; fade.toValue = 0
            fade.duration = 2.4; fade.timeOffset = Double(i) * 0.6
            fade.repeatCount = .infinity
            ring.add(fade, forKey: "rippleFade")
        }
        Breadcrumbs.log("store.deck ripple-pulse tint=album")
    }
    private static func averageColor(_ image: UIImage) -> UIColor {
        let size = CGSize(width: 1, height: 1)
        let renderer = UIGraphicsImageRenderer(size: size)
        let px = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let cg = px.cgImage,
              let data = cg.dataProvider?.data,
              CFDataGetLength(data) >= 4,
              let bytes = CFDataGetBytePtr(data) else {
            return UIColor(red: 0.85, green: 0.88, blue: 0.82, alpha: 1)
        }
        // 1×1 位图字节序按 RGBA/BGRA 均可近似取色（台面底色）。
        return UIColor(red: CGFloat(bytes[0]) / 255,
                       green: CGFloat(bytes[1]) / 255,
                       blue: CGFloat(bytes[2]) / 255, alpha: 1)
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

/// 展开态细进度条：2.5 轨＋深色填充＋把手，拖动 seek，
/// 点把手切款（把手 38 整只露出，粒子外圈环绕不遮挡）。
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
        let k: CGFloat = 38
        let cx = min(max(bounds.width * f, k / 2), max(bounds.width - k / 2, k / 2))
        knob.frame = CGRect(x: cx - k / 2,
                            y: bounds.height / 2 - k / 2, width: k, height: k)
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
