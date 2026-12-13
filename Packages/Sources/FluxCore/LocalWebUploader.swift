import Darwin
import Foundation
import Network

/// ما يرسله المستخدم من متصفح آيفونه إلى صفحة الإعداد المحلية في Apple TV.
public enum UploaderSubmission: Sendable {
    case m3uURL(name: String, url: URL)
    case m3uFile(name: String, text: String)
    case xtream(name: String, credentials: XtreamCredentials)
}

/// خادم HTTP خفيف على الشبكة المحلية (NWListener) لاستقبال قوائم التشغيل
/// دون الكتابة بريموت Siri. يعمل فقط أثناء فتح شاشة الإعداد.
public final class LocalWebUploader {
    public let port: UInt16
    public var onSubmission: ((UploaderSubmission) -> Void)?
    public var onStateChange: ((Bool) -> Void)?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.fluxtv.uploader")

    public init(port: UInt16 = 8080) {
        self.port = port
    }

    /// رابط الصفحة على الشبكة المحلية، مثل http://192.168.1.20:8080
    public var localURL: URL? {
        guard let ip = Self.localIPAddress() else { return nil }
        return URL(string: "http://\(ip):\(port)")
    }

    public func start() {
        guard listener == nil, let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: parameters, on: nwPort) else { return }
        self.listener = listener
        listener.stateUpdateHandler = { [weak self] state in
            let ready = state == .ready
            DispatchQueue.main.async { self?.onStateChange?(ready) }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.start(queue: queue)
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }

    // MARK: معالجة الاتصالات

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection: connection, accumulated: Data())
    }

    private func receive(connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = accumulated
            if let data { buffer.append(data) }
            if error != nil || (isComplete && buffer.isEmpty) {
                connection.cancel()
                return
            }
            if let request = HTTPRequest(data: buffer) {
                if request.isComplete {
                    self.respond(to: request, on: connection)
                } else {
                    self.receive(connection: connection, accumulated: buffer)
                }
            } else if buffer.count > 10_000_000 {
                connection.cancel() // حماية من طلبات ضخمة
            } else {
                self.receive(connection: connection, accumulated: buffer)
            }
        }
    }

    private func respond(to request: HTTPRequest, on connection: NWConnection) {
        var status = "200 OK"
        var body = Self.pageHTML(message: nil)

        if request.method == "POST" {
            if let submission = parseSubmission(request) {
                body = Self.pageHTML(message: "تم الاستلام بنجاح، تحقق من شاشة Apple TV.")
                DispatchQueue.main.async { [weak self] in self?.onSubmission?(submission) }
            } else {
                status = "400 Bad Request"
                body = Self.pageHTML(message: "تعذر فهم البيانات المرسلة، حاول مرة أخرى.")
            }
        }

        let response = """
        HTTP/1.1 \(status)\r
        Content-Type: text/html; charset=utf-8\r
        Content-Length: \(body.utf8.count)\r
        Connection: close\r
        \r
        \(body)
        """
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func parseSubmission(_ request: HTTPRequest) -> UploaderSubmission? {
        let contentType = request.headers["content-type"] ?? ""
        if contentType.contains("multipart/form-data") {
            return parseMultipart(request, contentType: contentType)
        }
        let fields = Self.formFields(from: request.body)
        let name = fields["name"]?.trimmingCharacters(in: .whitespaces)
        let displayName = (name?.isEmpty == false) ? name! : "قائمتي"

        switch request.path {
        case "/m3u":
            guard let raw = fields["url"], let url = URL(string: raw.trimmingCharacters(in: .whitespaces)) else { return nil }
            return .m3uURL(name: displayName, url: url)
        case "/xtream":
            guard let server = fields["server"], let serverURL = URL(string: server.trimmingCharacters(in: .whitespaces)),
                  let username = fields["username"], !username.isEmpty,
                  let password = fields["password"], !password.isEmpty else { return nil }
            return .xtream(name: displayName, credentials: XtreamCredentials(
                serverURL: serverURL, username: username, password: password))
        default:
            return nil
        }
    }

    private func parseMultipart(_ request: HTTPRequest, contentType: String) -> UploaderSubmission? {
        guard let boundary = contentType.components(separatedBy: "boundary=").last else { return nil }
        let delimiter = "--\(boundary)"
        guard let bodyText = String(data: request.body, encoding: .utf8)
                ?? String(data: request.body, encoding: .isoLatin1) else { return nil }
        var name = "قائمتي"
        var fileText: String?
        for part in bodyText.components(separatedBy: delimiter) {
            guard let headerEnd = part.range(of: "\r\n\r\n") else { continue }
            let headers = String(part[..<headerEnd.lowerBound])
            var content = String(part[headerEnd.upperBound...])
            if content.hasSuffix("\r\n") { content = String(content.dropLast(2)) }
            if headers.contains("name=\"name\"") {
                let value = content.trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { name = value }
            } else if headers.contains("filename=") {
                fileText = content
            }
        }
        guard let fileText, fileText.contains("#EXTM3U") || fileText.contains("#EXTINF") else { return nil }
        return .m3uFile(name: name, text: fileText)
    }

    static func formFields(from body: Data) -> [String: String] {
        guard let text = String(data: body, encoding: .utf8) else { return [:] }
        var fields: [String: String] = [:]
        for pair in text.components(separatedBy: "&") {
            let parts = pair.components(separatedBy: "=")
            guard parts.count >= 2 else { continue }
            let key = parts[0].removingPercentEncoding ?? parts[0]
            let value = parts.dropFirst().joined(separator: "=")
                .replacingOccurrences(of: "+", with: " ")
                .removingPercentEncoding ?? ""
            fields[key] = value
        }
        return fields
    }

    // MARK: عنوان IP المحلي

    public static func localIPAddress() -> String? {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return nil }
        defer { freeifaddrs(interfaces) }
        var candidates: [(name: String, ip: String)] = []
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            let interface = current.pointee
            if let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(address, socklen_t(address.pointee.sa_len),
                               &hostname, socklen_t(hostname.count),
                               nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: hostname)
                    let name = String(cString: interface.ifa_name)
                    if ip != "127.0.0.1" { candidates.append((name, ip)) }
                }
            }
            pointer = interface.ifa_next
        }
        return candidates.first(where: { $0.name == "en0" })?.ip ?? candidates.first?.ip
    }

    // MARK: صفحة الإعداد

    static func pageHTML(message: String?) -> String {
        let notice = message.map { "<p class=\"ok\">\($0)</p>" } ?? ""
        return """
        <!DOCTYPE html>
        <html lang="ar" dir="rtl">
        <head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <title>FluxTV</title>
        <style>
        body{font-family:-apple-system,sans-serif;background:#0a0f1a;color:#fff;margin:0;padding:24px}
        h1{font-size:32px} section{background:#141c2e;border-radius:16px;padding:20px;margin:16px 0}
        input{width:100%;box-sizing:border-box;padding:14px;margin:8px 0;border-radius:10px;border:1px solid #2a3a5c;background:#0a0f1a;color:#fff;font-size:16px}
        button{width:100%;padding:14px;border:0;border-radius:10px;background:#06b6d4;color:#fff;font-size:17px;font-weight:600}
        .ok{background:#14532d;padding:14px;border-radius:10px}
        </style></head>
        <body>
        <h1>FluxTV</h1>
        \(notice)
        <section><h2>قائمة M3U برابط</h2>
        <form method="post" action="/m3u">
        <input name="name" placeholder="اسم القائمة">
        <input name="url" type="url" required placeholder="http://example.com/playlist.m3u">
        <button type="submit">إرسال إلى Apple TV</button></form></section>
        <section><h2>رفع ملف M3U</h2>
        <form method="post" action="/upload" enctype="multipart/form-data">
        <input name="name" placeholder="اسم القائمة">
        <input name="file" type="file" accept=".m3u,.m3u8" required>
        <button type="submit">رفع الملف</button></form></section>
        <section><h2>حساب Xtream Codes</h2>
        <form method="post" action="/xtream">
        <input name="name" placeholder="اسم الحساب">
        <input name="server" type="url" required placeholder="http://server.example.com:8080">
        <input name="username" required placeholder="اسم المستخدم">
        <input name="password" type="password" required placeholder="كلمة المرور">
        <button type="submit">إرسال إلى Apple TV</button></form></section>
        </body></html>
        """
    }
}

/// طلب HTTP بسيط: يكفي لصفحة الإعداد المحلية.
struct HTTPRequest {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data
    let isComplete: Bool

    init?(data: Data) {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let headerData = data[..<headerEnd.lowerBound]
        guard let headerText = String(data: headerData, encoding: .utf8) else { return nil }
        let lines = headerText.components(separatedBy: "\r\n")
        guard let first = lines.first else { return nil }
        let parts = first.components(separatedBy: " ")
        guard parts.count >= 2 else { return nil }
        method = parts[0]
        path = parts[1]
        var parsedHeaders: [String: String] = [:]
        for line in lines.dropFirst() {
            let pair = line.components(separatedBy: ": ")
            if pair.count >= 2 {
                parsedHeaders[pair[0].lowercased()] = pair.dropFirst().joined(separator: ": ")
            }
        }
        headers = parsedHeaders
        body = data[headerEnd.upperBound...]
        let contentLength = Int(parsedHeaders["content-length"] ?? "0") ?? 0
        isComplete = body.count >= contentLength
    }
}
