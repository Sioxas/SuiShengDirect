import UIKit
import CryptoKit
import ImageIO

enum Banner {
    // Blur in a small bitmap so the home-screen extension does not need a GPU context.
    static func backdrop(_ cover: UIImage?) -> UIImage? {
        let w = 112, h = 64
        guard let context = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let bytes = context.data?.assumingMemoryBound(to:UInt8.self) else { return nil }
        context.setFillColor(red:0.66,green:0.24,blue:0.17,alpha:1)
        context.fill(CGRect(x:0,y:0,width:w,height:h))
        if let source = cover?.cgImage {
            context.interpolationQuality = .high
            context.draw(source,in:CGRect(x:0,y:0,width:w,height:h))
        }
        var buffer = [Double](repeating:0,count:w*h)
        var temp = buffer
        let r = 13
        for c in 0..<3 {
            for i in buffer.indices { buffer[i] = Double(bytes[4*i+c]) }
            for _ in 0..<3 {
                for y in 0..<h {
                    for x in 0..<w {
                        var sum = 0.0
                        for k in -r...r { sum += buffer[y*w+min(w-1,max(0,x+k))] }
                        temp[y*w+x] = sum/Double(2*r+1)
                    }
                }
                for y in 0..<h {
                    for x in 0..<w {
                        var sum = 0.0
                        for k in -r...r { sum += temp[min(h-1,max(0,y+k))*w+x] }
                        buffer[y*w+x] = sum/Double(2*r+1)
                    }
                }
            }
            for i in buffer.indices { bytes[4*i+c] = UInt8(clamping:Int(buffer[i].rounded())) }
        }
        return context.makeImage().map { UIImage(cgImage:$0) }
    }

    static func render(_ song: ShelfSong) -> (id:String, jpeg:Data) {
        let name = Data((song.title + "\n" + song.artist + "\n" + song.device).utf8)
        let token = SHA256.hash(data:name + (song.cover ?? Data())).prefix(16).map { String(format:"%02x",$0) }.joined()
        let cover = song.cover.flatMap { ShelfSong.thumbnail($0, size:650) }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        fmt.preferredRange = .standard
        let canvas = CGRect(x:0,y:0,width:1920,height:1080)
        let wash = backdrop(cover)
        let image = UIGraphicsImageRenderer(bounds:canvas,format:fmt).jpegData(withCompressionQuality:0.84) { rendering in
            let c = rendering.cgContext
            c.interpolationQuality = .high
            wash?.draw(in:canvas)
            let shades = [UIColor.black.withAlphaComponent(0.54).cgColor, UIColor.black.withAlphaComponent(0.16).cgColor]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),colors:shades as CFArray,locations:[0,1]) {
                c.drawLinearGradient(gradient,start:.zero,end:CGPoint(x:1920,y:400),options:[.drawsAfterEndLocation])
            }
            c.saveGState()
            c.setBlendMode(.screen)
            for i in 0...36 {
                let f = CGFloat(i)/36
                let path = UIBezierPath()
                path.move(to:CGPoint(x:-60,y:670-120*f))
                path.addCurve(to:CGPoint(x:1990,y:345+126*f),
                              controlPoint1:CGPoint(x:520,y:880-310*f),
                              controlPoint2:CGPoint(x:850,y:320+398*f))
                path.lineWidth = i == 0 || i == 36 ? 2.5 : 5
                let alpha:CGFloat = i == 0 || i == 36 ? 0.45 : 0.017 + 0.038 * pow(abs(2*f-1),4)
                UIColor(white:1,alpha:alpha).setStroke()
                c.setShadow(offset:.zero,blur:16,color:UIColor.white.withAlphaComponent(0.55).cgColor)
                path.stroke()
            }
            c.restoreGState()
            let tile = CGRect(x:1110,y:126,width:565,height:565)
            let clipped = UIBezierPath(roundedRect:tile,cornerRadius:28)
            c.saveGState()
            c.setShadow(offset:CGSize(width:0,height:18),blur:46,color:UIColor(white:0,alpha:0.45).cgColor)
            UIColor(white:0.14,alpha:1).setFill()
            clipped.fill()
            c.restoreGState()
            c.saveGState()
            clipped.addClip()
            if let cover {
                let k = max(tile.width/cover.size.width,tile.height/cover.size.height)
                let w=cover.size.width*k, h=cover.size.height*k
                cover.draw(in:CGRect(x:tile.midX-w/2,y:tile.midY-h/2,width:w,height:h))
            } else {
                UIImage(systemName:"waveform")?.withTintColor(.white,renderingMode:.alwaysOriginal).draw(in:tile.insetBy(dx:142,dy:162))
            }
            c.restoreGState()
            let para = NSMutableParagraphStyle()
            para.lineBreakMode = .byTruncatingTail
            func label(_ text:String, y:CGFloat, size:CGFloat, weight:UIFont.Weight, alpha:CGFloat) {
                var font = UIFont.systemFont(ofSize:size,weight:weight)
                while font.pointSize > size*0.67 && (text as NSString).size(withAttributes:[.font:font]).width > 875 {
                    font = UIFont.systemFont(ofSize:font.pointSize-2,weight:weight)
                }
                c.setShadow(offset:CGSize(width:0,height:3),blur:12,color:UIColor(white:0,alpha:0.4).cgColor)
                (text as NSString).draw(in:CGRect(x:145,y:y,width:880,height:ceil(font.lineHeight)+2),
                    withAttributes:[.font:font,.foregroundColor:UIColor.white.withAlphaComponent(alpha),.paragraphStyle:para])
            }
            label(song.title,y:305,size:76,weight:.semibold,alpha:1)
            label(song.artist,y:420,size:44,weight:.medium,alpha:0.87)
        }
        return (token,image)
    }
}
