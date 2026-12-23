// Adapted from Lithe (https://github.com/aliakpoyraz/lithe).
// Copyright (c) 2026 Ali Akpoyraz. MIT License — see THIRD_PARTY_NOTICES.md.

import Foundation
import Network

/// Which sites are opened with a cut-up first message, and how.
struct SiteRoutes: Equatable, Sendable {
    var domains: [String] = []
    var method = BypassMethod.records

    /// `discord.com` covers itself and everything under it.
    func method(for host: String) -> BypassMethod? {
        let host = host.lowercased()
        return domains.contains { host == $0 || host.hasSuffix("." + $0) } ? method : nil
    }
}

/// A small proxy on this Mac for the listed sites.
///
/// macOS asks its script which way to go for each address: listed sites come
/// here, everything else connects directly and never touches CbarDuo. The
/// script also says to connect directly when nothing answers here, so a crash
/// can't cut off the network.
final class SiteProxy: @unchecked Sendable {
    /// Called when the proxy stops by itself.
    var onFailure: (() -> Void)?

    private let queue = DispatchQueue(label: "com.cojonesnaut.cbarduo.site-proxy")
    private let lock = NSLock()
    private var routes = SiteRoutes()
    private var sessions: [ObjectIdentifier: SiteProxySession] = [:]
    private var listener: NWListener?
    private var starting: Task<Void, Error>?
    /// Goes up with every stop, so that a start it overtook doesn't go through.
    private var stops = 0
    private let lookup: SecureLookup
    /// In the script's address, so that no web page can guess it and read the list.
    private let secret = UUID().uuidString

    init(lookup: SecureLookup = .shared) {
        self.lookup = lookup
    }

    var port: UInt16? { lock.withLock { listener?.port?.rawValue } }

    /// Between asking for a port and having one.
    var isStarting: Bool { lock.withLock { starting != nil } }

    var scriptURL: URL? { port.flatMap { URL(string: "http://127.0.0.1:\($0)/\(secret).pac") } }

    func setRoutes(_ routes: SiteRoutes) {
        lock.withLock { self.routes = routes }
    }

    /// Returns once connections are really accepted. Only this Mac can connect,
    /// on whichever port is free. Asked twice at once, it still starts once.
    func start() async throws {
        let task = lock.withLock { () -> Task<Void, Error>? in
            guard listener == nil else { return nil }
            if let starting { return starting }
            let stops = stops
            let task = Task { try await self.listen(unlessStoppedSince: stops) }
            starting = task
            return task
        }
        try await task?.value
    }

    private func listen(unlessStoppedSince stopsBefore: Int) async throws {
        defer { lock.withLock { if stops == stopsBefore { starting = nil } } }
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            // All on `queue`, one at a time.
            var waiting: CheckedContinuation<Void, Error>? = continuation
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    waiting?.resume()
                    waiting = nil
                case .failed(let error):
                    listener.cancel()
                    if let first = waiting {
                        waiting = nil
                        first.resume(throwing: error)
                    } else {
                        self?.lock.withLock { self?.listener = nil }
                        self?.onFailure?()
                    }
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
        let isWanted = lock.withLock { () -> Bool in
            guard stops == stopsBefore else { return false }
            self.listener = listener
            return true
        }
        guard !isWanted else { return }
        listener.stateUpdateHandler = nil
        listener.cancel()
        throw CancellationError()
    }

    func stop() {
        let (listener, open) = lock.withLock {
            defer { self.listener = nil; sessions = [:]; starting = nil; stops += 1 }
            return (self.listener, Array(sessions.values))
        }
        listener?.stateUpdateHandler = nil
        listener?.cancel()
        open.forEach { $0.close() }
    }

    /// The automatic proxy script macOS reads.
    static func script(domains: [String], port: UInt16) -> String {
        let list = domains.map { "\"\($0)\"" }.joined(separator: ", ")
        return """
        function FindProxyForURL(url, host) {
          var sites = [\(list)];
          host = host.toLowerCase();
          for (var i = 0; i < sites.length; i++) {
            if (host === sites[i] || host.slice(-(sites[i].length + 1)) === "." + sites[i]) {
              return "PROXY 127.0.0.1:\(port); DIRECT";
            }
          }
          return "DIRECT";
        }
        """
    }

    private func accept(_ connection: NWConnection) {
        let session = SiteProxySession(
            client: connection,
            method: { [weak self] host in self?.lock.withLock { self?.routes.method(for: host) } },
            script: { [weak self] path in
                guard let self, path == "/\(secret).pac", let port else { return nil }
                return Self.script(domains: lock.withLock { self.routes.domains }, port: port)
            },
            lookup: lookup
        )
        let id = ObjectIdentifier(session)
        lock.withLock { sessions[id] = session }
        session.onClose = { [weak self] in self?.lock.withLock { self?.sessions[id] = nil } }
        session.start()
    }
}

/// One connection through the proxy, from its request to the last byte.
final class SiteProxySession: @unchecked Sendable {
    var onClose: (() -> Void)?

    private let client: NWConnection
    private let method: (String) -> BypassMethod?
    private let script: (String) -> String?
    private let lookup: SecureLookup
    /// Everything about this connection happens here, one step at a time.
    private let queue = DispatchQueue(label: "com.cojonesnaut.cbarduo.site-proxy.connection")
    private var server: NWConnection?
    private var finishedDirections = 0
    private var isClosed = false

    init(
        client: NWConnection,
        method: @escaping (String) -> BypassMethod?,
        script: @escaping (String) -> String?,
        lookup: SecureLookup
    ) {
        self.client = client
        self.method = method
        self.script = script
        self.lookup = lookup
    }

    func start() {
        client.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.finish() }
        }
        client.start(queue: queue)
        readRequest(Data())
    }

    func close() {
        queue.async { self.finish() }
    }

    private func finish() {
        guard !isClosed else { return }
        isClosed = true
        client.cancel()
        server?.cancel()
        onClose?()
        onClose = nil
    }

    // MARK: Request

    private func readRequest(_ sofar: Data) {
        client.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
            guard let self, !isClosed else { return }
            guard let data, error == nil else { return finish() }
            let buffer = sofar + data
            // macOS asks for the script with encryption first, and only asks
            // again without it once that fails. Waiting here for a request
            // would hold up every app's first connection for three seconds.
            if buffer.first == 0x16 { return finish() }
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                handle(head: String(decoding: buffer[..<end.lowerBound], as: UTF8.self), rest: Data(buffer[end.upperBound...]))
            } else if isComplete || buffer.count > 64 * 1024 {
                finish()
            } else {
                readRequest(buffer)
            }
        }
    }

    private func handle(head: String, rest: Data) {
        let lines = head.components(separatedBy: "\r\n")
        let request = lines[0].split(separator: " ", maxSplits: 2).map(String.init)
        guard request.count == 3 else { return finish() }

        if request[0] == "CONNECT" {
            guard let url = URLComponents(string: "//" + request[1]), let host = url.host, let port = UInt16(exactly: url.port ?? 443) else { return finish() }
            connect(to: host, port: port) { [self] in
                client.send(content: Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8), completion: .contentProcessed { [self] error in
                    guard error == nil else { return finish() }
                    relay(from: server!, to: client)
                    readHello(rest, for: host)
                })
            }
        } else if request[1].hasPrefix("/") {
            reply(with: script(String(request[1].prefix { $0 != "?" })))
        } else {
            // Without encryption the whole address is in the request; the site
            // itself expects only the path.
            guard let url = URLComponents(string: request[1]), let host = url.host, let port = UInt16(exactly: url.port ?? 80) else { return finish() }
            var path = url.percentEncodedPath.isEmpty ? "/" : url.percentEncodedPath
            if let query = url.percentEncodedQuery { path += "?" + query }
            // One request per connection: the next could be for another site.
            let headers = lines.dropFirst().filter { line in
                !["proxy-connection:", "connection:"].contains { line.lowercased().hasPrefix($0) }
            }
            let rebuilt = (["\(request[0]) \(path) \(request[2])"] + headers + ["Connection: close", "", ""]).joined(separator: "\r\n")
            connect(to: host, port: port) { [self] in
                relay(from: server!, to: client)
                send(Data(rebuilt.utf8) + rest, for: host)
            }
        }
    }

    private func reply(with script: String?) {
        let body = Data((script ?? "").utf8)
        let head = """
        HTTP/1.1 \(script == nil ? "404 Not Found" : "200 OK")\r
        Content-Type: application/x-ns-proxy-autoconfig\r
        Content-Length: \(body.count)\r
        Cache-Control: no-store\r
        Connection: close\r
        \r

        """
        client.send(content: Data(head.utf8) + body, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
            self?.finish()
        })
    }

    // MARK: Site

    private func connect(to host: String, port: UInt16, then ready: @escaping () -> Void) {
        let isListed = method(host) != nil
        Task {
            // Never by name: macOS could send that straight back here.
            let addresses = isListed ? Array(await lookup.addresses(of: host).prefix(3)) : [host]
            queue.async {
                self.open(addresses, port: port, then: ready) { [lookup = self.lookup] in
                    // They may be out of date; the next try asks again.
                    if isListed { Task { await lookup.forget(host) } }
                }
            }
        }
    }

    /// Tries one address after the other.
    private func open(
        _ addresses: [String],
        port: UInt16,
        then ready: @escaping () -> Void,
        orElse none: @escaping () -> Void
    ) {
        guard !isClosed, let address = addresses.first, let nwPort = NWEndpoint.Port(rawValue: port) else { return finish() }
        let others = Array(addresses.dropFirst())
        let tcp = NWProtocolTCP.Options()
        // Pieces must leave as packets of their own.
        tcp.noDelay = true
        tcp.connectionTimeout = 10
        let parameters = NWParameters(tls: nil, tcp: tcp)
        // The system's proxy for this site is this one.
        parameters.preferNoProxies = true
        let server = NWConnection(host: NWEndpoint.Host(address), port: nwPort, using: parameters)
        self.server = server
        var isReady = false
        let giveUp = { [weak self, weak server] in
            guard let self, let server, self.server === server else { return }
            if isReady { return finish() }
            if others.isEmpty {
                none()
                return finish()
            }
            server.stateUpdateHandler = nil
            server.cancel()
            open(others, port: port, then: ready, orElse: none)
        }
        server.stateUpdateHandler = { state in
            switch state {
            case .ready:
                isReady = true
                ready()
            case .failed, .waiting:
                giveUp()
            default:
                break
            }
        }
        server.start(queue: queue)
        queue.asyncAfter(deadline: .now() + (others.isEmpty ? 12 : 4)) {
            if !isReady { giveUp() }
        }
    }

    /// Waits for the whole first message, which can arrive in parts.
    private func readHello(_ sofar: Data, for host: String) {
        let bytes = [UInt8](sofar)
        if bytes.count >= 5, bytes.count >= ClientHello.recordLength(bytes) ?? 0 {
            return send(sofar, for: host)
        }
        client.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self, !isClosed else { return }
            guard error == nil else { return finish() }
            let buffer = sofar + (data ?? Data())
            if isComplete {
                buffer.isEmpty ? endRelay(to: server!) : send(buffer, for: host)
            } else {
                readHello(buffer, for: host)
            }
        }
    }

    private func send(_ first: Data, for host: String) {
        sendInTurn(method(host)?.pieces(of: first) ?? [first])
    }

    /// Each piece waits for the one before it, so none are joined together.
    private func sendInTurn(_ pieces: [Data]) {
        guard let server, let piece = pieces.first else { return relay(from: client, to: server!) }
        server.send(content: piece, completion: .contentProcessed { [weak self] error in
            guard let self, !isClosed else { return }
            error == nil ? sendInTurn(Array(pieces.dropFirst())) : finish()
        })
    }

    // MARK: Relay

    /// Reads more only once the last part is on its way, so a slow side slows
    /// the other down instead of filling memory.
    private func relay(from source: NWConnection, to sink: NWConnection) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self, !isClosed else { return }
            if let data, !data.isEmpty {
                sink.send(content: data, completion: .contentProcessed { [weak self] error in
                    guard let self, !isClosed else { return }
                    if error != nil { finish() } else if isComplete { endRelay(to: sink) } else { relay(from: source, to: sink) }
                })
            } else if isComplete {
                endRelay(to: sink)
            } else if error != nil {
                finish()
            } else {
                relay(from: source, to: sink)
            }
        }
    }

    /// One side has nothing more to say. The other may still be answering, so
    /// the connection only closes when both are done and everything is sent.
    private func endRelay(to sink: NWConnection) {
        sink.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
            guard let self else { return }
            finishedDirections += 1
            if finishedDirections == 2 { finish() }
        })
    }
}
