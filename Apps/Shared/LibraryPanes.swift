import FluxCore
import SwiftUI

/// شاشة إدخال رمز الرقابة الأبوية.
struct PINPromptView: View {
    let onSuccess: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""
    @State private var wrong = false

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(.cyan)
            Text("enter_pin").font(.title2.weight(.bold))
            SecureField("PIN", text: $pin)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
                #if os(iOS)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
                #endif
            if wrong {
                Text("wrong_pin").foregroundStyle(.red)
            }
            HStack(spacing: 16) {
                Button("cancel", role: .cancel) { dismiss() }
                Button("add") {
                    if ParentalLock.verify(pin) {
                        dismiss()
                        onSuccess()
                    } else {
                        wrong = true
                        pin = ""
                    }
                }
                .disabled(pin.count < 4)
            }
        }
        .padding(40)
    }
}

// MARK: مكوّنات سينمائية مشتركة

/// عمل مميز في الواجهة العلوية.
struct HeroItemData: Identifiable {
    let id: String
    let title: String
    let subtitle: String?
    let posterURL: URL?
}

/// واجهة علوية بملء العرض تتبدل تلقائياً بين أعمال مميزة من مكتبة المستخدم.
struct HeroCarousel: View {
    let items: [HeroItemData]
    let onTap: (HeroItemData) -> Void
    @State private var index = 0

    private var heroHeight: CGFloat {
        #if os(tvOS)
        640
        #else
        500
        #endif
    }

    private var current: HeroItemData? {
        items.indices.contains(index) ? items[index] : items.first
    }

    var body: some View {
        if let item = current {
            Button {
                onTap(item)
            } label: {
                ZStack(alignment: .bottom) {
                    AsyncImage(url: item.posterURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        LinearGradient(colors: [.indigo, .black],
                                       startPoint: .top, endPoint: .bottom)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: heroHeight)
                    .clipped()

                    LinearGradient(colors: [.clear, .black.opacity(0.85)],
                                   startPoint: .center, endPoint: .bottom)

                    VStack(spacing: 10) {
                        Text(item.title)
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                        if let subtitle = item.subtitle {
                            Text(subtitle)
                                .font(.headline)
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        HStack(spacing: 6) {
                            ForEach(items.indices, id: \.self) { dot in
                                Capsule()
                                    .fill(dot == index ? Color.white : Color.white.opacity(0.35))
                                    .frame(width: dot == index ? 22 : 7, height: 7)
                            }
                        }
                        .padding(.top, 6)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 28)
                }
            }
            .buttonStyle(.plain)
            .task(id: items.count) {
                guard items.count > 1 else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    if Task.isCancelled { return }
                    withAnimation(.easeInOut(duration: 0.6)) {
                        index = (index + 1) % items.count
                    }
                }
            }
        }
    }
}

struct SectionTitle: View {
    let key: LocalizedStringKey
    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(.orange)
                .frame(width: 4, height: 22)
            Text(key).font(.title3.weight(.bold))
            Spacer()
        }
        .padding(.horizontal)
    }
}

/// ملصق بنسبة 2:3 مع عنوان اختياري أسفله.
struct PosterCard: View {
    let title: String
    let posterURL: URL?
    let systemImage: String
    var width: CGFloat = 110

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AsyncImage(url: posterURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                ZStack {
                    Color.white.opacity(0.08)
                    Image(systemName: systemImage).font(.largeTitle)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: width, height: width * 1.5)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            Text(title)
                .font(.subheadline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: width, alignment: .leading)
        }
    }
}

/// صف دائري للتصنيفات مع صورة ممثلة لكل تصنيف.
struct CategoryCircleRow: View {
    let categories: [(name: String, posterURL: URL?)]
    @Binding var selected: String?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(categories, id: \.name) { category in
                    Button {
                        selected = (selected == category.name) ? nil : category.name
                    } label: {
                        VStack(spacing: 8) {
                            AsyncImage(url: category.posterURL) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                ZStack {
                                    Color.white.opacity(0.08)
                                    Image(systemName: "square.grid.2x2")
                                }
                            }
                            .frame(width: 84, height: 84)
                            .clipShape(Circle())
                            .overlay {
                                Circle().stroke(
                                    selected == category.name ? Color.orange : Color.white.opacity(0.2),
                                    lineWidth: selected == category.name ? 3 : 1)
                            }
                            Text(category.name)
                                .font(.caption)
                                .lineLimit(1)
                                .frame(width: 96)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 4)
        }
    }
}

/// قسم أفضل 20 بأرقام ضخمة خلف الملصقات.
struct Top20Row: View {
    let items: [HeroItemData]
    let onTap: (HeroItemData) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .bottom, spacing: 26) {
                ForEach(Array(items.enumerated()), id: \.element.id) { pair in
                    Button {
                        onTap(pair.element)
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            Text("\(pair.offset + 1)")
                                .font(.system(size: 110, weight: .black, design: .rounded))
                                .foregroundStyle(
                                    LinearGradient(colors: [.blue, .blue.opacity(0.25)],
                                                   startPoint: .top, endPoint: .bottom))
                                .offset(x: -34, y: 14)
                            PosterCard(title: pair.element.title,
                                       posterURL: pair.element.posterURL,
                                       systemImage: "film", width: 118)
                                .padding(.leading, 34)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 44)
            .padding(.vertical, 8)
        }
    }
}

/// صف متابعة المشاهدة من سجل المستخدم.
struct ContinueWatchingRow: View {
    let items: [RecentItem]
    let onTap: (RecentItem) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                ForEach(items) { item in
                    Button {
                        onTap(item)
                    } label: {
                        ZStack(alignment: .center) {
                            PosterCard(title: item.name, posterURL: item.posterURL,
                                       systemImage: "play.rectangle", width: 150)
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: 44))
                                .foregroundStyle(.white.opacity(0.9))
                                .offset(y: -16)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 4)
        }
    }
}

// MARK: الأفلام

/// شاشة أفلام سينمائية من مصادر Xtream.
struct MoviesView: View {
    @ObservedObject var library: LibraryViewModel
    @State private var movies: [MovieItem] = []
    @State private var playing: Channel?
    @State private var loaded = false
    @State private var query = ""
    @State private var selectedCategory: String?

    private var visibleMovies: [MovieItem] {
        movies.filter { !library.isCategoryHidden($0.categoryName) }
    }

    private var filtered: [MovieItem] {
        visibleMovies.filter { movie in
            (selectedCategory == nil || movie.categoryName == selectedCategory) &&
            (query.isEmpty || movie.name.localizedCaseInsensitiveContains(query))
        }
    }

    private var heroItems: [HeroItemData] {
        Array(visibleMovies.filter { $0.posterURL != nil }.prefix(8)).map { movie in
            HeroItemData(id: movie.id, title: movie.name,
                         subtitle: heroSubtitle(rating: movie.rating, extra: movie.categoryName),
                         posterURL: movie.posterURL)
        }
    }

    private var top20: [HeroItemData] {
        let sorted = visibleMovies.sorted {
            if $0.ratingValue != $1.ratingValue { return $0.ratingValue > $1.ratingValue }
            return ($0.addedDate ?? .distantPast) > ($1.addedDate ?? .distantPast)
        }
        return Array(sorted.prefix(20)).map { movie in
            HeroItemData(id: movie.id, title: movie.name, subtitle: nil,
                         posterURL: movie.posterURL)
        }
    }

    private var categories: [(name: String, posterURL: URL?)] {
        var seen: [String: URL?] = [:]
        for movie in visibleMovies {
            if let name = movie.categoryName, seen[name] == nil {
                seen[name] = movie.posterURL
            }
        }
        return seen.keys.sorted().map { (name: $0, posterURL: seen[$0] ?? nil) }
    }

    private var columns: [GridItem] {
        #if os(tvOS)
        [GridItem(.adaptive(minimum: 240), spacing: 40)]
        #else
        [GridItem(.adaptive(minimum: 118), spacing: 16)]
        #endif
    }

    var body: some View {
        Group {
            if !loaded {
                ProgressView().controlSize(.large)
            } else if movies.isEmpty {
                ContentUnavailableView("no_movies", systemImage: "film")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        HeroCarousel(items: heroItems) { item in
                            if let movie = visibleMovies.first(where: { $0.id == item.id }) {
                                play(movie)
                            }
                        }
                        if !categories.isEmpty {
                            CategoryCircleRow(categories: categories, selected: $selectedCategory)
                        }
                        let recent = library.recentItems(movies: true)
                        if !recent.isEmpty {
                            SectionTitle(key: "continue_watching")
                            ContinueWatchingRow(items: recent) { item in
                                playing = item.asChannel
                            }
                        }
                        if !top20.isEmpty {
                            SectionTitle(key: "top_20")
                            Top20Row(items: top20) { item in
                                if let movie = visibleMovies.first(where: { $0.id == item.id }) {
                                    play(movie)
                                }
                            }
                        }
                        SectionTitle(key: "tab_movies")
                        LazyVGrid(columns: columns, spacing: 22) {
                            ForEach(filtered) { movie in
                                Button {
                                    play(movie)
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        PosterCard(title: movie.name,
                                                   posterURL: movie.posterURL,
                                                   systemImage: "film")
                                        if let category = movie.categoryName {
                                            Text(category).font(.caption)
                                                .foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal)
                    }
                    .padding(.bottom, 110)
                }
                .ignoresSafeArea(edges: .top)
            }
        }
        .modifier(SearchableIfAvailable(query: $query, promptKey: "search_movies"))
        .task {
            movies = await library.loadMovies()
            loaded = true
        }
        .fullScreenCover(item: $playing) { channel in
            PlayerScreen(channel: channel, channels: [channel], library: library)
        }
    }

    private func play(_ movie: MovieItem) {
        library.markWatched(movie.asChannel)
        playing = movie.asChannel
    }
}

func heroSubtitle(rating: String?, extra: String?) -> String? {
    var parts: [String] = []
    if let rating, let value = Double(rating), value > 0 {
        parts.append("★ \(rating)")
    }
    if let extra, !extra.isEmpty { parts.append(extra) }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
}

// MARK: المسلسلات

/// شاشة مسلسلات سينمائية مع صفحة مواسم وحلقات.
struct SeriesView: View {
    @ObservedObject var library: LibraryViewModel
    @State private var series: [SeriesItem] = []
    @State private var loaded = false
    @State private var query = ""
    @State private var selectedCategory: String?
    @State private var openedSeries: SeriesItem?
    @State private var playing: Channel?

    private var visibleSeries: [SeriesItem] {
        series.filter { !library.isCategoryHidden($0.categoryName) }
    }

    private var filtered: [SeriesItem] {
        visibleSeries.filter { item in
            (selectedCategory == nil || item.categoryName == selectedCategory) &&
            (query.isEmpty || item.name.localizedCaseInsensitiveContains(query))
        }
    }

    private var heroItems: [HeroItemData] {
        Array(visibleSeries.filter { $0.posterURL != nil }.prefix(8)).map { item in
            HeroItemData(id: item.id, title: item.name,
                         subtitle: heroSubtitle(rating: item.rating,
                                                extra: item.releaseYear ?? item.categoryName),
                         posterURL: item.posterURL)
        }
    }

    private var top20: [HeroItemData] {
        let sorted = visibleSeries.sorted { $0.ratingValue > $1.ratingValue }
        return Array(sorted.prefix(20)).map { item in
            HeroItemData(id: item.id, title: item.name, subtitle: nil,
                         posterURL: item.posterURL)
        }
    }

    private var categories: [(name: String, posterURL: URL?)] {
        var seen: [String: URL?] = [:]
        for item in visibleSeries {
            if let name = item.categoryName, seen[name] == nil {
                seen[name] = item.posterURL
            }
        }
        return seen.keys.sorted().map { (name: $0, posterURL: seen[$0] ?? nil) }
    }

    private var columns: [GridItem] {
        #if os(tvOS)
        [GridItem(.adaptive(minimum: 240), spacing: 40)]
        #else
        [GridItem(.adaptive(minimum: 118), spacing: 16)]
        #endif
    }

    var body: some View {
        Group {
            if !loaded {
                ProgressView().controlSize(.large)
            } else if series.isEmpty {
                ContentUnavailableView("no_series", systemImage: "rectangle.stack")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        HeroCarousel(items: heroItems) { item in
                            openedSeries = visibleSeries.first { $0.id == item.id }
                        }
                        if !categories.isEmpty {
                            CategoryCircleRow(categories: categories, selected: $selectedCategory)
                        }
                        let recent = library.recentItems(episodes: true)
                        if !recent.isEmpty {
                            SectionTitle(key: "continue_watching")
                            ContinueWatchingRow(items: recent) { item in
                                playing = item.asChannel
                            }
                        }
                        if !top20.isEmpty {
                            SectionTitle(key: "top_20")
                            Top20Row(items: top20) { item in
                                openedSeries = visibleSeries.first { $0.id == item.id }
                            }
                        }
                        SectionTitle(key: "tab_series")
                        LazyVGrid(columns: columns, spacing: 22) {
                            ForEach(filtered) { item in
                                NavigationLink {
                                    SeriesDetailView(series: item, library: library)
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        PosterCard(title: item.name,
                                                   posterURL: item.posterURL,
                                                   systemImage: "rectangle.stack")
                                        if let category = item.categoryName {
                                            Text(category).font(.caption)
                                                .foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal)
                    }
                    .padding(.bottom, 110)
                }
                .ignoresSafeArea(edges: .top)
            }
        }
        .modifier(SearchableIfAvailable(query: $query, promptKey: "search_series"))
        .navigationDestination(item: $openedSeries) { item in
            SeriesDetailView(series: item, library: library)
        }
        .task {
            series = await library.loadSeries()
            loaded = true
        }
        .fullScreenCover(item: $playing) { channel in
            PlayerScreen(channel: channel, channels: [channel], library: library)
        }
    }
}

private struct SeriesDetailView: View {
    let series: SeriesItem
    @ObservedObject var library: LibraryViewModel
    @State private var seasons: [(season: Int, episodes: [EpisodeItem])] = []
    @State private var playing: Channel?

    var body: some View {
        List {
            if let plot = series.plot, !plot.isEmpty {
                Section {
                    Text(plot).foregroundStyle(.secondary)
                }
            }
            ForEach(seasons, id: \.season) { season in
                Section {
                    ForEach(season.episodes) { episode in
                        Button {
                            library.markWatched(episode.asChannel)
                            playing = episode.asChannel
                        } label: {
                            HStack {
                                Text("\(episode.episodeNumber)")
                                    .font(.headline.monospacedDigit())
                                    .frame(width: 44)
                                Text(episode.title)
                                Spacer()
                                Image(systemName: "play.circle.fill").foregroundStyle(.cyan)
                            }
                        }
                    }
                } header: {
                    HStack(spacing: 6) {
                        Text("season")
                        Text("\(season.season)")
                    }
                }
            }
        }
        .navigationTitle(series.name)
        .task {
            seasons = await library.loadEpisodes(for: series)
        }
        .fullScreenCover(item: $playing) { channel in
            PlayerScreen(channel: channel, channels: [channel], library: library)
        }
    }
}

// MARK: الرياضة

/// قنوات رياضية مفلترة من مكتبة المستخدم فقط، دون بيانات خارجية.
struct SportsView: View {
    @ObservedObject var library: LibraryViewModel
    @State private var playing: Channel?
    @State private var pendingLocked: Channel?

    var body: some View {
        Group {
            if library.sportsChannels.isEmpty {
                ContentUnavailableView("sports_empty", systemImage: "sportscourt",
                                       description: Text("sports_empty_desc"))
            } else {
                List {
                    ForEach(library.sportsChannels.groupedByCategory(), id: \.category) { group in
                        Section(group.category) {
                            ForEach(group.channels) { channel in
                                Button {
                                    if library.isCategoryLocked(channel.groupTitle),
                                       ParentalLock.isPINSet {
                                        pendingLocked = channel
                                    } else {
                                        library.markWatched(channel)
                                        playing = channel
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        AsyncImage(url: channel.logoURL) { image in
                                            image.resizable().scaledToFit()
                                        } placeholder: {
                                            Image(systemName: "sportscourt")
                                                .foregroundStyle(.secondary)
                                        }
                                        .frame(width: 52, height: 40)
                                        Text(channel.name).foregroundStyle(.primary)
                                        Spacer()
                                        if library.isFavorite(channel) {
                                            Image(systemName: "star.fill")
                                                .foregroundStyle(.yellow)
                                        }
                                    }
                                }
                                .modifier(FavoriteSwipe(library: library, channel: channel))
                            }
                        }
                    }
                }
            }
        }
        .fullScreenCover(item: $playing) { channel in
            PlayerScreen(channel: channel, channels: library.sportsChannels, library: library)
        }
        .sheet(item: $pendingLocked) { channel in
            PINPromptView {
                library.markWatched(channel)
                playing = channel
            }
            .modifier(MediumDetentIfAvailable())
        }
    }
}

// MARK: دليل البرامج

/// دليل البرامج: الآن والتالي لكل قناة من أول مصدر له دليل.
struct GuideView: View {
    @ObservedObject var library: LibraryViewModel
    @State private var guide: EPGGuide?
    @State private var loaded = false

    var body: some View {
        Group {
            if loaded && guide == nil {
                ContentUnavailableView("guide_empty", systemImage: "list.bullet.rectangle")
            } else {
                List(library.allChannels) { channel in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(channel.name).font(.headline)
                            if channel.supportsServerCatchup {
                                Label("archive_badge", systemImage: "clock.arrow.circlepath")
                                    .font(.caption2).foregroundStyle(.cyan)
                            }
                        }
                        if let guide, let epgID = channel.epgChannelID {
                            let nowNext = guide.nowNext(channelID: epgID)
                            if let now = nowNext.now {
                                Text(now.title).foregroundStyle(.primary)
                                ProgressView(value: progress(of: now))
                                    .tint(.cyan)
                            }
                            if let next = nowNext.next {
                                Text(next.title).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .task {
            if let source = library.state.sources.first(where: { $0.epgURL != nil }),
               let epgURL = source.epgURL {
                guide = try? await XMLTVParser.fetchAndParse(url: epgURL)
            }
            loaded = true
        }
    }

    private func progress(of program: EPGProgram) -> Double {
        let total = program.stop.timeIntervalSince(program.start)
        guard total > 0 else { return 0 }
        return min(1, max(0, Date().timeIntervalSince(program.start) / total))
    }
}

/// بحث متاح على iOS فقط دون كسر tvOS.
struct SearchableIfAvailable: ViewModifier {
    @Binding var query: String
    let promptKey: LocalizedStringKey
    func body(content: Content) -> some View {
        #if os(iOS)
        content.searchable(text: $query, prompt: Text(promptKey))
        #else
        content
        #endif
    }
}

/// إجراء سحب للمفضلة على iOS فقط.
struct FavoriteSwipe: ViewModifier {
    @ObservedObject var library: LibraryViewModel
    let channel: Channel
    func body(content: Content) -> some View {
        #if os(iOS)
        content.swipeActions {
            Button {
                library.toggleFavorite(channel)
            } label: {
                Label("tab_favorites",
                      systemImage: library.isFavorite(channel) ? "star.slash" : "star")
            }
            .tint(.yellow)
        }
        #else
        content
        #endif
    }
}

struct MediumDetentIfAvailable: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content.presentationDetents([.medium])
        #else
        content
        #endif
    }
}
