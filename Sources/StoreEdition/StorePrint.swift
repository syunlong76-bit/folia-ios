#if STORE_EDITION
import UIKit
import CoreImage

final class StorePrint: UIViewController, UIGestureRecognizerDelegate {
    private let names = "几何满幅 几何留白 几何圆盘 几何拱门 撕纸双联 撕纸三切 撕纸九宫 撕纸胶片 像素菱镜 像素斜岸 像素回声 像素轨道 胶片波窗 胶片负片 胶片双月 胶片长焦 杂志拼贴 杂志折扇 杂志圆角 杂志邮票".components(separatedBy: " ")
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
            let light = [1,3,4,6,7,9,12,14,16,18,19].contains(index)
            let swatches: [UInt32] = [
                0x17191C, 0xF5EFE3, 0x192334, 0xE5DCD0, 0xF0EAE2,
                0x27202E, 0xE1E8EB, 0xF4EDDB, 0x202C29, 0xF1D6C5,
                0x22202B, 0x142938, 0xD9E6DE, 0x322425, 0xEFE2DB,
                0x1F2120, 0xE5DBCA, 0x25202B, 0xF2EFE8, 0xE8E2D5
            ]
            let rgb = swatches[index]
            let paper = UIColor(red:CGFloat(rgb >> 16)/255, green:CGFloat((rgb >> 8) & 255)/255,
                                blue:CGFloat(rgb & 255)/255, alpha:1)
            let ink = light ? UIColor(white: 0.12,alpha: 1) : UIColor(red: 1,green: 0.97,blue: 0.915,alpha: 1)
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
            func label(_ text: String,_ x: CGFloat,_ baseline: CGFloat,_ size: CGFloat,_ width: CGFloat, serif: Bool = false) {
                let base = UIFont.systemFont(ofSize:size,weight:size >= 48 ? .bold : .medium)
                let face = serif ? UIFont(name:"Georgia-Bold",size:size) ?? base : base
                let measured = (text.albumText as NSString).size(withAttributes:[.font:face]).width
                let font = face.withSize(size * max(0.68,min(1,width/max(1,measured))))
                let style = NSMutableParagraphStyle()
                style.lineBreakMode = .byTruncatingTail
                (text.albumText as NSString).draw(in:CGRect(x:x,y:baseline-font.ascender,width:width,height:font.lineHeight+3),
                    withAttributes:[.font:font,.foregroundColor:ink,.paragraphStyle:style])
            }
            fill(0,0,900,h,paper)
            let record = tracks.first ?? track
            let title = record.album.isEmpty ? record.title : record.album
            let artist = notes.artist.isEmpty ? record.artist : notes.artist
            let topTitle = [1,3,6,8,11,14,17,19].contains(index)
            let split = [2,4,7,10,13,16,18].contains(index)
            let artHeight = min(940, h*0.46)
            let y: CGFloat = topTitle ? 226 : 86
            let titleY: CGFloat = topTitle ? 86 : y+artHeight
            let bodyY = artHeight+252
            let footer = h-128
            c.saveGState()
            c.translateBy(x:0,y:y)
            c.clip(to:CGRect(x:0,y:0,width:900,height:artHeight))
            let zoom = min(1,artHeight/820)
            c.translateBy(x:450*(1-zoom),y:(artHeight-820*zoom)/2)
            c.scaleBy(x:zoom,y:zoom)
            let gray = "CIColorControls"
            switch index {
            case 0: tile(-80,-80,1060,980,amount:0.12)
            case 1: tile(70,60,760,700)
            case 2:
                c.setStrokeColor(UIColor.white.withAlphaComponent(0.21).cgColor)
                for i in 0..<25 {
                    let r = CGFloat(410-i*12)
                    c.strokeEllipse(in:CGRect(x:450-r,y:420-r,width:r*2,height:r*2))
                }
                tile(295,265,310,310,155)
            case 3: tile(130,10,640,790,320,corners:[.topLeft,.topRight])
            case 4: tile(40,0,390,630); tile(470,160,390,630,0,0,filter:gray)
            case 5:
                for i in 0..<3 { tile(0,CGFloat(30+i*256),900,232,filter:"CIHueAdjust",amount:CGFloat(i) * .pi/6) }
            case 6:
                for i in 0..<9 { tile(CGFloat(65+i%3*260),CGFloat(25+i/3*260),250,250,0,CGFloat(i) * .pi/2) }
            case 7:
                fill(0,110,900,610,UIColor(white:0.098,alpha:1))
                for i in 0..<18 {
                    fill(CGFloat(i*52),130,30,36,paper)
                    fill(CGFloat(i*52),664,30,36,paper)
                }
                for i in [-1,1] { tile(CGFloat(230+i*460),190,440,450,filter:gray) }
                tile(230,190,440,450,amount:0.64)
                let eye = UIBezierPath()
                eye.move(to:CGPoint(x:238,y:415))
                eye.addQuadCurve(to:CGPoint(x:662,y:415),controlPoint:CGPoint(x:450,y:118))
                eye.addQuadCurve(to:CGPoint(x:238,y:415),controlPoint:CGPoint(x:450,y:712))
                eye.close()
                paper.setFill()
                eye.fill()
                tile(307,272,286,286,143)
                c.setFillColor(ink.cgColor)
                c.fillEllipse(in:CGRect(x:412,y:377,width:76,height:76))
                c.setFillColor(paper.cgColor)
                c.fillEllipse(in:CGRect(x:452,y:387,width:18,height:18))
            case 8: tile(175,135,550,550,0,.pi/4)
            case 9: tile(-100,95,1100,580,0,-0.21)
            case 10:
                for i in 0..<5 { tile(CGFloat(55+i*82),CGFloat(30+i*76),470,470,amount:0.6-CGFloat(i)*0.15) }
            case 11:
                for i in 0..<7 {
                    let t = CGFloat(i)*2 * .pi/7
                    tile(325+265*cos(t),280+265*sin(t),235,235,117.5,CGFloat(i))
                }
            case 12:
                for i in 0..<8 { tile(CGFloat(54+i*100),130+95*sin(CGFloat(i)*0.8),84,540,42) }
            case 13: tile(0,10,900,780,filter:"CIColorInvert"); tile(235,190,430,430)
            case 14: tile(25,40,540,540,270); tile(360,285,505,505,252.5,.pi,filter:gray)
            case 15:
                tile(455,-y,445,800+y)
                c.translateBy(x:320,y:785)
                c.rotate(by: -.pi/2)
                label(title,0,0,135,780,serif:true)
            case 16: tile(55,80,540,540,0,-0.15,filter:gray); tile(335,260,490,490,0,0.16)
            case 17:
                for i in -3...3 { tile(CGFloat(260+i*62),CGFloat(100+abs(i)*36),380,600,24,CGFloat(i)*0.18) }
            case 18: tile(40,40,820,740,360,corners:[.topRight,.bottomLeft])
            default:
                fill(135,45,630,720,.systemOrange)
                tile(170,80,560,650)
                c.setFillColor(paper.cgColor)
                for i in 0..<18 {
                    for x in [123,753] { c.fillEllipse(in:CGRect(x:CGFloat(x),y:CGFloat(54+i*40),width:24,height:24)) }
                }
            }
            c.restoreGState()
            let issue = String(format:"%02d / 20",index+1)
            label("VIRELAI    /    "+names[index],46,55,26,550)
            label(issue,720,55,25,150)
            fill(46,74,808,2,ink)
            if split {
                label(String(format:"%02d",index+1),44,titleY+82,78,115,serif:true)
                fill(165,titleY+22,2,104,ink)
            }
            let left: CGFloat = split ? 190 : 46
            label(title,left,titleY+78,68,854-left,serif:index % 2 == 0)
            let meta = [artist,notes.year,notes.fallback ? "仅现有曲目" : notes.genre,"\(tracks.count) 首"].filter { !$0.isEmpty && $0 != "—" }
            label(meta.joined(separator:"   /   "),left,titleY+121,26,854-left)
            fill(46,bodyY,808,2,ink)
            let details = albumDetails(title:title,artist:artist)
            preview.accessibilityLabel = details
            let area = CGRect(x:46,y:bodyY+16,width:808,height:footer-bodyY-32)
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byCharWrapping
            let text = details as NSString
            let options: NSStringDrawingOptions = [.usesLineFragmentOrigin,.usesFontLeading]
            let attributes: [NSAttributedString.Key:Any] = [
                .font:UIFont.systemFont(ofSize:23),.foregroundColor:ink,.paragraphStyle:style
            ]
            // Keep the complete text at all three ratios, including long editorial notes.
            var low: CGFloat = 0, high: CGFloat = 1
            for _ in 0..<14 {
                let factor = (low+high)/2
                let bounds = text.boundingRect(with:CGSize(width:area.width/factor,height:CGFloat.greatestFiniteMagnitude),
                    options:options,attributes:attributes,context:nil)
                if ceil(bounds.height)*factor <= area.height { low = factor } else { high = factor }
            }
            let fit = max(low,0.00001)
            c.saveGState()
            c.translateBy(x:area.minX,y:area.minY)
            c.scaleBy(x:fit,y:fit)
            text.draw(with:CGRect(x:0,y:0,width:area.width/fit,height:area.height/fit),
                      options:options,attributes:attributes,context:nil)
            c.restoreGState()
            // Five reference families: geometric, torn paper, pixel, film, magazine.
            let family = index / 4
            c.saveGState()
            switch family {
            case 0:
                c.setStrokeColor(ink.withAlphaComponent(0.35).cgColor); c.setLineWidth(2)
                c.strokeEllipse(in:CGRect(x:640,y:90,width:210,height:210))
                c.stroke(CGRect(x:46,y:90,width:120,height:120))
            case 1:
                let torn = UIBezierPath(); torn.move(to:CGPoint(x:0,y:bodyY-18))
                for i in 0...18 { torn.addLine(to:CGPoint(x:CGFloat(i*50),y:bodyY-18+CGFloat(i%2)*14)) }
                torn.lineWidth = 3; ink.withAlphaComponent(0.5).setStroke(); torn.stroke()
            case 2:
                for i in 0..<24 { fill(CGFloat(46+i*34),bodyY-34,22,22,ink.withAlphaComponent(i%3==0 ? 0.55 : 0.2)) }
            case 3:
                for i in 0..<16 { fill(18,CGFloat(100+i*52),18,30,ink.withAlphaComponent(0.45)); fill(864,CGFloat(100+i*52),18,30,ink.withAlphaComponent(0.45)) }
            default:
                fill(700,96,150,44,UIColor.systemYellow.withAlphaComponent(0.55))
                fill(60,footer-70,150,44,UIColor.systemYellow.withAlphaComponent(0.45))
            }
            c.restoreGState()
            fill(46,footer,808,2,ink)
            StoreImprint.draw(in:c,footer:footer,ink:ink,index:index)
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
