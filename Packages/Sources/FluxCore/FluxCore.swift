import Foundation

/// معلومات أساسية عن حزمة FluxCore المشتركة بين iOS وtvOS.
public enum FluxCoreInfo {
    public static let version = "1.4.0"
    public static let minimumOSVersion = "17.4"
}

/// نوع مصدر قائمة التشغيل الذي يضيفه المستخدم بنفسه.
public enum PlaylistSourceKind: String, Codable, Sendable, CaseIterable {
    case m3u
    case xtreamCodes
}

/// وصف مصدر قائمة تشغيل. لا تُحفظ كلمات المرور هنا؛ مكانها Keychain في المراحل التالية.
public struct PlaylistSource: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var kind: PlaylistSourceKind
    public var url: URL?
    public var epgURL: URL?

    public init(id: UUID = UUID(), name: String, kind: PlaylistSourceKind, url: URL? = nil, epgURL: URL? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.url = url
        self.epgURL = epgURL
    }
}

/// قناة واحدة بعد تحليل قائمة التشغيل (يُستكمل التحليل في المرحلة الثانية).
public struct Channel: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var groupTitle: String?
    public var logoURL: URL?
    public var streamURL: URL
    public var epgChannelID: String?
    public var catchupDays: Int?
    /// قالب رابط الأرشيف من وسم catchup-source في M3U (يُستبدل فيه {utc} و{lutc} لاحقاً).
    public var catchupSourceTemplate: String?
    /// معرّف البث في Xtream Codes لبناء روابط الأرشيف.
    public var xtreamStreamID: Int?

    public init(
        id: String,
        name: String,
        groupTitle: String? = nil,
        logoURL: URL? = nil,
        streamURL: URL,
        epgChannelID: String? = nil,
        catchupDays: Int? = nil,
        catchupSourceTemplate: String? = nil,
        xtreamStreamID: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.groupTitle = groupTitle
        self.logoURL = logoURL
        self.streamURL = streamURL
        self.epgChannelID = epgChannelID
        self.catchupDays = catchupDays
        self.catchupSourceTemplate = catchupSourceTemplate
        self.xtreamStreamID = xtreamStreamID
    }

    /// هل تدعم القناة الأرشيف من جهة الخادم؟
    public var supportsServerCatchup: Bool {
        (catchupDays ?? 0) > 0
    }
}
