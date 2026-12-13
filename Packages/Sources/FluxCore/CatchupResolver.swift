import Foundation

/// حلّ روابط أرشيف الخادم (Server-Side Catch-Up) من Xtream أو قالب M3U.
public enum CatchupResolver {
    /// هل ما زال البرنامج داخل نافذة الأرشيف المتاحة للقناة؟
    public static func isWithinArchive(channel: Channel, programStart: Date, now: Date = Date()) -> Bool {
        guard let days = channel.catchupDays, days > 0 else { return false }
        let earliest = now.addingTimeInterval(-TimeInterval(days) * 86_400)
        return programStart >= earliest && programStart <= now
    }

    /// رابط أرشيف لبرنامج محدد. يفضّل Xtream إن توفر العميل، وإلا قالب catchup-source.
    public static func archiveURL(
        channel: Channel,
        start: Date,
        durationMinutes: Int,
        xtreamClient: XtreamClient? = nil
    ) -> URL? {
        if let xtreamClient, let streamID = channel.xtreamStreamID {
            return xtreamClient.timeshiftURL(
                streamID: streamID, start: start, durationMinutes: max(1, durationMinutes))
        }
        if let template = channel.catchupSourceTemplate {
            return URL(string: expand(template: template, start: start, durationMinutes: durationMinutes))
        }
        return nil
    }

    /// رابط أرشيف يبدأ قبل عدد معين من الدقائق من الآن (للرجوع السريع).
    public static func archiveURL(
        channel: Channel,
        minutesAgo: Int,
        durationMinutes: Int,
        xtreamClient: XtreamClient? = nil,
        now: Date = Date()
    ) -> URL? {
        archiveURL(
            channel: channel,
            start: now.addingTimeInterval(-TimeInterval(minutesAgo) * 60),
            durationMinutes: durationMinutes,
            xtreamClient: xtreamClient
        )
    }

    /// توسيع قوالب catchup-source الشائعة: {utc} و{lutc} و{duration} ومتغيرات التاريخ.
    static func expand(template: String, start: Date, durationMinutes: Int) -> String {
        let utc = Int(start.timeIntervalSince1970)
        let end = utc + durationMinutes * 60
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)

        func component(_ format: String) -> String {
            formatter.dateFormat = format
            return formatter.string(from: start)
        }

        var result = template
        let replacements: [(String, String)] = [
            ("{utc}", String(utc)),
            ("${start}", String(utc)),
            ("{lutc}", String(end)),
            ("${end}", String(end)),
            ("{duration}", String(durationMinutes * 60)),
            ("${duration}", String(durationMinutes * 60)),
            ("{Y}", component("yyyy")),
            ("{m}", component("MM")),
            ("{d}", component("dd")),
            ("{H}", component("HH")),
            ("{M}", component("mm")),
            ("{S}", component("ss"))
        ]
        for (placeholder, value) in replacements {
            result = result.replacingOccurrences(of: placeholder, with: value)
        }
        return result
    }
}
