import Foundation
import Security

/// حالة المكتبة المحفوظة محلياً: المصادر والقنوات والمفضلة وسجل المشاهدة.
public struct LibraryState: Codable, Sendable {
    public var sources: [PlaylistSource] = []
    public var channelsBySource: [String: [Channel]] = [:]
    public var favoriteChannelIDs: Set<String> = []
    public var recentChannelIDs: [String] = []
    public var lockedGroupTitles: Set<String> = []

    public init() {}

    public var allChannels: [Channel] {
        sources.flatMap { channelsBySource[$0.id.uuidString] ?? [] }
    }
}

/// حفظ محلي بسيط وموثوق بصيغة JSON داخل مجلد Application Support.
public struct LibraryStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = base.appendingPathComponent("FluxTV/library.json")
        }
    }

    public func load() -> LibraryState {
        guard let data = try? Data(contentsOf: fileURL),
              let state = try? JSONDecoder().decode(LibraryState.self, from: data) else {
            return LibraryState()
        }
        return state
    }

    public func save(_ state: LibraryState) {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(state)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // الحفظ المحلي لا يجب أن يعطّل الواجهة أبداً
        }
    }
}

/// حفظ بيانات اعتماد Xtream في Keychain بدل ملف المكتبة.
public enum KeychainStore {
    private static let service = "com.fluxtv.credentials"

    public static func saveCredentials(_ credentials: XtreamCredentials, for sourceID: UUID) {
        guard let data = try? JSONEncoder().encode(credentials) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: sourceID.uuidString
        ]
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }

    public static func credentials(for sourceID: UUID) -> XtreamCredentials? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: sourceID.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(XtreamCredentials.self, from: data)
    }

    public static func deleteCredentials(for sourceID: UUID) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: sourceID.uuidString
        ]
        SecItemDelete(query as CFDictionary)
    }
}
