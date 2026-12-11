#if STORE_EDITION
import UIKit
import AVFoundation
import AVKit
import Combine

/// 商店版播放台偏好（v1.4）：四款样式 + 自动隐藏等，UserDefaults
/// 持久化，变更广播供墙面/舞台两台与设置页同步。
enum StorePrefs {
    static let changed = Notification.Name("StorePrefsChanged14")
    private static func post() {
        NotificationCenter.default.post(name: changed, object: nil)
    }
    static var deckStyle: Int {
        get { UserDefaults.standard.integer(forKey: "store.deckStyle") }
        set { UserDefaults.standard.set(min(max(newValue, 0), 3),
                                        forKey: "store.deckStyle"); post() }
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
    static let styleNames = ["流体胶囊", "弥散光晕岛", "黑胶唱片台", "极简细线台"]
}

/// 四款播放台（样板 v3 构图）：同一容器流体形变（宽/高/圆角同
/// 弹簧、可打断），内容按款重建交叉淡化。功能全真，数据源只走
/// PlaybackEngine / QueueManager / LikesStore 发布面。
/// 形态：expanded 展开卡 / compact 收起胶囊 / thin 5 秒细条。
final class StorePlayerDeckView: UIView, UIGestureRecognizerDelegate {

    var onLyricsTapped: (() -> Void)?

    private enum Form { case expanded, compact, thin }
    private var form: Form = .compact
    private var style: Int { StorePrefs.deckStyle }

    private let blur = UIVisualEffectView(
        effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let glowLayer = CAGradientLayer()
    private let content = UIView()
    private var widthC: NSLayoutConstraint!
    private var heightC: NSLayoutConstraint!
    private var cancellables = Set<AnyCancellable>()
    private var idleWork: DispatchWorkItem?
    private var tick: Timer?

    // 重建后回填的活控件
    private var coverView: UIImageView?
    private var titleLabel: UILabel?
    private var artistLabel: UILabel?
    private var albumLabel: UILabel?
    private var playButton: UIButton?
    private var likeButton: UIButton?
    private var progress: StoreProgressView?
    private var discView: UIView?
    private var tonearm: UIView?
    private var haloLayer: CAGradientLayer?
    private var ambientColor: UIColor = UIColor(red: 0.35, green: 0.3, blue: 0.95, alpha: 1)
    private var lastTrackId: String?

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
        glowLayer.type = .radial
        glowLayer.startPoint = CGPoint(x: 0.5, y: 0)
        glowLayer.endPoint = CGPoint(x: 1, y: 1)
        blur.contentView.layer.addSublayer(glowLayer)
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
        widthC = widthAnchor.constraint(equalToConstant: 340)
        heightC = heightAnchor.constraint(equalToConstant: 62)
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
        // v1.5 封面异步到达必须刷台：此前只订 currentTrack/
        // isPlaying，封面回填后收起态恒灰（真机灰封面一环）。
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
    deinit { tick?.invalidate(); idleWork?.cancel() }

    override func layoutSubviews() {
        super.layoutSubviews()
        glowLayer.frame = blur.bounds
        haloLayer?.frame = bounds.insetBy(dx: -1.5, dy: -1.5)
        let radius: CGFloat = form == .thin ? 8
            : (form == .compact ? bounds.height / 2
               : (style == 3 ? 22 : 30))
        blur.layer.cornerRadius = radius
        layer.shadowPath = UIBezierPath(
            roundedRect: bounds, cornerRadius: radius).cgPath
    }

    // MARK: 形态与形变（02 流体胶囊形变：尺寸/圆角同弹簧可打断）

    private func targetSize() -> (CGFloat, CGFloat) {
        let hostW = superview?.bounds.width ?? 390
        let hostH = superview?.bounds.height ?? 844
        let wide = min(hostW - 24, 560)
        switch form {
        case .thin: return (min(hostW - 48, 420), 16)
        case .compact: return (style == 3 ? wide : min(hostW - 32, 430), 62)
        case .expanded:
            let h: CGFloat = [318, 392, 408, 330][style]
            return (wide, min(h, hostH * 0.84))
        }
    }

    private func applyForm(animated: Bool = true) {
        let (w, h) = targetSize()
        widthC.constant = w
        heightC.constant = h
        rebuild(animated: animated)
        let work = { self.superview?.layoutIfNeeded(); self.layoutIfNeeded() }
        if animated {
            UIView.animate(withDuration: 0.55, delay: 0,
                           usingSpringWithDamping: 0.86,
                           initialSpringVelocity: 0.2,
                           options: [.allowUserInteraction, .beginFromCurrentState],
                           animations: work)
        } else { work() }
        scheduleIdle()
    }

    func setExpanded(_ expanded: Bool) {
        form = expanded ? .expanded : .compact
        applyForm()
    }

    private func scheduleIdle() {
        idleWork?.cancel()
        guard StorePrefs.autoHide, form != .thin else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.form != .thin else { return }
            self.form = .thin
            self.applyForm()
        }
        idleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    private func poke() { scheduleIdle() }

    @objc private func prefsChanged() {
        // 样式变更：流体形变换台（保持当前形态）；自动隐藏即时生效。
        applyForm()
    }
    @objc private func likesChanged() { refresh(trackChanged: false) }

    // MARK: 手势（长按选台；单击展开；下滑收起）

    func gestureRecognizer(_ g: UIGestureRecognizer,
                           shouldReceive touch: UITouch) -> Bool {
        // 按钮/进度/AirPlay 自理触摸，台面手势不抢。
        var v: UIView? = touch.view
        while let cur = v, cur !== self {
            if cur is UIControl || cur is StoreProgressView
                || cur is AVRoutePickerView { return false }
            v = cur.superview
        }
        return true
    }

    @objc private func deckTapped(_ g: UITapGestureRecognizer) {
        poke()
        switch form {
        case .thin, .compact: form = .expanded; applyForm()
        case .expanded: break
        }
    }

    @objc private func deckSwipedDown() {
        guard form == .expanded else { return }
        form = .compact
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

    // MARK: 内容重建（四款构图，样板 v3）

    private func rebuild(animated: Bool) {
        content.subviews.forEach { $0.removeFromSuperview() }
        haloLayer?.removeFromSuperlayer(); haloLayer = nil
        coverView = nil; discView = nil; tonearm = nil
        blur.backgroundColor = style == 1
            ? UIColor(white: 0.05, alpha: 0.72)
            : UIColor(white: 0.08, alpha: 0.55)
        if style == 1, form != .thin { installHalo() }
        switch form {
        case .thin: buildThin()
        case .compact: buildCompact()
        case .expanded: buildExpanded()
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

    /// 06 弥散光晕边框：conic 旋转描边 + 封面色弥散光晕。
    private func installHalo() {
        let halo = CAGradientLayer()
        halo.type = .conic
        halo.startPoint = CGPoint(x: 0.5, y: 0.5)
        halo.endPoint = CGPoint(x: 1, y: 0.5)
        halo.colors = [UIColor.systemIndigo.cgColor, UIColor.systemPurple.cgColor,
                       UIColor.systemPink.cgColor, UIColor.systemIndigo.cgColor]
        halo.cornerRadius = 32
        halo.borderWidth = 1.5
        halo.borderColor = UIColor.white.withAlphaComponent(0.25).cgColor
        halo.shadowColor = ambientColor.cgColor
        halo.shadowOpacity = 0.8
        halo.shadowRadius = 26
        halo.shadowOffset = .zero
        layer.insertSublayer(halo, at: 0)
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0; spin.toValue = Double.pi * 2
        spin.duration = 9; spin.repeatCount = .infinity
        halo.add(spin, forKey: "haloSpin")
        haloLayer = halo
    }

    private func label(_ size: CGFloat, _ weight: UIFont.Weight,
                       _ alpha: CGFloat = 1, align: NSTextAlignment = .left) -> UILabel {
        let l = UILabel()
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = UIColor.white.withAlphaComponent(alpha)
        l.textAlignment = align
        l.lineBreakMode = .byTruncatingTail
        l.translatesAutoresizingMaskIntoConstraints = false
        return l
    }

    private func iconButton(_ name: String, _ size: CGFloat = 20,
                            action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setImage(UIImage(systemName: name,
                           withConfiguration: UIImage.SymbolConfiguration(
                            pointSize: size, weight: .regular)), for: .normal)
        b.tintColor = UIColor.white.withAlphaComponent(0.9)
        b.translatesAutoresizingMaskIntoConstraints = false
        b.addTarget(self, action: action, for: .touchUpInside)
        b.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        b.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        // 08 弹性微缩
        b.addTarget(self, action: #selector(pressDown(_:)), for: .touchDown)
        b.addTarget(self, action: #selector(pressUp(_:)),
                    for: [.touchUpInside, .touchUpOutside, .touchCancel])
        return b
    }
    @objc private func pressDown(_ b: UIButton) {
        UIView.animate(withDuration: 0.16) {
            b.transform = CGAffineTransform(scaleX: 0.94, y: 0.94) }
    }
    @objc private func pressUp(_ b: UIButton) {
        UIView.animate(withDuration: 0.4, delay: 0,
                       usingSpringWithDamping: 0.55, initialSpringVelocity: 0.6) {
            b.transform = .identity }
        poke()
    }

    private func makeCover(_ size: CGFloat, radius: CGFloat) -> UIImageView {
        let iv = UIImageView()
        iv.contentMode = .scaleAspectFill
        iv.clipsToBounds = true
        iv.layer.cornerRadius = radius
        iv.backgroundColor = UIColor(white: 1, alpha: 0.1)
        iv.translatesAutoresizingMaskIntoConstraints = false
        iv.widthAnchor.constraint(equalToConstant: size).isActive = true
        iv.heightAnchor.constraint(equalToConstant: size).isActive = true
        iv.layer.shadowColor = ambientColor.cgColor
        iv.layer.shadowOpacity = 0.55
        iv.layer.shadowRadius = 16
        iv.layer.shadowOffset = CGSize(width: 0, height: 6)
        coverView = iv
        return iv
    }

    private func transportRow(playSize: CGFloat = 64) -> UIStackView {
        let prev = iconButton("backward.fill", 22, action: #selector(prevTapped))
        let next = iconButton("forward.fill", 22, action: #selector(nextTapped))
        let play = UIButton(type: .system)
        play.backgroundColor = style == 3 ? .clear : .white
        if style == 3 {
            play.layer.borderWidth = 1.5
            play.layer.borderColor = UIColor.white.withAlphaComponent(0.85).cgColor
        }
        play.layer.cornerRadius = playSize / 2
        play.tintColor = style == 3 ? .white : .black
        play.layer.shadowColor = ambientColor.cgColor
        play.layer.shadowOpacity = 0.7
        play.layer.shadowRadius = 18
        play.layer.shadowOffset = .zero
        play.translatesAutoresizingMaskIntoConstraints = false
        play.widthAnchor.constraint(equalToConstant: playSize).isActive = true
        play.heightAnchor.constraint(equalToConstant: playSize).isActive = true
        play.addTarget(self, action: #selector(playTapped), for: .touchUpInside)
        play.addTarget(self, action: #selector(pressDown(_:)), for: .touchDown)
        play.addTarget(self, action: #selector(pressUp(_:)),
                       for: [.touchUpInside, .touchUpOutside, .touchCancel])
        playButton = play
        let row = UIStackView(arrangedSubviews: [prev, play, next])
        row.axis = .horizontal; row.alignment = .center; row.spacing = 26
        row.translatesAutoresizingMaskIntoConstraints = false
        return row
    }

    private func utilityRow() -> UIStackView {
        let like = iconButton("heart", 19, action: #selector(likeTapped))
        likeButton = like
        let air = AVRoutePickerView()
        air.tintColor = UIColor.white.withAlphaComponent(0.9)
        air.activeTintColor = .systemPurple
        air.translatesAutoresizingMaskIntoConstraints = false
        air.widthAnchor.constraint(equalToConstant: 44).isActive = true
        air.heightAnchor.constraint(equalToConstant: 44).isActive = true
        let lyric = iconButton("text.quote", 19, action: #selector(lyricTapped))
        let queue = iconButton("list.bullet", 19, action: #selector(queueTapped))
        let row = UIStackView(arrangedSubviews: [like, air, lyric, queue])
        row.axis = .horizontal; row.alignment = .center
        row.distribution = .equalSpacing
        row.translatesAutoresizingMaskIntoConstraints = false
        return row
    }

    private func makeProgress() -> StoreProgressView {
        let p = StoreProgressView()
        p.translatesAutoresizingMaskIntoConstraints = false
        p.onSeek = { [weak self] frac in
            let e = PlaybackEngine.shared
            if e.duration > 0 { e.seek(to: frac * e.duration) }
            self?.poke()
        }
        p.onScrubbing = { [weak self] active in
            if active { self?.idleWork?.cancel() } else { self?.poke() }
        }
        progress = p
        return p
    }

    private func buildThin() {
        let p = makeProgress()
        p.thinMode = true
        content.addSubview(p)
        NSLayoutConstraint.activate([
            p.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 6),
            p.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -6),
            p.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            p.heightAnchor.constraint(equalToConstant: 16),
        ])
    }

    private func buildCompact() {
        let cover = makeCover(44, radius: style == 1 ? 22 : 10)
        titleLabel = label(15, .semibold)
        artistLabel = label(12.5, .regular, 0.6)
        let texts = UIStackView(arrangedSubviews: [titleLabel!, artistLabel!])
        texts.axis = .vertical; texts.spacing = 1
        texts.translatesAutoresizingMaskIntoConstraints = false
        let prev = iconButton("backward.fill", 18, action: #selector(prevTapped))
        let play = iconButton("play.fill", 22, action: #selector(playTapped))
        playButton = play
        let next = iconButton("forward.fill", 18, action: #selector(nextTapped))
        let row = UIStackView(arrangedSubviews: [cover, texts, prev, play, next])
        row.axis = .horizontal; row.alignment = .center; row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(row)
        let p = makeProgress(); p.thinMode = true
        content.addSubview(p)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -6),
            row.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            p.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            p.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            p.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -2),
            p.heightAnchor.constraint(equalToConstant: 6),
        ])
        if style == 3 { // 顶边进度光线
            p.accentOnly = true
        }
    }

    private func buildExpanded() {
        let eyebrow = label(10.5, .semibold, 0.55,
                            align: (style == 1 || style == 2) ? .center : .left)
        eyebrow.text = "APPLE MUSIC · 无损"
        titleLabel = label(style == 1 ? 22 : (style == 3 ? 25 : 20), .bold,
                           align: (style == 1 || style == 2) ? .center : .left)
        titleLabel?.numberOfLines = 2
        artistLabel = label(14, .regular, 0.75,
                            align: (style == 1 || style == 2) ? .center : .left)
        albumLabel = label(12.5, .regular, 0.45,
                           align: (style == 1 || style == 2) ? .center : .left)

        let stack = UIStackView()
        stack.axis = .vertical; stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor,
                                          constant: -12),
        ])

        switch style {
        case 0: // 左 96 大封面 + 右信息列
            let cover = makeCover(96, radius: 16)
            let info = UIStackView(arrangedSubviews:
                [eyebrow, titleLabel!, artistLabel!, albumLabel!])
            info.axis = .vertical; info.spacing = 4
            info.alignment = .leading
            let head = UIStackView(arrangedSubviews: [cover, info])
            head.axis = .horizontal; head.spacing = 16; head.alignment = .center
            stack.addArrangedSubview(head)
        case 1: // 132 封面居中
            let cover = makeCover(132, radius: 20)
            let wrap = UIView(); wrap.translatesAutoresizingMaskIntoConstraints = false
            wrap.addSubview(cover)
            NSLayoutConstraint.activate([
                cover.centerXAnchor.constraint(equalTo: wrap.centerXAnchor),
                cover.topAnchor.constraint(equalTo: wrap.topAnchor),
                cover.bottomAnchor.constraint(equalTo: wrap.bottomAnchor),
            ])
            stack.addArrangedSubview(wrap)
            [eyebrow, titleLabel!, artistLabel!, albumLabel!]
                .forEach { stack.addArrangedSubview($0) }
        case 2: // 156 黑胶盘面 + 唱臂
            stack.addArrangedSubview(makeVinyl())
            [eyebrow, titleLabel!, artistLabel!, albumLabel!]
                .forEach { stack.addArrangedSubview($0) }
        default: // 小封面 + 眉题一行，发丝线，25 左对齐大字
            let cover = makeCover(44, radius: 8)
            let head = UIStackView(arrangedSubviews: [cover, eyebrow])
            head.axis = .horizontal; head.spacing = 12; head.alignment = .center
            stack.addArrangedSubview(head)
            let hair = UIView()
            hair.backgroundColor = UIColor.white.withAlphaComponent(0.16)
            hair.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
            stack.addArrangedSubview(hair)
            [titleLabel!, artistLabel!, albumLabel!]
                .forEach { stack.addArrangedSubview($0) }
        }
        let p = makeProgress()
        p.heightAnchor.constraint(equalToConstant: 44).isActive = true
        stack.addArrangedSubview(p)
        let transport = transportRow()
        let tWrap = UIView(); tWrap.translatesAutoresizingMaskIntoConstraints = false
        tWrap.addSubview(transport)
        NSLayoutConstraint.activate([
            transport.centerXAnchor.constraint(equalTo: tWrap.centerXAnchor),
            transport.topAnchor.constraint(equalTo: tWrap.topAnchor),
            transport.bottomAnchor.constraint(equalTo: tWrap.bottomAnchor),
        ])
        stack.addArrangedSubview(tWrap)
        stack.addArrangedSubview(utilityRow())
    }

    /// 3 号黑胶：沟纹盘面（封面作唱片标）+ 唱臂三件。
    private func makeVinyl() -> UIView {
        let wrap = UIView()
        wrap.translatesAutoresizingMaskIntoConstraints = false
        wrap.heightAnchor.constraint(equalToConstant: 168).isActive = true
        let disc = UIView()
        disc.translatesAutoresizingMaskIntoConstraints = false
        disc.backgroundColor = UIColor(white: 0.04, alpha: 1)
        disc.layer.cornerRadius = 78
        disc.layer.borderWidth = 1
        disc.layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
        disc.layer.shadowColor = ambientColor.cgColor
        disc.layer.shadowOpacity = 0.5; disc.layer.shadowRadius = 22
        disc.layer.shadowOffset = .zero
        wrap.addSubview(disc)
        for r in [140.0, 118.0, 96.0] {
            let groove = UIView()
            groove.translatesAutoresizingMaskIntoConstraints = false
            groove.layer.cornerRadius = CGFloat(r / 2)
            groove.layer.borderWidth = 0.7
            groove.layer.borderColor = UIColor.white.withAlphaComponent(0.09).cgColor
            disc.addSubview(groove)
            NSLayoutConstraint.activate([
                groove.centerXAnchor.constraint(equalTo: disc.centerXAnchor),
                groove.centerYAnchor.constraint(equalTo: disc.centerYAnchor),
                groove.widthAnchor.constraint(equalToConstant: CGFloat(r)),
                groove.heightAnchor.constraint(equalToConstant: CGFloat(r)),
            ])
        }
        let labelCover = makeCover(64, radius: 32)
        disc.addSubview(labelCover)
        let spindle = UIView()
        spindle.backgroundColor = .white
        spindle.layer.cornerRadius = 4
        spindle.translatesAutoresizingMaskIntoConstraints = false
        disc.addSubview(spindle)
        NSLayoutConstraint.activate([
            disc.centerXAnchor.constraint(equalTo: wrap.centerXAnchor, constant: -14),
            disc.centerYAnchor.constraint(equalTo: wrap.centerYAnchor),
            disc.widthAnchor.constraint(equalToConstant: 156),
            disc.heightAnchor.constraint(equalToConstant: 156),
            labelCover.centerXAnchor.constraint(equalTo: disc.centerXAnchor),
            labelCover.centerYAnchor.constraint(equalTo: disc.centerYAnchor),
            spindle.centerXAnchor.constraint(equalTo: disc.centerXAnchor),
            spindle.centerYAnchor.constraint(equalTo: disc.centerYAnchor),
            spindle.widthAnchor.constraint(equalToConstant: 8),
            spindle.heightAnchor.constraint(equalToConstant: 8),
        ])
        discView = disc
        // 唱臂：枢轴 + 杆 + 唱头，播放落针 / 暂停抬起
        let arm = UIView()
        arm.translatesAutoresizingMaskIntoConstraints = false
        let pivot = UIView()
        pivot.backgroundColor = UIColor(white: 0.85, alpha: 1)
        pivot.layer.cornerRadius = 11
        pivot.translatesAutoresizingMaskIntoConstraints = false
        let rod = UIView()
        rod.backgroundColor = UIColor(white: 0.8, alpha: 0.95)
        rod.layer.cornerRadius = 2
        rod.translatesAutoresizingMaskIntoConstraints = false
        let head = UIView()
        head.backgroundColor = UIColor.systemPurple
        head.layer.cornerRadius = 3
        head.translatesAutoresizingMaskIntoConstraints = false
        arm.addSubview(rod); arm.addSubview(head); arm.addSubview(pivot)
        wrap.addSubview(arm)
        NSLayoutConstraint.activate([
            arm.widthAnchor.constraint(equalToConstant: 110),
            arm.heightAnchor.constraint(equalToConstant: 110),
            arm.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -6),
            arm.topAnchor.constraint(equalTo: wrap.topAnchor, constant: 2),
            pivot.trailingAnchor.constraint(equalTo: arm.trailingAnchor),
            pivot.topAnchor.constraint(equalTo: arm.topAnchor),
            pivot.widthAnchor.constraint(equalToConstant: 22),
            pivot.heightAnchor.constraint(equalToConstant: 22),
            rod.widthAnchor.constraint(equalToConstant: 4),
            rod.heightAnchor.constraint(equalToConstant: 96),
            rod.centerXAnchor.constraint(equalTo: pivot.centerXAnchor),
            rod.topAnchor.constraint(equalTo: pivot.centerYAnchor),
            head.widthAnchor.constraint(equalToConstant: 14),
            head.heightAnchor.constraint(equalToConstant: 20),
            head.centerXAnchor.constraint(equalTo: rod.centerXAnchor),
            head.bottomAnchor.constraint(equalTo: arm.bottomAnchor),
        ])
        arm.layer.anchorPoint = CGPoint(x: 0.9, y: 0.1)
        tonearm = arm
        return wrap
    }

    // MARK: 刷新

    private func refresh(trackChanged: Bool) {
        let e = PlaybackEngine.shared
        let track = e.currentTrack
        isHidden = track == nil
        titleLabel?.text = track?.title ?? "未在播放"
        artistLabel?.text = track?.artist ?? ""
        albumLabel?.text = track?.album ?? ""
        coverView?.image = e.currentArtwork
        if trackChanged, track?.id != lastTrackId {
            lastTrackId = track?.id
            if let art = e.currentArtwork {
                ambientColor = Self.averageColor(art) ?? ambientColor
            }
            if form == .thin { form = .compact; applyForm() } else { poke() }
        }
        let playing = e.isPlaying
        let symbol = playing ? "pause.fill" : "play.fill"
        playButton?.setImage(UIImage(systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(
                pointSize: form == .expanded ? 26 : 22, weight: .semibold)),
            for: .normal)
        if let id = track?.id {
            let liked = LikesStore.shared.isLiked(id)
            likeButton?.setImage(UIImage(systemName: liked ? "heart.fill" : "heart",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 19)),
                for: .normal)
            likeButton?.tintColor = liked ? .systemPink
                : UIColor.white.withAlphaComponent(0.9)
        }
        // 氛围光取封面色
        glowLayer.colors = [ambientColor.withAlphaComponent(0.5).cgColor,
                            UIColor.clear.cgColor]
        coverView?.layer.shadowColor = ambientColor.cgColor
        haloLayer?.shadowColor = ambientColor.cgColor
        // 黑胶旋转 + 唱臂
        if let disc = discView {
            if playing, disc.layer.animation(forKey: "spin") == nil {
                let spin = CABasicAnimation(keyPath: "transform.rotation.z")
                spin.fromValue = 0; spin.toValue = Double.pi * 2
                spin.duration = 3.6; spin.repeatCount = .infinity
                disc.layer.add(spin, forKey: "spin")
            } else if !playing {
                disc.layer.removeAnimation(forKey: "spin")
            }
        }
        if let arm = tonearm {
            UIView.animate(withDuration: 0.7, delay: 0,
                           usingSpringWithDamping: 0.85, initialSpringVelocity: 0.2) {
                arm.transform = CGAffineTransform(
                    rotationAngle: playing ? 0.42 : 0.08)
            }
        }
        tickProgress()
    }

    private func tickProgress() {
        let e = PlaybackEngine.shared
        progress?.setFraction(e.duration > 0 ? e.currentTime / e.duration : 0,
                              current: e.currentTime, total: e.duration)
    }

    static func averageColor(_ image: UIImage) -> UIColor? {
        guard let cg = image.cgImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1,
                                  bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return UIColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255,
                       blue: CGFloat(px[2]) / 255, alpha: 1)
    }

    // MARK: 动作（全真）

    @objc private func playTapped() { poke(); PlaybackEngine.shared.togglePlayPause() }
    @objc private func prevTapped() { poke(); QueueManager.shared.playPrevious() }
    @objc private func nextTapped() { poke(); QueueManager.shared.playNext(manual: true) }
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

/// 04 磁吸游标＋码表：拖动吸附 0/25/50/75/100%，游标放大，
/// 时间读数当前加粗、总时长退后。
final class StoreProgressView: UIView {
    var onSeek: ((Double) -> Void)?
    var onScrubbing: ((Bool) -> Void)?
    var thinMode = false { didSet { timeRow.isHidden = thinMode } }
    var accentOnly = false

    private let trackView = UIView()
    private let fillView = UIView()
    private let knob = UIView()
    private let curLabel = UILabel()
    private let totLabel = UILabel()
    private let timeRow = UIStackView()
    private var fraction: Double = 0
    private var scrubbing = false
    private var fillWidth: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)
        trackView.backgroundColor = UIColor.white.withAlphaComponent(0.18)
        trackView.layer.cornerRadius = 2
        fillView.layer.cornerRadius = 2
        knob.backgroundColor = .white
        knob.layer.cornerRadius = 6
        knob.layer.shadowColor = UIColor.systemPurple.cgColor
        knob.layer.shadowOpacity = 0.8; knob.layer.shadowRadius = 6
        knob.layer.shadowOffset = .zero
        [trackView, fillView, knob].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            addSubview($0)
        }
        curLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .bold)
        curLabel.textColor = .white
        totLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        totLabel.textColor = UIColor.white.withAlphaComponent(0.5)
        timeRow.axis = .horizontal
        timeRow.distribution = .equalSpacing
        timeRow.translatesAutoresizingMaskIntoConstraints = false
        timeRow.addArrangedSubview(curLabel)
        timeRow.addArrangedSubview(totLabel)
        addSubview(timeRow)
        fillWidth = fillView.widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            trackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            trackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            trackView.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -8),
            trackView.heightAnchor.constraint(equalToConstant: 4),
            fillView.leadingAnchor.constraint(equalTo: leadingAnchor),
            fillView.centerYAnchor.constraint(equalTo: trackView.centerYAnchor),
            fillView.heightAnchor.constraint(equalToConstant: 4),
            fillWidth,
            knob.widthAnchor.constraint(equalToConstant: 12),
            knob.heightAnchor.constraint(equalToConstant: 12),
            knob.centerYAnchor.constraint(equalTo: trackView.centerYAnchor),
            timeRow.leadingAnchor.constraint(equalTo: leadingAnchor),
            timeRow.trailingAnchor.constraint(equalTo: trailingAnchor),
            timeRow.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        addGestureRecognizer(pan)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        addGestureRecognizer(tap)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        if thinMode {
            trackView.center.y = bounds.midY
            fillView.center.y = bounds.midY
            knob.center.y = bounds.midY
        }
        applyFraction()
        let grad = CAGradientLayer()
        grad.colors = [UIColor.systemIndigo.cgColor, UIColor.systemPurple.cgColor]
        grad.startPoint = CGPoint(x: 0, y: 0.5); grad.endPoint = CGPoint(x: 1, y: 0.5)
        grad.frame = fillView.bounds
        grad.cornerRadius = 2
        fillView.layer.sublayers?.forEach { $0.removeFromSuperlayer() }
        fillView.layer.addSublayer(grad)
        knob.isHidden = thinMode
        trackView.alpha = accentOnly ? 0.35 : 1
    }

    private func applyFraction() {
        let w = bounds.width
        fillWidth.constant = w * CGFloat(min(max(fraction, 0), 1))
        knob.center.x = w * CGFloat(min(max(fraction, 0), 1))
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
        for snap in [0.0, 0.25, 0.5, 0.75, 1.0] where abs(f - snap) < 0.03 {
            f = snap
        }
        return f
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began:
            scrubbing = true; onScrubbing?(true)
            UIView.animate(withDuration: 0.2) {
                self.knob.transform = CGAffineTransform(scaleX: 1.5, y: 1.5)
                self.trackView.transform = CGAffineTransform(scaleX: 1, y: 1.8)
            }
            fallthrough
        case .changed:
            fraction = fractionAt(g.location(in: self).x)
            applyFraction()
        case .ended, .cancelled:
            scrubbing = false; onScrubbing?(false)
            UIView.animate(withDuration: 0.35, delay: 0,
                           usingSpringWithDamping: 0.6, initialSpringVelocity: 0.4) {
                self.knob.transform = .identity
                self.trackView.transform = .identity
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

/// 长按选台：四款小预览 + 名称 + 当前高亮，点选流体形变换台。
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
        view.backgroundColor = UIColor(white: 0.07, alpha: 1)
        let title = UILabel()
        title.text = "播放台样式"
        title.font = .systemFont(ofSize: 20, weight: .bold)
        title.textColor = .white
        title.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(title)
        let grid = UIStackView()
        grid.axis = .vertical; grid.spacing = 12
        grid.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(grid)
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            title.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor,
                                       constant: 18),
            grid.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            grid.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            grid.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 16),
        ])
        for i in 0..<4 {
            let row = UIStackView()
            row.axis = .horizontal; row.spacing = 14; row.alignment = .center
            row.translatesAutoresizingMaskIntoConstraints = false
            let preview = Self.preview(style: i)
            let name = UILabel()
            name.text = StorePrefs.styleNames[i]
            name.font = .systemFont(ofSize: 16, weight: .semibold)
            name.textColor = .white
            let check = UIImageView(image: UIImage(
                systemName: i == current ? "checkmark.circle.fill" : "circle"))
            check.tintColor = i == current ? .systemPurple
                : UIColor.white.withAlphaComponent(0.3)
            row.addArrangedSubview(preview)
            row.addArrangedSubview(name)
            row.addArrangedSubview(UIView())
            row.addArrangedSubview(check)
            let card = UIView()
            card.backgroundColor = UIColor.white.withAlphaComponent(
                i == current ? 0.14 : 0.06)
            card.layer.cornerRadius = 16
            card.layer.borderWidth = i == current ? 1.5 : 0
            card.layer.borderColor = UIColor.systemPurple.cgColor
            card.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(row)
            NSLayoutConstraint.activate([
                row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
                row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
                row.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
                row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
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

    private static func preview(style: Int) -> UIView {
        let v = UIView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalToConstant: 84).isActive = true
        v.heightAnchor.constraint(equalToConstant: 44).isActive = true
        v.backgroundColor = UIColor(white: 0.16, alpha: 1)
        v.layer.cornerRadius = style == 3 ? 6 : 22
        if style == 1 {
            v.layer.borderWidth = 1.5
            v.layer.borderColor = UIColor.systemPurple.cgColor
        }
        let dot = UIView()
        dot.backgroundColor = style == 2 ? .black : UIColor.systemIndigo
        dot.layer.cornerRadius = style == 2 ? 14 : 10
        if style == 2 {
            dot.layer.borderWidth = 3
            dot.layer.borderColor = UIColor.white.withAlphaComponent(0.5).cgColor
        }
        dot.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(dot)
        let line = UIView()
        line.backgroundColor = UIColor.white.withAlphaComponent(0.55)
        line.layer.cornerRadius = 2
        line.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(line)
        NSLayoutConstraint.activate([
            dot.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 8),
            dot.centerYAnchor.constraint(equalTo: v.centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: style == 2 ? 28 : 20),
            dot.heightAnchor.constraint(equalToConstant: style == 2 ? 28 : 20),
            line.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 8),
            line.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -10),
            line.centerYAnchor.constraint(equalTo: v.centerYAnchor),
            line.heightAnchor.constraint(equalToConstant: style == 3 ? 2 : 5),
        ])
        return v
    }
}
#endif
