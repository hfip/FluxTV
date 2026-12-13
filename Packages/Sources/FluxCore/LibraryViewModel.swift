import Foundation
import SwiftUI

/// نموذج عرض المكتبة المشترك بين iOS وtvOS.
@MainActor
public final class LibraryViewModel: ObservableObject {
    @Published public internal(set) var state: LibraryState
    @Published public var isLoading = false
    @Published public var errorMessage: String?

    let store: LibraryStore
    /// ذاكرة فئات وعناصر كل فئة (لا تُجلب المكتبة كلها إلا بطلب صريح).
    var movieCategoriesCache: [MediaCategory]?
    var seriesCategoriesCache: [MediaCategory]?
    var moviesByCategoryCache: [String: [MovieItem]] = [:]
    var seriesByCategoryCache: [String: [SeriesItem]] = [:]
    var allMoviesCache: [MovieItem]?
    var allSeriesCache: [SeriesItem]?
    /// طلبات جلب فئات جارية: تُشارك بين الصفوف ولا تُلغى بمغادرة الشاشة.
    var movieCategoryTasks: [String: Task<[MovieItem]?, Never>] = [:]
    var seriesCategoryTasks: [String: Task<[SeriesItem]?, Never>] = [:]

    public init(store: LibraryStore = LibraryStore()) {
        self.store = store
        self.state = store.load()
    }

    public var allChannels: [Channel] { state.allChannels }

    public var favoriteChannels: [Channel] {
        allChannels.filter { state.favoriteChannelIDs.contains($0.id) }
    }

    public var recentChannels: [Channel] {
        let byID = Dictionary(uniqueKeysWithValues: allChannels.map { ($0.id, $0) })
        return state.recentChannelIDs.compactMap { byID[$0] }
    }

    public func isFavorite(_ channel: Channel) -> Bool {
        state.favoriteChannelIDs.contains(channel.id)
    }

    public func toggleFavorite(_ channel: Channel) {
        if state.favoriteChannelIDs.contains(channel.id) {
            state.favoriteChannelIDs.remove(channel.id)
        } else {
            state.favoriteChannelIDs.insert(channel.id)
        }
        persist()
    }

    public func markWatched(_ channel: Channel) {
        state.watchedItemIDs.insert(channel.id)
        state.recentChannelIDs.removeAll { $0 == channel.id }
        state.recentChannelIDs.insert(channel.id, at: 0)
        state.recentChannelIDs = Array(state.recentChannelIDs.prefix(30))
        state.recentItems.removeAll { $0.id == channel.id }
        state.recentItems.insert(RecentItem(
            id: channel.id, name: channel.name, groupTitle: channel.groupTitle,
            posterURL: channel.logoURL, streamURL: channel.streamURL), at: 0)
        state.recentItems = Array(state.recentItems.prefix(40))
        persist()
    }

    /// عناصر متابعة المشاهدة: أفلام أو حلقات أو قنوات بحسب الطلب.
    public func recentItems(movies: Bool = false, episodes: Bool = false) -> [RecentItem] {
        state.recentItems.filter { item in
            if movies { return item.isMovie }
            if episodes { return item.isEpisode }
            return !item.isMovie && !item.isEpisode
        }
    }

    public func removeSource(_ source: PlaylistSource) {
        let removedIDs = Set((state.channelsBySource[source.id.uuidString] ?? []).map(\.id))
        state.sources.removeAll { $0.id == source.id }
        state.channelsBySource[source.id.uuidString] = nil
        state.favoriteChannelIDs.subtract(removedIDs)
        state.recentChannelIDs.removeAll { removedIDs.contains($0) }
        KeychainStore.deleteCredentials(for: source.id)
        clearMediaCaches()
        persist()
    }

    // MARK: إضافة المصادر

    public func addM3U(name: String, url: URL) async {
        await run {
            let (data, _) = try await URLSession.shared.data(from: url)
            let result = M3UParser.parse(data: data)
            let source = PlaylistSource(name: name, kind: .m3u, url: url, epgURL: result.epgURL)
            self.insert(source: source, channels: result.channels)
        }
    }

    public func addM3UText(name: String, text: String) {
        let result = M3UParser.parse(text)
        let source = PlaylistSource(name: name, kind: .m3u, url: nil, epgURL: result.epgURL)
        insert(source: source, channels: result.channels)
    }

    public func addXtream(name: String, credentials: XtreamCredentials) async {
        await run {
            let client = XtreamClient(credentials: credentials)
            try await client.authenticate()
            async let categoriesTask = client.liveCategories()
            async let streamsTask = client.liveStreams()
            let categories = try await categoriesTask
            let streams = try await streamsTask
            let categoryNames = Dictionary(uniqueKeysWithValues: categories.map { ($0.categoryID, $0.categoryName) })
            let channels = streams.map { client.channel(from: $0, categoryName: $0.categoryID.flatMap { categoryNames[$0] }) }
            let source = PlaylistSource(name: name, kind: .xtreamCodes, url: credentials.serverURL, epgURL: client.epgURL)
            KeychainStore.saveCredentials(credentials, for: source.id)
            self.insert(source: source, channels: channels)
        }
    }

    /// تحديث قنوات مصدر موجود من رابطه أو حسابه المحفوظ.
    public func refresh(_ source: PlaylistSource) async {
        switch source.kind {
        case .m3u:
            guard let url = source.url else { return }
            await run {
                let (data, _) = try await URLSession.shared.data(from: url)
                let result = M3UParser.parse(data: data)
                self.replaceChannels(for: source, with: result.channels)
            }
        case .xtreamCodes:
            guard let credentials = KeychainStore.credentials(for: source.id) else { return }
            await run {
                let client = XtreamClient(credentials: credentials)
                async let categoriesTask = client.liveCategories()
                async let streamsTask = client.liveStreams()
                let categories = try await categoriesTask
                let streams = try await streamsTask
                let categoryNames = Dictionary(uniqueKeysWithValues: categories.map { ($0.categoryID, $0.categoryName) })
                let channels = streams.map { client.channel(from: $0, categoryName: $0.categoryID.flatMap { categoryNames[$0] }) }
                self.replaceChannels(for: source, with: channels)
            }
        }
    }


    /// المصدر الذي تنتمي إليه قناة (من بادئة معرّفها).
    public func source(for channel: Channel) -> PlaylistSource? {
        let prefix = channel.id.components(separatedBy: "/").first ?? ""
        return state.sources.first { $0.id.uuidString == prefix }
    }

    /// عميل Xtream لقناة إن كان مصدرها حساب Xtream وبياناته محفوظة.
    public func xtreamClient(for channel: Channel) -> XtreamClient? {
        guard let source = source(for: channel), source.kind == .xtreamCodes,
              let credentials = KeychainStore.credentials(for: source.id) else { return nil }
        return XtreamClient(credentials: credentials)
    }

    // MARK: داخلي

    private func insert(source: PlaylistSource, channels: [Channel]) {
        state.sources.append(source)
        state.channelsBySource[source.id.uuidString] = prefixed(channels, source: source)
        clearMediaCaches()
        persist()
    }

    private func replaceChannels(for source: PlaylistSource, with channels: [Channel]) {
        state.channelsBySource[source.id.uuidString] = prefixed(channels, source: source)
        persist()
    }

    /// معرّفات فريدة عالمياً حتى لا تتصادم المفضلة بين المصادر.
    private func prefixed(_ channels: [Channel], source: PlaylistSource) -> [Channel] {
        channels.map { channel in
            var copy = channel
            copy.id = "\(source.id.uuidString)/\(channel.id)"
            return copy
        }
    }

    private func persist() {
        store.save(state)
    }

    private func run(_ operation: @escaping () async throws -> Void) async {
        isLoading = true
        errorMessage = nil
        do {
            try await operation()
        } catch is CancellationError {
            // إلغاء المهمة عند تبديل التبويب ليس خطأً يُعرض للمستخدم
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }
}
