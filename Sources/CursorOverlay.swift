import AppKit
import SwiftUI

/// Pointer decoration is confined to this window.
struct CursorOverlay: NSViewRepresentable {
    var theme: LauncherTheme
    func makeNSView(context: Context) -> CursorTrackingView { CursorTrackingView() }
    func updateNSView(_ view: CursorTrackingView, context: Context) { view.configure(theme) }
    static func dismantleNSView(_ view: CursorTrackingView, coordinator: ()) { view.stop() }
}

final class CursorTrackingView: NSView {
    private var theme = LauncherTheme()
    private var monitor: Any?
    private var timer: Timer?
    private var tracking: NSTrackingArea?
    private var cursor: NSCursor?
    private var lastHue = -1.0
    private var inside = false
    private var trail: [(CGPoint, TimeInterval)] = []
    private var ripples: [(CGPoint, TimeInterval)] = []
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(_ newTheme: LauncherTheme) {
        guard theme != newTheme else { return }
        theme = newTheme
        cursor = nil; lastHue = -1
        if !theme.cursorEnabled { trail.removeAll(); ripples.removeAll(); if inside { NSCursor.arrow.set() } }
        else if inside { applyCursor() }
        needsDisplay = true
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard let window else { return }
        window.acceptsMouseMovedEvents = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.handle(event)
            return event
        }
        let t = Timer(timeInterval: 1.0/30, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common); timer = t
        NotificationCenter.default.addObserver(self, selector: #selector(windowLostKey), name: NSWindow.didResignKeyNotification, object: window)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area); tracking = area
    }
    override func mouseEntered(with event: NSEvent) { inside = true; applyCursor() }
    override func mouseExited(with event: NSEvent) { resetPointer() }
    @objc private func windowLostKey() { resetPointer() }
    private func resetPointer() {
        if inside && theme.cursorEnabled { NSCursor.arrow.set() }
        inside = false; trail.removeAll(); ripples.removeAll(); needsDisplay = true
    }
    func stop() {
        resetPointer()
        if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil
        timer?.invalidate(); timer = nil
        NotificationCenter.default.removeObserver(self)
    }
    deinit { timer?.invalidate(); if let monitor { NSEvent.removeMonitor(monitor) }; NotificationCenter.default.removeObserver(self) }
    private func handle(_ event: NSEvent) {
        guard let window, event.window === window, window.isKeyWindow else { return }
        let p = convert(event.locationInWindow, from: nil)
        guard bounds.contains(p) else { if inside { resetPointer() }; return }
        inside = true
        guard theme.cursorEnabled else { return }
        applyCursor()
        guard !theme.lowPower else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if theme.cursorTrail { trail.append((p, now)); if trail.count > 18 { trail.removeFirst(trail.count - 18) } }
        if theme.clickRipples && (event.type == .leftMouseDown || event.type == .rightMouseDown) {
            ripples.append((p, now)); if ripples.count > 5 { ripples.removeFirst() }
        }
        needsDisplay = true
    }
    private func tick() {
        guard !trail.isEmpty || !ripples.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        trail.removeAll { now - $0.1 > 0.35 }
        ripples.removeAll { now - $0.1 > 0.65 }
        needsDisplay = true
    }
    private func color(_ hex: String) -> NSColor {
        let n = UInt32((HexColor.normalize(hex) ?? "#9B7BFF").dropFirst(), radix: 16) ?? 0
        return NSColor(srgbRed: CGFloat((n >> 16) & 255)/255, green: CGFloat((n >> 8) & 255)/255, blue: CGFloat(n & 255)/255, alpha: 1)
    }
    private func applyCursor() {
        guard theme.cursorEnabled else { return }
        let hue = theme.rainbowCursor ? floor(ProcessInfo.processInfo.systemUptime * 2).truncatingRemainder(dividingBy: 12)/12 : -1
        if cursor == nil || hue != lastHue {
            let size = CGFloat(min(64, max(16, theme.cursorSize)))
            let tint = hue >= 0 ? NSColor(calibratedHue: hue, saturation: 0.75, brightness: 1, alpha: 1) : color(theme.accent)
            let image: NSImage
            if theme.cursorStyle == .custom, let data = theme.cursorImage, let source = NSImage(data: data) {
                image = NSImage(size: NSSize(width: size, height: size), flipped: true) { r in
                    source.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                    return true
                }
            } else {
                let style = theme.cursorStyle
                image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
                    let p = NSBezierPath()
                    func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x * size, y: y * size) }
                    if style == .crosshair {
                        p.move(to: point(0.5,0.08)); p.line(to: point(0.5,0.92))
                        p.move(to: point(0.08,0.5)); p.line(to: point(0.92,0.5))
                        p.appendOval(in: NSRect(x: size*0.24, y: size*0.24, width: size*0.52, height: size*0.52))
                        tint.setStroke(); p.lineWidth = max(2, size*0.075); p.stroke()
                    } else {
                        let points: [(CGFloat,CGFloat)] = style == .diamond
                            ? [(0.5,0.06),(0.94,0.5),(0.5,0.94),(0.06,0.5)]
                            : [(0.09,0.06),(0.15,0.85),(0.37,0.63),(0.56,0.94),(0.72,0.85),(0.53,0.56),(0.88,0.52)]
                        p.move(to: point(points[0].0,points[0].1))
                        for q in points.dropFirst() { p.line(to: point(q.0,q.1)) }
                        p.close(); tint.setFill(); p.fill()
                        NSColor.white.setStroke(); p.lineWidth = max(1, size*0.045); p.stroke()
                    }
                    return true
                }
            }
            let centered = theme.cursorStyle == .crosshair || theme.cursorStyle == .diamond
            let x = centered ? size/2 : CGFloat(theme.hotspotX)*size
            let y = centered ? size/2 : CGFloat(theme.hotspotY)*size
            cursor = NSCursor(image: image, hotSpot: NSPoint(x: min(size-1,max(0,x)), y: min(size-1,max(0,y))))
            lastHue = hue
        }
        cursor?.set()
    }
    override func draw(_ dirtyRect: NSRect) {
        guard theme.cursorEnabled, !theme.lowPower else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let tint = color(theme.secondary)
        for (p,t) in trail {
            let life = max(0, 1-(now-t)/0.35)
            guard life > 0 else { continue }
            let d = CGFloat(3 + 7*life)
            tint.withAlphaComponent(CGFloat(life)*0.55).setFill()
            NSBezierPath(ovalIn: NSRect(x: p.x-d/2,y: p.y-d/2,width: d,height: d)).fill()
        }
        for (p,t) in ripples {
            let progress = max(0,min(1,(now-t)/0.65))
            let r = CGFloat(4 + progress*34)
            tint.withAlphaComponent(CGFloat(1-progress)*0.85).setStroke()
            let ring = NSBezierPath(ovalIn: NSRect(x: p.x-r,y: p.y-r,width: 2*r,height: 2*r))
            ring.lineWidth = 2; ring.stroke()
        }
    }
}
