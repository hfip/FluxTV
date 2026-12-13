import AetherEngine
import AVFoundation
import Combine
import FluxCore
import Foundation
import UIKit

/// محركات التشغيل المتاحة للمستخدم؛ VLCKit هو الافتراضي دائماً.
enum PlayerEngineKind: String, CaseIterable, Identifiable {
    case vlc
    case avplayer
    case aether

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .vlc: return "VLC"
        case .avplayer: return "AVPlayer"
        case .aether: return "Aether"
        }
    }

    static let storageKey = "playerEngine"

    /// الاختيار المحفوظ محلياً، والافتراضي VLC عند غيابه.
    static var stored: PlayerEngineKind {
        UserDefaults.standard.string(forKey: storageKey)
            .flatMap(PlayerEngineKind.init(rawValue:)) ?? .vlc
    }

    func store() {
        UserDefaults.standard.set(rawValue, forKey: Self.storageKey)
    }

    @MainActor
    func makeEngine() -> any PlaybackEngine {
        switch self {
        case .vlc: return VLCPlaybackEngine()
        case .avplayer: return AVPlayerEngine()
        case .aether: return AetherPlaybackEngine()
        }
    }
}

/// فتح رابط البث في تطبيق خارجي عبر مخططات URL المعروفة.
enum ExternalPlayer {
    static func openInVLC(url: URL) {
        let encoded = encode(url)
        open(URL(string: "vlc-x-callback://x-callback-url/stream?url=\(encoded)"))
    }

    static func openInInfuse(url: URL) {
        let encoded = encode(url)
        open(URL(string: "infuse://x-callback-url/play?url=\(encoded)"))
    }

    private static func encode(_ url: URL) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return url.absoluteString.addingPercentEncoding(withAllowedCharacters: allowed)
            ?? url.absoluteString
    }

    private static func open(_ url: URL?) {
        guard let url else { return }
        UIApplication.shared.open(url)
    }
}

/// محرك AetherEngine الاختياري: يطابق بروتوكول PlaybackEngine الموحد.
/// الإصدار مثبّت على 6.89.1 لأن خط 7.x يتطلب Xcode 27 غير المتاح على
/// مشغّل GitHub Actions الحالي (أقصاه 26.4.1) فيفشل تجميع الحزمة نفسها؛
/// 6.89.1 هو آخر خط متوافق مع أدوات أقدم بحسب وثائق المشروع.
/// الوثائق: إنشاء المحرك، ربط سطح AetherPlayerView، load يبدأ التشغيل
/// تلقائياً، والحالة والوقت والمسارات خصائص منشورة عبر Combine،
/// ونصوص الترجمة تصل في subtitleCues ليرسمها التطبيق بنفسه.
@MainActor
final class AetherPlaybackEngine: PlaybackEngine {
    private(set) var state: FluxCore.PlaybackState = .idle {
        didSet { onStateChange?(state) }
    }
    var onStateChange: ((FluxCore.PlaybackState) -> Void)?
    var onTimeChange: ((TimeInterval, TimeInterval) -> Void)?
    var onInfoChange: (() -> Void)?

    private let engine: AetherEngine?
    private var surfaceView: AetherPlayerView?
    private var cancellables: Set<AnyCancellable> = []
    private var loadTask: Task<Void, Never>?
    private var lastReportedTime: TimeInterval = -1

    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var subtitleText: String?

    init() {
        engine = try? AetherEngine()
        observe()
    }

    var isPlaying: Bool { state == .playing }
    // PiP عبر Aether يحتاج مسارين مختلفين حسب طريق التشغيل؛ يتوفر عبر AVPlayer
    var supportsPictureInPicture: Bool { false }

    var audioTracks: [PlaybackTrack] {
        (engine?.audioTracks ?? []).map {
            PlaybackTrack(id: $0.id, name: $0.name, language: $0.language)
        }
    }

    var subtitleTracks: [PlaybackTrack] {
        (engine?.subtitleTracks ?? []).map {
            PlaybackTrack(id: $0.id, name: $0.name, language: $0.language)
        }
    }

    /// شارات حقيقية من المحرك: الدقة ومعدل الإطارات والنطاق الديناميكي والصوت.
    var streamBadges: [String] {
        guard let engine else { return [] }
        var badges: [String] = []
        let height = Int(engine.sourceVideoHeight)
        if height > 0 {
            var badge = "\(height)p"
            if let fps = engine.sourceVideoFrameRate, fps > 0 {
                badge += "\(Int(fps.rounded()))"
            }
            badges.append(badge)
        }
        switch engine.sourceVideoFormat {
        case .sdr: badges.append("SDR")
        case .hdr10: badges.append("HDR10")
        case .hdr10Plus: badges.append("HDR10+")
        case .dolbyVision: badges.append("Dolby Vision")
        case .hlg: badges.append("HLG")
        }
        if let track = engine.audioTracks.first(where: {
            $0.id == engine.activeAudioTrackIndex
        }) ?? engine.audioTracks.first {
            let layout: String?
            switch track.channels {
            case 1: layout = "MONO"
            case 2: layout = "STEREO"
            case 6: layout = "5.1"
            case 8: layout = "7.1"
            default: layout = track.channels > 0 ? "\(track.channels)CH" : nil
            }
            let codec = track.codec.uppercased()
            let audio = [layout, codec.isEmpty ? nil : codec]
                .compactMap { $0 }.joined(separator: " ")
            if !audio.isEmpty { badges.append(audio) }
        }
        return badges
    }

    func attach(to view: UIView) {
        guard let engine else { return }
        if surfaceView == nil {
            let surface = AetherPlayerView()
            surface.backgroundColor = .black
            surfaceView = surface
        }
        guard let surfaceView else { return }
        if surfaceView.superview !== view {
            surfaceView.removeFromSuperview()
            surfaceView.frame = view.bounds
            surfaceView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(surfaceView)
        } else {
            surfaceView.frame = view.bounds
        }
        engine.bind(view: surfaceView)
    }

    func detach() {
        if let engine, let surfaceView {
            engine.unbind(view: surfaceView)
        }
        surfaceView?.removeFromSuperview()
    }

    func load(url: URL) {
        guard let engine else {
            state = .failed("AetherEngine unavailable")
            return
        }
        state = .loading
        // تفعيل جلسة الصوت؛ المحرك يعلن الفئة ولا يفعّلها بنفسه
        try? AVAudioSession.sharedInstance().setActive(true)
        subtitleText = nil
        lastReportedTime = -1
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            do {
                // التشغيل يبدأ تلقائياً بعد load بحسب وثائق المحرك
                _ = try await engine.load(url: url)
            } catch is CancellationError {
                // تحميل أحدث حلّ محل هذا؛ ليس فشلاً
            } catch {
                self?.state = .failed(error.localizedDescription)
            }
        }
    }

    func play() { engine?.play() }
    func pause() { engine?.pause() }

    func stop() {
        loadTask?.cancel()
        loadTask = nil
        engine?.stop()
        subtitleText = nil
        state = .idle
    }

    func seek(to seconds: TimeInterval) {
        guard let engine else { return }
        Task { await engine.seek(to: max(0, seconds)) }
    }

    func setRate(_ rate: Float) { engine?.setRate(rate) }

    func selectAudioTrack(id: Int) { engine?.selectAudioTrack(index: id) }

    func selectSubtitleTrack(id: Int) {
        if id < 0 {
            engine?.clearSubtitle()
            subtitleText = nil
            onInfoChange?()
        } else {
            engine?.selectSubtitleTrack(index: id)
        }
    }

    func startPictureInPicture() {
        // غير مفعّل لهذا المحرك؛ PiP متاح عبر محرك AVPlayer
    }

    func setAspectFill(_ fill: Bool) {
        engine?.videoGravity = fill ? .resizeAspectFill : .resizeAspect
    }

    // MARK: مراقبة خصائص المحرك المنشورة

    private func observe() {
        guard let engine else { return }
        engine.$state
            .sink { [weak self] newState in
                Task { @MainActor in
                    guard let self else { return }
                    switch newState {
                    case .idle:
                        if self.state != .idle { self.state = .idle }
                    case .loading:
                        self.state = .loading
                    case .playing:
                        self.state = .playing
                    case .paused:
                        self.state = .paused
                    case .seeking:
                        self.state = .buffering
                    case .ended:
                        self.state = .ended
                    case .error(let message):
                        self.state = .failed(message)
                    }
                }
            }
            .store(in: &cancellables)
        engine.clock.$currentTime
            .sink { [weak self] time in
                Task { @MainActor in
                    guard let self else { return }
                    self.currentTime = time
                    // ساعة المحرك تنبض ~10 مرات بالثانية؛ نمرر مرتين فقط
                    if abs(time - self.lastReportedTime) >= 0.4 {
                        self.lastReportedTime = time
                        self.onTimeChange?(time, self.duration)
                    }
                }
            }
            .store(in: &cancellables)
        engine.$duration
            .sink { [weak self] total in
                Task { @MainActor in
                    guard let self else { return }
                    self.duration = total
                    self.onTimeChange?(self.currentTime, total)
                }
            }
            .store(in: &cancellables)
        engine.$subtitleCues
            .sink { [weak self] cues in
                Task { @MainActor in
                    guard let self else { return }
                    let text = cues.compactMap { $0.text }
                        .joined(separator: "\n")
                    self.subtitleText = text.isEmpty ? nil : text
                    self.onInfoChange?()
                }
            }
            .store(in: &cancellables)
        engine.$audioTracks
            .sink { [weak self] _ in
                Task { @MainActor in self?.onInfoChange?() }
            }
            .store(in: &cancellables)
        engine.$subtitleTracks
            .sink { [weak self] _ in
                Task { @MainActor in self?.onInfoChange?() }
            }
            .store(in: &cancellables)
        engine.$videoFormat
            .sink { [weak self] _ in
                Task { @MainActor in self?.onInfoChange?() }
            }
            .store(in: &cancellables)
    }
}
