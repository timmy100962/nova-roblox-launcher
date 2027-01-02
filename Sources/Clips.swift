import SwiftUI
import AppKit
import AVFoundation
import Carbon
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Keeps the newest pieces of a video in memory, and throws the older ones away.
final class ClipBuffer: NSObject, AVAssetWriterDelegate, @unchecked Sendable {
    static let piece = 2.0
    private let lock = NSLock(), keep: Int; private var start: Data?, pieces: [Data] = []
    init(seconds: Double = 30) { keep = Int((seconds / Self.piece).rounded(.up)) + 1 }
    func assetWriter(_ writer: AVAssetWriter, didOutputSegmentData data: Data, segmentType: AVAssetSegmentType) {
        lock.withLock { if segmentType == .initialization { start = data } else { pieces.append(data); if pieces.count > keep { pieces.removeFirst() } } }
    }
    var count: Int { lock.withLock { pieces.count } }
    func video() -> Data? { lock.withLock { start.flatMap { pieces.isEmpty ? nil : pieces.reduce($0, +) } } }
    /// Writes a normal video that starts at zero and is at most `seconds` long.
    static func write(_ video: Data, seconds: Double = 30, to file: URL) async throws {
        let raw = FileManager.default.temporaryDirectory.appendingPathComponent("nova-\(UUID().uuidString).mp4"); try video.write(to: raw); defer { try? FileManager.default.removeItem(at: raw) }
        let asset = AVURLAsset(url: raw)
        guard let track = try await asset.loadTracks(withMediaType: .video).first, let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else { throw CocoaError(.fileReadCorruptFile) }
        let range = try await track.load(.timeRange), from = CMTimeMaximum(range.start, range.end - CMTime(seconds: seconds, preferredTimescale: 600))
        export.timeRange = CMTimeRange(start: from, end: range.end); export.outputURL = file; export.outputFileType = .mp4; export.shouldOptimizeForNetworkUse = true
        await export.export(); if export.status != .completed { throw export.error ?? CocoaError(.fileWriteUnknown) }
    }
}

/// Turns pictures and sound from macOS into video.
final class ClipRecorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let buffer = ClipBuffer(), work = DispatchQueue(label: "nova.clips", qos: .userInitiated), ended: () -> Void
    private let writer: AVAssetWriter, picture: AVAssetWriterInput, sound: AVAssetWriterInput; private var began = false
    init(width: Int, height: Int, ended: @escaping () -> Void) throws {
        self.ended = ended
        writer = AVAssetWriter(contentType: .mpeg4Movie); writer.outputFileTypeProfile = .mpeg4AppleHLS; writer.preferredOutputSegmentInterval = CMTime(seconds: ClipBuffer.piece, preferredTimescale: 600)
        picture = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: width * height * 5, AVVideoMaxKeyFrameIntervalDurationKey: ClipBuffer.piece]])
        sound = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 128_000])
        super.init()
        picture.expectsMediaDataInRealTime = true; sound.expectsMediaDataInRealTime = true; writer.add(picture); writer.add(sound); writer.delegate = buffer
    }
    func add(_ sample: CMSampleBuffer, sound isSound: Bool) {
        if !began {
            guard !isSound else { return }
            writer.initialSegmentStartTime = sample.presentationTimeStamp; guard writer.startWriting() else { return }
            writer.startSession(atSourceTime: sample.presentationTimeStamp); began = true
        }
        let input = isSound ? sound : picture
        if writer.status == .writing, input.isReadyForMoreMediaData { input.append(sample) }
    }
    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        if type == .screen {
            guard let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first, info[.status] as? Int == SCFrameStatus.complete.rawValue else { return }
        }
        add(sample, sound: type == .audio)
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) { ended() }
    func finish() { work.async { if self.began, self.writer.status == .writing { self.picture.markAsFinished(); self.sound.markAsFinished(); self.writer.finishWriting {} } } }
}

private let clipKeys: OSType = 0x4E434C50
private func clipHotKey(_ next: EventHandlerCallRef?, _ event: EventRef?, _ data: UnsafeMutableRawPointer?) -> OSStatus {
    var id = EventHotKeyID()
    guard let event, let data, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr, id.signature == clipKeys else { return OSStatus(eventNotHandledErr) }
    let clips = Unmanaged<ClipController>.fromOpaque(data).takeUnretainedValue()
    Task { @MainActor in if id.id == 1 { clips.save() } else { clips.screenshot() } }
    return noErr
}

@MainActor
final class ClipController: ObservableObject {
    @Published private(set) var message = ""
    private weak var store: LauncherStore?
    private var timer: Timer?, recorder: ClipRecorder?, stream: SCStream?, target: RobloxWindow?, again = Date.distantPast, keys: [EventHotKeyRef] = [], handler: EventHandlerRef?, saving = false
    init(store: LauncherStore) { self.store = store }
    static var folder: URL { FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0].appendingPathComponent("Nova", isDirectory: true) }
    func reveal() { try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true); NSWorkspace.shared.open(Self.folder) }
    private func allowed(_ ask: Bool) -> Bool {
        if CGPreflightScreenCaptureAccess() || (ask && CGRequestScreenCaptureAccess()) { return true }
        message = "Turn on Nova in System Settings → Privacy & Security → Screen & System Audio Recording, then quit and reopen Nova."; return false
    }
    func refresh(ask: Bool = false) {
        guard store?.extras.clips == true else { stop(); message = ""; return }
        guard allowed(ask) else { return }
        if timer == nil {
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
            timer = t; RunLoop.main.add(t, forMode: .common); listen()
        }
        message = "Ready. It records while Roblox is in front."
    }
    func stop() { timer?.invalidate(); timer = nil; end(); keys.forEach { UnregisterEventHotKey($0) }; keys = []; if let handler { RemoveEventHandler(handler) }; handler = nil }
    private func listen() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        guard InstallEventHandler(GetApplicationEventTarget(), clipHotKey, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr else { return }
        for (id, code) in [(1, 8), (2, 1)] { // C and S
            var key: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(code), UInt32(controlKey | optionKey), EventHotKeyID(signature: clipKeys, id: UInt32(id)), GetApplicationEventTarget(), 0, &key) == noErr, let key { keys.append(key) }
        }
    }
    private var roblox: RobloxWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == "com.roblox.RobloxPlayer" else { return nil }
        return RobloxWindow.largest(of: [app.processIdentifier])
    }
    private func end() { let s = stream, r = recorder; stream = nil; recorder = nil; target = nil; Task { try? await s?.stopCapture(); r?.finish() } }
    private func tick() {
        guard timer != nil, !saving else { return }
        guard let window = roblox else { return } // What was recorded stays ready when you switch to Nova to save it.
        if let target, target.id == window.id, target.bounds.size == window.bounds.size { return }
        guard Date() > again else { return }
        end(); target = window; again = Date().addingTimeInterval(3)
        Task { do { try await begin(window) } catch { if target?.id == window.id { end(); message = "Recording didn't start: \(error.localizedDescription)" } } }
    }
    private func begin(_ window: RobloxWindow) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let source = content.windows.first(where: { $0.windowID == window.id }) else { throw CocoaError(.fileNoSuchFile) }
        // shortcut: at most 1080 lines and 60 pictures a second, offer a choice if people want sharper clips or have slow Macs.
        let scale = min(2, 1080 / window.bounds.height), width = Int(window.bounds.width * scale) / 2 * 2, height = Int(window.bounds.height * scale) / 2 * 2
        let config = SCStreamConfiguration(); config.width = width; config.height = height; config.minimumFrameInterval = CMTime(value: 1, timescale: 60); config.ignoreShadowsSingleWindow = true
        config.capturesAudio = true; config.excludesCurrentProcessAudio = true; config.sampleRate = 48000; config.channelCount = 2
        let r = try ClipRecorder(width: width, height: height) { [weak self] in Task { @MainActor in self?.end() } }
        let s = SCStream(filter: SCContentFilter(desktopIndependentWindow: source), configuration: config, delegate: r)
        try s.addStreamOutput(r, type: .screen, sampleHandlerQueue: r.work); try s.addStreamOutput(r, type: .audio, sampleHandlerQueue: r.work); try await s.startCapture()
        guard timer != nil, target?.id == window.id else { try? await s.stopCapture(); return }
        recorder = r; stream = s; message = "Recording. The last 30 seconds are ready to save."
    }
    private static func file(_ kind: String, _ ending: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return folder.appendingPathComponent("\(kind) \(f.string(from: Date())).\(ending)")
    }
    func save() {
        guard !saving else { return }
        guard let video = recorder?.buffer.video() else { message = "There is nothing to save yet. Play for a few seconds first."; store?.notify(message); return }
        saving = true; message = "Saving…"
        Task {
            do { let file = try Self.file("Clip", "mp4"); try await ClipBuffer.write(video, to: file); message = "Saved \(file.lastPathComponent)."; NSSound(named: "Glass")?.play() }
            catch { message = "The clip wasn't saved: \(error.localizedDescription)" }
            saving = false; store?.notify(message)
        }
    }
    func screenshot() {
        guard allowed(true) else { return }
        guard let window = roblox ?? RobloxWindow.largest(of: Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.roblox.RobloxPlayer").map(\.processIdentifier))) else { message = "Open Roblox first."; return }
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                guard let source = content.windows.first(where: { $0.windowID == window.id }) else { throw CocoaError(.fileNoSuchFile) }
                let config = SCStreamConfiguration(); config.width = Int(window.bounds.width * 2); config.height = Int(window.bounds.height * 2); config.showsCursor = false; config.ignoreShadowsSingleWindow = true
                let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: source), configuration: config), file = try Self.file("Screenshot", "png")
                guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
                try data.write(to: file, options: .atomic); message = "Saved \(file.lastPathComponent)."; NSSound(named: "Grab")?.play()
            } catch { message = "The screenshot wasn't saved: \(error.localizedDescription)" }
            store?.notify(message)
        }
    }
}
