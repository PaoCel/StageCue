import AppKit
import AVFoundation
import CoreAudio
import CoreGraphics
import CoreImage

public struct DisplayInfo: Identifiable, Equatable, Sendable {
    public var id: UInt32
    public var name: String
    public var width: Int
    public var height: Int
    public var isMain: Bool
    public var mirrored: Bool

    public init(id: UInt32, name: String, width: Int, height: Int, isMain: Bool, mirrored: Bool) {
        self.id = id
        self.name = name
        self.width = width
        self.height = height
        self.isMain = isMain
        self.mirrored = mirrored
    }
}

public enum ScreenRegistry {
    public static func current() -> [DisplayInfo] {
        let main = NSScreen.main
        return NSScreen.screens.map { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            let id = number?.uint32Value ?? 0
            let mirrored = id == 0 ? false : CGDisplayIsInMirrorSet(id) != 0
            return DisplayInfo(
                id: id,
                name: screen.localizedName,
                width: Int(screen.frame.width),
                height: Int(screen.frame.height),
                isMain: screen == main,
                mirrored: mirrored
            )
        }
    }

    public static func nsScreen(id: UInt32) -> NSScreen? {
        NSScreen.screens.first { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return number?.uint32Value == id
        }
    }
}

public enum OutputArmError: Error, Equatable {
    case missing
    case onlyInternal
    case mirrored

    public var operatorMessage: String {
        switch self {
        case .missing: return "Quel monitor non c'è più."
        case .onlyInternal: return "C'è solo lo schermo del Mac. Collega il proiettore in Estendi: non copro il display interno."
        case .mirrored: return "Gli schermi sono in duplicazione. In Impostazioni > Schermi scegli Estendi."
        }
    }
}

@MainActor
public final class AudienceWindowController {
    public let canvas = StageCanvasView()
    private var window: NSWindow?
    public private(set) var armedDisplayID: UInt32?

    public init() {}

    /// Ordinary window: title bar, traffic lights, and the green fullscreen button.
    public func openPicture() {
        let window = self.window ?? makeWindow()
        self.window = window
        prepareOrdinary(window)
        window.setFrame(Self.pictureFrame(), display: true)
        window.orderFrontRegardless()
    }

    public var pictureFrame: NSRect? { window?.frame }

    public func arm(displayID: UInt32) throws {
        let displays = ScreenRegistry.current()
        guard let info = displays.first(where: { $0.id == displayID }), let screen = ScreenRegistry.nsScreen(id: displayID) else {
            throw OutputArmError.missing
        }
        if info.mirrored || displays.contains(where: \.mirrored) {
            throw OutputArmError.mirrored
        }
        if displays.count < 2 || info.isMain {
            throw OutputArmError.onlyInternal
        }
        let window = self.window ?? makeWindow()
        self.window = window
        prepareOrdinary(window)
        window.setFrame(Self.pictureFrame(on: screen), display: true)
        canvas.showBlack()
        window.orderFrontRegardless()
        armedDisplayID = displayID
    }

    public func closeOutput() {
        canvas.showBlack()
        window?.orderOut(nil)
        armedDisplayID = nil
    }

    public func show(player: AVPlayer?) { canvas.show(player: player) }
    public func show(image: NSImage?) { canvas.show(image: image) }
    public func showBlack() { canvas.showBlack() }
    public func showTestPattern() { canvas.showTestPattern() }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.pictureSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = canvas
        prepareOrdinary(window)
        return window
    }

    private func prepareOrdinary(_ window: NSWindow) {
        window.title = "Pubblico"
        window.level = .normal
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.titlebarAppearsTransparent = false
        window.titleVisibility = .visible
        window.sharingType = .readOnly
        window.collectionBehavior = [.managed, .participatesInCycle, .fullScreenPrimary]
        window.isExcludedFromWindowsMenu = false
        window.hidesOnDeactivate = false
        window.isMovable = true
        window.isMovableByWindowBackground = false
        window.hasShadow = true
        window.isOpaque = true
        window.backgroundColor = .black
        window.minSize = NSSize(width: 640, height: 360)
        window.standardWindowButton(.closeButton)?.isHidden = false
        window.standardWindowButton(.miniaturizeButton)?.isHidden = false
        window.standardWindowButton(.zoomButton)?.isHidden = false
    }

    /// 720p. The projector rejects any other size.
    private static let pictureSize = NSSize(width: 1280, height: 720)

    private static func pictureFrame() -> NSRect {
        pictureFrame(on: NSScreen.main ?? NSScreen.screens.first)
    }

    private static func pictureFrame(on screen: NSScreen?) -> NSRect {
        let size = pictureSize
        guard let visible = screen?.visibleFrame else {
            return NSRect(origin: .zero, size: size)
        }
        let x = visible.maxX - size.width - 8
        let y = visible.midY - size.height / 2
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }
}

public final class StageCanvasView: NSView {
    let playerLayer = AVPlayerLayer()
    let imageLayer = CALayer()
    let pattern = TestPatternView()
    private let frames = ShareFramePump()

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        playerLayer.videoGravity = .resizeAspect
        playerLayer.backgroundColor = NSColor.black.cgColor
        imageLayer.contentsGravity = .resizeAspect
        imageLayer.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(imageLayer)
        layer?.addSublayer(playerLayer)
        addSubview(pattern)
        pattern.isHidden = true
        let tracking = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(tracking)
    }

    public required init?(coder: NSCoder) { nil }

    public override func layout() {
        super.layout()
        playerLayer.frame = bounds
        imageLayer.frame = bounds
        pattern.frame = bounds
    }

    public func show(player: AVPlayer?) {
        pattern.isHidden = true
        frames.stop()
        imageLayer.contents = nil
        playerLayer.isHidden = player == nil
        playerLayer.player = player
    }

    public func show(image: NSImage?) {
        pattern.isHidden = true
        frames.stop()
        playerLayer.player = nil
        playerLayer.isHidden = true
        imageLayer.isHidden = false
        imageLayer.contentsScale = window?.backingScaleFactor ?? 2
        imageLayer.contents = cgImage(from: image)
    }

    public func showBlack() {
        pattern.isHidden = true
        frames.stop()
        playerLayer.player = nil
        playerLayer.isHidden = true
        imageLayer.contents = nil
    }

    public func showTestPattern() {
        frames.stop()
        playerLayer.player = nil
        playerLayer.isHidden = true
        imageLayer.contents = nil
        pattern.isHidden = false
        pattern.needsDisplay = true
    }

    /// A sublayer does not draw an NSImage. The video layer sits above it and stays black after a clip.
    private func cgImage(from image: NSImage?) -> CGImage? {
        guard let image, image.isValid, image.size.width > 0, image.size.height > 0 else { return nil }
        var rect = NSRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    public override func mouseEntered(with event: NSEvent) {}
    public override func mouseExited(with event: NSEvent) {}
}

/// Draws video into the window layer. A bare AVPlayerLayer stays black in a shared window.
private final class ShareFramePump: NSObject {
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var player: AVPlayer?
    private var item: AVPlayerItem?
    private var output: AVPlayerItemVideoOutput?
    private var timer: Timer?
    private weak var layer: CALayer?
    private var observing = false

    func start(player: AVPlayer, layer: CALayer) {
        stop()
        self.player = player
        self.layer = layer
        player.addObserver(self, forKeyPath: "currentItem", options: [.initial, .new], context: nil)
        observing = true
        let timer = Timer(timeInterval: 1.0 / 24.0, repeats: true) { [weak self] _ in
            self?.step()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if observing, let player {
            player.removeObserver(self, forKeyPath: "currentItem")
        }
        observing = false
        detachOutput()
        player = nil
        layer = nil
    }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        guard keyPath == "currentItem" else { return }
        detachOutput()
        guard let item = player?.currentItem else { return }
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ])
        item.add(output)
        self.item = item
        self.output = output
    }

    private func step() {
        guard let output, let layer else { return }
        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        guard output.hasNewPixelBuffer(forItemTime: time),
              let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { return }
        let image = CIImage(cvPixelBuffer: buffer)
        guard let cg = context.createCGImage(image, from: image.extent) else { return }
        layer.contents = cg
    }

    private func detachOutput() {
        if let output, let item {
            item.remove(output)
        }
        output = nil
        item = nil
    }
}

final class TestPatternView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()
        let colors: [NSColor] = [
            NSColor(calibratedRed: 0.85, green: 0.85, blue: 0.82, alpha: 1),
            NSColor(calibratedRed: 0.75, green: 0.22, blue: 0.16, alpha: 1),
            NSColor(calibratedRed: 0.15, green: 0.45, blue: 0.28, alpha: 1),
            NSColor(calibratedRed: 0.16, green: 0.28, blue: 0.55, alpha: 1)
        ]
        let width = bounds.width / CGFloat(colors.count)
        for (index, color) in colors.enumerated() {
            color.setFill()
            NSRect(x: CGFloat(index) * width, y: bounds.midY - 40, width: width, height: 80).fill()
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let text = "STAGECUE  16:9" as NSString
        text.draw(in: NSRect(x: 0, y: bounds.midY + 56, width: bounds.width, height: 40), withAttributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 28, weight: .medium),
            .foregroundColor: NSColor.white,
            .paragraphStyle: paragraph
        ])
    }
}

public enum AudioRoute {
    public static func outputName() -> String {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var system = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &system,
            0,
            nil,
            &size,
            &deviceID
        )
        guard status == noErr, deviceID != 0 else { return "Uscita di sistema" }
        var name: CFString = "" as CFString
        var nameSize = UInt32(MemoryLayout<CFString>.size)
        var nameAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let nameStatus = AudioObjectGetPropertyData(deviceID, &nameAddress, 0, nil, &nameSize, &name)
        guard nameStatus == noErr else { return "Uscita di sistema" }
        return name as String
    }

    public static func observe(_ handler: @escaping (String) -> Void) -> AudioObjectPropertyListenerBlock? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            handler(AudioRoute.outputName())
        }
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main,
            block
        )
        return status == noErr ? block : nil
    }
}

public final class SleepAssertion {
    private var token: NSObjectProtocol?

    public init() {}

    public func begin() {
        guard token == nil else { return }
        token = ProcessInfo.processInfo.beginActivity(
            options: [.idleSystemSleepDisabled, .userInitiated],
            reason: "Regia live StageCue"
        )
    }

    public func end() {
        if let token {
            ProcessInfo.processInfo.endActivity(token)
            self.token = nil
        }
    }
}

enum ToneWriter {
    static func write(url: URL) throws {
        let sampleRate = 44_100
        let count = sampleRate / 2
        var pcm = Data(count: count * 2)
        pcm.withUnsafeMutableBytes { raw in
            let samples = raw.bindMemory(to: Int16.self)
            for index in 0..<count {
                let time = Double(index) / Double(sampleRate)
                let attack = min(1, Double(index) / 300)
                let release = min(1, Double(count - index) / 300)
                let value = sin(2 * Double.pi * 440 * time) * 0.2 * attack * release
                samples[index] = Int16(value * 32_767)
            }
        }
        var data = Data()
        data.append(contentsOf: [0x52, 0x49, 0x46, 0x46])
        data.append(uint32: UInt32(36 + pcm.count))
        data.append(contentsOf: [0x57, 0x41, 0x56, 0x45])
        data.append(contentsOf: [0x66, 0x6D, 0x74, 0x20])
        data.append(uint32: 16)
        data.append(uint16: 1)
        data.append(uint16: 1)
        data.append(uint32: UInt32(sampleRate))
        data.append(uint32: UInt32(sampleRate * 2))
        data.append(uint16: 2)
        data.append(uint16: 16)
        data.append(contentsOf: [0x64, 0x61, 0x74, 0x61])
        data.append(uint32: UInt32(pcm.count))
        data.append(pcm)
        try data.write(to: url, options: .atomic)
    }
}

private extension Data {
    mutating func append(uint16 value: UInt16) {
        var little = value.littleEndian
        append(Data(bytes: &little, count: 2))
    }

    mutating func append(uint32 value: UInt32) {
        var little = value.littleEndian
        append(Data(bytes: &little, count: 4))
    }
}
