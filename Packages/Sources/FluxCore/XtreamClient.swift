import Foundation

public struct XtreamCredentials: Codable, Hashable, Sendable {
    public var serverURL: URL
    public var username: String
    public var password: String

    public init(serverURL: URL, username: String, password: String) {
        self.serverURL = serverURL
        self.username = username
        self.password = password
    }
}

public struct XtreamCategory: Identifiable, Codable, Hashable, Sendable {
    public var id: String { categoryID }
    public var categoryID: String
    public var categoryName: String
    public var parentID: Int?

    enum CodingKeys: String, CodingKey {
        case categoryID = "category_id"
        case categoryName = "category_name"
        case parentID = "parent_id"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        categoryID = try container.decodeFlexibleString(forKey: .categoryID)
        categoryName = try container.decodeFlexibleString(forKey: .categoryName)
        parentID = try container.decodeFlexibleIntIfPresent(forKey: .parentID)
    }
}

public struct XtreamLiveStream: Identifiable, Codable, Hashable, Sendable {
    public var id: Int { streamID }
    public var streamID: Int
    public var name: String
    public var streamIcon: String?
    public var epgChannelID: String?
    public var categoryID: String?
    /// 1 يعني أن القناة تدعم أرشيف الخادم (Catch-Up).
    public var tvArchive: Int
    public var tvArchiveDuration: Int

    enum CodingKeys: String, CodingKey {
        case streamID = "stream_id"
        case name
        case streamIcon = "stream_icon"
        case epgChannelID = "epg_channel_id"
        case categoryID = "category_id"
        case tvArchive = "tv_archive"
        case tvArchiveDuration = "tv_archive_duration"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        streamID = try container.decodeFlexibleInt(forKey: .streamID)
        name = try container.decodeFlexibleString(forKey: .name)
        streamIcon = try container.decodeIfPresent(String.self, forKey: .streamIcon)
        epgChannelID = try container.decodeIfPresent(String.self, forKey: .epgChannelID)
        categoryID = try? container.decodeFlexibleString(forKey: .categoryID)
        tvArchive = (try? container.decodeFlexibleInt(forKey: .tvArchive)) ?? 0
        tvArchiveDuration = (try? container.decodeFlexibleInt(forKey: .tvArchiveDuration)) ?? 0
    }

    public var supportsArchive: Bool { tvArchive == 1 && tvArchiveDuration > 0 }
}

public struct XtreamVODStream: Identifiable, Codable, Hashable, Sendable {
    public var id: Int { streamID }
    public var streamID: Int
    public var name: String
    public var streamIcon: String?
    public var categoryID: String?
    public var containerExtension: String?
    public var rating: String?
    /// وقت الإضافة إلى مكتبة الخادم (ثوانٍ منذ 1970) إن أرسله الخادم.
    public var added: String?

    enum CodingKeys: String, CodingKey {
        case streamID = "stream_id"
        case name
        case streamIcon = "stream_icon"
        case categoryID = "category_id"
        case containerExtension = "container_extension"
        case rating
        case added
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        streamID = try container.decodeFlexibleInt(forKey: .streamID)
        name = try container.decodeFlexibleString(forKey: .name)
        streamIcon = try container.decodeIfPresent(String.self, forKey: .streamIcon)
        categoryID = try? container.decodeFlexibleString(forKey: .categoryID)
        containerExtension = try container.decodeIfPresent(String.self, forKey: .containerExtension)
        rating = try? container.decodeFlexibleString(forKey: .rating)
        added = try? container.decodeFlexibleString(forKey: .added)
    }
}

public struct XtreamSeries: Identifiable, Codable, Hashable, Sendable {
    public var id: Int { seriesID }
    public var seriesID: Int
    public var name: String
    public var cover: String?
    public var categoryID: String?
    public var plot: String?
    public var rating: String?
    public var releaseDate: String?
    public var genre: String?
    public var cast: String?
    public var director: String?
    public var backdropPath: String?

    enum CodingKeys: String, CodingKey {
        case seriesID = "series_id"
        case name
        case cover
        case categoryID = "category_id"
        case plot
        case rating
        case releaseDate
        case genre, cast, director
        case backdropPath = "backdrop_path"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        seriesID = try container.decodeFlexibleInt(forKey: .seriesID)
        name = try container.decodeFlexibleString(forKey: .name)
        cover = try container.decodeIfPresent(String.self, forKey: .cover)
        categoryID = try? container.decodeFlexibleString(forKey: .categoryID)
        plot = try container.decodeIfPresent(String.self, forKey: .plot)
        rating = try? container.decodeFlexibleString(forKey: .rating)
        releaseDate = try container.decodeIfPresent(String.self, forKey: .releaseDate)
        genre = try? container.decodeFlexibleString(forKey: .genre)
        cast = try? container.decodeFlexibleString(forKey: .cast)
        director = try? container.decodeFlexibleString(forKey: .director)
        backdropPath = try? container.decodeFlexibleStringOrFirst(forKey: .backdropPath)
    }
}

/// بيانات وصفية غنية لفيلم أو مسلسل من get_vod_info / get_series_info.
/// أسماء الحقول تختلف بين الخوادم، فنقبل كل الصيغ الشائعة.
public struct XtreamMediaInfo: Hashable, Sendable {
    public var name: String?
    public var poster: String?
    public var backdrop: String?
    public var plot: String?
    public var rating: String?
    public var releaseDate: String?
    public var genre: String?
    public var cast: String?
    public var director: String?
    public var duration: String?
    public var durationSecs: Int?
    public var country: String?
    public var age: String?
    public var trailer: String?

    public init() {}

    /// مدة مقروءة: نص الخادم إن وجد وإلا من الثواني.
    public var durationText: String? {
        if let duration, !duration.isEmpty, duration != "0" { return duration }
        guard let durationSecs, durationSecs > 0 else { return nil }
        let hours = durationSecs / 3600
        let minutes = (durationSecs % 3600) / 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }

    public var releaseYear: String? {
        guard let releaseDate, releaseDate.count >= 4 else { return nil }
        let year = String(releaseDate.prefix(4))
        return year.allSatisfy(\.isNumber) ? year : nil
    }
}

extension XtreamMediaInfo: Decodable {
    enum CodingKeys: String, CodingKey {
        case name, title, plot, description, rating, genre, cast, actors, director
        case duration, country, age
        case movieImage = "movie_image"
        case cover
        case coverBig = "cover_big"
        case backdropPath = "backdrop_path"
        case releaseDate
        case releaseDateLower = "releasedate"
        case releaseDateSnake = "release_date"
        case durationSecs = "duration_secs"
        case episodeRunTime = "episode_run_time"
        case youtubeTrailer = "youtube_trailer"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func str(_ keys: [CodingKeys]) -> String? {
            for key in keys {
                if let value = try? c.decodeFlexibleStringOrFirst(forKey: key),
                   !value.isEmpty, value != "null" {
                    return value
                }
            }
            return nil
        }
        name = str([.name, .title])
        poster = str([.movieImage, .coverBig, .cover])
        backdrop = str([.backdropPath])
        plot = str([.plot, .description])
        rating = str([.rating])
        releaseDate = str([.releaseDate, .releaseDateLower, .releaseDateSnake])
        genre = str([.genre])
        cast = str([.cast, .actors])
        director = str([.director])
        duration = str([.duration])
        durationSecs = (try? c.decodeFlexibleInt(forKey: .durationSecs))
            ?? (try? c.decodeFlexibleInt(forKey: .episodeRunTime)).map { $0 * 60 }
        country = str([.country])
        age = str([.age])
        trailer = str([.youtubeTrailer])
    }
}

/// رد get_vod_info: معلومات الفيلم وبيانات البث.
public struct XtreamVODInfo: Decodable, Sendable {
    public var info: XtreamMediaInfo?

    enum CodingKeys: String, CodingKey { case info }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        info = try? container.decode(XtreamMediaInfo.self, forKey: .info)
    }
}


public struct XtreamEpisode: Identifiable, Decodable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var containerExtension: String?
    public var season: Int?
    public var episodeNumber: Int?
    /// بيانات الحلقة الوصفية (صورة مصغرة ووصف ومدة) إن أرسلها الخادم.
    public var info: XtreamMediaInfo?

    enum CodingKeys: String, CodingKey {
        case id, title, info
        case containerExtension = "container_extension"
        case season
        case episodeNumber = "episode_num"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeFlexibleString(forKey: .id)
        title = (try? container.decodeFlexibleString(forKey: .title)) ?? ""
        containerExtension = try container.decodeIfPresent(String.self, forKey: .containerExtension)
        season = try container.decodeFlexibleIntIfPresent(forKey: .season)
        episodeNumber = try container.decodeFlexibleIntIfPresent(forKey: .episodeNumber)
        info = try? container.decode(XtreamMediaInfo.self, forKey: .info)
    }
}

public struct XtreamSeriesInfo: Decodable, Sendable {
    /// البيانات الوصفية للمسلسل (ملصق وخلفية ووصف وتقييم وطاقم).
    public var info: XtreamMediaInfo?
    /// الحلقات مجمّعة برقم الموسم كنص كما ترسلها الخوادم.
    public var episodes: [String: [XtreamEpisode]]

    enum CodingKeys: String, CodingKey { case info, episodes }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        info = try? container.decode(XtreamMediaInfo.self, forKey: .info)
        episodes = (try? container.decode([String: [XtreamEpisode]].self, forKey: .episodes)) ?? [:]
    }

    public var seasons: [(season: Int, episodes: [XtreamEpisode])] {
        episodes
            .map { (season: Int($0.key) ?? 0, episodes: $0.value.sorted {
                ($0.episodeNumber ?? 0) < ($1.episodeNumber ?? 0)
            }) }
            .sorted { $0.season < $1.season }
    }
}

/// معلومات حساب Xtream لعرضها في الملف الشخصي.
public struct XtreamAccountInfo: Hashable, Sendable {
    public var username: String
    public var status: String?
    public var expiryDate: Date?
    public var maxConnections: Int?
    public var activeConnections: Int?
}

public enum XtreamError: LocalizedError {
    case invalidServerURL
    case httpStatus(Int)
    case authenticationFailed

    public var errorDescription: String? {
        switch self {
        case .invalidServerURL: return "رابط الخادم غير صالح"
        case .httpStatus(let code): return "رد الخادم بحالة \(code)"
        case .authenticationFailed: return "اسم المستخدم أو كلمة المرور غير صحيحة"
        }
    }
}

/// عميل Xtream Codes API: بث مباشر وأفلام ومسلسلات ودليل برامج وأرشيف.
public struct XtreamClient: Sendable {
    public let credentials: XtreamCredentials
    private let session: URLSession

    public init(credentials: XtreamCredentials, session: URLSession = .shared) {
        self.credentials = credentials
        self.session = session
    }

    // MARK: روابط API

    func apiURL(action: String?, extraQuery: [URLQueryItem] = []) -> URL? {
        var components = URLComponents(url: credentials.serverURL, resolvingAgainstBaseURL: false)
        let basePath = components?.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
        components?.path = (basePath.isEmpty ? "" : "/\(basePath)") + "/player_api.php"
        var query = [
            URLQueryItem(name: "username", value: credentials.username),
            URLQueryItem(name: "password", value: credentials.password)
        ]
        if let action { query.append(URLQueryItem(name: "action", value: action)) }
        query.append(contentsOf: extraQuery)
        components?.queryItems = query
        return components?.url
    }

    private func fetch<T: Decodable>(_ type: T.Type, action: String?,
                                     extraQuery: [URLQueryItem] = []) async throws -> T {
        guard let url = apiURL(action: action, extraQuery: extraQuery) else {
            throw XtreamError.invalidServerURL
        }
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw XtreamError.httpStatus(http.statusCode)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    // MARK: التحقق والمحتوى

    private struct AuthResponse: Decodable {
        struct UserInfo: Decodable {
            let auth: Int?
            let username: String?
            let status: String?
            let expDate: String?
            let maxConnections: String?
            let activeCons: String?

            enum CodingKeys: String, CodingKey {
                case auth, username, status
                case expDate = "exp_date"
                case maxConnections = "max_connections"
                case activeCons = "active_cons"
            }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                auth = try? container.decodeFlexibleInt(forKey: .auth)
                username = try? container.decodeFlexibleString(forKey: .username)
                status = try? container.decodeFlexibleString(forKey: .status)
                expDate = try? container.decodeFlexibleString(forKey: .expDate)
                maxConnections = try? container.decodeFlexibleString(forKey: .maxConnections)
                activeCons = try? container.decodeFlexibleString(forKey: .activeCons)
            }
        }
        let userInfo: UserInfo?
        enum CodingKeys: String, CodingKey { case userInfo = "user_info" }
    }

    public func authenticate() async throws {
        let response = try await fetch(AuthResponse.self, action: nil)
        guard response.userInfo?.auth == 1 else { throw XtreamError.authenticationFailed }
    }

    /// حالة الحساب وتاريخ انتهائه كما يرسلهما الخادم.
    public func accountInfo() async throws -> XtreamAccountInfo {
        let response = try await fetch(AuthResponse.self, action: nil)
        guard let info = response.userInfo, info.auth == 1 else {
            throw XtreamError.authenticationFailed
        }
        return XtreamAccountInfo(
            username: info.username ?? credentials.username,
            status: info.status,
            expiryDate: info.expDate.flatMap { Double($0) }.map { Date(timeIntervalSince1970: $0) },
            maxConnections: info.maxConnections.flatMap { Int($0) },
            activeConnections: info.activeCons.flatMap { Int($0) })
    }

    public func liveCategories() async throws -> [XtreamCategory] {
        try await fetch([XtreamCategory].self, action: "get_live_categories")
    }

    public func liveStreams(categoryID: String? = nil) async throws -> [XtreamLiveStream] {
        var extra: [URLQueryItem] = []
        if let categoryID { extra.append(URLQueryItem(name: "category_id", value: categoryID)) }
        return try await fetch([XtreamLiveStream].self, action: "get_live_streams", extraQuery: extra)
    }

    public func vodCategories() async throws -> [XtreamCategory] {
        try await fetch([XtreamCategory].self, action: "get_vod_categories")
    }

    public func vodStreams(categoryID: String? = nil) async throws -> [XtreamVODStream] {
        var extra: [URLQueryItem] = []
        if let categoryID { extra.append(URLQueryItem(name: "category_id", value: categoryID)) }
        return try await fetch([XtreamVODStream].self, action: "get_vod_streams", extraQuery: extra)
    }

    public func seriesCategories() async throws -> [XtreamCategory] {
        try await fetch([XtreamCategory].self, action: "get_series_categories")
    }

    public func series(categoryID: String? = nil) async throws -> [XtreamSeries] {
        var extra: [URLQueryItem] = []
        if let categoryID { extra.append(URLQueryItem(name: "category_id", value: categoryID)) }
        return try await fetch([XtreamSeries].self, action: "get_series", extraQuery: extra)
    }

    /// تفاصيل فيلم كاملة (ملصق وخلفية ووصف وتقييم وطاقم ومدة).
    public func vodInfo(streamID: Int) async throws -> XtreamVODInfo {
        try await fetch(XtreamVODInfo.self, action: "get_vod_info",
                        extraQuery: [URLQueryItem(name: "vod_id", value: String(streamID))])
    }

    public func seriesInfo(seriesID: Int) async throws -> XtreamSeriesInfo {
        try await fetch(XtreamSeriesInfo.self, action: "get_series_info",
                        extraQuery: [URLQueryItem(name: "series_id", value: String(seriesID))])
    }

    /// رابط دليل البرامج XMLTV الخاص بالحساب.
    public var epgURL: URL? {
        var components = URLComponents(url: credentials.serverURL, resolvingAgainstBaseURL: false)
        let basePath = components?.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
        components?.path = (basePath.isEmpty ? "" : "/\(basePath)") + "/xmltv.php"
        components?.queryItems = [
            URLQueryItem(name: "username", value: credentials.username),
            URLQueryItem(name: "password", value: credentials.password)
        ]
        return components?.url
    }

    // MARK: روابط البث

    private func streamURL(path: String) -> URL {
        credentials.serverURL.appendingPathComponent(path)
    }

    public func liveStreamURL(streamID: Int, format: String = "m3u8") -> URL {
        streamURL(path: "live/\(credentials.username)/\(credentials.password)/\(streamID).\(format)")
    }

    public func vodStreamURL(streamID: Int, containerExtension: String) -> URL {
        streamURL(path: "movie/\(credentials.username)/\(credentials.password)/\(streamID).\(containerExtension)")
    }

    public func seriesEpisodeURL(episodeID: String, containerExtension: String) -> URL {
        streamURL(path: "series/\(credentials.username)/\(credentials.password)/\(episodeID).\(containerExtension)")
    }

    /// رابط أرشيف الخادم لبرنامج سابق: المدة بالدقائق والبداية بتوقيت الخادم المحلي.
    public func timeshiftURL(streamID: Int, start: Date, durationMinutes: Int,
                             timeZone: TimeZone = .current) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd:HH-mm"
        let startString = formatter.string(from: start)
        return streamURL(path: "timeshift/\(credentials.username)/\(credentials.password)/\(durationMinutes)/\(startString)/\(streamID).ts")
    }

    /// تحويل بث مباشر إلى نموذج Channel الموحد، مع ربط اسم التصنيف والأرشيف.
    public func channel(from stream: XtreamLiveStream, categoryName: String?) -> Channel {
        Channel(
            id: "xtream-\(stream.streamID)",
            name: stream.name,
            groupTitle: categoryName,
            logoURL: stream.streamIcon.flatMap(URL.init(string:)),
            streamURL: liveStreamURL(streamID: stream.streamID),
            epgChannelID: stream.epgChannelID,
            catchupDays: stream.supportsArchive ? stream.tvArchiveDuration : nil,
            xtreamStreamID: stream.streamID
        )
    }
}

// خوادم Xtream ترسل الأرقام أحياناً كنصوص وأحياناً كأرقام، فنفكها بمرونة.
extension KeyedDecodingContainer {
    func decodeFlexibleString(forKey key: Key) throws -> String {
        if let value = try? decode(String.self, forKey: key) { return value }
        if let value = try? decode(Int.self, forKey: key) { return String(value) }
        if let value = try? decode(Double.self, forKey: key) { return String(value) }
        throw DecodingError.typeMismatch(
            String.self,
            DecodingError.Context(codingPath: codingPath + [key], debugDescription: "Expected string or number")
        )
    }

    func decodeFlexibleInt(forKey key: Key) throws -> Int {
        if let value = try? decode(Int.self, forKey: key) { return value }
        if let value = try? decode(String.self, forKey: key), let int = Int(value) { return int }
        if let value = try? decode(Double.self, forKey: key) { return Int(value) }
        throw DecodingError.typeMismatch(
            Int.self,
            DecodingError.Context(codingPath: codingPath + [key], debugDescription: "Expected int or numeric string")
        )
    }

    /// نص أو رقم أو مصفوفة نصوص (backdrop_path يأتي بالصيغتين) -> أول قيمة.
    func decodeFlexibleStringOrFirst(forKey key: Key) throws -> String {
        if let value = try? decode([String].self, forKey: key), let first = value.first {
            return first
        }
        return try decodeFlexibleString(forKey: key)
    }

    func decodeFlexibleIntIfPresent(forKey key: Key) throws -> Int? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        return try? decodeFlexibleInt(forKey: key)
    }
}
