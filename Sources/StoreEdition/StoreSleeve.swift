#if STORE_EDITION
import UIKit

struct SleeveNotes {
    var year = "—"
    var genre = ""
    var copy = ""
    var rights = ""
    var related: [(String, URL?)] = []
}

final class StoreSleeve: UIViewController, UITableViewDataSource, UITableViewDelegate, UIGestureRecognizerDelegate {
    private let backdrop = UIImageView()
    private let notes: SleeveNotes
    private let formats = UIButton(type: .system)
    private let leaf = UIButton(type: .system)
    private let editions = ["Monograph", "编号档案", "Spot Silver", "J-card", "Dialogue", "Neo Sound", "Stipple"]
    private var edition = 0
    private var reverse = false
    private var down = false
    private var rail: UIScrollView?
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
    private let tracks: [FoliaTrack]
    private let play: (Int) -> Void
    private var open = false
    private var progress: CGFloat = 0
    private var start: CGFloat = 0
    private var exiting = false

    init(image: UIImage?, tracks: [FoliaTrack], details: SleeveNotes = SleeveNotes(), back: Bool = false, play: @escaping (Int) -> Void) {
        notes = details
        reverse = back
        self.tracks = tracks
        self.play = play
        disc = VinylDiscView(coverImage: image)
        super.init(nibName:nil,bundle:nil)
        jacket.image = image
        jacket.image = image ?? NativeCoverLoader.shared.placeholderImage(for: tracks.first?.id ?? "album")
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
        formats.showsMenuAsPrimaryAction = true
        formats.tintColor = .white
        formats.setTitleColor(.white,for:.normal)
        formats.titleLabel?.font = .systemFont(ofSize:14,weight:.semibold)
        formats.menu = UIMenu(options:.singleSelection, children:editions.enumerated().map { index,name in
            UIAction(title:name,state:index == 0 ? .on : .off) { [weak self] _ in
                guard let self else { return }
                self.edition = index
                self.paperWidth = 0
                UIView.transition(with:self.page,duration:UIAccessibility.isReduceMotionEnabled ? 0 : 0.23,
                                  options:[.transitionCrossDissolve,.allowUserInteraction]) {
                    self.view.setNeedsLayout()
                    self.view.layoutIfNeeded()
                }
            }
        })
        leaf.backgroundColor = UIColor(red:0.72,green:0.08,blue:0.16,alpha:1)
        leaf.tintColor = .white
        leaf.layer.cornerRadius = 28
        leaf.layer.maskedCorners = [.layerMinXMinYCorner,.layerMinXMaxYCorner]
        leaf.setImage(UIImage(systemName:"chevron.left"),for:.normal)
        leaf.accessibilityLabel = "打开内页"
        leaf.addAction(UIAction { [weak self] _ in self?.readNotes() },for:.touchUpInside)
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
        let art = jacket.image ?? NativeCoverLoader.shared.placeholderImage(for:"album")
        poster.addAction(UIAction { [weak self] _ in
            guard let self, let track = self.tracks.first else { return }
            self.present(StorePrint(track: track, image: art), animated: true)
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
        for part in [disc,jacket,needle,pivot,page,leaf,poster,close] { view.addSubview(part) }
        for item in [jacket,disc] {
            item.isUserInteractionEnabled = true
            item.isAccessibilityElement = true
            item.accessibilityTraits = .button
            item.accessibilityLabel = "翻开或合上唱片"
            item.addGestureRecognizer(UITapGestureRecognizer(target:self,action:#selector(toggle)))
        }
        let pan = UIPanGestureRecognizer(target:self,action:#selector(drag))
        pan.delegate = self
        view.addGestureRecognizer(pan)
        page.panGestureRecognizer.require(toFail:pan)
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        backdrop.frame = view.bounds
        let r = view.safeAreaLayoutGuide.layoutFrame
        close.frame = CGRect(x:r.maxX-48,y:r.minY,width:44,height:44)
        more.frame = close.frame.offsetBy(dx: -48, dy: 0)
        let s = min(r.width*0.56,r.height*0.5,360)
        let w = max(1,r.width - (reverse ? 32 : 0))
        let h = max(1,min(r.height-52,reverse ? max(350,w) : r.height))
        let mid = r.midY + 24
        disc.bounds = CGRect(x:0,y:0,width:s,height:s)
        jacket.bounds = disc.bounds
        needle.bounds = CGRect(x:0,y:0,width:4,height:s*0.38)
        needle.center = CGPoint(x:min(r.maxX-12,r.midX+0.77*s),y:mid-s*0.5)
        pivot.bounds = CGRect(x:0,y:0,width:18,height:18)
        pivot.center = needle.center
        page.bounds.size = CGSize(width:w,height:h)
        page.center = CGPoint(x:r.midX+w/2,y:mid)
        poster.frame = close.frame.offsetBy(dx:actions == nil ? -48 : -96,dy:0)
        formats.frame = CGRect(x:r.minX,y:r.minY,width:min(160,r.width-150),height:44)
        leaf.frame = CGRect(x:r.midX+w/2-44,y:mid+h/2-82,width:44,height:56)
        if paperWidth != w { compose(w) }
        render(progress)
    }
    private func render(_ fraction: CGFloat) {
        progress = fraction
        let r = view.safeAreaLayoutGuide.layoutFrame
        let s = disc.bounds.width
        let mid = r.midY+16
        jacket.center = CGPoint(x:r.midX+s*(fraction*0.35-0.5),y:mid)
        disc.center = CGPoint(x:r.midX+s*fraction*0.52,y:mid)
        poster.isHidden = !reverse && fraction < 0.5
        formats.isHidden = reverse || fraction < 0.5
        leaf.isHidden = !reverse
        if reverse {
            for part in [jacket,disc,needle,pivot] { part.isHidden = true }
            page.layer.transform = CATransform3DIdentity
            page.isUserInteractionEnabled = true
            return
        }
        for part in [jacket,disc,needle,pivot] { part.isHidden = false }
        needle.alpha = fraction
        pivot.alpha = fraction
        needle.transform = CGAffineTransform(rotationAngle:(32*fraction-6) * .pi/180)
        var perspective = CATransform3DIdentity
        perspective.m34 = -0.001
        jacket.layer.transform = CATransform3DRotate(perspective,-fraction * .pi,0,1,0)
        page.layer.transform = CATransform3DRotate(perspective,(1-fraction) * .pi,0,1,0)
        page.isUserInteractionEnabled = fraction > 0.5
        jacket.isUserInteractionEnabled = fraction <= 0.5
    }
    private func compose(_ w: CGFloat) {
        paperWidth = w
        formats.setTitle(editions[edition]+"  ﹀",for:.normal)
        let cream = UIColor(red:0.98,green:0.96,blue:0.9,alpha:1)
        let colors: [UIColor] = [cream,.white,UIColor(white:0.08,alpha:1),
            UIColor(white:0.93,alpha:1),UIColor(red:0.92,green:0.86,blue:0.79,alpha:1),
            UIColor(red:0.04,green:0.16,blue:0.12,alpha:1),UIColor(red:1,green:0.91,blue:0.22,alpha:1)]
        page.backgroundColor = colors[edition]
        let title = tracks.first.map { $0.album.isEmpty ? $0.title : $0.album } ?? ""
        let artist = tracks.first?.artist ?? ""
        let meta = [artist,notes.genre,"\(tracks.count) 首","音质未提供"].filter { !$0.isEmpty }.joined(separator:"  ·  ")
        let head = UIView(), foot = UIView()
        let margin = max(18,w*0.06)
        let width = w-2*margin
        var y: CGFloat = 0
        func label(_ host: UIView,_ value: String,_ rect: CGRect,_ size: CGFloat,
                   _ weight: UIFont.Weight = .regular,_ color: UIColor? = nil) -> UILabel {
            let l = UILabel(frame:rect)
            l.font = .systemFont(ofSize:size,weight:weight)
            l.text = value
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
                l.attributedText = NSAttributedString(string:text,attributes:[.paragraphStyle:style])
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
        if reverse {
            y = 24
            line(head,title,26,true)
            line(head,artist,15)
        } else {
            let band = w*0.18
            let side = min(w-band,480)
            let height = side + 48
            let base = photo(head,CGRect(x:0,y:0,width:w,height:height))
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
            }
            section(head,3,"曲目")
        }
        head.frame = CGRect(x:0,y:0,width:w,height:y)
        page.tableHeaderView = head
        y = 16
        if reverse {
            line(foot,[notes.year,notes.genre,"音质未提供"].filter { !$0.isEmpty }.joined(separator:" · "),12)
            for i in 0..<27 {
                let bar = UIView(frame:CGRect(x:margin+CGFloat(i*3),y:y,width:i%3 == 0 ? 2 : 1,height:19))
                bar.backgroundColor = ink
                foot.addSubview(bar)
            }
            y += 30
        } else {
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
                    if let url = record.1 {
                        Task { @MainActor [weak thumb] in
                            let image = await NativeCoverLoader.shared.image(for:url.absoluteString,tier:180)
                            thumb?.image = image
                        }
                    }
                }
                strip.contentSize = CGSize(width:CGFloat(notes.related.count)*124,height:154)
                y += 170
            }
        }
        line(foot,notes.rights,12)
        line(foot,"V  /  V I R E L A I",13,true)
        foot.frame = CGRect(x:0,y:0,width:w,height:y+18)
        page.tableFooterView = foot
        page.reloadData()
        page.setContentOffset(.zero,animated:false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if reverse && !UIAccessibility.isReduceMotionEnabled {
            UIView.transition(with:page,duration:0.38,options:[.transitionFlipFromRight,.allowUserInteraction],animations:nil)
        }
    }

    private func readNotes() {
        guard reverse else { return }
        Breadcrumbs.log("store.sleeve.notes")
        UIView.transition(with:view,duration:UIAccessibility.isReduceMotionEnabled ? 0 : 0.48,
                          options:[.transitionFlipFromRight,.allowUserInteraction]) {
            self.reverse = false
            self.paperWidth = 0
            self.open = true
            self.progress = 1
            self.view.setNeedsLayout()
            self.view.layoutIfNeeded()
        }
    }

    @objc private func toggle() { settle(!open) }
    private func settle(_ value: Bool) {
        open = value
        if value && !UIAccessibility.isReduceMotionEnabled {
            let spin = CABasicAnimation(keyPath:"transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = Double.pi*2
            spin.duration = 14
            spin.repeatCount = .infinity
            disc.layer.add(spin,forKey:"spin")
        } else { disc.layer.removeAnimation(forKey:"spin") }
        if StorePrefs.bool("feedback",true) { UISelectionFeedbackGenerator().selectionChanged() }
        UIView.animate(withDuration:UIAccessibility.isReduceMotionEnabled ? 0 : 0.5,
                       delay:0,usingSpringWithDamping:0.89,initialSpringVelocity:0,
                       options:[.allowUserInteraction,.beginFromCurrentState]) {
            self.view.transform = .identity
            self.render(value ? 1 : 0)
        }
    }
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let v = pan.velocity(in:view)
        if let rail, rail.bounds.contains(pan.location(in:rail)), abs(v.x) > abs(v.y) { return false }
        if abs(v.x) > abs(v.y) { return v.x > 0 || !open }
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
            if reverse { return }
            let current = jacket.layer.presentation()?.transform.m11 ?? cos(progress * .pi)
            start = acos(max(-1,min(1,current))) / .pi
            for item in [jacket,page,needle,pivot,disc] {
                for key in item.layer.animationKeys() ?? [] where key != "spin" {
                    item.layer.removeAnimation(forKey:key)
                }
            }
            render(start)

        case .changed:
            if exiting { view.transform = CGAffineTransform(translationX:down ? 0 : max(0,d.x),y:down ? max(0,d.y) : 0) }
            else if !reverse { render(min(1,max(0,start+(abs(d.x)>abs(d.y) ? -d.x : d.y)/110))) }
        case .ended:
            Breadcrumbs.log("v4.sleeve.end")
            if exiting && (down ? d.y : d.x) > 65 { dismiss(animated:true) }
            else if reverse && d.x < -45 { readNotes() }
            else { settle(progress > 0.5) }
        case .cancelled,.failed: Breadcrumbs.log("v4.sleeve.cancel"); settle(open)
        default: break
        }
    }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        reverse ? (tracks.count+1)/2 : tracks.count
    }
    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        if reverse {
            let cell = tableView.dequeueReusableCell(withIdentifier:"pair") ?? UITableViewCell(style:.default,reuseIdentifier:"pair")
            cell.backgroundColor = .clear
            cell.selectionStyle = .none
            cell.contentView.subviews.forEach { $0.removeFromSuperview() }
            let width = (paperWidth-54)/2
            for col in 0...1 {
                let i = path.row + col*((tracks.count+1)/2)
                guard tracks.indices.contains(i) else { continue }
                let b = UIButton(type:.system)
                b.frame = CGRect(x:12+CGFloat(col)*width,y:0,width:width,height:48)
                b.contentHorizontalAlignment = .left
                b.titleLabel?.font = .systemFont(ofSize:13,weight:.medium)
                b.titleLabel?.lineBreakMode = .byTruncatingTail
                b.tintColor = ink
                b.setTitle(String(format:"%02d  ",i+1)+tracks[i].title,for:.normal)
                b.addAction(UIAction { [weak self] _ in self?.choose(i) },for:.touchUpInside)
                cell.contentView.addSubview(b)
            }
            return cell
        }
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
        cell.textLabel?.text = String(format:"%02d   ",path.row+1)+tracks[path.row].title
        cell.imageView?.image = UIImage(systemName:"play.fill")
        cell.tintColor = ink
        return cell
    }
    func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        if reverse { readNotes() } else { choose(path.row) }
    }
    private func choose(_ i: Int) {
        Breadcrumbs.log("store.sleeve.play row=\(i)")
        dismiss(animated:true) { [play] in play(i) }
    }
}
#endif
