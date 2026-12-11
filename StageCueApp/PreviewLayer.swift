import AppKit
import AVFoundation
import SwiftUI

struct ProgramSurface: NSViewRepresentable {
    var player: AVPlayer?
    var image: NSImage?

    func makeNSView(context: Context) -> ProgramHost { ProgramHost() }

    func updateNSView(_ view: ProgramHost, context: Context) {
        view.playerLayer.player = image == nil ? player : nil
        view.imageLayer.contents = image
    }
}

final class ProgramHost: NSView {
    let playerLayer = AVPlayerLayer()
    let imageLayer = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        playerLayer.videoGravity = .resizeAspect
        playerLayer.backgroundColor = NSColor.black.cgColor
        imageLayer.contentsGravity = .resizeAspect
        layer?.addSublayer(imageLayer)
        layer?.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        playerLayer.frame = bounds
        imageLayer.frame = bounds
    }
}
