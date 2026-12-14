#if STORE_EDITION
import UIKit
import CoreImage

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
        if isViewLoaded { paint() }
    }
    private let preview = UIImageView()
    private let status = UILabel()
    private let styles = UIStackView()
    private let tools = UIStackView()
    private let ratios = UISegmentedControl(items: ["3:4", "9:16", "长图"])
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
        for row in [styles, tools] {
            row.spacing = 6
            view.addSubview(row)
        }
        view.addSubview(preview)
        func button(_ row: UIStackView, _ symbol: String, _ title: String, _ action: @escaping (StorePrint, UIButton) -> Void) {
            let b = UIButton(type: .system)
            b.tintColor = .white
            b.backgroundColor = UIColor.white.withAlphaComponent(0.09)
            b.layer.cornerRadius = 22
            b.setImage(UIImage(systemName: symbol), for: .normal)
            b.accessibilityLabel = title
            b.widthAnchor.constraint(equalToConstant: 44).isActive = true
            b.addAction(UIAction { [weak self, weak b] _ in
                if let self, let b { action(self, b) }
            }, for: .touchUpInside)
            row.addArrangedSubview(b)
        }
        button(styles, "chevron.left", "上一款") { vc,_ in vc.turn(-1) }
        status.textAlignment = .center
        status.adjustsFontSizeToFitWidth = true
        styles.addArrangedSubview(status)
        button(styles, "chevron.right", "下一款") { vc,_ in vc.turn(1) }
        button(styles, "xmark", "关闭") { vc,_ in vc.dismiss(animated: true) }
        ratios.selectedSegmentIndex = 0
        ratios.addAction(UIAction { [weak self] _ in self?.paint() }, for: .valueChanged)
        tools.addArrangedSubview(ratios)
        button(tools, "arrow.down.to.line", "保存") { vc,_ in vc.export(nil) }
        button(tools, "square.and.arrow.up", "分享") { vc,b in vc.export(b) }
        paint()
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let r = view.safeAreaLayoutGuide.layoutFrame.insetBy(dx: 10, dy: 10)
        if r.width > r.height && r.width >= 570 {
            let controls = min(360,max(272,r.width*0.42))
            styles.frame = CGRect(x:r.maxX-controls,y:r.midY-52,width:controls,height:44)
            tools.frame = styles.frame.offsetBy(dx:0,dy:60)
            preview.frame = CGRect(x:r.minX,y:r.minY,width:r.width-controls-12,height:r.height)
            return
        }
        let w = min(r.width, 360)
        tools.frame = CGRect(x: r.midX-w/2, y: r.maxY-44, width: w, height: 44)
        styles.frame = tools.frame.offsetBy(dx: 0, dy: -54)
        preview.frame = CGRect(x: r.minX, y: r.minY, width: r.width, height: max(1,r.height-108))
    }
    private func export(_ source: UIButton?) {
        let height: CGFloat = [1200,1600,2000][ratios.selectedSegmentIndex]
        guard let data = render(height:height,scale:2).pngData() else { return }
        let controller: UIViewController
        if let source {
            controller = UIActivityViewController(activityItems: [data], applicationActivities: nil)
            controller.popoverPresentationController?.sourceView = source
            controller.popoverPresentationController?.sourceRect = source.bounds
        } else {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Virelai-\(UUID().uuidString).png")
            do { try data.write(to: url, options: .atomic) }
            catch { status.text = "导出失败"; return }
            controller = UIDocumentPickerViewController(forExporting: [url], asCopy: false)
        }
        present(controller, animated: true)
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let p = touch.location(in:view)
        let allowed = p.x > 24 && !styles.frame.contains(p) && !tools.frame.contains(p)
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
            if !reduced { preview.transform = CGAffineTransform(translationX:CGFloat(step)*36,y:0) }
        }
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.36,
                       delay: 0, usingSpringWithDamping: 0.87, initialSpringVelocity: 0,
                       options: [.allowUserInteraction,.beginFromCurrentState]) { self.preview.transform = .identity }
    }

    private func paint() {
        status.text = "\(index+1) / 20 · \(names[index])"
        preview.image = render(height: [1200,1600,2000][ratios.selectedSegmentIndex], scale: 1)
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

    private func render(height h: CGFloat, scale: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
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
            let u = h / 1350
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
            func label(_ text: String,_ x: CGFloat,_ baseline: CGFloat,_ size: CGFloat,_ width: CGFloat, serif: Bool = false, color: UIColor? = nil) {
                let scaled = size * u
                let base = UIFont.systemFont(ofSize:scaled,weight:scaled >= 48 ? .bold : .medium)
                let face = serif ? UIFont(name:"STSongti-SC-Bold",size:scaled) ?? base : base
                let measured = (text.albumText as NSString).size(withAttributes:[.font:face]).width
                let font = face.withSize(scaled * max(0.68,min(1,width/max(1,measured))))
                let style = NSMutableParagraphStyle()
                style.lineBreakMode = .byTruncatingTail
                (text.albumText as NSString).draw(in:CGRect(x:x,y:baseline-font.ascender,width:width,height:font.lineHeight+3),
                    withAttributes:[.font:font,.foregroundColor:color ?? ink,.paragraphStyle:style])
            }
            fill(0, 0, 900, h, paper)
            let record = tracks.first ?? track
            let title = record.album.isEmpty ? record.title : record.album
            let artist = notes.artist.isEmpty ? record.artist : notes.artist
            let described = notes.descriptions(tracks)
            let seconds = tracks.map(\.duration).filter { $0.isFinite && $0 > 0 && $0 < 86400 }
            let duration = seconds.count == tracks.count && !seconds.isEmpty
                ? String(format: "%d:%02d", Int(seconds.reduce(0, +)) / 60, Int(seconds.reduce(0, +)) % 60) : ""
            let meta = [artist, notes.year == "—" ? "" : notes.year, notes.genre,
                        (notes.fallback ? "现有 " : "") + "\(tracks.count) 首", duration, notes.label]
                .filter { !$0.isEmpty }.joined(separator: "  /  ")
            let trackLine = tracks.enumerated()
                .map { String(format: "%02d %@", $0.offset + 1, $0.element.title.albumText) }
                .joined(separator: "    ")
            let relatedLine = notes.related.isEmpty ? "" : "其他专辑  " + notes.related.map { $0.0 }.joined(separator: "、")
            preview.accessibilityLabel = albumDetails(title: title, artist: artist)

            func para(_ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat,
                      _ size: CGFloat, _ color: UIColor, lines: Int = 6) {
                guard !text.albumText.isEmpty else { return }
                let font = UIFont(name: "STSongti-SC-Regular", size: size * u)
                    ?? UIFont.systemFont(ofSize: size * u)
                let style = NSMutableParagraphStyle()
                style.lineSpacing = size * u * 0.42
                style.lineBreakMode = .byTruncatingTail
                (text.albumText as NSString).draw(
                    in: CGRect(x: x, y: y, width: w, height: font.lineHeight * CGFloat(lines) + size * u * 0.42 * CGFloat(lines)),
                    withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
            }
            func bigTitle(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ size: CGFloat, _ color: UIColor) {
                // Two-line serif masthead, shrinking only when the title is long.
                let font0 = UIFont(name: "STSongti-SC-Bold", size: size * u)
                    ?? UIFont.systemFont(ofSize: size * u, weight: .bold)
                let style = NSMutableParagraphStyle()
                style.lineSpacing = size * u * 0.08
                style.lineBreakMode = .byTruncatingTail
                (title.albumText as NSString).draw(
                    in: CGRect(x: x, y: y, width: w, height: size * u * 2.35),
                    withAttributes: [.font: font0, .foregroundColor: color, .paragraphStyle: style])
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
            func footerBlock(_ x: CGFloat = 54, _ w: CGFloat = 792, color: UIColor? = nil) {
                let col = color ?? ink
                fill(x, h - 196 * u, w, 2, col.withAlphaComponent(0.55))
                para(trackLine, x, h - 182 * u, w, 25, col, lines: 2)
                if !relatedLine.isEmpty {
                    para(relatedLine, x, h - 98 * u, w, 21, col.withAlphaComponent(0.75), lines: 1)
                }
                label(names[index] + "  ·  " + String(format: "%02d / 20", index + 1),
                      x, h - 34 * u, 22, w * 0.6, color: col)
                label("Virelai", x + w - 150, h - 34 * u, 26, 150, serif: true, color: col)
            }
            func introBlock(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, color: UIColor? = nil, lines: Int = 5) {
                let col = color ?? ink
                para(described.album, x, y * u, w, 27, col, lines: lines)
                if described.artist != described.album, !described.artist.isEmpty,
                   y + CGFloat(lines) * 40 + 140 < 1150 {
                    para(described.artist, x, (y + CGFloat(lines) * 40 + 14) * u, w, 23,
                         col.withAlphaComponent(0.78), lines: 3)
                }
            }

            switch index {
            case 0: // 纸缝: full-bleed cover, torn lower edge, masthead over sky
                artIn(poly([(0, 0), (900, 0), (900, 700), (700, 742), (470, 706), (240, 756), (0, 716)]))
                bigTitle(48, 44 * u, 700, 104, ink)
                label(artist, 54, 268 * u, 34, 400, serif: true)
                label(meta, 560, 806 * u, 25, 292)
                introBlock(54, 836, 792, lines: 4)
                footerBlock()
            case 1: // 人物刊: monochrome cover, colour inset, cream lower sheet
                artIn(rect(0, 0, 900, 760), filter: "CIColorControls")
                fill(0, 760 * u, 900, h - 760 * u, tone(0xF2EDE2))
                tile(612, 596 * u, 232, 232, 4, 0.05)
                bigTitle(48, 792 * u, 640, 88, ink)
                label(meta, 54, 1006 * u, 25, 700)
                introBlock(54, 1032, 540, lines: 2)
                footerBlock()
            case 2: // 衣摆套印: diagonal cover panel, overprint arcs, right column
                artIn(poly([(0, 210), (560, 210), (900, 1080), (0, 1080)]))
                for i in 0..<4 {
                    c.setStrokeColor((i % 2 == 0 ? accent : tone(0x27313D)).cgColor)
                    c.setLineWidth(26 * u)
                    c.strokeEllipse(in: CGRect(x: -420, y: (760 + CGFloat(i) * 74) * u, width: 1180, height: 560 * u))
                }
                bigTitle(48, 40 * u, 620, 92, ink)
                label(artist, 676, 84 * u, 40, 180, serif: true)
                label(meta, 676, 140 * u, 23, 180)
                para(trackLine, 54, 176 * u, 792, 24, ink, lines: 1)
                introBlock(560, 300, 292, lines: 7)
                footerBlock()
            case 3: // 同岸异版: cover band, red route line, title beneath
                artIn(rect(0, 0, 900, 560))
                let route = UIBezierPath()
                route.move(to: CGPoint(x: 120, y: 540 * u))
                route.addCurve(to: CGPoint(x: 760, y: 60 * u),
                               controlPoint1: CGPoint(x: 420, y: 470 * u),
                               controlPoint2: CGPoint(x: 560, y: 260 * u))
                accent.setStroke(); route.lineWidth = 4; route.stroke()
                bigTitle(48, 592 * u, 792, 96, ink)
                label(meta, 54, 812 * u, 26, 792)
                introBlock(54, 848, 792, lines: 4)
                footerBlock()
            case 4: // 釉面残响: faceted mosaic of cover crops over mint paper
                let cells: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
                    (40, 30, 300, 250), (356, 30, 250, 180), (622, 30, 238, 300),
                    (40, 296, 210, 230), (266, 226, 330, 300), (622, 346, 238, 180),
                    (40, 542, 330, 150), (386, 542, 210, 150)
                ]
                for (i, cell) in cells.enumerated() {
                    tile(cell.0, cell.1 * u, cell.2, cell.3 * u, 3, CGFloat(i % 3 - 1) * 0.012)
                }
                bigTitle(48, 730 * u, 560, 92, ink)
                label(artist, 660, 770 * u, 40, 190, serif: true)
                label(meta, 660, 826 * u, 23, 190)
                introBlock(54, 952, 540, lines: 4)
                para(trackLine, 640, 952 * u, 210, 24, ink, lines: 4)
                footerBlock()
            case 5: // 脊线重组: torn cover shard, title lower right
                artIn(poly([(120, 40), (700, 0), (860, 300), (760, 640), (420, 720), (140, 560), (60, 260)]))
                bigTitle(430, 700 * u, 430, 84, ink)
                label(meta, 436, 906 * u, 25, 420)
                label("唱片手记", 54, 940 * u, 23, 300)
                introBlock(54, 972, 792, lines: 3)
                footerBlock()
            case 6: // 银墨内页: dark sheet, silver cover top right
                artIn(rect(430, 0, 470, 470), filter: "CIColorControls")
                bigTitle(48, 44 * u, 360, 96, ink)
                label(artist, 54, 500 * u, 40, 340, serif: true)
                label(meta, 54, 562 * u, 24, 760)
                introBlock(54, 620, 792, lines: 6)
                footerBlock()
            case 7: // 潮位折页: chevron-cut cover band, two-column text
                artIn(poly([(0, 120), (900, 120), (900, 560), (450, 690), (0, 560)]))
                bigTitle(48, 16 * u, 620, 84, ink)
                label(artist, 700, 84 * u, 38, 160, serif: true)
                label(meta, 54, 724 * u, 25, 792)
                para(described.album, 54, 762 * u, 386, 27, ink, lines: 7)
                para(described.artist, 468, 762 * u, 386, 27, ink.withAlphaComponent(0.82), lines: 7)
                footerBlock()
            case 8: // 声场切片: red spine, sliced cover bars
                fill(0, 0, 250, h, accent)
                for i in 0..<9 {
                    let w = 560 - CGFloat(abs(i - 4)) * 52
                    tile(280, (60 + CGFloat(i) * 52) * u, w, 38 * u)
                }
                c.saveGState()
                c.translateBy(x: 150, y: 120 * u)
                c.rotate(by: .pi / 2)
                label(title, 0, 0, 92, 760, serif: true, color: tone(0xF6E8C8))
                c.restoreGState()
                label(artist, 54, 980 * u, 36, 180, serif: true, color: tone(0xF6E8C8))
                label(meta, 54, 1040 * u, 22, 180, color: tone(0xF6E8C8))
                introBlock(300, 580, 546, lines: 6)
                footerBlock(300, 546)
            case 9: // 压字封套: giant title over cover strip, small inset
                artIn(rect(0, 0, 900, 430))
                fill(0, 430 * u, 900, h - 430 * u, paper)
                bigTitle(40, 250 * u, 820, 150, accent)
                tile(646, 560 * u, 200, 200, 3)
                label(artist, 54, 620 * u, 42, 400, serif: true)
                label(meta, 54, 676 * u, 25, 560)
                introBlock(54, 730, 560, lines: 5)
                footerBlock()
            case 10: // 夜光唱标: vinyl grooves, circular cover, lime masthead
                for i in 0..<16 {
                    c.setStrokeColor(UIColor.white.withAlphaComponent(0.14).cgColor)
                    c.setLineWidth(2)
                    let r = (150 + CGFloat(i) * 26) * u
                    c.strokeEllipse(in: CGRect(x: 450 - r, y: 330 * u - r, width: r * 2, height: r * 2))
                }
                tile(270, 150 * u, 360, 360 * u, 180 * u)
                bigTitle(48, 700 * u, 792, 96, accent)
                label(meta, 54, 922 * u, 26, 792)
                introBlock(54, 962, 792, lines: 4)
                footerBlock()
            case 11: // 双面磁带: SIDE A / SIDE B split panels
                fill(0, 0, 900, 470 * u, tone(0x1E2A26))
                tile(90, 70 * u, 320, 320 * u, 160 * u)
                tile(490, 70 * u, 320, 320 * u, 160 * u, 0, filter: "CIColorControls")
                label("SIDE A", 54, 540 * u, 24, 300)
                bigTitle(48, 566 * u, 792, 88, ink)
                label(meta, 54, 776 * u, 25, 792)
                fill(0, 820 * u, 900, h - 820 * u, tone(0x17352B))
                label("SIDE B", 54, 884 * u, 24, 300, color: tone(0xEFE7D6))
                introBlock(54, 912, 792, color: tone(0xEFE7D6), lines: 4)
                footerBlock(color: tone(0xEFE7D6))
            case 12: // 手记边页: ruled notebook, tilted polaroid
                for i in 0..<24 {
                    fill(0, (90 + CGFloat(i) * 54) * u, 900, 1.5, tone(0xC9BFA8, 0.7))
                }
                fill(636, 84 * u, 216, 262 * u, .white)
                tile(650, 98 * u, 188, 188 * u, 2, 0.03)
                bigTitle(48, 60 * u, 560, 88, ink)
                label(artist, 54, 300 * u, 40, 400, serif: true)
                label(meta, 54, 362 * u, 25, 560)
                introBlock(54, 460, 792, lines: 6)
                footerBlock()
            case 13: // 港口索引: diagonal cover, wave rules, title right
                artIn(poly([(0, 0), (900, 0), (900, 430), (0, 700)]))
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
                bigTitle(520, 90 * u, 340, 92, accent)
                label(artist, 700, 330 * u, 38, 160, serif: true)
                label(meta, 54, 850 * u, 25, 792)
                introBlock(54, 892, 500, lines: 5)
                para(trackLine, 600, 892 * u, 246, 24, ink, lines: 5)
                footerBlock()
            case 14: // 放大机: grey band, big circular cover overlapping dark sheet
                artIn(rect(0, 0, 900, 330), filter: "CIColorControls")
                tile(520, 170 * u, 330, 330 * u, 165 * u)
                bigTitle(48, 400 * u, 560, 88, ink)
                label(artist, 54, 612 * u, 40, 400, serif: true)
                label(meta, 54, 672 * u, 25, 560)
                introBlock(54, 730, 540, lines: 6)
                para(trackLine, 646, 730 * u, 210, 24, accent, lines: 7)
                footerBlock()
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
                bigTitle(48, 36 * u, 620, 92, ink)
                label(artist, 720, 96 * u, 38, 140, serif: true)
                label(meta, 54, 760 * u, 25, 792)
                introBlock(54, 806, 792, lines: 4)
                footerBlock()
            case 16: // 折角信封: envelope paper, framed tilted cover
                artIn(poly([(0, 0), (900, 0), (450, 560)]))
                c.saveGState()
                c.translateBy(x: 450, y: 330 * u)
                c.rotate(by: -0.045)
                fill(-215, -215 * u, 430, 430 * u, .white)
                c.restoreGState()
                tile(252, 132 * u, 396, 396 * u, 2, -0.045)
                bigTitle(48, 640 * u, 792, 92, ink)
                label(meta, 54, 862 * u, 26, 792)
                introBlock(54, 908, 792, lines: 3)
                footerBlock()
            case 17: // 凸版通告: red header, diagonal cover strip, tan body
                fill(0, 0, 900, 430 * u, accent)
                bigTitle(48, 48 * u, 792, 110, tone(0xF6E8C8))
                label(artist, 54, 300 * u, 44, 400, serif: true, color: tone(0xF6E8C8))
                label(meta, 430, 312 * u, 25, 420, color: tone(0xF6E8C8))
                artIn(poly([(0, 430), (900, 430), (900, 700), (0, 860)]))
                introBlock(54, 920, 792, lines: 3)
                footerBlock()
            case 18: // 潮池镜面: text column left, mirrored cover strips right
                for i in 0..<3 {
                    tile(560, (40 + CGFloat(i) * 330) * u, 300, 300 * u, 2,
                         0, filter: i == 1 ? "CIColorControls" : nil)
                }
                bigTitle(48, 44 * u, 480, 92, ink)
                label(artist, 54, 300 * u, 40, 400, serif: true)
                label(meta, 54, 362 * u, 24, 470)
                para(trackLine, 54, 430 * u, 470, 25, ink, lines: 4)
                introBlock(54, 640, 470, lines: 7)
                footerBlock()
            default: // 终曲长卷: film strips right, long-scroll text left
                for i in 0..<3 {
                    tile(640, (30 + CGFloat(i) * 360) * u, 230, 330 * u, 2, 0.02,
                         filter: i == 1 ? "CIColorControls" : nil)
                }
                bigTitle(48, 44 * u, 560, 92, ink)
                label(artist, 54, 300 * u, 40, 400, serif: true)
                label(meta, 54, 362 * u, 24, 560)
                introBlock(54, 470, 540, lines: 7)
                footerBlock()
            }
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
