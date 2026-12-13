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
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case .movies:
                    NavigationStack {
                        MoviesView(library: library)
                            .navigationBarTitleDisplayMode(.inline)
                    }
                case .series:
                    NavigationStack {
                        SeriesView(library: library)
                            .navigationBarTitleDisplayMode(.inline)
                    }
                case .live:
                    LiveHomeView(library: library, showingAddSource: $showingAddSource)
                case .sports:
                    NavigationStack {
                        SportsView(library: library)
                            .navigationTitle("tab_sports")
                    }
                case .profile:
                    ProfileView(library: library, showingAddSource: $showingAddSource)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            floatingTabBar
                .padding(.horizontal, 18)
                .padding(.bottom, 10)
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

    /// شريط سفلي زجاجي عائم بخمسة تبويبات.
    private var floatingTabBar: some View {
        HStack(spacing: 4) {
            ForEach(KlashTab.allCases) { item in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { tab = item }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.systemImage)
                            .font(.system(size: 20, weight: .semibold))
                        Text(item.titleKey)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .foregroundStyle(tab == item ? Color.white : Color.primary.opacity(0.65))
                    .background {
                        if tab == item {
                            Capsule().fill(Color.orange.gradient)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay {
            Capsule().stroke(Color.white.opacity(0.15), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.35), radius: 18, y: 6)
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { library.errorMessage != nil },
                set: { if !$0 { library.errorMessage = nil } })
    }
}

// MARK: البث المباشر

private struct LiveHomeView: View {
    @ObservedObject var library: LibraryViewModel
    @Binding var showingAddSource: Bool
    @State private var query = ""
    @State private var selectedCategory: String?
    @State private var playing: Channel?
    @State private var pendingLocked: Channel?

    private var categories: [(name: String, count: Int)] {
        library.visibleChannels.groupedByCategory()
            .map { (name: $0.category, count: $0.channels.count) }
    }

    private var shownChannels: [Channel] {
        var channels = library.visibleChannels
        if let selectedCategory {
            channels = channels.filter { $0.groupTitle == selectedCategory }
        }
        return channels.searching(query)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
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
                    } else {
                        let recent = library.recentItems()
                        if !recent.isEmpty {
                            SectionTitle(key: "continue_watching")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(recent) { item in
                                        Button {
                                            play(item.asChannel)
                                        } label: {
                                            HStack(spacing: 12) {
                                                AsyncImage(url: item.posterURL) { image in
                                                    image.resizable().scaledToFit()
                                                } placeholder: {
                                                    Image(systemName: "tv")
                                                }
                                                .frame(width: 56, height: 42)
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

                        // شرائح تصفية الفئات
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                chip(title: nil, count: library.visibleChannels.count)
                                ForEach(categories, id: \.name) { category in
                                    chip(title: category.name, count: category.count)
                                }
                            }
                            .padding(.horizontal)
                        }

                        if selectedCategory == nil && query.isEmpty {
                            SectionTitle(key: "categories")
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())],
                                      spacing: 14) {
                                ForEach(categories, id: \.name) { category in
                                    Button {
                                        selectedCategory = category.name
                                    } label: {
                                        VStack(alignment: .leading, spacing: 8) {
                                            Image(systemName: "tv.fill")
                                                .foregroundStyle(.orange)
                                                .padding(10)
                                                .background(Color.orange.opacity(0.15),
                                                            in: Circle())
                                            Text(category.name)
                                                .font(.headline)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                                .foregroundStyle(.primary)
                                            Text("\(category.count) ")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            + Text("channels_unit")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(16)
                                        .background(.ultraThinMaterial,
                                                    in: RoundedRectangle(cornerRadius: 18))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal)
                        } else {
                            LazyVStack(spacing: 4) {
                                ForEach(shownChannels) { channel in
                                    Button {
                                        play(channel)
                                    } label: {
                                        ChannelRow(channel: channel,
                                                   isFavorite: library.isFavorite(channel))
                                            .padding(.horizontal)
                                            .padding(.vertical, 8)
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button {
                                            library.toggleFavorite(channel)
                                        } label: {
                                            Label("tab_favorites",
                                                  systemImage: library.isFavorite(channel)
                                                    ? "star.slash" : "star")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 110)
            }
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: Text("search_channels"))
            .toolbar {
                Button { showingAddSource = true } label: { Image(systemName: "plus") }
            }
            .fullScreenCover(item: $playing) { channel in
                PlayerScreen(channel: channel, channels: library.visibleChannels,
                             library: library)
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

    private func chip(title: String?, count: Int) -> some View {
        Button {
            selectedCategory = title
        } label: {
            HStack(spacing: 6) {
                if let title {
                    Text(title).lineLimit(1)
                } else {
                    Text("all_categories")
                }
                Text("\(count)").font(.caption).opacity(0.7)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .foregroundStyle(selectedCategory == title ? Color.white : Color.primary)
            .background(selectedCategory == title ? Color.red : Color.primary.opacity(0.1),
                        in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func play(_ channel: Channel) {
        if library.isCategoryLocked(channel.groupTitle), ParentalLock.isPINSet {
            pendingLocked = channel
        } else {
            library.markWatched(channel)
            playing = channel
        }
    }
}

private struct FavoritesView: View {
    @ObservedObject var library: LibraryViewModel
    @State private var playing: Channel?

    var body: some View {
        Group {
            if library.favoriteChannels.isEmpty {
                ContentUnavailableView("no_favorites", systemImage: "star")
            } else {
                List(library.favoriteChannels) { channel in
                    Button {
                        library.markWatched(channel)
                        playing = channel
                    } label: {
                        ChannelRow(channel: channel, isFavorite: true)
                    }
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
                         library: library)
        }
    }
}

private struct ChannelRow: View {
    let channel: Channel
    let isFavorite: Bool

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: channel.logoURL) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                Image(systemName: "tv").foregroundStyle(.secondary)
            }
            .frame(width: 52, height: 40)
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
    @State private var moviesCount = 0
    @State private var seriesCount = 0
    @AppStorage("appearance") private var appearance = "dark"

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
                        stat(value: moviesCount, key: "tab_movies")
                        stat(value: seriesCount, key: "tab_series")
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
                    LabeledContent("settings_platform", value: "iOS 17+")
                }
            }
            .navigationTitle("tab_profile")
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 84) }
            .task {
                cacheBytes = library.cacheSizeBytes()
                for source in library.state.sources where source.kind == .xtreamCodes {
                    if let info = await library.accountInfo(for: source) {
                        accountInfos[source.id] = info
                    }
                }
                moviesCount = await library.loadMovies().count
                seriesCount = await library.loadSeries().count
            }
        }
    }

    private func stat(value: Int, key: LocalizedStringKey) -> some View {
        VStack(spacing: 4) {
            Text("\(value)")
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
