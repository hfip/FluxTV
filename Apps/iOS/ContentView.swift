import FluxCore
import SwiftUI

private enum KlashTab: String, CaseIterable, Identifiable {
    case movies, series, live, sports, profile
    var id: String { rawValue }

    var titleKey: LocalizedStringKey {
        switch self {
        case .movies: return "tab_movies"
        case .series: return "tab_series"
        case .live: return "tab_live"
        case .sports: return "tab_sports"
        case .profile: return "tab_profile"
        }
    }

    var systemImage: String {
        switch self {
        case .movies: return "film.fill"
        case .series: return "rectangle.stack.fill"
        case .live: return "tv.fill"
        case .sports: return "sportscourt.fill"
        case .profile: return "person.crop.circle.fill"
        }
    }
}

struct ContentView: View {
    @StateObject private var library = LibraryViewModel()
    @State private var showingAddSource = false
    @State private var tab: KlashTab = .movies
    @AppStorage("appearance") private var appearance = "dark"

    var body: some View {
        // شريط تبويبات أصلي من النظام بتصميم Apple الزجاجي.
        TabView(selection: $tab) {
            NavigationStack {
                MoviesView(library: library)
                    .navigationBarTitleDisplayMode(.inline)
            }
            .tabItem { Label(KlashTab.movies.titleKey, systemImage: KlashTab.movies.systemImage) }
            .tag(KlashTab.movies)

            NavigationStack {
                SeriesView(library: library)
                    .navigationBarTitleDisplayMode(.inline)
            }
            .tabItem { Label(KlashTab.series.titleKey, systemImage: KlashTab.series.systemImage) }
            .tag(KlashTab.series)

            LiveHomeView(library: library, showingAddSource: $showingAddSource)
                .tabItem { Label(KlashTab.live.titleKey, systemImage: KlashTab.live.systemImage) }
                .tag(KlashTab.live)

            NavigationStack {
                SportsView(library: library)
                    .navigationTitle("tab_sports")
            }
            .tabItem { Label(KlashTab.sports.titleKey, systemImage: KlashTab.sports.systemImage) }
            .tag(KlashTab.sports)

            ProfileView(library: library, showingAddSource: $showingAddSource)
                .tabItem { Label(KlashTab.profile.titleKey, systemImage: KlashTab.profile.systemImage) }
                .tag(KlashTab.profile)
        }
        .tint(.orange)
        .preferredColorScheme(colorScheme)
        .sheet(isPresented: $showingAddSource) {
            AddSourceView(library: library)
        }
        .alert("Klash", isPresented: errorBinding) {
            Button("OK", role: .cancel) { library.errorMessage = nil }
        } message: {
            Text(library.errorMessage ?? "")
        }
    }

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "system": return nil
        default: return .dark
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { library.errorMessage != nil },
                set: { if !$0 { library.errorMessage = nil } })
    }
}

// MARK: البث المباشر

/// قائمة فئات القنوات بعدّادات على طراز المرجع، والنقر يفتح فئة واحدة فقط.
private struct LiveHomeView: View {
    @ObservedObject var library: LibraryViewModel
    @Binding var showingAddSource: Bool
    @State private var query = ""
    @State private var playing: Channel?
    @State private var playEngine: PlayerEngineKind?
    @State private var pendingLocked: Channel?
    @State private var categories: [(name: String, count: Int)] = []

    private var searchResults: [Channel] {
        library.visibleChannels.searching(query)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Text("tab_live")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                        Spacer()
                        NavigationLink {
                            GuideView(library: library)
                                .navigationTitle("tab_guide")
                        } label: {
                            Image(systemName: "list.bullet.rectangle")
                                .font(.title3)
                                .padding(10)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        NavigationLink {
                            FavoritesView(library: library)
                        } label: {
                            Image(systemName: "star.fill")
                                .font(.title3)
                                .foregroundStyle(.yellow)
                                .padding(10)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                    }
                    .padding(.horizontal)

                    if library.allChannels.isEmpty {
                        VStack(spacing: 16) {
                            ContentUnavailableView("tab_live", systemImage: "tv.fill",
                                                   description: Text("home_empty"))
                            Button("add_source") { showingAddSource = true }
                                .buttonStyle(.borderedProminent)
                        }
                    } else if !query.isEmpty {
                        ChannelPagedList(channels: searchResults, library: library,
                                         onPlay: play)
                    } else {
                        let recent = library.recentItems()
                        if !recent.isEmpty {
                            SectionTitle(key: "continue_watching")
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 14) {
                                    ForEach(recent) { item in
                                        Button {
                                            play(item.asChannel, engine: nil)
                                        } label: {
                                            HStack(spacing: 12) {
                                                CachedImage(url: item.posterURL,
                                                            targetWidth: 120,
                                                            contentMode: .fit,
                                                            systemImage: "tv")
                                                    .frame(width: 56, height: 42)
                                                    .clipped()
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(item.name).lineLimit(1)
                                                        .foregroundStyle(.primary)
                                                    Label("live", systemImage: "dot.radiowaves.left.and.right")
                                                        .font(.caption).foregroundStyle(.red)
                                                }
                                            }
                                            .padding(12)
                                            .frame(width: 240, alignment: .leading)
                                            .background(.ultraThinMaterial,
                                                        in: RoundedRectangle(cornerRadius: 16))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }

                        // جميع الفئات / جميع القنوات بعدّادات
                        VStack(spacing: 0) {
                            NavigationLink {
                                ChannelCategoryView(titleKey: "all_channels",
                                                    channels: library.visibleChannels,
                                                    library: library)
                            } label: {
                                categoryRow(title: nil, count: library.visibleChannels.count,
                                            systemImage: "square.grid.2x2.fill")
                            }
                            .buttonStyle(.plain)
                            Divider().padding(.leading, 64)
                            HStack(spacing: 14) {
                                Image(systemName: "list.bullet")
                                    .foregroundStyle(.orange)
                                    .frame(width: 34)
                                Text("all_categories").foregroundStyle(.primary)
                                Spacer()
                                Text("\(categories.count)")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                        }
                        .background(.ultraThinMaterial,
                                    in: RoundedRectangle(cornerRadius: 18))
                        .padding(.horizontal)

                        SectionTitle(key: "categories")
                        LazyVStack(spacing: 0) {
                            ForEach(categories, id: \.name) { category in
                                NavigationLink {
                                    ChannelCategoryView(
                                        title: category.name,
                                        channels: library.visibleChannels.filter {
                                            $0.groupTitle == category.name
                                        },
                                        library: library)
                                } label: {
                                    categoryRow(title: category.name, count: category.count,
                                                systemImage: "tv.fill")
                                }
                                .buttonStyle(.plain)
                                Divider().padding(.leading, 64)
                            }
                        }
                        .background(.ultraThinMaterial,
                                    in: RoundedRectangle(cornerRadius: 18))
                        .padding(.horizontal)
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: Text("search_channels"))
            .toolbar {
                Button { showingAddSource = true } label: { Image(systemName: "plus") }
            }
            .task(id: library.allChannels.count) {
                categories = library.visibleChannels.groupedByCategory()
                    .map { (name: $0.category, count: $0.channels.count) }
            }
            .fullScreenCover(item: $playing) { channel in
                PlayerScreen(channel: channel, channels: library.visibleChannels,
                             library: library, engineOverride: playEngine)
            }
            .sheet(item: $pendingLocked) { channel in
                PINPromptView {
                    library.markWatched(channel)
                    playing = channel
                }
                .presentationDetents([.medium])
            }
        }
    }

    private func categoryRow(title: String?, count: Int, systemImage: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .foregroundStyle(.orange)
                .frame(width: 34)
            if let title {
                Text(title).foregroundStyle(.primary).lineLimit(1)
            } else {
                Text("all_channels").foregroundStyle(.primary)
            }
            Spacer()
            Text("\(count)")
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Image(systemName: "chevron.forward")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }

    private func play(_ channel: Channel, engine: PlayerEngineKind?) {
        playEngine = engine
        if library.isCategoryLocked(channel.groupTitle), ParentalLock.isPINSet {
            pendingLocked = channel
        } else {
            library.markWatched(channel)
            playing = channel
        }
    }
}

/// قنوات فئة واحدة (أو الكل) بعرض مقسّم وبحث داخلها.
private struct ChannelCategoryView: View {
    var title: String?
    var titleKey: LocalizedStringKey?
    let channels: [Channel]
    @ObservedObject var library: LibraryViewModel
    @State private var query = ""
    @State private var playing: Channel?
    @State private var playEngine: PlayerEngineKind?
    @State private var pendingLocked: Channel?

    var body: some View {
        ScrollView {
            ChannelPagedList(channels: channels.searching(query), library: library,
                             onPlay: play)
                .padding(.vertical, 12)
        }
        .navigationTitle(title.map { Text($0) } ?? Text(titleKey ?? "tab_live"))
        .searchable(text: $query, prompt: Text("search_channels"))
        .fullScreenCover(item: $playing) { channel in
            PlayerScreen(channel: channel, channels: channels, library: library,
                         engineOverride: playEngine)
        }
        .sheet(item: $pendingLocked) { channel in
            PINPromptView {
                library.markWatched(channel)
                playing = channel
            }
            .presentationDetents([.medium])
        }
    }

    private func play(_ channel: Channel, engine: PlayerEngineKind?) {
        playEngine = engine
        if library.isCategoryLocked(channel.groupTitle), ParentalLock.isPINSet {
            pendingLocked = channel
        } else {
            library.markWatched(channel)
            playing = channel
        }
    }
}

/// قائمة قنوات تُعرض على دفعات عند التمرير بدل بناء الكل دفعة واحدة.
private struct ChannelPagedList: View {
    let channels: [Channel]
    @ObservedObject var library: LibraryViewModel
    let onPlay: (Channel, PlayerEngineKind?) -> Void
    @State private var displayCount = 100

    var body: some View {
        LazyVStack(spacing: 4) {
            ForEach(Array(channels.prefix(displayCount).enumerated()),
                    id: \.element.id) { pair in
                Button {
                    onPlay(pair.element, nil)
                } label: {
                    ChannelRow(channel: pair.element,
                               isFavorite: library.isFavorite(pair.element))
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .modifier(ChannelContextMenu(
                    channel: pair.element, library: library,
                    onPlay: { onPlay(pair.element, $0) }))
                .onAppear {
                    if pair.offset >= displayCount - 20, displayCount < channels.count {
                        displayCount += 100
                    }
                }
            }
        }
        .onChange(of: channels.count) { _, _ in displayCount = 100 }
    }
}

private struct FavoritesView: View {
    @ObservedObject var library: LibraryViewModel
    @State private var playing: Channel?
    @State private var playEngine: PlayerEngineKind?

    var body: some View {
        Group {
            if library.favoriteChannels.isEmpty {
                ContentUnavailableView("no_favorites", systemImage: "star")
            } else {
                List(library.favoriteChannels) { channel in
                    Button {
                        library.markWatched(channel)
                        playEngine = nil
                        playing = channel
                    } label: {
                        ChannelRow(channel: channel, isFavorite: true)
                    }
                    .modifier(ChannelContextMenu(
                        channel: channel, library: library,
                        onPlay: { engine in
                            library.markWatched(channel)
                            playEngine = engine
                            playing = channel
                        }))
                    .swipeActions {
                        Button(role: .destructive) {
                            library.toggleFavorite(channel)
                        } label: {
                            Label("delete", systemImage: "star.slash")
                        }
                    }
                }
            }
        }
        .navigationTitle("tab_favorites")
        .fullScreenCover(item: $playing) { channel in
            PlayerScreen(channel: channel, channels: library.favoriteChannels,
                         library: library, engineOverride: playEngine)
        }
    }
}

private struct ChannelRow: View {
    let channel: Channel
    let isFavorite: Bool

    var body: some View {
        HStack(spacing: 12) {
            CachedImage(url: channel.logoURL, targetWidth: 120,
                        contentMode: .fit, systemImage: "tv")
                .frame(width: 52, height: 40)
                .clipped()
            VStack(alignment: .leading, spacing: 2) {
                Text(channel.name).foregroundStyle(.primary).lineLimit(1)
                if let group = channel.groupTitle {
                    Text(group).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if channel.supportsServerCatchup {
                Label("archive_badge", systemImage: "clock.arrow.circlepath")
                    .font(.caption2)
                    .foregroundStyle(.cyan)
            }
            if isFavorite {
                Image(systemName: "star.fill").foregroundStyle(.yellow)
            }
        }
        .contentShape(Rectangle())
    }
}

// MARK: إضافة مصدر

private struct AddSourceView: View {
    @ObservedObject var library: LibraryViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var kind: PlaylistSourceKind = .m3u
    @State private var name = ""
    @State private var urlText = ""
    @State private var serverText = ""
    @State private var username = ""
    @State private var password = ""

    var body: some View {
        NavigationStack {
            Form {
                Picker("add_source", selection: $kind) {
                    Text("M3U").tag(PlaylistSourceKind.m3u)
                    Text("Xtream Codes").tag(PlaylistSourceKind.xtreamCodes)
                }
                .pickerStyle(.segmented)
                TextField("source_name", text: $name)
                if kind == .m3u {
                    TextField("playlist_url", text: $urlText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } else {
                    TextField("server_url", text: $serverText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("password", text: $password)
                }
            }
            .navigationTitle("add_source")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("add") { Task { await add() } }
                        .disabled(library.isLoading)
                }
            }
        }
    }

    private func add() async {
        let displayName = name.isEmpty ? "قائمتي" : name
        switch kind {
        case .m3u:
            guard let url = URL(string: urlText.trimmingCharacters(in: .whitespaces)) else { return }
            await library.addM3U(name: displayName, url: url)
        case .xtreamCodes:
            guard let server = URL(string: serverText.trimmingCharacters(in: .whitespaces)) else { return }
            await library.addXtream(name: displayName, credentials: XtreamCredentials(
                serverURL: server, username: username, password: password))
        }
        if library.errorMessage == nil { dismiss() }
    }
}

// MARK: الملف الشخصي والإعدادات

private struct ProfileView: View {
    @ObservedObject var library: LibraryViewModel
    @Binding var showingAddSource: Bool
    @State private var newPIN = ""
    @State private var pinIsSet = ParentalLock.isPINSet
    @State private var accountInfos: [UUID: XtreamAccountInfo] = [:]
    @State private var cacheBytes: Int64 = 0
    @AppStorage("appearance") private var appearance = "dark"
    @AppStorage("episodeCardLayout") private var episodeCardLayout = "vertical"
    @AppStorage("playerEngine") private var playerEngine = "vlc"

    var body: some View {
        NavigationStack {
            List {
                Section("account") {
                    if library.state.sources.isEmpty {
                        Text("home_empty").foregroundStyle(.secondary)
                    }
                    ForEach(library.state.sources) { source in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: "person.crop.circle.fill")
                                    .font(.title)
                                    .foregroundStyle(.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(source.name).font(.headline)
                                    Text(source.kind == .m3u ? "M3U" : "Xtream Codes")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("refresh") { Task { await library.refresh(source) } }
                                    .buttonStyle(.borderless)
                            }
                            if let info = accountInfos[source.id] {
                                if let status = info.status {
                                    LabeledContent("account_status", value: status)
                                        .font(.subheadline)
                                }
                                if let expiry = info.expiryDate {
                                    LabeledContent("expires") {
                                        Text(expiry, format: .dateTime.day().month().year())
                                            .foregroundStyle(expiry > Date() ? .green : .red)
                                    }
                                    .font(.subheadline)
                                }
                                if let maxConnections = info.maxConnections {
                                    LabeledContent("connections",
                                                   value: "\(info.activeConnections ?? 0)/\(maxConnections)")
                                        .font(.subheadline)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { offsets in
                        offsets.map { library.state.sources[$0] }.forEach(library.removeSource)
                    }
                    Button {
                        showingAddSource = true
                    } label: {
                        Label("add_source", systemImage: "plus.circle.fill")
                    }
                }

                Section("stats") {
                    HStack {
                        stat(value: library.allChannels.count, key: "tab_live")
                        stat(value: library.knownMoviesCount, key: "tab_movies")
                        stat(value: library.knownSeriesCount, key: "tab_series")
                        stat(value: library.favoriteChannels.count, key: "tab_favorites")
                    }
                    .listRowBackground(Color.clear)
                }

                Section {
                    NavigationLink {
                        FavoritesView(library: library)
                    } label: {
                        Label("tab_favorites", systemImage: "star.fill")
                    }
                    NavigationLink {
                        GuideView(library: library)
                            .navigationTitle("tab_guide")
                    } label: {
                        Label("tab_guide", systemImage: "list.bullet.rectangle")
                    }
                    NavigationLink {
                        HiddenCategoriesView(library: library)
                    } label: {
                        HStack {
                            Label("manage_categories", systemImage: "square.stack.3d.up.fill")
                            Spacer()
                            Text("\(library.state.hiddenGroupTitles.count)")
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("appearance") {
                    Picker("appearance", selection: $appearance) {
                        Text("appearance_dark").tag("dark")
                        Text("appearance_light").tag("light")
                        Text("appearance_system").tag("system")
                    }
                    .pickerStyle(.segmented)
                    LabeledContent("language") {
                        Text("language_system_note").foregroundStyle(.secondary)
                    }
                }

                Section("player_engine") {
                    Picker("player_engine", selection: $playerEngine) {
                        ForEach(PlayerEngineKind.allCases) { kind in
                            Text(kind.displayName).tag(kind.rawValue)
                        }
                    }
                    Text("player_engine_note")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("episode_layout") {
                    Picker("episode_layout", selection: $episodeCardLayout) {
                        Text("episode_layout_vertical").tag("vertical")
                        Text("episode_layout_horizontal").tag("horizontal")
                    }
                    .pickerStyle(.segmented)
                }

                Section("storage") {
                    LabeledContent("cache_size",
                                   value: ByteCountFormatter.string(
                                       fromByteCount: cacheBytes, countStyle: .file))
                    Button("clear_cache", role: .destructive) {
                        library.clearCache()
                        cacheBytes = library.cacheSizeBytes()
                    }
                }

                Section("parental_lock") {
                    SecureField("PIN", text: $newPIN)
                        .keyboardType(.numberPad)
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
                    Section("locked_categories") {
                        ForEach(library.allCategories, id: \.self) { category in
                            Toggle(category, isOn: Binding(
                                get: { library.isCategoryLocked(category) },
                                set: { _ in library.toggleCategoryLock(category) }
                            ))
                        }
                    }
                }

                Section {
                    LabeledContent("settings_version", value: FluxCoreInfo.version)
                    LabeledContent("settings_platform", value: "iOS 17.4+")
                }
            }
            .navigationTitle("tab_profile")
            .task {
                cacheBytes = library.cacheSizeBytes()
                for source in library.state.sources where source.kind == .xtreamCodes {
                    if let info = await library.accountInfo(for: source) {
                        accountInfos[source.id] = info
                    }
                }
            }
        }
    }

    private func stat(value: Int?, key: LocalizedStringKey) -> some View {
        VStack(spacing: 4) {
            Text(value.map { "\($0)" } ?? "—")
                .font(.title3.weight(.bold).monospacedDigit())
            Text(key).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct HiddenCategoriesView: View {
    @ObservedObject var library: LibraryViewModel

    var body: some View {
        List {
            Section {
                Text("hidden_categories_note")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(library.allCategories, id: \.self) { category in
                Toggle(isOn: Binding(
                    get: { library.isCategoryHidden(category) },
                    set: { _ in library.toggleCategoryHidden(category) }
                )) {
                    Label(category, systemImage: library.isCategoryHidden(category)
                          ? "eye.slash.fill" : "eye.fill")
                }
            }
        }
        .navigationTitle("manage_categories")
    }
}
