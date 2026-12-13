#if STORE_EDITION
import UIKit
import CoreImage

final class StorePrint: UIViewController {
    private let names = "满幅 留白 圆盘 拱门 双联 三切 九宫 胶片 菱镜 斜岸 回声 轨道 波窗 负片 双月 长焦 拼贴 折扇 圆角 邮票".components(separatedBy: " ")
    private let track: FoliaTrack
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

    init(track: FoliaTrack, image: UIImage) {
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
        preview.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pan)))
        let back = EdgeBack101.install(on:self,page:"store-print") { [weak self] in self?.dismiss(animated:true) }
        if let pan = back.pan { preview.gestureRecognizers?.first?.require(toFail:pan) }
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
        guard let data = preview.image?.pngData() else { return }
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
    @objc private func pan(_ g: UIPanGestureRecognizer) {
        let x = g.translation(in: view).x
        switch g.state {
        case .began: Breadcrumbs.log("v4.print.begin")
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
            paint()
            preview.transform = CGAffineTransform(translationX: CGFloat(step)*48, y: 0)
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

    private func render(height h: CGFloat, scale: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        format.preferredRange = .standard
        let canvas = UIGraphicsImageRenderer(size: CGSize(width: 900, height: h), format: format)
        return canvas.image { output in
            let c = output.cgContext
            let light = index % 3 == 1
            let paper = light ? UIColor(red: 0.97,green: 0.945,blue: 0.894,alpha: 1) : UIColor(white: 0.09,alpha: 1)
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
                let s = max(w/image.size.width,height/image.size.height)
                let a = s*image.size.width, b = s*image.size.height
                image.draw(in:CGRect(x:-a/2,y:-b/2,width:a,height:b))
                if filter == nil && amount > 0 { fill(-w/2,-height/2,w,height,UIColor.black.withAlphaComponent(amount)) }
            }
            func label(_ text: String,_ x: CGFloat,_ baseline: CGFloat,_ size: CGFloat,_ width: CGFloat, serif: Bool = false) {
                let font = serif ? UIFont(name:"Georgia",size:size) ?? UIFont.systemFont(ofSize:size) : UIFont.systemFont(ofSize:size)
                let style = NSMutableParagraphStyle()
                style.lineBreakMode = .byTruncatingTail
                (text as NSString).draw(in:CGRect(x:x,y:baseline-font.ascender,width:width,height:font.lineHeight+3),
                    withAttributes:[.font:font,.foregroundColor:ink,.paragraphStyle:style])
            }
            fill(0,0,900,h,paper)
            let y = (h-1020)/2
            c.saveGState()
            c.translateBy(x:0,y:y)
            let gray = "CIColorControls"
            switch index {
            case 0: tile(0,-y,900,h,amount:0.33)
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
                for i in -1...1 { tile(CGFloat(230+i*460),190,440,450) }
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
                label(track.title,0,0,135,780,serif:true)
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
            label("V I R E L A I",48,58,23,600)
            label(String(format:"%02d / 20",index+1),730,58,22,155)
            label(track.title,45,h-158,94,810,serif:true)
            label(track.artist+"   /   "+track.album,50,h-72,32,800)
        }
    }
}
#endif
