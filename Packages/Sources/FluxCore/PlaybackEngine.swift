import AudioToolbox
import AVFoundation
import CoreMedia
import AVKit
import Foundation
import SwiftUI
import UIKit

public enum PlaybackState: Equatable, Sendable {
    case idle
    case loading
    case playing
    case paused
    case buffering
    case ended
    case failed(String)
}

public struct PlaybackTrack: Identifiable, Hashable, Sendable {
    public var id: Int
    public var name: String
    public var language: String?

    public init(id: Int, name: String, language: String? = nil) {
        self.id = id
        self.name = name
        self.language = language
    }
}

/// واجهة محرك التشغيل الموحدة: VLCKit هو الأساسي وAVPlayer بديل لبث HLS القياسي.
@MainActor
public protocol PlaybackEngine: AnyObject {
    var state: PlaybackState { get }
    var currentTime: TimeInterval { get }
    var duration: TimeInterval { get }
    var isPlaying: Bool { get }
    var supportsPictureInPicture: Bool { get }
    var audioTracks: [PlaybackTrack] { get }
    var subtitleTracks: [PlaybackTrack] { get }
    var onStateChange: ((PlaybackState) -> Void)? { get set }
    var onTimeChange: ((TimeInterval, TimeInterval) -> Void)? { get set }
    /// شارات معلومات حقيقية من البث (دقة/نطاق ديناميكي/صوت) إن عرفها المحرك.
    var streamBadges: [String] { get }
    /// نص الترجمة الحالي إن كان المحرك يسلّمه للتطبيق ليرسمه (AetherEngine).
    var subtitleText: String? { get }
    /// يُستدعى عند تغيّر الشارات أو نص الترجمة أو قوائم المسارات.
    var onInfoChange: (() -> Void)? { get set }

    func attach(to view: UIView)
    func detach()
    func load(url: URL)
    func play()
    func pause()
    func stop()
    func seek(to seconds: TimeInterval)
    func setRate(_ rate: Float)
    func selectAudioTrack(id: Int)
    func selectSubtitleTrack(id: Int)
    func startPictureInPicture()
    func setAspectFill(_ fill: Bool)
}

public extension PlaybackEngine {
    var streamBadges: [String] { [] }
    var subtitleText: String? { nil }
    var onInfoChange: (() -> Void)? {
        get { nil }
        set { _ = newValue }
    }
}

/// سطح العرض الذي يرسم فيه المحرك الفيديو داخل SwiftUI.
public struct PlaybackSurfaceView: UIViewRepresentable {
    private let engine: any PlaybackEngine

    public init(engine: any PlaybackEngine) {
        self.engine = engine
    }

    public func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        engine.attach(to: view)
        return view
    }

    public func updateUIView(_ uiView: UIView, context: Context) {
        engine.attach(to: uiView)
    }

    public static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        // المحرك يُفصل من نموذج العرض عند إغلاق المشغّل
    }
}

/// محرك AVPlayer الاحتياطي: ممتاز لبث HLS القياسي ويدعم PiP أصلاً.
@MainActor
public final class AVPlayerEngine: NSObject, PlaybackEngine {
    public private(set) var state: PlaybackState = .idle {
        didSet { onStateChange?(state) }
    }
    public var onStateChange: ((PlaybackState) -> Void)?
    public var onTimeChange: ((TimeInterval, TimeInterval) -> Void)?
    public var onInfoChange: (() -> Void)?

    private let player = AVPlayer()
    private var playerLayer: AVPlayerLayer?
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var pipController: AVPictureInPictureController?

    public override init() {
        super.init()
        player.automaticallyWaitsToMinimizeStalling = true
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.onTimeChange?(self.currentTime, self.duration)
        }
    }

    public var currentTime: TimeInterval {
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? seconds : 0
    }

    public var duration: TimeInterval {
        guard let item = player.currentItem else { return 0 }
        let seconds = item.duration.seconds
        return seconds.isFinite ? seconds : 0
    }

    public var isPlaying: Bool { player.rate > 0 }
    public var supportsPictureInPicture: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    public var audioTracks: [PlaybackTrack] { tracks(for: .audible) }
    public var subtitleTracks: [PlaybackTrack] { tracks(for: .legible) }

    private func tracks(for characteristic: AVMediaCharacteristic) -> [PlaybackTrack] {
        guard let group = player.currentItem?.asset.mediaSelectionGroup(forMediaCharacteristic: characteristic) else {
            return []
        }
        return group.options.enumerated().map { index, option in
            PlaybackTrack(id: index, name: option.displayName,
                          language: option.locale?.identifier)
        }
    }

    public func attach(to view: UIView) {
        if playerLayer == nil {
            let layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspect
            playerLayer = layer
            if supportsPictureInPicture {
                pipController = AVPictureInPictureController(playerLayer: layer)
            }
        }
        guard let playerLayer else { return }
        if playerLayer.superlayer !== view.layer {
            playerLayer.removeFromSuperlayer()
            view.layer.addSublayer(playerLayer)
        }
        playerLayer.frame = view.bounds
    }

    public func detach() {
        playerLayer?.removeFromSuperlayer()
    }

    public func load(url: URL) {
        state = .loading
        let item = AVPlayerItem(url: url)
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                switch item.status {
                case .readyToPlay: self.state = self.isPlaying ? .playing : .paused
                case .failed: self.state = .failed(item.error?.localizedDescription ?? "AVPlayer error")
                default: break
                }
            }
        }
        player.replaceCurrentItem(with: item)
    }

    public func play() {
        player.play()
        state = .playing
    }

    public func pause() {
        player.pause()
        state = .paused
    }

    public func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        state = .idle
    }

    public func seek(to seconds: TimeInterval) {
        player.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
    }

    public func setRate(_ rate: Float) {
        player.rate = rate
    }

    public func selectAudioTrack(id: Int) { selectTrack(id: id, characteristic: .audible) }
    public func selectSubtitleTrack(id: Int) { selectTrack(id: id, characteristic: .legible) }

    private func selectTrack(id: Int, characteristic: AVMediaCharacteristic) {
        guard let item = player.currentItem,
              let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: characteristic)
        else { return }
        if id < 0 {
            item.select(nil, in: group)
        } else if group.options.indices.contains(id) {
            item.select(group.options[id], in: group)
        }
    }

    /// شارات من مسارات العنصر الحالي فقط: الدقة وترميز الصوت وقنواته.
    public var streamBadges: [String] {
        guard let item = player.currentItem else { return [] }
        var badges: [String] = []
        if let video = item.tracks.first(where: { $0.assetTrack?.mediaType == .video })?.assetTrack {
            let size = video.naturalSize.applying(video.preferredTransform)
            let height = Int(abs(size.height).rounded())
            if height > 0 { badges.append("\(height)p") }
        }
        if let audio = item.tracks.first(where: { $0.assetTrack?.mediaType == .audio })?.assetTrack,
           let format = audio.formatDescriptions.first.map { $0 as! CMFormatDescription } {
            let subtype = CMFormatDescriptionGetMediaSubType(format)
            let codec: String?
            switch subtype {
            case kAudioFormatMPEG4AAC: codec = "AAC"
            case kAudioFormatAC3: codec = "AC3"
            case kAudioFormatEnhancedAC3: codec = "EAC3"
            case kAudioFormatOpus: codec = "OPUS"
            case kAudioFormatFLAC: codec = "FLAC"
            default: codec = nil
            }
            var channels = 0
            if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(format) {
                channels = Int(asbd.pointee.mChannelsPerFrame)
            }
            let layout: String?
            switch channels {
            case 1: layout = "MONO"
            case 2: layout = "STEREO"
            case 6: layout = "5.1"
            case 8: layout = "7.1"
            default: layout = channels > 0 ? "\(channels)CH" : nil
            }
            let audioBadge = [layout, codec].compactMap { $0 }.joined(separator: " ")
            if !audioBadge.isEmpty { badges.append(audioBadge) }
        }
        return badges
    }

    public func startPictureInPicture() {
        pipController?.startPictureInPicture()
    }

    public func setAspectFill(_ fill: Bool) {
        playerLayer?.videoGravity = fill ? .resizeAspectFill : .resizeAspect
    }
}
