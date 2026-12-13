#if STORE_EDITION
import UIKit
import PhotosUI
import ImageIO

enum StoreLikedCover {
    static let changed = Notification.Name("StoreLikedCoverChanged")
    static let url = URL.documentsDirectory.appendingPathComponent("liked-cover.jpg")
    static var image = UIImage(contentsOfFile: url.path) ?? fallback
    static let fallback: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512), format: format).image { renderer in
            let c = renderer.cgContext
            let colors = [UIColor.systemOrange.cgColor, UIColor.systemPink.cgColor, UIColor.systemIndigo.cgColor]
            if let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil) {
                c.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 512, y: 512), options: [])
            }
            UIImage(systemName: "heart.fill")?.withTintColor(.white, renderingMode: .alwaysOriginal)
                .draw(in: CGRect(x: 146, y: 140, width: 220, height: 196))
        }
    }()
}

extension StorePlaylistPageViewController: PHPickerViewControllerDelegate {
    func chooseLikedCover() {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        results.first?.itemProvider.loadFileRepresentation(forTypeIdentifier: "public.image") { [weak self] url, _ in
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1024
            ]
            if let url, let src = CGImageSourceCreateWithURL(url as CFURL, nil),
               let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary),
               let data = UIImage(cgImage: cg).jpegData(compressionQuality: 0.88),
               (try? data.write(to: StoreLikedCover.url, options: .atomic)) != nil {
                DispatchQueue.main.async {
                    StoreLikedCover.image = UIImage(cgImage: cg)
                    NotificationCenter.default.post(name: StoreLikedCover.changed, object: nil)
                }
            } else {
                DispatchQueue.main.async {
                    let alert = UIAlertController(title: "封面保存失败", message: "请换一张图片重试", preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "好", style: .default))
                    self?.present(alert, animated: true)
                }
            }
        }
    }
}
#endif
