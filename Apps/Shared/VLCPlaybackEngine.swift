import FluxCore
import Foundation
import UIKit

#if os(iOS)
import MobileVLCKit
#elseif os(tvOS)
import TVVLCKit
#endif

/// محرك VLCKit الأساسي: يشغّل MPEG-TS وHLS وMKV وHEVC وAC3/EAC3 والترجمات
/// المدمجة والخارجية مع تسريع VideoToolbox حيث يتوفر.
@MainActor
final class VLCPlaybackEngine: NSObject, PlaybackEngine {
    private(set) var state: PlaybackState = .idle {
        didSet { onStateChange?(state) }
    }
    var onStateChange: ((PlaybackState) -> Void)?
    var onTimeChange: ((TimeInterval, TimeInterval) -> Void)?
    var onInfoChange: (() -> Void)?

    /// شارة الدقة من حجم الفيديو الفعلي إن عرفه VLCKit.
    var streamBadges: [String] {
        let height = Int(player.videoSize.height.rounded())
        return height > 0 ? ["\(height)p"] : []
    }

    private let player = VLCMediaPlayer()
    private var timer: Timer?

    override init() {
        super.init()
        player.delegate = self
    }

    var currentTime: TimeInterval {
        TimeInterval(player.time.intValue) / 1000
    }

    var duration: TimeInterval {
        guard let length = player.media?.length else { return 0 }
        return TimeInterval(length.intValue) / 1000
    }

    var isPlaying: Bool { player.isPlaying }

    // PiP غير متاح في VLCKit 3؛ يتوفر عبر محرك AVPlayer الاحتياطي لبث HLS
    var supportsPictureInPicture: Bool { false }

    var audioTracks: [PlaybackTrack] {
        let indexes = player.audioTrackIndexes as? [NSNumber] ?? []
        let names = player.audioTrackNames as? [String] ?? []
        return zip(indexes, names).map { PlaybackTrack(id: $0.intValue, name: $1) }
    }

    var subtitleTracks: [PlaybackTrack] {
        let indexes = player.videoSubTitlesIndexes as? [NSNumber] ?? []
        let names = player.videoSubTitlesNames as? [String] ?? []
        return zip(indexes, names).map { PlaybackTrack(id: $0.intValue, name: $1) }
    }

    func attach(to view: UIView) {
        if player.drawable as? UIView !== view {
            player.drawable = view
        }
    }

    func detach() {
        player.drawable = nil
    }

    func load(url: URL) {
        state = .loading
        let media = VLCMedia(url: url)
        media.addOptions([
            "network-caching": 1000,
            "clock-jitter": 0,
            "clock-synchro": 0
        ])
        player.media = media
        startTimer()
    }

    func play() {
        player.play()
    }

    func pause() {
        player.pause()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player.stop()
        state = .idle
    }

    func seek(to seconds: TimeInterval) {
        player.time = VLCTime(int: Int32(max(0, seconds) * 1000))
    }

    func setRate(_ rate: Float) {
        player.rate = rate
    }

    func selectAudioTrack(id: Int) {
        player.currentAudioTrackIndex = Int32(id)
    }

    func selectSubtitleTrack(id: Int) {
        // -1 يعني إيقاف الترجمة في VLCKit
        player.currentVideoSubTitleIndex = Int32(id)
    }

    func startPictureInPicture() {
        // غير مدعوم في هذا المحرك
    }

    func setAspectFill(_ fill: Bool) {
        // nil يعيد نسبة العرض الأصلية، و16:9 تملأ الشاشات الحديثة
        player.videoAspectRatio = fill ? strdup("16:9") : nil
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.player.isPlaying, self.state == .buffering || self.state == .loading {
                    self.state = .playing
                }
                self.onTimeChange?(self.currentTime, self.duration)
            }
        }
    }
}

extension VLCPlaybackEngine: VLCMediaPlayerDelegate {
    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        Task { @MainActor in
            switch player.state {
            case .playing:
                state = .playing
            case .paused:
                state = .paused
            case .buffering, .opening:
                state = .buffering
            case .ended:
                state = .ended
            case .error:
                state = .failed("VLCKit error")
            case .stopped:
                if state != .idle { state = .paused }
            default:
                break
            }
        }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor in
            onTimeChange?(currentTime, duration)
        }
    }
}
