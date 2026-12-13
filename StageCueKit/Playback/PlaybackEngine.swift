import AppKit
import AVFoundation
import Foundation

public enum PlaybackEvent: Equatable, Sendable {
    case started(UUID)
    case failed(UUID, String)
    case ended(UUID, String)
    case fadeFinished(UUID)
}

public enum PlaybackError: Error {
    case noMedia
    case path(MediaPathError)
    case unreadable
    case failed
    case timeout

    var operatorMessage: String {
        switch self {
        case .noMedia: return "Manca la cartella media o il file del cue."
        case .path(let error): return error.operatorMessage
        case .unreadable: return "Il file non si legge."
        case .failed: return "Il file non è riproducibile."
        case .timeout: return "Il file non è pronto in tempo."
        }
    }
}

@MainActor
public final class PlaybackEngine {
    public var onEvent: (PlaybackEvent) -> Void = { _ in }
    public var onVisualChange: () -> Void = {}
    public var onTime: (Double, Double) -> Void = { _, _ in }

    public private(set) var videoPlayer: AVPlayer?
    public private(set) var currentImage: NSImage?
    public let audience = AudienceWindowController()

    private var generation: UUID?
    private var fadeGeneration: UUID?
    private var prepareTask: Task<Void, Never>?
    private var fadeTask: Task<Void, Never>?
    private var musicPlayer: AVPlayer?
    private var effectPlayer: AVPlayer?
    private var musicLooper: AVPlayerLooper?
    private var effectLooper: AVPlayerLooper?
    private var videoLooper: AVPlayerLooper?
    private var endObserver: NSObjectProtocol?
    private var timeObserver: Any?
    private var activeCue: Cue?
    private var activeVideoURL: URL?
    private var master = 0.7
    private var muted = false
    private var videoGain = 1.0
    private var musicGain = 1.0
    private var effectGain = 1.0
    private var musicEnvelope = 1.0
    private var effectEnvelope = 1.0
    private var videoSilenced = false
    private var audioTestPlayer: AVPlayer?

    public init() {}

    public func setMaster(_ gain: Double, muted: Bool) {
        master = min(MasterGain.maximum, max(0, gain))
        self.muted = muted
        applyVolumes()
    }

    public func apply(_ effect: EngineEffect, show: ShowDocument, root: URL?) {
        switch effect {
        case .perform(let cueID, let token):
            guard let cue = show.cue(cueID) else {
                onEvent(.failed(token, "Cue assente."))
                return
            }
            prepare(cue: cue, token: token, root: root)
        case .emergencyBlack(let token):
            emergencyBlack(token: token)
        case .stopAll(let token):
            stopAll(token: token)
        case .stopAudio(let token):
            stopIndependentAudio(token: token)
        case .pause(let token):
            guard generation == token || activeCue != nil else { return }
            videoPlayer?.pause()
        case .resume(let token):
            guard generation == token || activeCue != nil else { return }
            videoPlayer?.play()
            applyVolumes()
        }
    }

    public func closeOutput() {
        audience.closeOutput()
    }

    public func showTestPattern(displayID: UInt32) throws {
        try audience.arm(displayID: displayID)
        stopVideoKeepingAudio()
        currentImage = nil
        audience.showTestPattern()
        onVisualChange()
    }

    public func hideTestPattern() {
        audience.showBlack()
        onVisualChange()
    }

    public func startAudioTest() {
        stopAudioTest()
        let url = FileManager.default.temporaryDirectory.appending(path: "stagecue-tone.wav")
        guard (try? ToneWriter.write(url: url)) != nil else { return }
        let player = AVPlayer(url: url)
        audioTestPlayer = player
        player.volume = volume(0.2)
        player.play()
    }

    public func stopAudioTest() {
        audioTestPlayer?.pause()
        audioTestPlayer = nil
    }

    public func thumbnail(for url: URL, at seconds: Double) async -> NSImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 960, height: 540)
        let tolerance = CMTime(seconds: 0.4, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        var fallback: CGImage?
        for seconds in [seconds, 0.2, 2, 5] {
            let time = CMTime(seconds: seconds, preferredTimescale: 600)
            guard let image = try? await generator.image(at: time).image else { continue }
            if fallback == nil { fallback = image }
            if !Self.mostlyBlack(image) {
                return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
            }
        }
        guard let fallback else { return nil }
        return NSImage(cgImage: fallback, size: NSSize(width: fallback.width, height: fallback.height))
    }

    private static func mostlyBlack(_ image: CGImage) -> Bool {
        let width = 16
        let height = 9
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var sum = 0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            sum += Int(pixels[index]) + Int(pixels[index + 1]) + Int(pixels[index + 2])
        }
        let average = sum / (width * height * 3)
        return average < 12
    }

    private func prepare(cue: Cue, token: UUID, root: URL?) {
        prepareTask?.cancel()
        generation = token
        prepareTask = Task { [weak self] in
            guard let self else { return }
            do {
                let prepared = try await self.build(cue: cue, token: token, root: root)
                guard !Task.isCancelled, self.generation == token else {
                    prepared.discard()
                    return
                }
                self.commit(prepared, cue: cue, token: token)
                self.onEvent(.started(token))
            } catch is CancellationError {
                return
            } catch let error as PlaybackError {
                guard self.generation == token else { return }
                self.onEvent(.failed(token, error.operatorMessage))
            } catch {
                guard self.generation == token else { return }
                self.onEvent(.failed(token, "Il cue non parte."))
            }
        }
    }

    private func build(cue: Cue, token: UUID, root: URL?) async throws -> PreparedPlayback {
        var prepared = PreparedPlayback(visual: cue.visual.action, videoGain: cue.visual.gain)
        if cue.visual.action == .video || cue.visual.action == .image {
            guard let file = cue.visual.file else { throw PlaybackError.noMedia }
            let url = try resolve(file, root: root)
            if cue.visual.action == .image {
                guard let image = NSImage(contentsOf: url), image.isValid else { throw PlaybackError.unreadable }
                prepared.image = image
            } else {
                let item = AVPlayerItem(url: url)
                if cue.visual.endPolicy == .loop {
                    let queue = AVQueuePlayer()
                    queue.automaticallyWaitsToMinimizeStalling = false
                    let looper = AVPlayerLooper(player: queue, templateItem: item)
                    prepared.videoLooper = looper
                    prepared.videoPlayer = queue
                    try await waitUntilReady(queue, token: token)
                } else {
                    let player = AVPlayer(playerItem: item)
                    player.automaticallyWaitsToMinimizeStalling = false
                    prepared.videoPlayer = player
                    try await waitUntilReady(player, token: token)
                }
                prepared.videoURL = url
            }
        }
        for action in cue.audio {
            switch action.action {
            case .keep:
                break
            case .stop:
                if action.channel == .music { prepared.stopMusic = true } else { prepared.stopEffect = true }
            case .fadeOut:
                if action.channel == .music { prepared.fadeMusic = action.fadeSeconds } else { prepared.fadeEffect = action.fadeSeconds }
            case .play:
                guard let file = action.file else { throw PlaybackError.noMedia }
                let url = try resolve(file, root: root)
                let item = AVPlayerItem(url: url)
                let gain = action.gain ?? 1
                if action.loop == true {
                    let queue = AVQueuePlayer()
                    let looper = AVPlayerLooper(player: queue, templateItem: item)
                    try await waitUntilReady(queue, token: token)
                    if action.channel == .music {
                        prepared.musicPlayer = queue
                        prepared.musicLooper = looper
                        prepared.musicGain = gain
                    } else {
                        prepared.effectPlayer = queue
                        prepared.effectLooper = looper
                        prepared.effectGain = gain
                    }
                } else {
                    let player = AVPlayer(playerItem: item)
                    try await waitUntilReady(player, token: token)
                    if action.channel == .music {
                        prepared.musicPlayer = player
                        prepared.musicGain = gain
                    } else {
                        prepared.effectPlayer = player
                        prepared.effectGain = gain
                    }
                }
            }
        }
        return prepared
    }

    private func commit(_ prepared: PreparedPlayback, cue: Cue, token: UUID) {
        activeCue = cue
        switch prepared.visual {
        case .keep:
            break
        case .black:
            stopVideoKeepingAudio()
            currentImage = nil
            audience.showBlack()
        case .image:
            stopVideoKeepingAudio()
            currentImage = prepared.image
            audience.show(image: prepared.image)
        case .video:
            stopVideoKeepingAudio()
            currentImage = nil
            videoPlayer = prepared.videoPlayer
            videoLooper = prepared.videoLooper
            videoGain = prepared.videoGain
            videoSilenced = false
            activeVideoURL = prepared.videoURL
            audience.show(player: videoPlayer)
            watchEnd(of: cue, token: token)
            watchTime()
            videoPlayer?.play()
        }
        if prepared.stopMusic { stopChannel(.music) }
        if prepared.stopEffect { stopChannel(.effect) }
        if let player = prepared.musicPlayer {
            stopChannel(.music)
            musicPlayer = player
            musicLooper = prepared.musicLooper
            musicGain = prepared.musicGain
            musicEnvelope = 1
            musicPlayer?.play()
        }
        if !cue.audio.contains(where: { $0.channel == .music }) {
            stopChannel(.music)
        }
        if let player = prepared.effectPlayer {
            stopChannel(.effect)
            effectPlayer = player
            effectLooper = prepared.effectLooper
            effectGain = prepared.effectGain
            effectEnvelope = 1
            effectPlayer?.play()
        }
        applyVolumes()
        if let seconds = prepared.fadeMusic { fade(.music, seconds: seconds, token: token) }
        if let seconds = prepared.fadeEffect { fade(.effect, seconds: seconds, token: token) }
        onVisualChange()
    }

    private func emergencyBlack(token: UUID) {
        generation = token
        prepareTask?.cancel()
        stopVideoKeepingAudio()
        currentImage = nil
        activeCue = nil
        audience.showBlack()
        onVisualChange()
    }

    private func stopAll(token: UUID) {
        generation = token
        fadeGeneration = UUID()
        prepareTask?.cancel()
        fadeTask?.cancel()
        stopAudioTest()
        stopVideoKeepingAudio()
        stopChannel(.music)
        stopChannel(.effect)
        currentImage = nil
        activeCue = nil
        audience.showBlack()
        onVisualChange()
    }

    private func stopIndependentAudio(token: UUID) {
        fadeGeneration = UUID()
        fadeTask?.cancel()
        videoSilenced = true
        applyVolumes()
        stopChannel(.music)
        stopChannel(.effect)
        _ = token
    }

    private func stopVideoKeepingAudio() {
        if let timeObserver, let videoPlayer {
            videoPlayer.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        videoPlayer?.pause()
        videoPlayer = nil
        videoLooper = nil
        activeVideoURL = nil
    }

    private func stopChannel(_ channel: AudioChannel) {
        switch channel {
        case .music:
            musicPlayer?.pause()
            musicPlayer = nil
            musicLooper = nil
            musicEnvelope = 1
        case .effect:
            effectPlayer?.pause()
            effectPlayer = nil
            effectLooper = nil
            effectEnvelope = 1
        }
    }

    private func fade(_ channel: AudioChannel, seconds: Double, token: UUID) {
        fadeTask?.cancel()
        fadeGeneration = token
        let steps = max(1, Int(max(seconds, 0.05) / 0.05))
        fadeTask = Task { [weak self] in
            for step in 0...steps {
                guard let self, !Task.isCancelled, self.fadeGeneration == token else { return }
                let remaining = 1 - Double(step) / Double(steps)
                if channel == .music { self.musicEnvelope = remaining } else { self.effectEnvelope = remaining }
                self.applyVolumes()
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            guard let self, self.fadeGeneration == token else { return }
            self.stopChannel(channel)
            self.onEvent(.fadeFinished(token))
        }
    }

    private func watchEnd(of cue: Cue, token: UUID) {
        guard cue.visual.endPolicy != .loop, let item = videoPlayer?.currentItem else { return }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.finishVideo(cue: cue, token: token)
            }
        }
    }

    private func finishVideo(cue: Cue, token: UUID) {
        guard generation == token else { return }
        switch cue.visual.endPolicy {
        case .hold:
            if let image = frame(for: cue) {
                currentImage = image
                audience.show(image: image)
            }
            videoPlayer?.pause()
        case .black:
            stopVideoKeepingAudio()
            currentImage = nil
            audience.showBlack()
        case .manual, .loop, .follow:
            videoPlayer?.pause()
        }
        onVisualChange()
        onEvent(.ended(token, cue.id))
    }

    private func frame(for cue: Cue) -> NSImage? {
        guard let url = activeVideoURL else { return nil }
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)
        let duration = CMTimeGetSeconds(asset.duration)
        let seconds: Double
        if let hold = cue.visual.holdAtSeconds {
            seconds = hold
        } else if duration.isFinite {
            seconds = max(0, duration - 0.2)
        } else {
            seconds = 0
        }
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        guard let cg = try? generator.copyCGImage(at: time, actualTime: nil) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    private func watchTime() {
        guard let videoPlayer else { return }
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = videoPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, let item = self.videoPlayer?.currentItem else { return }
                let duration = item.duration.seconds
                self.onTime(time.seconds, duration.isFinite ? duration : 0)
            }
        }
    }

    private func waitUntilReady(_ player: AVPlayer, token: UUID) async throws {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            try Task.checkCancellation()
            if generation != token { throw CancellationError() }
            if let item = player.currentItem {
                if item.status == .readyToPlay {
                    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                        player.preroll(atRate: 1) { _ in continuation.resume() }
                    }
                    return
                }
                if item.status == .failed { throw PlaybackError.failed }
            }
            try await Task.sleep(nanoseconds: 40_000_000)
        }
        throw PlaybackError.timeout
    }

    private func resolve(_ relative: String, root: URL?) throws -> URL {
        guard let root else { throw PlaybackError.noMedia }
        switch PathResolver.resolve(relative: relative, root: root) {
        case .success(let url): return url
        case .failure(let error): throw PlaybackError.path(error)
        }
    }

    private func applyVolumes() {
        apply(level: videoSilenced ? 0 : volume(videoGain), to: videoPlayer)
        apply(level: volume(musicGain, envelope: musicEnvelope), to: musicPlayer)
        apply(level: volume(effectGain, envelope: effectEnvelope), to: effectPlayer)
    }

    /// Up to 100% is the player volume. Above that, the mix boosts the same way a desk above unity does.
    private func apply(level: Float, to player: AVPlayer?) {
        guard let player else { return }
        if level <= 1 {
            player.volume = max(0, level)
            for item in items(of: player) where item.audioMix != nil {
                item.audioMix = nil
            }
            return
        }
        player.volume = 1
        for item in items(of: player) {
            let tracks = item.tracks.compactMap(\.assetTrack).filter { $0.mediaType == .audio }
            let mix = AVMutableAudioMix()
            if tracks.isEmpty {
                let input = AVMutableAudioMixInputParameters()
                input.setVolume(level, at: .zero)
                mix.inputParameters = [input]
            } else {
                mix.inputParameters = tracks.map { track in
                    let input = AVMutableAudioMixInputParameters(track: track)
                    input.setVolume(level, at: .zero)
                    return input
                }
            }
            item.audioMix = mix
        }
    }

    private func items(of player: AVPlayer) -> [AVPlayerItem] {
        if let queue = player as? AVQueuePlayer { return queue.items() }
        return player.currentItem.map { [$0] } ?? []
    }

    private func volume(_ gain: Double, envelope: Double = 1) -> Float {
        if muted { return 0 }
        return Float(min(MasterGain.maximum, max(0, master * gain * envelope)))
    }
}

private struct PreparedPlayback {
    var visual: VisualKind
    var videoGain: Double
    var videoPlayer: AVPlayer?
    var videoLooper: AVPlayerLooper?
    var videoURL: URL?
    var image: NSImage?
    var musicPlayer: AVPlayer?
    var musicLooper: AVPlayerLooper?
    var musicGain = 1.0
    var effectPlayer: AVPlayer?
    var effectLooper: AVPlayerLooper?
    var effectGain = 1.0
    var stopMusic = false
    var stopEffect = false
    var fadeMusic: Double?
    var fadeEffect: Double?

    func discard() {
        videoPlayer?.pause()
        musicPlayer?.pause()
        effectPlayer?.pause()
    }
}
