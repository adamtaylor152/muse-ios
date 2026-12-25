import Foundation
import Network

/// A small web server inside the app that the system player reads from.
///
/// The system player opens addresses, and cannot be told to send a token, to renew it, or to trust the one certificate
/// learned at pairing. This does those things: the player asks here, on this device only, and each request goes on to
/// the Muse server through `MuseConnection`. It also serves the playlists the app writes itself, which put subtitles and
/// scrub previews where the system player looks for them.
public actor StreamGateway {
    /// Something the app makes itself, written when the player asks for it.
    public struct Document: Sendable {
        let type: String
        let make: @Sendable () async throws -> Data
        public init(type: String, make: @escaping @Sendable () async throws -> Data) {
            self.type = type
            self.make = make
        }
    }

    private let connection: MuseConnection
    /// Other apps on the device can reach the port. Without this in the address they get nothing.
    private let key = (0..<4).map { _ in String(UInt32.random(in: .min ... .max), radix: 16) }.joined()
    private var documents: [String: Document] = [:]
    private var listener: NWListener?
    private var port: NWEndpoint.Port?

    /// The last thing the server refused, by its `code`: why the player stopped, when it only knows that it did.
    public private(set) var refusal: String?

    public init(connection: MuseConnection) { self.connection = connection }

    /// Forgets the last refusal, once something has been done about it.
    public func clearRefusal() { refusal = nil }

    /// Replaces everything served before with what this title needs.
    public func serve(_ documents: [String: Document]) async throws {
        self.documents = documents
        refusal = nil
        if listener == nil { try await listen() }
    }

    /// Where the player finds a document.
    public func url(of document: String) throws -> URL { try address(document) }
    /// Where the player finds something on the Muse server.
    public func url(onServer path: String) throws -> URL { try address("s" + path) }

    public func close() {
        listener?.cancel()
        listener = nil
        port = nil
        documents = [:]
    }

    private func address(_ rest: String) throws -> URL {
        guard let port, let url = URL(string: "http://127.0.0.1:\(port.rawValue)/\(key)/\(rest)") else { throw Muse360APIError.invalidURL(rest) }
        return url
    }

    private func listen() async throws {
        let options = NWParameters.tcp
        options.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: options)
        listener.newConnectionHandler = { [weak self] peer in
            peer.start(queue: .global(qos: .userInitiated))
            Task { await self?.converse(with: peer) }
        }
        try await withCheckedThrowingContinuation { (ready: CheckedContinuation<Void, Error>) in
            let once = Once(ready)
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready: once.resume(.success(()))
                case .failed(let error):
                    once.resume(.failure(error))
                    // The system takes the port back while an app sleeps. The next title listens afresh.
                    Task { await self?.lost(listener) }
                default: break
                }
            }
            listener.start(queue: .global(qos: .userInitiated))
        }
        self.listener = listener
        port = listener.port
    }

    private func lost(_ gone: NWListener) {
        guard listener === gone else { return }
        listener = nil
        port = nil
    }

    // MARK: - Answering

    private func converse(with peer: NWConnection) async {
        defer { peer.cancel() }
        var waiting = Data()
        while let request = try? await GatewayRequest.read(from: peer, after: &waiting) {
            guard (try? await answer(request, to: peer)) == true else { return }
        }
    }

    /// Answers one request. True when the connection can take another.
    private func answer(_ request: GatewayRequest, to peer: NWConnection) async throws -> Bool {
        let prefix = "/\(key)/"
        guard request.method == "GET" || request.method == "HEAD", request.target.hasPrefix(prefix) else {
            return try await peer.reply(404, body: Data(), to: request)
        }
        let rest = String(request.target.dropFirst(prefix.count))
        if rest.hasPrefix("s/api/") { return try await passOn(request, to: String(rest.dropFirst()), peer: peer) }
        guard let document = documents[rest] else { return try await peer.reply(404, body: Data(), to: request) }
        do {
            return try await peer.reply(200, type: document.type, body: await document.make(), to: request)
        } catch {
            return try await peer.reply(404, body: Data(), to: request)
        }
    }

    private func passOn(_ request: GatewayRequest, to path: String, peer: NWConnection) async throws -> Bool {
        let response: HTTPURLResponse, body: IncomingBody
        do {
            (response, body) = try await connection.open(path, method: request.method, range: request.headers["range"])
        } catch {
            refusal = "unreachable"
            return try await peer.reply(502, body: Data(), to: request)
        }
        defer { body.cancel() }
        if response.statusCode >= 400 {
            struct Refusal: Decodable { let code: String? }
            var said = Data()
            while said.count < 65_536, let part = try? await body.next() { said.append(part) }
            refusal = (try? JSONDecoder().decode(Refusal.self, from: said))?.code ?? "http-\(response.statusCode)"
            return try await peer.reply(response.statusCode, body: Data(), to: request, retryAfter: response.value(forHTTPHeaderField: "Retry-After"))
        }
        var headers = ["Content-Type", "Content-Range", "Accept-Ranges"].compactMap { name in response.value(forHTTPHeaderField: name).map { "\(name): \($0)" } }
        // Without a length the end of the connection is the end of the answer.
        let length = response.value(forHTTPHeaderField: "Content-Length")
        headers.append(length.map { "Content-Length: \($0)" } ?? "Connection: close")
        try await peer.write(GatewayRequest.head(response.statusCode, headers))
        if request.method == "GET" { while let part = try await body.next() { try await peer.write(part) } }
        return length != nil && request.keepsOpen
    }
}

/// The head of one request.
struct GatewayRequest: Sendable, Equatable {
    let method: String
    let target: String
    /// By lower-case name.
    let headers: [String: String]
    var keepsOpen: Bool { headers["connection"]?.lowercased() != "close" }

    init?(head: String) {
        var lines = head.components(separatedBy: "\r\n")
        let first = lines.removeFirst().split(separator: " ")
        guard first.count == 3, first[1].hasPrefix("/") else { return nil }
        method = String(first[0])
        target = String(first[1])
        headers = lines.reduce(into: [:]) { all, line in
            guard let colon = line.firstIndex(of: ":") else { return }
            all[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
    }

    static func read(from peer: NWConnection, after waiting: inout Data) async throws -> GatewayRequest? {
        let end = Data("\r\n\r\n".utf8)
        while true {
            if let found = waiting.range(of: end) {
                let head = String(decoding: waiting[waiting.startIndex..<found.lowerBound], as: UTF8.self)
                waiting = Data(waiting[found.upperBound...])
                return GatewayRequest(head: head)
            }
            guard waiting.count < 32_768, let more = try await peer.read() else { return nil }
            waiting.append(more)
        }
    }

    static func head(_ status: Int, _ headers: [String]) -> Data {
        Data((["HTTP/1.1 \(status) \(HTTPURLResponse.localizedString(forStatusCode: status))"] + headers + ["", ""]).joined(separator: "\r\n").utf8)
    }
}

private extension NWConnection {
    func read() async throws -> Data? {
        try await withCheckedThrowingContinuation { done in
            receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, error in
                if let error { done.resume(throwing: error) } else { done.resume(returning: data?.isEmpty == false ? data : nil) }
            }
        }
    }

    /// Returns when the bytes are handed over, so a slow player slows the server down instead of filling memory.
    func write(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            send(content: data, completion: .contentProcessed { error in
                if let error { done.resume(throwing: error) } else { done.resume() }
            })
        }
    }

    func reply(_ status: Int, type: String = "text/plain", body: Data, to request: GatewayRequest, retryAfter: String? = nil) async throws -> Bool {
        var status = status, part = body
        var headers = ["Content-Type: \(type)", "Accept-Ranges: bytes", "Cache-Control: no-store"]
        if let retryAfter { headers.append("Retry-After: \(retryAfter)") }
        if status == 200, let asked = request.headers["range"], let range = ByteRange.parse(asked, size: body.count) {
            status = 206
            part = body.subdata(in: range)
            headers.append("Content-Range: bytes \(range.lowerBound)-\(range.upperBound - 1)/\(body.count)")
        }
        headers.append("Content-Length: \(part.count)")
        try await write(GatewayRequest.head(status, headers) + (request.method == "HEAD" ? Data() : part))
        return request.keepsOpen
    }
}

enum ByteRange {
    /// `bytes=a-b`, `bytes=a-` or `bytes=-n` within `size`. Nil for anything else, which is answered in full.
    static func parse(_ header: String, size: Int) -> Range<Int>? {
        guard header.hasPrefix("bytes="), size > 0 else { return nil }
        let ends = header.dropFirst(6).split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard ends.count == 2 else { return nil }
        if ends[0].isEmpty { return Int(ends[1]).flatMap { $0 > 0 ? max(0, size - $0)..<size : nil } }
        guard let from = Int(ends[0]), from >= 0, from < size else { return nil }
        guard !ends[1].isEmpty else { return from..<size }
        guard let to = Int(ends[1]), to >= from else { return nil }
        return from..<min(size, to + 1)
    }
}

/// A continuation that may be answered from more than one place, and is answered once.
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: CheckedContinuation<Void, Error>?
    init(_ waiting: CheckedContinuation<Void, Error>) { self.waiting = waiting }
    func resume(_ result: Result<Void, Error>) {
        lock.lock()
        let waiting = self.waiting
        self.waiting = nil
        lock.unlock()
        waiting?.resume(with: result)
    }
}

/// The body of an answer as it arrives. Holds the server back when nobody is taking it.
public final class IncomingBody: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private static let enough = 4 << 20

    private let lock = NSLock()
    private var parts: [Data] = []
    private var held = 0
    private var asleep = false
    private var outcome: Result<Void, Error>?
    private var head: CheckedContinuation<HTTPURLResponse, Error>?
    private var reader: CheckedContinuation<Data?, Error>?
    private var task: URLSessionDataTask?

    func start(_ request: URLRequest, on session: URLSession) async throws -> HTTPURLResponse {
        let task = session.dataTask(with: request)
        task.delegate = self
        self.task = task
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { waiting in
                lock.withLock { head = waiting }
                task.resume()
            }
        } onCancel: { task.cancel() }
    }

    /// The next part, or nil at the end. One reader at a time.
    public func next() async throws -> Data? {
        try await withCheckedThrowingContinuation { waiting in
            lock.lock()
            if !parts.isEmpty {
                let part = parts.removeFirst()
                held -= part.count
                let wake = asleep && held < Self.enough / 2
                if wake { asleep = false }
                lock.unlock()
                if wake { task?.resume() }
                waiting.resume(returning: part)
            } else if let outcome {
                lock.unlock()
                waiting.resume(with: outcome.map { nil })
            } else {
                reader = waiting
                lock.unlock()
            }
        }
    }

    public func cancel() { task?.cancel() }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let waiting = lock.withLock { defer { head = nil }; return head }
        guard let response = response as? HTTPURLResponse else {
            waiting?.resume(throwing: URLError(.badServerResponse))
            return completionHandler(.cancel)
        }
        waiting?.resume(returning: response)
        completionHandler(.allow)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        if let reader {
            self.reader = nil
            lock.unlock()
            return reader.resume(returning: data)
        }
        parts.append(data)
        held += data.count
        let full = !asleep && held > Self.enough
        if full { asleep = true }
        lock.unlock()
        if full { dataTask.suspend() }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let result: Result<Void, Error> = error.map { .failure($0) } ?? .success(())
        let (head, reader) = lock.withLock {
            defer { self.head = nil; self.reader = nil }
            outcome = result
            return (self.head, self.reader)
        }
        head?.resume(throwing: error ?? URLError(.badServerResponse))
        reader?.resume(with: result.map { nil })
    }
}

// MARK: - What the player is given

extension StreamGateway {
    /// Makes a plan playable and answers with the address to give the system player.
    public func open(_ plan: PlaybackPlan, client: PlaybackClient, subtitles: [SubtitleFile], previews: ScrubPreviews?) async throws -> URL {
        guard let stream = plan.stream else { throw URLError(.badURL) }
        guard stream.isConverted else {
            // The address that takes the token, so nothing runs out in the middle of a long film.
            try await serve([:])
            return try url(onServer: stream.url)
        }
        let start = stream.url.replacingOccurrences(of: "index.m3u8", with: "init.mp4")
        let range = (try? await client.connection.data(start)).flatMap(StreamPlaylists.videoRange)
        let tracks = StreamPlaylists.subtitles(subtitles, chosen: plan.chosenSubtitle(among: subtitles))
        let main = StreamPlaylists.main(media: "s" + stream.url, subtitles: tracks, kbps: stream.videoKbps ?? plan.decision?.bitrateKbps, range: range, previews: previews)
        let playlist = "application/vnd.apple.mpegurl"
        var made = ["main.m3u8": Document(type: playlist) { Data(main.utf8) }]
        for (n, track) in tracks.enumerated() {
            let list = StreamPlaylists.subtitle("\(n).vtt", durationMs: plan.durationMs ?? 0)
            made["subtitles/\(n).m3u8"] = Document(type: playlist) { Data(list.utf8) }
            made["subtitles/\(n).vtt"] = Document(type: "text/vtt") { try await client.connection.data(track.path) }
        }
        #if canImport(AVFoundation)
        if let previews, previews.ready, let count = previews.count, let interval = previews.intervalSec {
            let film = ScrubPreviewFilm(previews: previews) { try await client.connection.data($0) }
            made["previews.m3u8"] = Document(type: playlist) { Data(StreamPlaylists.previews(count: count, intervalSec: interval).utf8) }
            made["previews/init.mp4"] = Document(type: "video/mp4") { try await film.start() }
            for n in 0..<count { made["previews/\(n).m4s"] = Document(type: "video/mp4") { try await film.frame(n) } }
        }
        #endif
        try await serve(made)
        return try url(of: "main.m3u8")
    }
}
