import UIKit
import WebKit

// 圣诞舞台网页实现（(111)，Miller 18:27 定版口径）
//
// 止损线触发后圣诞改走网页实现：场景渲染用已过审网页版那套
// （GLB 小镇＋粒子树，新管线重建版，与分享页同源构建，本地
// 打包 Resources/ChristmasWeb、零网络依赖——微信内 github.io
// 拉大文件静默失败的实证在案，远程加载不可靠）；但歌词动画
// 必须由 App 播放驱动：当前歌曲＋歌词时间轴（行＋逐字）经
// FoliaXmas 桥喂给网页层，与 App 内其他歌词特效同源（协议
// 快照/锚点/frameTick 同路），切歌、暂停、进度跳转、退出
// 舞台都同步。网页自带内置歌（Last Christmas）在打包期已
// 剔除，页面不自带任何播放逻辑。
// 原生 Metal 实现（ChristmasTreeStageRenderer/
// XmasMetalEngine103）代码保留、注册表不再实例化（入口下线）。
//
// 容器纪律（DS 111 评审采纳）：专用 WKWebView＋独立配置，
// 不复用 WebEffectBridge 单例（17 式网页运行与圣诞互不干扰）；
// 资源经 WKURLSchemeHandler 以 app-xmas111 scheme 全量本地
// 服务；退出按 JS dispose→停载→摘除→释放序 teardown。
// 待嵌构建版本：源 index.html md5 ec3e9094836ff4c1cad9ae3444793a4e
// （showcase-pages-push/christmas，与 EdgeOne/GitHub Pages 同
// 源）；(111) App 副本 md5 368647f4dd582a8f971793d86f6dae6b（剔内置
// 歌＋注入桥后）。(112) 副本 md5 4ee1f89da7eadfc548ff5907b6a2221f
// （package-xmas-web-112.py：另加 #bar 隐藏＋长句多行采样，
// 分享源页面一字未动）。(113) 副本 md5 405aa0d0b895bec71cb757d7d76d29cc
// （package-xmas-web-113.py：源换圣诞网页优化十项后的
// showcase 构建 md5 278632d553de2c8836d5e6dfdbee11f5，另注入
// (113) 旋转回执 rotack 监听，见 §二.2）。最终锁定以 Miller 对独立网页版的测试结论
// 为准（report-111 单列）。
//
// (117) 常驻化：(116) 真机实证每次切入 christmas 都新建
// WKWebView 冷启、约 6.9s 才出第一帧实景（hb tris=-1 期），
// 且无跨次复用。改由 ChristmasWebResident117 在 App 生命周期
// 内单例保活 WebView：渲染方 mount 时认领、unmount 只驻车
// （摘视图＋末次暂停 sync），场景已加载状态（2.45M 三角形
// 资产）不销毁；预热在进墙空闲（当前样式＝christmas）与下
// 一首预备（记忆/导演样式＝christmas）两点位提前触发。内存
// 红线守护：驻车态收到内存警告即真销毁，在屏使用中不动。

/// 本地资源服务：app-xmas111://page/<相对路径> → Bundle 的
/// ChristmasWeb 文件夹。路径穿越直接拒。
private final class ChristmasWebSchemeHandler111: NSObject,
    WKURLSchemeHandler {
    func webView(_ webView: WKWebView,
                 start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(
                NSError(domain: "xmas111", code: 400))
            return
        }
        let rel = url.pathComponents.dropFirst().joined(separator: "/")
        guard !rel.contains(".."), !rel.isEmpty,
              let root = Bundle.main.url(forResource: "ChristmasWeb",
                                         withExtension: nil) else {
            urlSchemeTask.didFailWithError(
                NSError(domain: "xmas111", code: 404))
            return
        }
        let fileURL = root.appendingPathComponent(rel)
        guard let data = try? Data(contentsOf: fileURL) else {
            urlSchemeTask.didFailWithError(
                NSError(domain: "xmas111", code: 404))
            return
        }
        let mime: String
        switch fileURL.pathExtension.lowercased() {
        case "html": mime = "text/html"
        case "js": mime = "text/javascript"
        case "json": mime = "application/json"
        case "glb": mime = "model/gltf-binary"
        case "jpg", "jpeg": mime = "image/jpeg"
        case "png": mime = "image/png"
        default: mime = "application/octet-stream"
        }
        let resp = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": mime,
                           "Content-Length": "\(data.count)",
                           "Cache-Control": "no-cache"])!
        urlSchemeTask.didReceive(resp)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView,
                 stop urlSchemeTask: WKURLSchemeTask) {}
}

/// (117) 圣诞 WebView 常驻单元：单例持有 WKWebView 与页面
/// 状态，页面的导航/消息事件（hb 心跳、rotack 回执、进程
/// 死亡重载）由本单元常驻接收，再转发给当前认领的渲染方——
/// 预热期/驻车期无人认领时只更新自身状态（ready、最近一帧
/// hb），不丢事件。渲染方仍由注册表工厂逐次新建，本单元只
/// 保活昂贵的那一层（WebContent 进程＋已加载场景）。
private final class ChristmasWebResident117: NSObject {
    static let shared = ChristmasWebResident117()

    private(set) var webView: WKWebView?
    private var schemeHandler: ChristmasWebSchemeHandler111?
    private(set) var pageReady = false
    private weak var activeRenderer: ChristmasWebStageRenderer111?

    /// 最近一记页面 rotack（语义同 (113)，存本单元供渲染方
    /// 透传读取——回执在驻车/换装间隙到达也不丢）。
    var lastRotack113: (iw: Int, ih: Int, bufW: Int,
        bufH: Int, rafMs: Int, at: CFTimeInterval)?

    // 首帧探针（(117)）：arm 起点＝认领时刻（用户感知的切入
    // 时刻）；页面在认领前已出实景（预热/驻车命中）则认领
    // 当场以 ms=0 ready=1 结算。
    private var firstFrameArmAt117: CFTimeInterval = 0
    private var firstFrameArmed117 = false
    private var firstFrameReuse117 = false
    private var lastHBTris117 = -1
    private var lastHBAt117: CFTimeInterval = 0
    private var parkedAt117: CFTimeInterval = 0
    private var createCount117 = 0

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(memoryWarning117),
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil)
    }

    /// 场景是否已暖：最近 5s 内有 tris>0 的 hb（驻车期页面
    /// 被系统挂起、hb 停发时按未暖处理，认领后重新 arm）。
    private var sceneWarm117: Bool {
        lastHBTris117 > 0
            && CACurrentMediaTime() - lastHBAt117 <= 5
    }

    private func createWebView117() -> WKWebView {
        let handler = ChristmasWebSchemeHandler111()
        schemeHandler = handler
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(handler, forURLScheme: "app-xmas111")
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let content = WKUserContentController()
        content.add(self, name: "xmas111")
        config.userContentController = content
        let wv = WKWebView(frame: UIScreen.main.bounds,
                           configuration: config)
        wv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        wv.isOpaque = false
        wv.backgroundColor = .black
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        wv.navigationDelegate = self
        webView = wv
        createCount117 += 1
        if let url = URL(string: "app-xmas111://page/index.html") {
            wv.load(URLRequest(url: url))
        }
        Breadcrumbs.log("p117 xmas web create n=\(createCount117)")
        return wv
    }

    /// 预热：无 WebView 才建（已建/已认领恒为空操作）。
    func prewarm117() {
        guard webView == nil else {
            Breadcrumbs.log("p117 xmas prewarm skip reason=exists")
            return
        }
        _ = createWebView117()
        Breadcrumbs.log("p117 xmas prewarm begin")
    }

    /// 认领：渲染方 mount 时调用。返回应挂进渲染方视图的
    /// WebView；reused＝本次认领前 WebView 已存在（预热或驻
    /// 车命中），ready＝页面已加载完成。
    func attach117(to renderer: ChristmasWebStageRenderer111)
        -> (wv: WKWebView, reused: Bool, ready: Bool) {
        let reused = webView != nil
        let wv = webView ?? createWebView117()
        let stolen = activeRenderer != nil && activeRenderer !== renderer
        activeRenderer = renderer
        let parkMs = parkedAt117 > 0
            ? Int((CACurrentMediaTime() - parkedAt117) * 1000) : -1
        parkedAt117 = 0
        Breadcrumbs.log("p117 xmas attach reused=\(reused ? 1 : 0)"
            + " ready=\(pageReady ? 1 : 0)"
            + " stolen=\(stolen ? 1 : 0) parkMs=\(parkMs)"
            + " footprintMB=\(Breadcrumbs.footprintMB97())")
        if sceneWarm117 {
            Breadcrumbs.log("p117 xmas firstframe ms=0"
                + " reused=\(reused ? 1 : 0) ready=1")
            firstFrameArmed117 = false
        } else {
            firstFrameArmAt117 = CACurrentMediaTime()
            firstFrameArmed117 = true
            firstFrameReuse117 = reused
        }
        return (wv, reused, pageReady)
    }

    /// 驻车：渲染方 unmount 时调用。只解除认领，WebView 与
    /// 已加载场景原样保活；非当前认领方的迟到 detach 忽略
    /// （交叉淡入旧层收尾不得误拆新一轮认领）。
    func detach117(from renderer: ChristmasWebStageRenderer111) {
        guard activeRenderer === renderer else { return }
        activeRenderer = nil
        parkedAt117 = CACurrentMediaTime()
        Breadcrumbs.log("p117 xmas park"
            + " footprintMB=\(Breadcrumbs.footprintMB97())")
    }

    /// 桥下发：仅当前认领方且页面就绪时执行（驻车期渲染方
    /// 的迟到 sync 天然被挡）。
    func evaluate117(_ js: String,
                     from renderer: ChristmasWebStageRenderer111) {
        guard activeRenderer === renderer, pageReady,
              let wv = webView else { return }
        wv.evaluateJavaScript(js, completionHandler: nil)
    }

    /// 内存红线守护：驻车态收到内存警告才真销毁（冷启代价
    /// 只在系统压力下重付）；在屏使用中不动，舞台侧另有
    /// 450MB 换装门控收口。
    @objc private func memoryWarning117() {
        guard let wv = webView else { return }
        guard activeRenderer == nil else {
            Breadcrumbs.log("p117 xmas web memwarn keep=attached")
            return
        }
        wv.stopLoading()
        wv.navigationDelegate = nil
        wv.configuration.userContentController
            .removeScriptMessageHandler(forName: "xmas111")
        wv.removeFromSuperview()
        webView = nil
        schemeHandler = nil
        pageReady = false
        lastHBTris117 = -1
        firstFrameArmed117 = false
        Breadcrumbs.log("p117 xmas web release reason=memwarn")
    }
}

extension ChristmasWebResident117: WKNavigationDelegate {
    func webView(_ webView: WKWebView,
                 didFinish navigation: WKNavigation!) {
        pageReady = true
        Breadcrumbs.log("p111 xmas web ready")
        activeRenderer?.xmasPageReady117()
    }

    func webView(_ webView: WKWebView,
                 didFail navigation: WKNavigation!,
                 withError error: Error) {
        Breadcrumbs.log("p111 xmas web navfail \(error.localizedDescription)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // WebContent 进程死亡：整页重载（资源全本地、代价低）。
        Breadcrumbs.log("p111 xmas web proc-term reload")
        pageReady = false
        lastHBTris117 = -1
        if activeRenderer != nil {
            firstFrameArmAt117 = CACurrentMediaTime()
            firstFrameArmed117 = true
            firstFrameReuse117 = true
        }
        if let url = URL(string: "app-xmas111://page/index.html") {
            webView.load(URLRequest(url: url))
        }
    }
}

extension ChristmasWebResident117: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == "xmas111",
              let body = message.body as? [String: Any] else { return }
        // (113) §二.2：页面 resize 回执（语义不变，接收方改
        // 常驻单元）：宿主 landed 有界等待据此判 verify。
        if body["type"] as? String == "rotack" {
            let iw = (body["iw"] as? NSNumber)?.intValue ?? -1
            let ih = (body["ih"] as? NSNumber)?.intValue ?? -1
            let bw = (body["bufW"] as? NSNumber)?.intValue ?? -1
            let bh = (body["bufH"] as? NSNumber)?.intValue ?? -1
            let raf = (body["rafMs"] as? NSNumber)?.intValue ?? -1
            lastRotack113 = (iw, ih, bw, bh, raf, CACurrentMediaTime())
            Breadcrumbs.log("p113 xmas rotack"
                + " gen=\(activeRenderer?.rotationRebuildToken ?? -1)"
                + " iw=\(iw) ih=\(ih) buf=\(bw)x\(bh)"
                + " rAFms=\(raf)")
            activeRenderer?.onRotack113?()
            return
        }
        guard body["type"] as? String == "hb" else { return }
        let fps = (body["fps"] as? NSNumber)?.doubleValue ?? -1
        let tris = (body["tris"] as? NSNumber)?.intValue ?? -1
        lastHBTris117 = tris
        lastHBAt117 = CACurrentMediaTime()
        Breadcrumbs.log("p111 xmas web hb"
            + " fps=\(String(format: "%.1f", fps))"
            + " tris=\(tris)"
            + " footprintMB=\(Breadcrumbs.footprintMB97())")
        // (117) 横屏 fps 判读补件：hb 逐条带方向/WebView 帧/
        // 屏幕 scale——(116) 实证横竖屏 tris 与 buffer 像素量
        // 相同而 fps 成档腰斩，下一轮据本行分清页面渲染
        // regime 与原生合成侧责任，原生本轮不凭猜改。
        let b = webView?.bounds ?? .zero
        Breadcrumbs.log("p117 xmas hb"
            + " orient=\(b.width > b.height ? "land" : "port")"
            + " bounds=\(Int(b.width))x\(Int(b.height))"
            + " scale=\(Int(UIScreen.main.scale))"
            + " fps=\(String(format: "%.1f", fps))"
            + " tris=\(tris)")
        // 首帧结算：arm 后首个 tris>0 的 hb 即第一帧实景。
        if firstFrameArmed117, tris > 0 {
            firstFrameArmed117 = false
            let ms = Int((CACurrentMediaTime() - firstFrameArmAt117) * 1000)
            Breadcrumbs.log("p117 xmas firstframe ms=\(ms)"
                + " reused=\(firstFrameReuse117 ? 1 : 0) ready=0")
        }
    }
}

final class ChristmasWebStageRenderer111: NSObject, LyricStageRenderer {
    let view: UIView = {
        let v = UIView()
        v.backgroundColor = .black
        v.clipsToBounds = true
        return v
    }()
    var capabilities: LyricStageCapabilities {
        LyricStageCapabilities(supportsWordSync: true,
                               requiresSpectrum: false,
                               supportsLineSeek: true)
    }

    /// (117) WebView 本体归常驻单元持有，本类只弱引用作
    /// 视图层级操作（挂入/摘出本渲染方视图）。
    private weak var webView: WKWebView?
    private weak var edgeShield111: UIView?
    private var context: LyricStageContext?
    /// 页面就绪状态归常驻单元（预热期即可能就绪），透传读。
    private var pageReady111: Bool {
        ChristmasWebResident117.shared.pageReady
    }
    /// 已下发桥的曲目签名（trackId＋行数＋首行起始），切歌/
    /// 歌词到货才重发 setTrack，同曲 sync 走轻量通路。
    private var sentTrackKey111: String?
    private var pendingTrackJSON111: String?
    private var lastSyncWall111: CFTimeInterval = 0
    private var playing111 = false
    private(set) var rotationRebuildToken = 0

    // MARK: (113) 旋转回执（rotack）

    /// (113) §二.1：WebView 类渲染器无原生纹理面——verify
    /// 免 texEq，改判 frameEq＋页面 rotack 回执。
    var rotationProofNeedsTexture: Bool { false }

    /// 最近一记页面 rotack（页面 resize 处理完成后回 post：
    /// innerWidth/innerHeight/drawingBuffer 宽高/resize 后
    /// 首个 rAF 毫秒数＋到达时刻）。(117) 存储移常驻单元
    /// （回执接收方），本处透传读，口径不变。
    var lastRotack113: (iw: Int, ih: Int, bufW: Int,
        bufH: Int, rafMs: Int, at: CFTimeInterval)? {
        ChristmasWebResident117.shared.lastRotack113
    }
    /// rotack 到达回调（宿主在 landed 有界等待时挂）。
    var onRotack113: (() -> Void)?

    /// 回执是否对位目标尺寸（点尺寸，±1）且新鲜（2s 内）。
    func rotackMatches113(target: CGSize) -> Bool {
        guard let r = lastRotack113,
              CACurrentMediaTime() - r.at <= 2 else { return false }
        return abs(r.iw - Int(target.width.rounded())) <= 1
            && abs(r.ih - Int(target.height.rounded())) <= 1
    }

    // MARK: 生命周期

    func mount(context: LyricStageContext) {
        self.context = context
        // (117) 认领常驻 WebView：首次为冷建（创建在常驻单
        // 元内），其后为预热/驻车命中、视图直接过户到本渲
        // 染方视图下，页面与场景不重载。
        let attach = ChristmasWebResident117.shared.attach117(to: self)
        let wv = attach.wv
        webView = wv
        if wv.superview !== view {
            wv.removeFromSuperview()
            if view.bounds.width > 0, view.bounds.height > 0 {
                wv.frame = view.bounds
            }
            wv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(wv)
        }
        // 左缘 20pt 命中盾：舞台右滑退出是左缘起手（EdgeBack
        // 装在宿主 VC 上）——WKWebView 自身手势可能在边缘抢
        // 触摸，盾为纯 UIView（不带识别器），触摸落盾后宿主
        // 边缘识别器独占，与 17 式网页运行的退出通路同效。
        if let shield = edgeShield111, shield.superview === view {
            view.bringSubviewToFront(shield)
        } else {
            let shield = UIView(frame: CGRect(x: 0, y: 0, width: 20,
                                              height: view.bounds.height))
            shield.autoresizingMask = [.flexibleHeight]
            shield.backgroundColor = .clear
            view.addSubview(shield)
            edgeShield111 = shield
        }
        Breadcrumbs.log("p111 xmas web mount")
    }

    /// (117) 常驻单元页面加载完成回调（原 WKNavigationDelegate
    /// didFinish 本体）：补发挂起的曲目与一次 sync。
    func xmasPageReady117() {
        flushTrack111()
        if let position = context?.positionNow() {
            syncJS111(position: position)
        }
    }

    /// (117) 预热入口（下一首预备线调用，无条件版）：把圣诞
    /// WebView 的创建＋页面加载提前到切入之前付清。
    static func prewarm117() {
        ChristmasWebResident117.shared.prewarm117()
    }

    private static var prewarmScheduled117 = false

    /// (117) 预热入口（进墙空闲版）：本进程首次进墙且当前
    /// 样式为 christmas 时，3s 后预热（触发点在墙 appear；
    /// 样式已变则作罢）。只为「以 christmas 开台」这一实证
    /// 路径付常驻内存，其余路径由下一首预备线按逐歌样式
    /// 触发，不无条件预载。
    static func prewarm117IfCurrentStyle() {
        guard !prewarmScheduled117 else { return }
        guard StageStyleStore.currentStyleId == "christmas" else { return }
        prewarmScheduled117 = true
        Breadcrumbs.log("p117 xmas prewarm sched src=wall")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            guard StageStyleStore.currentStyleId == "christmas" else {
                Breadcrumbs.log("p117 xmas prewarm skip reason=style-changed")
                return
            }
            ChristmasWebResident117.shared.prewarm117()
        }
    }

    func applySnapshot(_ snapshot: LyricStageSnapshot) {
        playing111 = snapshot.anchor.rate > 0
        guard let track = snapshot.track else {
            if sentTrackKey111 != nil {
                sentTrackKey111 = nil
                pendingTrackJSON111 = nil
                evalJS111("window.FoliaXmas && window.FoliaXmas.setTrack(null)")
            }
            return
        }
        let key = "\(track.id)|\(snapshot.lines.count)"
            + "|\(snapshot.lines.first?.start ?? -1)"
        guard key != sentTrackKey111 else { return }
        sentTrackKey111 = key
        let lines: [[String: Any]] = snapshot.lines.map { line in
            var d: [String: Any] = ["start": line.start,
                                    "end": line.end,
                                    "text": line.text]
            if let words = line.words {
                d["words"] = words.map {
                    ["start": $0.start, "end": $0.end, "text": $0.text]
                }
            }
            return d
        }
        let payload: [String: Any] = ["lines": lines,
                                      "duration": track.duration]
        if let data = try? JSONSerialization.data(withJSONObject: payload),
           let json = String(data: data, encoding: .utf8) {
            pendingTrackJSON111 = json
            flushTrack111()
        }
        Breadcrumbs.log("p111 xmas web settrack id=\(track.id)"
            + " lines=\(snapshot.lines.count)")
    }

    func setLifecycle(_ state: LyricStageLifecycleState, active: Bool) {
        switch state {
        case .playing: playing111 = true
        case .paused, .mounted: playing111 = false
        case .destroyed: playing111 = false
        case .created: break
        }
        if state == .destroyed { teardown111() }
    }

    func frameTick(position: TimeInterval) {
        // 约 10Hz sync 校正（DS 口径）：JS 本地插值推进，
        // 宿主只纠偏（>80ms 才跳正，桥内判）。
        let now = CACurrentMediaTime()
        guard now - lastSyncWall111 >= 0.1 else { return }
        lastSyncWall111 = now
        syncJS111(position: position)
    }

    func unmount() {
        teardown111()
        context = nil
    }

    /// 旋转：网页层随容器帧变（autoresizing）＋页面自身
    /// resize 监听重排画布；此处补发一次 sync 让歌词锚点
    /// 按新 aspect 重选，并递增 token 供宿主落痕验真。
    /// (112) 旋转定源分工：圣诞 WebView 与原生特效分开——
    /// 本路的卡顿嫌疑在 WebGL 画布 resize（drawing buffer
    /// 重分配＋composer 同步 setSize）。(111) 的合成
    /// dispatchEvent('resize') 与 WKWebView 帧变自带的真
    /// resize 同帧双发、等于一次旋转里重分配两遍——摘除
    /// 合成发，只靠真 resize 单发；重排耗时由 hb 的 fps
    /// 行在旋转窗内回读（p112 xmas rot 记 token/目标尺寸
    /// 与 hb 对位）。
    func rebuildForRotation(bounds: CGRect, scale: CGFloat) {
        rotationRebuildToken += 1
        if let position = context?.positionNow() {
            syncJS111(position: position)
        }
        Breadcrumbs.log("p111 xmas web rot token=\(rotationRebuildToken)"
            + " to=\(Int(bounds.width))x\(Int(bounds.height))")
        Breadcrumbs.log("p112 xmas rot token=\(rotationRebuildToken)"
            + " to=\(Int(bounds.width))x\(Int(bounds.height))"
            + " synth=0")
    }

    // MARK: 桥

    private func flushTrack111() {
        guard pageReady111, let json = pendingTrackJSON111 else { return }
        pendingTrackJSON111 = nil
        evalJS111("window.FoliaXmas && window.FoliaXmas.setTrack(\(json))")
        if let position = context?.positionNow() {
            syncJS111(position: position)
        }
    }

    private func syncJS111(position: TimeInterval) {
        evalJS111("window.FoliaXmas && window.FoliaXmas.sync("
            + "\(String(format: "%.3f", position)), \(playing111))")
    }

    private func evalJS111(_ js: String) {
        // (117) 下发经由常驻单元：仅当前认领方且页面就绪
        // 时执行（认领校验在单元内）。
        ChristmasWebResident117.shared.evaluate117(js, from: self)
    }

    /// (117) 驻车序（替代 (111) 的销毁序）：先经桥发一记
    /// 暂停 sync 让页面停在暂停态，再摘 WebView、交常驻单
    /// 元保活。JS dispose/停载/释放不再于每次离场发生——
    /// 只在常驻单元真销毁时（驻车态内存警告）执行。
    /// 本方法仍是 setLifecycle(.destroyed) 与 unmount 的共
    /// 同出口，宿主契约不变（crumb 名沿用 teardown）。
    private func teardown111() {
        if pageReady111 {
            playing111 = false
            if let position = context?.positionNow() {
                syncJS111(position: position)
            }
        }
        webView?.removeFromSuperview()
        webView = nil
        ChristmasWebResident117.shared.detach117(from: self)
        Breadcrumbs.log("p111 xmas web teardown")
    }
}
