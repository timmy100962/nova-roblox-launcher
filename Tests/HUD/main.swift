import AppKit
import SwiftUI

// Every spot on the closed HUD's arrow has to open it. Its border once swallowed clicks on the middle row.
MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.accessory)
    let store = LauncherStore(), hud = store.gameOverlay, size = CGSize(width: 156, height: 42)
    let panel = NSPanel(contentRect: CGRect(origin: CGPoint(x: -3000, y: 100), size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    hud.expanded = false
    panel.contentView = NSHostingView(rootView: GameHUDPanel(controller: hud).environmentObject(store))
    panel.orderFrontRegardless()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    var dead: [CGFloat] = []
    for y in stride(from: CGFloat(4), through: 38, by: 1) {
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            panel.sendEvent(NSEvent.mouseEvent(with: kind, location: CGPoint(x: 135, y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        if !hud.expanded { dead.append(y) }
        hud.expanded = false
        panel.setContentSize(size)
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    guard dead.isEmpty else { fatalError("The HUD arrow ignores clicks at \(dead)") }
    print("Passed HUD arrow checks.")
}
