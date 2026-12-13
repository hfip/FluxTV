import Foundation
import Network

/// إعدادات ذاكرة Timeshift المحلية.
public struct TimeshiftConfiguration: Sendable {
    public var capacityMinutes: Int
    public var maxBytes: Int64
    public var port: UInt16

    public init(capacityMinutes: Int = 30, maxBytes: Int64 = 1_000_000_000, port: UInt16 = 18080) {
        self.capacityMinutes = capacityMinutes
        self.maxBytes = maxBytes
        self.port = port
    }
}

struct TimeshiftSegment: Sendable {
    var index: Int
    var duration: TimeInterval
    var fileName: String
    var downloadedAt: Date
    var byteCount: Int64
}

/// بروكسي Timeshift المحلي: ينزّل مقاطع البث المباشر إلى ذاكرة دائرية على القرص
/// ويعيد تقديمها للمشغّل كقائمة HLS منزلقة من 127.0.0.1، فيستطيع المستخدم
/// الإيقاف والرجوع والتقديم داخل النافذة المحفوظة ثم العودة إلى LIVE.
public final class TimeshiftProxy: NSObject, @unchecked Sendable {
    public let configuration: TimeshiftConfiguration
    public var onUpdate: ((TimeInterval) -> Void)?

    private let lock = NSLock()
    private var segments: [TimeshiftSegment] = []
    private var seenKeys: Set<String> = []
    private var nextIndex = 0
    private var listener: NWListener?
    private var pollTask: Task<Void, Never>?
    private var streamSession: URLSession?
    private var streamTask: URLSessionDataTask?
    private var currentFileHandle: FileHandle?
    private var currentSegmentStart: Date?
    private var currentSegmentBytes: Int64 = 0
    private let directory: URL
    private let queue = DispatchQueue(label: "com.fluxtv.timeshift")

    public init(configuration: TimeshiftConfiguration = TimeshiftConfiguration()) {
        self.configuration = configuration
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        directory = caches
            .appendingPathComponent("TimeshiftBuffer")
            .appendingPathComponent(UUID().uuidString)
        super.init()
    }

    /// رابط قائمة التشغيل المحلية الذي يُعطى للمشغّل.
    public var localPlaylistURL: URL {
        URL(string: "http://127.0.0.1:\(configuration.port)/live.m3u8")!
    }

    /// مدة النافذة المحفوظة حالياً بالثواني.
    public var bufferedSeconds: TimeInterval {
        lock.lock(); defer { lock.unlock() }
        return segments.reduce(0) { $0 + $1.duration }
    }

    public var segmentCount: Int {
        lock.lock(); defer { lock.unlock() }
        return segments.count
    }

    /// بدء التخزين المؤقت من رابط البث المباشر. ينتظر أول مقاطع قبل العودة.
    public func start(sourceURL: URL) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try startListener()
        if Self.isHLS(sourceURL) {
            await pollOnce(sourceURL: sourceURL)
            pollTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    guard let self, !Task.isCancelled else { return }
                    await self.pollOnce(sourceURL: sourceURL)
                }
            }
        } else {
            startDirectStream(sourceURL: sourceURL)
            // ننتظر أول مقطع مكتمل حتى يجد المشغّل ما يشغّله
            for _ in 0..<40 where segmentCount == 0 {
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
    }

    public func stop() {
        pollTask?.cancel()
        pollTask = nil
        streamTask?.cancel()
        streamSession?.invalidateAndCancel()
        streamSession = nil
        try? currentFileHandle?.close()
        currentFileHandle = nil
        listener?.cancel()
        listener = nil
        try? FileManager.default.removeItem(at: directory)
        lock.lock()
        segments = []
        seenKeys = []
        lock.unlock()
    }

    static func isHLS(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "m3u8"
            || url.absoluteString.lowercased().contains(".m3u8")
    }

    // MARK: جلب مقاطع HLS

    private func pollOnce(sourceURL: URL) async {
        do {
            let (data, _) = try await URLSession.shared.data(from: sourceURL)
            guard let text = String(data: data, encoding: .utf8) else { return }
            if let variant = Self.variantURL(in: text, baseURL: sourceURL) {
                let (variantData, _) = try await URLSession.shared.data(from: variant)
                guard let variantText = String(data: variantData, encoding: .utf8) else { return }
                await downloadNewSegments(from: variantText, baseURL: variant)
            } else {
                await downloadNewSegments(from: text, baseURL: sourceURL)
            }
        } catch {
            // انقطاع مؤقت في الشبكة: نحتفظ بالنافذة ونحاول في الدورة التالية
        }
    }

    private func downloadNewSegments(from playlist: String, baseURL: URL) async {
        for entry in Self.parseSegments(playlist: playlist, baseURL: baseURL) {
            lock.lock()
            let alreadySeen = seenKeys.contains(entry.key)
            if !alreadySeen { seenKeys.insert(entry.key) }
            lock.unlock()
            guard !alreadySeen else { continue }
            do {
                let (data, _) = try await URLSession.shared.data(from: entry.url)
                appendSegment(data: data, duration: entry.duration)
            } catch {
                continue
            }
        }
        evictIfNeeded()
        notifyUpdate()
    }

    private func appendSegment(data: Data, duration: TimeInterval) {
        lock.lock()
        let index = nextIndex
        nextIndex += 1
        lock.unlock()
        let fileName = "seg\(index).ts"
        let fileURL = directory.appendingPathComponent(fileName)
        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            return
        }
        lock.lock()
        segments.append(TimeshiftSegment(
            index: index, duration: duration, fileName: fileName,
            downloadedAt: Date(), byteCount: Int64(data.count)))
        segments.sort { $0.index < $1.index }
        lock.unlock()
    }

    /// إخلاء FIFO عند تجاوز مدة النافذة أو حد الحجم (مهم لحدود تخزين tvOS).
    private func evictIfNeeded() {
        lock.lock()
        var removed: [TimeshiftSegment] = []
        while segments.count > 1,
              segments.reduce(0, { $0 + $1.duration }) > TimeInterval(configuration.capacityMinutes * 60)
                || segments.reduce(0, { $0 + $1.byteCount }) > configuration.maxBytes {
            removed.append(segments.removeFirst())
        }
        lock.unlock()
        for segment in removed {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(segment.fileName))
        }
    }

    private func notifyUpdate() {
        let buffered = bufferedSeconds
        DispatchQueue.main.async { [weak self] in self?.onUpdate?(buffered) }
    }

    // MARK: بث TS مباشر بلا قائمة HLS

    private func startDirectStream(sourceURL: URL) {
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        streamSession = session
        openNextStreamSegment()
        streamTask = session.dataTask(with: sourceURL)
        streamTask?.resume()
    }

    private func openNextStreamSegment() {
        lock.lock()
        let index = nextIndex
        lock.unlock()
        let fileURL = directory.appendingPathComponent("seg\(index).ts")
        FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        currentFileHandle = try? FileHandle(forWritingTo: fileURL)
        currentSegmentStart = Date()
        currentSegmentBytes = 0
    }

    private func closeCurrentStreamSegment() {
        guard let start = currentSegmentStart else { return }
        try? currentFileHandle?.close()
        currentFileHandle = nil
        let duration = max(1, Date().timeIntervalSince(start))
        lock.lock()
        let index = nextIndex
        nextIndex += 1
        segments.append(TimeshiftSegment(
            index: index, duration: duration, fileName: "seg\(index).ts",
            downloadedAt: Date(), byteCount: currentSegmentBytes))
        lock.unlock()
        evictIfNeeded()
        notifyUpdate()
    }

    // MARK: خادم HTTP المحلي

    private func startListener() throws {
        guard let port = NWEndpoint.Port(rawValue: configuration.port) else {
            throw URLError(.badURL)
        }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredInterfaceType = .loopback
        let listener = try NWListener(using: parameters, on: port)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.start(queue: queue)
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, _ in
            guard let self, let data,
                  let request = String(data: data, encoding: .utf8),
                  let firstLine = request.components(separatedBy: "\r\n").first else {
                connection.cancel()
                return
            }
            let parts = firstLine.components(separatedBy: " ")
            let path = parts.count >= 2 ? parts[1] : "/"
            self.serve(path: path, on: connection)
        }
    }

    private func serve(path: String, on connection: NWConnection) {
        var status = "200 OK"
        var contentType = "application/vnd.apple.mpegurl"
        var body = Data()

        if path.hasPrefix("/live.m3u8") {
            lock.lock()
            let snapshot = segments
            lock.unlock()
            body = Data(Self.playlistText(segments: snapshot).utf8)
        } else if path.hasPrefix("/segments/") {
            let fileName = String(path.dropFirst("/segments/".count))
                .components(separatedBy: "?").first ?? ""
            // اسم ملف آمن فقط: seg<رقم>.ts
            if fileName.range(of: #"^seg[0-9]+\.ts$"#, options: .regularExpression) != nil,
               let data = try? Data(contentsOf: directory.appendingPathComponent(fileName)) {
                body = data
                contentType = "video/mp2t"
            } else {
                status = "404 Not Found"
            }
        } else {
            status = "404 Not Found"
        }

        var response = Data("""
        HTTP/1.1 \(status)\r
        Content-Type: \(contentType)\r
        Content-Length: \(body.count)\r
        Cache-Control: no-cache\r
        Connection: close\r
        \r

        """.utf8)
        response.append(body)
        connection.send(content: response, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    /// قائمة HLS منزلقة بلا ENDLIST: نافذة DVR يستطيع المشغّل التنقل داخلها.
    static func playlistText(segments: [TimeshiftSegment]) -> String {
        let targetDuration = max(1, Int(segments.map(\.duration).max() ?? 6) + 1)
        var lines = [
            "#EXTM3U",
            "#EXT-X-VERSION:3",
            "#EXT-X-TARGETDURATION:\(targetDuration)",
            "#EXT-X-MEDIA-SEQUENCE:\(segments.first?.index ?? 0)"
        ]
        for segment in segments {
            lines.append(String(format: "#EXTINF:%.3f,", segment.duration))
            lines.append("segments/\(segment.fileName)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: تحليل قوائم HLS

    struct PlaylistEntry {
        var key: String
        var url: URL
        var duration: TimeInterval
    }

    static func parseSegments(playlist: String, baseURL: URL) -> [PlaylistEntry] {
        var entries: [PlaylistEntry] = []
        var mediaSequence = 0
        var pendingDuration: TimeInterval = 6
        var offset = 0
        for rawLine in playlist.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXT-X-MEDIA-SEQUENCE:") {
                mediaSequence = Int(line.dropFirst("#EXT-X-MEDIA-SEQUENCE:".count)) ?? 0
            } else if line.hasPrefix("#EXTINF:") {
                let value = line.dropFirst("#EXTINF:".count).components(separatedBy: ",").first ?? ""
                pendingDuration = Double(value) ?? 6
            } else if !line.isEmpty, !line.hasPrefix("#") {
                if let url = URL(string: line, relativeTo: baseURL)?.absoluteURL {
                    entries.append(PlaylistEntry(
                        key: "seq-\(mediaSequence + offset)", url: url, duration: pendingDuration))
                }
                offset += 1
            }
        }
        return entries
    }

    /// اختيار أعلى نسخة جودة من قائمة رئيسية (Master Playlist).
    static func variantURL(in playlist: String, baseURL: URL) -> URL? {
        guard playlist.contains("#EXT-X-STREAM-INF") else { return nil }
        var best: (bandwidth: Int, url: URL)?
        var pendingBandwidth = 0
        for rawLine in playlist.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXT-X-STREAM-INF") {
                if let range = line.range(of: "BANDWIDTH=") {
                    let digits = line[range.upperBound...].prefix { $0.isNumber }
                    pendingBandwidth = Int(digits) ?? 0
                }
            } else if !line.isEmpty, !line.hasPrefix("#") {
                if let url = URL(string: line, relativeTo: baseURL)?.absoluteURL,
                   best == nil || pendingBandwidth > best!.bandwidth {
                    best = (pendingBandwidth, url)
                }
                pendingBandwidth = 0
            }
        }
        return best?.url
    }
}

extension TimeshiftProxy: URLSessionDataDelegate {
    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        try? currentFileHandle?.write(contentsOf: data)
        currentSegmentBytes += Int64(data.count)
        if let start = currentSegmentStart, Date().timeIntervalSince(start) >= 6 {
            closeCurrentStreamSegment()
            openNextStreamSegment()
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        closeCurrentStreamSegment()
    }
}
