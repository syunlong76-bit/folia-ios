#if STORE_EDITION
import UIKit
import AVFoundation
import AVKit
import Combine

/// 商店版播放台偏好（v4 三款）：样式 + 自动隐藏，UserDefaults
/// 持久化，变更广播供墙面/舞台两台与设置页同步。旧四款存量
/// 值钳到 0...2（旧 3 极简细线台落新 3 细线）。
enum StorePrefs {
    static let changed = Notification.Name("StorePrefsChanged14")
    private static func post() {
        NotificationCenter.default.post(name: changed, object: nil)
    }
    static var deckStyle: Int {
        get { min(max(UserDefaults.standard.integer(
            forKey: "store.deckStyle"), 0), 2) }
        set { UserDefaults.standard.set(min(max(newValue, 0), 2),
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
    static let styleNames = ["原生静默", "唱片店", "细线"]
    static let styleDescs = ["大封面居中，信息左对齐",
                             "左封面右信息，编辑排版",
                             "小封面大字标题，发丝线分隔"]
}

/// v4 三款播放台（Miller 2026-12-11 审样板 v4 三款都过，替换
/// v1.4 四款）。铁律：界面无色、封面有色；氛围光只许顶部淡
/// 层（封面平均色 ≤16% 不透明、径向衰减）。数值构图按样板
/// dock-v4.html：毛玻璃底、0.5 发丝边、展开内边距 22/18、
/// 字阶 19/15/12.5、进度 4 轨道白填充、控制三键居中播放键
/// 64、次级行 44 细线图标。
///
/// 收起态（Miller 追加定版）：与系统 Home Indicator 同尺寸
/// 细条（134×5、圆角 2.5），带播放进度填充；容器高 24 供
/// 点按热区，细条居中。宿主把台底锚在安全区底边上方 6pt，
/// 细条恒在 Home Indicator 上方、不重叠。点细条展开，展开
/// 态点非控件区/下滑收回细条，5 秒无操作自动收（设置可关）。
/// 长按任意形态弹三款选择 sheet。横屏展开态左右分栏
/// （封面左、信息与控制右），竖屏纵向排布。
final class StorePlayerDeckView: UIView, UIGestureRecognizerDelegate {

    var onLyricsTapped: (() -> Void)?

    private enum Form { case thin, expanded }
    private var form: Form = .thin
    private var style: Int { StorePrefs.deckStyle }
    private var landscape = false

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
    private var coverTitleLabel: UILabel?
    private var coverAlbumLabel: UILabel?
    private var titleLabel: UILabel?
    private var artistLabel: UILabel?
    private var albumLabel: UILabel?
    private var playButton: UIButton?
    private var likeButton: UIButton?
    private var progress: StoreProgressView?
    private var thinFill: UIView?
    private var thinFillWidth: NSLayoutConstraint?
    private var ambientColor = UIColor(white: 0.5, alpha: 1)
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
        blur.backgroundColor = UIColor(red: 28 / 255, green: 28 / 255,
                                       blue: 32 / 255, alpha: 0.72)
        blur.layer.borderWidth = 0.5
        blur.layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
        addSubview(blur)
        glowLayer.type = .radial
        glowLayer.startPoint = CGPoint(x: 0.5, y: 0)
        glowLayer.endPoint = CGPoint(x: 1, y: 0.6)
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
        // 封面异步到达必须刷台（v1.5 灰封面一环）。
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
        let radius: CGFloat = form == .thin ? 12 : (style == 2 ? 20 : 26)
        blur.layer.cornerRadius = radius
        layer.shadowPath = UIBezierPath(
            roundedRect: bounds, cornerRadius: radius).cgPath
        // 横竖屏切换重排（展开态分栏/纵向两套构图）。
        if let host = superview, host.bounds.width > 0 {
            let nowLandscape = host.bounds.width > host.bounds.height
            if nowLandscape != landscape {
                landscape = nowLandscape
                applyForm(animated: false)
            }
        }
        tickProgress()
    }

    // MARK: 形态与形变（流体弹簧、可打断）

    private func targetSize() -> (CGFloat, CGFloat) {
        let hostW = superview?.bounds.width ?? 390
        let hostH = superview?.bounds.height ?? 844
        if form == .thin { return (134, 24) }
        let wide = landscape ? min(hostW - 28, 680) : min(hostW - 28, 560)
        let cover = coverSide(hostH: hostH)
        let headH: CGFloat
        switch style {
        case 0: headH = landscape ? cover : cover + 20 + 62
        case 1: headH = landscape ? 118 + 16 + 62 : 118
        default: headH = landscape ? 52 + 16 + 66 : 66
        }
        // 内边距 22+18、grabber 13（横屏无）、进度区、控制、次级行
        let rest: CGFloat = 40 + (landscape ? 0 : 13)
            + (style == 1 ? 24 + 14 : 20) + 44 + 10 + 64 + 14 + 44
            + (style == 2 ? 8 : 0)
        let h = landscape ? max(headH, rest - 40) + 40 : headH + rest
        return (wide, min(h, hostH * 0.92))
    }

    private func coverSide(hostH: CGFloat) -> CGFloat {
        switch style {
        case 0: return landscape ? 196 : min(248, hostH * 0.30)
        case 1: return 118
        default: return 52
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
        form = expanded ? .expanded : .thin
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

    // MARK: 手势（点按展开/收回、长按选台、下滑收回）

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

    // MARK: 内容重建（三款构图，样板 v4 数值）

    private func rebuild(animated: Bool) {
        content.subviews.forEach { $0.removeFromSuperview() }
        coverView = nil; coverTitleLabel = nil; coverAlbumLabel = nil
        titleLabel = nil; artistLabel = nil; albumLabel = nil
        playButton = nil; likeButton = nil; progress = nil
        thinFill = nil; thinFillWidth = nil
        blur.isHidden = form == .thin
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

    /// 收起细条：134×5 与 Home Indicator 同尺寸，轨道白 28%、
    /// 进度填充白 92%，容器 24 高供点按（细条垂直居中）。
    private func buildThin() {
        let track = UIView()
        track.backgroundColor = UIColor.white.withAlphaComponent(0.28)
        track.layer.cornerRadius = 2.5
        track.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(track)
        let fill = UIView()
        fill.backgroundColor = UIColor.white.withAlphaComponent(0.92)
        fill.layer.cornerRadius = 2.5
        fill.translatesAutoresizingMaskIntoConstraints = false
        track.addSubview(fill)
        thinFill = fill
        thinFillWidth = fill.widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            track.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            track.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            track.widthAnchor.constraint(equalToConstant: 134),
            track.heightAnchor.constraint(equalToConstant: 5),
            fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            fill.topAnchor.constraint(equalTo: track.topAnchor),
            fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),
            thinFillWidth!,
        ])
    }

    private func label(_ size: CGFloat, _ weight: UIFont.Weight,
                       _ alpha: CGFloat = 1) -> UILabel {
        let l = UILabel()
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = UIColor.white.withAlphaComponent(alpha)
        l.lineBreakMode = .byTruncatingTail
        l.translatesAutoresizingMaskIntoConstraints = false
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
        b.translatesAutoresizingMaskIntoConstraints = false
        b.addTarget(self, action: action, for: .touchUpInside)
        b.addTarget(self, action: #selector(pressDown(_:)), for: .touchDown)
        b.addTarget(self, action: #selector(pressUp(_:)),
                    for: [.touchUpInside, .touchUpOutside, .touchCancel])
        return b
    }

    @objc private func pressDown(_ b: UIButton) {
        UIView.animate(withDuration: 0.16) {
            b.transform = CGAffineTransform(scaleX: 0.93, y: 0.93) }
    }
    @objc private func pressUp(_ b: UIButton) {
        UIView.animate(withDuration: 0.4, delay: 0,
                       usingSpringWithDamping: 0.55, initialSpringVelocity: 0.6) {
            b.transform = .identity }
        poke()
    }

    private func makeCover(_ side: CGFloat, radius: CGFloat) -> UIImageView {
        let iv = UIImageView()
        iv.contentMode = .scaleAspectFill
        iv.clipsToBounds = true
        iv.layer.cornerRadius = radius
        iv.backgroundColor = UIColor(white: 1, alpha: 0.08)
        iv.translatesAutoresizingMaskIntoConstraints = false
        iv.widthAnchor.constraint(equalToConstant: side).isActive = true
        iv.heightAnchor.constraint(equalToConstant: side).isActive = true
        iv.layer.shadowColor = UIColor.black.cgColor
        iv.layer.shadowOpacity = 0.5
        iv.layer.shadowRadius = 22
        iv.layer.shadowOffset = CGSize(width: 0, height: 8)
        coverView = iv
        return iv
    }

    private func metaStack() -> UIStackView {
        let title = label(style == 2 ? 24 : 19, .bold)
        let artist = label(15, .regular, 0.62)
        let album = label(12.5, .regular, 0.38)
        titleLabel = title; artistLabel = artist; albumLabel = album
        let stack = UIStackView(arrangedSubviews: [title, artist, album])
        stack.axis = .vertical
        stack.spacing = 2
        stack.alignment = .leading
        return stack
    }

    private func hairline() -> UIView {
        let v = UIView()
        v.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        v.translatesAutoresizingMaskIntoConstraints = false
        v.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        return v
    }

    private func buildExpanded() {
        let hostH = superview?.bounds.height ?? 844
        let side = coverSide(hostH: hostH)
        let cover = makeCover(side, radius: style == 2 ? 8 : 12)
        let meta = metaStack()

        // 头部构图按款
        let head: UIView
        switch style {
        case 0:
            // 大封面居中（封面内叠专辑/歌名）＋信息左对齐
            let covAlbum = label(10, .semibold, 0.9)
            let covTitle = label(17, .semibold)
            coverAlbumLabel = covAlbum; coverTitleLabel = covTitle
            cover.addSubview(covAlbum)
            cover.addSubview(covTitle)
            NSLayoutConstraint.activate([
                covAlbum.leadingAnchor.constraint(
                    equalTo: cover.leadingAnchor, constant: 16),
                covAlbum.bottomAnchor.constraint(
                    equalTo: covTitle.topAnchor, constant: -2),
                covTitle.leadingAnchor.constraint(
                    equalTo: cover.leadingAnchor, constant: 16),
                covTitle.trailingAnchor.constraint(
                    lessThanOrEqualTo: cover.trailingAnchor, constant: -16),
                covTitle.bottomAnchor.constraint(
                    equalTo: cover.bottomAnchor, constant: -14),
            ])
            if landscape {
                head = cover
            } else {
                let coverWrap = UIView()
                coverWrap.addSubview(cover)
                NSLayoutConstraint.activate([
                    cover.centerXAnchor.constraint(
                        equalTo: coverWrap.centerXAnchor),
                    cover.topAnchor.constraint(equalTo: coverWrap.topAnchor),
                    cover.bottomAnchor.constraint(
                        equalTo: coverWrap.bottomAnchor),
                ])
                let stack = UIStackView(arrangedSubviews: [coverWrap, meta])
                stack.axis = .vertical
                stack.spacing = 20
                stack.alignment = .fill
                head = stack
            }
        case 1:
            // 左封面右信息，编辑排版
            let stack = UIStackView(arrangedSubviews: [cover, meta])
            stack.axis = landscape ? .vertical : .horizontal
            stack.spacing = landscape ? 16 : 18
            stack.alignment = landscape ? .leading : .center
            head = stack
        default:
            // 小封面＋大字标题
            let stack = UIStackView(arrangedSubviews: [cover, meta])
            stack.axis = landscape ? .vertical : .horizontal
            stack.spacing = landscape ? 16 : 14
            stack.alignment = landscape ? .leading : .center
            head = stack
        }

        // 进度（唱片店款上方发丝线）
        let prog = StoreProgressView()
        prog.translatesAutoresizingMaskIntoConstraints = false
        prog.heightAnchor.constraint(equalToConstant: 44).isActive = true
        prog.onSeek = { [weak self] fraction in
            self?.poke()
            let e = PlaybackEngine.shared
            if e.duration > 0 { e.seek(to: fraction * e.duration) }
        }
        prog.onScrubbing = { [weak self] scrubbing in
            if scrubbing { self?.idleWork?.cancel() } else { self?.poke() }
        }
        progress = prog
        let progBlock = UIStackView()
        progBlock.axis = .vertical
        progBlock.spacing = 14
        if style == 1 { progBlock.addArrangedSubview(hairline()) }
        progBlock.addArrangedSubview(prog)

        // 控制三键居中，播放键 64 无底盘
        let prev = iconButton("backward.fill", 32, action: #selector(prevTapped))
        let play = iconButton("play.fill", 44, action: #selector(playTapped))
        let next = iconButton("forward.fill", 32, action: #selector(nextTapped))
        playButton = play
        for (b, s) in [(prev, 52), (play, 64), (next, 52)] {
            b.widthAnchor.constraint(equalToConstant: CGFloat(s)).isActive = true
            b.heightAnchor.constraint(equalToConstant: CGFloat(s)).isActive = true
        }
        let ctrl = UIStackView(arrangedSubviews: [prev, play, next])
        ctrl.axis = .horizontal
        ctrl.spacing = 34
        ctrl.alignment = .center

        // 次级行：喜欢/AirPlay/歌词/队列，细线图标退后
        let like = iconButton("heart", 21, action: #selector(likeTapped))
        like.tintColor = UIColor.white.withAlphaComponent(0.62)
        likeButton = like
        let air = AVRoutePickerView()
        air.tintColor = UIColor.white.withAlphaComponent(0.62)
        air.activeTintColor = .white
        air.translatesAutoresizingMaskIntoConstraints = false
        let lyric = iconButton("text.quote", 21, action: #selector(lyricTapped))
        lyric.tintColor = UIColor.white.withAlphaComponent(0.62)
        let queue = iconButton("list.bullet", 21, action: #selector(queueTapped))
        queue.tintColor = UIColor.white.withAlphaComponent(0.62)
        for b in [like, lyric, queue] {
            b.widthAnchor.constraint(equalToConstant: 44).isActive = true
            b.heightAnchor.constraint(equalToConstant: 44).isActive = true
        }
        air.widthAnchor.constraint(equalToConstant: 44).isActive = true
        air.heightAnchor.constraint(equalToConstant: 44).isActive = true
        let rowInner = UIStackView(arrangedSubviews: [like, air, lyric, queue])
        rowInner.axis = .horizontal
        rowInner.distribution = .equalSpacing
        let rowBlock = UIStackView()
        rowBlock.axis = .vertical
        rowBlock.spacing = 8
        if style == 2 { rowBlock.addArrangedSubview(hairline()) }
        rowBlock.addArrangedSubview(rowInner)

        // 右列（横屏）/ 纵向全列（竖屏）
        let right = UIStackView()
        right.axis = .vertical
        right.spacing = 0
        if landscape && style == 0 {
            right.addArrangedSubview(meta)
            right.setCustomSpacing(20, after: meta)
        }
        right.addArrangedSubview(progBlock)
        right.setCustomSpacing(10, after: progBlock)
        let ctrlSpacerL = UIView(); let ctrlSpacerR = UIView()
        let ctrlWrap = UIStackView(
            arrangedSubviews: [ctrlSpacerL, ctrl, ctrlSpacerR])
        ctrlWrap.axis = .horizontal
        ctrlWrap.alignment = .center
        ctrlSpacerL.widthAnchor.constraint(
            equalTo: ctrlSpacerR.widthAnchor).isActive = true
        right.addArrangedSubview(ctrlWrap)
        right.setCustomSpacing(14, after: ctrlWrap)
        right.addArrangedSubview(rowBlock)

        if landscape {
            let cols = UIStackView(arrangedSubviews: [head, right])
            cols.axis = .horizontal
            cols.spacing = 26
            cols.alignment = .center
            cols.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(cols)
            NSLayoutConstraint.activate([
                cols.leadingAnchor.constraint(
                    equalTo: content.leadingAnchor, constant: 22),
                cols.trailingAnchor.constraint(
                    equalTo: content.trailingAnchor, constant: -22),
                cols.topAnchor.constraint(
                    equalTo: content.topAnchor, constant: 22),
                cols.bottomAnchor.constraint(
                    equalTo: content.bottomAnchor, constant: -18),
            ])
        } else {
            let grab = UIView()
            grab.backgroundColor = UIColor.white.withAlphaComponent(0.28)
            grab.layer.cornerRadius = 2.5
            grab.translatesAutoresizingMaskIntoConstraints = false
            grab.widthAnchor.constraint(equalToConstant: 36).isActive = true
            grab.heightAnchor.constraint(equalToConstant: 5).isActive = true
            let grabWrap = UIView()
            grabWrap.addSubview(grab)
            NSLayoutConstraint.activate([
                grab.centerXAnchor.constraint(equalTo: grabWrap.centerXAnchor),
                grab.topAnchor.constraint(equalTo: grabWrap.topAnchor),
                grab.bottomAnchor.constraint(equalTo: grabWrap.bottomAnchor),
            ])
            let col = UIStackView(arrangedSubviews: [grabWrap, head, right])
            col.axis = .vertical
            col.spacing = 0
            col.setCustomSpacing(16, after: grabWrap)
            col.setCustomSpacing(style == 1 ? 24 : 20, after: head)
            col.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(col)
            NSLayoutConstraint.activate([
                col.leadingAnchor.constraint(
                    equalTo: content.leadingAnchor, constant: 22),
                col.trailingAnchor.constraint(
                    equalTo: content.trailingAnchor, constant: -22),
                col.topAnchor.constraint(
                    equalTo: content.topAnchor, constant: 14),
                col.bottomAnchor.constraint(
                    equalTo: content.bottomAnchor, constant: -18),
            ])
        }
    }

    // MARK: 刷新

    private func refresh(trackChanged: Bool) {
        let e = PlaybackEngine.shared
        let track = e.currentTrack
        isHidden = track == nil
        titleLabel?.text = track?.title ?? "未在播放"
        artistLabel?.text = track?.artist ?? ""
        if style == 1 {
            let albumText = (track?.album ?? "").uppercased()
            albumLabel?.attributedText = NSAttributedString(
                string: albumText,
                attributes: [.kern: 1.75,
                             .font: UIFont.systemFont(ofSize: 12.5),
                             .foregroundColor: UIColor.white
                                .withAlphaComponent(0.38)])
        } else {
            albumLabel?.text = track?.album ?? ""
        }
        coverTitleLabel?.text = track?.title ?? ""
        coverAlbumLabel?.attributedText = NSAttributedString(
            string: (track?.album ?? "").uppercased(),
            attributes: [.kern: 2.2,
                         .font: UIFont.systemFont(ofSize: 10, weight: .semibold),
                         .foregroundColor: UIColor.white
                            .withAlphaComponent(0.9)])
        coverView?.image = e.currentArtwork
        if trackChanged, track?.id != lastTrackId {
            lastTrackId = track?.id
            poke()
        }
        if let art = e.currentArtwork {
            ambientColor = Self.averageColor(art) ?? ambientColor
        }
        // 氛围光只许顶部淡层（≤16%）
        glowLayer.colors = [ambientColor.withAlphaComponent(0.16).cgColor,
                            UIColor.clear.cgColor]
        glowLayer.locations = [0, 0.6]
        let playing = e.isPlaying
        playButton?.setImage(UIImage(
            systemName: playing ? "pause.fill" : "play.fill",
            withConfiguration: UIImage.SymbolConfiguration(
                pointSize: 44, weight: .regular)), for: .normal)
        if let id = track?.id {
            let liked = LikesStore.shared.isLiked(id)
            likeButton?.setImage(UIImage(
                systemName: liked ? "heart.fill" : "heart",
                withConfiguration: UIImage.SymbolConfiguration(
                    pointSize: 21, weight: .regular)), for: .normal)
            likeButton?.tintColor = liked
                ? UIColor(red: 1, green: 0x5c / 255, blue: 0x7a / 255, alpha: 1)
                : UIColor.white.withAlphaComponent(0.62)
        }
        tickProgress()
    }

    private func tickProgress() {
        let e = PlaybackEngine.shared
        let fraction = e.duration > 0 ? e.currentTime / e.duration : 0
        progress?.setFraction(fraction, current: e.currentTime,
                              total: e.duration)
        thinFillWidth?.constant = 134 * CGFloat(min(max(fraction, 0), 1))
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

/// 进度：4 轨道、白 92% 填充、13 游标；拖动磁吸
/// 0/25/50/75/100%，轨道变粗游标放大；时间读数当前
/// semibold 次级色、总时长退后（样板 v4）。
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
    private var fillWidth: NSLayoutConstraint!
    private var knobCenterX: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)
        trackView.backgroundColor = UIColor.white.withAlphaComponent(0.18)
        trackView.layer.cornerRadius = 2
        fillView.backgroundColor = UIColor.white.withAlphaComponent(0.92)
        fillView.layer.cornerRadius = 2
        knob.backgroundColor = .white
        knob.layer.cornerRadius = 6.5
        knob.layer.shadowColor = UIColor.black.cgColor
        knob.layer.shadowOpacity = 0.4; knob.layer.shadowRadius = 3
        knob.layer.shadowOffset = CGSize(width: 0, height: 1)
        [trackView, fillView, knob].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            addSubview($0)
        }
        curLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        curLabel.textColor = UIColor.white.withAlphaComponent(0.62)
        totLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        totLabel.textColor = UIColor.white.withAlphaComponent(0.38)
        [curLabel, totLabel].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            addSubview($0)
        }
        fillWidth = fillView.widthAnchor.constraint(equalToConstant: 0)
        knobCenterX = knob.centerXAnchor.constraint(equalTo: leadingAnchor)
        NSLayoutConstraint.activate([
            trackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            trackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            trackView.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            trackView.heightAnchor.constraint(equalToConstant: 4),
            fillView.leadingAnchor.constraint(equalTo: leadingAnchor),
            fillView.centerYAnchor.constraint(equalTo: trackView.centerYAnchor),
            fillView.heightAnchor.constraint(equalToConstant: 4),
            fillWidth,
            knob.widthAnchor.constraint(equalToConstant: 13),
            knob.heightAnchor.constraint(equalToConstant: 13),
            knob.centerYAnchor.constraint(equalTo: trackView.centerYAnchor),
            knobCenterX,
            curLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            curLabel.topAnchor.constraint(
                equalTo: trackView.bottomAnchor, constant: 8),
            totLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            totLabel.topAnchor.constraint(
                equalTo: trackView.bottomAnchor, constant: 8),
        ])
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        addGestureRecognizer(pan)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        addGestureRecognizer(tap)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        applyFraction()
    }

    private func applyFraction() {
        let w = bounds.width
        let f = CGFloat(min(max(fraction, 0), 1))
        fillWidth.constant = w * f
        knobCenterX.constant = w * f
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
        for snap in [0.0, 0.25, 0.5, 0.75, 1.0] where abs(f - snap) < 0.02 {
            f = snap
        }
        return f
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began:
            scrubbing = true; onScrubbing?(true)
            UIView.animate(withDuration: 0.2) {
                self.knob.transform = CGAffineTransform(scaleX: 1.46, y: 1.46)
                self.trackView.transform = CGAffineTransform(scaleX: 1, y: 1.75)
                self.fillView.transform = CGAffineTransform(scaleX: 1, y: 1.75)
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
                self.trackView.transform = .identity
                self.fillView.transform = .identity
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

/// 长按选台：三款名称＋说明＋当前高亮，点选流体形变换台。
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
        view.backgroundColor = UIColor(red: 30 / 255, green: 30 / 255,
                                       blue: 36 / 255, alpha: 0.98)
        let grab = UIView()
        grab.backgroundColor = UIColor.white.withAlphaComponent(0.28)
        grab.layer.cornerRadius = 2.5
        grab.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(grab)
        let title = UILabel()
        title.text = "播放台样式"
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.textColor = UIColor.white.withAlphaComponent(0.62)
        title.textAlignment = .center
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
            title.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            title.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            title.topAnchor.constraint(equalTo: grab.bottomAnchor, constant: 12),
            grid.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            grid.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18),
            grid.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 14),
        ])
        for i in 0..<3 {
            let preview = UIView()
            preview.translatesAutoresizingMaskIntoConstraints = false
            preview.widthAnchor.constraint(equalToConstant: 52).isActive = true
            preview.heightAnchor.constraint(equalToConstant: 34).isActive = true
            preview.backgroundColor = UIColor.white.withAlphaComponent(0.1)
            preview.layer.cornerRadius = 10
            preview.layer.borderWidth = 0.5
            preview.layer.borderColor = UIColor.white
                .withAlphaComponent(0.14).cgColor
            let dot = UIView()
            dot.backgroundColor = UIColor.white.withAlphaComponent(0.55)
            dot.layer.cornerRadius = i == 0 ? 5 : (i == 1 ? 3 : 2)
            dot.translatesAutoresizingMaskIntoConstraints = false
            preview.addSubview(dot)
            NSLayoutConstraint.activate([
                dot.leadingAnchor.constraint(
                    equalTo: preview.leadingAnchor, constant: 7),
                dot.topAnchor.constraint(
                    equalTo: preview.topAnchor, constant: 7),
                dot.widthAnchor.constraint(
                    equalToConstant: i == 0 ? 20 : (i == 1 ? 14 : 10)),
                dot.heightAnchor.constraint(
                    equalToConstant: i == 0 ? 20 : (i == 1 ? 14 : 10)),
            ])
            let name = UILabel()
            name.text = StorePrefs.styleNames[i]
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
                i == current ? 0.07 : 0)
            card.layer.cornerRadius = 16
            card.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(row)
            NSLayoutConstraint.activate([
                row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
                row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
                row.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
                row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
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
