#if STORE_EDITION
import UIKit

extension String {
    var albumText: String {
        guard contains("&") || contains("<") else { return self }
        var value = replacingOccurrences(of:"<br\\s*/?>|</p>",with:"\n",options:.regularExpression)
            .replacingOccurrences(of:"<[^>]+>",with:"",options:.regularExpression)
        for (entity,plain) in [("&nbsp;"," "),("&quot;","\""),("&apos;","'"),("&lt;","<"),("&gt;",">"),
                               ("&rsquo;","’"),("&lsquo;","‘"),("&ldquo;","“"),("&rdquo;","”"),("&mdash;","—"),("&amp;","&")] {
            value = value.replacingOccurrences(of:entity,with:plain)
        }
        if let regex = try? NSRegularExpression(pattern:"&#(x[0-9a-fA-F]+|[0-9]+);") {
            for match in regex.matches(in:value,range:NSRange(value.startIndex...,in:value)).reversed() {
                guard let range = Range(match.range,in:value) else { continue }
                let code = value[range].dropFirst(2).dropLast()
                let hex = code.hasPrefix("x")
                if let n = UInt32(code.dropFirst(hex ? 1 : 0),radix:hex ? 16 : 10), let scalar = UnicodeScalar(n) {
                    value.replaceSubrange(range,with:String(scalar))
                }
            }
        }
        return value.trimmingCharacters(in:.whitespacesAndNewlines)
    }
}

struct SleeveNotes {
    var fallback = false
    var year = "—"
    var genre = ""
    var copy = ""
    var rights = ""
    var related: [(String, URL?)] = []
}

final class StoreSleeve: UIViewController, UITableViewDataSource, UITableViewDelegate, UIGestureRecognizerDelegate {
    private let backdrop = UIImageView()
    private var notes = SleeveNotes()
    private let formats = UIButton(type: .system)
    private let glass = UIVisualEffectView(effect: UIBlurEffect(style:.systemThinMaterialDark))
    private let menuShield = UIControl()
    private let panel = UIVisualEffectView(effect:UIBlurEffect(style:.systemMaterialDark))
    private let choices = UIScrollView()
    private let sides = [UIImageView(), UIImageView()]
    private let inside = UIImageView()
    private let vinyl: Bool
    private var stage = CGRect.zero
    private var didOpen = false
    private let message = UILabel()
    private let editions = ["Monograph", "编号档案", "Spot Silver", "J-card", "Dialogue", "Neo Sound", "Stipple"]
    private var edition = 0
    private var down = false
    private var rail: UIScrollView?
    private weak var headerBase: UIImageView?
    private weak var headerCover: UIImageView?
    private var paperWidth: CGFloat = 0
    private var ink: UIColor { [2,5].contains(edition) ? UIColor(white:0.94,alpha:1) : UIColor(white:0.13,alpha:1) }
    private lazy var accent: UIColor = {
        var pixel = [UInt8](repeating:0,count:4)
        if let image = jacket.image?.cgImage {
            pixel.withUnsafeMutableBytes { bytes in
                let c = CGContext(data:bytes.baseAddress,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,
                                  space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
                c?.interpolationQuality = .medium
                c?.draw(image,in:CGRect(x:0,y:0,width:1,height:1))
            }
        }
        return UIColor(red:CGFloat(pixel[0])/600,green:CGFloat(pixel[1])/600,blue:CGFloat(pixel[2])/600,alpha:1)
    }()
    private let jacket = UIImageView()
    private let disc: VinylDiscView
    private let page = UITableView()
    private let needle = UIView()
    private let pivot = UIView()
    var actions: UIMenu?
    private let poster = UIButton(type: .custom)
    private let more = UIButton(type: .system)
    private let close = UIButton(type: .system)
    private var tracks = [FoliaTrack]()
    private var play: ((Int) -> Void)?
    private var open = false
    private var progress: CGFloat = 0
    private var start: CGFloat = 0
    private var exiting = false

    init(image: UIImage?, vinyl: Bool) {
        self.vinyl = vinyl
        let cover = image ?? NativeCoverLoader.shared.placeholderImage(for:"album")
        disc = VinylDiscView(coverImage:cover)
        super.init(nibName:nil,bundle:nil)
        jacket.image = cover
        if vinyl && StorePrefs.bool("feedback",true) {
            UIImpactFeedbackGenerator(style:.medium).impactOccurred()
        }
        Breadcrumbs.log("store.album.open vinyl=\(vinyl)")
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.86)
        backdrop.image = jacket.image
        backdrop.contentMode = .scaleAspectFill
        backdrop.clipsToBounds = true
        backdrop.alpha = 0.42
        view.addSubview(backdrop)
        jacket.backgroundColor = .darkGray
        jacket.layer.anchorPoint = CGPoint(x:0,y:0.5)
        jacket.layer.isDoubleSided = false
        jacket.layer.cornerRadius = 3
        jacket.clipsToBounds = true
        jacket.contentMode = .scaleAspectFill
        page.layer.anchorPoint = CGPoint(x:1,y:0.5)
        page.layer.isDoubleSided = false
        page.overrideUserInterfaceStyle = .light
        page.backgroundColor = UIColor(red:0.96,green:0.93,blue:0.85,alpha:1)
        page.delegate = self
        page.dataSource = self
        page.rowHeight = 48
        page.alwaysBounceVertical = true
        page.contentInsetAdjustmentBehavior = .never
        page.separatorStyle = .none
        formats.titleLabel?.font = .systemFont(ofSize:14,weight:.semibold)
        formats.setTitleColor(.white,for:.normal)
        formats.setTitle(editions[0]+"  ﹀",for:.normal)
        formats.addAction(UIAction { [weak self] _ in self?.setMenu(true) },for:.touchUpInside)
        menuShield.addAction(UIAction { [weak self] _ in self?.setMenu(false) },for:.touchUpInside)
        panel.layer.cornerRadius = 20
        panel.clipsToBounds = true
        panel.contentView.addSubview(choices)
        for (index,name) in editions.enumerated() {
            let button = UIButton(type:.system)
            button.frame = CGRect(x:8,y:CGFloat(index*44),width:176,height:44)
            button.layer.cornerRadius = 13
            button.setTitle(name,for:.normal)
            button.setTitleColor(.white,for:.normal)
            button.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                self.setMenu(false)
                self.edition = index
                self.paperWidth = 0
                UIView.transition(with:self.page,duration:UIAccessibility.isReduceMotionEnabled ? 0 : 0.23,
                                  options:[.transitionCrossDissolve,.allowUserInteraction]) {
                    self.view.setNeedsLayout()
                    self.view.layoutIfNeeded()
                }
            },for:.touchUpInside)
            choices.addSubview(button)
        }
        choices.contentSize = CGSize(width:192,height:CGFloat(editions.count*44))
        glass.layer.cornerRadius = 18
        glass.clipsToBounds = true
        glass.isUserInteractionEnabled = false
        view.addSubview(glass)
        view.addSubview(formats)
        if let actions {
            more.menu = actions
            more.showsMenuAsPrimaryAction = true
            more.setImage(UIImage(systemName: "ellipsis.circle"), for: .normal)
            more.tintColor = .white
            view.addSubview(more)
        }
        poster.accessibilityLabel = "海报详情与分享"
        poster.tintColor = .white
        poster.setImage(UIImage(systemName:"square.and.arrow.up"),for:.normal)
        poster.isEnabled = false
        poster.addAction(UIAction { [weak self] _ in
            guard let self, let track = self.tracks.first, let art = self.jacket.image else { return }
            self.present(StorePrint(track: track, image: art, tracks:self.tracks, notes:self.notes), animated: true)
        }, for: .touchUpInside)
        close.setImage(UIImage(systemName:"xmark"),for:.normal)
        close.accessibilityLabel = "关闭"
        close.tintColor = .white
        close.addAction(UIAction { [weak self] _ in self?.dismiss(animated:true) },for:.touchUpInside)
        needle.layer.anchorPoint = CGPoint(x:0.5,y:0)
        needle.backgroundColor = .lightGray
        needle.layer.cornerRadius = 2
        pivot.backgroundColor = .darkGray
        pivot.layer.cornerRadius = 9
        pivot.layer.borderColor = UIColor.lightGray.cgColor
        pivot.layer.borderWidth = 2
        needle.isUserInteractionEnabled = false
        pivot.isUserInteractionEnabled = false
        for (i,side) in sides.enumerated() {
            side.image = NativeCoverLoader.shared.placeholderImage(for:"side-\(i)")
            side.contentMode = .scaleAspectFill
            side.clipsToBounds = true
            side.layer.cornerRadius = 3
            side.alpha = 0.75
            view.addSubview(side)
        }
        inside.image = jacket.image
        inside.contentMode = .scaleAspectFill
        inside.clipsToBounds = true
        inside.layer.borderWidth = 3
        inside.layer.borderColor = UIColor(white:0.9,alpha:1).cgColor
        message.textColor = .white
        message.textAlignment = .center
        message.numberOfLines = 0
        message.text = "正在读取曲目…"
        for part in [disc,inside,jacket,needle,pivot,page,message,poster,close] { view.addSubview(part) }
        for part in [disc,inside,jacket,needle,pivot] { part.isHidden = !vinyl }
        inside.isUserInteractionEnabled = true
        inside.addGestureRecognizer(UITapGestureRecognizer(target:self,action:#selector(toggle)))
        jacket.isUserInteractionEnabled = true
        jacket.addGestureRecognizer(UITapGestureRecognizer(target:self,action:#selector(toggle)))
        menuShield.addSubview(panel)
        menuShield.isHidden = true
        view.addSubview(menuShield)
        let pan = UIPanGestureRecognizer(target:self,action:#selector(drag))
        pan.delegate = self
        view.addGestureRecognizer(pan)
        page.panGestureRecognizer.require(toFail:pan)
    }
    private func setMenu(_ visible: Bool) {
        menuShield.isHidden = !visible
        guard visible else { return }
        for (i,button) in choices.subviews.compactMap({ $0 as? UIButton }).enumerated() {
            button.backgroundColor = i == edition ? UIColor.white.withAlphaComponent(0.16) : .clear
        }
        panel.transform = CGAffineTransform(scaleX:0.95,y:0.95)
        UIView.animate(withDuration:UIAccessibility.isReduceMotionEnabled ? 0 : 0.28,delay:0,
                       usingSpringWithDamping:0.9,initialSpringVelocity:0,options:[.allowUserInteraction,.beginFromCurrentState]) {
            self.panel.transform = .identity
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        backdrop.frame = view.bounds
        let r = view.safeAreaLayoutGuide.layoutFrame
        menuShield.frame = view.bounds
        panel.frame = CGRect(x:r.minX+6,y:r.minY+46,width:192,height:min(324,max(1,r.height-52)))
        choices.frame = panel.bounds.insetBy(dx:0,dy:8)
        close.frame = CGRect(x:r.maxX-48,y:r.minY,width:44,height:44)
        more.frame = close.frame.offsetBy(dx: -48, dy: 0)
        let body = CGRect(x:r.minX,y:r.minY+50,width:r.width,height:max(1,r.height-50))
        let wide = r.width > r.height
        stage = wide ? CGRect(x:body.minX,y:body.minY,width:body.width*0.46,height:body.height)
                     : CGRect(x:body.minX,y:body.minY,width:body.width,height:body.height*0.34)
        var paper = body
        if vinyl {
            if wide { paper.origin.x += stage.width; paper.size.width -= stage.width }
            else { paper.origin.y += stage.height; paper.size.height -= stage.height }
        }
        message.frame = paper.insetBy(dx:12,dy:8)
        page.bounds.size = paper.size
        page.center = CGPoint(x:paper.maxX,y:paper.midY)
        poster.frame = close.frame.offsetBy(dx:actions == nil ? -48 : -96,dy:0)
        formats.frame = CGRect(x:r.minX+4,y:r.minY,width:min(160,r.width-150),height:44)
        glass.frame = formats.frame.insetBy(dx:0,dy:4)
        if paperWidth != paper.width && !tracks.isEmpty { compose(paper.width) }
        render(progress)
    }

    private var neighborCount = 0
    func showNeighbors(_ urls: [URL]) {
        neighborCount = min(urls.count,sides.count)
        for (side,url) in zip(sides,urls) { loadCover(url,into:side) }
    }

    func populate(_ rows: [FoliaTrack], notes: SleeveNotes, refreshCover: Bool = true, play: @escaping (Int) -> Void) {
        guard !rows.isEmpty else {
            message.text = "暂无可播放曲目，请检查 Apple Music 授权与网络连接。"
            return
        }
        self.tracks = rows
        self.notes = notes
        self.play = play
        message.isHidden = true
        poster.isEnabled = true
        paperWidth = 0
        view.setNeedsLayout()
        for (side,record) in zip(sides.dropFirst(neighborCount),notes.related) {
            loadCover(record.1, into:side)
        }
        if refreshCover, let url = rows.first?.artworkURL {
            Task { @MainActor [weak self] in
                guard let art = await NativeCoverLoader.shared.image(for:url.absoluteString,tier:768),
                      let self else { return }
                self.jacket.image = art
                self.inside.image = art
                self.backdrop.image = art
                self.disc.setAlbumCover(art)
                self.headerBase?.image = art
                self.headerCover?.image = art
                (self.presentedViewController as? StorePrint)?.updateArt(art)
            }
        }
    }

    private func loadCover(_ url: URL?, into target: UIImageView) {
        guard let url else { return }
        Task { @MainActor [weak target] in
            if let image = await NativeCoverLoader.shared.image(for:url.absoluteString,tier:256) {
                target?.image = image
            }
        }
    }

    private func render(_ fraction: CGFloat) {
        progress = fraction
        page.isHidden = tracks.isEmpty
        guard vinyl else { return }
        let s = min(stage.width*0.44,stage.height*0.84)
        let mid = stage.midY
        for (i,side) in sides.enumerated() {
            let sign: CGFloat = i == 0 ? -1 : 1
            side.bounds.size = CGSize(width:s*0.64,height:s*0.64)
            side.center = CGPoint(x:stage.midX+sign*(stage.width/2-s*0.36),y:mid)
            side.transform = CGAffineTransform(rotationAngle:sign*0.08)
        }
        let x = stage.midX-s*(0.5+0.19*fraction)
        for item in [disc,inside,jacket] { item.bounds.size = CGSize(width:s,height:s) }
        jacket.center = CGPoint(x:x,y:mid)
        inside.center = CGPoint(x:x+s/2,y:mid)
        disc.center = CGPoint(x:stage.midX+s*fraction*0.45,y:mid)
        needle.bounds.size = CGSize(width:4,height:s*0.36)
        needle.center = CGPoint(x:stage.midX+s*0.87,y:mid-s*0.44)
        pivot.bounds.size = CGSize(width:14,height:14)
        pivot.center = needle.center
        needle.alpha = fraction
        pivot.alpha = fraction
        needle.transform = CGAffineTransform(rotationAngle:(32*fraction-6) * .pi/180)
        var perspective = CATransform3DIdentity
        perspective.m34 = -0.001
        jacket.layer.transform = CATransform3DRotate(perspective,-fraction * .pi,0,1,0)
        page.layer.transform = CATransform3DRotate(perspective,(1-fraction) * .pi/2,0,1,0)
        page.alpha = fraction
        page.isUserInteractionEnabled = fraction > 0.5
        jacket.isUserInteractionEnabled = fraction <= 0.5
    }
    private func compose(_ w: CGFloat) {
        paperWidth = w
        formats.setTitle(editions[edition]+"  ﹀",for:.normal)
        let cream = UIColor(red:0.98,green:0.96,blue:0.9,alpha:1)
        let colors: [UIColor] = [cream,.white,UIColor(white:0.08,alpha:1),
            UIColor(white:0.93,alpha:1),UIColor(red:0.92,green:0.86,blue:0.79,alpha:1),
            UIColor(red:0.04,green:0.16,blue:0.12,alpha:1),UIColor(red:0.95,green:0.94,blue:0.88,alpha:1)]
        page.backgroundColor = colors[edition]
        let title = tracks.first.map { $0.album.isEmpty ? $0.title : $0.album } ?? ""
        let artist = tracks.first?.artist.albumText ?? ""
        let meta = [artist,notes.genre,"\(tracks.count) 首",notes.fallback ? "未匹配完整专辑 · 仅列现有曲目" : ""].filter { !$0.isEmpty }.joined(separator:"  ·  ")
        let head = UIView(), foot = UIView()
        let margin = max(18,w*0.06)
        let width = w-2*margin
        var y: CGFloat = 0
        func label(_ host: UIView,_ value: String,_ rect: CGRect,_ size: CGFloat,
                   _ weight: UIFont.Weight = .regular,_ color: UIColor? = nil) -> UILabel {
            let l = UILabel(frame:rect)
            l.font = .systemFont(ofSize:size,weight:weight)
            l.text = value.albumText
            l.textColor = color ?? ink
            l.numberOfLines = 0
            host.addSubview(l)
            return l
        }
        func line(_ host: UIView,_ text: String,_ size: CGFloat,_ bold: Bool = false) {
            guard !text.isEmpty else { return }
            let l = label(host,text,CGRect(x:margin,y:y,width:width,height:1),size,bold ? .bold : .regular)
            if bold && edition == 0 {
                l.font = UIFont(name:"Georgia-Bold",size:size) ?? l.font
                l.textColor = accent
            }
            if !bold && size >= 16 {
                let style = NSMutableParagraphStyle()
                style.lineSpacing = 7
                l.attributedText = NSAttributedString(string:text.albumText,attributes:[.paragraphStyle:style])
            }
            l.frame.size.height = ceil(l.sizeThatFits(CGSize(width:width,height:CGFloat.greatestFiniteMagnitude)).height)
            y = l.frame.maxY+12
        }
        func photo(_ host: UIView,_ frame: CGRect) -> UIImageView {
            let art = UIImageView(frame:frame)
            art.image = jacket.image
            art.contentMode = .scaleAspectFill
            art.clipsToBounds = true
            host.addSubview(art)
            return art
        }
        func section(_ host: UIView,_ number: Int,_ text: String) {
            y += 12
            if edition == 1 {
                let band = label(host,"  \(number)    "+text,CGRect(x:margin,y:y,width:width,height:40),21,.heavy,.white)
                band.backgroundColor = accent
                y += 52
            } else { line(host,text,19,true) }
        }
        rail = nil
        do {
            let band = w*0.18
            let side = min(w-band,480)
            let height = side + 48
            let base = photo(head,CGRect(x:0,y:0,width:w,height:height))
            headerBase = base
            base.alpha = 0.32
            let spine = UIView(frame:CGRect(x:0,y:0,width:band,height:height))
            spine.backgroundColor = accent
            head.addSubview(spine)
            let year = label(spine,notes.year,CGRect(x:0,y:10,width:band,height:22),13,.medium,.white)
            year.textAlignment = .center
            let name = label(spine,artist.map(String.init).joined(separator:"\n"),
                             CGRect(x:4,y:38,width:band-8,height:height-band-44),18,.semibold,.white)
            name.textAlignment = .center
            let stamp = label(spine,String(artist.prefix(1)),CGRect(x:6,y:height-band+6,width:band-12,height:band-12),25,.heavy,.white)
            stamp.textAlignment = .center
            stamp.backgroundColor = UIColor.white.withAlphaComponent(0.16)
            let inset: CGFloat = [0,0.12,0.13,0.19,0.09,0.06,0.04][edition]*side
            let cover = photo(head,CGRect(x:band+(w-band-side)/2,y:0,width:side,height:side).insetBy(dx:inset,dy:inset))
            headerCover = cover
            switch edition {
            case 1:
                let n = label(head,"01",CGRect(x:band+8,y:side-94,width:140,height:90),78,.black,.white)
                n.backgroundColor = accent
            case 2: cover.transform = CGAffineTransform(rotationAngle:-0.1)
            case 3:
                cover.layer.borderWidth = 9
                cover.layer.borderColor = UIColor.white.cgColor
                cover.transform = CGAffineTransform(rotationAngle:0.06)
            case 4: cover.layer.cornerRadius = cover.bounds.width/2
            case 5: cover.frame.origin.x = band
            case 6: cover.layer.borderWidth = 4
            default: break
            }
            let tag = label(head," VIRELAI  /  "+editions[edition].uppercased()+"  ·  "+notes.year+" ",
                            CGRect(x:w-244,y:12,width:232,height:23),11,.semibold,.white)
            tag.textAlignment = .center
            tag.backgroundColor = UIColor(white:0.08,alpha:0.83)
            let caption = label(head,"   "+title+"  —  "+artist,CGRect(x:band,y:side-6,width:w-band,height:54),15,.bold,.white)
            caption.numberOfLines = 2
            caption.backgroundColor = edition == 5 ? UIColor(red:0.72,green:0.1,blue:0.08,alpha:1) : accent
            y = height+20
            line(head,title,min(43,w*0.092),true)
            line(head,meta,13)
            if !notes.copy.isEmpty {
                section(head,2,"编辑手记")
                line(head,notes.copy,16)
            } else {
                let seconds = tracks.reduce(0) { total, track in
                    total + (track.duration.isFinite && track.duration > 0 && track.duration < 86400 ? Int(track.duration) : 0)
                }
                var facts = [String]()
                if notes.year != "—" { facts.append(notes.year+" 年发行") }
                if seconds > 0 { facts.append(String(format:"总时长 %d:%02d",seconds/60,seconds%60)) }
                if let first = tracks.first, let last = tracks.last, tracks.count > 1 {
                    facts.append("从《"+first.title+"》到《"+last.title+"》")
                }
                line(head,facts.joined(separator:" · "),16)
                line(head,notes.rights,14)
            }
            section(head,3,"曲目")
        }
        head.frame = CGRect(x:0,y:0,width:w,height:y)
        page.tableHeaderView = head
        y = 16
        do {
            section(foot,4,"参与艺人  /  CREDITS")
            var artists = [String]()
            for t in tracks where !artists.contains(t.artist) && !t.artist.isEmpty { artists.append(t.artist) }
            for (i,who) in artists.enumerated() {
                let x = margin+CGFloat(i%2)*width/2
                let credit = label(foot,who+"\n演出",CGRect(x:x,y:y,width:width/2-6,height:54),14,.medium)
                credit.numberOfLines = 2
                if i%2 == 1 || i == artists.count-1 { y += 58 }
            }
            if !notes.related.isEmpty {
                section(foot,5,"其他专辑")
                let strip = UIScrollView(frame:CGRect(x:margin,y:y,width:w-margin,height:154))
                strip.showsHorizontalScrollIndicator = false
                foot.addSubview(strip)
                rail = strip
                for (i,record) in notes.related.enumerated() {
                    let x = CGFloat(i)*124
                    let thumb = UIImageView(frame:CGRect(x:x,y:0,width:112,height:112))
                    thumb.backgroundColor = accent
                    strip.addSubview(thumb)
                    _ = label(strip,record.0,CGRect(x:x,y:114,width:112,height:38),13)
                    thumb.image = NativeCoverLoader.shared.placeholderImage(for:record.0)
                    loadCover(record.1,into:thumb)
                }
                strip.contentSize = CGSize(width:CGFloat(notes.related.count)*124,height:154)
                y += 170
            }
        }
        if !notes.copy.isEmpty { line(foot,notes.rights,12) }
        let imprint = UIImageView(image:StoreImprint.image(width:w,ink:ink,index:edition))
        imprint.frame.origin.y = y
        foot.addSubview(imprint)
        y += imprint.bounds.height
        foot.frame = CGRect(x:0,y:0,width:w,height:y+18)
        page.tableFooterView = foot
        page.reloadData()
        page.setContentOffset(.zero,animated:false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard vinyl, !didOpen else { return }
        didOpen = true
        settle(true)
    }

    @objc private func toggle() { settle(!open) }
    private func settle(_ value: Bool) {
        open = value
        if value && !UIAccessibility.isReduceMotionEnabled && disc.layer.animation(forKey:"spin") == nil {
            let spin = CABasicAnimation(keyPath:"transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = Double.pi*2
            spin.duration = 14
            spin.repeatCount = .infinity
            disc.layer.add(spin,forKey:"spin")
        } else if !value { disc.layer.removeAnimation(forKey:"spin") }

        UIView.animate(withDuration:UIAccessibility.isReduceMotionEnabled ? 0 : 0.5,
                       delay:0,usingSpringWithDamping:0.89,initialSpringVelocity:0,
                       options:[.allowUserInteraction,.beginFromCurrentState]) {
            self.view.transform = .identity
            self.render(value ? 1 : 0)
        }
    }
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        guard menuShield.isHidden else { return false }
        let v = pan.velocity(in:view)
        if let rail, rail.bounds.contains(pan.location(in:rail)), abs(v.x) > abs(v.y) { return false }
        if abs(v.x) > abs(v.y) { return v.x > 0 || (vinyl && (!open || jacket.layer.animationKeys()?.isEmpty == false)) }
        return v.y > 0 && page.contentOffset.y <= 0
    }
    @objc private func drag(_ pan: UIPanGestureRecognizer) {
        let d = pan.translation(in:view)
        switch pan.state {
        case .began:
            Breadcrumbs.log("v4.sleeve.begin")
            let speed = pan.velocity(in:view)
            down = speed.y > abs(speed.x)
            exiting = down || speed.x > abs(speed.y)
            if !vinyl { return }
            let current = jacket.layer.presentation()?.transform.m11 ?? cos(progress * .pi)
            start = acos(max(-1,min(1,current))) / .pi
            for item in [jacket,inside,page,needle,pivot,disc] {
                for key in item.layer.animationKeys() ?? [] where key != "spin" {
                    item.layer.removeAnimation(forKey:key)
                }
            }
            render(start)

        case .changed:
            if exiting { view.transform = CGAffineTransform(translationX:down ? 0 : max(0,d.x),y:down ? max(0,d.y) : 0) }
            else if vinyl { render(min(1,max(0,start+(abs(d.x)>abs(d.y) ? -d.x : d.y)/110))) }
        case .ended:
            Breadcrumbs.log("v4.sleeve.end")
            if exiting && (down ? d.y : d.x) > 65 { dismiss(animated:true) }
            else { settle(vinyl && progress > 0.5) }
        case .cancelled,.failed: Breadcrumbs.log("v4.sleeve.cancel"); settle(open)
        default: break
        }
    }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        tracks.count
    }
    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier:"song") ?? UITableViewCell(style:.default,reuseIdentifier:"song")
        cell.backgroundColor = .clear
        cell.textLabel?.textColor = ink
        cell.textLabel?.font = .systemFont(ofSize:14,weight:.medium)
        cell.textLabel?.adjustsFontSizeToFitWidth = true
        cell.textLabel?.minimumScaleFactor = 0.8
        let seconds = tracks[path.row].duration
        if seconds.isFinite && seconds > 0 && seconds < 86400 {
            let time = UILabel()
            time.textColor = ink
            time.font = .monospacedDigitSystemFont(ofSize:11,weight:.regular)
            time.text = String(format:"%d:%02d",Int(seconds)/60,Int(seconds)%60)
            time.sizeToFit()
            cell.accessoryView = time
        } else { cell.accessoryView = nil }
        cell.textLabel?.text = String(format:"%02d   ",path.row+1)+tracks[path.row].title.albumText
        cell.imageView?.image = UIImage(systemName:"play.fill")
        cell.tintColor = ink
        return cell
    }
    func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        choose(path.row)
    }
    private func choose(_ i: Int) {
        Breadcrumbs.log("store.sleeve.play row=\(i)")
        dismiss(animated:true) { [play] in play?(i) }
    }
}
#endif
