import AppKit
import ImageIO

enum RobloxLoadingArt {
    static func validImage(_ data: Data) -> Bool {
        guard data.count <= 8_000_000, let source = CGImageSourceCreateWithData(data as CFData,nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return false }
        return w > 0 && h > 0 && w <= 8192 && h <= 8192
    }
    private static func color(_ text: String?) -> CGColor {
        let hex = HexColor.normalize(text ?? "") ?? "#10121E"
        let n = UInt32(hex.dropFirst(),radix: 16) ?? 0
        return CGColor(red: CGFloat((n >> 16) & 255)/255,green: CGFloat((n >> 8) & 255)/255,
                       blue: CGFloat(n & 255)/255,alpha: 1)
    }
    static func render(_ profile: RobloxModProfile) throws -> Data {
        let image = try draw(profile.loadingStyle ?? .original,color: profile.loadingColor,second: profile.loadingAccent,
                             picture: profile.loadingImage,width: 648,height: 360)
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png,properties: [:]) else {
            throw RobloxModError.message("Could not encode loading artwork.")
        }
        return data
    }
    static func draw(_ style: RobloxLoadingStyle,color first: String?,second: String?,picture: Data?,width: Int,height: Int) throws -> CGImage {
        guard let ctx = CGContext(data: nil,width: width,height: height,bitsPerComponent: 8,
            bytesPerRow: width*4,space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw RobloxModError.message("Could not create loading artwork.")
        }
        ctx.setFillColor(color(first)); ctx.fill(CGRect(x: 0,y: 0,width: width,height: height))
        if style == .gradient {
            let colors = [color(first),color(second ?? "#34245A")] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),colors: colors,locations: [0,1]) {
                ctx.drawLinearGradient(gradient,start: CGPoint(x: 0,y: height),end: CGPoint(x: width,y: 0),options: [])
            }
        } else if style == .image {
            guard let picture, validImage(picture),
                  let source = CGImageSourceCreateWithData(picture as CFData,nil),
                  let image = CGImageSourceCreateImageAtIndex(source,0,nil) else {
                throw RobloxModError.message("Choose a valid loading image.")
            }
            let scale = max(CGFloat(width)/CGFloat(image.width),CGFloat(height)/CGFloat(image.height))
            let w = CGFloat(image.width)*scale, h = CGFloat(image.height)*scale
            ctx.interpolationQuality = .high
            ctx.draw(image,in: CGRect(x: (CGFloat(width)-w)/2,y: (CGFloat(height)-h)/2,width: w,height: h))
        }
        guard let image = ctx.makeImage() else { throw RobloxModError.message("Could not create loading artwork.") }
        return image
    }
}
