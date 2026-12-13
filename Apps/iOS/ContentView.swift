import FluxCore
import SwiftUI

struct ContentView: View {
    @StateObject private var library = LibraryViewModel()
    @State private var showingAddSource = false

    var body: some View {
        TabView {
            HomeView(library: library, showingAddSource: $showingAddSource)
                .tabItem { Label("tab_home", systemImage: "house.fill") }
            LiveView(library: library, showingAddSource: $showingAddSource)
                .tabItem { Label("tab_live", systemImage: "tv.fill") }
            NavigationStack {
                MoviesView(library: library)
                    .navigationTitle("tab_movies")
            }
            .tabItem { Label("tab_movies", systemImage: "film.fill") }
            NavigationStack {
                SeriesView(library: library)
                    .navigationTitle("tab_series")
            }
            .tabItem { Label("tab_series", systemImage: "rectangle.stack.fill") }
            SettingsView(library: library)
                .tabItem { Label("tab_settings", systemImage: "gearshape.fill") }
        }
        .tint(.cyan)
        .sheet(isPresented: $showingAddSource) {
            AddSourceView(library: library)
        }
        .alert("FluxTV", isPresented: errorBinding) {
            Button("OK", role: .cancel) { library.errorMessage = nil }
        } message: {
            Text(library.errorMessage ?? "")
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { library.errorMessage != nil },
                set: { if !$0 { library.errorMessage = nil } })
    }
}

private struct HomeView: View {
    @ObservedObject var library: LibraryViewModel
    @Binding var showingAddSource: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("FluxTV").font(.system(size: 40, weight: .bold, design: .rounded))
                        Text("home_subtitle").foregroundStyle(.secondary)
                    }
                    .listRowBackground(Color.clear)
                }
                if library.allChannels.isEmpty {
                    Section {
                        Label("home_empty", systemImage: "plus.rectangle.on.rectangle")
                        Button("add_source") { showingAddSource = true }
                    }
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
                }
                if !library.recentChannels.isEmpty {
                    Section("recently_watched") {
                        ForEach(library.recentChannels) { channel in
                            ChannelRow(channel: channel, isFavorite: library.isFavorite(channel))
                        }
                    }
                }
                if !library.favoriteChannels.isEmpty {
                    Section("tab_favorites") {
                        ForEach(library.favoriteChannels) { channel in
                            ChannelRow(channel: channel, isFavorite: true)
                        }
                    }
                }
            }
            .navigationTitle("tab_home")
            .toolbar {
                Button { showingAddSource = true } label: { Image(systemName: "plus") }
            }
        }
    }
}

private struct LiveView: View {
    @ObservedObject var library: LibraryViewModel
    @Binding var showingAddSource: Bool
    @State private var query = ""
    @State private var selected: Channel?
    @State private var pendingLocked: Channel?

    var body: some View {
        NavigationStack {
            Group {
                if library.allChannels.isEmpty {
                    ContentUnavailableView("tab_live", systemImage: "tv.fill", description: Text("home_empty"))
                } else {
                    List {
                        ForEach(library.allChannels.searching(query).groupedByCategory(), id: \.category) { group in
                            Section(group.category) {
                                ForEach(group.channels) { channel in
                                    Button {
                                        if library.isCategoryLocked(channel.groupTitle), ParentalLock.isPINSet {
                                            pendingLocked = channel
                                        } else {
                                            selected = channel
                                            library.markWatched(channel)
                                        }
                                    } label: {
                                        ChannelRow(channel: channel, isFavorite: library.isFavorite(channel))
                                    }
                                    .swipeActions {
                                        Button {
                                            library.toggleFavorite(channel)
                                        } label: {
                                            Label("tab_favorites", systemImage: library.isFavorite(channel) ? "star.slash" : "star")
                                        }
                                        .tint(.yellow)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("tab_live")
            .searchable(text: $query, prompt: Text("search_channels"))
            .toolbar {
                Button { showingAddSource = true } label: { Image(systemName: "plus") }
            }
            .fullScreenCover(item: $selected) { channel in
                PlayerScreen(channel: channel, channels: library.allChannels, library: library)
            }
            .sheet(item: $pendingLocked) { channel in
                PINPromptView {
                    selected = channel
                    library.markWatched(channel)
                }
                .presentationDetents([.medium])
            }
        }
    }
}

private struct FavoritesView: View {
    @ObservedObject var library: LibraryViewModel

    var body: some View {
        NavigationStack {
            Group {
                if library.favoriteChannels.isEmpty {
                    ContentUnavailableView("no_favorites", systemImage: "star")
                } else {
                    List(library.favoriteChannels) { channel in
                        ChannelRow(channel: channel, isFavorite: true)
                    }
                }
            }
            .navigationTitle("tab_favorites")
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
            .frame(width: 48, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(channel.name).foregroundStyle(.primary)
                if let group = channel.groupTitle {
                    Text(group).font(.caption).foregroundStyle(.secondary)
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
    }
}

private struct ChannelDetailView: View {
    let channel: Channel
    @ObservedObject var library: LibraryViewModel

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ChannelRow(channel: channel, isFavorite: library.isFavorite(channel))
                    if let days = channel.catchupDays {
                        LabeledContent("archive_badge", value: "\(days)")
                    }
                }
                Section {
                    Button {
                        library.toggleFavorite(channel)
                    } label: {
                        Label("tab_favorites", systemImage: library.isFavorite(channel) ? "star.fill" : "star")
                    }
                    Text("playback_next_phase").foregroundStyle(.secondary)
                }
            }
            .navigationTitle(channel.name)
        }
        .presentationDetents([.medium])
    }
}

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

private struct SettingsView: View {
    @ObservedObject var library: LibraryViewModel
    @State private var newPIN = ""
    @State private var pinIsSet = ParentalLock.isPINSet

    var body: some View {
        NavigationStack {
            List {
                Section("sources") {
                    ForEach(library.state.sources) { source in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(source.name)
                                Text(source.kind == .m3u ? "M3U" : "Xtream Codes")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("refresh") { Task { await library.refresh(source) } }
                                .buttonStyle(.borderless)
                        }
                    }
                    .onDelete { offsets in
                        offsets.map { library.state.sources[$0] }.forEach(library.removeSource)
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
            .navigationTitle("tab_settings")
        }
    }
}
