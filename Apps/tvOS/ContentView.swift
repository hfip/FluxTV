import CoreImage.CIFilterBuiltins
import FluxCore
import SwiftUI

private enum Section: String, CaseIterable, Identifiable {
    case home, live, movies, series, sports, guide, favorites, setup, settings
    var id: String { rawValue }

    var titleKey: LocalizedStringKey {
        switch self {
        case .home: return "tab_home"
        case .live: return "tab_live"
        case .movies: return "tab_movies"
        case .series: return "tab_series"
        case .sports: return "tab_sports"
        case .guide: return "tab_guide"
        case .favorites: return "tab_favorites"
        case .setup: return "tab_setup"
        case .settings: return "tab_settings"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .live: return "tv.fill"
        case .movies: return "film.fill"
        case .series: return "rectangle.stack.fill"
        case .sports: return "sportscourt.fill"
        case .guide: return "list.bullet.rectangle"
        case .favorites: return "star.fill"
        case .setup: return "qrcode"
        case .settings: return "gearshape.fill"
        }
    }
}

struct ContentView: View {
    @StateObject private var library = LibraryViewModel()
    @State private var selection: Section = .home
    @FocusState private var focusedSection: Section?

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 28) {
                Text("Klash")
                    .font(.system(size: 54, weight: .bold, design: .rounded))
                    .padding(.bottom, 24)
                ForEach(Section.allCases) { section in
                    Button {
                        selection = section
                    } label: {
                        Label(section.titleKey, systemImage: section.systemImage)
                            .font(.title3.weight(selection == section ? .semibold : .regular))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .focused($focusedSection, equals: section)
                }
                Spacer()
                Text("FluxCore \(FluxCoreInfo.version)")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
            }
            .frame(width: 420)
            .padding(60)
            .background(.ultraThinMaterial)

            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.03, green: 0.05, blue: 0.10), .black],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                switch selection {
                case .home:
                    HomePane(library: library)
                case .live:
                    ChannelListPane(library: library, channels: library.visibleChannels, titleKey: "tab_live")
                case .movies:
                    NavigationStack {
                        MoviesView(library: library)
                            .navigationTitle("tab_movies")
                    }
                case .series:
                    NavigationStack {
                        SeriesView(library: library)
                            .navigationTitle("tab_series")
                    }
                case .sports:
                    NavigationStack {
                        SportsView(library: library)
                            .navigationTitle("tab_sports")
                    }
                case .guide:
                    NavigationStack {
                        GuideView(library: library)
                            .navigationTitle("tab_guide")
                    }
                case .favorites:
                    ChannelListPane(library: library, channels: library.favoriteChannels, titleKey: "tab_favorites")
                case .setup:
                    SetupPane(library: library)
                case .settings:
                    SettingsPane(library: library)
                }
            }
        }
        .defaultFocus($focusedSection, .home)
    }
}

private struct HomePane: View {
    @ObservedObject var library: LibraryViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("tab_home").font(.system(size: 64, weight: .bold, design: .rounded))
            Text("home_subtitle").font(.title2).foregroundStyle(.secondary)
            if library.allChannels.isEmpty {
                Text("home_empty").font(.title3).foregroundStyle(.secondary)
            }
            if !library.recentChannels.isEmpty {
                Text("recently_watched").font(.title3.weight(.semibold))
                ForEach(library.recentChannels.prefix(6)) { channel in
                    Text(channel.name).font(.title3)
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(80)
    }
}

private struct ChannelListPane: View {
    @ObservedObject var library: LibraryViewModel
    let channels: [Channel]
    let titleKey: LocalizedStringKey
    @State private var selectedCategory: String?
    @State private var displayCount = 60
    @State private var selected: Channel?
    @State private var playing: Channel?
    @State private var playEngine: PlayerEngineKind?
    @State private var pendingLocked: Channel?

    private func play(_ channel: Channel, engine: PlayerEngineKind?) {
        playEngine = engine
        if library.isCategoryLocked(channel.groupTitle), ParentalLock.isPINSet {
            pendingLocked = channel
        } else {
            library.markWatched(channel)
            playing = channel
        }
    }

    private var categories: [(name: String, count: Int)] {
        channels.groupedByCategory().map { (name: $0.category, count: $0.channels.count) }
    }

    private var shownChannels: [Channel] {
        guard let selectedCategory else { return channels }
        return channels.filter { $0.groupTitle == selectedCategory }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 60) {
            // قائمة الفئات بعدّادات، والنقر يعرض فئة واحدة فقط.
            VStack(alignment: .leading, spacing: 20) {
                Text(titleKey).font(.system(size: 56, weight: .bold, design: .rounded))
                if channels.isEmpty {
                    Text("home_empty").font(.title3).foregroundStyle(.secondary)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            Button {
                                selectedCategory = nil
                                displayCount = 60
                            } label: {
                                HStack {
                                    Text("all_channels")
                                    Spacer()
                                    Text("\(channels.count)").foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            ForEach(categories, id: \.name) { category in
                                Button {
                                    selectedCategory = category.name
                                    displayCount = 60
                                } label: {
                                    HStack {
                                        Text(category.name).lineLimit(1)
                                        Spacer()
                                        Text("\(category.count)")
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        .padding(.vertical, 20)
                    }
                }
            }
            .frame(width: 560, alignment: .leading)

            // قنوات الفئة المختارة بعرض مقسّم.
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(shownChannels.prefix(displayCount)) { channel in
                        Button {
                            selected = channel
                            library.markWatched(channel)
                        } label: {
                            HStack(spacing: 20) {
                                CachedImage(url: channel.logoURL, targetWidth: 180,
                                            contentMode: .fit, systemImage: "tv")
                                    .frame(width: 80, height: 56)
                                    .clipped()
                                Text(channel.name).font(.title3).lineLimit(1)
                                Spacer()
                                if channel.supportsServerCatchup {
                                    Label("archive_badge",
                                          systemImage: "clock.arrow.circlepath")
                                        .font(.callout)
                                }
                                if library.isFavorite(channel) {
                                    Image(systemName: "star.fill")
                                        .foregroundStyle(.yellow)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .modifier(ChannelContextMenu(
                            channel: channel, library: library,
                            onPlay: { play(channel, engine: $0) }))
                    }
                    if displayCount < shownChannels.count {
                        Button("show_all") { displayCount += 60 }
                    }
                }
                .padding(.vertical, 20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let channel = selected {
                VStack(alignment: .leading, spacing: 20) {
                    Text(channel.name).font(.system(size: 44, weight: .bold, design: .rounded))
                    if let group = channel.groupTitle {
                        Text(group).font(.title3).foregroundStyle(.secondary)
                    }
                    if let days = channel.catchupDays {
                        Label("archive_badge", systemImage: "clock.arrow.circlepath")
                            .font(.title3)
                        Text("\(days)").font(.title3).foregroundStyle(.secondary)
                    }
                    Button {
                        play(channel, engine: nil)
                    } label: {
                        Label("tab_live", systemImage: "play.fill")
                    }
                    Menu {
                        ForEach(PlayerEngineKind.allCases) { kind in
                            Button(kind.displayName) { play(channel, engine: kind) }
                        }
                    } label: {
                        Label("play_with", systemImage: "play.circle")
                    }
                    Button {
                        library.toggleFavorite(channel)
                    } label: {
                        Label("tab_favorites",
                              systemImage: library.isFavorite(channel) ? "star.fill" : "star")
                    }
                    Spacer()
                }
                .frame(width: 460, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(80)
        .fullScreenCover(item: $playing) { channel in
            PlayerScreen(channel: channel, channels: shownChannels, library: library,
                         engineOverride: playEngine)
        }
        .sheet(item: $pendingLocked) { channel in
            PINPromptView { playing = channel }
        }
    }
}

/// شاشة الإعداد: خادم محلي وQR لاستقبال القوائم من الآيفون.
private struct SetupPane: View {
    @ObservedObject var library: LibraryViewModel
    @State private var uploader = LocalWebUploader()
    @State private var isRunning = false
    @State private var lastMessage: String?

    var body: some View {
        HStack(spacing: 80) {
            VStack(alignment: .leading, spacing: 24) {
                Text("tab_setup").font(.system(size: 56, weight: .bold, design: .rounded))
                Text("setup_instructions").font(.title3).foregroundStyle(.secondary)
                if let url = uploader.localURL {
                    Text(url.absoluteString)
                        .font(.system(size: 36, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.cyan)
                } else {
                    Text("setup_waiting").font(.title3).foregroundStyle(.secondary)
                }
                if let lastMessage {
                    Text(lastMessage).font(.title3).foregroundStyle(.green)
                }
                if let error = library.errorMessage {
                    Text(error).font(.title3).foregroundStyle(.red)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let url = uploader.localURL, let qr = Self.qrImage(for: url.absoluteString) {
                Image(uiImage: qr)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 460, height: 460)
                    .padding(28)
                    .background(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 28))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(80)
        .onAppear { startUploader() }
        .onDisappear { uploader.stop() }
    }

    private func startUploader() {
        uploader.onStateChange = { ready in isRunning = ready }
        uploader.onSubmission = { submission in
            Task { @MainActor in
                switch submission {
                case .m3uURL(let name, let url):
                    await library.addM3U(name: name, url: url)
                case .m3uFile(let name, let text):
                    library.addM3UText(name: name, text: text)
                case .xtream(let name, let credentials):
                    await library.addXtream(name: name, credentials: credentials)
                }
                if library.errorMessage == nil {
                    lastMessage = "✓ \(library.allChannels.count)"
                }
            }
        }
        uploader.start()
    }

    static func qrImage(for string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

private struct SettingsPane: View {
    @ObservedObject var library: LibraryViewModel
    @State private var newPIN = ""
    @State private var pinIsSet = ParentalLock.isPINSet
    @AppStorage("episodeCardLayout") private var episodeCardLayout = "vertical"
    @AppStorage("playerEngine") private var playerEngine = "vlc"

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("tab_settings").font(.system(size: 56, weight: .bold, design: .rounded))
            Text("sources").font(.title2.weight(.semibold))
            if library.state.sources.isEmpty {
                Text("home_empty").font(.title3).foregroundStyle(.secondary)
            }
            ForEach(library.state.sources) { source in
                HStack(spacing: 32) {
                    VStack(alignment: .leading) {
                        Text(source.name).font(.title3)
                        Text(source.kind == .m3u ? "M3U" : "Xtream Codes")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("refresh") { Task { await library.refresh(source) } }
                    Button("delete", role: .destructive) { library.removeSource(source) }
                }
            }
            Text("parental_lock").font(.title2.weight(.semibold)).padding(.top, 24)
            HStack(spacing: 32) {
                SecureField("PIN", text: $newPIN)
                    .frame(width: 320)
                Button("set_pin") {
                    guard newPIN.count >= 4 else { return }
                    ParentalLock.setPIN(newPIN)
                    newPIN = ""
                    pinIsSet = true
                }
                .disabled(newPIN.count < 4)
                if pinIsSet {
                    Button("remove_pin", role: .destructive) {
                        ParentalLock.removePIN()
                        pinIsSet = false
                    }
                }
            }
            if pinIsSet {
                Text("locked_categories").font(.title3.weight(.semibold))
                ScrollView(.horizontal) {
                    HStack(spacing: 20) {
                        ForEach(library.allCategories, id: \.self) { category in
                            Button {
                                library.toggleCategoryLock(category)
                            } label: {
                                Label(category, systemImage: library.isCategoryLocked(category) ? "lock.fill" : "lock.open")
                            }
                        }
                    }
                    .padding(.vertical, 12)
                }
            }
            Text("player_engine").font(.title2.weight(.semibold)).padding(.top, 24)
            HStack(spacing: 32) {
                ForEach(PlayerEngineKind.allCases) { kind in
                    Button {
                        playerEngine = kind.rawValue
                    } label: {
                        Label(kind.displayName,
                              systemImage: playerEngine == kind.rawValue
                                ? "checkmark.circle.fill" : "play.rectangle")
                    }
                }
            }
            Text("episode_layout").font(.title2.weight(.semibold)).padding(.top, 24)
            HStack(spacing: 32) {
                Button {
                    episodeCardLayout = "vertical"
                } label: {
                    Label("episode_layout_vertical",
                          systemImage: episodeCardLayout == "vertical"
                            ? "checkmark.circle.fill" : "rectangle.portrait")
                }
                Button {
                    episodeCardLayout = "horizontal"
                } label: {
                    Label("episode_layout_horizontal",
                          systemImage: episodeCardLayout == "horizontal"
                            ? "checkmark.circle.fill" : "rectangle")
                }
            }
            Spacer()
            Text("FluxCore \(FluxCoreInfo.version)").font(.callout).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(80)
    }
}
