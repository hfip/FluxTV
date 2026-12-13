import FluxCore
import SwiftUI
#if os(iOS)
import MediaPlayer
import UIKit
#endif

/// شاشة المشغّل المشتركة بين iOS وtvOS مع HUD وTimeshift والأرشيف.
/// المحرك: اختيار صريح من «تشغيل باستخدام» أو الاختيار المحفوظ (VLC افتراضياً)،
/// وتبديله من داخل المشغّل يعيد إنشاء الشاشة بالمحرك الجديد ويحفظ الاختيار.
struct PlayerScreen: View {
    let channel: Channel
    let channels: [Channel]
    @ObservedObject var library: LibraryViewModel
    var engineOverride: PlayerEngineKind?
    @Environment(\.dismiss) private var dismiss
    @State private var engineKind: PlayerEngineKind

    init(channel: Channel, channels: [Channel], library: LibraryViewModel,
         engineOverride: PlayerEngineKind? = nil) {
        self.channel = channel
        self.channels = channels
        self.library = library
        self.engineOverride = engineOverride
        _engineKind = State(initialValue: engineOverride ?? PlayerEngineKind.stored)
    }

    var body: some View {
        PlayerContentView(
            channel: channel,
            channels: channels,
            library: library,
            engine: engineKind.makeEngine(),
            engineKind: engineKind,
            onSwitchEngine: { kind in
                kind.store()
                engineKind = kind
            },
            onClose: { dismiss() }
        )
        .id(engineKind)
        .background(.black)
    }
}

/// مؤقت إيقاف التشغيل داخل المشغّل.
enum SleepTimerOption: Equatable {
    case off
    case minutes(Int)
    case endOfEpisode
}

private struct PlayerContentView: View {
    @ObservedObject var library: LibraryViewModel
    let engineKind: PlayerEngineKind
    let onSwitchEngine: (PlayerEngineKind) -> Void
    let onClose: () -> Void
    @StateObject private var viewModel: PlayerViewModel
    @State private var guide: EPGGuide?
    @State private var scrubValue: Double?
    @State private var showControls = true
    @State private var aspectFill = false
    @State private var sleepTimer: SleepTimerOption = .off
    @State private var showInfo = false
    #if os(iOS)
    @State private var gestureIndicator: String?
    @State private var dragStartBrightness: CGFloat?
    @State private var dragStartVolume: Float?
    #endif

    init(channel: Channel, channels: [Channel], library: LibraryViewModel,
         engine: any PlaybackEngine, engineKind: PlayerEngineKind,
         onSwitchEngine: @escaping (PlayerEngineKind) -> Void,
         onClose: @escaping () -> Void) {
        self.library = library
        self.engineKind = engineKind
        self.onSwitchEngine = onSwitchEngine
        self.onClose = onClose
        _viewModel = StateObject(wrappedValue: PlayerViewModel(
            channel: channel,
            channels: channels,
            engine: engine,
            xtreamClientProvider: { [weak library] channel in
                library?.xtreamClient(for: channel)
            }
        ))
    }

    private var nowNext: (now: EPGProgram?, next: EPGProgram?) {
        guard let guide, let epgID = viewModel.channel.epgChannelID else { return (nil, nil) }
        return guide.nowNext(channelID: epgID)
    }

    private var pastPrograms: [EPGProgram] {
        guard let guide, let epgID = viewModel.channel.epgChannelID else { return [] }
        let now = Date()
        return guide.programs(channelID: epgID, from: now.addingTimeInterval(-86_400), to: now)
            .filter { $0.stop <= now && CatchupResolver.isWithinArchive(channel: viewModel.channel, programStart: $0.start) }
            .sorted { $0.start > $1.start }
    }

    var body: some View {
        ZStack {
            PlaybackSurfaceView(engine: viewModel.engine)
                .ignoresSafeArea()

            #if os(iOS)
            HStack(spacing: 0) {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(count: 2) { viewModel.seek(by: -10) }
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(count: 2) { viewModel.seek(by: 10) }
            }
            .ignoresSafeArea()
            #endif

            if viewModel.state == .loading || viewModel.state == .buffering {
                ProgressView().controlSize(.large).tint(.white)
            }

            if case .failed = viewModel.state {
                VStack(spacing: 20) {
                    Text("playback_failed").font(.title3).foregroundStyle(.white)
                    HStack(spacing: 16) {
                        Button("retry") { viewModel.start() }
                        Menu("play_with") {
                            ForEach(PlayerEngineKind.allCases) { kind in
                                Button {
                                    onSwitchEngine(kind)
                                } label: {
                                    Label(kind.displayName,
                                          systemImage: kind == engineKind
                                            ? "checkmark" : "play.rectangle")
                                }
                            }
                        }
                    }
                }
            }

            #if os(iOS)
            if let gestureIndicator {
                Text(gestureIndicator)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(.black.opacity(0.55))
                    .clipShape(Capsule())
            }
            #endif

            if let subtitle = viewModel.subtitleText, !subtitle.isEmpty {
                VStack {
                    Spacer()
                    Text(subtitle)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.65),
                                    in: RoundedRectangle(cornerRadius: 10))
                        .padding(.horizontal, 32)
                        .padding(.bottom, showControls ? 150 : 48)
                }
                .allowsHitTesting(false)
            }

            if showControls {
                controlsOverlay
            }
        }
        .onTapGesture { showControls.toggle() }
        #if os(iOS)
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onChanged { value in
                    let width = UIScreen.main.bounds.width
                    let delta = Float(-value.translation.height / 300)
                    if value.startLocation.x < width / 2 {
                        if dragStartBrightness == nil { dragStartBrightness = UIScreen.main.brightness }
                        let level = min(1, max(0, (dragStartBrightness ?? 0.5) + CGFloat(delta)))
                        UIScreen.main.brightness = level
                        gestureIndicator = "☀ \(Int(level * 100))%"
                    } else {
                        if dragStartVolume == nil { dragStartVolume = Self.systemVolume() }
                        let level = min(1, max(0, (dragStartVolume ?? 0.5) + delta))
                        Self.setSystemVolume(level)
                        gestureIndicator = "🔊 \(Int(level * 100))%"
                    }
                }
                .onEnded { _ in
                    dragStartBrightness = nil
                    dragStartVolume = nil
                    gestureIndicator = nil
                }
        )
        #endif
        .task {
            viewModel.start()
            await loadGuide()
        }
        .task(id: sleepTimer) {
            guard case .minutes(let minutes) = sleepTimer else { return }
            try? await Task.sleep(nanoseconds: UInt64(minutes) * 60 * 1_000_000_000)
            guard !Task.isCancelled else { return }
            viewModel.engine.pause()
            sleepTimer = .off
            showControls = true
        }
        .onChange(of: viewModel.state) { _, newState in
            if newState == .ended, sleepTimer == .endOfEpisode {
                sleepTimer = .off
                onClose()
            }
        }
        .sheet(isPresented: $showInfo) { infoSheet }
        .onDisappear { viewModel.stop() }
        #if os(tvOS)
        .onPlayPauseCommand { viewModel.togglePlayPause() }
        .onExitCommand { onClose() }
        #endif
    }

    /// زر دائري زجاجي على طراز المشغّلات السينمائية.
    private func glassButton(_ systemImage: String, size: CGFloat = 46,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(.ultraThinMaterial, in: Circle())
                .overlay { Circle().stroke(Color.white.opacity(0.18), lineWidth: 1) }
        }
        .buttonStyle(.plain)
    }

    private var controlsOverlay: some View {
        VStack(spacing: 0) {
            // الشريط العلوي: إغلاق ومسارات وسرعة ونسبة عرض
            HStack(spacing: 14) {
                glassButton("xmark") { onClose() }
                    .accessibilityLabel(Text("close"))
                Spacer()
                if viewModel.mode != .vod {
                    liveButton
                    timeshiftMenu
                    archiveMenu
                }
                settingsMenu
            }
            .padding(.horizontal, 22)
            .padding(.top, 18)

            Spacer()

            // أزرار مركزية دائرية: رجوع 10، تشغيل/إيقاف كبير، تقديم 10
            HStack(spacing: 42) {
                glassButton("gobackward.10", size: 66) { viewModel.seek(by: -10) }
                Button {
                    viewModel.togglePlayPause()
                } label: {
                    Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 96, height: 96)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay { Circle().stroke(Color.white.opacity(0.25), lineWidth: 1) }
                }
                .buttonStyle(.plain)
                glassButton("goforward.10", size: 66) { viewModel.seek(by: 10) }
            }
            .environment(\.layoutDirection, .leftToRight)

            Spacer()

            // الأسفل: العنوان وشريط تقديم واضح عريض
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(viewModel.channel.name)
                        .font(.title2.weight(.bold))
                        .lineLimit(1)
                        .foregroundStyle(.white)
                    if let now = nowNext.now {
                        Text(now.title).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                    }
                    if let next = nowNext.next {
                        Text(next.title).font(.callout)
                            .foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                    if !viewModel.streamBadges.isEmpty {
                        HStack(spacing: 8) {
                            ForEach(viewModel.streamBadges, id: \.self) { badge in
                                Text(badge)
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(.white.opacity(0.16), in: Capsule())
                                    .overlay { Capsule().stroke(Color.white.opacity(0.25), lineWidth: 1) }
                            }
                        }
                        .environment(\.layoutDirection, .leftToRight)
                    }
                }

                chipsRow

                if viewModel.duration > 0, viewModel.mode != .live {
                    VStack(spacing: 4) {
                        #if os(iOS)
                        Slider(
                            value: Binding(
                                get: { scrubValue ?? viewModel.currentTime },
                                set: { scrubValue = $0 }
                            ),
                            in: 0...max(1, viewModel.duration),
                            onEditingChanged: { editing in
                                if !editing, let value = scrubValue {
                                    viewModel.seek(to: value)
                                    scrubValue = nil
                                }
                            }
                        )
                        .tint(.orange)
                        .controlSize(.large)
                        #else
                        ProgressView(value: min(1, max(0, viewModel.currentTime / max(1, viewModel.duration))))
                            .tint(.orange)
                            .scaleEffect(y: 2.2)
                        #endif
                        HStack {
                            Text(Self.timeText(scrubValue ?? viewModel.currentTime))
                            Spacer()
                            Text("-\(Self.timeText(max(0, viewModel.duration - (scrubValue ?? viewModel.currentTime))))")
                        }
                        .font(.callout.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.white)
                        .environment(\.layoutDirection, .leftToRight)
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 26)
            .background(
                LinearGradient(colors: [.clear, .black.opacity(0.55)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .bottom)
            )
        }
    }

    /// زر العودة للبث الحي / مؤشر التأخير في الشريط العلوي.
    private var liveButton: some View {
        Button {
            viewModel.goLive()
        } label: {
            Group {
                if viewModel.mode == .timeshiftLocal, !viewModel.isAtLiveEdge {
                    Text("-\(Self.timeText(viewModel.liveDelay))")
                        .font(.callout.monospacedDigit().weight(.bold))
                } else {
                    Label("live", systemImage: "dot.radiowaves.left.and.right")
                        .font(.callout.weight(.bold))
                }
            }
            .foregroundStyle(viewModel.isAtLiveEdge && viewModel.mode != .archive
                             ? .red : .white)
            .padding(.horizontal, 16)
            .frame(height: 46)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay { Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1) }
        }
        .buttonStyle(.plain)
    }

    private var timeshiftMenu: some View {
        Menu {
            if viewModel.mode == .timeshiftLocal {
                Button("disable_timeshift", role: .destructive) {
                    viewModel.disableLocalTimeshift()
                }
            } else {
                Button("enable_timeshift") {
                    Task { await viewModel.enableLocalTimeshift() }
                }
            }
            Picker("buffer_minutes", selection: $viewModel.bufferCapacityMinutes) {
                Text("15").tag(15)
                Text("30").tag(30)
                Text("60").tag(60)
            }
        } label: {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(.ultraThinMaterial, in: Circle())
        }
    }

    @ViewBuilder
    private var archiveMenu: some View {
        if viewModel.channel.supportsServerCatchup {
            Menu {
                if pastPrograms.isEmpty {
                    Button("archive_programs") {}.disabled(true)
                }
                ForEach(pastPrograms.prefix(20)) { program in
                    Button {
                        viewModel.playArchive(program: program)
                    } label: {
                        Text("\(Self.clockText(program.start))  \(program.title)")
                    }
                }
                Divider()
                Button("-30") { viewModel.playArchive(minutesAgo: 30) }
                Button("-60") { viewModel.playArchive(minutesAgo: 60) }
                Button("-120") { viewModel.playArchive(minutesAgo: 120) }
            } label: {
                Image(systemName: "archivebox.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(.ultraThinMaterial, in: Circle())
            }
        }
    }

    /// قائمة إعدادات المشغّل على طراز المرجع: مؤقت إيقاف، محرك، أبعاد،
    /// ترجمات، صوت، سرعة، وPiP إن دعمه المحرك.
    private var settingsMenu: some View {
        Menu {
            Menu {
                sleepButton(.off, key: "sleep_off")
                ForEach([15, 30, 45, 60], id: \.self) { minutes in
                    Button {
                        sleepTimer = .minutes(minutes)
                    } label: {
                        Label("\(minutes) " + String(localized: "minutes"),
                              systemImage: sleepTimer == .minutes(minutes)
                                ? "checkmark" : "moon.zzz")
                    }
                }
                sleepButton(.endOfEpisode, key: "sleep_end_episode")
            } label: {
                Label("sleep_timer", systemImage: "moon.zzz.fill")
            }

            Menu {
                ForEach(PlayerEngineKind.allCases) { kind in
                    Button {
                        onSwitchEngine(kind)
                    } label: {
                        Label(kind.displayName,
                              systemImage: kind == engineKind
                                ? "checkmark" : "play.rectangle")
                    }
                }
                Divider()
                Button {
                    ExternalPlayer.openInVLC(url: viewModel.channel.streamURL)
                } label: {
                    Label("open_in_vlc", systemImage: "arrow.up.forward.app")
                }
                Button {
                    ExternalPlayer.openInInfuse(url: viewModel.channel.streamURL)
                } label: {
                    Label("open_in_infuse", systemImage: "arrow.up.forward.app")
                }
            } label: {
                Label("player_engine", systemImage: "cpu")
            }

            Menu {
                Button {
                    aspectFill = false
                    viewModel.engine.setAspectFill(false)
                } label: {
                    Label("aspect_fit",
                          systemImage: aspectFill ? "rectangle" : "checkmark")
                }
                Button {
                    aspectFill = true
                    viewModel.engine.setAspectFill(true)
                } label: {
                    Label("aspect_fill",
                          systemImage: aspectFill ? "checkmark" : "rectangle.fill")
                }
            } label: {
                Label("aspect_ratio", systemImage: "aspectratio")
            }

            Menu {
                Button {
                    viewModel.engine.selectSubtitleTrack(id: -1)
                } label: {
                    Label("subtitles_off", systemImage: "captions.bubble")
                }
                ForEach(viewModel.engine.subtitleTracks) { track in
                    Button(track.name) {
                        viewModel.engine.selectSubtitleTrack(id: track.id)
                    }
                }
            } label: {
                Label("subtitle_tracks", systemImage: "captions.bubble.fill")
            }

            Menu {
                ForEach(viewModel.engine.audioTracks) { track in
                    Button(track.name) {
                        viewModel.engine.selectAudioTrack(id: track.id)
                    }
                }
            } label: {
                Label("audio_tracks", systemImage: "speaker.wave.2.fill")
            }

            Menu {
                ForEach([Float(0.5), 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                    Button("\(rate, specifier: "%.2g")x") { viewModel.setRate(rate) }
                }
            } label: {
                Label("speed", systemImage: "gauge.with.needle.fill")
            }

            if viewModel.engine.supportsPictureInPicture {
                Button {
                    viewModel.engine.startPictureInPicture()
                } label: {
                    Label("PiP", systemImage: "pip.enter")
                }
            }
        } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel(Text("player_settings"))
    }

    private func sleepButton(_ option: SleepTimerOption,
                             key: LocalizedStringKey) -> some View {
        Button {
            sleepTimer = option
        } label: {
            Label(key, systemImage: sleepTimer == option ? "checkmark" : "moon.zzz")
        }
    }

    /// شرائح سفلية: معلومات، المفضلة، الأخيرة، والمباريات للبث المباشر.
    private var chipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                chip(key: "info", systemImage: "info.circle") { showInfo = true }

                Menu {
                    if library.favoriteChannels.isEmpty {
                        Button("no_favorites") {}.disabled(true)
                    }
                    ForEach(library.favoriteChannels.prefix(30)) { channel in
                        Button(channel.name) {
                            library.markWatched(channel)
                            viewModel.play(channel)
                        }
                    }
                } label: {
                    chipLabel(key: "tab_favorites", systemImage: "star.fill")
                }

                Menu {
                    let recent = library.state.recentItems.prefix(30)
                    if recent.isEmpty {
                        Button("recently_watched") {}.disabled(true)
                    }
                    ForEach(Array(recent)) { item in
                        Button(item.name) {
                            library.markWatched(item.asChannel)
                            viewModel.play(item.asChannel)
                        }
                    }
                } label: {
                    chipLabel(key: "recently_watched", systemImage: "clock.arrow.circlepath")
                }

                if viewModel.mode != .vod, !library.sportsChannels.isEmpty {
                    Menu {
                        ForEach(library.sportsChannels.prefix(30)) { channel in
                            Button(channel.name) {
                                library.markWatched(channel)
                                viewModel.play(channel)
                            }
                        }
                    } label: {
                        chipLabel(key: "tab_sports", systemImage: "sportscourt.fill")
                    }
                }
            }
        }
    }

    private func chip(key: LocalizedStringKey, systemImage: String,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            chipLabel(key: key, systemImage: systemImage)
        }
        .buttonStyle(.plain)
    }

    private func chipLabel(key: LocalizedStringKey, systemImage: String) -> some View {
        Label(key, systemImage: systemImage)
            .font(.callout.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay { Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1) }
    }

    /// ورقة معلومات المحتوى والمحرك والبث الحالي.
    private var infoSheet: some View {
        NavigationStack {
            List {
                LabeledContent("info_title", value: viewModel.channel.name)
                if let group = viewModel.channel.groupTitle {
                    LabeledContent("info_category", value: group)
                }
                if let now = nowNext.now {
                    LabeledContent("info_now", value: now.title)
                }
                if let next = nowNext.next {
                    LabeledContent("info_next", value: next.title)
                }
                LabeledContent("player_engine", value: engineKind.displayName)
                if !viewModel.streamBadges.isEmpty {
                    LabeledContent("info_stream",
                                   value: viewModel.streamBadges.joined(separator: " · "))
                }
                if viewModel.duration > 0 {
                    LabeledContent("info_duration",
                                   value: Self.timeText(viewModel.duration))
                }
            }
            .navigationTitle("info")
            #if os(iOS)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("close") { showInfo = false }
                }
            }
            #endif
        }
        .modifier(MediumDetentIfAvailable())
    }

    private func loadGuide() async {
        guard let source = library.source(for: viewModel.channel),
              let epgURL = source.epgURL else { return }
        guide = try? await XMLTVParser.fetchAndParse(url: epgURL)
    }

    #if os(iOS)
    private static func volumeSlider() -> UISlider? {
        let volumeView = MPVolumeView(frame: .zero)
        return volumeView.subviews.compactMap { $0 as? UISlider }.first
    }

    private static func systemVolume() -> Float {
        volumeSlider()?.value ?? 0.5
    }

    private static func setSystemVolume(_ value: Float) {
        volumeSlider()?.value = value
    }
    #endif

    static func timeText(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    static func clockText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
