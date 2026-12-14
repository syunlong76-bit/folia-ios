#if STORE_EDITION
import UIKit
import CoreImage
import Vision

final class StorePrint: UIViewController, UIGestureRecognizerDelegate {
    private let names = "纸缝 人物刊 衣摆套印 同岸异版 釉面残响 脊线重组 银墨内页 潮位折页 声场切片 压字封套 夜光唱标 双面磁带 手记边页 港口索引 放大机 回声谱 折角信封 凸版通告 潮池镜面 终曲长卷".components(separatedBy: " ")
    private let track: FoliaTrack
    private var tracks: [FoliaTrack]
    private var notes: SleeveNotes
    func updateAlbum(_ rows: [FoliaTrack], notes: SleeveNotes) {
        tracks = rows
        self.notes = notes
        if isViewLoaded { paint() }
    }
    private var art: UIImage
    func updateArt(_ image: UIImage) {
        art = image
        if isViewLoaded { extractPortrait(); paint() }
    }
    private var portrait: UIImage?
    private let charm = UIImageView()
    private var charmBox = CGRect.zero
    private static let segmentation = DispatchQueue(label: "store.print.portrait", qos: .userInitiated)

    private func extractPortrait() {
        portrait = nil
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
        guard !UIAccessibility.isReduceMotionEnabled, [1,3,4,7,8,10,11,14,15,17].contains(index) else { return }
        let spring = CASpringAnimation(keyPath: "transform.rotation.z")
        spring.fromValue = 0.28
        spring.toValue = 0
        spring.damping = 8
        spring.stiffness = 145
        spring.duration = spring.settlingDuration
        charm.layer.add(spring, forKey: "settle")
    }
    private let preview = UIImageView()
    private let closeRow = UIStackView()
    private let tools = UIStackView()
    private var ratioButtons = [UIButton]()
    private var ratio = 0
    private let heights: [CGFloat] = [1200, 1600, 2000]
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
        view.backgroundColor = UIColor(white: 0.085, alpha: 1)
        preview.addSubview(charm)
        extractPortrait()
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
        view.addSubview(preview)
        for row in [closeRow, tools] {
            row.spacing = 6
            view.addSubview(row)
        }
        func button(_ row: UIStackView, _ symbol: String?, _ title: String, _ action: @escaping (StorePrint, UIButton) -> Void) {
            let glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
            glass.layer.cornerRadius = 22
            glass.clipsToBounds = true
            glass.layer.borderWidth = 0.6
            glass.layer.borderColor = UIColor.white.withAlphaComponent(0.24).cgColor
            row.addArrangedSubview(glass)
            let b = UIButton(type: .system)
            b.tintColor = .white
            if let symbol {
                b.setImage(UIImage(systemName: symbol), for: .normal)
            } else {
                b.setTitle(title, for: .normal)
                b.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
                ratioButtons.append(b)
            }
            b.accessibilityLabel = title
            b.frame = glass.contentView.bounds
            b.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            glass.contentView.addSubview(b)
            b.addAction(UIAction { [weak self, weak b] _ in
                if let self, let b { action(self, b) }
            }, for: .touchUpInside)
        }
        tools.distribution = .fillEqually
        button(closeRow, "xmark", "关闭") { vc,_ in vc.dismiss(animated: true) }
        for (i, title) in ["3:4", "9:16", "长图"].enumerated() {
            button(tools, nil, title) { vc,_ in
                vc.ratio = i
                vc.paint()
            }
        }
        button(tools, "arrow.down.to.line", "保存") { vc,_ in vc.export(nil) }
        button(tools, "square.and.arrow.up", "分享") { vc,b in vc.export(b) }
        paint()
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let r = view.safeAreaLayoutGuide.layoutFrame.insetBy(dx: 10, dy: 10)
        let side = r.width > r.height && r.height >= 244 && r.width - r.height * 0.75 >= 128
        tools.axis = side ? .vertical : .horizontal
        if side {
            tools.frame = CGRect(x: r.maxX-54, y: r.midY-122, width: 54, height: 244)
            closeRow.frame = CGRect(x: r.minX, y: r.minY, width: 44, height: 44)
        } else {
            let w = min(r.width, 330)
            tools.frame = CGRect(x: r.midX-w/2, y: r.maxY-44, width: w, height: 44)
            closeRow.frame = CGRect(x: r.maxX-44, y: r.minY, width: 44, height: 44)
        }
        // A drag can still be transforming the image during rotation.
        preview.bounds = CGRect(origin: .zero, size: side ? r.size : r.insetBy(dx: 0, dy: 54).size)
        preview.center = CGPoint(x: r.midX, y: r.midY)
        layoutCharm()
    }
    private func exportFailure() {
        let alert = UIAlertController(title: "导出失败", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
    private func export(_ source: UIButton?) {
        let height: CGFloat = heights[ratio]
        guard let data = render(height:height,scale:2).pngData() else { exportFailure(); return }
        let controller: UIViewController
        if let source {
            controller = UIActivityViewController(activityItems: [data], applicationActivities: nil)
            controller.popoverPresentationController?.sourceView = source
            controller.popoverPresentationController?.sourceRect = source.bounds
        } else {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Virelai-\(UUID().uuidString).png")
            do { try data.write(to: url, options: .atomic) }
            catch { exportFailure(); return }
            controller = UIDocumentPickerViewController(forExporting: [url], asCopy: false)
        }
        present(controller, animated: true)
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let p = touch.location(in:view)
        let allowed = p.x > 24 && view.safeAreaLayoutGuide.layoutFrame.contains(p)
            && !closeRow.frame.contains(p) && !tools.frame.contains(p)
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

    private func paint() {
        for (i, button) in ratioButtons.enumerated() {
            button.backgroundColor = UIColor.white.withAlphaComponent(i == ratio ? 0.24 : 0.04)
            button.accessibilityTraits = i == ratio ? [.button, .selected] : .button
        }
        preview.image = render(height: heights[ratio], scale: 1, interactive: true)
        layoutCharm()
    }

    func albumPoster() -> UIImage {
        render(height: 1200, scale: 0.6)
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

    private func render(height h: CGFloat, scale: CGFloat, interactive: Bool = false) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        format.preferredRange = .standard
        let canvas = UIGraphicsImageRenderer(size: CGSize(width: 900, height: h), format: format)
        return canvas.image { output in
            let c = output.cgContext
            let papers: [UInt32] = [
                0xEFE6D8, 0x111111, 0xF2E7D3, 0xF0E9DA, 0xDCE8E0,
                0xEFE9DC, 0x14181D, 0xF1EBDD, 0xF3E3C2, 0xE9D9CC,
                0x101820, 0xEFE7D6, 0xF6F1E3, 0xDDEADF, 0x211A17,
                0xF2EDE2, 0xD9BE96, 0xEACFA3, 0xE3E6EE, 0xF0E9DA
            ]
            let inks: [UInt32] = [
                0x26221C, 0x26221C, 0x27313D, 0x26221C, 0x22332E,
                0x26221C, 0xEDE6D6, 0x26221C, 0x3A2A1C, 0x33261E,
                0xE8E4D8, 0x22332E, 0x2C2C34, 0x1E3A34, 0xEFE7DA,
                0x26221C, 0x33261E, 0x33261E, 0x262B36, 0x26221C
            ]
            let accents: [UInt32] = [
                0xB5502A, 0xE8C832, 0xB5502A, 0xB5502A, 0x3E6B5E,
                0xB5502A, 0x9FB4BC, 0x31556B, 0xB33A26, 0xB5502A,
                0xB9D94E, 0xB5502A, 0xB5502A, 0x2E6B5E, 0xC96A3B,
                0x31556B, 0x8A5A33, 0xA93424, 0x31556B, 0xB5502A
            ]
            func tone(_ rgb: UInt32, _ alpha: CGFloat = 1) -> UIColor {
                UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                        blue: CGFloat(rgb & 255) / 255, alpha: alpha)
            }
            let paper = tone(papers[index])
            let ink = tone(inks[index])
            let accent = tone(accents[index])

            func fill(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ height: CGFloat,_ color: UIColor) {
                c.setFillColor(color.cgColor)
                c.fill(CGRect(x:x,y:y,width:w,height:height))
            }
            func tile(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ height: CGFloat,
                      _ r: CGFloat = 0,_ angle: CGFloat = 0, corners: UIRectCorner = .allCorners,
                      filter: String? = nil, amount: CGFloat = 0) {
                c.saveGState()
                defer { c.restoreGState() }
                c.translateBy(x:x+w/2,y:y+height/2)
                c.rotate(by:angle)
                let box = CGRect(x:-w/2,y:-height/2,width:w,height:height)
                UIBezierPath(roundedRect:box,byRoundingCorners:corners,cornerRadii:CGSize(width:r,height:r)).addClip()
                var image = art
                if let filter, let input = CIImage(image: art) {
                    var args: [String:Any] = [:]
                    if filter == "CIColorControls" { args[kCIInputSaturationKey] = 0 }
                    if filter == "CIHueAdjust" { args[kCIInputAngleKey] = amount }
                    let result = input.applyingFilter(filter,parameters:args)
                    if let cg = filters.createCGImage(result,from:input.extent) { image = UIImage(cgImage:cg) }
                }
                guard image.size.width > 0, image.size.height > 0 else { return }
                let s = max(w/image.size.width,height/image.size.height)
                let a = s*image.size.width, b = s*image.size.height
                image.draw(in:CGRect(x:-a/2,y:-b/2,width:a,height:b))
                if filter == nil && amount > 0 { fill(-w/2,-height/2,w,height,UIColor.black.withAlphaComponent(amount)) }
            }
            // Measure and draw exactly the same attributed run. Scale the context for
            // exceptionally long strings so there is no minimum font-size truncation.
            func typeset(_ text: String, in box: CGRect, font: UIFont, color: UIColor,
                         wrap: Bool = true, trailing: Bool = false, splitInk: UIColor? = nil) {
                guard !text.isEmpty else { return }
                let style = NSMutableParagraphStyle()
                style.lineBreakMode = .byCharWrapping
                style.lineSpacing = font.pointSize * 0.09
                let run = NSMutableAttributedString(string: text, attributes: [
                    .font: font, .foregroundColor: color, .paragraphStyle: style
                ])
                if let splitInk, text.count > 1 {
                    let start = text.prefix(text.count / 2).utf16.count
                    run.addAttribute(.foregroundColor, value: splitInk,
                                     range: NSRange(location: start, length: run.length - start))
                }
                let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
                let safe = box.insetBy(dx: 3, dy: 2)
                var width = wrap ? safe.width : max(safe.width, ceil(run.size().width) + 4)
                var measured = CGRect.zero
                for _ in 0..<8 {
                    measured = run.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                options: options, context: nil).integral
                    if !wrap || measured.height <= safe.height * width / safe.width { break }
                    width *= max(1.08, sqrt(measured.height * safe.width / (safe.height * width)))
                }
                let padding = font.pointSize * (index == 0 || index == 12 ? 0.14 : 0.06)
                let extent = measured.insetBy(dx: -padding, dy: -padding)
                let factor = min(1, safe.width / extent.width, safe.height / extent.height)
                let x = index == 8 ? safe.midX - extent.width * factor / 2
                    : (trailing ? safe.maxX - extent.width * factor : safe.minX)
                c.saveGState()
                c.translateBy(x: x, y: safe.midY - extent.height * factor / 2)
                c.scaleBy(x: factor, y: factor)
                run.draw(with: CGRect(x: -extent.minX, y: -extent.minY,
                                      width: width, height: measured.height + font.lineHeight),
                         options: options, context: nil)
                c.restoreGState()
            }
            func song(_ size: CGFloat, bold: Bool) -> UIFont {
                let base = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
                if let face = UIFont(name: bold ? "SongtiSC-Bold" : "SongtiSC-Regular", size: size) { return face }
                return UIFont(descriptor: base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor, size: size)
            }
            UIBezierPath(roundedRect: CGRect(x:0,y:0,width:900,height:h),cornerRadius:34).addClip()
            fill(0, 0, 900, h, paper)
            let record = tracks.first ?? track
            func clean(_ raw: String) -> String {
                raw.albumText.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            }
            let title = clean(record.album).isEmpty ? clean(record.title) : clean(record.album)
            let artist = clean(notes.artist).isEmpty ? clean(record.artist) : clean(notes.artist)
            var seen: Set<String> = [title, "", "—"]
            func unique(_ raw: String) -> String {
                let value = clean(raw)
                return seen.insert(value).inserted ? value : ""
            }
            let byline = unique(artist)
            let seconds = tracks.map(\.duration).filter { $0.isFinite && $0 > 0 && $0 < 86400 }
            let duration = seconds.count == tracks.count && !seconds.isEmpty
                ? String(format: "%d:%02d", Int(seconds.reduce(0, +)) / 60, Int(seconds.reduce(0, +)) % 60) : ""
            let separateArtist = [0,2,4,6,7,8,9,12,13,14,15,17,18,19].contains(index)
            let facts = [notes.year == "—" ? "" : notes.year, notes.genre,
                        (notes.fallback ? "现有 " : "") + "\(tracks.count) 首", duration, notes.label]
                .map(unique)
            let meta = ([separateArtist ? "" : byline] + facts).filter { !$0.isEmpty }.joined(separator: "  /  ")
            let albumCopy = unique(notes.copy)
            let bio = unique(notes.bio)
            let intro = albumCopy.isEmpty ? bio : albumCopy
            let secondary = albumCopy.isEmpty ? "" : bio
            let trackLine = tracks.enumerated()
                .map { String(format: "%02d %@", $0.offset + 1, $0.element.title.albumText) }
                .joined(separator: "    ")
            let relatedLine = notes.related.isEmpty ? "" : "其他专辑  " + notes.related.map { $0.0 }.joined(separator: "、")
            preview.accessibilityLabel = albumDetails(title: title, artist: artist)

            let body = [intro, secondary].filter { !$0.isEmpty }.joined(separator: "\n")
            let count = tracks.count
            let length = intro.count + secondary.count
            let sparse = count <= 6 && length <= 70 && trackLine.count <= 110
            let dense = count > 16 || length > 240 || trackLine.count > 300
            let unit = h / 1350
            // Scale the artwork and its anchored labels together, keeping the footer fixed.
            let u = unit * (sparse ? 1.09 : dense ? 0.72 : 0.92)
            let serif = [0,1,4,5,6,12,14,16,18,19].contains(index)
            func label(_ text: String,_ x: CGFloat,_ baseline: CGFloat,_ size: CGFloat,_ width: CGFloat, serif: Bool = false, color: UIColor? = nil) {
                let font = serif ? song(size * u, bold: true) : UIFont.systemFont(ofSize: size * u, weight: .medium)
                typeset(text, in: CGRect(x: x, y: baseline - size * u * 1.2, width: width, height: size * u * 1.7),
                        font: font, color: color ?? ink, wrap: false)
            }
            func bigTitle(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ size: CGFloat,
                          _ color: UIColor, height: CGFloat) {
                let weight: UIFont.Weight = [3,9,17].contains(index) ? .black : .heavy
                var face = serif ? song(size * u, bold: true) : UIFont.systemFont(ofSize: size * u, weight: weight)
                if index == 0 || index == 12 {
                    let skew = CGAffineTransform(a: 1, b: 0, c: 0.14, d: 1, tx: 0, ty: 0)
                    face = UIFont(descriptor: face.fontDescriptor.withMatrix(skew), size: size * u)
                }
                var heading = title
                if [6,13].contains(index), (3...6).contains(title.count), !title.contains(" ") {
                    let n = (title.count + 1) / 2
                    heading = String(title.prefix(n)) + "\n" + String(title.dropFirst(n))
                }
                if index == 8 {
                    let letters = Array(title)
                    let columns = min(4, max(1, (letters.count + 6) / 7))
                    let rows = (letters.count + columns - 1) / columns
                    let columnWidth = w / CGFloat(columns)
                    for column in 0..<columns {
                        let start = column * rows
                        let part = letters.dropFirst(start).prefix(rows)
                        let vertical = part.map { String($0) }.joined(separator: "\n")
                        let left = x + w - CGFloat(column + 1) * columnWidth
                        typeset(vertical, in: CGRect(x: left, y: y * u, width: columnWidth, height: height * u),
                                font: face, color: color, wrap: false)
                    }
                    return
                }
                typeset(heading, in: CGRect(x: x, y: y * u, width: w, height: height * u),
                        font: face, color: color, trailing: index == 5 || index == 13,
                        splitInk: index == 2 ? accent : nil)
            }
            func artIn(_ path: UIBezierPath, filter: String? = nil) {
                c.saveGState()
                path.addClip()
                let b = path.bounds
                var image = art
                if let filter, let input = CIImage(image: art) {
                    var args: [String: Any] = [:]
                    if filter == "CIColorControls" { args[kCIInputSaturationKey] = 0 }
                    let result = input.applyingFilter(filter, parameters: args)
                    if let cg = filters.createCGImage(result, from: input.extent) { image = UIImage(cgImage: cg) }
                }
                if image.size.width > 0, image.size.height > 0 {
                    let s = max(b.width / image.size.width, b.height / image.size.height)
                    let w = s * image.size.width, hh = s * image.size.height
                    image.draw(in: CGRect(x: b.midX - w / 2, y: b.midY - hh / 2, width: w, height: hh))
                }
                c.restoreGState()
            }
            func poly(_ points: [(CGFloat, CGFloat)]) -> UIBezierPath {
                let p = UIBezierPath()
                for (i, pt) in points.enumerated() {
                    let q = CGPoint(x: pt.0, y: pt.1 * u)
                    if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
                }
                p.close()
                return p
            }
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ hh: CGFloat) -> UIBezierPath {
                UIBezierPath(rect: CGRect(x: x, y: y * u, width: w, height: hh * u))
            }
            func content(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, color: UIColor? = nil) {
                let col = color ?? ink
                let top = y * u
                let foot = h - (relatedLine.isEmpty ? 72 : 112) * unit
                let available = foot - top - 12 * unit
                let size: CGFloat = (sparse ? 40 : dense ? 23 : 30) * sqrt(unit)
                let face = serif ? song(size, bold: false) : UIFont.systemFont(ofSize: size)
                let listFace = UIFont.systemFont(ofSize: size * 0.86, weight: .medium)
                let left: CGFloat = index == 8 ? 300 : 54
                let span = 846 - left
                let weight = CGFloat(trackLine.count) / CGFloat(max(1, trackLine.count + body.count))
                let share = body.isEmpty ? 1 : trackLine.isEmpty ? 0 : min(0.72, max(0.22, weight))
                func flow(_ text: String, _ box: CGRect, _ font: UIFont, _ tint: UIColor, columns: Bool) {
                    guard !text.isEmpty else { return }
                    guard columns, box.width >= 450, text.count > 16 else {
                        typeset(text, in: box, font: font, color: tint)
                        return
                    }
                    let middle = text.index(text.startIndex, offsetBy: text.count / 2)
                    let split = text[middle...].prefix(min(12, text.count / 6)).firstIndex(where: { $0.isWhitespace }) ?? middle
                    let w = (box.width - 22) / 2
                    let first = CGRect(x: box.minX, y: box.minY, width: w, height: box.height)
                    typeset(String(text[..<split]), in: first, font: font, color: tint)
                    typeset(String(text[split...]).trimmingCharacters(in: .whitespacesAndNewlines),
                            in: first.offsetBy(dx: w + 22, dy: 0), font: font, color: tint)
                }
                if index == 2 {
                    // The diagonal reaches the copy column at 720. Continue below the arcs.
                    let upper = CGRect(x: x, y: top, width: width, height: 468 * u)
                    let lower = CGRect(x: left, y: 1126 * u, width: span, height: foot - 1126 * u)
                    if body.isEmpty || trackLine.isEmpty {
                        let text = body.isEmpty ? trackLine : body
                        let font = body.isEmpty ? listFace : face
                        let fraction = upper.width * upper.height / (upper.width * upper.height + lower.width * lower.height)
                        let split = Int(CGFloat(text.count) * fraction)
                        flow(String(text.prefix(split)), upper, font, col, columns: false)
                        flow(String(text.dropFirst(split)), lower, font, col, columns: dense)
                    } else {
                        let copyBelow = !sparse && body.count >= trackLine.count
                        flow(copyBelow ? trackLine : body, upper, copyBelow ? listFace : face, col, columns: false)
                        flow(copyBelow ? body : trackLine, lower, copyBelow ? face : listFace, col, columns: dense)
                    }
                } else if [4,13,14,17].contains(index) && share > 0 && share < 1 {
                    let listWidth = (span - 28) * min(0.56, max(0.28, share))
                    let copyBox = CGRect(x: left, y: top, width: span - listWidth - 28, height: available)
                    flow(body, copyBox, face, col, columns: dense)
                    flow(trackLine, CGRect(x: 846 - listWidth, y: top, width: listWidth, height: available),
                         listFace, index == 14 ? accent : col, columns: false)
                } else {
                    let listTop = foot - available * share
                    let besideImage = ([18,19].contains(index) && listTop < 1090 * u)
                        || (index == 9 && listTop < 870 * u)
                    let textBottom = trackLine.isEmpty ? foot : listTop - 10 * unit
                    flow(body, CGRect(x: x, y: top, width: width, height: textBottom - top),
                         face, col, columns: dense || (index == 7 && !sparse))
                    let listBox = CGRect(x: besideImage ? x : left, y: listTop,
                                         width: besideImage ? width : span, height: foot - listTop)
                    flow(trackLine, listBox,
                         listFace, col, columns: dense)
                }
                fill(left, foot, span, 2, col.withAlphaComponent(0.55))
                typeset(relatedLine, in: CGRect(x: left, y: foot + 5 * unit, width: span, height: 38 * unit),
                        font: song(18 * unit, bold: false), color: col.withAlphaComponent(0.75))
                typeset("Virelai", in: CGRect(x: 696, y: h - 60 * unit, width: 150, height: 48 * unit),
                        font: song(26 * unit, bold: true), color: col, wrap: false)
            }

            func cutout(_ center: CGFloat, _ base: CGFloat, _ width: CGFloat) {
                guard let portrait else { return }
                let size = width * min(1,u)
                c.saveGState()
                c.setShadow(offset:CGSize(width:4,height:7),blur:10,color:tone(0,0.38).cgColor)
                portrait.draw(in:CGRect(x:center-size/2,y:base*u-size,width:size,height:size))
                c.restoreGState()
            }
            switch index {
            case 0: // 纸缝: full-bleed cover, torn lower edge, masthead on paper
                artIn(poly([(0, 300), (900, 300), (900, 700), (700, 742), (470, 706), (240, 756), (0, 716)]))
                bigTitle(48, 24, 790, 104, ink, height: 180)
                label(byline, 54, 268 * u, 34, 400, serif: true)
                label(meta, 560, 806 * u, 25, 292)
                content(54, 836, 792)
            case 1: // 人物刊: monochrome cover, colour inset, cream lower sheet
                if portrait != nil {
                    fill(0,0,900,760*u,tone(0x1D5446))
                    fill(58,72*u,494,688*u,tone(0xE9DEBE))
                    cutout(380,760,651)
                } else {
                    artIn(rect(0, 0, 900, 760), filter: "CIColorControls")
                }
                fill(0, 760 * u, 900, h - 760 * u, tone(0xF2EDE2))
                tile(612, 596 * u, 232, 232 * u, 4, 0.05)
                bigTitle(48, 795, 530, 88, ink, height: 130)
                label(meta, 54, 966 * u, 25, 700)
                content(54, 998, 792)
            case 2: // 衣摆套印: diagonal cover panel, overprint arcs, right column
                artIn(poly([(0, 210), (480, 210), (540, 720), (900, 1080), (0, 1080)]))
                c.saveGState()
                c.clip(to: CGRect(x: 0, y: 720*u, width: 900, height: 400*u))
                for i in 0..<4 {
                    c.setStrokeColor((i % 2 == 0 ? accent : tone(0x27313D)).cgColor)
                    c.setLineWidth(26 * u)
                    c.strokeEllipse(in: CGRect(x: -420, y: (760 + CGFloat(i) * 74) * u, width: 1180, height: 560 * u))
                }
                c.restoreGState()
                bigTitle(48, 20, 600, 92, ink, height: 138)
                label(byline, 676, 84 * u, 40, 180, serif: true)
                label(meta, 676, 140 * u, 23, 180)
                content(560, 240, 292)
            case 3: // 同岸异版: cover band, red route line, title beneath
                artIn(rect(0, 0, 900, 560))
                let route = UIBezierPath()
                route.move(to: CGPoint(x: 120, y: 540 * u))
                route.addCurve(to: CGPoint(x: 760, y: 60 * u),
                               controlPoint1: CGPoint(x: 420, y: 470 * u),
                               controlPoint2: CGPoint(x: 560, y: 260 * u))
                accent.setStroke(); route.lineWidth = 4; route.stroke()
                bigTitle(48, 586, 792, 96, ink, height: 180)
                label(meta, 54, 812 * u, 26, 792)
                content(54, 848, 792)
            case 4: // 釉面残响: faceted mosaic of cover crops over mint paper
                let cells: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
                    (40, 30, 300, 250), (356, 30, 250, 180), (622, 30, 238, 300),
                    (40, 296, 210, 230), (266, 226, 330, 300), (622, 346, 238, 180),
                    (40, 542, 330, 150), (386, 542, 210, 150)
                ]
                for (i, cell) in cells.enumerated() {
                    tile(cell.0, cell.1 * u, cell.2, cell.3 * u, 3, CGFloat(i % 3 - 1) * 0.012)
                }
                bigTitle(48, 712, 560, 92, ink, height: 212)
                label(byline, 660, 770 * u, 40, 190, serif: true)
                label(meta, 660, 826 * u, 23, 190)
                content(54, 952, 792)
            case 5: // 脊线重组: torn cover shard, title lower right
                let panel = poly([(120, 40), (700, 0), (860, 300), (760, 640), (420, 720), (140, 560), (60, 260)])
                if portrait == nil {
                    artIn(panel)
                } else {
                    accent.withAlphaComponent(0.68).setFill()
                    panel.fill()
                }
                cutout(454,685,478)
                bigTitle(430, 730, 430, 84, ink, height: 120)
                label(meta, 436, 890 * u, 25, 420)
                label("唱片手记", 54, 936 * u, 23, 300)
                content(54, 972, 792)
            case 6: // 银墨内页: dark sheet, silver cover top right
                artIn(rect(430, 0, 470, 470), filter: "CIColorControls")
                bigTitle(48, 44, 360, 96, ink, height: 380)
                label(byline, 54, 500 * u, 40, 340, serif: true)
                label(meta, 54, 562 * u, 24, 760)
                content(54, 620, 792)
            case 7: // 潮位折页: chevron-cut cover band, two-column text
                artIn(poly([(0, 120), (900, 120), (900, 560), (450, 690), (0, 560)]))
                bigTitle(48, 8, 620, 84, ink, height: 104)
                label(byline, 700, 84 * u, 38, 160, serif: true)
                label(meta, 54, 724 * u, 25, 792)
                content(54, 762, 792)
            case 8: // 声场切片: red spine, sliced cover bars
                fill(0, 0, 250, h, accent)
                for i in 0..<9 {
                    let w = 560 - CGFloat(abs(i - 4)) * 52
                    tile(280, (60 + CGFloat(i) * 52) * u, w, 38 * u)
                }
                cutout(464,526,453)
                bigTitle(40, 48, 170, 92, tone(0xF6E8C8), height: 850)
                label(byline, 54, 980 * u, 36, 180, serif: true, color: tone(0xF6E8C8))
                label(meta, 54, 1040 * u, 22, 180, color: tone(0xF6E8C8))
                content(300, 580, 546)
            case 9: // 压字封套: giant title over cover strip, small inset
                artIn(rect(0, 0, 900, 430))
                fill(0, 430 * u, 900, h - 430 * u, paper)
                bigTitle(40, 444, 820, 150, accent, height: 178)
                tile(646, 656 * u, 200, 200 * u, 3)
                label(byline, 54, 680 * u, 42, 400, serif: true)
                label(meta, 54, 748 * u, 25, 560)
                content(54, 800, 560)
            case 10: // 夜光唱标: vinyl grooves, circular cover, lime masthead
                for i in 0..<16 {
                    c.setStrokeColor(UIColor.white.withAlphaComponent(0.14).cgColor)
                    c.setLineWidth(2)
                    let r = (150 + CGFloat(i) * 26) * u
                    c.strokeEllipse(in: CGRect(x: 450 - r, y: 330 * u - r, width: r * 2, height: r * 2))
                }
                fill(0, 660 * u, 900, h - 660 * u, paper)
                tile(270, 150 * u, 360, 360 * u, 180 * u)
                bigTitle(48, 678, 792, 96, accent, height: 200)
                label(meta, 54, 922 * u, 26, 792)
                content(54, 962, 792)
            case 11: // 双面磁带: SIDE A / SIDE B split panels
                fill(0, 0, 900, 470 * u, tone(0x1E2A26))
                tile(90, 70 * u, 320, 320 * u, 160 * u)
                tile(490, 70 * u, 320, 320 * u, 160 * u, 0, filter: "CIColorControls")
                label("SIDE A", 54, 540 * u, 24, 300)
                bigTitle(48, 558, 792, 88, ink, height: 176)
                label(meta, 54, 776 * u, 25, 792)
                fill(0, 820 * u, 900, h - 820 * u, tone(0x17352B))
                label("SIDE B", 54, 884 * u, 24, 300, color: tone(0xEFE7D6))
                content(54, 912, 792, color: tone(0xEFE7D6))
            case 12: // 手记边页: ruled notebook, tilted polaroid
                for i in 0..<24 {
                    fill(0, (90 + CGFloat(i) * 54) * u, 900, 1.5, tone(0xC9BFA8, 0.38))
                }
                fill(636, 84 * u, 216, 262 * u, .white)
                tile(650, 98 * u, 188, 188 * u, 2, 0.03)
                bigTitle(48, 44, 560, 88, ink, height: 190)
                label(byline, 54, 300 * u, 40, 400, serif: true)
                label(meta, 54, 362 * u, 25, 560)
                content(54, 460, 792)
            case 13: // 港口索引: diagonal cover, wave rules, title right
                let panel = poly([(0, 0), (480, 0), (488, 410), (0, 700)])
                if portrait == nil {
                    artIn(panel)
                } else {
                    accent.withAlphaComponent(0.68).setFill()
                    panel.fill()
                }
                for i in 0..<5 {
                    let wave = UIBezierPath()
                    wave.move(to: CGPoint(x: 0, y: (640 + CGFloat(i) * 34) * u))
                    wave.addCurve(to: CGPoint(x: 900, y: (560 + CGFloat(i) * 34) * u),
                                  controlPoint1: CGPoint(x: 300, y: (560 + CGFloat(i) * 34) * u),
                                  controlPoint2: CGPoint(x: 600, y: (720 + CGFloat(i) * 34) * u))
                    accent.withAlphaComponent(0.5).setStroke()
                    wave.lineWidth = 2.5
                    wave.stroke()
                }
                cutout(251,501,446)
                bigTitle(510, 40, 350, 92, accent, height: 234)
                label(byline, 700, 330 * u, 38, 160, serif: true)
                label(meta, 54, 850 * u, 25, 792)
                content(54, 892, 792)
            case 14: // 放大机: grey band, big circular cover overlapping dark sheet
                artIn(rect(0, 0, 900, 330), filter: "CIColorControls")
                tile(520, 170 * u, 330, 330 * u, 165 * u)
                bigTitle(48, 364, 450, 88, ink, height: 186)
                label(byline, 54, 612 * u, 40, 400, serif: true)
                label(meta, 54, 672 * u, 25, 560)
                content(54, 730, 792)
            case 15: // 回声谱: wave-cut cover band, ruled track columns
                let wave = UIBezierPath()
                wave.move(to: CGPoint(x: 0, y: 250 * u))
                wave.addCurve(to: CGPoint(x: 900, y: 250 * u),
                              controlPoint1: CGPoint(x: 300, y: 90 * u),
                              controlPoint2: CGPoint(x: 600, y: 430 * u))
                wave.addLine(to: CGPoint(x: 900, y: 560 * u))
                wave.addCurve(to: CGPoint(x: 0, y: 560 * u),
                              controlPoint1: CGPoint(x: 600, y: 700 * u),
                              controlPoint2: CGPoint(x: 300, y: 400 * u))
                wave.close()
                artIn(wave)
                bigTitle(48, 22, 620, 92, ink, height: 154)
                label(byline, 720, 96 * u, 38, 140, serif: true)
                label(meta, 54, 760 * u, 25, 792)
                content(54, 806, 792)
            case 16: // 折角信封: envelope paper, framed tilted cover
                let panel = poly([(0, 0), (900, 0), (450, 560)])
                if portrait == nil {
                    artIn(panel)
                } else {
                    accent.withAlphaComponent(0.68).setFill()
                    panel.fill()
                }
                c.saveGState()
                c.translateBy(x: 450, y: 330 * u)
                c.rotate(by: -0.045)
                fill(-215, -215 * u, 430, 430 * u, .white)
                c.restoreGState()
                if portrait == nil { tile(252, 132 * u, 396, 396 * u, 2, -0.045) }
                cutout(453,516,357)
                bigTitle(48, 604, 792, 92, ink, height: 208)
                label(meta, 54, 862 * u, 26, 792)
                content(54, 908, 792)
            case 17: // 凸版通告: red header, diagonal cover strip, tan body
                fill(0, 0, 900, 430 * u, accent)
                bigTitle(48, 32, 792, 110, tone(0xF6E8C8), height: 202)
                label(byline, 54, 300 * u, 44, 350, serif: true, color: tone(0xF6E8C8))
                label(meta, 430, 312 * u, 25, 420, color: tone(0xF6E8C8))
                artIn(poly([(0, 430), (900, 430), (900, 700), (0, 860)]))
                content(54, 920, 792)
            case 18: // 潮池镜面: text column left, mirrored cover strips right
                for i in 0..<3 {
                    tile(560, (40 + CGFloat(i) * 330) * u, 300, 300 * u, 2,
                         0, filter: i == 1 ? "CIColorControls" : nil)
                }
                bigTitle(48, 44, 480, 92, ink, height: 190)
                label(byline, 54, 300 * u, 40, 400, serif: true)
                label(meta, 54, 362 * u, 24, 470)
                content(54, 412, 470)
            default: // 终曲长卷: film strips left, long-scroll text right
                for i in 0..<3 {
                    tile(32, (30 + CGFloat(i) * 360) * u, 230, 330 * u, 2, 0.02,
                         filter: i == 1 ? "CIColorControls" : nil)
                }
                bigTitle(300, 44, 560, 92, ink, height: 190)
                label(byline, 300, 300 * u, 40, 400, serif: true)
                label(meta, 300, 362 * u, 24, 560)
                content(300, 470, 540)
            }
            // Anchor each object to the artwork, above the dynamic text columns.
            let layouts: [(String, CGFloat, CGFloat, CGFloat)] = [
                ("calendar",135,420,144), ("phones",744,422,175), ("tape",216,224,210),
                ("ticket",730,436,248), ("star",756,158,141), ("calendar",197,735,158),
                ("tape",593,66,188), ("ticket",706,526,248), ("phones",725,382,164),
                ("tape",733,661,174), ("phones",737,457,192), ("star",448,377,121),
                ("calendar",735,326,148), ("ticket",226,533,241), ("star",758,168,128),
                ("phones",695,551,158), ("tape",445,128,211), ("ticket",665,677,255),
                ("calendar",735,380,132), ("tape",156,368,165)
            ]
            let (kind, x, y, width) = layouts[index]
            let side = width * min(1, u)
            let box = CGRect(x: x-side/2, y: y*u-side/2, width: side, height: side)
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
                    let year = String(notes.year.prefix(4))
                    if year.count == 4 && Int(year) != nil {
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
            func bevel(_ end: CGPoint, _ stops: [CGFloat], _ levels: [CGFloat]) {
                let colors = levels.map { UIColor(white: $0 < 0 ? 0 : 1, alpha: abs($0)).cgColor }
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                             colors: colors as CFArray, locations: stops) {
                    c.drawLinearGradient(gradient,start:.zero,end:end,options:[])
                }
            }
            bevel(CGPoint(x:900,y:0),[0,0.008,0.018,0.035,0.045,0.051,0.067,0.965,0.985,1],
                  [-0.57,-0.14,0.34,0,-0.33,0.25,0,0,0.13,-0.48])
            bevel(CGPoint(x:0,y:h),[0,0.006,0.017,0.98,0.994,1],[0.51,0.16,0,0,-0.21,-0.53])

        }
    }
}

enum StoreImprint {
    static func draw(in c: CGContext, footer: CGFloat, ink: UIColor, index: Int) {
        // Folded V and an intentionally non-scannable registration mark.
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
        for row in 0..<17 {
            for col in 0..<17 {
                let a = min(row,16-row), b = min(col,16-col)
                let finder = a<5 && b<5 && (row<5 || col<5)
                let on = finder ? (a == 0 || b == 0 || a == 4 || b == 4 || (a == 2 && b == 2))
                                : (row*11+col*7+row*col+index)%13 < 6
                if on { c.fill(CGRect(x:769+CGFloat(col*5),y:footer+21+CGFloat(row*5),width:5,height:5)) }
            }
        }
    }

    static func image(width: CGFloat, ink: UIColor, index: Int) -> UIImage {
        let scale = width/900
        return UIGraphicsImageRenderer(size:CGSize(width:width,height:128*scale)).image { output in
            output.cgContext.scaleBy(x:scale,y:scale)
            draw(in:output.cgContext,footer:0,ink:ink,index:index)
        }
    }
}
#endif
