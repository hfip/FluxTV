import Foundation

/// فيلم جاهز للعرض والتشغيل من أي مصدر Xtream.
public struct MovieItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var posterURL: URL?
    public var categoryName: String?
    public var streamURL: URL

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
    public var categoryName: String?
    public var plot: String?
}

/// حلقة جاهزة للتشغيل.
public struct EpisodeItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var season: Int
    public var episodeNumber: Int
    public var streamURL: URL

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
                        name: stream.name,
                        posterURL: stream.streamIcon.flatMap(URL.init(string:)),
                        categoryName: stream.categoryID.flatMap { names[$0] },
                        streamURL: client.vodStreamURL(
                            streamID: stream.streamID,
                            containerExtension: stream.containerExtension ?? "mp4"))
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
                        categoryName: item.categoryID.flatMap { names[$0] },
                        plot: item.plot)
                }
            } catch {
                report(error)
            }
        }
        if !allSeries.isEmpty { seriesCache = allSeries }
        return allSeries
    }

    /// حلقات مسلسل مجمّعة بالمواسم.
    func loadEpisodes(for series: SeriesItem) async -> [(season: Int, episodes: [EpisodeItem])] {
        guard let credentials = KeychainStore.credentials(for: series.sourceID) else { return [] }
        let client = XtreamClient(credentials: credentials)
        do {
            let info = try await client.seriesInfo(seriesID: series.seriesID)
            return info.seasons.map { season, episodes in
                (season: season, episodes: episodes.map { episode in
                    EpisodeItem(
                        id: "\(series.id)/ep-\(episode.id)",
                        title: episode.title.isEmpty ? series.name : episode.title,
                        season: episode.season ?? season,
                        episodeNumber: episode.episodeNumber ?? 0,
                        streamURL: client.seriesEpisodeURL(
                            episodeID: episode.id,
                            containerExtension: episode.containerExtension ?? "mp4"))
                })
            }
        } catch {
            report(error)
            return []
        }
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
}
