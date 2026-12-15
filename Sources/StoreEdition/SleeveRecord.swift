#if STORE_EDITION
import UIKit

/// The highlight belongs to the room. Only the pressed surface turns.
final class SleeveRecord: UIView {
    private let surface = UIImageView()
    private let reflection = CAGradientLayer()
    private var generation = 0

    override init(frame: CGRect) {
        super.init(frame:frame)
        backgroundColor = .darkGray
        clipsToBounds = true
        addSubview(surface)
        reflection.type = .conic
        reflection.startPoint = CGPoint(x:0.5,y:0.5)
        reflection.endPoint = CGPoint(x:0.57,y:1)
        layer.addSublayer(reflection)
        layer.borderWidth = 1
        layer.borderColor = UIColor.white.withAlphaComponent(0.6).cgColor
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.width/2
        surface.bounds = bounds
        surface.center = CGPoint(x:bounds.midX,y:bounds.midY)
        reflection.frame = bounds
    }

    func rotate(_ active: Bool) {
        let motor = surface.layer
        if active && !UIAccessibility.isReduceMotionEnabled {
            guard motor.animation(forKey:"spin") == nil else { return }
            let spin = CABasicAnimation(keyPath:"transform.rotation.z")
            spin.byValue = Double.pi * 2
            spin.duration = 20
            spin.repeatCount = .infinity
            spin.timingFunction = CAMediaTimingFunction(name:.linear)
            motor.add(spin,forKey:"spin")
        } else if motor.animation(forKey:"spin") != nil {
            motor.transform = motor.presentation()?.transform ?? motor.transform
            motor.removeAnimation(forKey:"spin")
        }
    }

    func configure(_ image: UIImage, cd: Bool, title: String, artist: String) {
        generation += 1
        let ticket = generation
        let sheen: [UIColor] = cd
            ? [.white,.systemOrange,.systemBlue,.white,.systemTeal,.systemPink,.white,.systemPurple,.white]
            : [.clear,.white,.clear,.black,.white,.clear,.clear,.white,.clear]
        reflection.colors = sheen.map { $0.withAlphaComponent($0 == .clear ? 0 : 0.32).cgColor }
        guard let cover = image.cgImage else { return }
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let texture = recordTexture(cover,cd:cd,title:title,artist:artist)
            DispatchQueue.main.async {
                guard let self, self.generation == ticket else { return }
                self.surface.image = texture
            }
        }
    }
}

private func recordTexture(_ cover: CGImage, cd: Bool, title: String, artist: String) -> UIImage {
    let space = CGColorSpaceCreateDeviceRGB()
    var pixels = [UInt8](repeating:0,count:64*64*4)
    pixels.withUnsafeMutableBytes { bytes in
        let bitmap = CGContext(data:bytes.baseAddress,width:64,height:64,bitsPerComponent:8,bytesPerRow:256,
                               space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
        bitmap?.interpolationQuality = .medium
        bitmap?.draw(cover,in:CGRect(x:0,y:0,width:64,height:64))
    }
    func brightness(_ i: Int) -> Int {
        3 * Int(pixels[i]) + 6 * Int(pixels[i+1]) + Int(pixels[i+2])
    }
    let order = stride(from:0,to:pixels.count,by:4).sorted { brightness($0) < brightness($1) }
    func tone(_ percentile: Int) -> UIColor {
        let offset = order.count * percentile / 100
        func mean(_ channel: Int) -> CGFloat {
            let sum = order[offset..<(offset+160)].reduce(0) { $0 + Int(pixels[$1+channel]) }
            return CGFloat(sum)/(160*255)
        }
        return UIColor(red:mean(0),green:mean(1),blue:mean(2),alpha:1)
    }
    let base = tone(32), accent = tone(74), light = tone(94)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size:CGSize(width:900,height:900),format:format).image { context in
        let g = context.cgContext
        g.translateBy(x:450,y:450)
        func ring(_ radius: CGFloat, _ color: UIColor, _ width: CGFloat = 0) {
            let rect = CGRect(x:-radius,y:-radius,width:2*radius,height:2*radius)
            if width > 0 {
                g.setStrokeColor(color.cgColor)
                g.setLineWidth(width)
                g.strokeEllipse(in:rect)
            } else {
                g.setFillColor(color.cgColor)
                g.fillEllipse(in:rect)
            }
        }
        ring(450,base)
        if cd {
            let palette = [base,light,UIColor(red:0.93,green:0.95,blue:0.99,alpha:1),accent,base]
            for i in 0..<720 {
                let stop = (i%240)/60
                let t = CGFloat(i%60)/60
                let a = palette[stop].cgColor.components!
                let b = palette[stop+1].cgColor.components!
                func mix(_ k: Int) -> CGFloat { a[k]*(1-t)+b[k]*t }
                g.setStrokeColor(red:mix(0),green:mix(1),blue:mix(2),alpha:1)
                g.setLineWidth(5)
                g.move(to:.zero)
                g.addLine(to:CGPoint(x:450,y:0))
                g.strokePath()
                g.rotate(by:.pi/360)
            }
            ring(441,.white,4)
            ring(419,.gray,2)
            ring(410,UIColor.white.withAlphaComponent(0.5),5)
            ring(100,.lightGray)
            ring(96,UIColor(white:0.93,alpha:1))
            ring(84,.gray,2)
            ring(56,.darkGray)
            ring(52,.lightGray)
            return
        }
        ring(449,light.withAlphaComponent(0.5))
        var seed = UInt32(brightness(order[1310])+1)
        func random() -> CGFloat {
            seed = seed &* 1664525 &+ 1013904223
            return CGFloat(seed)/CGFloat(UInt32.max)
        }
        for i in 0..<94 {
            g.saveGState()
            g.rotate(by:random()*2 * .pi)
            let bend = (random()-0.5)*115
            let start = 75+random()*205
            let width = 4+pow(random(),3)*84
            let color = [accent,light,base,UIColor.white][i%4]
            for _ in 0..<48 {
                let y = (random()-0.5)*width
                g.move(to:CGPoint(x:start+random()*64,y:0))
                g.addCurve(to:CGPoint(x:360+random()*150,y:y*1.6+bend*0.64),
                           control1:CGPoint(x:235,y:y*0.3),control2:CGPoint(x:342,y:bend+y))
                g.setStrokeColor(color.withAlphaComponent(random()*0.24).cgColor)
                g.setLineWidth(0.35+random()*4)
                g.strokePath()
            }
            g.restoreGState()
        }
        for i in 0..<169 {
            let ink: UIColor = random() < 0.5 ? .white : .black
            ring(164+CGFloat(i)*1.67,ink.withAlphaComponent(0.18),0.3+random())
        }
        ring(443,.white,2)
        ring(154,.darkGray,4)
        ring(152,UIColor(red:0.98,green:0.97,blue:0.94,alpha:1))
        ring(143,base,1)
        func label(_ text: String, _ y: CGFloat, _ width: CGFloat, _ font: UIFont) {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.lineBreakMode = .byTruncatingTail
            (text as NSString).draw(in:CGRect(x:-width/2,y:y,width:width,height:font.lineHeight+3),
                                    withAttributes:[.font:font,.paragraphStyle:style,.foregroundColor:UIColor.black])
        }
        label(artist,-110,170,.italicSystemFont(ofSize:21))
        label(title.uppercased(),-68,240,.boldSystemFont(ofSize:27))
        label("SIDE A   •   33 ⅓ RPM",38,200,.boldSystemFont(ofSize:13))
        label("V I R E L A I",70,180,.systemFont(ofSize:12))
        ring(14,.gray)
        ring(10,.lightGray)
    }
}
#endif
