#if STORE_EDITION
import UIKit
import Combine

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
    var label = ""
    var artist = ""
    var bio = ""
    var composers: [String] = []

    func descriptions(_ rows: [FoliaTrack]) -> (album: String, artist: String) {
        var facts = [year == "—" ? "" : year,genre,label,"\(rows.count) 首"].filter { !$0.isEmpty }
        let seconds = rows.compactMap { t -> Int? in
            guard t.duration.isFinite, t.duration > 0, t.duration < 86400 else { return nil }
            return Int(t.duration)
        }
        if seconds.count == rows.count && !seconds.isEmpty {
            let total = seconds.reduce(0,+)
            facts.append(String(format:"%d:%02d",total/60,total%60))
        }
        if let first = rows.first, let last = rows.last, rows.count > 1 {
            facts.append("从《"+first.title+"》到《"+last.title+"》")
        }
        if !rights.isEmpty { facts.append(rights) }
        let name = artist.isEmpty ? (rows.first?.artist ?? "") : artist
        let titles = rows.filter { $0.artist == name }.prefix(3).map { "《"+$0.title+"》" }
        let credit = name.isEmpty ? "" : name + (titles.isEmpty ? "" : " · "+titles.joined(separator:"、"))
        return (copy.albumText.isEmpty ? facts.joined(separator:" · ") : copy.albumText,
                bio.albumText.isEmpty ? credit : bio.albumText)
    }
    var related: [(String, URL?)] = []
}

// Stretch only the straight middle of the binding, even for a long track list.
private enum SleeveBinding {
    static let texture: CGImage? = {
        let size = CGSize(width:900,height:90)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size:size,format:format).image {
            AlbumBinding.draw(in:$0.cgContext,size:size)
        }.cgImage
    }()

    static func attach(to host: UIView) -> CALayer {
        let edge = CALayer()
        edge.contents = texture
        edge.contentsCenter = CGRect(x:0,y:0.4,width:1,height:0.2)
        edge.zPosition = 1
        edge.masksToBounds = true
        edge.cornerCurve = .continuous
        host.layer.addSublayer(edge)
        return edge
    }

    static func fit(_ edge: CALayer, _ rect: CGRect) {
        guard edge.frame != rect else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edge.frame = rect
        edge.contentsScale = 900/max(1,rect.width)
        edge.cornerRadius = rect.width * AlbumBinding.radius
        CATransaction.commit()
    }
}

private final class SleeveTable: UITableView {
    private lazy var binding = SleeveBinding.attach(to:self)
    override func layoutSubviews() {
        super.layoutSubviews()
        SleeveBinding.fit(binding,CGRect(x:0,y:0,width:bounds.width,height:contentSize.height))
    }
}

private final class SleeveInsert: UITextView {
    private lazy var binding = SleeveBinding.attach(to:self)
    override func layoutSubviews() {
        super.layoutSubviews()
        SleeveBinding.fit(binding,bounds)
    }
}

private final class SleeveArt: UIImageView {
    private lazy var binding = SleeveBinding.attach(to:self)
    override func layoutSubviews() {
        super.layoutSubviews()
        SleeveBinding.fit(binding,bounds)
    }
}

private final class SleeveSheetHost: UIView {
    var uncovered: CGFloat = 0
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        point.y >= uncovered && super.point(inside:point,with:event)
    }
}

final class StoreSleeve: UIViewController, UITableViewDataSource, UITableViewDelegate, UIGestureRecognizerDelegate {
    private let backdrop = UIView()
    private let shade = CAGradientLayer()
    private static let tones = NSMapTable<UIImage,UIColor>.weakToStrongObjects()
    static func tone(_ image: UIImage?) -> UIColor {
        if let image, let cached = tones.object(forKey:image) { return cached }
        var rgb = [UInt8](repeating:0,count:4)
        if let source = image?.cgImage {
            rgb.withUnsafeMutableBytes { bytes in
                let context = CGContext(data:bytes.baseAddress,width:1,height:1,bitsPerComponent:8,
                    bytesPerRow:4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
                context?.interpolationQuality = .high
                context?.draw(source,in:CGRect(x:0,y:0,width:1,height:1))
            }
        }
        func channel(_ i: Int) -> CGFloat { 0.035 + CGFloat(rgb[i]) * 0.44 / 255 }
        let color = UIColor(red:channel(0),green:channel(1),blue:channel(2),alpha:1)
        if let image { tones.setObject(color,forKey:image) }
        return color
    }

    private func tintBackdrop(_ image: UIImage?) {
        let color = Self.tone(image)
        UIView.animate(withDuration:UIAccessibility.isReduceMotionEnabled ? 0.12 : 0.36,
                       delay:0,options:[.beginFromCurrentState,.allowUserInteraction]) {
            self.backdrop.backgroundColor = color
        }
    }

    private var notes = SleeveNotes()
    private let formats = UIButton(type: .system)
    private let glass = UIVisualEffectView(effect: UIBlurEffect(style:.systemThinMaterialDark))
    private let menuShield = UIControl()
    private let panel = UIVisualEffectView(effect:UIBlurEffect(style:.systemMaterialDark))
    private let choices = UIScrollView()
    var origin: CGRect?
    private var growing = false
    private var interruptedGrowth = false
    private var playback: AnyCancellable?
    private var albums: [(String,URL?)] = []
    private var selected: Int?
    private let wings = UIView()
    private let neighbors: [UIImageView] = [SleeveArt(), SleeveArt()]
    private var switching = false
    private var travel: CGFloat = 0
    private var switchAlbum: ((Int) -> Void)?
    private(set) var revision = 0
    private let inside: UIImageView = SleeveArt()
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
    private var paperInset: CGFloat = 0
    private var sheetWidth: CGFloat = 0
    private var paperWidth: CGFloat = 0
    private var ink: UIColor { [2,5].contains(edition) ? UIColor(white:0.94,alpha:1) : UIColor(white:0.13,alpha:1) }
    private var accent: UIColor {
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
    }
    private let jacket: UIImageView = SleeveArt()
    private let disc = SleeveRecord(frame:.zero)
    private let medium = UISegmentedControl(items:["LP","CD"])
    private var cd: Bool { medium.selectedSegmentIndex == 1 }
    private var extracted = false
    private var pull: CGFloat = 0
    private var draggingRecord = false
    private var pullStart: CGFloat = 0
    private let pageVisual = SleeveSheetHost()
    private let inserts = UIButton(type:.system)
    private var chromeHidden = false
    private var landscapeStage = false
    private var toolbar: [UIView] { [glass,formats,medium,inserts,poster,more,close] }
    private let insert: UITextView = SleeveInsert()
    private var paperColor = UIColor.white
    private var entryDirection: CGFloat = 0
    private var pulling = false
    private var activeInsert = 0
    private var coverHeight: CGFloat = 0
    private var overlay = CGFloat.zero
    private let page: UITableView = SleeveTable()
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
        super.init(nibName:nil,bundle:nil)
        jacket.image = cover
        if vinyl && StorePrefs.bool("feedback",true) {
            Breadcrumbs.log("store.sleeve.impact")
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
        shade.colors = [UIColor.clear.cgColor,UIColor(white:0,alpha:0.56).cgColor]
        shade.startPoint = CGPoint(x:0.15,y:0)
        shade.endPoint = CGPoint(x:0.86,y:1)
        backdrop.layer.addSublayer(shade)
        tintBackdrop(jacket.image)
        for item in neighbors + [inside,jacket] {
            item.contentMode = .scaleAspectFill
            item.clipsToBounds = true
            item.layer.cornerCurve = .continuous
        }
        view.addSubview(backdrop)
        jacket.backgroundColor = .darkGray
        jacket.layer.anchorPoint = CGPoint(x:0,y:0.5)
        jacket.layer.isDoubleSided = false
        page.insetsContentViewsToSafeArea = true
        page.layer.isDoubleSided = false
        page.overrideUserInterfaceStyle = .light
        page.backgroundColor = UIColor(red:0.96,green:0.93,blue:0.85,alpha:1)
        page.delegate = self
        page.dataSource = self
        page.rowHeight = UITableView.automaticDimension
        page.estimatedRowHeight = 54
        page.contentInset.bottom = 16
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
            more.setImage(UIImage(systemName: "ellipsis"), for: .normal)
            more.tintColor = .white
            view.addSubview(more)
        }
        poster.accessibilityLabel = "海报详情与分享"
        poster.tintColor = .white
        poster.setImage(UIImage(systemName:"rectangle.portrait.on.rectangle.portrait"),for:.normal)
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
        wings.clipsToBounds = true
        view.addSubview(wings)
        for side in neighbors {
            side.isUserInteractionEnabled = true
            side.isAccessibilityElement = true
            side.accessibilityTraits = .button
            side.addGestureRecognizer(UITapGestureRecognizer(target:self,action:#selector(tapNeighbor(_:))))
            wings.addSubview(side)
        }
        refreshNeighbors()
        playback = PlaybackEngine.shared.$currentTrack.combineLatest(PlaybackEngine.shared.$isPlaying)
            .receive(on:DispatchQueue.main).sink { [weak self] _ in
                guard let self else { return }
                for path in self.page.indexPathsForVisibleRows ?? [] {
                    if let cell = self.page.cellForRow(at:path) { self.updatePlayback(cell,path.row) }
                }
            }
        inside.image = jacket.image
        message.textColor = .white
        message.textAlignment = .center
        message.numberOfLines = 0
        message.text = "正在读取曲目…"
        pageVisual.addSubview(page)
        if vinyl {
            insert.addGestureRecognizer(UITapGestureRecognizer(target:self,action:#selector(toggle)))
            insert.isEditable = false
            insert.isSelectable = false
            insert.contentInsetAdjustmentBehavior = .never
            insert.textContainerInset = UIEdgeInsets(top:10,left:8,bottom:10,right:8)
            insert.layer.cornerCurve = .continuous
            view.addSubview(insert)
            medium.selectedSegmentIndex = 0
            refreshRecord()
            medium.addTarget(self,action:#selector(changeMedium),for:.valueChanged)
            view.addSubview(medium)
            disc.addGestureRecognizer(UITapGestureRecognizer(target:self,action:#selector(toggleRecord)))
            jacket.isAccessibilityElement = true
            jacket.accessibilityTraits = .button
            inserts.accessibilityLabel = "切换内页"
            inserts.setImage(UIImage(systemName:"book.closed"),for:.normal)
            inserts.showsMenuAsPrimaryAction = true
            inserts.menu = UIMenu(children:["封底曲目单","聆听手记","乐评档案","人物访谈"].enumerated().map { i,title in
                UIAction(title:title) { [weak self] _ in self?.changeInsert(i) }
            })
            view.addSubview(inserts)
            let hold = UILongPressGestureRecognizer(target:self,action:#selector(holdSleeve(_:)))
            hold.minimumPressDuration = 0.42
            jacket.addGestureRecognizer(hold)
        }
        for part in [disc,inside,jacket,needle,pivot,pageVisual,message,poster,close] { view.addSubview(part) }
        if vinyl {
            view.insertSubview(insert,aboveSubview:inside)
            for control in toolbar where control.superview === view { view.bringSubviewToFront(control) }
            for button in [inserts,poster,more,close] {
                button.tintColor = .white
                button.setPreferredSymbolConfiguration(.init(pointSize:15,weight:.semibold),forImageIn:.normal)
                let backing = UIView(frame:CGRect(x:6,y:6,width:32,height:32))
                backing.isUserInteractionEnabled = false
                backing.backgroundColor = UIColor.black.withAlphaComponent(0.32)
                backing.layer.cornerRadius = 16
                button.insertSubview(backing,at:0)
            }
            formats.titleLabel?.adjustsFontSizeToFitWidth = true
            formats.titleLabel?.minimumScaleFactor = 0.7
        }
        for part in [disc,inside,jacket,needle,pivot] { part.isHidden = !vinyl }
        inside.isUserInteractionEnabled = true
        inside.addGestureRecognizer(UITapGestureRecognizer(target:self,action:#selector(toggle)))
        jacket.isUserInteractionEnabled = true
        jacket.addGestureRecognizer(UITapGestureRecognizer(target:self,action:#selector(toggleRecord)))
        menuShield.addSubview(panel)
        menuShield.isHidden = true
        view.addSubview(menuShield)
        let pan = UIPanGestureRecognizer(target:self,action:#selector(drag))
        pan.delegate = self
        view.addGestureRecognizer(pan)
        page.panGestureRecognizer.require(toFail:pan)
        if vinyl && !UIAccessibility.isReduceMotionEnabled {
            growing = true
            view.backgroundColor = .clear
            for item in view.subviews where item !== jacket { item.alpha = 0 }
        }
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
        shade.frame = backdrop.bounds
        let r = view.safeAreaLayoutGuide.layoutFrame
        menuShield.frame = view.bounds
        panel.frame = CGRect(x:r.minX+6,y:r.minY+46,width:192,height:min(324,max(1,r.height-52)))
        choices.frame = panel.bounds.insetBy(dx:0,dy:8)
        let wide = vinyl && r.width > r.height
        landscapeStage = wide
        close.frame = CGRect(x:r.maxX-44,y:r.minY,width:44,height:44)
        more.frame = close.frame.offsetBy(dx:-44,dy:0)
        poster.frame = close.frame.offsetBy(dx:actions == nil || more.isHidden ? -44 : -88,dy:0)
        inserts.frame = poster.frame.offsetBy(dx:-44,dy:0)
        let right = vinyl ? inserts.frame.minX : poster.frame.minX
        let compact = vinyl && right-r.minX < 190
        let top: CGFloat = compact ? 92 : 48
        medium.frame = CGRect(x:compact ? r.midX-48 : right-96,y:r.minY+(compact ? 44 : 0),width:96,height:44)
        formats.frame = CGRect(x:r.minX+4,y:r.minY,width:min(150,right-r.minX-(vinyl && !compact ? 104 : 8)),height:44)
        glass.frame = formats.frame.insetBy(dx:0,dy:5)
        let bodyHeight = max(1,r.height-top)
        let stageHeight = vinyl ? (wide ? bodyHeight : bodyHeight*0.40) : 0
        stage = CGRect(x:r.minX,y:r.minY+top,width:wide ? r.width*0.43 : r.width,height:stageHeight)
        let width = vinyl ? min(640,r.width*(wide ? 0.53 : 0.96)) : r.width
        let paper = CGRect(x:wide ? r.maxX-width-r.width*0.02 : r.midX-width/2,y:vinyl ? r.minY : stage.minY,
                           width:width,height:vinyl ? r.height : bodyHeight)
        let inset = vinyl ? top + (wide ? 0 : stageHeight) : 0
        if overlay != inset {
            let wasAtTop = page.contentOffset.y <= -overlay+1
            overlay = inset
            page.contentInset.top = inset
            if wasAtTop { page.contentOffset.y = -inset }
        }
        message.frame = CGRect(x:paper.minX+12,y:paper.minY+inset+8,
                               width:paper.width-24,height:max(1,paper.height-inset-16))
        // Never derive layout from a projected frame, even during an interrupted turn.
        pageVisual.bounds.size = paper.size
        pageVisual.center = CGPoint(x:paper.midX,y:paper.midY)
        page.bounds.size = paper.size
        page.center = CGPoint(x:paper.width/2,y:paper.height/2)
        page.layer.cornerCurve = .continuous
        page.layer.cornerRadius = width * AlbumBinding.radius
        if !tracks.isEmpty && (paperWidth != width || sheetWidth != paper.width) {
            paperInset = 0
            sheetWidth = paper.width
            compose(width)
        }
        render(progress)
        #if DEBUG
        Breadcrumbs.log("store.sleeve.layout rev=\(revision) bounds=\(view.bounds) safe=\(r) page=\(pageVisual.frame) inside=\(inside.frame) wings=\(wings.frame) travel=\(travel) progress=\(progress)")
        #endif
    }

    func configureShelf(_ items: [(String,URL?)], current: Int?, select: @escaping (Int) -> Void) {
        albums = items
        selected = current
        switchAlbum = select
    }
    private func refreshNeighbors() {
        wings.isHidden = !vinyl || albums.count < 2 || selected == nil
        guard !wings.isHidden, let selected else { return }
        for (slot, side) in neighbors.enumerated() {
            let index = (selected + (slot == 0 ? -1 : 1) + albums.count) % albums.count
            let (title,url) = albums[index]
            side.tag = index
            side.accessibilityLabel = title
            side.image = NativeCoverLoader.shared.placeholderImage(for:title)
            guard let url else { continue }
            Task { @MainActor [weak side] in
                let art = await NativeCoverLoader.shared.image(for:url.absoluteString,tier:1200)
                if side?.tag == index, let art { side?.image = art }
            }
        }
    }

    @objc private func tapNeighbor(_ tap: UITapGestureRecognizer) {
        guard let side = tap.view else { return }
        Breadcrumbs.log("store.shelf.tap item=\(side.tag)")
        move(to:side === neighbors[0] ? -1 : 1)
    }

    private func move(to direction: Int) {
        guard let selected, albums.count > 1 else { return }
        let reduced = UIAccessibility.isReduceMotionEnabled
        if direction != 0 {
            let index = (selected + direction + albums.count) % albums.count
            selectAlbum(index,direction:direction)
            return
        }
        UIView.animate(withDuration:reduced ? 0 : 0.44,delay:0,usingSpringWithDamping:0.87,
                       initialSpringVelocity:0,options:[.allowUserInteraction,.beginFromCurrentState]) {
            self.travel = 0
            self.render(self.progress)
        }
    }

    private func selectAlbum(_ index: Int, direction: Int) {
        Breadcrumbs.log("store.shelf.select item=\(index)")
        revision += 1
        for item in [inside,jacket,disc,needle,pivot,pageVisual,wings,insert,page] + neighbors {
            for key in item.layer.animationKeys() ?? [] where key != "spin" {
                item.layer.removeAnimation(forKey:key)
            }
        }
        entryDirection = CGFloat(direction)
        if vinyl && !UIAccessibility.isReduceMotionEnabled,
           let outgoing = pageVisual.snapshotView(afterScreenUpdates:false) {
            outgoing.isUserInteractionEnabled = false
            outgoing.frame = pageVisual.frame
            view.insertSubview(outgoing,belowSubview:pageVisual)
            let destination = pageVisual.center.x-entryDirection*pageVisual.bounds.width
            UIView.animate(withDuration:0.42,delay:0,usingSpringWithDamping:0.91,initialSpringVelocity:0,
                           options:[.allowUserInteraction,.beginFromCurrentState]) {
                outgoing.center.x = destination
                outgoing.alpha = 0
            } completion: { _ in outgoing.removeFromSuperview() }
        }
        let offset = travel + entryDirection * stage.width * 0.485
        travel = vinyl && !UIAccessibility.isReduceMotionEnabled ? offset : 0
        insert.text = ""
        start = 0
        progress = 0
        extracted = false
        pull = 0
        disc.rotate(false)
        view.transform = .identity
        pendingCover = nil
        let image = neighbors[direction > 0 ? 1 : 0].image
            ?? NativeCoverLoader.shared.placeholderImage(for:albums[index].0)
        let previous = jacket.image
        selected = index
        refreshNeighbors()
        if vinyl { neighbors[direction > 0 ? 0 : 1].image = previous }
        more.isHidden = true
        actions = nil
        play = nil
        tracks = []
        pageVisual.isHidden = true
        page.reloadData()
        page.setContentOffset(CGPoint(x:0,y:-overlay),animated:false)
        poster.isEnabled = false
        message.text = albums[index].0
        message.isHidden = false
        jacket.image = image
        inside.image = image
        if !vinyl { tintBackdrop(image) }
        refreshRecord()
        render(progress)
        if vinyl { travel = 0; settle(false) }
        view.setNeedsLayout()
        switchAlbum?(index)
    }

    func populate(_ rows: [FoliaTrack], notes: SleeveNotes, refreshCover: Bool = true, play: @escaping (Int) -> Void) {
        guard !rows.isEmpty else {
            message.text = "暂无可播放曲目，请检查 Apple Music 授权与网络连接。"
            return
        }
        self.tracks = rows
        self.notes = notes
        self.play = play
        if vinyl { updateInsert(); refreshRecord() }
        message.isHidden = true
        poster.isEnabled = true
        paperWidth = 0
        view.setNeedsLayout()
        if refreshCover, let url = rows.first?.artworkURL { requestCover(url) }
    }

    private var pendingCover: URL?
    func requestCover(_ url: URL) {
        guard (url.isFileURL || url.scheme == "https"), pendingCover != url else { return }
        pendingCover = url
        let request = revision
        Task { @MainActor [weak self] in
            guard let art = await NativeCoverLoader.shared.image(for:url.absoluteString,tier:1200),
                  let self, self.revision == request, self.pendingCover == url else { return }
            Breadcrumbs.log("store.sleeve.cover pixels=\(art.cgImage?.width ?? 0) revision=\(request)")
            self.jacket.image = art
            self.inside.image = art
            self.tintBackdrop(art)
            self.refreshRecord()
            self.headerBase?.image = art
            self.headerCover?.image = art
            if self.activeInsert == 2 { self.updateInsert() }
            (self.presentedViewController as? StorePrint)?.updateArt(art)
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
        pageVisual.isHidden = tracks.isEmpty
        guard vinyl else { return }
        let closedSize = min(stage.width*(cd ? 0.51 : 0.59),stage.height*(cd ? 0.78 : 0.58),310)
        let insertSize = min(stage.width*0.45,stage.height*0.66,310)
        let distance = max(1,stage.width*0.485)
        let blend = min(1,abs(travel)/distance)
        // Use the same geometry before and after the neighbor becomes the jacket.
        func extent(_ offset: CGFloat) -> CGFloat {
            let t = min(1,abs(offset)/distance)
            return closedSize + (min(closedSize,stage.width*0.35)-closedSize)*t
        }
        let size = extent(travel)
        let s = max(1,size+(insertSize-size)*fraction)
        if albums.count > 1 {
            let from = Self.tone(jacket.image).cgColor.components ?? []
            let to = Self.tone(neighbors[travel < 0 ? 1 : 0].image).cgColor.components ?? []
            if from.count >= 3 && to.count >= 3 {
                func mix(_ i: Int) -> CGFloat { from[i]+(to[i]-from[i])*blend }
                backdrop.backgroundColor = UIColor(red:mix(0),green:mix(1),blue:mix(2),alpha:1)
            }
        }
        pageVisual.transform = CGAffineTransform(translationX:travel*pageVisual.bounds.width/distance,y:0)
        pageVisual.alpha = growing && !didOpen ? 0 : 1-blend*0.45
        wings.bounds = CGRect(origin:.zero,size:stage.size)
        wings.center = CGPoint(x:stage.midX,y:stage.midY)
        for (slot, side) in neighbors.enumerated() {
            let sign: CGFloat = slot == 0 ? -1 : 1
            let edge = stage.width/2 + sign*distance
            let sideSize = max(1,extent(sign*distance+travel))
            side.bounds.size = CGSize(width:sideSize,height:sideSize)
            side.center = CGPoint(x:edge + travel,y:stage.height/2)
            side.layer.cornerRadius = sideSize * AlbumBinding.radius
            side.transform = CGAffineTransform(rotationAngle:cd ? 7 * .pi/180 : 0)
        }
        let p = pull*(1-fraction)*(1-blend)
        let center = CGPoint(x:stage.midX + travel - (cd ? s*0.21*p : 0),
                             y:stage.midY - (cd ? 0 : s*0.3264*p))
        for item in [inside,jacket] {
            item.bounds.size = CGSize(width:s,height:s)
            item.layer.cornerRadius = s * AlbumBinding.radius
        }
        insert.layer.cornerRadius = s * AlbumBinding.radius
        jacket.layer.position = CGPoint(x:center.x-s/2,y:center.y) // Left hinge
        inside.center = center
        insert.bounds.size = inside.bounds.size
        insert.center = CGPoint(x:center.x-s*0.04*fraction,y:center.y+s*0.04*fraction)
        insert.alpha = fraction
        insert.isUserInteractionEnabled = fraction > 0.95
        insert.isHidden = tracks.isEmpty
        inside.alpha = fraction
        let diameter = s*(cd ? 0.90 : 0.96)
        disc.bounds.size = CGSize(width:diameter,height:diameter)
        disc.center = CGPoint(x:center.x+(cd ? diameter*0.58*p : 0)+s*0.32*fraction,
                              y:center.y+(cd ? 0 : diameter*0.68*p)-s*0.15*fraction)
        needle.bounds.size = CGSize(width:4,height:s*0.36)
        needle.layer.position = CGPoint(x:disc.center.x+s*0.42,y:disc.center.y-s*0.44)
        pivot.bounds.size = CGSize(width:14,height:14)
        pivot.center = needle.layer.position
        needle.alpha = fraction
        pivot.alpha = fraction
        needle.transform = CGAffineTransform(rotationAngle:(32*fraction-6) * .pi/180)
        var perspective = CATransform3DIdentity
        perspective.m34 = -0.001
        let angle = fraction * 119 * .pi / 180
        jacket.layer.transform = CATransform3DRotate(perspective,-angle,0,1,0)
        if cd {
            let tilt = 7 * CGFloat.pi/180 * (1-fraction)
            jacket.layer.position = CGPoint(x:center.x-s*cos(tilt)/2,y:center.y-s*sin(tilt)/2)
            jacket.layer.transform = CATransform3DRotate(jacket.layer.transform,tilt,0,0,1)
        }
        if growing, !didOpen {
            let rect = origin.map { view.convert($0,from:nil) } ?? stage.insetBy(dx:stage.width*0.35,dy:stage.height*0.35)
            jacket.layer.position = CGPoint(x:rect.minX,y:rect.midY)
            jacket.layer.transform = CATransform3DMakeScale(rect.width/max(1,s),rect.height/max(1,s),1)
        }
        pageVisual.isUserInteractionEnabled = !growing
        pageVisual.uncovered = max(0,-page.contentOffset.y)
        jacket.isUserInteractionEnabled = fraction <= 0.5
        if !growing || didOpen { scrollViewDidScroll(page) }
    }
    private func compose(_ w: CGFloat) {
        paperWidth = w
        let accent = self.accent
        formats.setTitle(editions[edition]+"  ﹀",for:.normal)
        let cream = UIColor(red:0.98,green:0.96,blue:0.9,alpha:1)
        let colors: [UIColor] = [cream,.white,UIColor(white:0.08,alpha:1),
            UIColor(white:0.93,alpha:1),UIColor(red:0.92,green:0.86,blue:0.79,alpha:1),
            UIColor(red:0.04,green:0.16,blue:0.12,alpha:1),UIColor(red:0.95,green:0.94,blue:0.88,alpha:1)]
        paperColor = colors[edition]
        page.backgroundColor = vinyl ? .clear : paperColor
        let title = tracks.first.map { $0.album.isEmpty ? $0.title : $0.album } ?? ""
        let artist = notes.artist.isEmpty ? (tracks.first?.artist.albumText ?? "") : notes.artist.albumText
        let meta = [artist,notes.genre,"\(tracks.count) 首",notes.fallback ? "未匹配完整专辑 · 仅列现有曲目" : ""].filter { !$0.isEmpty }.joined(separator:"  ·  ")
        func fullWidth(_ content: UIView) -> UIView {
            let host = UIView(frame:CGRect(x:0,y:0,width:sheetWidth,height:content.bounds.height))
            content.frame.origin.x = paperInset
            host.addSubview(content)
            return host
        }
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
        if vinyl && edition == 0 {
            let size = min(w*0.2,2*width/CGFloat(max(1,title.count)))
            let heading = label(head,title,CGRect(x:margin,y:14,width:width,height:1),max(22,size),.black)
            heading.frame.size.height = ceil(heading.sizeThatFits(CGSize(width:width,height:.greatestFiniteMagnitude)).height)
            y = heading.frame.maxY+6
            let rule = UIView(frame:CGRect(x:margin,y:y,width:width,height:3))
            rule.backgroundColor = ink
            head.addSubview(rule)
            y += 9
            line(head,[meta,notes.year].filter { !$0.isEmpty }.joined(separator:"  ·  "),13)
            let h = min(270,page.bounds.height*0.27,view.bounds.width*0.54)
            let small = (width-6)/3
            headerBase = photo(head,CGRect(x:margin,y:y,width:small*2,height:h))
            let strip = UIView(frame:CGRect(x:margin+small*2+6,y:y,width:small,height:h))
            strip.backgroundColor = accent
            head.addSubview(strip)
            headerCover = photo(strip,CGRect(x:small*0.1,y:h*0.02,width:small*0.8,height:h*0.56))
            headerCover?.contentMode = .scaleAspectFit
            let count = label(strip,String(format:"%02d",tracks.count),CGRect(x:0,y:h*0.58,width:small,height:h*0.42),
                              min(h*0.35,small*0.62),.black,.white)
            count.textAlignment = .center
            count.adjustsFontSizeToFitWidth = true
            y += h+12
            let rows = (tracks.count+1)/2
            for row in 0..<rows {
                var bottom = y
                for col in 0..<2 {
                    let i = col*rows+row
                    guard i < tracks.count else { continue }
                    let box = CGRect(x:margin+CGFloat(col)*width/2,y:y,width:width/2-5,height:1)
                    let song = label(head,String(format:"%02d  ",i+1)+tracks[i].title.albumText,box,12)
                    song.frame.size.height = ceil(song.sizeThatFits(CGSize(width:box.width,height:.greatestFiniteMagnitude)).height)
                    bottom = max(bottom,song.frame.maxY)
                }
                for column in 0..<2 where column*rows+row < tracks.count {
                    let rule = UIView(frame:CGRect(x:margin+CGFloat(column)*width/2,y:bottom+2,width:width/2-5,height:0.5))
                    rule.backgroundColor = ink.withAlphaComponent(0.32)
                    head.addSubview(rule)
                }
                y = bottom+5
            }
            y += 12
        } else {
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
            caption.frame.size.height = max(54,ceil(caption.sizeThatFits(
                CGSize(width:w-band,height:.greatestFiniteMagnitude)).height)+12)
            spine.frame.size.height = caption.frame.maxY
            caption.backgroundColor = edition == 5 ? UIColor(red:0.72,green:0.1,blue:0.08,alpha:1) : accent
            y = caption.frame.maxY+20
            line(head,title,min(43,w*0.092),true)
            line(head,meta,13)
            section(head,2,"曲目")
        }
        head.frame = CGRect(x:0,y:0,width:w,height:y)
        head.backgroundColor = paperColor
        head.layer.cornerRadius = w * AlbumBinding.radius
        head.layer.maskedCorners = [.layerMinXMinYCorner,.layerMaxXMinYCorner]
        head.layer.cornerCurve = .continuous
        head.clipsToBounds = true
        coverHeight = y
        let header = fullWidth(head)
        if vinyl {
            let offset = y
            let intro = UIView()
            intro.backgroundColor = paperColor
            header.addSubview(intro)
            y = margin
            line(intro,title,28,true)
            line(intro,[meta,notes.year].filter { !$0.isEmpty }.joined(separator:" · "),14)
            line(intro,notes.copy,16)
            y += margin
            intro.frame = CGRect(x:0,y:offset,width:w,height:y)
            header.frame.size.height = offset+y
        }
        page.tableHeaderView = header
        y = 16
        do {
            let info = notes.descriptions(tracks)
            section(foot,3,"专辑信息")
            if !vinyl || notes.copy.albumText.isEmpty { line(foot,info.album,16) }
            if !notes.copy.albumText.isEmpty { line(foot,notes.label,14) }
            if !info.artist.isEmpty {
                line(foot,"艺人介绍",17,true)
                line(foot,info.artist,16)
            }
            section(foot,4,"参与艺人  /  CREDITS")
            var artists = [String]()
            for t in tracks where !artists.contains(t.artist) && !t.artist.isEmpty { artists.append(t.artist) }
            for (i,who) in artists.enumerated() {
                let x = margin+CGFloat(i%2)*width/2
                let credit = label(foot,who+"\n演出",CGRect(x:x,y:y,width:width/2-6,height:54),14,.medium)
                credit.numberOfLines = 2
                if i%2 == 1 || i == artists.count-1 { y += 58 }
            }
            if !notes.composers.isEmpty { line(foot,"作曲  "+notes.composers.joined(separator:"、"),14) }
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
        if vinyl || !notes.copy.isEmpty { line(foot,notes.rights,12) }
        let imprint = UIImageView(image:StoreImprint.image(width:w,ink:ink))
        imprint.frame.origin.y = y
        foot.addSubview(imprint)
        y += imprint.bounds.height
        foot.frame = CGRect(x:0,y:0,width:w,height:y+18)
        foot.backgroundColor = paperColor
        foot.layer.cornerRadius = head.layer.cornerRadius
        foot.layer.cornerCurve = .continuous
        foot.layer.maskedCorners = [.layerMinXMaxYCorner,.layerMaxXMaxYCorner]
        foot.clipsToBounds = true
        page.tableFooterView = fullWidth(foot)
        page.reloadData()
        page.setContentOffset(CGPoint(x:0,y:-overlay),animated:false)
        if entryDirection != 0 {
            let direction = entryDirection
            entryDirection = 0
            if !UIAccessibility.isReduceMotionEnabled {
                page.transform = CGAffineTransform(translationX:direction*w,y:0)
                UIView.animate(withDuration:0.46,delay:0,usingSpringWithDamping:0.9,initialSpringVelocity:0,
                               options:[.allowUserInteraction,.beginFromCurrentState]) { self.page.transform = .identity }
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard vinyl, !didOpen else { return }
        didOpen = true
        guard growing else { settle(false); return }
        Breadcrumbs.log("store.sleeve.grow")
        UIView.animate(withDuration:0.42,delay:0,usingSpringWithDamping:0.9,initialSpringVelocity:0,
                       options:[.allowUserInteraction,.beginFromCurrentState]) {
            self.view.backgroundColor = UIColor.black.withAlphaComponent(0.86)
            for item in self.view.subviews where item !== self.jacket && item !== self.disc { item.alpha = 1 }
            self.backdrop.alpha = 1
            self.render(0)
        } completion: { [weak self] _ in
            guard let self, self.growing else { return }
            self.growing = false
            if !self.isBeingDismissed { self.settle(false) }
        }
    }

    private func updateInsert() {
        guard let first = tracks.first else { return }
        let title = first.album.isEmpty ? first.title : first.album
        let artist = notes.artist.isEmpty ? first.artist : notes.artist
        let facts = [notes.year,notes.genre,"\(tracks.count) 首",notes.label].filter { !$0.isEmpty }.joined(separator:" · ")
        let details = notes.descriptions(tracks)
        let dark = activeInsert == 3
        let color: UIColor = dark ? .white : .black
        let text = NSMutableAttributedString(string:(dark ? artist : title)+"\n",attributes:[
            .font:UIFont.boldSystemFont(ofSize:19),.foregroundColor:color])
        if activeInsert == 2, let cover = jacket.image {
            let image = NSTextAttachment()
            image.image = cover
            image.bounds = CGRect(x:0,y:0,width:58,height:58)
            text.append(NSAttributedString(attachment:image))
        }
        let body: String
        switch activeInsert {
        case 0: body = tracks.enumerated().map { String(format:"%02d  ",$0.offset+1)+$0.element.title.albumText }.joined(separator:"\n")
        case 3: body = details.artist.isEmpty ? details.album : details.artist
        default: body = details.album
        }
        let style = NSMutableParagraphStyle()
        style.lineSpacing = activeInsert == 1 ? 8 : 4
        let fields = [dark ? title : artist,facts,body,notes.rights].filter { !$0.isEmpty }
        text.append(NSAttributedString(string:fields.joined(separator:"\n\n"),attributes:[
            .font:UIFont.systemFont(ofSize:14),.foregroundColor:color,.paragraphStyle:style]))
        insert.backgroundColor = dark ? UIColor(white:0.12,alpha:1) : UIColor(red:0.97,green:0.94,blue:0.87,alpha:1)
        insert.attributedText = text
        insert.setContentOffset(.zero,animated:false)
    }

    private func changeInsert(_ next: Int) {
        let duration = UIAccessibility.isReduceMotionEnabled ? 0.0 : 0.2
        UIView.animate(withDuration:duration,delay:0,usingSpringWithDamping:0.9,initialSpringVelocity:0,
                       options:[.allowUserInteraction,.beginFromCurrentState]) {
            self.render(0)
        } completion: { [weak self] finished in
            guard let self, finished else { return }
            self.activeInsert = next
            self.updateInsert()
            self.settle(true)
        }
    }

    @objc private func holdSleeve(_ hold: UILongPressGestureRecognizer) {
        if hold.state == .began { toggle() }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === page, vinyl else { return }
        pageVisual.uncovered = max(0,-page.contentOffset.y)
        if page.isDragging || (chromeHidden && page.contentOffset.y <= -overlay+1) {
            let speed = page.panGestureRecognizer.velocity(in:view).y
            let hide = page.contentOffset.y > -overlay+8 && (speed < -30 || (chromeHidden && speed < 30))
            if hide != chromeHidden {
                chromeHidden = hide
                UIView.animate(withDuration:UIAccessibility.isReduceMotionEnabled ? 0 : 0.32,delay:0,
                               usingSpringWithDamping:0.92,initialSpringVelocity:0,options:[.allowUserInteraction,.beginFromCurrentState]) {
                    for control in self.toolbar {
                        control.alpha = hide ? 0 : 1
                        control.transform = hide && !UIAccessibility.isReduceMotionEnabled ? CGAffineTransform(translationX:0,y:-22) : .identity
                    }
                }
            }
        }
        let opacity = landscapeStage || overlay == 0 ? 1 : min(1,pageVisual.uncovered/overlay)
        wings.alpha = opacity
        if !growing || didOpen {
            let centered = max(0,1-abs(travel)/max(1,stage.width*0.485))
            disc.alpha = opacity * min(1, 8 * max(progress,pull)) * centered
            jacket.alpha = opacity
            for part in [inside,insert,needle,pivot] as [UIView] { part.alpha = opacity*progress }
        }
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset target: UnsafeMutablePointer<CGPoint>) {
        guard scrollView === page, vinyl else { return }
        let end = max(0,page.contentSize.height+page.contentInset.bottom-page.bounds.height)
        let stops = [-overlay,0,min(end,coverHeight)]
        let y = target.pointee.y
        if let nearest = stops.min(by:{ abs($0-y) < abs($1-y) }), y < 0 || abs(nearest-y) < 56 {
            target.pointee.y = nearest
        }
    }

    private func refreshRecord() {
        guard vinyl, let image = jacket.image else { return }
        let track = tracks.first
        let album = track?.album ?? ""
        disc.configure(image,cd:cd,title:album.isEmpty ? (track?.title ?? "") : album,
                       artist:track?.artist ?? "")
    }

    @objc private func changeMedium() {
        refreshRecord()
        setExtracted(extracted)
    }

    @objc private func toggleRecord() {
        guard !growing else { return }
        if open { settle(false) } else { setExtracted(!extracted) }
    }

    private func setExtracted(_ value: Bool) {
        extracted = value
        pull = value ? 1 : 0
        settle(false)
    }

    @objc private func toggle() { settle(!open) }
    private func settle(_ value: Bool) {
        Breadcrumbs.log("store.sleeve.settle open=\(value)")
        growing = false
        open = value
        jacket.accessibilityLabel = extracted && !value ? "收回唱片" : "抽出唱片"
        if value {
            extracted = false
            pull = 0
        }
        disc.rotate(extracted)
        UIView.animate(withDuration:UIAccessibility.isReduceMotionEnabled ? 0 : 0.5,
                       delay:0,usingSpringWithDamping:0.89,initialSpringVelocity:0,
                       options:[.allowUserInteraction,.beginFromCurrentState]) {
            self.view.transform = .identity
            self.render(value ? 1 : 0)
        }
    }
    private func canSwitch(_ pan: UIPanGestureRecognizer) -> Bool {
        let point = pan.location(in:view)
        let velocity = pan.velocity(in:view)
        guard albums.count > 1, selected != nil, !growing,
              point.x - pan.translation(in:view).x > 24, abs(velocity.x) > abs(velocity.y) else { return false }
        if vinyl { return stage.contains(point) || pageVisual.frame.contains(point) }
        guard let headerCover else { return false }
        return headerCover.bounds.contains(pan.location(in:headerCover))
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        guard menuShield.isHidden else { return false }
        let v = pan.velocity(in:view)
        let x = pan.location(in:view).x - pan.translation(in:view).x
        if x > 24, let rail, rail.bounds.contains(pan.location(in:rail)), abs(v.x) > abs(v.y) { return false }
        if vinyl && x > 24 && !chromeHidden && toolbar.contains(where:{ $0.superview === view && !$0.isHidden && $0.frame.contains(pan.location(in:view)) }) { return false }
        if grabsRecord(pan) { return true }
        if canSwitch(pan) { return true }
        if vinyl && x > 24 && stage.contains(pan.location(in:view)) && (landscapeStage || pan.location(in:pageVisual).y < pageVisual.uncovered) {
            if insert.isUserInteractionEnabled && insert.frame.contains(pan.location(in:view)) && abs(v.y) > abs(v.x) { return false }
            if abs(v.y) > abs(v.x) && (open || v.y < 0) { return true }
        }
        if abs(v.x) > abs(v.y) { return v.x > 0 || (vinyl && (!open || jacket.layer.animationKeys()?.isEmpty == false)) }
        return v.y > 0 && page.contentOffset.y <= -overlay
    }
    private func grabsRecord(_ pan: UIPanGestureRecognizer) -> Bool {
        guard vinyl, !open, !growing else { return false }
        let v = pan.velocity(in:view)
        let d = pan.translation(in:view)
        let point = pan.location(in:view)
        let origin = CGPoint(x:point.x-d.x,y:point.y-d.y)
        guard origin.x > 24, (jacket.frame.contains(origin) || disc.frame.contains(origin)),
              landscapeStage || origin.y < pageVisual.frame.minY+pageVisual.uncovered else { return false }
        return cd ? abs(v.x) > abs(v.y) : abs(v.y) > abs(v.x)
    }

    @objc private func drag(_ pan: UIPanGestureRecognizer) {
        let d = pan.translation(in:view)
        if pan.state == .began {
            draggingRecord = grabsRecord(pan)
            if draggingRecord {
                let shown = disc.layer.presentation()?.position ?? disc.center
                let delta = cd ? shown.x-stage.midX-travel : shown.y-stage.midY
                let range = jacket.bounds.width*(cd ? 0.312 : 0.3264)
                pullStart = min(1,max(0,delta/max(1,range)))
                for item in [disc,jacket] as [UIView] { item.layer.removeAnimation(forKey:"position") }
            }
        }
        if draggingRecord {
            let range = max(1,jacket.bounds.width*0.53)
            pull = min(1,max(0,pullStart+(cd ? d.x : d.y)/range))
            switch pan.state {
            case .began,.changed:
                if !UIAccessibility.isReduceMotionEnabled { render(progress) }
            case .ended,.failed,.cancelled:
                draggingRecord = false
                let velocity = pan.velocity(in:view)
                let projected = pull+(cd ? velocity.x : velocity.y)*0.15/range
                setExtracted(pan.state == .ended ? projected > 0.5 : extracted)
            default: break
            }
            return
        }
        if pan.state == .began {
            switching = canSwitch(pan)
            if switching {
                Breadcrumbs.log("store.shelf.begin")
                if vinyl, let shown = inside.layer.presentation() {
                    let offset = shown.position.x - inside.layer.position.x
                    pan.setTranslation(CGPoint(x:offset,y:0),in:view)
                    let moving: [UIView] = [inside,jacket,disc,needle,pivot,insert,pageVisual,page]
                    for item in moving + neighbors {
                        item.layer.removeAnimation(forKey:"position")
                        item.layer.removeAnimation(forKey:"transform")
                    }
                    travel += offset
                    render(progress)
                }
            }
        }
        if switching {
            switch pan.state {
            case .changed:
                if vinyl && !UIAccessibility.isReduceMotionEnabled {
                    let limit = stage.width * 0.485
                    travel = max(-limit,min(limit,d.x))
                    render(progress)
                }
            case .ended,.failed,.cancelled:
                switching = false
                let projected = d.x + pan.velocity(in:view).x * 0.15
                let step = pan.state == .ended && abs(projected) > stage.width*0.14 ? (projected < 0 ? 1 : -1) : 0
                Breadcrumbs.log(step == 0 ? "store.shelf.cancel" : "store.shelf.end step=\(step)")
                move(to:step)
            default: break
            }
            return
        }
        switch pan.state {
        case .began:
            Breadcrumbs.log("v4.sleeve.begin")
            let speed = pan.velocity(in:view)
            pulling = vinyl && abs(speed.y) > abs(speed.x) && (open || speed.y < 0) && stage.contains(pan.location(in:view))
            down = !pulling && speed.y > abs(speed.x)
            exiting = down || speed.x > abs(speed.y)
            if !vinyl { return }
            interruptedGrowth = growing
            if growing {
                growing = false
                start = 0
                break
            }
            start = min(1,max(0,CGFloat(inside.layer.presentation()?.opacity ?? Float(progress))))
            for item in [jacket,inside,pageVisual,needle,pivot,disc,insert] {
                for key in item.layer.animationKeys() ?? [] where key != "spin" {
                    item.layer.removeAnimation(forKey:key)
                }
            }
            render(start)

        case .changed:
            if exiting { view.transform = CGAffineTransform(translationX:down ? 0 : max(0,d.x),y:down ? max(0,d.y) : 0) }
            else if vinyl {
                let target = min(1,max(0,start-(pulling ? d.y : d.x)/max(1,inside.bounds.width*0.72)))
                if interruptedGrowth {
                    interruptedGrowth = false
                    UIView.animate(withDuration:0.18,delay:0,usingSpringWithDamping:1,initialSpringVelocity:0,
                                   options:[.allowUserInteraction,.beginFromCurrentState]) { self.render(target) }
                } else { render(target) }
            }
        case .ended:
            Breadcrumbs.log("v4.sleeve.end")
            if exiting && (down ? d.y : d.x) > 65 { dismiss(animated:true) }
            else {
                let projected = progress - (pulling ? pan.velocity(in:view).y*0.148/max(1,inside.bounds.width*0.72) : 0)
                settle(vinyl && (interruptedGrowth || projected > 0.5))
            }
        case .cancelled,.failed: Breadcrumbs.log("v4.sleeve.cancel"); settle(open)
        default: break
        }
    }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        tracks.count
    }
    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier:"song") ?? UITableViewCell(style:.default,reuseIdentifier:"song")
        cell.textLabel?.textColor = ink
        cell.textLabel?.font = .systemFont(ofSize:14,weight:.medium)
        cell.textLabel?.numberOfLines = 0
        cell.textLabel?.lineBreakMode = .byCharWrapping
        cell.layoutMargins = UIEdgeInsets(top:14,left:16,bottom:14,right:16)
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
        updatePlayback(cell,path.row)
        cell.tintColor = ink
        return cell
    }
    func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        choose(path.row)
    }
    private func updatePlayback(_ cell: UITableViewCell, _ i: Int) {
        guard tracks.indices.contains(i) else { return }
        let engine = PlaybackEngine.shared
        let active = tracks[i].id == engine.currentTrack?.id
        cell.imageView?.image = UIImage(systemName:active ? (engine.isPlaying ? "waveform" : "pause.fill") : "play.fill")
        cell.accessibilityValue = active ? (engine.isPlaying ? "正在播放" : "已暂停") : nil
        cell.backgroundColor = paperColor
    }
    private func choose(_ i: Int) {
        guard tracks.indices.contains(i) else { return }
        page.deselectRow(at:IndexPath(row:i,section:0),animated:true)
        Breadcrumbs.log("store.sleeve.play row=\(i)")
        play?(i)
    }
}
#endif
