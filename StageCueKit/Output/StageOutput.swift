import AppKit
import AVFoundation
import CoreAudio
import CoreGraphics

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
        window.setFrame(screen.frame, display: true)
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
            contentRect: .zero,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = true
        window.backgroundColor = .black
        window.hasShadow = false
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.contentView = canvas
        window.title = "StageCue uscita"
        return window
    }
}

public final class StageCanvasView: NSView {
    let playerLayer = AVPlayerLayer()
    let imageLayer = CALayer()
    let pattern = TestPatternView()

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
        imageLayer.contents = nil
        playerLayer.player = player
    }

    public func show(image: NSImage?) {
        pattern.isHidden = true
        playerLayer.player = nil
        imageLayer.contents = image
    }

    public func showBlack() {
        pattern.isHidden = true
        playerLayer.player = nil
        imageLayer.contents = nil
    }

    public func showTestPattern() {
        playerLayer.player = nil
        imageLayer.contents = nil
        pattern.isHidden = false
        pattern.needsDisplay = true
    }

    public override func mouseEntered(with event: NSEvent) { NSCursor.hide() }
    public override func mouseExited(with event: NSEvent) { NSCursor.unhide() }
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
