import Foundation
import SwiftUI

public enum PlayerMode: Equatable, Sendable {
    case live
    case timeshiftLocal
    case archive
    /// فيلم أو حلقة: له مدة معروفة وشريط تقديم دائماً.
    case vod
}

/// نموذج عرض المشغّل: يدير المحرك وTimeshift المحلي وأرشيف الخادم والتنقل بين القنوات.
@MainActor
public final class PlayerViewModel: ObservableObject {
    @Published public private(set) var channel: Channel
    @Published public private(set) var state: PlaybackState = .idle
    @Published public private(set) var currentTime: TimeInterval = 0
    @Published public private(set) var duration: TimeInterval = 0
    @Published public private(set) var mode: PlayerMode = .live
    @Published public private(set) var bufferedSeconds: TimeInterval = 0
    @Published public var bufferCapacityMinutes: Int = 30
    /// شارات معلومات البث من المحرك الحالي (قد تكون فارغة).
    @Published public private(set) var streamBadges: [String] = []
    /// نص الترجمة الحالي إن سلّمه المحرك للتطبيق ليرسمه.
    @Published public private(set) var subtitleText: String?

    public let engine: any PlaybackEngine
    private var proxy: TimeshiftProxy?
    private let channels: [Channel]
    private let xtreamClientProvider: (Channel) -> XtreamClient?

    public init(
        channel: Channel,
        channels: [Channel],
        engine: any PlaybackEngine,
        xtreamClientProvider: @escaping (Channel) -> XtreamClient? = { _ in nil }
    ) {
        self.channel = channel
        self.channels = channels
        self.engine = engine
        self.xtreamClientProvider = xtreamClientProvider
        engine.onStateChange = { [weak self] newState in
            Task { @MainActor in self?.state = newState }
        }
        engine.onTimeChange = { [weak self] current, total in
            Task { @MainActor in
                guard let self else { return }
                self.currentTime = current
                self.duration = total
                self.refreshStreamInfo()
            }
        }
        engine.onInfoChange = { [weak self] in
            Task { @MainActor in self?.refreshStreamInfo() }
        }
    }

    public var isPlaying: Bool { state == .playing || state == .buffering }

    /// التأخير عن البث الحي بالثواني داخل نافذة Timeshift المحلية.
    public var liveDelay: TimeInterval {
        guard mode == .timeshiftLocal, duration > 0 else { return 0 }
        return max(0, duration - currentTime)
    }

    public var isAtLiveEdge: Bool { liveDelay < 8 }

    /// هل المحتوى الحالي فيلم/حلقة وليس قناة مباشرة؟
    public var isVOD: Bool {
        let path = channel.streamURL.path.lowercased()
        return path.contains("/movie/") || path.contains("/series/")
            || channel.id.contains("/movie-") || channel.id.contains("/ep-")
    }

    public func start() {
        mode = isVOD ? .vod : .live
        engine.load(url: channel.streamURL)
        engine.play()
    }

    private func refreshStreamInfo() {
        let badges = engine.streamBadges
        if badges != streamBadges { streamBadges = badges }
        let text = engine.subtitleText
        if text != subtitleText { subtitleText = text }
    }

    /// تبديل المحتوى داخل المشغّل نفسه (من شرائح المفضلة/الأخيرة/المباريات).
    public func play(_ newChannel: Channel) {
        channel = newChannel
        proxy?.stop()
        proxy = nil
        bufferedSeconds = 0
        streamBadges = []
        subtitleText = nil
        start()
    }

    public func stop() {
        proxy?.stop()
        proxy = nil
        engine.stop()
        engine.detach()
    }

    public func togglePlayPause() {
        if engine.isPlaying {
            engine.pause()
        } else {
            engine.play()
        }
    }

    public func seek(by seconds: TimeInterval) {
        engine.seek(to: max(0, currentTime + seconds))
    }

    public func seek(to seconds: TimeInterval) {
        engine.seek(to: max(0, seconds))
    }

    public func setRate(_ rate: Float) {
        engine.setRate(rate)
    }

    /// تفعيل Timeshift المحلي: يبدأ البروكسي ويحوّل التشغيل إلى النافذة المحفوظة.
    public func enableLocalTimeshift() async {
        guard mode != .timeshiftLocal else { return }
        let proxy = TimeshiftProxy(configuration: TimeshiftConfiguration(
            capacityMinutes: bufferCapacityMinutes))
        proxy.onUpdate = { [weak self] buffered in
            Task { @MainActor in self?.bufferedSeconds = buffered }
        }
        self.proxy = proxy
        do {
            try await proxy.start(sourceURL: channel.streamURL)
            mode = .timeshiftLocal
            engine.load(url: proxy.localPlaylistURL)
            engine.play()
        } catch {
            state = .failed(error.localizedDescription)
            proxy.stop()
            self.proxy = nil
        }
    }

    public func disableLocalTimeshift() {
        proxy?.stop()
        proxy = nil
        bufferedSeconds = 0
        start()
    }

    /// العودة إلى حافة البث الحي داخل النافذة المحلية.
    public func goLive() {
        if mode == .timeshiftLocal, duration > 0 {
            engine.seek(to: max(0, duration - 2))
            engine.play()
        } else if mode == .archive {
            start()
        }
    }

    /// تشغيل برنامج من أرشيف الخادم.
    public func playArchive(program: EPGProgram) {
        let minutes = max(1, Int(program.stop.timeIntervalSince(program.start) / 60))
        guard let url = CatchupResolver.archiveURL(
            channel: channel, start: program.start, durationMinutes: minutes,
            xtreamClient: xtreamClientProvider(channel)) else {
            state = .failed("archive-unavailable")
            return
        }
        proxy?.stop()
        proxy = nil
        mode = .archive
        engine.load(url: url)
        engine.play()
    }

    /// الرجوع دقائق عبر أرشيف الخادم إن دعمته القناة.
    public func playArchive(minutesAgo: Int, durationMinutes: Int = 120) {
        guard let url = CatchupResolver.archiveURL(
            channel: channel, minutesAgo: minutesAgo, durationMinutes: durationMinutes,
            xtreamClient: xtreamClientProvider(channel)) else {
            state = .failed("archive-unavailable")
            return
        }
        proxy?.stop()
        proxy = nil
        mode = .archive
        engine.load(url: url)
        engine.play()
    }

    // MARK: التنقل السريع بين القنوات

    public func zapNext() { zap(offset: 1) }
    public func zapPrevious() { zap(offset: -1) }

    private func zap(offset: Int) {
        guard let index = channels.firstIndex(where: { $0.id == channel.id }), !channels.isEmpty else { return }
        let next = (index + offset + channels.count) % channels.count
        channel = channels[next]
        proxy?.stop()
        proxy = nil
        bufferedSeconds = 0
        start()
    }
}
