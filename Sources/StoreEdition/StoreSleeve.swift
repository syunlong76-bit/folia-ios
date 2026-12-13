#if STORE_EDITION
import UIKit

final class StoreSleeve: UIViewController, UITableViewDataSource, UITableViewDelegate, UIGestureRecognizerDelegate {
    private let jacket = UIImageView()
    private let disc: VinylDiscView
    private let page = UITableView()
    private let needle = UIView()
    private let pivot = UIView()
    private let headerCover = UIImageView()
    private let headerTitle = UILabel()
    private let headerArtist = UILabel()
    private let close = UIButton(type: .system)
    private let tracks: [FoliaTrack]
    private let play: (Int) -> Void
    private var open = false
    private var progress: CGFloat = 0
    private var start: CGFloat = 0
    private var exiting = false

    init(image: UIImage?, tracks: [FoliaTrack], play: @escaping (Int) -> Void) {
        self.tracks = tracks
        self.play = play
        disc = VinylDiscView(coverImage: image)
        super.init(nibName:nil,bundle:nil)
        jacket.image = image
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.86)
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
        for part in [cover,title,artist] { header.addSubview(part) }
        page.tableHeaderView = header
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
        for part in [disc,jacket,page,needle,pivot,close] { view.addSubview(part) }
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
        let r = view.safeAreaLayoutGuide.layoutFrame
        close.frame = CGRect(x:r.maxX-48,y:r.minY,width:44,height:44)
        let wide = r.width > r.height
        let s = min(r.width*0.56,r.height*0.5,360)
        let w = wide ? min(r.width*0.54,r.height*1.11) : min(r.width*0.73,r.height*0.78,520)
        let h = min(r.height-64,r.width*1.04,600)
        let mid = r.midY + 16
        disc.bounds = CGRect(x:0,y:0,width:s,height:s)
        jacket.bounds = disc.bounds
        needle.bounds = CGRect(x:0,y:0,width:4,height:s*0.38)
        needle.center = CGPoint(x:min(r.maxX-12,r.midX+0.77*s),y:mid-s*0.5)
        pivot.bounds = CGRect(x:0,y:0,width:18,height:18)
        pivot.center = needle.center
        page.bounds.size = CGSize(width:w,height:h)
        page.center = CGPoint(x:r.midX+w*(wide ? 0.22 : 0.37),y:mid)
        if let header = page.tableHeaderView, headerCover.frame.width != min(w-32,196) || headerTitle.frame.width != w-32 {
            let a = min(w-32,196)
            header.frame = CGRect(x:0,y:0,width:w,height:a+116)
            headerCover.frame = CGRect(x:16,y:16,width:a,height:a)
            headerTitle.frame = CGRect(x:16,y:a+23,width:w-32,height:60)
            headerArtist.frame = CGRect(x:16,y:a+84,width:w-32,height:22)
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
        UISelectionFeedbackGenerator().selectionChanged()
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
