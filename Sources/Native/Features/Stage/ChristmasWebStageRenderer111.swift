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

    private var webView: WKWebView?
    private var schemeHandler: ChristmasWebSchemeHandler111?
    private weak var edgeShield111: UIView?
    private var context: LyricStageContext?
    private var pageReady111 = false
    private var disposed111 = false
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
    /// 首个 rAF 毫秒数＋到达时刻）。
    private(set) var lastRotack113: (iw: Int, ih: Int, bufW: Int,
        bufH: Int, rafMs: Int, at: CFTimeInterval)?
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
        guard webView == nil else { return }
        let handler = ChristmasWebSchemeHandler111()
        schemeHandler = handler
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(handler, forURLScheme: "app-xmas111")
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let content = WKUserContentController()
        content.add(self, name: "xmas111")
        config.userContentController = content
        let wv = WKWebView(frame: view.bounds, configuration: config)
        wv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        wv.isOpaque = false
        wv.backgroundColor = .black
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        wv.navigationDelegate = self
        view.addSubview(wv)
        webView = wv
        // 左缘 20pt 命中盾：舞台右滑退出是左缘起手（EdgeBack
        // 装在宿主 VC 上）——WKWebView 自身手势可能在边缘抢
        // 触摸，盾为纯 UIView（不带识别器），触摸落盾后宿主
        // 边缘识别器独占，与 17 式网页运行的退出通路同效。
        let shield = UIView(frame: CGRect(x: 0, y: 0, width: 20,
                                          height: view.bounds.height))
        shield.autoresizingMask = [.flexibleHeight]
        shield.backgroundColor = .clear
        view.addSubview(shield)
        edgeShield111 = shield
        if let url = URL(string: "app-xmas111://page/index.html") {
            wv.load(URLRequest(url: url))
        }
        Breadcrumbs.log("p111 xmas web mount")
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
        guard pageReady111, let wv = webView, !disposed111 else { return }
        wv.evaluateJavaScript(js, completionHandler: nil)
    }

    /// 退出序（DS 口径）：JS dispose→停载→摘除→释放。
    private func teardown111() {
        guard !disposed111 else { return }
        disposed111 = true
        if pageReady111 {
            webView?.evaluateJavaScript(
                "window.FoliaXmas && window.FoliaXmas.dispose()",
                completionHandler: nil)
        }
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.configuration.userContentController
            .removeScriptMessageHandler(forName: "xmas111")
        webView?.removeFromSuperview()
        webView = nil
        schemeHandler = nil
        pageReady111 = false
        Breadcrumbs.log("p111 xmas web teardown")
    }
}

extension ChristmasWebStageRenderer111: WKNavigationDelegate {
    func webView(_ webView: WKWebView,
                 didFinish navigation: WKNavigation!) {
        pageReady111 = true
        Breadcrumbs.log("p111 xmas web ready")
        flushTrack111()
        if let position = context?.positionNow() {
            syncJS111(position: position)
        }
    }

    func webView(_ webView: WKWebView,
                 didFail navigation: WKNavigation!,
                 withError error: Error) {
        Breadcrumbs.log("p111 xmas web navfail \(error.localizedDescription)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // WebContent 进程死亡：整页重载（资源全本地、代价低）。
        Breadcrumbs.log("p111 xmas web proc-term reload")
        pageReady111 = false
        if let url = URL(string: "app-xmas111://page/index.html") {
            webView.load(URLRequest(url: url))
        }
    }
}

extension ChristmasWebStageRenderer111: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == "xmas111",
              let body = message.body as? [String: Any] else { return }
        // (113) §二.2：页面 resize 回执——页面侧 resize 处
        // 理完成后 post（iw/ih＝innerWidth/innerHeight、
        // buf＝drawingBuffer 宽高、rafMs＝resize 事件→处
        // 理后首个 rAF 的毫秒数）。宿主落 p113 xmas
        // rotack 并据此判 landed-verify（有界等 ≤400ms、
        // 超时照常揭盖），不再 force 重建代偿。
        if body["type"] as? String == "rotack" {
            let iw = (body["iw"] as? NSNumber)?.intValue ?? -1
            let ih = (body["ih"] as? NSNumber)?.intValue ?? -1
            let bw = (body["bufW"] as? NSNumber)?.intValue ?? -1
            let bh = (body["bufH"] as? NSNumber)?.intValue ?? -1
            let raf = (body["rafMs"] as? NSNumber)?.intValue ?? -1
            lastRotack113 = (iw, ih, bw, bh, raf, CACurrentMediaTime())
            Breadcrumbs.log("p113 xmas rotack"
                + " gen=\(rotationRebuildToken)"
                + " iw=\(iw) ih=\(ih) buf=\(bw)x\(bh)"
                + " rAFms=\(raf)")
            onRotack113?()
            return
        }
        guard body["type"] as? String == "hb" else { return }
        let fps = (body["fps"] as? NSNumber)?.doubleValue ?? -1
        let tris = (body["tris"] as? NSNumber)?.intValue ?? -1
        Breadcrumbs.log("p111 xmas web hb"
            + " fps=\(String(format: "%.1f", fps))"
            + " tris=\(tris)"
            + " footprintMB=\(Breadcrumbs.footprintMB97())")
    }
}
