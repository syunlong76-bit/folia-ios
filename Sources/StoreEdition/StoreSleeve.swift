#if STORE_EDITION
import UIKit

final class StoreSleeve: UIViewController, UITableViewDataSource, UITableViewDelegate, UIGestureRecognizerDelegate {
    private let backdrop = UIImageView()
    private let summary = UILabel()
    private let spine = UIView()
    private let jacket = UIImageView()
    private let disc: VinylDiscView
    private let page = UITableView()
    private let needle = UIView()
    private let pivot = UIView()
    private let headerCover = UIImageView()
    private let headerTitle = UILabel()
    private let headerArtist = UILabel()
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

    init(image: UIImage?, tracks: [FoliaTrack], details: [String] = [], play: @escaping (Int) -> Void) {
        self.tracks = tracks
        self.play = play
        disc = VinylDiscView(coverImage: image)
        super.init(nibName:nil,bundle:nil)
        jacket.image = image
        summary.text = details.joined(separator: "\n\n")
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
        spine.backgroundColor = UIColor(red:0.56,green:0.21,blue:0.12,alpha:1)
        page.backgroundView = UIView()
        page.backgroundView?.addSubview(spine)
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
        let header = UIView(frame:CGRect(x:0,y:0,width:1,height:1))
        let cover = headerCover
        cover.image = jacket.image
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        let title = headerTitle
        title.numberOfLines = 2
        title.font = UIFont(name:"Georgia-Italic",size:24)
        title.text = tracks.first.map { $0.album.isEmpty ? $0.title : $0.album }
        let artist = headerArtist
        artist.font = .systemFont(ofSize:14)
        artist.text = (tracks.first?.artist ?? "") + " · \(tracks.count) 首"
        artist.adjustsFontSizeToFitWidth = true
        artist.minimumScaleFactor = 0.75
        summary.numberOfLines = 0
        summary.font = .systemFont(ofSize:14)
        for part in [cover,title,artist,summary] { header.addSubview(part) }
        page.tableHeaderView = header
        if let actions {
            more.menu = actions
            more.showsMenuAsPrimaryAction = true
            more.setImage(UIImage(systemName: "ellipsis.circle"), for: .normal)
            more.tintColor = .white
            view.addSubview(more)
        }
        poster.accessibilityLabel = "海报详情与分享"
        poster.backgroundColor = UIColor(white: 0.1, alpha: 1)
        poster.layer.shadowOpacity = 0.32
        poster.layer.shadowRadius = 8
        let art = jacket.image ?? NativeCoverLoader.shared.placeholderImage(for: tracks.first?.id ?? "album")
        if let track = tracks.first {
            let studio = StorePrint(track: track, image: art)
            poster.setBackgroundImage(studio.albumPoster(), for: .normal)
        }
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
        for part in [disc,jacket,page,needle,pivot,poster,close] { view.addSubview(part) }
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
        let wide = r.width > r.height
        let s = min(r.width*0.56,r.height*0.5,360)
        let w = min(r.width * (wide ? 0.47 : 0.55), 440)
        let right = max(1,min(r.width * (wide ? 0.42 : 0.38), (r.height-76)*0.7, 380))
        let seam = r.midX + (w-right)/2
        let h = min(r.height-64,r.width*1.04,600)
        let mid = r.midY + 16
        disc.bounds = CGRect(x:0,y:0,width:s,height:s)
        jacket.bounds = disc.bounds
        needle.bounds = CGRect(x:0,y:0,width:4,height:s*0.38)
        needle.center = CGPoint(x:min(r.maxX-12,r.midX+0.77*s),y:mid-s*0.5)
        pivot.bounds = CGRect(x:0,y:0,width:18,height:18)
        pivot.center = needle.center
        page.bounds.size = CGSize(width:w,height:h)
        page.center = CGPoint(x:seam,y:mid)
        spine.frame = CGRect(x:0,y:0,width:9,height:h)
        poster.bounds = CGRect(x:0,y:0,width:right,height:right*4/3)
        poster.center = CGPoint(x:seam+right/2,y:mid)
        if let header = page.tableHeaderView, headerCover.frame.width != min(w-32,196) || headerTitle.frame.width != w-32 {
            let a = min(w-32,196)
            header.frame = CGRect(x:0,y:0,width:w,height:a+116+summary.sizeThatFits(CGSize(width:a,height:.greatestFiniteMagnitude)).height)
            headerCover.frame = CGRect(x:9,y:0,width:w-9,height:a+16)
            headerTitle.frame = CGRect(x:16,y:a+23,width:w-32,height:60)
            headerArtist.frame = CGRect(x:16,y:a+84,width:w-32,height:22)
            summary.frame = CGRect(x:16,y:a+112,width:a,height:header.frame.height-a-116)
            page.tableHeaderView = header
        }
        render(progress)
    }
    private func render(_ fraction: CGFloat) {
        progress = fraction
        let r = view.safeAreaLayoutGuide.layoutFrame
        let s = disc.bounds.width
        let mid = r.midY+16
        jacket.center = CGPoint(x:r.midX+s*(fraction*0.35-0.5),y:mid)
        disc.center = CGPoint(x:r.midX+s*fraction*0.52,y:mid)
        poster.alpha = max(0, fraction*2-1)
        poster.isUserInteractionEnabled = fraction > 0.9
        poster.transform = CGAffineTransform(translationX: (1-fraction)*s*0.4, y: 0)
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
        return abs(v.x) > abs(v.y) || !open
    }
    @objc private func drag(_ pan: UIPanGestureRecognizer) {
        let d = pan.translation(in:view)
        switch pan.state {
        case .began:
            Breadcrumbs.log("v4.sleeve.begin")
            let current = jacket.layer.presentation()?.transform.m11 ?? cos(progress * .pi)
            start = acos(max(-1,min(1,current))) / .pi
            for item in [jacket,page,needle,pivot,disc] {
                for key in item.layer.animationKeys() ?? [] where key != "spin" {
                    item.layer.removeAnimation(forKey:key)
                }
            }
            render(start)
            let velocity = pan.velocity(in:view)
            exiting = velocity.x > abs(velocity.y)
        case .changed:
            if exiting { view.transform = CGAffineTransform(translationX:max(0,d.x),y:0) }
            else { render(min(1,max(0,start+(abs(d.x)>abs(d.y) ? -d.x : d.y)/110))) }
        case .ended:
            Breadcrumbs.log("v4.sleeve.end")
            if exiting && d.x > 65 { dismiss(animated:true) }
            else { settle(progress > 0.5) }
        case .cancelled,.failed: Breadcrumbs.log("v4.sleeve.cancel"); settle(open)
        default: break
        }
    }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { tracks.count }
    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier:"song") ?? UITableViewCell(style:.default,reuseIdentifier:"song")
        cell.backgroundColor = .clear
        cell.textLabel?.font = .systemFont(ofSize:14,weight:.medium)
        cell.textLabel?.adjustsFontSizeToFitWidth = true
        cell.textLabel?.minimumScaleFactor = 0.8
        let seconds = tracks[path.row].duration
        if seconds.isFinite && seconds > 0 && seconds < 86400 {
            let time = UILabel()
            time.font = .monospacedDigitSystemFont(ofSize:11,weight:.regular)
            time.text = String(format:"%d:%02d",Int(seconds)/60,Int(seconds)%60)
            time.sizeToFit()
            cell.accessoryView = time
        } else { cell.accessoryView = nil }
        cell.textLabel?.text = String(format:"%02d   ",path.row+1)+tracks[path.row].title
        cell.imageView?.image = UIImage(systemName:"play.fill")
        cell.tintColor = .darkGray
        return cell
    }
    func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        dismiss(animated:true) { [play] in play(path.row) }
    }
}
#endif
