import FluxCore
import ImageIO
import SwiftUI
import UIKit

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

// MARK: صور مخزنة ومصغرة

/// ذاكرة صور محدودة الحجم مع تصغير عند الفك لحجم العرض،
/// حتى لا تستهلك ملصقات مكتبة ضخمة الذاكرة ولا تبطئ التمرير.
final class PosterImageCache {
    static let shared = PosterImageCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 400
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    func clear() { cache.removeAllObjects() }

    func image(for url: URL, maxPixelSize: CGFloat) async -> UIImage? {
        let key = "\(url.absoluteString)|\(Int(maxPixelSize))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              !Task.isCancelled,
              let image = Self.downsample(data: data, maxPixelSize: maxPixelSize)
        else { return nil }
        let cost = Int(image.size.width * image.size.height * 4)
        cache.setObject(image, forKey: key, cost: cost)
        return image
    }

    private static func downsample(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary)
        else { return UIImage(data: data) }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixelSize)
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(
            source, 0, thumbOptions as CFDictionary) else {
            return UIImage(data: data)
        }
        return UIImage(cgImage: cgImage)
    }
}

/// صورة ملصق/شعار تُحمّل كسولاً وتُلغى عند مغادرة الشاشة، بأبعاد ثابتة لا تتمدد.
struct CachedImage: View {
    let url: URL?
    var targetWidth: CGFloat = 220
    var contentMode: ContentMode = .fill
    var systemImage: String = "film"
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                ZStack {
                    Color.white.opacity(0.08)
                    Image(systemName: systemImage)
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .clipped()
        .task(id: url) {
            guard let url else { return }
            if let loaded = await PosterImageCache.shared.image(
                for: url, maxPixelSize: targetWidth * 2) {
                image = loaded
            }
        }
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
                    CachedImage(url: item.posterURL, targetWidth: 900)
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

/// ملصق بنسبة 2:3 بأبعاد ثابتة مع عنوان اختياري أسفله.
struct PosterCard: View {
    let title: String
    let posterURL: URL?
    let systemImage: String
    var width: CGFloat = 110

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CachedImage(url: posterURL, targetWidth: width, systemImage: systemImage)
                .frame(width: width, height: width * 1.5)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 14))
            Text(title)
                .font(.subheadline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: width, height: 42, alignment: .topLeading)
        }
        .frame(width: width)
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

func heroSubtitle(rating: String?, extra: String?) -> String? {
    var parts: [String] = []
    if let rating, let value = Double(rating), value > 0 {
        parts.append("★ \(rating)")
    }
    if let extra, !extra.isEmpty { parts.append(extra) }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
}

/// ترويسة صف فئة: الاسم والعدد المعروف ورابط عرض الكل.
struct CategoryRowHeader: View {
    let name: String
    let count: Int?

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(.orange)
                .frame(width: 4, height: 22)
            Text(name).font(.title3.weight(.bold)).lineLimit(1)
            if let count {
                Text("\(count)").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 4) {
                Text("show_all").font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.forward").font(.caption.weight(.bold))
            }
            .foregroundStyle(.orange)
        }
        .padding(.horizontal)
        .contentShape(Rectangle())
    }
}

/// شبكة ملصقات مقسّمة: تُعرض دفعة أولى وتُزاد عند التمرير،
/// حتى لا تُبنى آلاف البطاقات دفعة واحدة.
struct PagedGrid<Content: View>: View {
    let itemCount: Int
    @ViewBuilder let content: (Int) -> Content
    @State private var displayCount = 60

    private var columns: [GridItem] {
        #if os(tvOS)
        [GridItem(.adaptive(minimum: 240), spacing: 40)]
        #else
        [GridItem(.adaptive(minimum: 118), spacing: 16)]
        #endif
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 22) {
            ForEach(0..<min(displayCount, itemCount), id: \.self) { index in
                content(index)
                    .onAppear {
                        if index >= displayCount - 12, displayCount < itemCount {
                            displayCount += 60
                        }
                    }
            }
        }
        .padding(.horizontal)
    }
}

/// زر واضح لفتح قائمة كل الفئات بدل عرضها كلها كصفوف ملصقات.
private struct AllCategoriesButton: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "square.grid.2x2.fill")
                Text("categories_all").font(.headline)
                Text("\(count)").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "chevron.forward").font(.caption.weight(.bold))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }
}

/// قائمة كل الفئات قابلة للبحث؛ النقر يفتح الفئة كاملة.
private struct AllCategoriesView<Destination: View>: View {
    let categories: [MediaCategory]
    let promptKey: LocalizedStringKey
    @ViewBuilder let destination: (MediaCategory) -> Destination
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [MediaCategory] {
        query.isEmpty ? categories
            : categories.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { category in
                NavigationLink {
                    destination(category)
                } label: {
                    Text(category.name).lineLimit(1)
                }
            }
            .navigationTitle("categories_all")
            .modifier(SearchableIfAvailable(query: $query, promptKey: promptKey))
            #if os(iOS)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("cancel") { dismiss() }
                }
            }
            #endif
        }
    }
}

// MARK: الأفلام (تحميل حسب الفئة)

/// شاشة أفلام: فئات أولاً وصفوف مختصرة تُجلب عند الظهور، لا المكتبة كلها.
struct MoviesView: View {
    @ObservedObject var library: LibraryViewModel
    @State private var categories: [MediaCategory] = []
    @State private var rows: [String: [MovieItem]] = [:]
    @State private var loaded = false
    @State private var query = ""
    @State private var searchAllResults: [MovieItem]?
    @State private var searchingAll = false
    @State private var openedMovie: MovieItem?
    @State private var playing: Channel?
    @State private var showAllCategories = false

    private var visibleCategories: [MediaCategory] {
        categories.filter { !library.isCategoryHidden($0.name) }
    }

    /// عناصر محمّلة أصلاً (من صفوف الفئات الأولى) للواجهة وأفضل 20 والبحث الفوري.
    private var pool: [MovieItem] {
        var seen = Set<String>()
        return visibleCategories.flatMap { rows[$0.id] ?? [] }.filter {
            !library.isItemHidden($0.id) && seen.insert($0.id).inserted
        }
    }

    private var heroItems: [HeroItemData] {
        Array(pool.filter { $0.posterURL != nil }.prefix(8)).map { movie in
            HeroItemData(id: movie.id, title: movie.name,
                         subtitle: heroSubtitle(rating: movie.rating, extra: movie.categoryName),
                         posterURL: movie.posterURL)
        }
    }

    private var top20: [HeroItemData] {
        let sorted = pool.sorted {
            if $0.ratingValue != $1.ratingValue { return $0.ratingValue > $1.ratingValue }
            return ($0.addedDate ?? .distantPast) > ($1.addedDate ?? .distantPast)
        }
        return Array(sorted.prefix(20)).map { movie in
            HeroItemData(id: movie.id, title: movie.name, subtitle: nil,
                         posterURL: movie.posterURL)
        }
    }

    var body: some View {
        Group {
            if !loaded {
                ProgressView().controlSize(.large)
            } else if categories.isEmpty {
                ContentUnavailableView("no_movies", systemImage: "film")
            } else if !query.isEmpty {
                searchResults
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 26) {
                        HeroCarousel(items: heroItems) { item in
                            openedMovie = pool.first { $0.id == item.id }
                        }
                        AllCategoriesButton(count: visibleCategories.count) {
                            showAllCategories = true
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
                                openedMovie = pool.first { $0.id == item.id }
                            }
                        }
                        ForEach(Array(visibleCategories.prefix(5))) { category in
                            MovieCategoryRow(category: category, library: library,
                                             initial: rows[category.id]) { items in
                                rows[category.id] = items
                            } onOpen: { movie in
                                openedMovie = movie
                            }
                        }
                    }
                    .padding(.bottom, 32)
                }
                .ignoresSafeArea(edges: .top)
            }
        }
        .modifier(SearchableIfAvailable(query: $query, promptKey: "search_movies"))
        .onChange(of: query) { _, _ in searchAllResults = nil }
        .navigationDestination(item: $openedMovie) { movie in
            MovieDetailView(movie: movie, library: library)
        }
        .sheet(isPresented: $showAllCategories) {
            AllCategoriesView(categories: visibleCategories,
                              promptKey: "search_movies") { category in
                MovieCategoryView(category: category, library: library)
            }
        }
        .task {
            categories = await library.loadMovieCategories()
            // أول ثلاث فئات فقط للواجهة العلوية، والباقي عند التمرير إليها.
            for category in visibleCategories.prefix(3) where rows[category.id] == nil {
                rows[category.id] = await library.loadMovies(category: category)
            }
            loaded = true
        }
        .fullScreenCover(item: $playing) { channel in
            PlayerScreen(channel: channel, channels: [channel], library: library)
        }
    }

    private var searchResults: some View {
        let local = pool.filter { $0.name.localizedCaseInsensitiveContains(query) }
        let shown = (searchAllResults ?? local).filter { !library.isItemHidden($0.id) }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                if searchAllResults == nil {
                    Button {
                        searchingAll = true
                        Task {
                            let all = await library.loadAllMovies()
                            searchAllResults = all.filter {
                                $0.name.localizedCaseInsensitiveContains(query)
                            }
                            searchingAll = false
                        }
                    } label: {
                        HStack(spacing: 10) {
                            if searchingAll { ProgressView() }
                            Label(searchingAll ? "searching_all" : "search_all",
                                  systemImage: "magnifyingglass")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(.ultraThinMaterial,
                                    in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .disabled(searchingAll)
                    .padding(.horizontal)
                }
                PagedGrid(itemCount: shown.count) { index in
                    let movie = shown[index]
                    Button {
                        openedMovie = movie
                    } label: {
                        PosterCard(title: movie.name, posterURL: movie.posterURL,
                                   systemImage: "film")
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 18)
        }
    }
}

/// صف فئة أفلام مختصر يُجلب عند ظهوره أول مرة فقط.
private struct MovieCategoryRow: View {
    let category: MediaCategory
    @ObservedObject var library: LibraryViewModel
    let initial: [MovieItem]?
    let onLoaded: ([MovieItem]) -> Void
    let onOpen: (MovieItem) -> Void
    @State private var items: [MovieItem]?

    private var visible: [MovieItem] {
        (items ?? initial ?? []).filter { !library.isItemHidden($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink {
                MovieCategoryView(category: category, library: library)
            } label: {
                CategoryRowHeader(name: category.name,
                                  count: items?.count ?? initial?.count)
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)

            if items == nil && initial == nil {
                ProgressView().padding(.horizontal)
            } else if visible.isEmpty {
                Text("no_movies").font(.subheadline).foregroundStyle(.secondary)
                    .padding(.horizontal)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 16) {
                        ForEach(visible.prefix(15)) { movie in
                            Button {
                                onOpen(movie)
                            } label: {
                                PosterCard(title: movie.name, posterURL: movie.posterURL,
                                           systemImage: "film")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
        .task(id: category.id) {
            guard items == nil, initial == nil else { return }
            let loaded = await library.loadMovies(category: category)
            items = loaded
            onLoaded(loaded)
        }
    }
}

/// كل أفلام فئة واحدة بشبكة مقسّمة وبحث داخلها.
private struct MovieCategoryView: View {
    let category: MediaCategory
    @ObservedObject var library: LibraryViewModel
    @State private var movies: [MovieItem] = []
    @State private var loaded = false
    @State private var query = ""
    @State private var openedMovie: MovieItem?

    private var shown: [MovieItem] {
        movies.filter {
            !library.isItemHidden($0.id) &&
            (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        Group {
            if !loaded {
                ProgressView().controlSize(.large)
            } else {
                ScrollView {
                    PagedGrid(itemCount: shown.count) { index in
                        let movie = shown[index]
                        Button {
                            openedMovie = movie
                        } label: {
                            PosterCard(title: movie.name, posterURL: movie.posterURL,
                                       systemImage: "film")
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 18)
                }
            }
        }
        .navigationTitle(category.name)
        .modifier(SearchableIfAvailable(query: $query, promptKey: "search_movies"))
        .navigationDestination(item: $openedMovie) { movie in
            MovieDetailView(movie: movie, library: library)
        }
        .task {
            movies = await library.loadMovies(category: category)
            loaded = true
        }
    }
}

// MARK: المسلسلات (تحميل حسب الفئة)

/// شاشة مسلسلات: فئات أولاً وصفوف مختصرة تُجلب عند الظهور.
struct SeriesView: View {
    @ObservedObject var library: LibraryViewModel
    @State private var categories: [MediaCategory] = []
    @State private var rows: [String: [SeriesItem]] = [:]
    @State private var loaded = false
    @State private var query = ""
    @State private var searchAllResults: [SeriesItem]?
    @State private var searchingAll = false
    @State private var openedSeries: SeriesItem?
    @State private var playing: Channel?
    @State private var showAllCategories = false

    private var visibleCategories: [MediaCategory] {
        categories.filter { !library.isCategoryHidden($0.name) }
    }

    private var pool: [SeriesItem] {
        var seen = Set<String>()
        return visibleCategories.flatMap { rows[$0.id] ?? [] }.filter {
            !library.isItemHidden($0.id) && seen.insert($0.id).inserted
        }
    }

    private var heroItems: [HeroItemData] {
        Array(pool.filter { $0.posterURL != nil }.prefix(8)).map { item in
            HeroItemData(id: item.id, title: item.name,
                         subtitle: heroSubtitle(rating: item.rating,
                                                extra: item.releaseYear ?? item.categoryName),
                         posterURL: item.posterURL)
        }
    }

    private var top20: [HeroItemData] {
        Array(pool.sorted { $0.ratingValue > $1.ratingValue }.prefix(20)).map { item in
            HeroItemData(id: item.id, title: item.name, subtitle: nil,
                         posterURL: item.posterURL)
        }
    }

    var body: some View {
        Group {
            if !loaded {
                ProgressView().controlSize(.large)
            } else if categories.isEmpty {
                ContentUnavailableView("no_series", systemImage: "rectangle.stack")
            } else if !query.isEmpty {
                searchResults
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 26) {
                        HeroCarousel(items: heroItems) { item in
                            openedSeries = pool.first { $0.id == item.id }
                        }
                        AllCategoriesButton(count: visibleCategories.count) {
                            showAllCategories = true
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
                                openedSeries = pool.first { $0.id == item.id }
                            }
                        }
                        ForEach(Array(visibleCategories.prefix(5))) { category in
                            SeriesCategoryRow(category: category, library: library,
                                              initial: rows[category.id]) { items in
                                rows[category.id] = items
                            } onOpen: { item in
                                openedSeries = item
                            }
                        }
                    }
                    .padding(.bottom, 32)
                }
                .ignoresSafeArea(edges: .top)
            }
        }
        .modifier(SearchableIfAvailable(query: $query, promptKey: "search_series"))
        .onChange(of: query) { _, _ in searchAllResults = nil }
        .navigationDestination(item: $openedSeries) { item in
            SeriesDetailView(series: item, library: library)
        }
        .sheet(isPresented: $showAllCategories) {
            AllCategoriesView(categories: visibleCategories,
                              promptKey: "search_series") { category in
                SeriesCategoryView(category: category, library: library)
            }
        }
        .task {
            categories = await library.loadSeriesCategories()
            for category in visibleCategories.prefix(3) where rows[category.id] == nil {
                rows[category.id] = await library.loadSeries(category: category)
            }
            loaded = true
        }
        .fullScreenCover(item: $playing) { channel in
            PlayerScreen(channel: channel, channels: [channel], library: library)
        }
    }

    private var searchResults: some View {
        let local = pool.filter { $0.name.localizedCaseInsensitiveContains(query) }
        let shown = (searchAllResults ?? local).filter { !library.isItemHidden($0.id) }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                if searchAllResults == nil {
                    Button {
                        searchingAll = true
                        Task {
                            let all = await library.loadAllSeries()
                            searchAllResults = all.filter {
                                $0.name.localizedCaseInsensitiveContains(query)
                            }
                            searchingAll = false
                        }
                    } label: {
                        HStack(spacing: 10) {
                            if searchingAll { ProgressView() }
                            Label(searchingAll ? "searching_all" : "search_all",
                                  systemImage: "magnifyingglass")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(.ultraThinMaterial,
                                    in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .disabled(searchingAll)
                    .padding(.horizontal)
                }
                PagedGrid(itemCount: shown.count) { index in
                    let item = shown[index]
                    Button {
                        openedSeries = item
                    } label: {
                        PosterCard(title: item.name, posterURL: item.posterURL,
                                   systemImage: "rectangle.stack")
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 18)
        }
    }
}

/// صف فئة مسلسلات مختصر يُجلب عند ظهوره أول مرة فقط.
private struct SeriesCategoryRow: View {
    let category: MediaCategory
    @ObservedObject var library: LibraryViewModel
    let initial: [SeriesItem]?
    let onLoaded: ([SeriesItem]) -> Void
    let onOpen: (SeriesItem) -> Void
    @State private var items: [SeriesItem]?

    private var visible: [SeriesItem] {
        (items ?? initial ?? []).filter { !library.isItemHidden($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink {
                SeriesCategoryView(category: category, library: library)
            } label: {
                CategoryRowHeader(name: category.name,
                                  count: items?.count ?? initial?.count)
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)

            if items == nil && initial == nil {
                ProgressView().padding(.horizontal)
            } else if visible.isEmpty {
                Text("no_series").font(.subheadline).foregroundStyle(.secondary)
                    .padding(.horizontal)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 16) {
                        ForEach(visible.prefix(15)) { item in
                            Button {
                                onOpen(item)
                            } label: {
                                PosterCard(title: item.name, posterURL: item.posterURL,
                                           systemImage: "rectangle.stack")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
        .task(id: category.id) {
            guard items == nil, initial == nil else { return }
            let loaded = await library.loadSeries(category: category)
            items = loaded
            onLoaded(loaded)
        }
    }
}

/// كل مسلسلات فئة واحدة بشبكة مقسّمة وبحث داخلها.
private struct SeriesCategoryView: View {
    let category: MediaCategory
    @ObservedObject var library: LibraryViewModel
    @State private var series: [SeriesItem] = []
    @State private var loaded = false
    @State private var query = ""
    @State private var openedSeries: SeriesItem?

    private var shown: [SeriesItem] {
        series.filter {
            !library.isItemHidden($0.id) &&
            (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        Group {
            if !loaded {
                ProgressView().controlSize(.large)
            } else {
                ScrollView {
                    PagedGrid(itemCount: shown.count) { index in
                        let item = shown[index]
                        Button {
                            openedSeries = item
                        } label: {
                            PosterCard(title: item.name, posterURL: item.posterURL,
                                       systemImage: "rectangle.stack")
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 18)
                }
            }
        }
        .navigationTitle(category.name)
        .modifier(SearchableIfAvailable(query: $query, promptKey: "search_series"))
        .navigationDestination(item: $openedSeries) { item in
            SeriesDetailView(series: item, library: library)
        }
        .task {
            series = await library.loadSeries(category: category)
            loaded = true
        }
    }
}

// MARK: صفحات التفاصيل

/// ترويسة تفاصيل على طراز المرجع: خلفية بزوايا دائرية، عنوان،
/// سطر بيانات (سنة • مواسم/مدة • تقييم • نوع)، وصف وطاقم.
private struct DetailHeader: View {
    let title: String
    let backdropURL: URL?
    let posterURL: URL?
    let metaLine: String?
    let plot: String?
    let cast: String?
    let director: String?
    let country: String?

    private var headerHeight: CGFloat {
        #if os(tvOS)
        620
        #else
        460
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            CachedImage(url: backdropURL ?? posterURL, targetWidth: 900)
                .frame(maxWidth: .infinity)
                .frame(height: headerHeight)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 28))
                .padding(.horizontal, 16)

            VStack(alignment: .leading, spacing: 12) {
                Text(title)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let metaLine {
                    Text(metaLine)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let plot, !plot.isEmpty {
                    Text(plot)
                        .font(.body)
                        .foregroundStyle(.primary.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                detailRow(label: "cast", value: cast)
                detailRow(label: "director", value: director)
                detailRow(label: "country", value: country)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// صف بيانات يلتف داخل عرض الشاشة ولا يوسّع الحاوية أبداً.
    @ViewBuilder
    private func detailRow(label: LocalizedStringKey, value: String?) -> some View {
        if let value, !value.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// سطر بيانات التفاصيل من حقول الخادم فقط، دون اختلاق.
private func metaLine(year: String?, middle: String?, rating: String?,
                      genre: String?, category: String?) -> String? {
    var parts: [String] = []
    if let year, !year.isEmpty { parts.append(year) }
    if let middle, !middle.isEmpty { parts.append(middle) }
    if let rating, let value = Double(rating), value > 0 {
        parts.append("★ \(rating)")
    }
    if let genre, !genre.isEmpty {
        parts.append(genre)
    } else if parts.isEmpty, let category, !category.isEmpty {
        parts.append(category)
    }
    return parts.isEmpty ? nil : parts.joined(separator: " • ")
}

/// أزرار إجراءات التفاصيل: تشغيل برتقالي عريض ومفضلة وقائمة خيارات.
private struct DetailActions: View {
    let playEnabled: Bool
    let isFavorite: Bool
    let isHidden: Bool
    let categoryName: String?
    let isCategoryLocked: Bool
    let onPlay: () -> Void
    let onToggleFavorite: () -> Void
    let onToggleHidden: () -> Void
    let onToggleCategoryLock: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button(action: onPlay) {
                Label("play", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .disabled(!playEnabled)

            Button(action: onToggleFavorite) {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.title3)
                    .foregroundStyle(.orange)
                    .padding(14)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)

            Menu {
                Button(action: onToggleFavorite) {
                    Label(isFavorite ? "remove_favorite" : "add_favorite",
                          systemImage: isFavorite ? "heart.slash" : "heart")
                }
                Button(action: onToggleHidden) {
                    Label(isHidden ? "unhide_item" : "hide_item",
                          systemImage: isHidden ? "eye" : "eye.slash")
                }
                if categoryName != nil {
                    Button(action: onToggleCategoryLock) {
                        Label(isCategoryLocked ? "unlock_category" : "lock_category",
                              systemImage: isCategoryLocked ? "lock.open" : "lock")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.title3)
                    .padding(14)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
    }
}

/// صفحة تفاصيل فيلم غنية مع زر تشغيل.
private struct MovieDetailView: View {
    let movie: MovieItem
    @ObservedObject var library: LibraryViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var details: XtreamMediaInfo?
    @State private var playing: Channel?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                DetailHeader(
                    title: details?.name ?? movie.name,
                    backdropURL: details?.backdrop.flatMap(URL.init(string:)),
                    posterURL: details?.poster.flatMap(URL.init(string:)) ?? movie.posterURL,
                    metaLine: metaLine(year: details?.releaseYear,
                                       middle: details?.durationText,
                                       rating: details?.rating ?? movie.rating,
                                       genre: details?.genre,
                                       category: movie.categoryName),
                    plot: details?.plot,
                    cast: details?.cast,
                    director: details?.director,
                    country: details?.country)

                DetailActions(
                    playEnabled: true,
                    isFavorite: library.isItemFavorite(movie.id),
                    isHidden: library.isItemHidden(movie.id),
                    categoryName: movie.categoryName,
                    isCategoryLocked: library.isCategoryLocked(movie.categoryName),
                    onPlay: {
                        library.markWatched(movie.asChannel)
                        playing = movie.asChannel
                    },
                    onToggleFavorite: { library.toggleItemFavorite(movie.id) },
                    onToggleHidden: {
                        library.toggleItemHidden(movie.id)
                        if library.isItemHidden(movie.id) { dismiss() }
                    },
                    onToggleCategoryLock: {
                        if let category = movie.categoryName {
                            library.toggleCategoryLock(category)
                        }
                    })
                    .padding(.bottom, 32)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 16)
        }
        .task {
            details = await library.loadMovieDetails(for: movie)
        }
        .fullScreenCover(item: $playing) { channel in
            PlayerScreen(channel: channel, channels: [channel], library: library)
        }
    }
}

/// بطاقة حلقة بأبعاد ثابتة: صورة 16:9 وتحتها S/E والمدة، بلا تداخل.
private struct EpisodeCard: View {
    let episode: EpisodeItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CachedImage(url: episode.posterURL, targetWidth: 340,
                        systemImage: "play.rectangle")
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 14))
            HStack(spacing: 8) {
                Text("S\(episode.season) E\(episode.episodeNumber)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                if let duration = episode.durationText {
                    Text(duration)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            Text(episode.title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// صفحة تفاصيل مسلسل غنية مع حلقات بالمواسم على طراز المرجع.
private struct SeriesDetailView: View {
    let series: SeriesItem
    @ObservedObject var library: LibraryViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var details: XtreamMediaInfo?
    @State private var seasons: [(season: Int, episodes: [EpisodeItem])] = []
    @State private var loaded = false
    @State private var playing: Channel?
    @AppStorage("episodeCardLayout") private var episodeCardLayout = "vertical"

    private var horizontal: Bool { episodeCardLayout == "horizontal" }

    private var rowCardWidth: CGFloat {
        #if os(tvOS)
        380
        #else
        165
        #endif
    }

    private var gridColumns: [GridItem] {
        #if os(tvOS)
        [GridItem(.adaptive(minimum: 320, maximum: 420), spacing: 32)]
        #else
        [GridItem(.adaptive(minimum: 150, maximum: 200), spacing: 14)]
        #endif
    }

    private var firstEpisode: EpisodeItem? { seasons.first?.episodes.first }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                DetailHeader(
                    title: details?.name ?? series.name,
                    backdropURL: details?.backdrop.flatMap(URL.init(string:))
                        ?? series.backdropURL,
                    posterURL: details?.poster.flatMap(URL.init(string:))
                        ?? series.posterURL,
                    metaLine: metaLine(
                        year: details?.releaseYear ?? series.releaseYear,
                        middle: seasons.isEmpty ? details?.durationText
                            : "\(seasons.count) " + String(localized: "seasons_unit"),
                        rating: details?.rating ?? series.rating,
                        genre: details?.genre ?? series.genre,
                        category: series.categoryName),
                    plot: details?.plot ?? series.plot,
                    cast: details?.cast ?? series.cast,
                    director: details?.director ?? series.director,
                    country: details?.country)

                DetailActions(
                    playEnabled: firstEpisode != nil,
                    isFavorite: library.isItemFavorite(series.id),
                    isHidden: library.isItemHidden(series.id),
                    categoryName: series.categoryName,
                    isCategoryLocked: library.isCategoryLocked(series.categoryName),
                    onPlay: {
                        if let episode = firstEpisode {
                            library.markWatched(episode.asChannel)
                            playing = episode.asChannel
                        }
                    },
                    onToggleFavorite: { library.toggleItemFavorite(series.id) },
                    onToggleHidden: {
                        library.toggleItemHidden(series.id)
                        if library.isItemHidden(series.id) { dismiss() }
                    },
                    onToggleCategoryLock: {
                        if let category = series.categoryName {
                            library.toggleCategoryLock(category)
                        }
                    })

                if !loaded {
                    ProgressView().controlSize(.large)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 30)
                }

                ForEach(seasons, id: \.season) { season in
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 6) {
                            Text("season")
                            Text("\(season.season)")
                        }
                        .font(.title3.weight(.bold))
                        .padding(.horizontal, 16)

                        if horizontal {
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: 16) {
                                    ForEach(season.episodes) { episode in
                                        episodeButton(episode)
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        } else {
                            LazyVGrid(columns: gridColumns,
                                      alignment: .leading, spacing: 20) {
                                ForEach(season.episodes) { episode in
                                    episodeButton(episode)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 16)
            .padding(.bottom, 32)
        }
        .task {
            let detail = await library.loadSeriesDetail(for: series)
            details = detail.info
            seasons = detail.seasons
            loaded = true
        }
        .fullScreenCover(item: $playing) { channel in
            PlayerScreen(channel: channel, channels: [channel], library: library)
        }
    }

    private func episodeButton(_ episode: EpisodeItem) -> some View {
        Button {
            library.markWatched(episode.asChannel)
            playing = episode.asChannel
        } label: {
            EpisodeCard(episode: episode)
                .foregroundStyle(.primary)
                .frame(width: horizontal ? rowCardWidth : nil)
                .frame(maxWidth: horizontal ? nil : .infinity)
        }
        .buttonStyle(.plain)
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
                                        CachedImage(url: channel.logoURL, targetWidth: 120,
                                                    contentMode: .fit,
                                                    systemImage: "sportscourt")
                                            .frame(width: 52, height: 40)
                                            .clipped()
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
