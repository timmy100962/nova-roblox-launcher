import AppKit
import CoreGraphics

let side = 1024
let space = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: r, green: g, blue: b, alpha: a)
}
func gradient(_ colors: [CGColor], _ from: CGPoint, _ to: CGPoint) {
    let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}
let box = CGRect(x: 42, y: 42, width: 940, height: 940)
let outline = CGPath(roundedRect: box, cornerWidth: 225, cornerHeight: 225, transform: nil)
ctx.saveGState()
ctx.addPath(outline); ctx.clip()
gradient([c(0.16,0.12,0.31),c(0.055,0.07,0.15),c(0.035,0.05,0.10)], CGPoint(x: 160,y: 950),CGPoint(x: 830,y: 100))
let glow = CGGradient(colorsSpace: space, colors: [c(0.49,0.30,1,0.36),c(0.20,0.70,0.90,0)] as CFArray, locations: [0,1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 650,y: 675), startRadius: 0, endCenter: CGPoint(x: 650,y: 675), endRadius: 490, options: [])
for i in 0..<28 {
    let x = CGFloat((i*157+87)%850+90), y = CGFloat((i*239+25)%850+90)
    ctx.setFillColor(c(0.66,0.77,1,0.35))
    ctx.fillEllipse(in: CGRect(x: x,y: y,width: 3,height: 3))
}
ctx.saveGState()
ctx.translateBy(x: 510,y: 510); ctx.rotate(by: -0.32)
for i in 0..<3 {
    let w = CGFloat(730+i*48), h = CGFloat(245+i*25)
    ctx.setStrokeColor(c(0.45,0.59,1,CGFloat(0.23-Double(i)*0.045)))
    ctx.setLineWidth(3)
    ctx.strokeEllipse(in: CGRect(x: -w/2,y: -h/2,width: w,height: h))
}
ctx.restoreGState()
let polys: [[CGPoint]] = [
    [CGPoint(x: 230,y: 270),CGPoint(x: 388,y: 270),CGPoint(x: 514,y: 718),CGPoint(x: 363,y: 718)],
    [CGPoint(x: 363,y: 718),CGPoint(x: 530,y: 718),CGPoint(x: 765,y: 370),CGPoint(x: 604,y: 370)],
    [CGPoint(x: 604,y: 370),CGPoint(x: 765,y: 370),CGPoint(x: 885,y: 838),CGPoint(x: 724,y: 838)]
]
let mark = CGMutablePath()
for poly in polys {
    mark.addLines(between: poly); mark.closeSubpath()
}
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 28, color: c(0.53,0.37,1,0.7))
ctx.addPath(mark); ctx.setFillColor(c(0.65,0.50,1)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(mark); ctx.clip()
gradient([c(0.94,0.95,1),c(0.27,0.88,0.94),c(0.62,0.41,1)],CGPoint(x: 340,y: 800),CGPoint(x: 820,y: 260))
ctx.restoreGState()
ctx.restoreGState()
ctx.addPath(outline); ctx.setStrokeColor(c(0.56,0.53,0.91,0.60)); ctx.setLineWidth(5); ctx.strokePath()
let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
