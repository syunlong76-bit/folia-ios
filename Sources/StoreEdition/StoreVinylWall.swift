#if STORE_EDITION
import UIKit
import Combine

/// 黑胶墙主题（v1.11，蓝本 virelai-shelf-v16 验收版）：
/// 上半播放台（封套＋真黑胶盘面＋唱臂，歌名艺人保留），
/// 下半实体店唱片箱横滑翻盒、吸附选中、上下同步；点选
/// 或上滑飞台起播（宿主 seamOpenEntry 同通路）。喜欢/加号
/// 不做（Miller 令先撤），无文字标签堆叠。
final class StoreVinylWallView: UIView, UIScrollViewDelegate {

    struct Item: Equatable {
        let index: Int
        let title: String
        let artist: String
        let picUrl: String?
    }
    var onBack: ((Int, UIImage?) -> Void)?
    var onPlay: ((Int) -> Void)?
    var onAlbum: ((Int, UIImage?, CGRect) -> Void)?
    @objc private func sleeveHeld(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began, items.indices.contains(selected) {
            Breadcrumbs.log("store.vinyl.sleeve.begin")
            onAlbum?(items[selected].index, sleeve.image, sleeve.convert(sleeve.bounds,to:nil))
        } else if gesture.state == .failed || gesture.state == .cancelled {
            Breadcrumbs.log("store.vinyl.sleeve.cancel")
        }
    }

    private var items: [Item] = []
    private var selected = 0
    private let bg = CAGradientLayer()
    private let artistLabel = UILabel()
    private let titleLabel = UILabel()
    private let sleeve = UIImageView()
    private let sleeveSpine = UIView()
    private let disc = StoreVinylDiscView()
    private let arm = StoreTonearmView()
    private let playButton = UIButton(type: .system)
    private let barTitle = UILabel()
    private let barTime = UILabel()
    private let barTrack = UIView()
    private let barFill = UIView()
    private let crate = UIScrollView()
    private var cards: [StoreVinylCardView] = []
    private var cancellables = Set<AnyCancellable>()
    private var tick: Timer?
    private var stageIndex = 0
    private var generation = 0
    private var requests: [UUID: URLSessionDataTask] = [:]
    private let imageCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 16 * 1024 * 1024
        cache.countLimit = 64
        return cache
    }()

    override var isHidden: Bool {
        didSet {
            guard oldValue != isHidden else { return }
            refreshCards()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        bg.colors = [UIColor(red: 0.92, green: 0.87, blue: 0.76, alpha: 1).cgColor,
                     UIColor(red: 0.85, green: 0.78, blue: 0.65, alpha: 1).cgColor,
                     UIColor(red: 0.32, green: 0.25, blue: 0.19, alpha: 1).cgColor]
        bg.locations = [0, 0.55, 1]
        layer.addSublayer(bg)
        artistLabel.font = .systemFont(ofSize: 13)
        artistLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        titleLabel.font = .systemFont(ofSize: 31, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.lineBreakMode = .byTruncatingTail
        sleeve.contentMode = .scaleAspectFill
        sleeve.clipsToBounds = true
        sleeve.layer.cornerRadius = 4
        sleeve.layer.shadowColor = UIColor.black.cgColor
        sleeve.layer.shadowOpacity = 0.35
        sleeve.layer.shadowRadius = 16
        sleeve.layer.shadowOffset = CGSize(width: 0, height: 8)
        sleeveSpine.backgroundColor = UIColor.black.withAlphaComponent(0.18)
        playButton.backgroundColor = UIColor(red: 0.96, green: 0.93,
                                             blue: 0.88, alpha: 1)
        playButton.tintColor = UIColor(red: 0.15, green: 0.13, blue: 0.11, alpha: 1)
        playButton.layer.cornerRadius = 26
        playButton.addTarget(self, action: #selector(playTapped),
                             for: .touchUpInside)
        barTitle.font = .systemFont(ofSize: 15, weight: .semibold)
        barTitle.textColor = .white
        barTitle.lineBreakMode = .byTruncatingTail
        barTime.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        barTime.textColor = UIColor.white.withAlphaComponent(0.8)
        barTrack.backgroundColor = UIColor.white.withAlphaComponent(0.25)
        barTrack.layer.cornerRadius = 1.25
        barFill.backgroundColor = .white
        barFill.layer.cornerRadius = 1.25
        sleeve.isUserInteractionEnabled = true
        let hold = UILongPressGestureRecognizer(target:self,action:#selector(sleeveHeld))
        let tap = UITapGestureRecognizer(target:self,action:#selector(stageTapped))
        tap.require(toFail:hold)
        sleeve.addGestureRecognizer(hold)
        sleeve.addGestureRecognizer(tap)
        crate.showsHorizontalScrollIndicator = false
        crate.decelerationRate = .fast
        crate.delegate = self
        [disc, sleeve, sleeveSpine, arm, artistLabel, titleLabel,
         playButton, barTitle, barTime, barTrack, barFill, crate]
            .forEach { addSubview($0) }
        let engine = PlaybackEngine.shared
        engine.$isPlaying.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncBar() }
            .store(in: &cancellables)
        engine.$currentTrack.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncBar() }
            .store(in: &cancellables)
        tick = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) {
            [weak self] _ in self?.syncBar()
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    deinit { tick?.invalidate() }

    func setItems(_ newItems: [Item]) {
        guard newItems != items else { return }
        items = newItems
        selected = min(2, max(items.count - 1, 0))
        stageIndex = selected
        refreshCards()
    }

    private func refreshCards() {
        generation += 1
        let batch = generation
        let cancelled = requests.count
        requests.values.forEach { $0.cancel() }
        requests.removeAll()
        imageCache.removeAllObjects()
        cards.forEach { $0.removeFromSuperview() }
        cards.removeAll()
        sleeve.image = nil
        disc.centerImage = nil
        defer {
            Breadcrumbs.log("store.mem vinyl=\(isHidden ? 0 : 1) items=\(items.count)"
                + " cards=\(cards.count) requests=\(requests.count) cancelled=\(cancelled)"
                + " cacheLimitBytes=\(imageCache.totalCostLimit)")
        }
        guard !isHidden else { return }
        cards = items.enumerated().map { i, item in
            let card = StoreVinylCardView()
            card.configure(title: item.title, seed: item.index)
            loadImage(item.picUrl) { [weak self, weak card] img in
                guard card != nil else { return }
                if let image = img ?? StoreMediaCover.image(
                    albumTitle: item.title, artist: item.artist)
                    ?? StoreMediaCover.image(
                        songTitle: item.title, artist: item.artist) {
                    card?.setImage(image)
                } else {
                    Task { @MainActor [weak self, weak card] in
                        guard self?.generation == batch else { return }
                        let image = await AppleMusicService.shared
                            .catalogCover(title: item.title,
                                          artist: item.artist)
                        guard self?.generation == batch else { return }
                        card?.setImage(image)
                    }
                }
            }
            card.onAlbum = { [weak self] image, rect in self?.onAlbum?(item.index, image, rect) }
            card.onTap = { [weak self] in self?.cardTapped(i) }
            card.onSwipeUp = { [weak self] in self?.fly(i) }
            crate.addSubview(card)
            return card
        }
        setNeedsLayout()
        layoutIfNeeded()
        scrollToSelected(animated: false)
        syncStage()
        Breadcrumbs.log("store.vinylwall items=\(items.count)")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        bg.frame = bounds
        let landscape = bounds.width > bounds.height
        // v1.12 横屏适配：舞台收小左置、唱片箱底栏横滑，
        // 播放条不越界；竖屏同 v16 账、顶部让图标钮。
        let top = safeAreaInsets.top + (landscape ? 8 : 52)
        let titleX: CGFloat = landscape ? 64 : 20
        artistLabel.frame = CGRect(x: titleX, y: top,
                                   width: bounds.width - titleX - 70, height: 18)
        titleLabel.frame = CGRect(x: titleX, y: top + 18,
                                  width: bounds.width - titleX - 70, height: 40)
        let stageY = top + (landscape ? 58 : 66)
        let sleeveSide = landscape
            ? min(bounds.height * 0.44, 210)
            : min(bounds.width * 0.62, 246)
        let discSide = sleeveSide * 0.94
        if landscape {
            sleeve.frame = CGRect(x: 24, y: stageY,
                                  width: sleeveSide, height: sleeveSide)
            disc.frame = CGRect(x: 24 + sleeveSide * 0.72, y: stageY + 8,
                                width: discSide, height: discSide)
            arm.frame = CGRect(x: 24 + sleeveSide * 0.72 + discSide - 60,
                               y: stageY - 4, width: 64, height: 102)
        } else {
            disc.frame = CGRect(x: bounds.width - discSide - 14,
                                y: stageY + 8,
                                width: discSide, height: discSide)
            sleeve.frame = CGRect(x: 20, y: stageY,
                                  width: sleeveSide, height: sleeveSide)
            arm.frame = CGRect(x: bounds.width - 86, y: stageY - 6,
                               width: 74, height: 118)
        }
        sleeveSpine.frame = CGRect(x: sleeve.frame.maxX - 8, y: stageY,
                                   width: 8, height: sleeveSide)
        let barY = stageY + sleeveSide + (landscape ? 8 : 14)
        playButton.frame = CGRect(x: 16, y: barY, width: 52, height: 52)
        let barRight = landscape ? bounds.width * 0.58 : bounds.width - 16
        barTitle.frame = CGRect(x: 82, y: barY + 4,
                                width: max(barRight - 82, 80), height: 22)
        barTime.frame = CGRect(x: 82, y: barY + 28, width: 110, height: 16)
        barTrack.frame = CGRect(x: 150, y: barY + 35,
                                width: max(barRight - 150, 40), height: 2.5)
        syncBar()
        let crateY = landscape ? barY + 58 : barY + 62
        crate.frame = CGRect(x: 0, y: crateY, width: bounds.width,
                             height: max(bounds.height - crateY, 90))
        let cardW: CGFloat = landscape ? 150 : 252
        let step: CGFloat = landscape ? 118 : 196
        let inset = max((bounds.width - cardW) / 2, 0)
        for (i, card) in cards.enumerated() {
            card.frame = CGRect(x: inset + CGFloat(i) * step, y: 6,
                                width: cardW,
                                height: min(cardW, max(crate.bounds.height - 12, 60)))
        }
        crate.contentSize = CGSize(
            width: inset * 2 + CGFloat(max(cards.count - 1, 0)) * step + cardW,
            height: crate.bounds.height)
        updateCardTransforms()
    }

    private func loadImage(_ urlString: String?,
                           done: @escaping (UIImage?) -> Void) {
        // v1.12：本地 file:// 封面同放行（旧版只放 http(s)
        // 致黑胶墙整面粉彩占位）；无地址走 MediaPlayer 兜底
        // 由调用方按标题补。
        guard let urlString, let url = URL(string: urlString),
              url.isFileURL || url.scheme == "https" else {
            done(nil); return
        }
        let key = urlString as NSString
        if let cached = imageCache.object(forKey: key) { done(cached); return }
        let batch = generation
        let requestID = UUID()
        let task = URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            let image = data.flatMap { UIImage(data: $0) }
            DispatchQueue.main.async {
                guard let self, self.generation == batch, !self.isHidden else { return }
                self.requests.removeValue(forKey: requestID)
                if let image, let cg = image.cgImage {
                    let cost = cg.bytesPerRow * cg.height
                    if cost <= self.imageCache.totalCostLimit {
                        self.imageCache.setObject(image, forKey: urlString as NSString, cost: cost)
                    }
                }
                done(image)
            }
        }
        requests[requestID] = task
        task.resume()
    }

    private func syncStage() {
        guard !isHidden, items.indices.contains(stageIndex) else { return }
        let batch = generation
        let item = items[stageIndex]
        titleLabel.text = item.title
        artistLabel.text = item.artist
        sleeve.image = nil
        sleeve.backgroundColor = StoreVinylCardView.pastel(seed: item.index)
        loadImage(item.picUrl) { [weak self] img in
            guard let self, self.generation == batch, self.items.indices.contains(self.stageIndex),
                  self.items[self.stageIndex].index == item.index else { return }
            let image = img ?? StoreMediaCover.image(
                albumTitle: item.title, artist: item.artist)
                ?? StoreMediaCover.image(
                    songTitle: item.title, artist: item.artist)
            self.sleeve.image = image
            self.disc.centerImage = image
            if image == nil {
                Task { @MainActor [weak self] in
                    guard self?.generation == batch else { return }
                    let cover = await AppleMusicService.shared
                        .catalogCover(title: item.title,
                                      artist: item.artist)
                    guard let self, self.generation == batch, self.items.indices.contains(self.stageIndex),
                          self.items[self.stageIndex].index == item.index
                    else { return }
                    self.sleeve.image = cover
                    self.disc.centerImage = cover
                }
            }
        }
        syncBar()
    }

    private func syncBar() {
        let e = PlaybackEngine.shared
        let playing = e.isPlaying
        playButton.setImage(UIImage(
            systemName: playing ? "pause.fill" : "play.fill",
            withConfiguration: UIImage.SymbolConfiguration(
                pointSize: 18, weight: .semibold)), for: .normal)
        if let track = e.currentTrack {
            barTitle.text = "\(track.title) · \(track.artist)"
        } else if items.indices.contains(selected) {
            barTitle.text = "\(items[selected].title) · \(items[selected].artist)"
        }
        let f = e.duration > 0
            ? CGFloat(min(max(e.currentTime / e.duration, 0), 1)) : 0
        barFill.frame = CGRect(x: barTrack.frame.minX, y: barTrack.frame.minY,
                               width: barTrack.frame.width * f, height: 2.5)
        barTime.text = "\(Self.fmt(e.currentTime)) / \(Self.fmt(e.duration))"
        if playing {
            if disc.layer.animation(forKey: "spin") == nil {
                let spin = CABasicAnimation(keyPath: "transform.rotation.z")
                spin.fromValue = 0
                spin.toValue = CGFloat.pi * 2
                spin.duration = 7
                spin.repeatCount = .infinity
                disc.layer.add(spin, forKey: "spin")
            }
            disc.layer.speed = 1
        } else {
            disc.layer.speed = 0
        }
    }
    private static func fmt(_ t: TimeInterval) -> String {
        guard t.isFinite, t >= 0 else { return "0:00" }
        return String(format: "%d:%02d", Int(t) / 60, Int(t) % 60)
    }

    @objc private func playTapped() {
        if PlaybackEngine.shared.currentTrack == nil {
            fly(selected)
        } else {
            PlaybackEngine.shared.togglePlayPause()
        }
    }

    @objc private func stageTapped() {
        guard items.indices.contains(selected) else { return }
        onBack?(items[selected].index,sleeve.image)
    }

    private func cardTapped(_ i: Int) {
        guard items.indices.contains(i), cards.indices.contains(i) else { return }
        selected = i
        stageIndex = i
        syncStage()
        onBack?(items[i].index,cards[i].artwork)
    }

    private func fly(_ i: Int) {
        guard items.indices.contains(i) else { return }
        selected = i
        stageIndex = i
        syncStage()
        Breadcrumbs.log("store.vinylwall play index=\(items[i].index)")
        onPlay?(items[i].index)
    }

    private func scrollToSelected(animated: Bool) {
        guard cards.indices.contains(selected) else { return }
        let card = cards[selected]
        let x = card.frame.midX - crate.bounds.width / 2
        crate.setContentOffset(CGPoint(x: x, y: 0), animated: animated)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateCardTransforms()
    }
    func scrollViewWillEndDragging(_ scrollView: UIScrollView,
                                   withVelocity velocity: CGPoint,
                                   targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        guard !cards.isEmpty else { return }
        let center = targetContentOffset.pointee.x + scrollView.bounds.width / 2
        var best = 0
        var bestDist = CGFloat.greatestFiniteMagnitude
        for (i, card) in cards.enumerated() {
            let d = abs(card.frame.midX - center)
            if d < bestDist { bestDist = d; best = i }
        }
        targetContentOffset.pointee.x =
            cards[best].frame.midX - scrollView.bounds.width / 2
        if best != selected {
            // v16：横滑上面永不变，舞台只在起播时同步。
            selected = best
            Breadcrumbs.log("store.vinylwall select=\(best)")
        }
    }

    private func updateCardTransforms() {
        let center = crate.contentOffset.x + crate.bounds.width / 2
        for card in cards {
            let d = (card.frame.midX - center) / 196
            let clamped = max(min(d, 2), -2)
            var t = CATransform3DIdentity
            t.m34 = -1 / 700
            t = CATransform3DRotate(t, clamped * 0.55, 0, 1, 0)
            let scale = 1 - min(abs(clamped), 1) * 0.08
            t = CATransform3DScale(t, scale, scale, 1)
            card.layer.transform = t
            card.alpha = 1 - min(abs(clamped), 1.6) * 0.22
            card.layer.zPosition = 100 - abs(clamped) * 10
        }
    }
}

/// 唱片箱封套卡：纸纹占位色/真封面、书脊厚度、顶边受光。
final class StoreVinylCardView: UIView {
    var artwork: UIImage? { imageView.image }
    var onTap: (() -> Void)?
    var onAlbum: ((UIImage?, CGRect) -> Void)?
    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began {
            Breadcrumbs.log("store.vinyl.card.begin")
            onAlbum?(imageView.image, imageView.convert(imageView.bounds,to:nil))
        } else if gesture.state == .failed || gesture.state == .cancelled {
            Breadcrumbs.log("store.vinyl.card.cancel")
        }
    }
    var onSwipeUp: (() -> Void)?
    private let imageView = UIImageView()
    private let spine = UIView()
    private let topEdge = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.4
        layer.shadowRadius = 14
        layer.shadowOffset = CGSize(width: 0, height: 8)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = 4
        spine.backgroundColor = UIColor.black.withAlphaComponent(0.22)
        topEdge.backgroundColor = UIColor.white.withAlphaComponent(0.35)
        addSubview(imageView)
        addSubview(spine)
        addSubview(topEdge)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.require(toFail: hold)
        addGestureRecognizer(hold)
        addGestureRecognizer(tap)
        let swipe = UISwipeGestureRecognizer(target: self,
                                             action: #selector(swipedUp))
        swipe.direction = .up
        addGestureRecognizer(swipe)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    @objc private func tapped() { onTap?() }
    @objc private func swipedUp() { onSwipeUp?() }

    static func pastel(seed: Int) -> UIColor {
        let palette: [(CGFloat, CGFloat, CGFloat)] = [
            (0.92, 0.80, 0.68), (0.72, 0.82, 0.86), (0.86, 0.74, 0.78),
            (0.76, 0.86, 0.76), (0.82, 0.78, 0.90), (0.94, 0.84, 0.72),
        ]
        let c = palette[abs(seed) % palette.count]
        return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
    }
    func configure(title: String, seed: Int) {
        imageView.backgroundColor = Self.pastel(seed: seed)
        accessibilityLabel = title
    }
    func setImage(_ image: UIImage?) {
        if let image { imageView.image = image }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = bounds
        spine.frame = CGRect(x: bounds.width - 8, y: 0, width: 8, height: bounds.height)
        topEdge.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 5)
    }
}

/// 真黑胶盘面：密纹沟槽＋conic 扫光近似＋中心标封面。
final class StoreVinylDiscView: UIView {
    var centerImage: UIImage? { didSet { setNeedsDisplay() } }
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.45
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 8)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        UIColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1).setFill()
        UIBezierPath(ovalIn: CGRect(x: c.x - r, y: c.y - r,
                                    width: r * 2, height: r * 2)).fill()
        for i in 0..<26 {
            let rr = r * (0.42 + CGFloat(i) * 0.022)
            let groove = UIBezierPath(ovalIn: CGRect(
                x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2))
            groove.lineWidth = 0.7
            UIColor.white.withAlphaComponent(i % 5 == 0 ? 0.16 : 0.07).setStroke()
            groove.stroke()
        }
        // 双楔扫光
        for base in [CGFloat(-0.6), CGFloat(2.5)] {
            let wedge = UIBezierPath()
            wedge.move(to: c)
            wedge.addArc(withCenter: c, radius: r * 0.98,
                         startAngle: base, endAngle: base + 0.5,
                         clockwise: true)
            wedge.close()
            UIColor.white.withAlphaComponent(0.10).setFill()
            wedge.fill()
        }
        let labelR = r * 0.34
        let labelRect = CGRect(x: c.x - labelR, y: c.y - labelR,
                               width: labelR * 2, height: labelR * 2)
        ctx.saveGState()
        UIBezierPath(ovalIn: labelRect).addClip()
        if let centerImage {
            centerImage.draw(in: labelRect)
        } else {
            UIColor(red: 0.85, green: 0.72, blue: 0.55, alpha: 1).setFill()
            UIBezierPath(ovalIn: labelRect).fill()
        }
        ctx.restoreGState()
        UIColor.white.setFill()
        UIBezierPath(ovalIn: CGRect(x: c.x - 4, y: c.y - 4,
                                    width: 8, height: 8)).fill()
    }
}
#endif
