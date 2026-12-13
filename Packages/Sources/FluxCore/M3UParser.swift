import Foundation

public struct M3UParseResult: Sendable {
    public var channels: [Channel]
    /// رابط دليل البرامج من وسم x-tvg-url أو url-tvg في سطر #EXTM3U.
    public var epgURL: URL?
}

/// محلل قوائم M3U/M3U8: يقرأ tvg-id وtvg-name وtvg-logo وgroup-title ووسوم catchup.
public enum M3UParser {
    public static func parse(_ text: String) -> M3UParseResult {
        var channels: [Channel] = []
        var epgURL: URL?
        var pending: [String: String]?
        var pendingName: String?
        var currentGroup: String?

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            if line.hasPrefix("#EXTM3U") {
                let attrs = attributes(in: line)
                if let value = attrs["x-tvg-url"] ?? attrs["url-tvg"] {
                    epgURL = URL(string: value)
                }
            } else if line.hasPrefix("#EXTINF") {
                pending = attributes(in: line)
                pendingName = displayName(in: line)
            } else if line.hasPrefix("#EXTGRP:") {
                currentGroup = String(line.dropFirst("#EXTGRP:".count))
                    .trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("#") {
                continue
            } else {
                // سطر رابط البث
                guard let streamURL = URL(string: line) else {
                    pending = nil
                    pendingName = nil
                    continue
                }
                let attrs = pending ?? [:]
                let name = pendingName ?? attrs["tvg-name"] ?? streamURL.lastPathComponent
                let tvgID = attrs["tvg-id"]
                let catchupDays = attrs["catchup-days"].flatMap(Int.init)
                    ?? (attrs["catchup"] != nil ? 1 : nil)
                channels.append(Channel(
                    id: tvgID ?? "\(name)|\(line)",
                    name: name,
                    groupTitle: attrs["group-title"] ?? currentGroup,
                    logoURL: attrs["tvg-logo"].flatMap(URL.init(string:)),
                    streamURL: streamURL,
                    epgChannelID: tvgID,
                    catchupDays: catchupDays,
                    catchupSourceTemplate: attrs["catchup-source"]
                ))
                pending = nil
                pendingName = nil
            }
        }
        return M3UParseResult(channels: channels, epgURL: epgURL)
    }

    public static func parse(data: Data) -> M3UParseResult {
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        return parse(text)
    }

    /// يستخرج أزواج key="value" من سطر #EXTINF أو #EXTM3U.
    static func attributes(in line: String) -> [String: String] {
        var result: [String: String] = [:]
        var rest = Substring(line)
        while let equals = rest.firstIndex(of: "=") {
            // اسم المفتاح: آخر كلمة قبل علامة =
            let before = rest[..<equals]
            guard let keyStart = before.lastIndex(where: { $0 == " " || $0 == "\t" }) else { break }
            let key = String(before[before.index(after: keyStart)...]).lowercased()
            let afterEquals = rest[rest.index(after: equals)...]
            guard afterEquals.first == "\"",
                  let closingQuote = afterEquals.dropFirst().firstIndex(of: "\"") else { break }
            let value = String(afterEquals[afterEquals.index(after: afterEquals.startIndex)..<closingQuote])
            if !key.isEmpty { result[key] = value }
            rest = afterEquals[afterEquals.index(after: closingQuote)...]
        }
        return result
    }

    /// اسم القناة هو ما بعد أول فاصلة خارج علامات الاقتباس.
    static func displayName(in line: String) -> String? {
        var inQuotes = false
        for index in line.indices {
            let character = line[index]
            if character == "\"" { inQuotes.toggle() }
            if character == "," && !inQuotes {
                let name = String(line[line.index(after: index)...])
                    .trimmingCharacters(in: .whitespaces)
                return name.isEmpty ? nil : name
            }
        }
        return nil
    }
}

public extension Array where Element == Channel {
    /// بحث فوري يتجاهل حالة الأحرف والتشكيل، ويدعم العربية والإنجليزية.
    func searching(_ query: String) -> [Channel] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return self }
        return filter {
            $0.name.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                || ($0.groupTitle?.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != nil)
        }
    }

    /// القنوات مجمّعة حسب group-title مع الحفاظ على ترتيب الظهور.
    func groupedByCategory() -> [(category: String, channels: [Channel])] {
        var order: [String] = []
        var groups: [String: [Channel]] = [:]
        for channel in self {
            let key = channel.groupTitle ?? "—"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(channel)
        }
        return order.map { ($0, groups[$0] ?? []) }
    }
}
