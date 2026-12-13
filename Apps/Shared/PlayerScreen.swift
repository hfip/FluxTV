import FluxCore
import SwiftUI
#if os(iOS)
import MediaPlayer
import UIKit
#endif

/// شاشة المشغّل المشتركة بين iOS وtvOS مع HUD وTimeshift والأرشيف.
struct PlayerScreen: View {
    let channel: Channel
    let channels: [Channel]
    @ObservedObject var library: LibraryViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var useAVPlayer = false

    var body: some View {
        PlayerContentView(
            channel: channel,
            channels: channels,
            library: library,
            engine: useAVPlayer ? AVPlayerEngine() : VLCPlaybackEngine(),
            onUseAVPlayer: { useAVPlayer = true },
            onClose: { dismiss() }
        )
        .id(useAVPlayer)
        .background(.black)
    }
}

private struct PlayerContentView: View {
    @ObservedObject var library: LibraryViewModel
    let onUseAVPlayer: () -> Void
    let onClose: () -> Void
    @StateObject private var viewModel: PlayerViewModel
    @State private var guide: EPGGuide?
    @State private var scrubValue: Double?
    @State private var showControls = true
    @State private var aspectFill = false
    #if os(iOS)
    @State private var gestureIndicator: String?
    @State private var dragStartBrightness: CGFloat?
    @State private var dragStartVolume: Float?
    #endif

    init(channel: Channel, channels: [Channel], library: LibraryViewModel,
         engine: any PlaybackEngine,
         onUseAVPlayer: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.library = library
        self.onUseAVPlayer = onUseAVPlayer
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
                        Button("use_avplayer") { onUseAVPlayer() }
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
                if viewModel.channel.supportsServerCatchup {
                    Label("archive_badge", systemImage: "clock.arrow.circlepath")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.cyan)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                tracksMenu
                rateMenu
                glassButton(aspectFill ? "rectangle.arrowtriangle.2.inward"
                                       : "rectangle.arrowtriangle.2.outward") {
                    aspectFill.toggle()
                    viewModel.engine.setAspectFill(aspectFill)
                }
                .accessibilityLabel(Text("aspect_fill"))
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

            // الأسفل: العنوان وشريط تقدم كبسولة ووظائف البث
            VStack(alignment: .leading, spacing: 12) {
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
                }

                if viewModel.duration > 0, viewModel.mode != .live {
                    HStack(spacing: 14) {
                        Text(Self.timeText(scrubValue ?? viewModel.currentTime))
                            .font(.callout.monospacedDigit()).foregroundStyle(.white)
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
                        #else
                        ProgressView(value: min(1, max(0, viewModel.currentTime / max(1, viewModel.duration))))
                            .tint(.orange)
                        #endif
                        Text("-\(Self.timeText(max(0, viewModel.duration - (scrubValue ?? viewModel.currentTime))))")
                            .font(.callout.monospacedDigit()).foregroundStyle(.white)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: Capsule())
                }

                HStack(spacing: 22) {
                    Button {
                        viewModel.goLive()
                    } label: {
                        if viewModel.mode == .timeshiftLocal, !viewModel.isAtLiveEdge {
                            Text("-\(Self.timeText(viewModel.liveDelay))")
                                .font(.callout.monospacedDigit().weight(.bold))
                        } else {
                            Label("live", systemImage: "dot.radiowaves.left.and.right")
                                .font(.callout.weight(.bold))
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(viewModel.isAtLiveEdge && viewModel.mode != .archive
                                     ? .red : .white)

                    glassButton("backward.end.fill", size: 44) { viewModel.zapPrevious() }
                    glassButton("gobackward.30", size: 44) { viewModel.seek(by: -30) }
                    glassButton("goforward.30", size: 44) { viewModel.seek(by: 30) }
                    glassButton("forward.end.fill", size: 44) { viewModel.zapNext() }
                    timeshiftMenu
                    archiveMenu
                    Spacer()
                }
                .environment(\.layoutDirection, .leftToRight)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 22)
            .background(
                LinearGradient(colors: [.clear, .black.opacity(0.55)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .bottom)
            )
        }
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
                .frame(width: 44, height: 44)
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
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
        }
    }

    private var tracksMenu: some View {
        Menu {
            Menu("audio_tracks") {
                ForEach(viewModel.engine.audioTracks) { track in
                    Button(track.name) { viewModel.engine.selectAudioTrack(id: track.id) }
                }
            }
            Menu("subtitle_tracks") {
                ForEach(viewModel.engine.subtitleTracks) { track in
                    Button(track.name) { viewModel.engine.selectSubtitleTrack(id: track.id) }
                }
            }
            if viewModel.engine.supportsPictureInPicture {
                Button("PiP") { viewModel.engine.startPictureInPicture() }
            }
        } label: {
            Image(systemName: "captions.bubble.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(.ultraThinMaterial, in: Circle())
        }
    }

    private var rateMenu: some View {
        Menu {
            ForEach([Float(0.5), 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                Button("\(rate, specifier: "%.2g")x") { viewModel.setRate(rate) }
            }
        } label: {
            Image(systemName: "gauge.with.needle.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(.ultraThinMaterial, in: Circle())
        }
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
