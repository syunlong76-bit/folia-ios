#if STORE_EDITION
import UIKit
import Photos
import CoreImage
import Vision

final class StorePrint: UIViewController, UIGestureRecognizerDelegate {
    private let names = "撕纸手账 绿桌档案 瑞士网格 包豪斯 爵士蓝调 旧日报 演出票根 极简唱片 胶片暗房 日式文库 目录索引 波普丝印 午夜频谱 旅行邮戳 现代主义 构成主义 拍立得墙 艺术装帧 录音磁带 植物剪影".components(separatedBy: " ")
    private let track: FoliaTrack
    private var tracks: [FoliaTrack]
    private var notes: SleeveNotes
    func updateAlbum(_ rows: [FoliaTrack], notes: SleeveNotes) {
        tracks = rows
        self.notes = notes
        if isViewLoaded { loadRelated(); paint() }
    }
    private var art: UIImage
    func updateArt(_ image: UIImage) {
        art = image
        if isViewLoaded { extractPortrait(); paint() }
    }
    private static let eason: [String:UIImage] = {
        guard let url = Bundle.main.url(forResource:"StorePrintEason",withExtension:"plist",subdirectory:"ThemeArt"),
              let data = try? Data(contentsOf:url),
              let photos = try? PropertyListDecoder().decode([String:Data].self,from:data) else { return [:] }
        return photos.compactMapValues { UIImage(data:$0) }
    }()
    private var isEason: Bool {
        let name = notes.artist.albumText.isEmpty ? (tracks.first ?? track).artist.albumText : notes.artist.albumText
        return ["陈奕迅","陳奕迅","eason chan","陈奕迅 eason chan","陳奕迅 eason chan"].contains(name.lowercased())
    }
    private var portrait: UIImage?
    private let charm = UIImageView()
    private var charmBox = CGRect.zero
    private static let segmentation = DispatchQueue(label: "store.print.portrait", qos: .userInitiated)

    private func extractPortrait() {
        portrait = nil
        guard !isEason else { return }
        let source = art
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 640, height: 640)
        let scale = 640 / max(1, min(source.size.width, source.size.height))
        let w = source.size.width * scale, h = source.size.height * scale
        let input = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            source.draw(in: CGRect(x: (640-w)/2, y: (640-h)/2, width: w, height: h))
        }
        guard let cg = input.cgImage else { return }
        Self.segmentation.async { [weak self] in
            let request = VNGeneratePersonSegmentationRequest()
            request.qualityLevel = .balanced
            request.outputPixelFormat = kCVPixelFormatType_OneComponent8
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            guard (try? handler.perform([request])) != nil,
                  let buffer = request.results?.first?.pixelBuffer else { return }
            let photo = CIImage(cgImage: cg)
            let raw = CIImage(cvPixelBuffer: buffer)
            let mask = raw.transformed(by: CGAffineTransform(scaleX: 640/raw.extent.width, y: 640/raw.extent.height))
            let border = mask.applyingFilter("CIMorphologyMaximum", parameters: ["inputRadius": 6])
            let backing = CIImage(color: CIColor.white).cropped(to: photo.extent).applyingFilter("CIBlendWithMask", parameters: [
                kCIInputMaskImageKey: border, kCIInputBackgroundImageKey: CIImage(color: CIColor.clear).cropped(to: photo.extent)
            ])
            let result = photo.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputMaskImageKey: mask, kCIInputBackgroundImageKey: backing
            ])
            let context = CIContext(options: [.cacheIntermediates: false])
            var mean = [UInt8](repeating: 0, count: 4)
            let average = mask.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: photo.extent)])
            context.render(average, toBitmap: &mean, rowBytes: 4, bounds: CGRect(x: 0,y: 0,width: 1,height: 1),
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            guard mean[0] > 12, mean[0] < 242,
                  let cut = context.createCGImage(result, from: photo.extent) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.art === source else { return }
                self.portrait = UIImage(cgImage: cut)
                self.paint()
            }
        }
    }

    private func layoutCharm() {
        guard let size = preview.image?.size else { return }
        let s = min(preview.bounds.width / size.width, preview.bounds.height / size.height)
        charm.bounds = CGRect(x: 0, y: 0, width: charmBox.width*s, height: charmBox.height*s)
        charm.center = CGPoint(x: preview.bounds.midX + (charmBox.midX-size.width/2)*s,
                               y: preview.bounds.midY + (charmBox.midY-size.height/2)*s)
    }

    private func animateCharm() {
        charm.layer.removeAnimation(forKey: "settle")
        guard !UIAccessibility.isReduceMotionEnabled, [0,1,3,4,6,7,8,10,11,12,14,15,16,17,18,19].contains(index) else { return }
        let spring = CASpringAnimation(keyPath: "transform.rotation.z")
        spring.fromValue = 0.28
        spring.toValue = 0
        spring.damping = 8
        spring.stiffness = 145
        spring.duration = spring.settlingDuration
        charm.layer.add(spring, forKey: "settle")
    }
    private let viewport = UIScrollView()
    private let preview = UIImageView()
    private let closeRow = UIStackView()
    private let tools = UIStackView()
    private var ratioButtons = [UIButton]()
    private var ratio = 0
    private let heights: [CGFloat] = [1380, 1200, 1600, 2000]
    private var index = 0
    private lazy var filters = CIContext(options: [.cacheIntermediates: false])

    init(track: FoliaTrack, image: UIImage, tracks: [FoliaTrack], notes: SleeveNotes) {
        self.tracks = tracks
        self.notes = notes
        self.track = track
        art = image
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        preview.addSubview(charm)
        extractPortrait()
        loadRelated()
        preview.contentMode = .scaleAspectFit
        preview.isUserInteractionEnabled = true
        preview.isAccessibilityElement = true
        let swipe = UIPanGestureRecognizer(target:self,action:#selector(pan))
        swipe.maximumNumberOfTouches = 1
        swipe.delegate = self
        view.addGestureRecognizer(swipe)
        let doubleTap = UITapGestureRecognizer(target:self,action:#selector(nextDesign))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = self
        view.addGestureRecognizer(doubleTap)
        doubleTap.require(toFail:swipe)
        let back = EdgeBack101.install(on:self,page:"store-print") { [weak self] in self?.dismiss(animated:true) }
        if let edge = back.pan { swipe.require(toFail:edge) }
        viewport.contentInsetAdjustmentBehavior = .never
        viewport.showsVerticalScrollIndicator = false
        viewport.panGestureRecognizer.require(toFail:swipe)
        viewport.addSubview(preview)
        view.addSubview(viewport)
        let tap = UITapGestureRecognizer(target:self,action:#selector(toggleTools))
        tap.require(toFail:doubleTap)
        viewport.addGestureRecognizer(tap)
        for row in [closeRow, tools] {
            row.spacing = 6
            row.distribution = .fillEqually
            view.addSubview(row)
            let glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
            glass.isUserInteractionEnabled = false
            glass.layer.borderWidth = 0.5
            glass.layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
            glass.clipsToBounds = true
            row.insertSubview(glass, at: 0)
        }
        func button(_ row: UIStackView, _ symbol: String?, _ title: String, _ action: @escaping (StorePrint, UIButton) -> Void) {
            let b = UIButton(type: .system)
            row.addArrangedSubview(b)
            b.tintColor = .white
            if let symbol {
                b.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: row === closeRow ? 12 : 15, weight: .semibold)), for: .normal)
            } else {
                b.setTitle(title, for: .normal)
                b.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
                ratioButtons.append(b)
            }
            b.accessibilityLabel = title
            b.addAction(UIAction { [weak self, weak b] _ in
                if let self, let b { action(self, b) }
            }, for: .touchUpInside)
        }
        tools.distribution = .fillEqually
        button(closeRow, "xmark", "关闭") { vc,_ in vc.dismiss(animated: true) }
        for (i, title) in ["原版", "3:4", "9:16", "长图"].enumerated() {
            button(tools, nil, title) { vc,_ in
                vc.ratio = i
                vc.paint()
            }
        }
        button(tools, "arrow.down.to.line", "保存到相册") { vc,b in vc.export(nil, saveButton: b) }
        button(tools, "square.and.arrow.up", "分享") { vc,b in vc.export(b) }
        paint()
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let r = view.safeAreaLayoutGuide.layoutFrame.insetBy(dx: 10, dy: 10)
        let side = r.width > r.height && r.height >= 264 && r.width - r.height * 0.75 >= 128
        tools.axis = side ? .vertical : .horizontal
        let extent = min(274, r.height)
        tools.spacing = side ? (extent-264)/5 : 2
        if side {
            tools.frame = CGRect(x: r.maxX-44, y: r.midY-extent/2, width: 44, height: extent)
            closeRow.frame = CGRect(x: r.minX, y: r.minY, width: 44, height: 44)
        } else {
            let w = min(r.width, 274)
            tools.frame = CGRect(x: r.midX-w/2, y: r.maxY-44, width: w, height: 44)
            closeRow.frame = CGRect(x: r.maxX-44, y: r.minY, width: 44, height: 44)
        }
        for row in [tools, closeRow] {
            guard let glass = row.subviews.first(where: { $0 is UIVisualEffectView }) else { continue }
            let vertical = row.axis == .vertical
            let inset: CGFloat = row === closeRow ? 7 : 4
            glass.frame = row.bounds.insetBy(dx: vertical || row === closeRow ? inset : 0, dy: vertical ? 0 : inset)
            glass.layer.cornerRadius = min(glass.bounds.width, glass.bounds.height)/2
        }
        let area = view.safeAreaLayoutGuide.layoutFrame
        guard area.width > 0, area.height > 0 else { return }
        let height = area.width * heights[ratio] / 900
        let size = CGSize(width:area.width,height:height)
        preview.layer.cornerCurve = .continuous
        preview.layer.cornerRadius = min(24, area.width * 0.055)
        preview.clipsToBounds = true
        let fraction = viewport.contentOffset.y / max(1,viewport.contentSize.height)
        let resized = viewport.bounds.size != area.size || preview.bounds.size != size
        viewport.frame = area
        preview.bounds = CGRect(origin:.zero,size:size)
        preview.center = CGPoint(x:area.width/2,y:max(height,area.height)/2)
        viewport.contentSize = size
        if resized {
            viewport.contentOffset.y = min(max(0,height-area.height),max(0,fraction*height))
        }
        layoutCharm()
    }

    @objc private func toggleTools() {
        let alpha: CGFloat = tools.alpha > 0 ? 0 : 1
        UIView.animate(withDuration:UIAccessibility.isReduceMotionEnabled ? 0 : 0.22,
                       delay:0,options:[.beginFromCurrentState,.allowUserInteraction]) {
            self.closeRow.alpha = alpha
            self.tools.alpha = alpha
        }
    }

    private func exportFailure() {
        let alert = UIAlertController(title: "导出失败", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
    private func export(_ source: UIButton?, saveButton: UIButton? = nil) {
        let height: CGFloat = heights[ratio]
        guard let data = render(height:height,scale:2).pngData() else { exportFailure(); return }
        let controller: UIViewController
        if let source {
            controller = UIActivityViewController(activityItems: [data], applicationActivities: nil)
            controller.popoverPresentationController?.sourceView = source
            controller.popoverPresentationController?.sourceRect = source.bounds
        } else {
            saveButton?.isEnabled = false
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
                guard status == .authorized || status == .limited else {
                    DispatchQueue.main.async {
                        saveButton?.isEnabled = true
                        self?.exportFailure()
                    }
                    return
                }
                PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
                } completionHandler: { success, _ in
                    DispatchQueue.main.async {
                        saveButton?.isEnabled = true
                        guard success else { self?.exportFailure(); return }
                        let config = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
                        saveButton?.setImage(UIImage(systemName: "checkmark", withConfiguration: config), for: .normal)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            saveButton?.setImage(UIImage(systemName: "arrow.down.to.line", withConfiguration: config), for: .normal)
                        }
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        UIAccessibility.post(notification: .announcement, argument: "已保存到相册")
                    }
                }
            }
            return
        }
        present(controller, animated: true)
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let p = touch.location(in:view)
        let allowed = p.x > 24 && view.safeAreaLayoutGuide.layoutFrame.contains(p)
            && (tools.alpha == 0 || (!closeRow.frame.contains(p) && !tools.frame.contains(p)))
        if !allowed { Breadcrumbs.log("store.print.defer.controlOrEdge") }
        return allowed
    }
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let v = pan.velocity(in:view)
        if abs(v.x) <= abs(v.y) {
            Breadcrumbs.log("store.print.cancel.vertical")
            return false
        }
        return true
    }

    @objc private func nextDesign() {
        Breadcrumbs.log("store.print.double from=\(index+1)")
        turn(1)
    }

    @objc private func pan(_ g: UIPanGestureRecognizer) {
        let x = g.translation(in: view).x
        switch g.state {
        case .began:
            Breadcrumbs.log("v4.print.begin")
            let x = preview.layer.presentation()?.affineTransform().tx ?? preview.transform.tx
            preview.layer.removeAllAnimations()
            preview.transform = CGAffineTransform(translationX:x,y:0)
            g.setTranslation(CGPoint(x:x,y:0),in:view)
        case .changed: preview.transform = CGAffineTransform(translationX: x, y: 0)
        case .ended: turn(abs(x) < 44 ? 0 : x < 0 ? 1 : -1)
        case .cancelled, .failed: Breadcrumbs.log("v4.print.cancel"); turn(0)
        default: break
        }
    }
    private func turn(_ step: Int) {
        Breadcrumbs.log("v4.print.end step=\(step)")
        index = (index + step + names.count) % names.count
        if step != 0 {
            let reduced = UIAccessibility.isReduceMotionEnabled
            UIView.transition(with:preview,duration:reduced ? 0.12 : 0.22,
                              options:[.transitionCrossDissolve,.allowUserInteraction,.beginFromCurrentState]) {
                self.paint()
            }
            animateCharm()
            if !reduced { preview.transform = CGAffineTransform(translationX:CGFloat(step)*36,y:0) }
        }
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.36,
                       delay: 0, usingSpringWithDamping: 0.87, initialSpringVelocity: 0,
                       options: [.allowUserInteraction,.beginFromCurrentState]) { self.preview.transform = .identity }
    }

    private let ratioChip = UIGraphicsImageRenderer(size: CGSize(width: 44, height: 44)).image { _ in
        UIColor.white.setFill()
        UIBezierPath(roundedRect: CGRect(x: 4, y: 8, width: 36, height: 28), cornerRadius: 14).fill()
    }

    private func paint() {
        for (i, button) in ratioButtons.enumerated() {
            button.setTitleColor(i == ratio ? .black : .white, for: .normal)
            button.setBackgroundImage(i == ratio ? ratioChip : nil, for: .normal)
            button.accessibilityTraits = i == ratio ? [.button, .selected] : .button
        }
        preview.image = render(height: heights[ratio], scale: 1, interactive: true)
        view.setNeedsLayout()
        view.layoutIfNeeded()
        layoutCharm()
    }

    func albumPoster() -> UIImage {
        render(height: 1380, scale: 0.6)
    }

    private func albumDetails(title: String, artist: String) -> String {
        func field(_ text: String) -> String { text.albumText.isEmpty ? "—" : text.albumText }
        let durations = tracks.map(\.duration)
        var duration = "—"
        if !durations.isEmpty && durations.allSatisfy({ $0.isFinite && $0 > 0 && $0 < 86400 }) {
            let seconds = Int(durations.reduce(0,+).rounded())
            duration = String(format:"%d:%02d",seconds/60,seconds%60)
        }
        var seen = Set<String>()
        let credits = tracks.map(\.artist).filter { !$0.isEmpty && seen.insert($0).inserted }
        let titles = tracks.enumerated().map { String(format:"%02d", $0.offset+1)+" "+$0.element.title.albumText }
        let related = notes.related.map { $0.0 }.joined(separator:"、")
        let count = (notes.fallback ? "现有曲目 " : "收录 ") + String(tracks.count) + " 首"
        let performers = field(credits.joined(separator:"、"))
        let composers = field(notes.composers.joined(separator:"、"))
        return [
            field(title)+"  /  "+field(artist)+"  ·  "+field(notes.year)+"  ·  "+field(notes.genre),
            count+"  ·  总时长 "+duration+"  ·  厂牌 "+field(notes.label)+"  ·  版权 "+field(notes.rights),
            titles.joined(separator:"    "),
            "专辑介绍    "+field(notes.copy),
            "艺人介绍    "+field(notes.bio),
            "CREDITS    演出 "+performers+"  ·  作曲 "+composers,
            "其他专辑    "+field(related)
        ].joined(separator:"\n")
    }

    private var thumbnails = [URL: UIImage]()
    private var pending = Set<URL>()
    private func loadRelated() {
        for (_, link) in notes.related.prefix(4) {
            guard let url = link, thumbnails[url] == nil, pending.insert(url).inserted else { continue }
            Task { @MainActor [weak self] in
                let image = await NativeCoverLoader.shared.image(for: url.absoluteString, tier: 256)
                guard let self else { return }
                self.pending.remove(url)
                if let image, self.notes.related.prefix(4).contains(where: { $0.1 == url }) {
                    self.thumbnails[url] = image
                    self.paint()
                }
            }
        }
    }

    private enum Shape { case square, round, soft, leaf, torn }
    private enum Face { case serif, mono, bold, italic, vertical }
    private enum Photo: Int { case related0, related1, related2, related3, plain, cut, cover, mono, sepia }

    private func render(height h: CGFloat, scale: CGFloat, interactive: Bool = false) -> UIImage {
        let record = tracks.first ?? track
        let artist = notes.artist.albumText.isEmpty ? record.artist.albumText : notes.artist.albumText
        let title = record.album.albumText.isEmpty ? record.title.albumText : record.album.albumText
        let upper = title.uppercased()
        let words = upper.split(separator: " ", maxSplits: 1)
        let split = words.count == 2 ? words[0].count : (upper.count + 1) / 2
        let first = String(upper.prefix(split))
        let last = String(upper.dropFirst(split)).albumText
        let count = String(format: "%02d", tracks.count)
        let key = title.lowercased() == "the key" && isEason
        let year = key ? "2013" : String(notes.year.prefix(4))
        let month = key ? "JUL" : String(notes.year.dropFirst(5).prefix(2))
        let stamp = key ? "HONG KONG" : year
        func time(_ seconds: Double) -> String {
            guard seconds.isFinite, seconds > 0, seconds < 1e9 else { return "" }
            let n = Int(seconds.rounded())
            return String(format: "%d:%02d", n/60, n%60)
        }
        let duration = tracks.allSatisfy { $0.duration > 0 } ? time(tracks.reduce(0.0) { $0 + $1.duration }) : ""
        func join(_ fields: [String]) -> String {
            fields.filter { !$0.isEmpty && $0 != "—" }.joined(separator: "   ·   ")
        }
        let meta = join([artist, key ? "2013.07.22" : notes.year, notes.genre, "\(tracks.count) TRACKS", duration])
        let copy = notes.descriptions(tracks).album.albumParagraphs
        let credits = join([notes.composers.joined(separator: "、"), notes.label])
        let rights = notes.rights.isEmpty ? artist : notes.rights
        preview.accessibilityLabel = names[index] + " " + albumDetails(title: title, artist: artist)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: 900, height: h), format: format).image { output in
            let c = output.cgContext
            func tone(_ rgb: UInt32, _ alpha: CGFloat = 1) -> UIColor {
                UIColor(red: CGFloat(rgb >> 16)/255, green: CGFloat((rgb >> 8) & 255)/255,
                        blue: CGFloat(rgb & 255)/255, alpha: alpha)
            }
            func fill(_ box: CGRect, _ color: UIColor) {
                c.setFillColor(color.cgColor)
                c.fill(box)
            }
            let papers: [UInt32] = [0x195749, 0x26745c, 0xf5efdf, 0xeadfc2, 0x102e57, 0xf2ead8, 0xefbb58, 0xf7f2e8, 0x201e1b, 0xeee8d5, 0xe6e3d4, 0xf4b9cb, 0x101e29, 0xddc8a4, 0x2821b3, 0xe4d4ab, 0x622c23, 0x192f30, 0xe9dfca, 0x25493a]
            let page = CGRect(x: 0, y: 0, width: 900, height: h)
            let paper = tone(papers[index])
            if interactive { view.backgroundColor = UIColor(white:0.065,alpha:1) }
            fill(page, paper)
            // Route extra height to photography, track leading and editorial copy separately.
            // Keep the two outside margins fixed and share these anchors with the live charm.
            let zoom: CGFloat = 900 / 600
            let canvas = h / zoom
            let regions: [(top: CGFloat, depth: CGFloat, artShare: CGFloat)] = [
                (545, 131, 0.49), // 撕纸手账
                (392, 273, 0.36), // 绿桌档案
                (669, 118, 0.59), // 瑞士网格
                (699, 118, 0.62), // 包豪斯
                (602, 200, 0.51), // 爵士蓝调
                (545, 235, 0.49), // 旧日报
                (426, 252, 0.38), // 演出票根
                (644, 147, 0.56), // 极简唱片
                (660, 135, 0.6), // 胶片暗房
                (587, 210, 0.5), // 日式文库
                (625, 173, 0.53), // 目录索引
                (674, 126, 0.61), // 波普丝印
                (561, 232, 0.48), // 午夜频谱
                (630, 163, 0.54), // 旅行邮戳
                (435, 237, 0.4), // 现代主义
                (625, 166, 0.55), // 构成主义
                (569, 107, 0.52), // 拍立得墙
                (603, 141, 0.54), // 艺术装帧
                (552, 238, 0.47), // 录音磁带
                (615, 172, 0.54), // 植物剪影
            ]
            let region = regions[index]
            let delta = canvas - 920
            let trackShare = min(0.44, 0.78 - region.artShare)
            // The gold binding has a taller bottom border below its inset credits.
            let bottom: CGFloat = index == 17 ? 866 : 896
            func position(_ y: CGFloat) -> CGFloat {
                let start = region.top, end = start + region.depth
                let share: CGFloat
                if y <= 24 { return y }
                if y < start {
                    share = region.artShare * (y - 24) / (start - 24)
                } else if y < end {
                    share = region.artShare + trackShare * (y - start) / region.depth
                } else if y < bottom {
                    share = region.artShare + trackShare + (1 - region.artShare - trackShare) * (y - end) / (bottom - end)
                } else { return y + delta }
                return y + delta * share
            }
            func frame(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ depth: CGFloat,
                       rigid: Bool = false) -> CGRect {
                let top = position(y), span = position(y + depth) - top
                let factor = rigid ? min(1, span / depth) : 1
                let height = rigid ? depth * factor : span
                return CGRect(x:x + width*(1-factor)/2, y:top+(span-height)/2,
                              width:width*factor, height:height)
            }
            c.saveGState()
            c.scaleBy(x: zoom, y: zoom)
            c.clip(to: CGRect(x: 0, y: 0, width: 600, height: canvas))
            func turn(_ box: CGRect, _ angle: CGFloat) {
                c.saveGState()
                c.translateBy(x: box.midX, y: box.midY)
                c.rotate(by: angle * .pi / 180)
                c.translateBy(x: -box.midX, y: -box.midY)
            }
            func shape(_ mode: Shape, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ height: CGFloat,
                       _ color: UInt32, _ angle: CGFloat, _ outline: Bool, _ opacity: CGFloat) {
                let box = frame(x,y,w,height,rigid:mode == .round)
                let x = box.minX, y = box.minY, w = box.width, height = box.height
                turn(box,angle)
                defer { c.restoreGState() }
                let radius: CGFloat = mode == .soft ? 16 : (mode == .round ? min(w,height)/2 : 0)
                var p = UIBezierPath(roundedRect: box, cornerRadius: radius)
                if mode == .leaf {
                    p = UIBezierPath()
                    p.move(to: CGPoint(x:x,y:box.maxY))
                    p.addQuadCurve(to: CGPoint(x:box.maxX,y:y),controlPoint:box.origin)
                    if index == 3 { p.addLine(to: CGPoint(x:box.maxX,y:box.maxY)) }
                    else { p.addQuadCurve(to: CGPoint(x:x,y:box.maxY), controlPoint: CGPoint(x:box.maxX,y:box.maxY)) }
                    p.close()
                } else if mode == .torn {
                    p = UIBezierPath()
                    p.move(to:box.origin)
                    for n in 0...50 { p.addLine(to: CGPoint(x:x+w*CGFloat(n)/50,y:y+CGFloat((n*37)%11))) }
                    for n in (0...50).reversed() { p.addLine(to: CGPoint(x:x+w*CGFloat(n)/50,y:box.maxY-CGFloat((n*19)%9))) }
                    p.close()
                } else if outline && index == 17 && w == 302 {
                    p = UIBezierPath(roundedRect: box, cornerRadius: 73)
                }
                if outline { tone(color).setStroke(); p.stroke() }
                else { tone(color,opacity).setFill(); p.fill() }
            }
            func disc(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat) {
                let bounds = frame(x,y,w,w,rigid:true)
                let w = bounds.width
                let center = CGPoint(x:bounds.midX,y:bounds.midY)
                func circle(_ r: CGFloat) -> UIBezierPath {
                    UIBezierPath(ovalIn:CGRect(x:center.x-r,y:center.y-r,width:r*2,height:r*2))
                }
                c.saveGState()
                circle(w/2).addClip()
                let shades = [0x080808,0x484848,0x090909,0x222222,0x050505] as [UInt32]
                if let g = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:shades.map { tone($0).cgColor } as CFArray,locations:nil) {
                    c.drawLinearGradient(g,start:CGPoint(x:x,y:y),end:CGPoint(x:x+w,y:y+w),options:[])
                }
                tone(0,0.6).setStroke()
                for r in stride(from:w/5,to:w/2,by:2) { circle(r).stroke() }
                tone(0xd6381c).setFill()
                circle(w*0.18).fill()
                tone(0xfff3de).setFill()
                circle(w*0.025).fill()
                c.restoreGState()
            }
            func pattern(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ height: CGFloat) {
                let b = frame(x,y,w,height)
                let y = b.minY, height = b.height
                if index == 4 {
                    let colors = [tone(0x102e57,0),tone(0x102e57,0.15),tone(0x102e57)].map { $0.cgColor }
                    if let g = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors as CFArray,locations:[0,0.45,1]) {
                        c.drawLinearGradient(g,start:b.origin,end:CGPoint(x:x,y:b.maxY),options:[])
                    }
                } else if index == 18 {
                    fill(b,tone(0xefdfbb))
                    fill(CGRect(x:x,y:position(298),width:w,height:position(383)-position(298)),tone(0xdd421a))
                } else if index == 1 || index == 16 {
                    for j in stride(from:0,to:Int(ceil(canvas)),by:index == 1 ? 50 : 12) {
                        fill(CGRect(x:CGFloat(j),y:0,width:1,height:canvas),tone(0xffffff,0.15))
                        if index == 1 { fill(CGRect(x:0,y:CGFloat(j),width:600,height:1),tone(0xffffff,0.15)) }
                    }
                } else {
                    for j in stride(from:CGFloat(0),to:w,by:index == 6 ? 8 : 22) {
                        fill(CGRect(x:x+j,y:y,width:index == 6 ? 3 : 10,height:height),tone(index == 6 ? 0x161616 : 0xedcf92))
                    }
                }
            }
            let singer = isEason ? Self.eason["artist"] ?? art : art
            var filtered = [Int: UIImage]()
            func photo(_ mode: Photo, _ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ height: CGFloat,
                       _ angle: CGFloat,_ circle: Bool,_ paper: Bool,_ focus: CGFloat) {
                var image = singer
                switch mode {
                case .related0, .related1, .related2, .related3:
                    let n = mode.rawValue
                    if key, let original = Self.eason[["rice","h3m","bwg","dance"][n]] {
                        image = original
                    } else if notes.related.indices.contains(n) {
                        let item = notes.related[n]
                        image = item.1.flatMap { thumbnails[$0] } ?? NativeCoverLoader.shared.placeholderImage(for:item.0)
                    } else if tracks.indices.contains(n) {
                        image = NativeCoverLoader.shared.placeholderImage(for:tracks[n].title)
                    } else { return }
                case .cover: image = art
                case .cut: image = (isEason ? Self.eason["cut"] : portrait) ?? singer
                case .mono, .sepia:
                    if let cached = filtered[mode.rawValue] { image = cached }
                    else if let input = CIImage(image:singer) {
                        let result = input.applyingFilter(mode == .mono ? "CIPhotoEffectMono" : "CISepiaTone")
                        if let cg = filters.createCGImage(result,from:input.extent) {
                            image = UIImage(cgImage:cg)
                            filtered[mode.rawValue] = image
                        }
                    }
                default: break
                }
                var b = frame(x,y,w,height,rigid:circle || (w == height && (mode == .cover || w <= 80)))
                turn(b,angle)
                defer { c.restoreGState() }
                if paper || mode == .cover {
                    c.setShadow(offset:CGSize(width:2,height:5),blur:6,color:tone(0,0.32).cgColor)
                    fill(b,tone(0xfff6e5))
                    c.setShadow(offset:.zero,blur:0,color:nil)
                }
                if paper { b = b.inset(by:UIEdgeInsets(top:10,left:10,bottom:30,right:10)) }
                if circle { UIBezierPath(ovalIn:b).addClip() }
                c.clip(to:b)
                let factor = max(b.width/max(1,image.size.width),b.height/max(1,image.size.height))
                let width = image.size.width*factor, heightFit = image.size.height*factor
                let target = CGRect(x:b.midX-width/2,y:b.minY+(b.height-heightFit)*focus/100,width:width,height:heightFit)
                if mode == .cut { c.setShadow(offset:CGSize(width:2,height:4),blur:4,color:tone(0,0.35).cgColor) }
                image.draw(in:target,blendMode:index == 11 && mode == .mono ? .multiply : .normal,alpha:1)
            }
            func type(_ value: String,_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ size: CGFloat,
                      _ color: UInt32,_ face: Face,_ angle: CGFloat) {
                guard !value.isEmpty, w > 0 else { return }
                if face == .vertical {
                    let step = min(size,300/CGFloat(value.count))
                    for (j,ch) in value.enumerated() {
                        type(String(ch),x,y+CGFloat(j)*step,w,step,color,.serif,0)
                    }
                    return
                }
                let slot = frame(x,y,w,size*1.1)
                let size = min(size*1.18,slot.height/1.1)
                let y = slot.midY-size*0.55
                let font: UIFont
                switch face {
                case .mono: font = .monospacedSystemFont(ofSize:size,weight:.bold)
                case .serif: font = UIFont(name:"Georgia-Bold",size:size) ?? .boldSystemFont(ofSize:size)
                case .italic: font = UIFont(name:"HelveticaNeue-BoldItalic",size:size) ?? .italicSystemFont(ofSize:size)
                default: font = .systemFont(ofSize:size,weight:size > 40 ? .heavy : .semibold)
                }
                let attrs: [NSAttributedString.Key:Any] = [.font:font,.foregroundColor:tone(color)]
                let line = value.components(separatedBy:.newlines).joined(separator:" ") as NSString
                let measured = line.size(withAttributes:attrs)
                let b = CGRect(x:x,y:y,width:w,height:size*1.1)
                turn(b,angle)
                defer { c.restoreGState() }
                if index == 15 && size == 104 { fill(b,tone(0x191815)) }
                let fit = min(1,w/max(1,measured.width),b.height/max(1,measured.height))
                // Reflow long display titles inside the existing design slot.
                if fit < 0.65 && size >= 40 {
                    let style = NSMutableParagraphStyle()
                    style.lineBreakMode = .byCharWrapping
                    let options: NSStringDrawingOptions = [.usesLineFragmentOrigin,.usesFontLeading]
                    var attributes = attrs
                    attributes[.paragraphStyle] = style
                    var pointSize = size * 0.5
                    while pointSize >= 1 {
                        attributes[.font] = font.withSize(pointSize)
                        let rect = line.boundingRect(with:CGSize(width:w,height:.greatestFiniteMagnitude),
                                                     options:options,attributes:attributes,context:nil)
                        if ceil(rect.height) <= b.height && rect.width <= w {
                            let target = CGRect(x:x,y:b.midY-ceil(rect.height)/2,width:w,height:ceil(rect.height))
                            line.draw(with:target,options:options,attributes:attributes,context:nil)
                            return
                        }
                        pointSize *= 0.92
                    }
                }
                c.translateBy(x:x,y:b.midY)
                c.scaleBy(x:fit,y:fit)
                line.draw(at:CGPoint(x:0,y: -measured.height/2),withAttributes:attrs)
            }
            // Measure both paragraphs together so short credits leave more room for the introduction.
            func albumText(_ box: CGRect, _ ink: UInt32, _ size: CGFloat, _ creditSize: CGFloat, serif: Bool) {
                let style = NSMutableParagraphStyle()
                style.lineBreakMode = .byWordWrapping
                style.lineSpacing = 2
                style.paragraphSpacing = 4
                let box = frame(box.minX,box.minY,box.width,box.height)
                let boost = min(1.28,canvas/920)
                let size = size*boost, creditSize = creditSize*boost
                let heading = serif ? UIFont(name: "Georgia", size: size) : nil
                func paragraph(_ text: String, _ font: UIFont) -> NSAttributedString {
                    NSAttributedString(string: text, attributes: [
                        .font: font, .foregroundColor: tone(ink), .paragraphStyle: style
                    ])
                }
                let body = paragraph(copy, heading ?? .systemFont(ofSize: size))
                let byline = paragraph(credits, .systemFont(ofSize: creditSize, weight: .semibold))
                let gap: CGFloat = copy.isEmpty || credits.isEmpty ? 0 : 5
                let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
                // Expand the logical column and scale both axes equally, including fallback glyphs.
                var factor: CGFloat = 1
                while true {
                    let width = floor(box.width / factor)
                    let limit = CGSize(width: width, height: .greatestFiniteMagnitude)
                    func height(_ text: NSAttributedString) -> CGFloat {
                        guard text.length > 0 else { return 0 }
                        return ceil(text.boundingRect(with: limit, options: options, context: nil).height) + 2
                    }
                    let top = height(body), bottom = height(byline)
                    let total = top + gap + bottom
                    if total * factor <= box.height || factor <= 0.85 {
                        let available = floor(box.height / factor)
                        let creditHeight = min(bottom, floor(available * (copy.isEmpty ? 1 : 0.35)))
                        let bodyHeight = min(top, max(0, available - gap - creditHeight))
                        let drawingOptions = options.union(.truncatesLastVisibleLine)
                        c.saveGState()
                        c.translateBy(x: box.minX, y: box.minY)
                        c.scaleBy(x: factor, y: factor)
                        body.draw(with: CGRect(x: 0, y: 0, width: width, height: bodyHeight), options: drawingOptions, context: nil)
                        byline.draw(with: CGRect(x: 0, y: bodyHeight + gap, width: width, height: creditHeight), options: drawingOptions, context: nil)
                        c.restoreGState()
                        return
                    }
                    factor = max(0.85, factor * min(0.95, sqrt(box.height / (total * factor))))
                }
            }
            func list(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ height: CGFloat,_ columns: Int,_ color: UInt32) {
                let cols = max(canvas > 1100 && tracks.count <= 12 ? 1 : columns,min(3,(tracks.count+13)/14))
                let rows = max(1,(tracks.count+cols-1)/cols)
                let step = height/CGFloat(rows), width = w/CGFloat(cols)
                let size = min(21,step*0.68,width/12)
                for (j,item) in tracks.enumerated() {
                    let left = x+CGFloat(j/rows)*width, top = y+CGFloat(j%rows)*step
                    let right = left+width-(cols > 1 ? 12 : 0)
                    let baseline = top+(step-size*1.1)/2
                    let text = String(format:"%02d  ",j+1)+item.title.albumText
                    type(text,left,baseline,right-left-size*3.25,size,color,.bold,0)
                    type(time(item.duration),right-size*3,baseline,size*3,size,color,.mono,0)
                    fill(CGRect(x:left,y:position(top+step),width:right-left,height:0.7),tone(color,0.72))
                }
            }
            switch index {
            case 0: // 撕纸手账
                shape(.torn, 79, 95, 419, 318, 0xefe3c9, -7, false, 1)
                photo(.cut, 245, 70, 286, 315, 6, false, true, 50)
                disc(136, 203, 236)
                photo(.cover, 58, 176, 249, 249, -6, false, false, 50)
                shape(.square, 330, 58, 105, 32, 0xeed49c, 6, false, 0.79)
                shape(.torn, 43, 411, 528, 482, 0xefe3c9, -1, false, 1)
                shape(.square, 423, 406, 105, 32, 0xeed49c, -14, false, 0.79)
                type(title, 65, 440, 315, 60, 0x201e19, .serif, 0)
                type(year, 394, 460, 156, 33, 0xd73520, .mono, 0)
                type(meta, 60, 512, 490, 15, 0x201e19, .bold, 0)
                list(61, 545, 500, 131, 2, 0x201e19)
                albumText(CGRect(x: 56, y: 705, width: 494, height: 89), 0x201e19, 18, 15, serif: true)
                photo(.related0, 56, 799, 68, 68, 0, false, false, 50)
                photo(.related1, 135, 799, 68, 68, 0, false, false, 50)
                photo(.related2, 214, 799, 68, 68, 0, false, false, 50)
                photo(.related3, 293, 799, 68, 68, 0, false, false, 50)
                type(artist, 385, 810, 165, 20, 0x201e19, .bold, 0)
                type(rights, 385, 843, 160, 15, 0x201e19, .bold, 0)
            case 1: // 绿桌档案
                pattern(0, 0, 600, 920)
                shape(.square, 47, 37, 508, 118, 0xfff5db, 0, false, 1)
                type(upper, 56, 38, 494, 88, 0x20624c, .bold, 0)
                type(meta, 57, 130, 493, 15, 0x201e19, .bold, 0)
                shape(.square, 46, 177, 245, 282, 0xfff5db, 0, false, 1)
                photo(.cut, 46, 177, 245, 282, 0, false, true, 50)
                type(artist, 65, 434, 150, 15, 0x201e19, .bold, 0)
                disc(389, 178, 181)
                photo(.cover, 312, 176, 184, 184, 0, false, false, 50)
                shape(.square, 311, 381, 250, 295, 0xfff5db, 0, false, 1)
                list(323, 392, 226, 273, 1, 0x201e19)
                shape(.square, 46, 482, 244, 192, 0xfff5db, 0, false, 1)
                type(month, 63, 506, 487, 48, 0x201e19, .mono, 0)
                type(year, 62, 565, 488, 80, 0x201e19, .mono, 0)
                shape(.square, 192, 477, 105, 32, 0xeed49c, -8, false, 0.79)
                shape(.square, 42, 700, 526, 191, 0xfff5db, 0, false, 1)
                albumText(CGRect(x: 56, y: 714, width: 494, height: 89), 0x201e19, 18, 15, serif: true)
                photo(.related0, 56, 808, 68, 68, 0, false, false, 50)
                photo(.related1, 135, 808, 68, 68, 0, false, false, 50)
                photo(.related2, 214, 808, 68, 68, 0, false, false, 50)
                photo(.related3, 293, 808, 68, 68, 0, false, false, 50)
                type(artist, 385, 819, 165, 20, 0x201e19, .bold, 0)
                type(rights, 385, 852, 160, 15, 0x201e19, .bold, 0)
            case 2: // 瑞士网格
                type(title, 40, 20, 510, 137, 0x201e19, .bold, 0)
                shape(.square, 50, 161, 503, 9, 0x201e19, 0, false, 1)
                type(meta, 51, 184, 499, 15, 0x201e19, .bold, 0)
                photo(.cut, 52, 224, 300, 425, 0, false, false, 50)
                shape(.square, 353, 224, 200, 425, 0xf34321, 0, false, 1)
                photo(.cover, 366, 239, 174, 174, 0, false, false, 50)
                type(count, 367, 471, 183, 139, 0x201e19, .bold, 0)
                list(53, 669, 519, 118, 2, 0x201e19)
                albumText(CGRect(x: 52, y: 823, width: 346, height: 53), 0x201e19, 15, 14, serif: false)
                type(rights, 52, 880, 345, 13, 0x201e19, .bold, 0)
                photo(.related0, 405, 856, 34, 34, 0, false, false, 50)
                photo(.related1, 443, 856, 34, 34, 0, false, false, 50)
                photo(.related2, 481, 856, 34, 34, 0, false, false, 50)
                photo(.related3, 519, 856, 34, 34, 0, false, false, 50)
            case 3: // 包豪斯
                shape(.square, 48, 44, 168, 168, 0x152c43, 0, false, 1)
                shape(.round, 216, 44, 168, 168, 0xd73e22, 0, false, 1)
                shape(.leaf, 384, 44, 168, 168, 0xf3b32d, 0, false, 1)
                shape(.leaf, 48, 212, 168, 168, 0x151515, 0, false, 1)
                shape(.square, 216, 212, 168, 168, 0xe03b24, 0, false, 1)
                shape(.round, 384, 212, 168, 168, 0x163e5d, 0, false, 1)
                shape(.leaf, 48, 380, 168, 168, 0xdb3921, 0, false, 1)
                shape(.leaf, 216, 380, 168, 168, 0xeda521, 0, false, 1)
                shape(.square, 384, 380, 168, 168, 0x152e43, 0, false, 1)
                photo(.cut, 48, 44, 168, 168, 0, false, false, 50)
                photo(.cover, 216, 212, 168, 168, 0, false, false, 50)
                disc(384, 380, 168)
                type(upper, 43, 555, 507, 105, 0x201e19, .bold, 0)
                type(meta, 50, 665, 500, 15, 0x201e19, .bold, 0)
                list(50, 699, 521, 118, 2, 0x201e19)
                albumText(CGRect(x: 52, y: 823, width: 346, height: 53), 0x201e19, 15, 14, serif: false)
                type(rights, 52, 880, 345, 13, 0x201e19, .bold, 0)
                photo(.related0, 405, 856, 34, 34, 0, false, false, 50)
                photo(.related1, 443, 856, 34, 34, 0, false, false, 50)
                photo(.related2, 481, 856, 34, 34, 0, false, false, 50)
                photo(.related3, 519, 856, 34, 34, 0, false, false, 50)
            case 4: // 爵士蓝调
                photo(.mono, 0, 0, 600, 590, 0, false, false, 50)
                pattern(0, 0, 600, 590)
                type(first.lowercased(), 42, 300, 345, 88, 0xfff5db, .italic, 0)
                type(last.lowercased(), 32, 350, 345, 206, 0xb6dfff, .bold, 0)
                photo(.cover, 398, 397, 149, 149, 0, false, false, 50)
                type(meta, 51, 564, 499, 15, 0xfff5db, .bold, 0)
                list(52, 602, 505, 200, 1, 0xfff5db)
                albumText(CGRect(x: 52, y: 823, width: 346, height: 53), 0xfff5db, 15, 14, serif: false)
                type(rights, 52, 880, 345, 13, 0xfff5db, .bold, 0)
                photo(.related0, 405, 856, 34, 34, 0, false, false, 50)
                photo(.related1, 443, 856, 34, 34, 0, false, false, 50)
                photo(.related2, 481, 856, 34, 34, 0, false, false, 50)
                photo(.related3, 519, 856, 34, 34, 0, false, false, 50)
            case 5: // 旧日报
                type(title, 48, 32, 502, 115, 0x201e19, .serif, 0)
                shape(.square, 50, 150, 504, 6, 0x201e19, 0, false, 1)
                type(meta, 52, 168, 498, 15, 0x201e19, .bold, 0)
                photo(.mono, 51, 205, 501, 256, 0, false, false, 50)
                type(artist + " · " + title, 50, 477, 500, 48, 0x201e19, .serif, 0)
                photo(.cover, 52, 546, 230, 230, 0, false, false, 50)
                list(305, 545, 248, 235, 1, 0x201e19)
                albumText(CGRect(x: 52, y: 823, width: 346, height: 53), 0x201e19, 15, 14, serif: false)
                type(rights, 52, 880, 345, 13, 0x201e19, .bold, 0)
                photo(.related0, 405, 856, 34, 34, 0, false, false, 50)
                photo(.related1, 443, 856, 34, 34, 0, false, false, 50)
                photo(.related2, 481, 856, 34, 34, 0, false, false, 50)
                photo(.related3, 519, 856, 34, 34, 0, false, false, 50)
            case 6: // 演出票根
                shape(.square, 390, 0, 210, 920, 0xe9492d, 0, false, 1)
                type("ADMIT ONE", 46, 45, 504, 30, 0x201e19, .mono, 0)
                type(first, 44, 90, 345, 123, 0x201e19, .bold, 0)
                type(last, 42, 192, 345, 134, 0x201e19, .bold, 0)
                photo(.cut, 368, 47, 186, 275, 0, false, false, 50)
                type(meta, 51, 355, 499, 15, 0x201e19, .bold, 0)
                pattern(0, 397, 600, 3)
                list(52, 426, 283, 252, 1, 0x201e19)
                photo(.cover, 363, 438, 192, 192, 0, false, false, 50)
                pattern(365, 645, 190, 43)
                shape(.square, 42, 710, 526, 181, 0xfff5db, 0, false, 1)
                albumText(CGRect(x: 56, y: 724, width: 494, height: 89), 0x201e19, 18, 15, serif: true)
                photo(.related0, 56, 818, 68, 68, 0, false, false, 50)
                photo(.related1, 135, 818, 68, 68, 0, false, false, 50)
                photo(.related2, 214, 818, 68, 68, 0, false, false, 50)
                photo(.related3, 293, 818, 68, 68, 0, false, false, 50)
                type(artist, 385, 829, 165, 20, 0x201e19, .bold, 0)
                type(rights, 385, 862, 160, 15, 0x201e19, .bold, 0)
            case 7: // 极简唱片
                disc(189, 83, 365)
                photo(.cover, 58, 99, 337, 337, 0, false, false, 50)
                type(title, 54, 484, 496, 69, 0x201e19, .serif, 0)
                photo(.plain, 466, 474, 80, 80, 0, true, false, 50)
                type(meta, 56, 580, 494, 15, 0x201e19, .bold, 0)
                list(57, 644, 518, 147, 2, 0x201e19)
                albumText(CGRect(x: 52, y: 823, width: 346, height: 53), 0x201e19, 15, 14, serif: false)
                type(rights, 52, 880, 345, 13, 0x201e19, .bold, 0)
                photo(.related0, 405, 856, 34, 34, 0, false, false, 50)
                photo(.related1, 443, 856, 34, 34, 0, false, false, 50)
                photo(.related2, 481, 856, 34, 34, 0, false, false, 50)
                photo(.related3, 519, 856, 34, 34, 0, false, false, 50)
            case 8: // 胶片暗房
                photo(.mono, 44, 31, 510, 141, 0, false, false, 24)
                pattern(44, 175, 510, 11)
                photo(.sepia, 44, 192, 510, 141, 0, false, false, 37)
                pattern(44, 336, 510, 11)
                photo(.plain, 44, 353, 510, 141, 0, false, false, 50)
                pattern(44, 497, 510, 11)
                type(upper, 49, 529, 340, 73, 0xfff5db, .mono, 0)
                photo(.cover, 436, 505, 111, 111, 0, false, false, 50)
                type(meta, 52, 626, 498, 15, 0xfff5db, .bold, 0)
                list(52, 660, 520, 135, 2, 0xfff5db)
                albumText(CGRect(x: 52, y: 823, width: 346, height: 53), 0xfff5db, 15, 14, serif: false)
                type(rights, 52, 880, 345, 13, 0xfff5db, .bold, 0)
                photo(.related0, 405, 856, 34, 34, 0, false, false, 50)
                photo(.related1, 443, 856, 34, 34, 0, false, false, 50)
                photo(.related2, 481, 856, 34, 34, 0, false, false, 50)
                photo(.related3, 519, 856, 34, 34, 0, false, false, 50)
            case 9: // 日式文库
                shape(.square, 395, 0, 128, 531, 0xb52d20, 0, false, 1)
                photo(.cut, 56, 60, 309, 353, 0, false, false, 50)
                type(artist, 418, 54, 80, 77, 0xffffff, .vertical, 0)
                type(title, 49, 440, 340, 77, 0x201e19, .serif, 0)
                photo(.cover, 382, 368, 155, 155, 0, false, false, 50)
                type(meta, 53, 548, 497, 15, 0x201e19, .bold, 0)
                list(53, 587, 304, 210, 1, 0x201e19)
                shape(.square, 395, 692, 128, 228, 0xeee8d5, 0, false, 1)
                albumText(CGRect(x: 52, y: 823, width: 346, height: 53), 0x201e19, 15, 14, serif: false)
                type(rights, 52, 880, 345, 13, 0x201e19, .bold, 0)
                photo(.related0, 405, 856, 34, 34, 0, false, false, 50)
                photo(.related1, 443, 856, 34, 34, 0, false, false, 50)
                photo(.related2, 481, 856, 34, 34, 0, false, false, 50)
                photo(.related3, 519, 856, 34, 34, 0, false, false, 50)
            case 10: // 目录索引
                type(upper + "  /  " + count, 52, 39, 498, 54, 0x201e19, .mono, 0)
                type(meta, 53, 112, 497, 15, 0x201e19, .bold, 0)
                shape(.square, 52, 154, 490, 6, 0x373733, 0, false, 1)
                type("01", 66, 167, 484, 32, 0x201e19, .mono, 0)
                shape(.square, 133, 169, 410, 27, 0xed4e27, 0, false, 1)
                shape(.square, 52, 211, 465, 6, 0x373733, 0, false, 1)
                type("02", 66, 224, 484, 32, 0x201e19, .mono, 0)
                shape(.square, 133, 226, 386, 27, 0x183c4d, 0, false, 1)
                shape(.square, 52, 268, 440, 6, 0x373733, 0, false, 1)
                type("03", 66, 281, 484, 32, 0x201e19, .mono, 0)
                shape(.square, 133, 283, 362, 27, 0xed4e27, 0, false, 1)
                shape(.square, 52, 325, 415, 6, 0x373733, 0, false, 1)
                type("04", 66, 338, 484, 32, 0x201e19, .mono, 0)
                shape(.square, 133, 340, 338, 27, 0x183c4d, 0, false, 1)
                shape(.square, 52, 382, 390, 6, 0x373733, 0, false, 1)
                type("05", 66, 395, 484, 32, 0x201e19, .mono, 0)
                shape(.square, 133, 397, 314, 27, 0xed4e27, 0, false, 1)
                shape(.square, 52, 439, 365, 6, 0x373733, 0, false, 1)
                type("06", 66, 452, 484, 32, 0x201e19, .mono, 0)
                shape(.square, 133, 454, 290, 27, 0x183c4d, 0, false, 1)
                shape(.square, 52, 496, 340, 6, 0x373733, 0, false, 1)
                type("07", 66, 509, 484, 32, 0x201e19, .mono, 0)
                shape(.square, 133, 511, 266, 27, 0xed4e27, 0, false, 1)
                shape(.square, 52, 553, 315, 6, 0x373733, 0, false, 1)
                type("08", 66, 566, 484, 32, 0x201e19, .mono, 0)
                shape(.square, 133, 568, 242, 27, 0x183c4d, 0, false, 1)
                photo(.cut, 393, 390, 158, 158, 0, false, false, 50)
                photo(.cover, 393, 552, 158, 158, 0, false, false, 50)
                list(52, 625, 301, 173, 1, 0x201e19)
                albumText(CGRect(x: 52, y: 823, width: 346, height: 53), 0x201e19, 15, 14, serif: false)
                type(rights, 52, 880, 345, 13, 0x201e19, .bold, 0)
                photo(.related0, 405, 856, 34, 34, 0, false, false, 50)
                photo(.related1, 443, 856, 34, 34, 0, false, false, 50)
                photo(.related2, 481, 856, 34, 34, 0, false, false, 50)
                photo(.related3, 519, 856, 34, 34, 0, false, false, 50)
            case 11: // 波普丝印
                shape(.square, 50, 42, 250, 240, 0xffdf00, 0, false, 1)
                photo(.mono, 50, 42, 250, 240, 0, false, false, 50)
                shape(.square, 300, 42, 250, 240, 0xd91c51, 0, false, 1)
                photo(.mono, 300, 42, 250, 240, 0, false, false, 50)
                shape(.square, 50, 282, 250, 240, 0x14bed7, 0, false, 1)
                photo(.mono, 50, 282, 250, 240, 0, false, false, 50)
                shape(.square, 300, 282, 250, 240, 0xd97ac3, 0, false, 1)
                photo(.mono, 300, 282, 250, 240, 0, false, false, 50)
                photo(.cover, 216, 201, 165, 165, 12, false, false, 50)
                type(upper + "!", 46, 530, 504, 100, 0x201e19, .italic, 0)
                type(meta, 52, 638, 498, 15, 0x201e19, .bold, 0)
                list(53, 674, 520, 126, 2, 0x201e19)
                albumText(CGRect(x: 52, y: 823, width: 346, height: 53), 0x201e19, 15, 14, serif: false)
                type(rights, 52, 880, 345, 13, 0x201e19, .bold, 0)
                photo(.related0, 405, 856, 34, 34, 0, false, false, 50)
                photo(.related1, 443, 856, 34, 34, 0, false, false, 50)
                photo(.related2, 481, 856, 34, 34, 0, false, false, 50)
                photo(.related3, 519, 856, 34, 34, 0, false, false, 50)
            case 12: // 午夜频谱
                type(upper, 46, 48, 504, 85, 0xfff5db, .mono, 0)
                type(meta, 52, 149, 498, 15, 0xfff5db, .bold, 0)
                shape(.square, 49, 356, 3, 20, 0x8ee9de, 0, false, 1)
                shape(.square, 55, 352.711, 3, 26.577, 0x8ee9de, 0, false, 1)
                shape(.square, 61, 347.581, 3, 36.838, 0x8ee9de, 0, false, 1)
                shape(.square, 67, 340.121, 3, 51.757, 0x8ee9de, 0, false, 1)
                shape(.square, 73, 342.154, 3, 47.693, 0x8ee9de, 0, false, 1)
                shape(.square, 79, 351.958, 3, 28.085, 0x8ee9de, 0, false, 1)
                shape(.square, 85, 325.208, 3, 81.585, 0x8ee9de, 0, false, 1)
                shape(.square, 91, 332.718, 3, 66.563, 0x8ee9de, 0, false, 1)
                shape(.square, 97, 353.232, 3, 25.536, 0x8ee9de, 0, false, 1)
                shape(.square, 103, 348.326, 3, 35.347, 0x8ee9de, 0, false, 1)
                shape(.square, 109, 323.669, 3, 84.662, 0x8ee9de, 0, false, 1)
                shape(.square, 115, 350.068, 3, 31.864, 0x8ee9de, 0, false, 1)
                shape(.square, 121, 339.908, 3, 52.184, 0x8ee9de, 0, false, 1)
                shape(.square, 127, 299.38, 3, 133.24, 0x8ee9de, 0, false, 1)
                shape(.square, 133, 329.536, 3, 72.928, 0x8ee9de, 0, false, 1)
                shape(.square, 139, 313.096, 3, 105.808, 0x8ee9de, 0, false, 1)
                shape(.square, 145, 300.53, 3, 130.94, 0x8ee9de, 0, false, 1)
                shape(.square, 151, 290.168, 3, 151.664, 0x8ee9de, 0, false, 1)
                shape(.square, 157, 264.951, 3, 202.097, 0x8ee9de, 0, false, 1)
                shape(.square, 163, 247.484, 3, 237.032, 0x8ee9de, 0, false, 1)
                shape(.square, 169, 285.599, 3, 160.802, 0x8ee9de, 0, false, 1)
                shape(.square, 175, 266.681, 3, 198.638, 0x8ee9de, 0, false, 1)
                shape(.square, 181, 253.936, 3, 224.128, 0x8ee9de, 0, false, 1)
                shape(.square, 187, 331.582, 3, 68.837, 0x8ee9de, 0, false, 1)
                shape(.square, 193, 301.736, 3, 128.529, 0x8ee9de, 0, false, 1)
                shape(.square, 199, 235.499, 3, 261.001, 0x8ee9de, 0, false, 1)
                shape(.square, 205, 338.376, 3, 55.249, 0x8ee9de, 0, false, 1)
                shape(.square, 211, 296.336, 3, 139.329, 0x8ee9de, 0, false, 1)
                shape(.square, 217, 323.328, 3, 85.345, 0x8ee9de, 0, false, 1)
                shape(.square, 223, 274.777, 3, 182.445, 0x8ee9de, 0, false, 1)
                shape(.square, 229, 232.467, 3, 267.065, 0x8ee9de, 0, false, 1)
                shape(.square, 235, 268.997, 3, 194.005, 0x8ee9de, 0, false, 1)
                shape(.square, 241, 316.66, 3, 98.679, 0x8ee9de, 0, false, 1)
                shape(.square, 247, 207.64, 3, 316.72, 0x8ee9de, 0, false, 1)
                shape(.square, 253, 241.873, 3, 248.254, 0x8ee9de, 0, false, 1)
                shape(.square, 259, 335.802, 3, 60.397, 0x8ee9de, 0, false, 1)
                shape(.square, 265, 233.619, 3, 264.763, 0x8ee9de, 0, false, 1)
                shape(.square, 271, 237.002, 3, 257.997, 0x8ee9de, 0, false, 1)
                shape(.square, 277, 275.132, 3, 181.737, 0x8ee9de, 0, false, 1)
                shape(.square, 283, 326.746, 3, 78.507, 0x8ee9de, 0, false, 1)
                shape(.square, 289, 231.533, 3, 268.934, 0x8ee9de, 0, false, 1)
                shape(.square, 295, 327.045, 3, 77.911, 0x8ee9de, 0, false, 1)
                shape(.square, 301, 226.522, 3, 278.956, 0x8ee9de, 0, false, 1)
                shape(.square, 307, 279.013, 3, 173.974, 0x8ee9de, 0, false, 1)
                shape(.square, 313, 342.022, 3, 47.957, 0x8ee9de, 0, false, 1)
                shape(.square, 319, 306.213, 3, 119.573, 0x8ee9de, 0, false, 1)
                shape(.square, 325, 270.223, 3, 191.555, 0x8ee9de, 0, false, 1)
                shape(.square, 331, 199.194, 3, 333.612, 0x8ee9de, 0, false, 1)
                shape(.square, 337, 262.956, 3, 206.088, 0x8ee9de, 0, false, 1)
                shape(.square, 343, 236.047, 3, 259.906, 0x8ee9de, 0, false, 1)
                shape(.square, 349, 304.542, 3, 122.915, 0x8ee9de, 0, false, 1)
                shape(.square, 355, 237.593, 3, 256.813, 0x8ee9de, 0, false, 1)
                shape(.square, 361, 245.669, 3, 240.662, 0x8ee9de, 0, false, 1)
                shape(.square, 367, 298.61, 3, 134.779, 0x8ee9de, 0, false, 1)
                shape(.square, 373, 295.417, 3, 141.166, 0x8ee9de, 0, false, 1)
                shape(.square, 379, 286.177, 3, 159.645, 0x8ee9de, 0, false, 1)
                shape(.square, 385, 219.458, 3, 293.083, 0x8ee9de, 0, false, 1)
                shape(.square, 391, 295.814, 3, 140.372, 0x8ee9de, 0, false, 1)
                shape(.square, 397, 296.756, 3, 138.489, 0x8ee9de, 0, false, 1)
                shape(.square, 403, 270.747, 3, 190.506, 0x8ee9de, 0, false, 1)
                shape(.square, 409, 323.68, 3, 84.639, 0x8ee9de, 0, false, 1)
                shape(.square, 415, 304.061, 3, 123.877, 0x8ee9de, 0, false, 1)
                shape(.square, 421, 277.486, 3, 177.028, 0x8ee9de, 0, false, 1)
                shape(.square, 427, 324.037, 3, 83.926, 0x8ee9de, 0, false, 1)
                shape(.square, 433, 241.461, 3, 249.078, 0x8ee9de, 0, false, 1)
                shape(.square, 439, 331.41, 3, 69.18, 0x8ee9de, 0, false, 1)
                shape(.square, 445, 266.216, 3, 199.568, 0x8ee9de, 0, false, 1)
                shape(.square, 451, 313.716, 3, 104.567, 0x8ee9de, 0, false, 1)
                shape(.square, 457, 335.428, 3, 61.145, 0x8ee9de, 0, false, 1)
                shape(.square, 463, 313.91, 3, 104.181, 0x8ee9de, 0, false, 1)
                shape(.square, 469, 329.152, 3, 73.696, 0x8ee9de, 0, false, 1)
                shape(.square, 475, 309.255, 3, 113.49, 0x8ee9de, 0, false, 1)
                shape(.square, 481, 332.659, 3, 66.683, 0x8ee9de, 0, false, 1)
                shape(.square, 487, 334.544, 3, 62.912, 0x8ee9de, 0, false, 1)
                shape(.square, 493, 326.143, 3, 79.713, 0x8ee9de, 0, false, 1)
                shape(.square, 499, 308.858, 3, 114.284, 0x8ee9de, 0, false, 1)
                shape(.square, 505, 346.041, 3, 39.919, 0x8ee9de, 0, false, 1)
                shape(.square, 511, 334.437, 3, 63.126, 0x8ee9de, 0, false, 1)
                shape(.square, 517, 318.519, 3, 94.962, 0x8ee9de, 0, false, 1)
                shape(.square, 523, 321.578, 3, 88.843, 0x8ee9de, 0, false, 1)
                shape(.square, 529, 345.894, 3, 40.212, 0x8ee9de, 0, false, 1)
                shape(.square, 535, 352.833, 3, 26.334, 0x8ee9de, 0, false, 1)
                shape(.square, 541, 344.769, 3, 42.462, 0x8ee9de, 0, false, 1)
                shape(.square, 547, 345.328, 3, 41.343, 0x8ee9de, 0, false, 1)
                shape(.square, 553, 351.769, 3, 28.462, 0x8ee9de, 0, false, 1)
                disc(188, 237, 237)
                photo(.cover, 233, 283, 146, 146, 0, false, false, 50)
                photo(.mono, 52, 564, 205, 227, 0, false, false, 50)
                list(279, 561, 274, 232, 1, 0xfff5db)
                albumText(CGRect(x: 52, y: 823, width: 346, height: 53), 0xfff5db, 15, 14, serif: false)
                type(rights, 52, 880, 345, 13, 0xfff5db, .bold, 0)
                photo(.related0, 405, 856, 34, 34, 0, false, false, 50)
                photo(.related1, 443, 856, 34, 34, 0, false, false, 50)
                photo(.related2, 481, 856, 34, 34, 0, false, false, 50)
                photo(.related3, 519, 856, 34, 34, 0, false, false, 50)
            case 13: // 旅行邮戳
                type(title, 46, 38, 504, 89, 0x201e19, .italic, 0)
                type(meta, 53, 150, 497, 15, 0x201e19, .bold, 0)
                photo(.cut, 62, 205, 331, 359, -5, false, true, 50)
                photo(.cover, 351, 231, 185, 185, 10, false, false, 50)
                shape(.round, 382, 438, 122, 122, 0x201e19, -17, true, 1)
                shape(.round, 382, 438, 138, 138, 0x201e19, -17, true, 1)
                type(stamp, 366, 498, 180, 25, 0xd73520, .mono, -17)
                list(52, 630, 523, 163, 2, 0x201e19)
                albumText(CGRect(x: 52, y: 823, width: 346, height: 53), 0x201e19, 15, 14, serif: false)
                type(rights, 52, 880, 345, 13, 0x201e19, .bold, 0)
                photo(.related0, 405, 856, 34, 34, 0, false, false, 50)
                photo(.related1, 443, 856, 34, 34, 0, false, false, 50)
                photo(.related2, 481, 856, 34, 34, 0, false, false, 50)
                photo(.related3, 519, 856, 34, 34, 0, false, false, 50)
            case 14: // 现代主义
                type(first, 33, 31, 345, 177, 0xfff5db, .bold, 0)
                type(last, 39, 179, 345, 175, 0xc4f53b, .bold, 0)
                photo(.cut, 408, 0, 192, 365, 0, false, false, 50)
                type(meta, 53, 384, 497, 15, 0xfff5db, .bold, 0)
                photo(.cover, 53, 440, 226, 226, 0, false, false, 50)
                list(302, 435, 252, 237, 1, 0xfff5db)
                shape(.square, 42, 708, 526, 183, 0xc4f53b, 0, false, 1)
                albumText(CGRect(x: 56, y: 722, width: 494, height: 89), 0x201e19, 18, 15, serif: true)
                photo(.related0, 56, 816, 68, 68, 0, false, false, 50)
                photo(.related1, 135, 816, 68, 68, 0, false, false, 50)
                photo(.related2, 214, 816, 68, 68, 0, false, false, 50)
                photo(.related3, 293, 816, 68, 68, 0, false, false, 50)
                type(artist, 385, 827, 165, 20, 0x201e19, .bold, 0)
                type(rights, 385, 860, 160, 15, 0x201e19, .bold, 0)
            case 15: // 构成主义
                shape(.square, -100, 156, 890, 203, 0xc43817, -28, false, 1)
                photo(.mono, 83, 61, 333, 333, 0, true, false, 50)
                type(upper, 60, 338, 458, 104, 0xfff1cf, .bold, -28)
                photo(.cover, 398, 395, 145, 145, 11, false, false, 50)
                type(meta, 52, 566, 498, 15, 0x201e19, .bold, 0)
                list(52, 625, 520, 166, 2, 0x201e19)
                albumText(CGRect(x: 52, y: 823, width: 346, height: 53), 0x201e19, 15, 14, serif: false)
                type(rights, 52, 880, 345, 13, 0x201e19, .bold, 0)
                photo(.related0, 405, 856, 34, 34, 0, false, false, 50)
                photo(.related1, 443, 856, 34, 34, 0, false, false, 50)
                photo(.related2, 481, 856, 34, 34, 0, false, false, 50)
                photo(.related3, 519, 856, 34, 34, 0, false, false, 50)
            case 16: // 拍立得墙
                pattern(0, 0, 600, 920)
                type(title, 55, 47, 495, 80, 0xfff5db, .italic, 0)
                type(meta, 53, 142, 497, 15, 0xfff5db, .bold, 0)
                photo(.cut, 73, 197, 269, 321, -9, false, true, 50)
                photo(.cover, 299, 232, 237, 278, 8, false, true, 50)
                shape(.square, 120, 190, 105, 32, 0xeed49c, -17, false, 0.79)
                shape(.square, 408, 232, 105, 32, 0xeed49c, 19, false, 0.79)
                shape(.square, 53, 558, 525, 129, 0xfff5db, 0, false, 1)
                list(65, 569, 501, 107, 2, 0x201e19)
                shape(.square, 42, 702, 526, 189, 0xfff5db, 0, false, 1)
                albumText(CGRect(x: 56, y: 716, width: 494, height: 89), 0x201e19, 18, 15, serif: true)
                photo(.related0, 56, 810, 68, 68, 0, false, false, 50)
                photo(.related1, 135, 810, 68, 68, 0, false, false, 50)
                photo(.related2, 214, 810, 68, 68, 0, false, false, 50)
                photo(.related3, 293, 810, 68, 68, 0, false, false, 50)
                type(artist, 385, 821, 165, 20, 0x201e19, .bold, 0)
                type(rights, 385, 854, 160, 15, 0x201e19, .bold, 0)
            case 17: // 艺术装帧
                shape(.square, 35, 28, 528, 864, 0xebce97, 0, true, 1)
                shape(.square, 42, 35, 514, 850, 0xebce97, 0, true, 1)
                type(upper, 88, 64, 462, 86, 0xebce97, .serif, 0)
                type(meta, 60, 164, 490, 14, 0xebce97, .bold, 0)
                shape(.round, 151, 229, 302, 302, 0xebce97, 0, true, 1)
                shape(.round, 151, 229, 302, 302, 0xebce97, 13, true, 1)
                shape(.round, 151, 229, 302, 302, 0xebce97, 26, true, 1)
                shape(.round, 151, 229, 302, 302, 0xebce97, 39, true, 1)
                shape(.round, 151, 229, 302, 302, 0xebce97, 52, true, 1)
                shape(.round, 151, 229, 302, 302, 0xebce97, 65, true, 1)
                shape(.round, 151, 229, 302, 302, 0xebce97, 78, true, 1)
                shape(.round, 151, 229, 302, 302, 0xebce97, 91, true, 1)
                shape(.round, 151, 229, 302, 302, 0xebce97, 104, true, 1)
                shape(.round, 151, 229, 302, 302, 0xebce97, 117, true, 1)
                shape(.round, 151, 229, 302, 302, 0xebce97, 130, true, 1)
                shape(.round, 151, 229, 302, 302, 0xebce97, 143, true, 1)
                shape(.round, 151, 229, 302, 302, 0xebce97, 156, true, 1)
                shape(.round, 151, 229, 302, 302, 0xebce97, 169, true, 1)
                photo(.cut, 192, 263, 219, 219, 0, false, false, 50)
                photo(.cover, 247, 463, 108, 108, 0, false, false, 50)
                list(65, 603, 492, 141, 2, 0xebce97)
                albumText(CGRect(x: 70, y: 751, width: 480, height: 70), 0xebce97, 17, 16, serif: true)
                type(rights, 70, 841, 286, 15, 0xebce97, .bold, 0)
                photo(.related0, 366, 825, 41, 41, 0, false, false, 50)
                photo(.related1, 412, 825, 41, 41, 0, false, false, 50)
                photo(.related2, 458, 825, 41, 41, 0, false, false, 50)
                photo(.related3, 504, 825, 41, 41, 0, false, false, 50)
            case 18: // 录音磁带
                type(upper, 47, 43, 503, 100, 0x201e19, .bold, 0)
                type(meta, 52, 161, 498, 15, 0x201e19, .bold, 0)
                shape(.soft, 48, 210, 506, 313, 0x222222, 0, false, 1)
                pattern(66, 228, 470, 206)
                type("A  /  " + artist, 82, 245, 468, 32, 0x201e19, .mono, 0)
                shape(.soft, 127, 310, 351, 99, 0x252324, 0, false, 1)
                disc(140, 315, 87)
                disc(379, 315, 87)
                type(duration, 246, 348, 120, 29, 0xffffff, .mono, 0)
                type("STEREO", 213, 458, 337, 34, 0xffffff, .mono, 0)
                photo(.mono, 50, 554, 112, 238, 0, false, false, 50)
                photo(.cover, 170, 554, 118, 118, 0, false, false, 50)
                type(count, 171, 689, 123, 93, 0x201e19, .bold, 0)
                list(309, 552, 244, 238, 1, 0x201e19)
                albumText(CGRect(x: 52, y: 823, width: 346, height: 53), 0x201e19, 15, 14, serif: false)
                type(rights, 52, 880, 345, 13, 0x201e19, .bold, 0)
                photo(.related0, 405, 856, 34, 34, 0, false, false, 50)
                photo(.related1, 443, 856, 34, 34, 0, false, false, 50)
                photo(.related2, 481, 856, 34, 34, 0, false, false, 50)
                photo(.related3, 519, 856, 34, 34, 0, false, false, 50)
            case 19: // 植物剪影
                shape(.leaf, 465, 138, 89, 211, 0x8c9d56, 118, false, 1)
                shape(.leaf, 455.113, 183.116, 89, 211, 0xd49757, 136, false, 1)
                shape(.leaf, 426.421, 223.817, 89, 211, 0x3b7359, 154, false, 1)
                shape(.leaf, 381.733, 256.116, 89, 211, 0xd0c08b, 172, false, 1)
                shape(.leaf, 325.421, 276.854, 89, 211, 0x8c9d56, 190, false, 1)
                shape(.leaf, 263, 284, 89, 211, 0xd49757, 208, false, 1)
                shape(.leaf, 200.579, 276.854, 89, 211, 0x3b7359, 226, false, 1)
                shape(.leaf, 144.267, 256.116, 89, 211, 0xd0c08b, 244, false, 1)
                shape(.leaf, 99.579, 223.817, 89, 211, 0x8c9d56, 262, false, 1)
                shape(.leaf, 70.887, 183.116, 89, 211, 0xd49757, 280, false, 1)
                shape(.leaf, 61, 138, 89, 211, 0x3b7359, 298, false, 1)
                shape(.leaf, 70.887, 92.884, 89, 211, 0xd0c08b, 316, false, 1)
                shape(.leaf, 99.579, 52.183, 89, 211, 0x8c9d56, 334, false, 1)
                shape(.leaf, 144.267, 19.884, 89, 211, 0xd49757, 352, false, 1)
                shape(.leaf, 200.579, -0.854, 89, 211, 0x3b7359, 370, false, 1)
                shape(.leaf, 263, -8, 89, 211, 0xd0c08b, 388, false, 1)
                shape(.leaf, 325.421, -0.854, 89, 211, 0x8c9d56, 406, false, 1)
                shape(.leaf, 381.733, 19.884, 89, 211, 0xd49757, 424, false, 1)
                shape(.leaf, 426.421, 52.183, 89, 211, 0x3b7359, 442, false, 1)
                shape(.leaf, 455.113, 92.884, 89, 211, 0xd0c08b, 460, false, 1)
                photo(.cut, 158, 87, 288, 318, 0, false, false, 50)
                photo(.cover, 365, 324, 148, 148, -7, false, false, 50)
                type(title, 45, 451, 340, 84, 0xfff5db, .serif, 0)
                type(meta, 52, 559, 498, 15, 0xfff5db, .bold, 0)
                list(54, 615, 519, 172, 2, 0xfff5db)
                albumText(CGRect(x: 52, y: 823, width: 346, height: 53), 0xfff5db, 15, 14, serif: false)
                type(rights, 52, 880, 345, 13, 0xfff5db, .bold, 0)
                photo(.related0, 405, 856, 34, 34, 0, false, false, 50)
                photo(.related1, 443, 856, 34, 34, 0, false, false, 50)
                photo(.related2, 481, 856, 34, 34, 0, false, false, 50)
                photo(.related3, 519, 856, 34, 34, 0, false, false, 50)
            default: break
            }
            c.restoreGState()
            let layouts: [(String, CGFloat, CGFloat, CGFloat)] = [
                ("calendar",45,92,84),
                ("phones",221,370,91),
                ("tape",222,212,110),
                ("star",399,76,94),
                ("ticket",407,52,152),
                ("tape",44,196,116),
                ("ticket",383,269,171),
                ("phones",424,365,116),
                ("star",463,61,69),
                ("tape",78,48,116),
                ("star",489,356,69),
                ("star",447,420,91),
                ("phones",434,201,115),
                ("tape",99,194,142),
                ("ticket",427,301,155),
                ("calendar",457,63,94),
                ("ticket",207,465,173),
                ("star",390,246,64),
                ("phones",423,437,107),
                ("star",96,322,87)
            ]
            let (kind, x, y, width) = layouts[index]
            let side = min(width,position(y+width)-position(y)) * zoom
            let shift: CGFloat = kind == "ticket" ? 0.28 : (kind == "tape" ? 0.365 : 0)
            let box = CGRect(x:x*zoom, y:position(y)*zoom-side*shift, width:side, height:side)
            let objectFormat = UIGraphicsImageRendererFormat()
            objectFormat.scale = 2
            let object = UIGraphicsImageRenderer(size: box.size, format: objectFormat).image { ctx in
                let g = ctx.cgContext
                g.scaleBy(x: side/100, y: side/100)
                g.translateBy(x: 50, y: 50)
                g.rotate(by: index.isMultiple(of: 2) ? -0.14 : 0.12)
                g.translateBy(x: -50, y: -50)
                let cream = tone(0xFFF2D3), black = tone(0x261F19), red = tone(0xBE3822)
                g.setShadow(offset: CGSize(width: 1, height: 3), blur: 4, color: tone(0,0.44).cgColor)
                func block(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ r: CGFloat,_ tint: UIColor) {
                    tint.setFill()
                    UIBezierPath(roundedRect: CGRect(x:x,y:y,width:w,height:h),cornerRadius:r).fill()
                }
                func printLine(_ text: String,_ x: CGFloat,_ y: CGFloat,_ size: CGFloat,_ tint: UIColor) {
                    (text as NSString).draw(at: CGPoint(x:x,y:y), withAttributes: [
                        .font: UIFont.monospacedSystemFont(ofSize:size,weight:.heavy), .foregroundColor:tint])
                }
                switch kind {
                case "phones":
                    let band = UIBezierPath(arcCenter: CGPoint(x:50,y:51), radius:36,
                                            startAngle: .pi*0.91, endAngle: .pi*2.09, clockwise:true)
                    black.setStroke(); band.lineWidth = 10; band.stroke()
                    g.setShadow(offset:.zero,blur:0,color:nil)
                    cream.setStroke(); band.lineWidth = 2; band.stroke()
                    for left in [CGFloat(8),70] {
                        block(left,48,22,37,9,cream)
                        block(left+2,50,18,33,8,black)
                        block(left+7,55,3,22,1,tone(0x917F62))
                    }
                case "ticket":
                    let stub = UIBezierPath(roundedRect:CGRect(x:4,y:29,width:92,height:42),cornerRadius:3)
                    for cx in [CGFloat(4),96] {
                        stub.append(UIBezierPath(ovalIn:CGRect(x:cx-5,y:45,width:10,height:10)))
                    }
                    stub.usesEvenOddFillRule = true
                    g.clip(to: CGRect(x:4,y:27,width:92,height:50))
                    tone(0xFFD397).setFill(); stub.fill()
                    g.setShadow(offset:.zero,blur:0,color:nil)
                    printLine("LIVE",13,32,17,red)
                    printLine("ADMIT ONE",13,54,9,black)
                    for j in stride(from:32,through:68,by:5) { block(70,CGFloat(j),1,3,0,black) }
                    for j in 0..<12 { block(76,34+CGFloat(j)*2.8,13,j%3 == 0 ? 2 : 1,0,black) }
                case "calendar":
                    block(11,12,78,75,5,cream)
                    g.setShadow(offset:.zero,blur:0,color:nil)
                    block(11,12,78,21,3,red)
                    for pin in [CGFloat(23),70] { block(pin,6,6,15,3,black) }
                    if key { printLine("22",26,38,35,black) }
                    else if year.count == 4 && Int(year) != nil {
                        printLine(year,17,41,27,black)
                    } else {
                        for j in 0..<12 { block(23+CGFloat(j%4)*15,42+CGFloat(j/4)*13,8,7,1,j == 5 ? red : black) }
                    }
                case "tape":
                    block(5,37,90,26,1,tone(0xEBD198,0.86))
                    for j in 1..<18 { block(5+CGFloat(j)*5,38,0.5,24,0,tone(0xFFFFFF,0.28)) }
                default:
                    block(6,6,88,88,44,cream)
                    g.setShadow(offset:.zero,blur:0,color:nil)
                    block(11,11,78,78,39,tone(0xF5B835))
                    UIImage(systemName:"star.fill")?.withTintColor(red,renderingMode:.alwaysOriginal)
                        .draw(in:CGRect(x:21,y:20,width:58,height:56))
                }
            }
            if interactive {
                charm.image = object
                charmBox = box
            } else {
                object.draw(in: box)
            }
        }
    }
}

// Siam: narrow reflected ridge, recessed hinge and a softer fore-edge.
// Distances are fractions of sheet width, independent of the print format.
enum AlbumBinding {
    static let radius: CGFloat = 0.018

    static func draw(in context: CGContext, size: CGSize) {
        let w = size.width, h = size.height
        func roll(_ stops: [(CGFloat, CGFloat)], from start: CGPoint, to end: CGPoint) {
            let colors = stops.map { UIColor(white: $0.1 > 0 ? 1 : 0, alpha: abs($0.1)).cgColor }
            let positions = stops.map { $0.0 }
            guard let ramp = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(),
                                        colors: colors as CFArray, locations: positions) else { return }
            context.drawLinearGradient(ramp, start: start, end: end, options: [])
        }
        roll([(0,-0.18),(0.12,-0.10),(0.26,0),(0.44,0.055),
              (0.58,0.065),(0.78,0.035),(1,0)], from: .zero, to: CGPoint(x:w*0.055,y:0))
        roll([(0,-0.14),(0.35,-0.065),(1,0)], from: CGPoint(x:w,y:0), to: CGPoint(x:w*0.977,y:0))
        roll([(0,0.16),(1,0)], from: .zero, to: CGPoint(x:0,y:w*0.009))
        roll([(0,-0.12),(1,0)], from: CGPoint(x:0,y:h), to: CGPoint(x:0,y:h-w*0.014))
    }
}

enum StoreImprint {
    private static func draw(footer: CGFloat, ink: UIColor) {
        // Folded V wordmark.
        let mark = UIBezierPath()
        mark.move(to:CGPoint(x:46,y:footer+44))
        mark.addLine(to:CGPoint(x:69,y:footer+86))
        mark.addLine(to:CGPoint(x:95,y:footer+34))
        mark.lineWidth = 10
        ink.setFill()
        ink.setStroke()
        mark.stroke()
        ("V I R E L A I" as NSString).draw(at:CGPoint(x:118,y:footer+40),
            withAttributes:[.font:UIFont.systemFont(ofSize:34,weight:.semibold),.foregroundColor:ink])
    }

    static func image(width: CGFloat, ink: UIColor) -> UIImage {
        let scale = width/900
        return UIGraphicsImageRenderer(size:CGSize(width:width,height:128*scale)).image { output in
            output.cgContext.scaleBy(x:scale,y:scale)
            draw(footer:0,ink:ink)
        }
    }
}
#endif
