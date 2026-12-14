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
    /// 蘑菇/铃铛/梨子/灯笼/贝壳/雪人，点按弹簧换形。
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
    private let wave = CAGradientLayer()
    private weak var sampledArtwork: UIImage?
    private var pausedSince: Date?
    private var pendingRippleTrackId: String?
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
        wave.opacity = 0
        wave.startPoint = CGPoint(x: 0, y: 0.5)
        wave.endPoint = CGPoint(x: 1, y: 0.5)
        blur.contentView.layer.insertSublayer(wave, above: tint)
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
        widthC = widthAnchor.constraint(equalToConstant: 232)
        heightC = heightAnchor.constraint(equalToConstant: 44)
        NSLayoutConstraint.activate([widthC, heightC])
        buildContent()

        let tap = UITapGestureRecognizer(target: self, action: #selector(deckTapped))
        tap.delegate = self
        addGestureRecognizer(tap)
        let swipe = UIPanGestureRecognizer(target: self, action: #selector(dragDeck(_:)))
        swipe.delegate = self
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
        nextButton.isAccessibilityElement = true
        nextButton.accessibilityLabel = "下一曲"
        nextButton.accessibilityTraits = .button
        nextButton.addTarget(self, action: #selector(nextTapped),
                             for: .touchUpInside)
        thinTrack.backgroundColor = UIColor.black.withAlphaComponent(0.22)
        thinTrack.layer.cornerRadius = 2.5
        thinTrack.clipsToBounds = true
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
        let radius = form == .thin ? bounds.height / 2 : 34
        blur.layer.cornerRadius = radius
        rim.path = UIBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                                cornerRadius: radius).cgPath
        rim.frame = bounds
        if form == .thin {
            nextButton.frame = CGRect(x: bounds.midX + 72, y: 0, width: 44, height: 44)
            let barY = bounds.midY - 2.5
            thinTrack.frame = CGRect(x: bounds.midX - 67, y: barY, width: 134, height: 5)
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
        let barY = bounds.midY - 2.5
        thinFill.frame = CGRect(x: bounds.midX - 67, y: barY, width: 134 * f, height: 5)
        // v1.12：把手钳在细条内整只展示，不被两端裁掉。
        thinKnob.frame = CGRect(x: bounds.midX - 67 + min(max(134 * f - 16, 0), 102),
                                 y: barY + 2.5 - 16,
                                 width: 32, height: 32)
    }

    // MARK: 形态

    private func targetSize() -> (CGFloat, CGFloat) {
        let hostW = superview?.safeAreaLayoutGuide.layoutFrame.width ?? 390
        if form == .thin { return (232, 44) }
        let wide = landscape ? min(max(hostW - 48, 280), 520)
                             : min(max(hostW - 32, 280), 366)
        return (wide, 68)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { applyForm(animated: false) }
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        applyForm(animated: false)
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
        nextButton.backgroundColor = thin ? UIColor.white.withAlphaComponent(0.78) : .clear
        nextButton.layer.cornerRadius = 22
        content.bringSubviewToFront(nextButton)
        tint.isHidden = thin
        rim.isHidden = thin
        progress.knob.active = !thin
        thinKnob.active = thin
        applyLight()
        [coverView, titleLabel, artistLabel, progress,
         playButton].forEach { $0.isHidden = thin }
        [thinTrack, thinFill, thinKnob].forEach { $0.isHidden = !thin }

        setNeedsLayout()
        let work = { self.superview?.layoutIfNeeded(); self.layoutIfNeeded() }
        if animated && !UIAccessibility.isReduceMotionEnabled {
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
        let surface = hidden ? thinTrack.layer : blur.contentView.layer
        if wave.superlayer !== surface {
            wave.removeAllAnimations()
            if hidden { surface.addSublayer(wave) }
            else { surface.insertSublayer(wave, above: tint) }
        }
        wave.isHidden = neon || UIAccessibility.isReduceMotionEnabled
        if wave.isHidden { wave.removeAllAnimations() }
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
        scheduleIdle()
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
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: superview)
        return form == .expanded && velocity.y > abs(velocity.x)
    }

    @objc private func dragDeck(_ pan: UIPanGestureRecognizer) {
        let dy = max(0, pan.translation(in: superview).y)
        switch pan.state {
        case .began:
            idleWork?.cancel()
            Breadcrumbs.log("store.deck drag begin")
        case .changed:
            if !UIAccessibility.isReduceMotionEnabled {
                content.transform = CGAffineTransform(translationX: 0, y: 20 * dy / (20 + dy))
            }
        case .ended, .cancelled, .failed:
            let collapse = pan.state == .ended && dy + 0.12 * pan.velocity(in: superview).y > 34
            Breadcrumbs.log("store.deck drag state=\(pan.state.rawValue) collapse=\(collapse)")
            if collapse { form = .thin }
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.32,
                           delay: 0, usingSpringWithDamping: 0.88, initialSpringVelocity: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.content.transform = .identity
            }
            applyForm()
        default: break
        }
    }
    @objc private func coverTapped() { poke(); onLyricsTapped?() }
    @objc private func thinKnobTapped() { cycleKnob() }
    private func cycleKnob() {
        poke()
        StorePrefs.knobStyle = (StorePrefs.knobStyle + 1) % StorePrefs.knobNames.count
        Breadcrumbs.log("store.deck knob=\(StorePrefs.knobNames[StorePrefs.knobStyle])")
    }

    private func refresh(trackChanged: Bool) {
        let e = PlaybackEngine.shared
        let track = e.currentTrack
        isHidden = track == nil
        titleLabel.text = track?.title ?? "未在播放"
        artistLabel.text = track?.artist ?? ""
        coverView.image = e.currentArtwork
        if trackChanged, track?.id != lastTrackId {
            sampledArtwork = nil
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
        if let art = e.currentArtwork, sampledArtwork !== art {
            sampledArtwork = art
            let color = Self.averageColor(art)
            let animate = pendingRippleTrackId != nil && pendingRippleTrackId == track?.id
            pendingRippleTrackId = nil
            let old = tint.presentation()?.colors ?? tint.colors
            thinTrack.backgroundColor = color.withAlphaComponent(0.68)
            thinFill.backgroundColor = UIColor.black.withAlphaComponent(0.48)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            tint.colors = [color.withAlphaComponent(0.62).cgColor,
                           UIColor.white.withAlphaComponent(0.34).cgColor,
                           color.withAlphaComponent(0.46).cgColor]
            CATransaction.commit()
            if animate && !wave.isHidden && window != nil {
                let fade = CABasicAnimation(keyPath: "colors")
                fade.fromValue = old
                fade.toValue = tint.colors
                fade.duration = 0.65
                tint.add(fade, forKey: "albumTintSwitch")
                rippleOnce(color)
            }
        }
        if e.isPlaying && !UIAccessibility.isReduceMotionEnabled {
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

    // 沿弯曲波前采样衰减的水面坡度。用明暗色带表示迎光面和背光面。
    private func rippleOnce(_ color: UIColor) {
        layoutIfNeeded()
        let size = form == .thin ? thinTrack.bounds.size : bounds.size
        let w = size.width, h = size.height
        guard w > 0, h > 0 else { return }
        let path = UIBezierPath()
        for row in 0...32 {
            let v = CGFloat(row) / 32
            let bend = 12 * sin(v * 5) - 24 * (v - 0.4) * (v - 0.4)
            let x: CGFloat = 100 + bend
            let point = CGPoint(x: x, y: v * h)
            if row == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.addLine(to: CGPoint(x: 0, y: h))
        path.addLine(to: .zero)
        path.close()
        let mask = CAShapeLayer()
        mask.frame = CGRect(x: 0, y: 0, width: 120, height: h)
        mask.path = path.cgPath
        wave.frame = CGRect(x: 0, y: 0, width: 120, height: h)
        wave.mask = mask
        wave.colors = (0...48).map { i -> CGColor in
            let d = CGFloat(i) * 2.5 - 72
            let slope = cos(d * 0.14 - d * d * 0.001) * exp(-abs(d) / 26)
            let ink: UIColor = slope > 0 ? .white : color
            return ink.withAlphaComponent(abs(slope) * 0.65).cgColor
        }
        let travel = CABasicAnimation(keyPath: "transform.translation.x")
        travel.fromValue = -120
        travel.toValue = w
        travel.timingFunction = CAMediaTimingFunction(name: .easeOut)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 0.65, 0]
        fade.keyTimes = [0, 0.15, 0.6, 1]
        let pass = CAAnimationGroup()
        pass.animations = [travel, fade]
        pass.duration = 0.88
        wave.add(pass, forKey: "switchWave")
        Breadcrumbs.log("store.deck switch-ripple")
    }

    private static func averageColor(_ image: UIImage) -> UIColor {
        guard let cg = image.cgImage,
              let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return .systemTeal }
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        return UIColor(red: CGFloat(bytes[0]) / 255, green: CGFloat(bytes[1]) / 255,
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
        Breadcrumbs.log("store.deck next")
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
            if !scrubbing { Breadcrumbs.log("store.deck seek begin") }
            scrubbing = true
            fraction = Double(min(max(
                g.location(in: self).x / max(bounds.width, 1), 0), 1))
            applyFraction()
        case .cancelled, .failed:
            scrubbing = false
            Breadcrumbs.log("store.deck seek cancel")
        case .ended:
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
