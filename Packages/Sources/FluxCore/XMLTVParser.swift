import Foundation

public struct EPGChannel: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var displayName: String
    public var iconURL: URL?
}

public struct EPGProgram: Identifiable, Codable, Hashable, Sendable {
    public var id: String { "\(channelID)|\(start.timeIntervalSince1970)" }
    public var channelID: String
    public var title: String
    public var summary: String?
    public var category: String?
    public var start: Date
    public var stop: Date

    public func isAiring(at date: Date = Date()) -> Bool {
        start <= date && date < stop
    }
}

/// دليل برامج كامل مع ربط سريع بين القناة وبرامجها.
public struct EPGGuide: Codable, Sendable {
    public var channels: [EPGChannel] = []
    public var programsByChannel: [String: [EPGProgram]] = [:]

    public init() {}

    /// البرنامج الحالي والتالي لقناة معينة.
    public func nowNext(channelID: String, at date: Date = Date()) -> (now: EPGProgram?, next: EPGProgram?) {
        let programs = (programsByChannel[channelID] ?? []).sorted { $0.start < $1.start }
        let now = programs.first { $0.isAiring(at: date) }
        let next = programs.first { $0.start > date }
        return (now, next)
    }

    /// برامج قناة في نافذة زمنية (لأرشيف Catch-Up والجدول).
    public func programs(channelID: String, from: Date, to: Date) -> [EPGProgram] {
        (programsByChannel[channelID] ?? [])
            .filter { $0.stop > from && $0.start < to }
            .sorted { $0.start < $1.start }
    }
}

/// محلل XMLTV يدعم .xml و.xml.gz.
public enum XMLTVParser {
    public static func parse(data: Data) -> EPGGuide {
        let xmlData = Gzip.isGzip(data) ? (Gzip.decompress(data) ?? Data()) : data
        let delegate = Delegate()
        let parser = XMLParser(data: xmlData)
        parser.delegate = delegate
        parser.parse()
        return delegate.guide
    }

    public static func fetchAndParse(url: URL, session: URLSession = .shared) async throws -> EPGGuide {
        let (data, _) = try await session.data(from: url)
        return parse(data: data)
    }

    /// تواريخ XMLTV تأتي بصيغ مثل 20261213050000 +0300 أو بدون منطقة زمنية.
    static func parseDate(_ value: String) -> Date? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        for format in ["yyyyMMddHHmmss Z", "yyyyMMddHHmmssZ", "yyyyMMddHHmmss", "yyyyMMddHHmm Z", "yyyyMMddHHmm"] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = format
            if !format.contains("Z") { formatter.timeZone = TimeZone(secondsFromGMT: 0) }
            if let date = formatter.date(from: trimmed) { return date }
        }
        return nil
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var guide = EPGGuide()
        private var currentChannel: EPGChannel?
        private var currentProgram: EPGProgram?
        private var currentElement = ""
        private var text = ""

        func parser(_ parser: XMLParser, didStartElement elementName: String,
                    namespaceURI: String?, qualifiedName qName: String?,
                    attributes attributeDict: [String: String]) {
            currentElement = elementName
            text = ""
            switch elementName {
            case "channel":
                currentChannel = EPGChannel(id: attributeDict["id"] ?? "", displayName: "", iconURL: nil)
            case "icon":
                if let src = attributeDict["src"] {
                    currentChannel?.iconURL = URL(string: src)
                }
            case "programme":
                if let start = attributeDict["start"].flatMap(XMLTVParser.parseDate),
                   let stop = attributeDict["stop"].flatMap(XMLTVParser.parseDate) {
                    currentProgram = EPGProgram(
                        channelID: attributeDict["channel"] ?? "",
                        title: "", summary: nil, category: nil,
                        start: start, stop: stop
                    )
                }
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String,
                    namespaceURI: String?, qualifiedName qName: String?) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch elementName {
            case "display-name":
                if currentChannel?.displayName.isEmpty == true {
                    currentChannel?.displayName = value
                }
            case "channel":
                if let channel = currentChannel, !channel.id.isEmpty {
                    guide.channels.append(channel)
                }
                currentChannel = nil
            case "title":
                if currentProgram?.title.isEmpty == true { currentProgram?.title = value }
            case "desc":
                if currentProgram?.summary == nil { currentProgram?.summary = value }
            case "category":
                if currentProgram?.category == nil { currentProgram?.category = value }
            case "programme":
                if let program = currentProgram, !program.channelID.isEmpty {
                    guide.programsByChannel[program.channelID, default: []].append(program)
                }
                currentProgram = nil
            default:
                break
            }
            text = ""
        }
    }
}
