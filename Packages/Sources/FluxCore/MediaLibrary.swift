import Foundation

/// فيلم جاهز للعرض والتشغيل من أي مصدر Xtream.
public struct MovieItem: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var sourceID: UUID
    public var streamID: Int
    public var name: String
    public var posterURL: URL?
    public var categoryID: String?
    public var categoryName: String?
    public var streamURL: URL
    /// تقييم الخادم كما هو (نص) إن أرسله، لا يُختلق.
    public var rating: String?
    /// وقت الإضافة إلى مكتبة الخادم إن أرسله.
    public var addedDate: Date?

    public var ratingValue: Double { Double(rating ?? "") ?? 0 }

    /// تحويله إلى Channel ليعمل في شاشة المشغّل الموحدة.
    public var asChannel: Channel {
        Channel(id: id, name: name, groupTitle: categoryName,
                logoURL: posterURL, streamURL: streamURL)
    }
}

/// مسلسل جاهز للعرض، تُجلب حلقاته عند فتحه.
public struct SeriesItem: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var sourceID: UUID
    public var seriesID: Int
    public var name: String
    public var posterURL: URL?
    public var backdropURL: URL?
    public var categoryID: String?
    public var categoryName: String?
    public var plot: String?
    public var rating: String?
    public var releaseYear: String?
    public var genre: String?
    public var cast: String?
    public var director: String?

    public var ratingValue: Double { Double(rating ?? "") ?? 0 }
}

/// حلقة جاهزة للتشغيل.
public struct EpisodeItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var season: Int
    public var episodeNumber: Int
    public var streamURL: URL
    /// صورة الحلقة المصغرة من الخادم، وإلا ملصق المسلسل.
    public var posterURL: URL?
    public var plot: String?
    public var durationText: String?

    public var asChannel: Channel {
        Channel(id: id, name: title, groupTitle: "S\(season) E\(episodeNumber)",
                streamURL: streamURL)
    }
}

/// فئة أفلام أو مسلسلات من مصدر Xtream، تُجلب عناصرها عند اختيارها فقط.
public struct MediaCategory: Identifiable, Codable, Hashable, Sendable {
    public var id: String { "\(sourceID.uuidString)/\(categoryID)" }
    public var sourceID: UUID
    public var categoryID: String
    public var name: String
}

/// ذاكرة قرص خفيفة لفئات وعناصر كل فئة بصلاحية زمنية،
/// حتى تفتح الشاشات فوراً دون جلب مكتبة ضخمة كل مرة.
enum MediaDiskCache {
    static let ttl: TimeInterval = 6 * 60 * 60

    private struct Entry<T: Codable>: Codable {
        var savedAt: Date
        var value: T
    }

    private static var directory: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("MediaCache", isDirectory: true)
    }

    private static func fileURL(for key: String) -> URL? {
        let safe = key.unicodeScalars.map {
            CharacterSet.alphanumerics.contains($0) ? Character($0) : "-"
        }
        return directory?.appendingPathComponent(String(safe) + ".json")
    }

    static func load<T: Codable>(_ type: T.Type, key: String) -> T? {
        guard let url = fileURL(for: key),
              let data = try? Data(contentsOf: url),
              let entry = try? JSONDecoder().decode(Entry<T>.self, from: data),
              Date().timeIntervalSince(entry.savedAt) < ttl else { return nil }
        return entry.value
    }

    static func save<T: Codable>(_ value: T, key: String) {
        guard let url = fileURL(for: key), let directory else { return }
        try? FileManager.default.createDirectory(at: directory,
                                                 withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(Entry(savedAt: Date(), value: value)) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func clear() {
        if let directory { try? FileManager.default.removeItem(at: directory) }
    }

    static var sizeBytes: Int64 {
        guard let directory,
              let enumerator = FileManager.default.enumerator(
                  at: directory, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            total += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        }
        return total
    }
}

public extension LibraryViewModel {
    // MARK: تحميل عند الطلب حسب الفئة

    private var xtreamSources: [(source: PlaylistSource, client: XtreamClient)] {
        state.sources.filter { $0.kind == .xtreamCodes }.compactMap { source in
            KeychainStore.credentials(for: source.id).map {
                (source: source, client: XtreamClient(credentials: $0))
            }
        }
    }

    /// فئات الأفلام فقط (طلب خفيف)، من الذاكرة أو القرص أو الخادم.
    func loadMovieCategories() async -> [MediaCategory] {
        if let movieCategoriesCache { return movieCategoriesCache }
        if let cached = MediaDiskCache.load([MediaCategory].self, key: "movie-categories") {
            movieCategoriesCache = cached
            return cached
        }
        var result: [MediaCategory] = []
        for (source, client) in xtreamSources {
            do {
                result += try await client.vodCategories().map {
                    MediaCategory(sourceID: source.id, categoryID: $0.categoryID,
                                  name: $0.categoryName)
                }
            } catch { report(error) }
        }
        if !result.isEmpty {
            movieCategoriesCache = result
            MediaDiskCache.save(result, key: "movie-categories")
        }
        return result
    }

    /// فئات المسلسلات فقط (طلب خفيف).
    func loadSeriesCategories() async -> [MediaCategory] {
        if let seriesCategoriesCache { return seriesCategoriesCache }
        if let cached = MediaDiskCache.load([MediaCategory].self, key: "series-categories") {
            seriesCategoriesCache = cached
            return cached
        }
        var result: [MediaCategory] = []
        for (source, client) in xtreamSources {
            do {
                result += try await client.seriesCategories().map {
                    MediaCategory(sourceID: source.id, categoryID: $0.categoryID,
                                  name: $0.categoryName)
                }
            } catch { report(error) }
        }
        if !result.isEmpty {
            seriesCategoriesCache = result
            MediaDiskCache.save(result, key: "series-categories")
        }
        return result
    }

    /// أفلام فئة واحدة فقط عبر category_id، مع ذاكرة لكل فئة.
    /// يعيد nil عند الفشل أو الإلغاء حتى لا تُعرض رسالة فراغ كاذبة،
    /// والطلب الجاري يُشارك بين الصفوف ولا يلغيه تمرير الشاشة.
    func loadMoviesResult(category: MediaCategory) async -> [MovieItem]? {
        if let cached = moviesByCategoryCache[category.id] { return cached }
        if let running = movieCategoryTasks[category.id] { return await running.value }
        let task = Task { [weak self] () -> [MovieItem]? in
            guard let self else { return nil }
            return await self.fetchMovies(category: category)
        }
        movieCategoryTasks[category.id] = task
        let result = await task.value
        movieCategoryTasks[category.id] = nil
        return result
    }

    private func fetchMovies(category: MediaCategory) async -> [MovieItem]? {
        let key = "movies-\(category.id)"
        if let cached = MediaDiskCache.load([MovieItem].self, key: key) {
            moviesByCategoryCache[category.id] = cached
            return cached
        }
        guard let credentials = KeychainStore.credentials(for: category.sourceID) else {
            return nil
        }
        let client = XtreamClient(credentials: credentials)
        do {
            let streams = try await client.vodStreams(categoryID: category.categoryID)
            let movies = streams.map { movie(from: $0, sourceID: category.sourceID,
                                             categoryName: category.name, client: client) }
            moviesByCategoryCache[category.id] = movies
            MediaDiskCache.save(movies, key: key)
            return movies
        } catch {
            report(error)
            return nil
        }
    }

    func loadMovies(category: MediaCategory) async -> [MovieItem] {
        await loadMoviesResult(category: category) ?? []
    }

    /// مسلسلات فئة واحدة فقط عبر category_id، مع ذاكرة لكل فئة.
    /// nil عند الفشل أو الإلغاء، والقائمة الفارغة تعني فراغاً حقيقياً فقط.
    func loadSeriesResult(category: MediaCategory) async -> [SeriesItem]? {
        if let cached = seriesByCategoryCache[category.id] { return cached }
        if let running = seriesCategoryTasks[category.id] { return await running.value }
        let task = Task { [weak self] () -> [SeriesItem]? in
            guard let self else { return nil }
            return await self.fetchSeries(category: category)
        }
        seriesCategoryTasks[category.id] = task
        let result = await task.value
        seriesCategoryTasks[category.id] = nil
        return result
    }

    private func fetchSeries(category: MediaCategory) async -> [SeriesItem]? {
        let key = "series-\(category.id)"
        if let cached = MediaDiskCache.load([SeriesItem].self, key: key) {
            seriesByCategoryCache[category.id] = cached
            return cached
        }
        guard let credentials = KeychainStore.credentials(for: category.sourceID) else {
            return nil
        }
        let client = XtreamClient(credentials: credentials)
        do {
            let items = try await client.series(categoryID: category.categoryID)
            let series = items.map { seriesItem(from: $0, sourceID: category.sourceID,
                                                categoryName: category.name) }
            seriesByCategoryCache[category.id] = series
            MediaDiskCache.save(series, key: key)
            return series
        } catch {
            report(error)
            return nil
        }
    }

    func loadSeries(category: MediaCategory) async -> [SeriesItem] {
        await loadSeriesResult(category: category) ?? []
    }

    /// عدد عناصر فئة إن كانت محمّلة أصلاً، دون أي جلب جديد.
    func knownCount(forMovieCategory category: MediaCategory) -> Int? {
        moviesByCategoryCache[category.id]?.count
    }

    func knownCount(forSeriesCategory category: MediaCategory) -> Int? {
        seriesByCategoryCache[category.id]?.count
    }

    /// كل الأفلام: لا تُستدعى إلا بطلب صريح (بحث في الكل).
    func loadAllMovies() async -> [MovieItem] {
        if let allMoviesCache { return allMoviesCache }
        var movies: [MovieItem] = []
        for (source, client) in xtreamSources {
            do {
                async let categoriesTask = client.vodCategories()
                async let streamsTask = client.vodStreams()
                let categories = try await categoriesTask
                let streams = try await streamsTask
                let names = Dictionary(uniqueKeysWithValues: categories.map {
                    ($0.categoryID, $0.categoryName)
                })
                movies += streams.map {
                    movie(from: $0, sourceID: source.id,
                          categoryName: $0.categoryID.flatMap { names[$0] }, client: client)
                }
            } catch { report(error) }
        }
        if !movies.isEmpty { allMoviesCache = movies }
        return movies
    }

    /// كل المسلسلات: لا تُستدعى إلا بطلب صريح (بحث في الكل).
    func loadAllSeries() async -> [SeriesItem] {
        if let allSeriesCache { return allSeriesCache }
        var allSeries: [SeriesItem] = []
        for (source, client) in xtreamSources {
            do {
                async let categoriesTask = client.seriesCategories()
                async let seriesTask = client.series()
                let categories = try await categoriesTask
                let series = try await seriesTask
                let names = Dictionary(uniqueKeysWithValues: categories.map {
                    ($0.categoryID, $0.categoryName)
                })
                allSeries += series.map {
                    seriesItem(from: $0, sourceID: source.id,
                               categoryName: $0.categoryID.flatMap { names[$0] })
                }
            } catch { report(error) }
        }
        if !allSeries.isEmpty { allSeriesCache = allSeries }
        return allSeries
    }

    private func movie(from stream: XtreamVODStream, sourceID: UUID,
                       categoryName: String?, client: XtreamClient) -> MovieItem {
        MovieItem(
            id: "\(sourceID.uuidString)/movie-\(stream.streamID)",
            sourceID: sourceID,
            streamID: stream.streamID,
            name: stream.name,
            posterURL: stream.streamIcon.flatMap(URL.init(string:)),
            categoryID: stream.categoryID,
            categoryName: categoryName,
            streamURL: client.vodStreamURL(
                streamID: stream.streamID,
                containerExtension: stream.containerExtension ?? "mp4"),
            rating: stream.rating,
            addedDate: stream.added.flatMap { Double($0) }
                .map { Date(timeIntervalSince1970: $0) })
    }

    private func seriesItem(from item: XtreamSeries, sourceID: UUID,
                            categoryName: String?) -> SeriesItem {
        SeriesItem(
            id: "\(sourceID.uuidString)/series-\(item.seriesID)",
            sourceID: sourceID,
            seriesID: item.seriesID,
            name: item.name,
            posterURL: item.cover.flatMap(URL.init(string:)),
            backdropURL: item.backdropPath.flatMap(URL.init(string:)),
            categoryID: item.categoryID,
            categoryName: categoryName,
            plot: item.plot,
            rating: item.rating,
            releaseYear: item.releaseDate.map { String($0.prefix(4)) },
            genre: item.genre,
            cast: item.cast,
            director: item.director)
    }

    /// تفاصيل فيلم كاملة من get_vod_info، وnil عند الفشل لتعرض الواجهة بيانات القائمة.
    func loadMovieDetails(for movie: MovieItem) async -> XtreamMediaInfo? {
        guard let credentials = KeychainStore.credentials(for: movie.sourceID) else { return nil }
        return try? await XtreamClient(credentials: credentials)
            .vodInfo(streamID: movie.streamID).info
    }

    /// تفاصيل مسلسل وحلقاته من get_series_info في طلب واحد.
    func loadSeriesDetail(for series: SeriesItem)
        async -> (info: XtreamMediaInfo?, seasons: [(season: Int, episodes: [EpisodeItem])]) {
        guard let credentials = KeychainStore.credentials(for: series.sourceID) else {
            return (nil, [])
        }
        let client = XtreamClient(credentials: credentials)
        do {
            let detail = try await client.seriesInfo(seriesID: series.seriesID)
            let seasons = detail.seasons.map { season, episodes in
                (season: season, episodes: episodes.map { episode in
                    EpisodeItem(
                        id: "\(series.id)/ep-\(episode.id)",
                        title: episode.title.isEmpty ? series.name : episode.title,
                        season: episode.season ?? season,
                        episodeNumber: episode.episodeNumber ?? 0,
                        streamURL: client.seriesEpisodeURL(
                            episodeID: episode.id,
                            containerExtension: episode.containerExtension ?? "mp4"),
                        posterURL: episode.info?.poster.flatMap(URL.init(string:))
                            ?? episode.info?.backdrop.flatMap(URL.init(string:))
                            ?? series.posterURL,
                        plot: episode.info?.plot,
                        durationText: episode.info?.durationText)
                })
            }
            return (detail.info, seasons)
        } catch {
            report(error)
            return (nil, [])
        }
    }

    /// حلقات مسلسل مجمّعة بالمواسم.
    func loadEpisodes(for series: SeriesItem) async -> [(season: Int, episodes: [EpisodeItem])] {
        await loadSeriesDetail(for: series).seasons
    }

    /// يعرض الخطأ للمستخدم متجاهلاً إلغاء المهام عند التنقل بين الشاشات.
    func report(_ error: Error) {
        if error is CancellationError { return }
        if let urlError = error as? URLError, urlError.code == .cancelled { return }
        errorMessage = error.localizedDescription
    }

    // MARK: قفل التصنيفات

    func isCategoryLocked(_ groupTitle: String?) -> Bool {
        guard let groupTitle else { return false }
        return state.lockedGroupTitles.contains(groupTitle)
    }

    func toggleCategoryLock(_ groupTitle: String) {
        if state.lockedGroupTitles.contains(groupTitle) {
            state.lockedGroupTitles.remove(groupTitle)
        } else {
            state.lockedGroupTitles.insert(groupTitle)
        }
        store.save(state)
    }

    var allCategories: [String] {
        Array(Set(allChannels.compactMap(\.groupTitle))).sorted()
    }

    // MARK: الفئات والأعمال المخفية والمفضلة

    func isCategoryHidden(_ groupTitle: String?) -> Bool {
        guard let groupTitle else { return false }
        return state.hiddenGroupTitles.contains(groupTitle)
    }

    func toggleCategoryHidden(_ groupTitle: String) {
        if state.hiddenGroupTitles.contains(groupTitle) {
            state.hiddenGroupTitles.remove(groupTitle)
        } else {
            state.hiddenGroupTitles.insert(groupTitle)
        }
        store.save(state)
    }

    func isItemHidden(_ id: String) -> Bool { state.hiddenItemIDs.contains(id) }

    func toggleItemHidden(_ id: String) {
        if state.hiddenItemIDs.contains(id) {
            state.hiddenItemIDs.remove(id)
        } else {
            state.hiddenItemIDs.insert(id)
        }
        store.save(state)
    }

    func isItemFavorite(_ id: String) -> Bool { state.favoriteItemIDs.contains(id) }

    func toggleItemFavorite(_ id: String) {
        if state.favoriteItemIDs.contains(id) {
            state.favoriteItemIDs.remove(id)
        } else {
            state.favoriteItemIDs.insert(id)
        }
        store.save(state)
    }

    func isWatched(_ id: String) -> Bool { state.watchedItemIDs.contains(id) }

    func toggleWatched(_ id: String) {
        if state.watchedItemIDs.contains(id) {
            state.watchedItemIDs.remove(id)
        } else {
            state.watchedItemIDs.insert(id)
        }
        store.save(state)
    }

    /// قنوات ظاهرة (ليست في فئة مخفية ولا أخفاها المستخدم بنفسه).
    var visibleChannels: [Channel] {
        allChannels.filter { !isCategoryHidden($0.groupTitle) && !isItemHidden($0.id) }
    }

    /// قنوات رياضية من مكتبة المستخدم بكلمات مفتاحية في الاسم أو الفئة.
    var sportsChannels: [Channel] {
        let keywords = ["sport", "bein", "رياض", "كرة", "football", "soccer",
                        "premier", "laliga", "champions", "nba", "tennis", "f1"]
        return visibleChannels.filter { channel in
            let haystack = (channel.name + " " + (channel.groupTitle ?? "")).lowercased()
            return keywords.contains { haystack.contains($0) }
        }
    }

    // MARK: الحساب والإحصاءات والتخزين

    func accountInfo(for source: PlaylistSource) async -> XtreamAccountInfo? {
        guard source.kind == .xtreamCodes,
              let credentials = KeychainStore.credentials(for: source.id) else { return nil }
        return try? await XtreamClient(credentials: credentials).accountInfo()
    }

    /// أعداد معروفة دون جلب المكتبة كلها (nil إن لم تُحمّل بعد).
    var knownMoviesCount: Int? {
        if let allMoviesCache { return allMoviesCache.count }
        let loaded = moviesByCategoryCache.values.reduce(0) { $0 + $1.count }
        return loaded > 0 ? loaded : nil
    }

    var knownSeriesCount: Int? {
        if let allSeriesCache { return allSeriesCache.count }
        let loaded = seriesByCategoryCache.values.reduce(0) { $0 + $1.count }
        return loaded > 0 ? loaded : nil
    }

    func clearMediaCaches() {
        movieCategoriesCache = nil
        seriesCategoriesCache = nil
        moviesByCategoryCache = [:]
        seriesByCategoryCache = [:]
        allMoviesCache = nil
        allSeriesCache = nil
        MediaDiskCache.clear()
    }

    /// حجم الذاكرة المؤقتة (صور الشبكة وبيانات الفئات وذاكرة Timeshift) بالبايت.
    func cacheSizeBytes() -> Int64 {
        var total = Int64(URLCache.shared.currentDiskUsage) + MediaDiskCache.sizeBytes
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        if let buffer = caches?.appendingPathComponent("TimeshiftBuffer"),
           let enumerator = FileManager.default.enumerator(
               at: buffer, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let file as URL in enumerator {
                total += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            }
        }
        return total
    }

    func clearCache() {
        URLCache.shared.removeAllCachedResponses()
        clearMediaCaches()
        if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            try? FileManager.default.removeItem(
                at: caches.appendingPathComponent("TimeshiftBuffer"))
        }
    }
}
