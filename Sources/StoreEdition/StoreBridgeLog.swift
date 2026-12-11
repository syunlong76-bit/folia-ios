#if STORE_EDITION
import UIKit

/// 商店版桥日志（v1.7，Miller 2026-12-11 19:03「像 Virelai
/// 做个桥日志出来」）。
///
/// 形态与内测版同源：落盘仓就是既有 FoliaBridgeLogStore
/// （沙盒 folia-logs 双文件 2MB 轮换、脱敏剥 URL 查询串与
/// token 类键值、ioQueue 异步节流写盘不卡主线程、上一会话
/// 尾巴转存），面包屑走既有 Breadcrumbs 通道（带 availMB/
/// footprintMB 水位）。商店版此前只有埋点没有查看入口，
/// 本文件补齐：分类过滤查看、复制全部、分享导出文本文件、
/// 清空。封面诊断行保留在设置「资料库」组，与日志互证。
///
/// 分类按面包屑前缀归组（命名习惯与既有埋点一致）：
/// 启动 store.boot/app.build、授权 am.auth/am.subscription、
/// 资料库 am.library/am.artwork、封面 am.cover2/store.cover、
/// 播放 am.play/am.bridge、歌词 lrclib、特效 style./fx、
/// 播放台 store.deck、页面 store.page/store.playlist16/
/// store.funccard。隐私：只记状态与计数，歌名可记（自用
/// 诊断），不记账号与个人信息；URL 经仓内脱敏只留裸址。
enum StoreLog {

    /// 页面进出（歌单页/设置/桥日志页等商店版页面）。
    static func page(_ name: String, _ phase: String) {
        Breadcrumbs.log("store.page \(phase) name=\(name)")
    }

    // 封面缓存命中计数：墙面高频，只在 1 与每满 100 时落
    // 一行汇总，不逐次刷屏吃轮换窗口。
    private static var coverHitCount = 0
    private static let coverHitLock = NSLock()
    static func coverCacheHit() {
        coverHitLock.lock()
        coverHitCount += 1
        let n = coverHitCount
        coverHitLock.unlock()
        if n == 1 || n % 100 == 0 {
            Breadcrumbs.log("store.cover cache-hit n=\(n)")
        }
    }

    // 下载请求真发出自证：前 5 次落 fetch-start，日志里有
    // start 无 ok/fail＝请求发出后挂住；连 start 都没有＝
    // 请求根本没发（查 cell 配置/调度）。
    private static var coverFetchCount = 0
    static func coverFetchStart(host: String) {
        coverHitLock.lock()
        coverFetchCount += 1
        let n = coverFetchCount
        coverHitLock.unlock()
        if n <= 5 {
            Breadcrumbs.log("store.cover fetch-start n=\(n) host=\(host)")
        }
    }
}

/// 桥日志查看器：尾巴＋最近 2000 行滚动查看，顶部分类
/// 过滤，底部复制全部/分享导出/清空。导出为全量文本文件
/// （双轮换文件全部行＋封面诊断摘要头），Miller 可直接
/// 发回判读，不用导日志工具。
final class StoreBridgeLogViewController: UIViewController {

    private struct Category {
        let name: String
        let prefixes: [String]
    }
    private static let categories: [Category] = [
        Category(name: "全部", prefixes: []),
        Category(name: "启动", prefixes: ["store.boot", "app.build",
                                          "p96 session", "prevtail"]),
        Category(name: "授权", prefixes: ["am.auth", "am.subscription",
                                          "am.cover2 mp-auth"]),
        Category(name: "资料库", prefixes: ["am.library", "am.artwork"]),
        Category(name: "封面", prefixes: ["am.cover2", "store.cover"]),
        Category(name: "播放", prefixes: ["am.play", "am.bridge"]),
        Category(name: "歌词", prefixes: ["lrclib"]),
        Category(name: "特效", prefixes: ["style.", "fx ", "p94 fx",
                                          "store.fx"]),
        Category(name: "播放台", prefixes: ["store.deck"]),
        Category(name: "页面", prefixes: ["store.page", "store.playlist16",
                                          "store.funccard"]),
    ]

    private let textView = UITextView()
    private let countLabel = UILabel()
    private var chipButtons: [UIButton] = []
    private var selectedCategory = 0
    private var allLines: [String] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = UIColor(white: 0.05, alpha: 1)
        EdgeBack101.install(on: self, page: "store-bridgelog") { [weak self] in
            self?.dismiss(animated: true)
        }
        StoreLog.page("bridgelog", "enter")

        let title = UILabel()
        title.text = "桥日志"
        title.font = .systemFont(ofSize: 24, weight: .bold)
        title.textColor = .white
        title.translatesAutoresizingMaskIntoConstraints = false
        countLabel.font = .systemFont(ofSize: 12)
        countLabel.textColor = UIColor.white.withAlphaComponent(0.5)
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)),
            for: .normal)
        close.tintColor = UIColor.white.withAlphaComponent(0.5)
        close.translatesAutoresizingMaskIntoConstraints = false
        close.addTarget(self, action: #selector(closeTapped),
                        for: .touchUpInside)

        // 分类过滤条（横滑 chips，44pt 热区）
        let chipScroll = UIScrollView()
        chipScroll.showsHorizontalScrollIndicator = false
        chipScroll.translatesAutoresizingMaskIntoConstraints = false
        let chipStack = UIStackView()
        chipStack.axis = .horizontal
        chipStack.spacing = 8
        chipStack.translatesAutoresizingMaskIntoConstraints = false
        chipScroll.addSubview(chipStack)
        for (i, cat) in Self.categories.enumerated() {
            let b = UIButton(type: .system)
            b.setTitle(cat.name, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
            b.layer.cornerRadius = 17
            b.contentEdgeInsets = UIEdgeInsets(top: 8, left: 14,
                                               bottom: 8, right: 14)
            b.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
                .isActive = true
            b.tag = i
            b.addTarget(self, action: #selector(chipTapped(_:)),
                        for: .touchUpInside)
            chipButtons.append(b)
            chipStack.addArrangedSubview(b)
        }

        textView.isEditable = false
        textView.isSelectable = true
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.textColor = UIColor.white.withAlphaComponent(0.88)
        textView.backgroundColor = UIColor.white.withAlphaComponent(0.05)
        textView.layer.cornerRadius = 14
        textView.textContainerInset = UIEdgeInsets(top: 10, left: 10,
                                                   bottom: 10, right: 10)
        textView.translatesAutoresizingMaskIntoConstraints = false

        // 底部三键：复制全部 / 分享导出 / 清空
        let bar = UIStackView()
        bar.axis = .horizontal
        bar.spacing = 10
        bar.distribution = .fillEqually
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.addArrangedSubview(actionButton("复制全部", "doc.on.doc",
                                            #selector(copyTapped)))
        bar.addArrangedSubview(actionButton("分享导出", "square.and.arrow.up",
                                            #selector(shareTapped)))
        let clearBtn = actionButton("清空", "trash", #selector(clearTapped))
        clearBtn.setTitleColor(.systemRed, for: .normal)
        clearBtn.tintColor = .systemRed
        bar.addArrangedSubview(clearBtn)

        view.addSubview(title)
        view.addSubview(countLabel)
        view.addSubview(close)
        view.addSubview(chipScroll)
        view.addSubview(textView)
        view.addSubview(bar)
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: view.leadingAnchor,
                                           constant: 20),
            title.topAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 14),
            countLabel.leadingAnchor.constraint(equalTo: title.trailingAnchor,
                                                constant: 10),
            countLabel.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            close.trailingAnchor.constraint(equalTo: view.trailingAnchor,
                                            constant: -16),
            close.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            close.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
            close.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            chipScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            chipScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            chipScroll.topAnchor.constraint(equalTo: title.bottomAnchor,
                                            constant: 10),
            chipScroll.heightAnchor.constraint(equalToConstant: 44),
            chipStack.leadingAnchor.constraint(
                equalTo: chipScroll.contentLayoutGuide.leadingAnchor,
                constant: 16),
            chipStack.trailingAnchor.constraint(
                equalTo: chipScroll.contentLayoutGuide.trailingAnchor,
                constant: -16),
            chipStack.topAnchor.constraint(
                equalTo: chipScroll.contentLayoutGuide.topAnchor),
            chipStack.bottomAnchor.constraint(
                equalTo: chipScroll.contentLayoutGuide.bottomAnchor),
            chipStack.heightAnchor.constraint(
                equalTo: chipScroll.frameLayoutGuide.heightAnchor),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor,
                                              constant: 16),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor,
                                               constant: -16),
            textView.topAnchor.constraint(equalTo: chipScroll.bottomAnchor,
                                          constant: 10),
            textView.bottomAnchor.constraint(equalTo: bar.topAnchor,
                                             constant: -12),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor,
                                         constant: 16),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor,
                                          constant: -16),
            bar.bottomAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10),
            bar.heightAnchor.constraint(equalToConstant: 48),
        ])
        reload()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isBeingDismissed {
            StoreLog.page("bridgelog", "exit")
        }
    }

    private func actionButton(_ title: String, _ icon: String,
                              _ action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.setImage(UIImage(systemName: icon), for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        b.tintColor = .white
        b.setTitleColor(.white, for: .normal)
        b.backgroundColor = UIColor.white.withAlphaComponent(0.1)
        b.layer.cornerRadius = 14
        b.imageEdgeInsets = UIEdgeInsets(top: 0, left: -4, bottom: 0, right: 4)
        b.addTarget(self, action: action, for: .touchUpInside)
        return b
    }

    /// 读盘：先 flush 等异步写入排空，上一会话尾巴置顶，
    /// 最近 2000 行在后（与内测查看器同口径）。
    private func reload() {
        FoliaBridgeLogStore.shared.flush()
        var lines: [String] = []
        let tail = FoliaBridgeLogStore.shared.prevTailText()
        if !tail.isEmpty {
            lines.append("—— 上一会话尾巴 ——")
            lines += tail.split(separator: "\n").map(String.init)
            lines.append("—— 本会话与近期 ——")
        }
        let recent = FoliaBridgeLogStore.shared.recentLogText(maxLines: 2000)
        if !recent.isEmpty {
            lines += recent.split(separator: "\n").map(String.init)
        }
        allLines = lines
        applyFilter()
    }

    private func applyFilter() {
        for (i, b) in chipButtons.enumerated() {
            let on = i == selectedCategory
            b.backgroundColor = on ? .systemPurple
                : UIColor.white.withAlphaComponent(0.1)
            b.setTitleColor(on ? .white
                : UIColor.white.withAlphaComponent(0.75), for: .normal)
        }
        let prefixes = Self.categories[selectedCategory].prefixes
        let shown = prefixes.isEmpty ? allLines : allLines.filter { line in
            prefixes.contains { line.contains($0) }
        }
        textView.text = shown.isEmpty ? "（暂无日志）"
            : shown.joined(separator: "\n")
        countLabel.text = "\(shown.count) 行"
        // 打开即滚到底部看最新
        let bottom = NSRange(location: max(textView.text.count - 1, 0),
                             length: 1)
        textView.scrollRangeToVisible(bottom)
    }

    /// 导出全文：版本头＋封面诊断摘要＋双轮换文件全部行。
    private func exportText() -> String {
        FoliaBridgeLogStore.shared.flush()
        let info = Bundle.main.infoDictionary
        let ver = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let stamp = ISO8601DateFormatter().string(from: Date())
        var head = "Virelai 商店版桥日志导出\n"
        head += "版本 \(ver) (\(build)) · 导出 \(stamp)\n"
        head += "封面诊断：\(StoreCoverDiag.summary)\n"
        head += "——\n"
        let tail = FoliaBridgeLogStore.shared.prevTailText()
        let full = FoliaBridgeLogStore.shared.recentLogText(maxLines: 100_000)
        var body = ""
        if !tail.isEmpty {
            body += "—— 上一会话尾巴 ——\n" + tail + "\n—— 全量 ——\n"
        }
        body += full
        return head + body + "\n"
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    @objc private func chipTapped(_ sender: UIButton) {
        selectedCategory = sender.tag
        applyFilter()
    }

    @objc private func copyTapped() {
        UIPasteboard.general.string = exportText()
        Breadcrumbs.log("store.bridgelog copy")
        let a = UIAlertController(title: "已复制",
                                  message: "桥日志全文已复制到剪贴板。",
                                  preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "好", style: .default))
        present(a, animated: true)
    }

    @objc private func shareTapped() {
        let stamp = Int(Date().timeIntervalSince1970)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("virelai-bridge-log-\(stamp).txt")
        do {
            try exportText().write(to: url, atomically: true,
                                   encoding: .utf8)
        } catch {
            let a = UIAlertController(title: "导出失败",
                                      message: error.localizedDescription,
                                      preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "好", style: .default))
            present(a, animated: true)
            return
        }
        Breadcrumbs.log("store.bridgelog share")
        let sheet = UIActivityViewController(activityItems: [url],
                                             applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect =
            CGRect(x: view.bounds.midX, y: view.bounds.maxY - 60,
                   width: 1, height: 1)
        present(sheet, animated: true)
    }

    @objc private func clearTapped() {
        let a = UIAlertController(
            title: "清空桥日志？",
            message: "双轮换文件与上一会话尾巴都会删除，"
                + "之后的诊断从清空点重新记录。",
            preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "取消", style: .cancel))
        a.addAction(UIAlertAction(title: "清空", style: .destructive) {
            [weak self] _ in
            FoliaBridgeLogStore.shared.clearAll()
            Breadcrumbs.log("store.bridgelog cleared")
            self?.reload()
        })
        present(a, animated: true)
    }
}
#endif
