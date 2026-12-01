import SwiftUI
import UIKit
import LocalAuthentication
import CryptoKit

// DiaryLock102.swift — (102) 第 2 项：日记隐私锁三法全上
// （数字密码＋手势图案＋Face ID）与字体签名存储、印章风
// 二维码生成。按过审样板定版：
// - 首次进入走设置向导：三种凭据全设（密码→手势→面容）
//   并选定一个首选解锁方式；
// - 之后解锁只先出首选，首选验证不过才弹出其他方式；
// - 凭据与首选可在使用中重设（书主页头部入口在
//   DiaryBookViews99 侧调 DiaryLockGate102.resetMode）。
// 密码/手势只存 SHA256 摘要（UserDefaults），不落明文。

enum DiaryLockMethod102: String, CaseIterable, Identifiable {
    case pin, pattern, face
    var id: String { rawValue }
    var title: String {
        switch self {
        case .pin: return "数字密码"
        case .pattern: return "手势图案"
        case .face: return "面容 ID"
        }
    }
    var symbol: String {
        switch self {
        case .pin: return "keypad"
        case .pattern: return "hand.draw"
        case .face: return "faceid"
        }
    }
}

final class DiaryLockStore102: ObservableObject {
    static let shared = DiaryLockStore102()

    private let defaults = UserDefaults.standard
    private enum Key {
        static let pinHash = "folia.diary102.lock.pinHash"
        static let patternHash = "folia.diary102.lock.patternHash"
        static let faceEnabled = "folia.diary102.lock.faceEnabled"
        static let preferred = "folia.diary102.lock.preferred"
        static let configured = "folia.diary102.lock.configured"
    }

    @Published private(set) var configured: Bool
    @Published private(set) var preferred: DiaryLockMethod102

    private init() {
        configured = defaults.bool(forKey: Key.configured)
        preferred = DiaryLockMethod102(
            rawValue: defaults.string(forKey: Key.preferred) ?? "") ?? .face
    }

    var faceEnabled: Bool { defaults.bool(forKey: Key.faceEnabled) }
    var hasPin: Bool { defaults.string(forKey: Key.pinHash) != nil }
    var hasPattern: Bool { defaults.string(forKey: Key.patternHash) != nil }

    private static func hash(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }
            .joined()
    }

    func setPin(_ pin: String) {
        defaults.set(Self.hash("pin:" + pin), forKey: Key.pinHash)
    }
    func verifyPin(_ pin: String) -> Bool {
        defaults.string(forKey: Key.pinHash) == Self.hash("pin:" + pin)
    }
    func setPattern(_ points: [Int]) {
        defaults.set(Self.hash("pat:" + points.map(String.init).joined(separator: ",")),
                     forKey: Key.patternHash)
    }
    func verifyPattern(_ points: [Int]) -> Bool {
        defaults.string(forKey: Key.patternHash)
            == Self.hash("pat:" + points.map(String.init).joined(separator: ","))
    }
    func setFaceEnabled(_ on: Bool) {
        defaults.set(on, forKey: Key.faceEnabled)
    }
    func finishConfiguration(preferred: DiaryLockMethod102) {
        self.preferred = preferred
        defaults.set(preferred.rawValue, forKey: Key.preferred)
        configured = true
        defaults.set(true, forKey: Key.configured)
        Breadcrumbs.log("p102 diary lock configured pref=\(preferred.rawValue)")
    }
    func resetAll() {
        for key in [Key.pinHash, Key.patternHash, Key.faceEnabled,
                    Key.preferred, Key.configured] {
            defaults.removeObject(forKey: key)
        }
        configured = false
        preferred = .face
        Breadcrumbs.log("p102 diary lock reset")
    }
}

// MARK: - 手势图案格（3×3，设置与验证共用）

struct DiaryPatternGrid102: View {
    /// 完成一条图案（≥4 点）时回调；验证态画完即回调。
    let onComplete: ([Int]) -> Void
    /// 外部重置信号（递增即清格）。
    let resetToken: Int
    /// (110) G #55：点按逐点入序模式（设置新图案时用）：
    /// 点按不清空、跨点按累积；已满 ≥4 点后再次点按任
    /// 一圆点即完成上报。默认 false = 旧拖动语义（向导
    /// 与验证流不变）。
    var tapToAdd110: Bool = false
    @State private var points: [Int] = []

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let cell = side / 3
            ZStack {
                // 连线
                Path { path in
                    for (i, idx) in points.enumerated() {
                        let p = center(idx, cell: cell)
                        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                }
                .stroke(DiaryPaper99.accent, style: StrokeStyle(
                    lineWidth: 3, lineCap: .round, lineJoin: .round))
                ForEach(0..<9, id: \.self) { idx in
                    let c = center(idx, cell: cell)
                    Circle()
                        .fill(points.contains(idx)
                              ? DiaryPaper99.accent : DiaryPaper99.dim.opacity(0.35))
                        .frame(width: points.contains(idx) ? 20 : 14,
                               height: points.contains(idx) ? 20 : 14)
                        .position(c)
                }
            }
            .frame(width: side, height: side)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard let idx = hit(value.location, cell: cell)
                        else { return }
                        if tapToAdd110, points.count >= 4,
                           points.contains(idx) {
                            // 点按模式完成手势：满 4 点后再点
                            // 任一已选点 = 确认整条图案。
                            onComplete(points)
                            points = []
                            return
                        }
                        appendWithMidpoints110(idx)
                    }
                    .onEnded { _ in
                        // 点按模式抬手不结算不清格（跨点按
                        // 累积）；拖动模式照旧。
                        if !tapToAdd110 {
                            if points.count >= 4 { onComplete(points) }
                            points = []
                        }
                    })
            .onChange(of: resetToken) { _, _ in points = [] }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// (110) G #54：跳点自动补中点——新点与上一点同行/
    /// 同列/对角且相隔一格时，先补中间点再入新点（样
    /// 板 PatternPad 口径，保证两边同手势同点序）。
    private func appendWithMidpoints110(_ idx: Int) {
        guard !points.contains(idx) else { return }
        if let last = points.last {
            let lr = last / 3, lc = last % 3
            let nr = idx / 3, nc = idx % 3
            let dr = nr - lr, dc = nc - lc
            if abs(dr) == 2 && dc == 0 || abs(dc) == 2 && dr == 0
                || abs(dr) == 2 && abs(dc) == 2 {
                let mid = (lr + dr / 2) * 3 + (lc + dc / 2)
                if !points.contains(mid) { points.append(mid) }
            }
        }
        points.append(idx)
    }

    private func center(_ idx: Int, cell: CGFloat) -> CGPoint {
        CGPoint(x: cell * (CGFloat(idx % 3) + 0.5),
                y: cell * (CGFloat(idx / 3) + 0.5))
    }
    private func hit(_ point: CGPoint, cell: CGFloat) -> Int? {
        for idx in 0..<9 {
            let c = center(idx, cell: cell)
            if hypot(point.x - c.x, point.y - c.y) < cell * 0.42 { return idx }
        }
        return nil
    }
}

// MARK: - 锁门（向导 / 锁屏，宿主 VC 只管进书回调）

struct DiaryLockGate102: View {
    let onUnlock: () -> Void
    let onClose: () -> Void
    @ObservedObject private var store = DiaryLockStore102.shared
    var body: some View {
        ZStack {
            // (108) 锁屏底照样板 LockScreen：#1b1815。
            Color(red: 0.106, green: 0.094, blue: 0.082).ignoresSafeArea()
            if store.configured {
                DiaryLockScreen102(onUnlock: onUnlock, onClose: onClose)
            } else {
                DiaryLockWizard102(onDone: onUnlock, onClose: onClose)
            }
        }
    }
}

/// 首次向导：密码 → 手势 → 面容 → 选首选，四步逐步存档。
private struct DiaryLockWizard102: View {
    let onDone: () -> Void
    let onClose: () -> Void
    @ObservedObject private var store = DiaryLockStore102.shared
    @State private var step = 0
    @State private var pin = ""
    @State private var pinConfirm = ""
    @State private var pinStage = 0 // 0 输入、1 确认
    @State private var patternStage = 0
    @State private var firstPattern: [Int] = []
    @State private var patternReset = 0
    @State private var faceDone = false
    @State private var preferred: DiaryLockMethod102 = .face
    @State private var message: String?

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white.opacity(0.8))
                        .frame(width: 44, height: 44)
                }
            }
            Image(systemName: "lock.fill")
                .font(.system(size: 40)).foregroundColor(.white.opacity(0.9))
            Text("设置日记锁").font(.system(size: 21, weight: .semibold))
                .foregroundColor(.white)
            Text("第 \(step + 1) 步 / 共 4 步 · \(stepTitle)")
                .font(.system(size: 12.5)).foregroundColor(.white.opacity(0.6))
            if let message {
                Text(message).font(.system(size: 13))
                    .foregroundColor(Color(red: 1, green: 0.65, blue: 0.5))
            }
            content
            Spacer()
        }
        .padding(.horizontal, 28)
    }

    private var stepTitle: String {
        ["设置数字密码", "设置手势图案", "开启面容 ID", "选择首选解锁方式"][step]
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case 0:
            VStack(spacing: 14) {
                SecureField(pinStage == 0 ? "输入 4–6 位密码" : "再输一次确认",
                            text: pinStage == 0 ? $pin : $pinConfirm)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12)
                        .fill(Color.white.opacity(0.10)))
                Button(pinStage == 0 ? "下一步" : "确认密码") { submitPin() }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 26).padding(.vertical, 11)
                    .background(Capsule().fill(DiaryPaper99.accent))
            }
        case 1:
            VStack(spacing: 10) {
                Text(patternStage == 0 ? "连出你的图案（至少 4 个点）" : "再连一次确认")
                    .font(.system(size: 13)).foregroundColor(.white.opacity(0.75))
                DiaryPatternGrid102(onComplete: submitPattern,
                                    resetToken: patternReset)
                    .frame(width: 240, height: 240)
            }
        case 2:
            VStack(spacing: 14) {
                Text("用面容 ID 快速解锁这本日记")
                    .font(.system(size: 13)).foregroundColor(.white.opacity(0.75))
                Button(faceDone ? "已开启 ✓" : "开启面容 ID") { enableFace() }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 26).padding(.vertical, 11)
                    .background(Capsule().fill(DiaryPaper99.accent))
                Button("跳过这一步") {
                    store.setFaceEnabled(false)
                    step = 3
                }
                .font(.system(size: 13)).foregroundColor(.white.opacity(0.7))
            }
        default:
            VStack(spacing: 12) {
                ForEach(DiaryLockMethod102.allCases.filter {
                    $0 != .face || store.faceEnabled
                }) { method in
                    Button {
                        preferred = method
                    } label: {
                        HStack {
                            Image(systemName: method.symbol)
                            Text(method.title)
                            Spacer()
                            if preferred == method {
                                Image(systemName: "checkmark.circle.fill")
                            }
                        }
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 12)
                            .fill(Color.white.opacity(
                                preferred == method ? 0.22 : 0.08)))
                    }
                }
                Button("完成设置，进入日记") {
                    store.finishConfiguration(preferred: preferred)
                    onDone()
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 26).padding(.vertical, 11)
                .background(Capsule().fill(DiaryPaper99.accent))
                .padding(.top, 6)
            }
        }
    }

    private func submitPin() {
        if pinStage == 0 {
            guard (4...6).contains(pin.count), pin.allSatisfy(\.isNumber) else {
                message = "密码须为 4–6 位数字"
                return
            }
            pinStage = 1
            message = nil
        } else {
            guard pinConfirm == pin else {
                message = "两次输入不一致，请重设"
                pin = ""; pinConfirm = ""; pinStage = 0
                return
            }
            store.setPin(pin)
            step = 1
            message = nil
        }
    }

    private func submitPattern(_ points: [Int]) {
        if patternStage == 0 {
            firstPattern = points
            patternStage = 1
            patternReset += 1
        } else {
            guard points == firstPattern else {
                message = "两次图案不一致，请重设"
                patternStage = 0
                patternReset += 1
                return
            }
            store.setPattern(points)
            step = 2
            message = nil
        }
    }

    private func enableFace() {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            message = "这台设备没有可用的面容 ID，可跳过这一步"
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                               localizedReason: "为音乐日记本开启面容解锁") { success, _ in
            DispatchQueue.main.async {
                if success {
                    store.setFaceEnabled(true)
                    faceDone = true
                    message = nil
                    step = 3
                } else {
                    message = "面容验证未通过，可重试或跳过"
                }
            }
        }
    }
}

/// 锁屏：只先出首选；首选失败（或点「其他方式」兜底出
/// 现后）才列其他方式——与样板定版一致：其他方式入口
/// 在首次失败后出现。
private struct DiaryLockScreen102: View {
    let onUnlock: () -> Void
    let onClose: () -> Void
    @ObservedObject private var store = DiaryLockStore102.shared
    @State private var active: DiaryLockMethod102?
    @State private var showOthers = false
    @State private var pin = ""
    @State private var patternReset = 0
    @State private var message: String?

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white.opacity(0.8))
                        .frame(width: 44, height: 44)
                }
            }
            Image(systemName: "lock.fill")
                .font(.system(size: 40)).foregroundColor(.white.opacity(0.9))
            Text("音乐日记本").font(.system(size: 21, weight: .semibold))
                .foregroundColor(.white)
            Text("这是只属于你的私密记录")
                .font(.system(size: 12.5)).foregroundColor(.white.opacity(0.6))
            if let message {
                Text(message).font(.system(size: 13))
                    .foregroundColor(Color(red: 1, green: 0.65, blue: 0.5))
            }
            methodBody
            if showOthers {
                HStack(spacing: 10) {
                    ForEach(otherMethods, id: \.self) { method in
                        Button {
                            active = method
                            message = nil
                            if method == .face { tryFace() }
                        } label: {
                            Label(method.title, systemImage: method.symbol)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.white)
                                .padding(.horizontal, 13).padding(.vertical, 8)
                                .background(Capsule().fill(Color.white.opacity(0.12)))
                        }
                    }
                }
            }
            Spacer()
        }
        .padding(.horizontal, 28)
        .onAppear {
            active = store.preferred
            if store.preferred == .face { tryFace() }
        }
    }

    private var otherMethods: [DiaryLockMethod102] {
        DiaryLockMethod102.allCases.filter { method in
            method != (active ?? store.preferred) && available(method)
        }
    }

    private func available(_ method: DiaryLockMethod102) -> Bool {
        switch method {
        case .pin: return store.hasPin
        case .pattern: return store.hasPattern
        case .face: return store.faceEnabled
        }
    }

    @ViewBuilder
    private var methodBody: some View {
        switch active ?? store.preferred {
        case .pin:
            VStack(spacing: 14) {
                SecureField("输入数字密码", text: $pin)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12)
                        .fill(Color.white.opacity(0.10)))
                Button("解锁") {
                    if store.verifyPin(pin) {
                        onUnlock()
                    } else {
                        pin = ""
                        fail("密码不对")
                    }
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 26).padding(.vertical, 11)
                .background(Capsule().fill(DiaryPaper99.accent))
            }
        case .pattern:
            VStack(spacing: 10) {
                Text("连出你的图案").font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.75))
                DiaryPatternGrid102(onComplete: { points in
                    if store.verifyPattern(points) {
                        onUnlock()
                    } else {
                        patternReset += 1
                        fail("图案不对")
                    }
                }, resetToken: patternReset)
                .frame(width: 240, height: 240)
            }
        case .face:
            VStack(spacing: 14) {
                Image(systemName: "faceid")
                    .font(.system(size: 44)).foregroundColor(.white.opacity(0.9))
                Button("面容 ID 解锁") { tryFace() }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 26).padding(.vertical, 11)
                    .background(Capsule().fill(DiaryPaper99.accent))
            }
        }
    }

    private func fail(_ text: String) {
        message = text
        // 首选验证不过 → 弹出其他方式（样板定版）。
        showOthers = true
        Breadcrumbs.log("p102 diary lock fail others=\(showOthers ? 1 : 0)")
    }

    private func tryFace() {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            fail("面容 ID 不可用")
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                               localizedReason: "解锁你的音乐日记本") { success, _ in
            DispatchQueue.main.async {
                if success { onUnlock() } else { fail("面容验证未通过") }
            }
        }
    }
}

// MARK: - 字体签名（双通道之二，独立落盘）

/// 字体签名：打字生成、选字体、手写通道并存；当前签名
/// 通道（hand/font）决定打印落款用哪份。
final class DiaryFontSignature102: ObservableObject {
    static let shared = DiaryFontSignature102()

    /// (110) G #51：签名字体清单改样板 SIG_FONTS 六款
    /// （马善政体/志莽行书/龙藏体/刘建毛草/Caveat/
    /// Dancing Script）——全部随 App 打包（OFL），不再
    /// 运行时按系统名过滤（旧口径真机只剩两款英文体）。
    /// 存量值为 PostScript 名，与新清单同名制、零迁移。
    static let candidateFonts = [
        "MaShanZheng-Regular", "ZhiMangXing-Regular",
        "LongCang-Regular", "LiuJianMaoCao-Regular",
        "Caveat-Regular", "DancingScript-Regular",
    ]
    static var availableFonts: [String] { candidateFonts }
    /// 显示名（抽屉 chip 用）。
    static func displayName(for psName: String) -> String {
        switch psName {
        case "MaShanZheng-Regular": return "马善政体"
        case "ZhiMangXing-Regular": return "志莽行书"
        case "LongCang-Regular": return "龙藏体"
        case "LiuJianMaoCao-Regular": return "刘建毛草"
        case "Caveat-Regular": return "Caveat"
        case "DancingScript-Regular": return "Dancing Script"
        default: return psName
        }
    }

    @Published var text: String {
        didSet { defaults.set(text, forKey: Key.text) }
    }
    @Published var fontName: String {
        didSet { defaults.set(fontName, forKey: Key.font) }
    }
    /// "hand" | "font"：落款通道。
    @Published var channel: String {
        didSet { defaults.set(channel, forKey: Key.channel) }
    }

    private let defaults = UserDefaults.standard
    private enum Key {
        static let text = "folia.diary102.fontsig.text"
        static let font = "folia.diary102.fontsig.font"
        static let channel = "folia.diary102.fontsig.channel"
    }

    private init() {
        // (110) G #50：字体签名缺省文字「石云龙」（Miller
        // 本名，样板定版缺省）；已存过空串的用户保持空。
        text = defaults.string(forKey: Key.text) ?? "石云龙"
        fontName = defaults.string(forKey: Key.font)
            ?? Self.availableFonts.first ?? "MaShanZheng-Regular"
        channel = defaults.string(forKey: Key.channel) ?? "hand"
    }

    var hasFontSignature: Bool {
        !text.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

// MARK: - 印章风二维码（单墨色、真可扫）

enum DiaryQRCode102 {
    private static var cache: [String: UIImage] = [:]
    /// (117) 4-3：CIContext 静态共享——旧制每次生成新建
    /// 上下文（首次约 10–50ms），生成改走后台后仍复用。
    private static let ciContext = CIContext()

    /// 由短链生成单色二维码图（最近邻放大、不糊码眼）。
    static func image(for string: String, ink: UIColor, size: CGFloat = 220) -> UIImage? {
        let cacheKey = string + "|" + String(describing: ink)
        if let hit = cache[cacheKey] { return hit }
        let made = makeImage(for: string, ink: ink, size: size)
        if let made { cache[cacheKey] = made }
        return made
    }

    /// (117) 4-3：只读缓存（不触发生成）——打印卡 init
    /// 播种用；未命中返回 nil，生成由卡 .task 后台补。
    static func cachedImage(for string: String, ink: UIColor) -> UIImage? {
        cache[string + "|" + String(describing: ink)]
    }

    private static func makeImage(for string: String, ink: UIColor, size: CGFloat) -> UIImage? {
        let filter = CIFilter(name: "CIQRCodeGenerator")
        filter?.setValue(Data(string.utf8), forKey: "inputMessage")
        filter?.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter?.outputImage else { return nil }
        let scale = size / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        // 单墨色化：白底透出纸色、码眼染墨色。
        let colorFilter = CIFilter(name: "CIFalseColor")
        colorFilter?.setValue(scaled, forKey: "inputImage")
        colorFilter?.setValue(CIColor(color: ink), forKey: "inputColor0")
        colorFilter?.setValue(CIColor(red: 0, green: 0, blue: 0, alpha: 0),
                               forKey: "inputColor1")
        guard let colored = colorFilter?.outputImage else { return nil }
        guard let cg = ciContext.createCGImage(colored, from: colored.extent)
        else { return nil }
        return UIImage(cgImage: cg)
    }

    /// (110) H：印码基础地址单一常量（契约 §1 定版）——
    /// GitHub Pages 访客页。将来注册 virelai.app 只改此
    /// 一处（访客页同时解析路径末段 id，平滑切换）。
    static let visitorBase110 =
        "https://syunlong76-bit.github.io/folia-showcase-assets/visitor/d.html?id="
    /// 条目公开 id（契约 §2：UUID 前 8 位小写十六进制）。
    static func publicId(for entryId: String) -> String {
        String(entryId.prefix(8)).lowercased()
    }
    /// 纸面小字短链（同源拼出，去协议头分两段显示防溢出）。
    static func shortLink(for entryId: String) -> String {
        "syunlong76-bit.github.io/folia-showcase-assets/visitor/d.html?id="
            + publicId(for: entryId)
    }
    static func shortURL(for entryId: String) -> String {
        visitorBase110 + publicId(for: entryId)
    }
    /// 页脚序号：由条目 id 确定性派生（同条目恒同号）。
    static func serial(for entryId: String) -> String {
        var acc = 0
        for scalar in entryId.unicodeScalars {
            acc = (acc * 31 + Int(scalar.value)) % 10000
        }
        return String(format: "Nº %04d", acc)
    }
}

// MARK: - 抱心狗定格帧 + APNG 承载视图 + 正文字体

/// 抱心狗（dog-11 APNG）定格帧：进日记时预解码，取中段
/// 帧作「正面抱心」定格（打印/静态呈现用）；动效呈现走
/// DiaryAPNGStickerView102 的 StickerView 循环播放。
enum DiaryDogFrame102 {
    private(set) static var image: UIImage?
    private static var loading = false

    static func preload() {
        guard image == nil, !loading else { return }
        loading = true
        StickerStore.shared.load("dog-11") { decoded in
            loading = false
            guard let decoded, !decoded.frames.isEmpty else { return }
            image = UIImage(cgImage: decoded.frames[decoded.frames.count / 2])
            Breadcrumbs.log("p102 diary dog frame ready frames=\(decoded.frames.count)")
        }
    }
}

/// (116) A①：日记 APNG 承载容器——StickerView 本体在
/// init 写死 isUserInteractionEnabled=false（宠物全场共
/// 用、关交互是别处的承重设定，不许动全局开关），作
/// representable 根视图时 UIKit 命中测试整棵子树跳过，
/// 落在狗身上的触摸永远到不了 SwiftUI 手势层（log-114
/// 判读 §1(a) 代码坐实：全会话狗手势落痕为零、静态件
/// 全套对照）。修法只在日记承载侧：外包一层可交互的
/// 透明容器作根视图，StickerView 作子视图填满——容器
/// 命中测试返回自身，触摸由此投递给包裹它的 SwiftUI
/// 手势（拖动/点选/捏合/旋转）；StickerView 自身行为
/// （解码/循环/相位）逐值不变。
final class DiaryAPNGStickerContainer116: UIView {
    let stickerView = StickerView()
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = true
        backgroundColor = .clear
        stickerView.backgroundColor = .clear
        addSubview(stickerView)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }
    override func layoutSubviews() {
        super.layoutSubviews()
        stickerView.frame = bounds
    }
}

/// SwiftUI 承载 StickerView（APNG 循环）。
/// (116) A①：根视图改 DiaryAPNGStickerContainer116
/// （可交互承载，见上注）；调用点（画布/贴纸抽屉）零改动。
struct DiaryAPNGStickerView102: UIViewRepresentable {
    let name: String
    func makeUIView(context: Context) -> DiaryAPNGStickerContainer116 {
        let view = DiaryAPNGStickerContainer116()
        view.stickerView.setSticker(name, mode: .loop)
        return view
    }
    func updateUIView(_ view: DiaryAPNGStickerContainer116, context: Context) {
        view.stickerView.setSticker(name, mode: .loop)
    }
}

/// (110) G #25/#27/#28：正文字体清单改样板 BODY_FONTS
/// 六款逐值（id 与访客页契约/样板 lib 同名，跨面单源）：
/// 楷体 17 dy7、马善政体 16 dy5、志莽行书 15 dy6、龙藏
/// 体 16 dy4、刘建毛草 15 dy8、宋体 17 dy7。字体文件随
/// App 打包（Resources/DiaryFonts，UIAppFonts 注册，全
/// 部 OFL 开源字体）：马善政体/志莽行书/龙藏体/刘建毛
/// 草为 Google Fonts 官方 TTF；楷体无同名开源字体，以
/// 霞鹜文楷（LXGW WenKai，OFL，GB2312 子集）代「楷体」
/// 槽位（字形为楷书风格，报告明示）；宋体用系统 Songti
/// SC（iOS 内置、真机恒在）。缺省回落楷体（样板口径）。
/// 条目 fontName 存 spec id；旧档存量值（"Songti SC"
/// 等 PostScript 名）按映射表归一，读旧档零迁移。
struct DiaryFontSpec110 {
    let id: String
    let display: String
    let psName: String
    let size: CGFloat
    let dy: CGFloat
}

enum DiaryBodyFont102 {
    static let specs110: [DiaryFontSpec110] = [
        .init(id: "kai", display: "楷体", psName: "LXGWWenKai-Regular", size: 17, dy: 7),
        .init(id: "mashanzheng", display: "马善政体", psName: "MaShanZheng-Regular", size: 16, dy: 5),
        .init(id: "zhimangxing", display: "志莽行书", psName: "ZhiMangXing-Regular", size: 15, dy: 6),
        .init(id: "longcang", display: "龙藏体", psName: "LongCang-Regular", size: 16, dy: 4),
        .init(id: "liujianmaocao", display: "刘建毛草", psName: "LiuJianMaoCao-Regular", size: 15, dy: 8),
        // (111)：psName 须为 PostScript 名——旧值 "Songti SC"
        // 是族名，UIFont(name:) 恒取不到（(110) 真机落痕
        // id=song ok=0 实证），宋体正文的行高/dy 度量因此
        // 一直以回落字体计算、贴线偏。改真 PS 名
        // STSongti-SC-Regular；SwiftUI .custom 按族名/PS 名
        // 均可解析，渲染面不变。旧档存 "Songti SC" 仍由
        // spec(for:) 的映射表归一到本款。
        .init(id: "song", display: "宋体", psName: "STSongti-SC-Regular", size: 17, dy: 7),
    ]

    /// (110) 终包追加：逐款字体贴线客观量落痕（每启动
    /// 一次，首次取 spec 时触发）。lh/asc/desc 为真机
    /// UIFont 实测度量，spacing=32−lh 即正文行距补格值；
    /// 逐款贴线精度属视觉签收（Miller 真机），此落痕只
    /// 代验度量与 dy 表是否齐全、字体是否可解析。
    private static var metricsLogged110 = false
    static func logMetrics110() {
        guard !metricsLogged110 else { return }
        metricsLogged110 = true
        for s in specs110 {
            if let ui = UIFont(name: s.psName, size: s.size) {
                Breadcrumbs.log("p110 diary font id=\(s.id) ok=1"
                    + " lh=\(String(format: "%.2f", ui.lineHeight))"
                    + " asc=\(String(format: "%.2f", ui.ascender))"
                    + " desc=\(String(format: "%.2f", ui.descender))"
                    + " size=\(Int(s.size)) dy=\(Int(s.dy))"
                    + " spacing=\(String(format: "%.2f", 32 - ui.lineHeight))")
            } else {
                Breadcrumbs.log("p110 diary font id=\(s.id) ok=0"
                    + " size=\(Int(s.size)) dy=\(Int(s.dy))")
            }
        }
    }

    /// 旧档 fontName 归一：spec id 原样、PostScript 名与
    /// 旧系统名映射、未知值回落楷体。
    static func spec(for name: String?) -> DiaryFontSpec110 {
        logMetrics110()
        guard let name, !name.isEmpty else { return specs110[0] }
        if let hit = specs110.first(where: { $0.id == name || $0.psName == name }) {
            return hit
        }
        switch name {
        case "Kaiti SC": return specs110[0]
        case "Songti SC": return specs110[5]
        default: return specs110[0]
        }
    }

    /// 字体抽屉/工具行后缀用的 id 清单（样板序）。
    static var available: [String] { specs110.map(\.id) }

    static func font(name: String?, size: CGFloat) -> Font {
        .custom(spec(for: name).psName, size: size)
    }

    /// 正文专用：字号走 spec（15–17 逐款值，#22）。
    static func bodyFont(name: String?) -> Font {
        let s = spec(for: name)
        return .custom(s.psName, size: s.size)
    }

    static func displayName(_ name: String?) -> String {
        spec(for: name).display
    }
}

// MARK: - (110) G #56：锁设置面板（凭据重设 UI 入口）

/// 锁设置：头部「隐私锁」pill 的落点（代旧 resetAll 无
/// UI 入口）。未配置 → 就地走完设置（PIN→图案→面容→
/// 首选，与向导同序同存储）；已配置 → 重设 PIN / 重
/// 设图案（点按入序）/ 面容开关 / 首选方式 / 全部清除。
/// 凭据只经 DiaryLockStore102 摘要存储，本面不留明文
/// （PIN 输入仅存 @State、保存即弃）。
struct DiaryLockSettings110: View {
    @ObservedObject private var store = DiaryLockStore102.shared
    @State private var pinDraft110 = ""
    @State private var patternResetToken110 = 0
    @State private var patternSavedTick110 = false
    @State private var confirmResetAll110 = false
    @State private var faceOn110 = DiaryLockStore102.shared.faceEnabled
    @State private var setupStep110 = 0
    @State private var setupPin110 = ""
    @State private var setupPattern110: [Int] = []
    @State private var setupPreferred110: DiaryLockMethod102 = .face

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if store.configured {
                    configuredBody110
                } else {
                    setupBody110
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: 已配置：重设与首选

    private var configuredBody110: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("隐私锁已开启 · 首选 \(store.preferred.title)")
                .font(DiaryPaper99.song(13))
                .foregroundColor(DiaryPaper99.panelDim)
            // 首选方式
            VStack(alignment: .leading, spacing: 8) {
                Text("首选解锁方式")
                    .font(DiaryPaper99.song(14))
                    .foregroundColor(DiaryPaper99.panelText)
                HStack(spacing: 8) {
                    ForEach(DiaryLockMethod102.allCases) { method in
                        let selected = store.preferred == method
                        Button(method.title) {
                            store.finishConfiguration(preferred: method)
                        }
                        .font(DiaryPaper99.song(13))
                        .foregroundColor(selected ? .white
                                                 : DiaryPaper99.panelText)
                        .padding(.horizontal, 13).padding(.vertical, 8)
                        .background(Capsule().fill(selected
                            ? DiaryPaper99.accent
                            : Color.white.opacity(0.08)))
                    }
                }
            }
            // 面容开关
            Toggle(isOn: $faceOn110) {
                Text("面容 ID 解锁")
                    .font(DiaryPaper99.song(14))
                    .foregroundColor(DiaryPaper99.panelText)
            }
            .tint(DiaryPaper99.accent)
            .onChange(of: faceOn110) { _, on in store.setFaceEnabled(on) }
            // 重设 PIN
            VStack(alignment: .leading, spacing: 8) {
                Text("重设数字密码")
                    .font(DiaryPaper99.song(14))
                    .foregroundColor(DiaryPaper99.panelText)
                HStack(spacing: 8) {
                    SecureField("4–6 位数字", text: $pinDraft110)
                        .keyboardType(.numberPad)
                        .font(DiaryPaper99.song(15))
                        .foregroundColor(DiaryPaper99.panelText)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 10)
                            .fill(Color.white.opacity(0.08)))
                    Button("保存") {
                        store.setPin(pinDraft110)
                        pinDraft110 = ""
                        Breadcrumbs.log("p110 diary lock pin reset")
                    }
                    .font(DiaryPaper99.song(14))
                    .fontWeight(.semibold)
                    .foregroundColor(DiaryPaper99.accent)
                    .disabled(!(4...6).contains(pinDraft110.count)
                              || !pinDraft110.allSatisfy(\.isNumber))
                }
            }
            // 重设图案（点按入序：逐点点选、满 4 点再点已
            // 选点确认；也可连拖）。
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("重设手势图案")
                        .font(DiaryPaper99.song(14))
                        .foregroundColor(DiaryPaper99.panelText)
                    Spacer()
                    if patternSavedTick110 {
                        Text("已保存")
                            .font(DiaryPaper99.song(12))
                            .foregroundColor(DiaryPaper99.accent)
                    }
                }
                DiaryPatternGrid102(onComplete: { points in
                    store.setPattern(points)
                    patternSavedTick110 = true
                    patternResetToken110 += 1
                    Breadcrumbs.log("p110 diary lock pattern reset n=\(points.count)")
                }, resetToken: patternResetToken110, tapToAdd110: true)
                    .frame(width: 190, height: 190)
            }
            // 全部清除
            Button("清除全部锁凭据") { confirmResetAll110 = true }
                .font(DiaryPaper99.song(14))
                .foregroundColor(DiaryPaper99.accent)
                .confirmationDialog("清除后日记将不再上锁，确定？",
                                    isPresented: $confirmResetAll110) {
                    Button("清除", role: .destructive) {
                        store.resetAll()
                        faceOn110 = false
                    }
                    Button("取消", role: .cancel) {}
                }
        }
    }

    // MARK: 未配置：就地设置（向导同序）

    private var setupBody110: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("设置隐私锁（数字密码 → 手势图案 → 面容 → 首选方式）")
                .font(DiaryPaper99.song(13))
                .foregroundColor(DiaryPaper99.panelDim)
            switch setupStep110 {
            case 0:
                SecureField("设置 4–6 位数字密码", text: $setupPin110)
                    .keyboardType(.numberPad)
                    .font(DiaryPaper99.song(15))
                    .foregroundColor(DiaryPaper99.panelText)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 10)
                        .fill(Color.white.opacity(0.08)))
                Button("下一步") {
                    store.setPin(setupPin110)
                    setupStep110 = 1
                }
                .font(DiaryPaper99.song(14))
                .fontWeight(.semibold)
                .foregroundColor(.white)
                .padding(.horizontal, 18).padding(.vertical, 9)
                .background(Capsule().fill(DiaryPaper99.accent))
                .disabled(!(4...6).contains(setupPin110.count)
                          || !setupPin110.allSatisfy(\.isNumber))
            case 1:
                Text("点选或连拖画出手势图案（至少 4 点，满点后再点任一已选点确认）")
                    .font(DiaryPaper99.song(12))
                    .foregroundColor(DiaryPaper99.panelDim)
                DiaryPatternGrid102(onComplete: { points in
                    setupPattern110 = points
                    store.setPattern(points)
                    setupStep110 = 2
                }, resetToken: 0, tapToAdd110: true)
                    .frame(width: 210, height: 210)
            case 2:
                Toggle(isOn: $faceOn110) {
                    Text("启用面容 ID")
                        .font(DiaryPaper99.song(14))
                        .foregroundColor(DiaryPaper99.panelText)
                }
                .tint(DiaryPaper99.accent)
                stepButton110("下一步") {
                    store.setFaceEnabled(faceOn110)
                    setupStep110 = 3
                }
            default:
                HStack(spacing: 8) {
                    ForEach(DiaryLockMethod102.allCases) { method in
                        let selected = setupPreferred110 == method
                        Button(method.title) { setupPreferred110 = method }
                            .font(DiaryPaper99.song(13))
                            .foregroundColor(selected ? .white
                                                     : DiaryPaper99.panelText)
                            .padding(.horizontal, 13).padding(.vertical, 8)
                            .background(Capsule().fill(selected
                                ? DiaryPaper99.accent
                                : Color.white.opacity(0.08)))
                    }
                }
                stepButton110("完成设置") {
                    store.finishConfiguration(preferred: setupPreferred110)
                    Breadcrumbs.log("p110 diary lock setup done")
                }
            }
        }
    }

    private func stepButton110(_ title: String,
                               action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(DiaryPaper99.song(14))
            .fontWeight(.semibold)
            .foregroundColor(.white)
            .padding(.horizontal, 18).padding(.vertical, 9)
            .background(Capsule().fill(DiaryPaper99.accent))
    }
}
