import AppKit

extension Crosshair {
    /// The crosshair in the middle of a clear square. `scale` is 2 on sharp screens.
    func image(side: Int = 64, scale: CGFloat = 1) -> CGImage? {
        let pixels = Int(CGFloat(side) * scale)
        guard let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.translateBy(x: CGFloat(pixels) / 2, y: CGFloat(pixels) / 2); c.scaleBy(x: scale, y: scale)
        let edge: CGFloat = outline ? 1 : 0, r = min(CGFloat(size), CGFloat(side) - 2 * edge) / 2, t = min(CGFloat(thickness), r)
        let (lines, solid) = paths(r, t)
        let n = UInt32((HexColor.normalize(color) ?? "#FFFFFF").dropFirst(), radix: 16) ?? 0xFFFFFF
        let tint = CGColor(srgbRed: CGFloat(n >> 16 & 255) / 255, green: CGFloat(n >> 8 & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1)
        func draw(_ color: CGColor, grow: CGFloat) {
            c.setStrokeColor(color); c.setFillColor(color); c.setLineJoin(.miter)
            c.setLineCap(.butt); c.addPath(lines.copy(strokingWithWidth: t + grow * 2, lineCap: .butt, lineJoin: .miter, miterLimit: 4)); c.fillPath()
            c.addPath(solid); c.fillPath()
            if grow > 0 { c.addPath(solid); c.setLineWidth(grow * 2); c.strokePath() }
        }
        if outline { draw(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.85), grow: edge) }
        draw(tint, grow: 0)
        return c.makeImage()
    }
    var png: Data? { image().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) } }

    /// Lines get the chosen thickness. Solid parts are filled. `r` is how far the whole thing reaches.
    private func paths(_ r: CGFloat, _ t: CGFloat) -> (CGPath, CGPath) {
        let lines = CGMutablePath(), solid = CGMutablePath(), i = r - t / 2 // Rings and boxes stay inside the size.
        func line(_ points: (CGFloat, CGFloat)..., close: Bool = false) {
            lines.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) }); if close { lines.closeSubpath() }
        }
        func ring(_ q: CGFloat) { lines.addEllipse(in: CGRect(x: -q, y: -q, width: q * 2, height: q * 2)) }
        func dot(_ q: CGFloat) { solid.addEllipse(in: CGRect(x: -q, y: -q, width: q * 2, height: q * 2)) }
        func arms(from g: CGFloat, to e: CGFloat, top: Bool = true) {
            line((g, 0), (e, 0)); line((-g, 0), (-e, 0)); line((0, -g), (0, -e)); if top { line((0, g), (0, e)) }
        }
        func shape(_ count: Int, _ radius: (Int) -> CGFloat) -> [CGPoint] {
            (0..<count).map { let a = CGFloat.pi / 2 + CGFloat($0) * 2 * .pi / CGFloat(count); return CGPoint(x: cos(a) * radius($0), y: sin(a) * radius($0)) }
        }
        switch self.shape {
        case .cross: line((-r, 0), (r, 0)); line((0, -r), (0, r))
        case .gap: arms(from: r * 0.36, to: r)
        case .gapDot: arms(from: r * 0.45, to: r); dot(max(1, t * 0.75))
        case .dot: dot(r * 0.4)
        case .circle: ring(i)
        case .circleDot: ring(i); dot(max(1.5, t))
        case .scope: ring(r * 0.68); arms(from: r * 0.40, to: r)
        case .tee: arms(from: r * 0.30, to: r, top: false)
        case .ex: let e = r * 0.75, g = r * 0.25; line((g, g), (e, e)); line((-g, g), (-e, e)); line((g, -g), (e, -e)); line((-g, -g), (-e, -e))
        case .chevron: line((-r * 0.75, -r * 0.75), (0, 0), (r * 0.75, -r * 0.75))
        case .square: line((-i, -i), (i, -i), (i, i), (-i, i), close: true); dot(max(1, t * 0.75))
        case .corners: let g = i * 0.45; line((-i, g), (-i, i), (-g, i)); line((g, i), (i, i), (i, g)); line((i, -g), (i, -i), (g, -i)); line((-g, -i), (-i, -i), (-i, -g)); dot(max(1, t * 0.75))
        case .diamond: line((0, i), (i, 0), (0, -i), (-i, 0), close: true); dot(max(1, t * 0.75))
        case .triangle: lines.addLines(between: shape(3) { _ in i }); lines.closeSubpath(); dot(max(1, t * 0.75))
        case .star: solid.addLines(between: shape(10) { $0 % 2 == 0 ? r : r * 0.42 }); solid.closeSubpath()
        case .heart:
            solid.move(to: CGPoint(x: 0, y: -r * 0.85))
            solid.addCurve(to: CGPoint(x: 0, y: r * 0.45), control1: CGPoint(x: -r * 1.55, y: r * 0.25), control2: CGPoint(x: -r * 0.6, y: r * 1.25))
            solid.addCurve(to: CGPoint(x: 0, y: -r * 0.85), control1: CGPoint(x: r * 0.6, y: r * 1.25), control2: CGPoint(x: r * 1.55, y: r * 0.25))
        }
        return (lines, solid)
    }
}
