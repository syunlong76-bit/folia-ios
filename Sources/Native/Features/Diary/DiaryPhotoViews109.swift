import AVFoundation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// DiaryPhotoViews109.swift — (109) 日记照片贴图（样板
// PhotoLayer.tsx 逐项移植）：拍立得几何、条纹和纸胶带、
// 题注带、视频封面帧＋播放标、PHPicker 选图与媒体导入。
// 坐标/尺寸口径与既有贴纸同一场：拍立得宽 =
// 168 × scale ×（场宽 / 354），由 DiaryPlacementCanvas99
// 在渲染时按场宽算好传入本视图（本视图只按给定宽成形）。

/// 拍立得几何（样板 polaroidMetrics 逐值）：边距 = 宽×0.06、
/// 媒体宽 = 宽 − 2×边距、媒体高 = 媒体宽 / 宽高比（下限
/// 0.2）、题注带高 = 宽×0.19、总高 = 边距＋媒体高＋题注带高。
struct DiaryPolaroidMetrics109 {
    let pad: CGFloat
    let mediaW: CGFloat
    let mediaH: CGFloat
    let captionH: CGFloat
    let height: CGFloat

    init(width: CGFloat, aspect: Double) {
        pad = width * 0.06
        mediaW = width - pad * 2
        let ratio = max(0.2, aspect == 0 ? 4.0 / 3.0 : aspect)
        mediaH = mediaW / CGFloat(ratio)
        captionH = width * 0.19
        height = pad + mediaH + captionH
    }
}

/// 胶带四色（样板 TAPE_COLORS：45° 双色条纹、半透明）。
enum DiaryTape109 {
    static let colors: [(a: Color, b: Color)] = [
        (Color(red: 0.910, green: 0.690, blue: 0.294).opacity(0.80),
         Color(red: 0.957, green: 0.796, blue: 0.471).opacity(0.80)), // 琥珀
        (Color(red: 0.494, green: 0.643, blue: 0.541).opacity(0.78),
         Color(red: 0.647, green: 0.761, blue: 0.675).opacity(0.78)), // 鼠尾草
        (Color(red: 0.839, green: 0.541, blue: 0.580).opacity(0.76),
         Color(red: 0.910, green: 0.690, blue: 0.714).opacity(0.76)), // 玫瑰
        (Color(red: 0.502, green: 0.639, blue: 0.780).opacity(0.76),
         Color(red: 0.651, green: 0.753, blue: 0.863).opacity(0.76)), // 天空
    ]

    /// 胶带倾角（样板 tapeAngle：uid 哈希 → −6°…6°，同贴恒定）。
    static func angle(for uid: String) -> Double {
        var h = 0
        for scalar in uid.unicodeScalars {
            h = (h * 31 + Int(scalar.value)) % 997
        }
        return Double(h % 13) - 6
    }
}

/// 撕边形（样板 clip-path 多边形逐点）。
private struct DiaryTapeShape109: Shape {
    func path(in rect: CGRect) -> Path {
        let pts: [(CGFloat, CGFloat)] = [
            (0.015, 0.06), (0.985, 0), (1, 0.88), (0.97, 1),
            (0.02, 0.96), (0, 0.12),
        ]
        var path = Path()
        for (index, pt) in pts.enumerated() {
            let point = CGPoint(x: rect.minX + pt.0 * rect.width,
                                y: rect.minY + pt.1 * rect.height)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

/// 条纹和纸胶带：宽 0.52W、高 0.115W、45° 条纹（7pt 一带、
/// 双色交替）、撕边、轻影，居中压在拍立得顶边。
struct DiaryWashiTape109: View {
    let photo: DiaryPhotoPlacement109
    let width: CGFloat

    var body: some View {
        let pair = DiaryTape109.colors[
            ((photo.tape % 4) + 4) % 4]
        let tapeW = width * 0.52
        let tapeH = width * 0.115
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(pair.a))
            // 45° 条纹：沿 x 每 14pt 一带、带宽 7pt（样板
            // repeating-linear-gradient 45deg 0 7px / 7px 14px）。
            var path = Path()
            var x: CGFloat = -size.height
            while x < size.width + size.height {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                path.addLine(to: CGPoint(x: x + size.height + 7, y: 0))
                path.addLine(to: CGPoint(x: x + 7, y: size.height))
                path.closeSubpath()
                x += 14
            }
            context.fill(path, with: .color(pair.b))
        }
        .frame(width: tapeW, height: tapeH)
        .clipShape(DiaryTapeShape109())
        .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
        .rotationEffect(.degrees(DiaryTape109.angle(for: photo.id)))
    }
}

/// 视频播放盒：AVPlayer 本地文件原地播放/暂停，播完停在
/// 末帧并复位播放态（再点从头播）。started 后才把播放器层
/// 挂上画面（此前只显封面帧，杜绝无帧黑面）。
final class DiaryVideoPlayerBox109: ObservableObject {
    @Published var playing = false
    @Published var started = false
    let player: AVPlayer
    private var endObserver: NSObjectProtocol?

    init(url: URL) {
        player = AVPlayer(url: url)
        player.actionAtItemEnd = .pause
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: player.currentItem, queue: .main) { [weak self] _ in
                self?.playing = false
            }
    }

    deinit {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        player.pause()
    }

    func toggle() {
        if playing {
            player.pause()
            playing = false
            return
        }
        if let duration = player.currentItem?.duration.seconds,
           duration.isFinite, player.currentTime().seconds >= duration - 0.05 {
            player.seek(to: .zero)
        }
        started = true
        player.play()
        playing = true
        Breadcrumbs.log("p109 photo video play")
    }

    func pause() {
        guard playing else { return }
        player.pause()
        playing = false
    }
}

/// 无控件 AVPlayerLayer 面（页内原地播放，不跳页）。
private struct DiaryVideoLayer109: UIViewRepresentable {
    let player: AVPlayer

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }
}

/// 播放标（样板 PlayBadge）：黑 45% 圆底＋白色播放/暂停
/// 字形，字形边长 = 圆径×0.42。
struct DiaryPlayBadge109: View {
    let playing: Bool
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.45))
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.42))
                .foregroundColor(.white)
                .offset(x: playing ? 0 : size * 0.03)
        }
        .frame(width: size, height: size)
    }
}

/// 拍立得本体：白框（#fffef9、圆角 3、双层阴影）＋胶带＋
/// 媒体区（图片 / 视频封面帧，视频带播放标）＋题注带。
/// - editable：题注带为可编辑文本框（点题注区输入）。
/// - badgeOnlyHit：阅读页模式——本体不吃点按、只有播放
///   标可点（其余点按透传给页身，与既有页行钮同级）。
/// - staticRender：打印面——视频只显封面帧＋播放标，
///   不挂播放器（纸面不能播，样板口径）。
struct DiaryPolaroid109: View {
    let photo: DiaryPhotoPlacement109
    let width: CGFloat
    var editable: Bool = false
    var selected: Bool = false
    var badgeOnlyHit: Bool = false
    var staticRender: Bool = false
    var fontName: String? = nil
    var onCaptionChange: ((String) -> Void)? = nil

    @State private var videoBox: DiaryVideoPlayerBox109?

    private var metrics: DiaryPolaroidMetrics109 {
        DiaryPolaroidMetrics109(width: width, aspect: photo.aspect)
    }

    /// 题注字色（样板 #4a4239）。
    private static let captionInk = Color(red: 0.290, green: 0.259, blue: 0.224)
    /// 媒体占位底（样板 #ddd6c7）。
    private static let mediaBase = Color(red: 0.867, green: 0.839, blue: 0.780)

    private var posterImage: UIImage? {
        if photo.isVideo {
            if let poster = photo.posterName {
                return DiaryPhotoMedia109.image(for: poster)
            }
        }
        return DiaryPhotoMedia109.image(for: photo.mediaName)
    }

    var body: some View {
        let m = metrics
        ZStack {
            bodyContent(m)
                .allowsHitTesting(!badgeOnlyHit)
            if photo.isVideo {
                badge(m)
            }
        }
        .frame(width: width, height: m.height)
        .overlay(alignment: .top) {
            DiaryWashiTape109(photo: photo, width: width)
                .offset(y: -width * 0.115 * 0.42)
                .allowsHitTesting(false)
        }
        .overlay {
            if editable, selected {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(DiaryPaper99.accent.opacity(0.7),
                            style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(-6)
                    .allowsHitTesting(false)
            }
        }
        .onDisappear { videoBox?.pause() }
    }

    @ViewBuilder
    private func bodyContent(_ m: DiaryPolaroidMetrics109) -> some View {
        VStack(spacing: 0) {
            ZStack {
                Self.mediaBase
                if photo.isVideo, !staticRender,
                   let box = videoBox, box.started {
                    DiaryVideoLayer109(player: box.player)
                } else if let image = posterImage {
                    Image(uiImage: image)
                        .resizable().scaledToFill()
                }
            }
            .frame(width: m.mediaW, height: m.mediaH)
            .clipped()
            captionBand(m)
        }
        .padding(.top, m.pad)
        .padding(.horizontal, m.pad)
        .frame(width: width, height: m.height, alignment: .top)
        .background(Color(red: 1, green: 0.996, blue: 0.976))
        .cornerRadius(3)
        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
        .shadow(color: .black.opacity(0.16), radius: 3, y: 1)
    }

    @ViewBuilder
    private func badge(_ m: DiaryPolaroidMetrics109) -> some View {
        let size = staticRender
            ? max(30, width * 0.24)
            : max(34, width * 0.26)
        // 播放标中心 = 媒体区中心：外层 ZStack 默认居中，
        // 媒体中心相对拍立得中心的纵移 = (pad − captionH)/2。
        let yOffset = (m.pad - m.captionH) / 2
        if staticRender {
            DiaryPlayBadge109(playing: false, size: size)
                .offset(y: yOffset)
                .allowsHitTesting(false)
        } else {
            Button {
                toggleVideo()
            } label: {
                DiaryPlayBadge109(
                    playing: videoBox?.playing ?? false, size: size)
            }
            .buttonStyle(.plain)
            .offset(y: yOffset)
        }
    }

    private func toggleVideo() {
        if videoBox == nil {
            videoBox = DiaryVideoPlayerBox109(
                url: DiaryPhotoMedia109.url(for: photo.mediaName))
        }
        videoBox?.toggle()
    }

    @ViewBuilder
    private func captionBand(_ m: DiaryPolaroidMetrics109) -> some View {
        let fontSize = max(11, width * 0.082)
        Group {
            if editable {
                TextField("", text: Binding(
                    get: { photo.caption },
                    set: { onCaptionChange?($0) }),
                          prompt: selected
                            ? Text("写一句题注…")
                                .foregroundColor(Self.captionInk.opacity(0.35))
                            : nil)
                    .font(DiaryBodyFont102.font(name: fontName, size: fontSize))
                    .foregroundColor(Self.captionInk)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .submitLabel(.done)
            } else if !photo.caption.isEmpty {
                Text(photo.caption)
                    .font(DiaryBodyFont102.font(name: fontName, size: fontSize))
                    .foregroundColor(Self.captionInk)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(width: m.mediaW, height: m.captionH)
    }
}

// MARK: - 相册选择（PHPicker）与导入

/// 系统相册选择器：图片＋视频、多选不限（样板 accept=
/// "image/*,video/*" multiple 的原生等价）。
struct DiaryPhotoPicker109: UIViewControllerRepresentable {
    var onPick: ([PHPickerResult]) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .any(of: [.images, .videos])
        config.selectionLimit = 0
        config.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: PHPickerViewController,
                                context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPick: ([PHPickerResult]) -> Void
        init(onPick: @escaping ([PHPickerResult]) -> Void) { self.onPick = onPick }
        func picker(_ picker: PHPickerViewController,
                    didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            onPick(results)
        }
    }
}

/// 导入产物（落点参数由编辑器按 PHOTO_SLOTS 赋予）。
struct DiaryImportedMedia109 {
    var mediaName: String
    var posterName: String?
    var isVideo: Bool
    var aspect: Double
}

/// 相册结果 → 沙盒媒体：图片转 JPEG 存仓（宽高比取图
/// 本体）；视频同步拷贝原文件（临时文件回调后即失效）、
/// AVAssetImageGenerator 取首帧作封面、宽高比取轨道
/// 自然尺寸（含方向变换）。全程后台队列，完成回主线程，
/// 保持选择顺序，单项失败跳过不连累其余（样板口径）。
enum DiaryPhotoImport109 {

    static func process(_ results: [PHPickerResult],
                        completion: @escaping ([DiaryImportedMedia109]) -> Void) {
        guard !results.isEmpty else { completion([]); return }
        let group = DispatchGroup()
        var slots = [DiaryImportedMedia109?](repeating: nil, count: results.count)
        let lock = NSLock()
        for (index, result) in results.enumerated() {
            let provider = result.itemProvider
            if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                group.enter()
                provider.loadFileRepresentation(
                    forTypeIdentifier: UTType.movie.identifier) { tempURL, _ in
                    defer { group.leave() }
                    guard let tempURL,
                          let mediaName = DiaryPhotoMedia109.saveVideoCopy(from: tempURL)
                    else { return }
                    let asset = AVAsset(url: DiaryPhotoMedia109.url(for: mediaName))
                    let aspect = videoAspect(asset)
                    var posterName: String?
                    if let frame = videoPoster(asset) {
                        posterName = DiaryPhotoMedia109.saveImage(frame)
                    }
                    lock.lock()
                    slots[index] = DiaryImportedMedia109(
                        mediaName: mediaName, posterName: posterName,
                        isVideo: true, aspect: aspect)
                    lock.unlock()
                }
            } else if provider.canLoadObject(ofClass: UIImage.self) {
                group.enter()
                provider.loadObject(ofClass: UIImage.self) { object, _ in
                    defer { group.leave() }
                    guard let image = object as? UIImage,
                          let mediaName = DiaryPhotoMedia109.saveImage(image)
                    else { return }
                    let aspect = image.size.height > 0
                        ? Double(image.size.width / image.size.height)
                        : 4.0 / 3.0
                    lock.lock()
                    slots[index] = DiaryImportedMedia109(
                        mediaName: mediaName, posterName: nil,
                        isVideo: false, aspect: aspect)
                    lock.unlock()
                }
            }
        }
        group.notify(queue: .main) {
            completion(slots.compactMap { $0 })
        }
    }

    private static func videoAspect(_ asset: AVAsset) -> Double {
        guard let track = asset.tracks(withMediaType: .video).first,
              track.naturalSize.height != 0 else { return 16.0 / 9.0 }
        let size = track.naturalSize.applying(track.preferredTransform)
        let w = abs(size.width), h = abs(size.height)
        return h > 0 ? Double(w / h) : 16.0 / 9.0
    }

    private static func videoPoster(_ asset: AVAsset) -> UIImage? {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 720)
        guard let cg = try? generator.copyCGImage(
            at: CMTime(seconds: 0, preferredTimescale: 600),
            actualTime: nil) else { return nil }
        return UIImage(cgImage: cg)
    }
}
