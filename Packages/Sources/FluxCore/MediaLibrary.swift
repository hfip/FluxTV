import Foundation

/// فيلم جاهز للعرض والتشغيل من أي مصدر Xtream.
public struct MovieItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var sourceID: UUID
    public var streamID: Int
    public var name: String
    public var posterURL: URL?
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
public struct SeriesItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var sourceID: UUID
    public var seriesID: Int
    public var name: String
    public var posterURL: URL?
    public var backdropURL: URL?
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

public extension LibraryViewModel {
    /// كل الأفلام من مصادر Xtream المحفوظة.
    func loadMovies() async -> [MovieItem] {
        if let moviesCache { return moviesCache }
        var movies: [MovieItem] = []
        for source in state.sources where source.kind == .xtreamCodes {
            guard let credentials = KeychainStore.credentials(for: source.id) else { continue }
            let client = XtreamClient(credentials: credentials)
            do {
                async let categoriesTask = client.vodCategories()
                async let streamsTask = client.vodStreams()
                let categories = try await categoriesTask
                let streams = try await streamsTask
                let names = Dictionary(uniqueKeysWithValues: categories.map { ($0.categoryID, $0.categoryName) })
                movies += streams.map { stream in
                    MovieItem(
                        id: "\(source.id.uuidString)/movie-\(stream.streamID)",
                        sourceID: source.id,
                        streamID: stream.streamID,
                        name: stream.name,
                        posterURL: stream.streamIcon.flatMap(URL.init(string:)),
                        categoryName: stream.categoryID.flatMap { names[$0] },
                        streamURL: client.vodStreamURL(
                            streamID: stream.streamID,
                            containerExtension: stream.containerExtension ?? "mp4"),
                        rating: stream.rating,
                        addedDate: stream.added.flatMap { Double($0) }
                            .map { Date(timeIntervalSince1970: $0) })
                }
            } catch {
                report(error)
            }
        }
        if !movies.isEmpty { moviesCache = movies }
        return movies
    }

    /// كل المسلسلات من مصادر Xtream المحفوظة.
    func loadSeries() async -> [SeriesItem] {
        if let seriesCache { return seriesCache }
        var allSeries: [SeriesItem] = []
        for source in state.sources where source.kind == .xtreamCodes {
            guard let credentials = KeychainStore.credentials(for: source.id) else { continue }
            let client = XtreamClient(credentials: credentials)
            do {
                async let categoriesTask = client.seriesCategories()
                async let seriesTask = client.series()
                let categories = try await categoriesTask
                let series = try await seriesTask
                let names = Dictionary(uniqueKeysWithValues: categories.map { ($0.categoryID, $0.categoryName) })
                allSeries += series.map { item in
                    SeriesItem(
                        id: "\(source.id.uuidString)/series-\(item.seriesID)",
                        sourceID: source.id,
                        seriesID: item.seriesID,
                        name: item.name,
                        posterURL: item.cover.flatMap(URL.init(string:)),
                        backdropURL: item.backdropPath.flatMap(URL.init(string:)),
                        categoryName: item.categoryID.flatMap { names[$0] },
                        plot: item.plot,
                        rating: item.rating,
                        releaseYear: item.releaseDate.map { String($0.prefix(4)) },
                        genre: item.genre,
                        cast: item.cast,
                        director: item.director)
                }
            } catch {
                report(error)
            }
        }
        if !allSeries.isEmpty { seriesCache = allSeries }
        return allSeries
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

    // MARK: الفئات المخفية والرياضة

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

    /// قنوات ظاهرة (ليست في فئة مخفية).
    var visibleChannels: [Channel] {
        allChannels.filter { !isCategoryHidden($0.groupTitle) }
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

    var cachedMoviesCount: Int { moviesCache?.count ?? 0 }
    var cachedSeriesCount: Int { seriesCache?.count ?? 0 }

    /// حجم الذاكرة المؤقتة (صور الشبكة وذاكرة Timeshift) بالبايت.
    func cacheSizeBytes() -> Int64 {
        var total = Int64(URLCache.shared.currentDiskUsage)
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
        if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            try? FileManager.default.removeItem(
                at: caches.appendingPathComponent("TimeshiftBuffer"))
        }
    }
}
