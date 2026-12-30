import AppKit
import SwiftUI
import ApplicationServices
import Carbon

private let circleHotKeySignature: OSType = 0x4E434952

private func circleHotKeyHandler(_ next: EventHandlerCallRef?, _ event: EventRef?, _ data: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event, let data else { return OSStatus(eventNotHandledErr) }
    var id = EventHotKeyID()
    let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                   nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
    guard result == noErr, id.signature == circleHotKeySignature, id.id == 1 else { return OSStatus(eventNotHandledErr) }
    let controller = Unmanaged<CircleWalkController>.fromOpaque(data).takeUnretainedValue()
    Task { @MainActor in controller.stop("Stopped with shortcut.") }
    return noErr
}

@MainActor
final class CircleWalkController: NSObject, ObservableObject {
    enum Phase { case idle, armed, walking }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var message = "Ready to arm."
    @Published private(set) var clock = ""
    @Published private(set) var shortcutAvailable = false
    var permissionGranted: Bool { AXIsProcessTrusted() && CGPreflightPostEventAccess() }
    var active: Bool { phase != .idle }

    private var timer: Timer?
    private var armedAt: TimeInterval = 0
    private var startedAt: TimeInterval = 0
    private var preferences = CircleWalkPreferences()
    private var targetPID: pid_t?
    private var awake: NSObjectProtocol?
    private var held = Set<UInt16>()
    private var source: CGEventSource?
    private var statusItem: NSStatusItem?
    private var statusLabel: NSMenuItem?
    private var hotKey: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.checkFocus() }
        })
        observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.stop("Stopped before sleep.") }
        })
    }
    func requestPermission() {
        if !permissionGranted, let id = Bundle.main.bundleIdentifier {
            // A permission given to an older or differently signed Nova looks on but does nothing, so clear it before asking.
            let reset = Process(); reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            reset.arguments = ["reset", "Accessibility", id]
            if (try? reset.run()) != nil { reset.waitUntilExit() }
        }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        message = permissionGranted ? "Accessibility is ready." : "Turn Nova on in System Settings → Privacy & Security → Accessibility."
    }
    func arm(_ prefs: CircleWalkPreferences) {
        guard !active else { return }
        guard permissionGranted else {
            message = "Press Request Accessibility permission, then turn Nova on."
            return
        }
        guard let source = CGEventSource(stateID: .privateState) else {
            message = "Could not create the keyboard event source."; return
        }
        self.source = source
        preferences = prefs
        armedAt = ProcessInfo.processInfo.systemUptime
        phase = .armed; clock = "0:30"
        message = "Switch to the Roblox game window within 30 seconds."
        // Keeps the Mac and its screen awake, or a long walk would end when they go to sleep.
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Circle walk")
        installControls()
        let tick = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        timer = tick
        RunLoop.main.add(tick, forMode: .common)
        self.tick()
    }
    private var foregroundRoblox: pid_t? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier == "com.roblox.RobloxPlayer", !app.isTerminated else { return nil }
        return app.processIdentifier
    }
    private func checkFocus() {
        guard phase == .walking else { return }
        if foregroundRoblox != targetPID { stop("Stopped because Roblox lost focus.") }
    }
    private func tick() {
        guard active else { return }
        guard permissionGranted else { stop("Accessibility permission is no longer available."); return }
        let now = ProcessInfo.processInfo.systemUptime
        if phase == .armed {
            if let pid = foregroundRoblox {
                targetPID = pid; startedAt = now; phase = .walking
                message = "Circle walk is running."
            } else {
                let left = max(0, Int(ceil(30 - (now - armedAt))))
                show(String(format: "0:%02d", left))
                if left == 0 { stop("Start window expired.") }
                updateStatus()
                return
            }
        }
        guard let pid = targetPID, foregroundRoblox == pid else {
            stop("Stopped because Roblox lost focus."); return
        }
        let elapsed = now - startedAt
        guard elapsed < preferences.duration else { stop("Timer finished."); return }
        let desired = CircleWalkPath.keys(elapsed: elapsed, stepDuration: preferences.speed.stepDuration)
        let changes = CircleWalkPath.changes(from: held, to: desired)
        for key in changes.up {
            guard post(key, down: false, pid: pid) else { stop("Could not release a key."); return }
            held.remove(key)
        }
        for key in changes.down {
            guard post(key, down: true, pid: pid) else { stop("Could not send a key."); return }
            held.insert(key)
        }
        show(preferences.clock(at: elapsed))
        updateStatus()
    }
    private func show(_ time: String) { if clock != time { clock = time } }
    private func post(_ key: UInt16, down: Bool, pid: pid_t) -> Bool {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(key), keyDown: down) else { return false }
        event.postToPid(pid)
        return true
    }
    func stop(_ reason: String = "Circle walk stopped.") {
        guard active else { return }
        timer?.invalidate(); timer = nil
        if let pid = targetPID {
            for key in held { _ = post(key, down: false, pid: pid) }
        }
        held.removeAll(); targetPID = nil; source = nil
        phase = .idle; clock = ""; message = reason
        if let awake { ProcessInfo.processInfo.endActivity(awake) }; awake = nil
        removeControls()
    }
    private func installControls() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let handlerResult = InstallEventHandler(GetApplicationEventTarget(), circleHotKeyHandler, 1, &eventType,
                                                 Unmanaged.passUnretained(self).toOpaque(), &hotKeyHandler)
        if handlerResult == noErr {
            let id = EventHotKeyID(signature: circleHotKeySignature, id: 1)
            shortcutAvailable = RegisterEventHotKey(7, UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKey) == noErr
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "arrow.trianglehead.clockwise", accessibilityDescription: "Nova circle walk")
        item.button?.toolTip = "Nova circle walk"
        let menu = NSMenu()
        let label = NSMenuItem(title: "Circle walk", action: nil, keyEquivalent: "")
        label.isEnabled = false; menu.addItem(label); statusLabel = label
        let stopItem = NSMenuItem(title: "Stop circle walk", action: #selector(stopFromMenu), keyEquivalent: "")
        stopItem.target = self; menu.addItem(stopItem)
        item.menu = menu; statusItem = item
        updateStatus()
    }
    private func updateStatus() {
        let label = phase == .armed ? "Waiting for Roblox" : "Walking"
        let title = "\(label) · \(clock)"
        if statusLabel?.title != title { statusLabel?.title = title }
    }
    @objc private func stopFromMenu() { stop() }
    private func removeControls() {
        if let hotKey { UnregisterEventHotKey(hotKey) }; hotKey = nil
        if let hotKeyHandler { RemoveEventHandler(hotKeyHandler) }; hotKeyHandler = nil
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }; statusItem = nil
        statusLabel = nil; shortcutAvailable = false
    }
}

struct CircleWalkView: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View { CircleWalkControls(controller: store.circleWalk) }
}
private struct CircleWalkControls: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var controller: CircleWalkController
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Panel {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Circle walk", systemImage: "arrow.trianglehead.clockwise").font(store.font(21, .bold))
                        Text("Walk a repeating loop using the standard WASD controls while the Roblox game is focused.")
                            .font(store.font(13)).foregroundStyle(.white.opacity(0.74))
                        Picker("Walking speed", selection: store.circleBinding(\.speed)) {
                            ForEach(CircleWalkSpeed.allCases) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented).disabled(controller.active)
                        Picker("Stop after", selection: store.circleBinding(\.minutes)) {
                            ForEach([1, 3, 5, 10, 15], id: \.self) { Text("\($0) min").tag($0) }
                            Text("Until turned off").tag(0)
                        }.disabled(controller.active)
                        HStack {
                            if controller.active {
                                NovaButton(title: "Stop circle walk", icon: "stop.fill", primary: true) { controller.stop() }
                            } else {
                                NovaButton(title: "Arm circle walk", icon: "play.fill", primary: true) { controller.arm(store.circlePreferences) }
                            }
                            if controller.active {
                                Text(controller.clock).font(store.font(13, .medium)).foregroundStyle(store.accent)
                            }
                        }
                        Text(controller.message).font(store.font(13)).foregroundStyle(store.accent)
                        Text("After arming, switch to the Roblox game within 30 seconds. Stop from the menu bar or use Control–Option–X when the shortcut is available. Switching away from Roblox stops the walk. Your Mac stays awake while it runs.")
                            .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                        if controller.active && !controller.shortcutAvailable {
                            Text("The global shortcut is unavailable. Use the menu bar stop control.")
                                .font(store.font(12)).foregroundStyle(store.accent)
                        }
                    }
                }
                Panel {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Accessibility permission", systemImage: "lock.shield").font(store.font(18, .bold))
                        Text("macOS requires permission for Nova to send movement keys. Use the button to open the permission prompt, then enable Nova in System Settings.")
                            .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                        NovaButton(title: "Request Accessibility permission", icon: "gearshape") { controller.requestPermission() }
                    }
                }
                Panel {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Before you start", systemImage: "info.circle").font(store.font(18, .bold))
                        Text("Close chat and menus, and keep the camera steady. The path depends on the game's controls and obstacles. Roblox can still disconnect idle players. Check the experience rules before using automation, as it may put your account at risk.")
                            .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                    }
                }
            }.padding(28)
        }
    }
}

struct CircleWalkHUDControl: View {
    @EnvironmentObject var store: LauncherStore
    var body: some View { CircleWalkHUDButtons(controller: store.circleWalk) }
}
private struct CircleWalkHUDButtons: View {
    @EnvironmentObject var store: LauncherStore
    @ObservedObject var controller: CircleWalkController
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            NovaButton(title: controller.active ? "Stop circle walk" : "Arm circle walk", icon: "arrow.trianglehead.clockwise") {
                if controller.active { controller.stop() } else { controller.arm(store.circlePreferences) }
            }
            Text(controller.message).font(store.font(11)).foregroundStyle(.white.opacity(0.74))
            NovaButton(title: "AFK settings", icon: "slider.horizontal.3") { store.gameOverlay.openSettings(.circle) }
        }
    }
}
