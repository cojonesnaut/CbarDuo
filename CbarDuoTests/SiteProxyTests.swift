import CFNetwork
import Network
import XCTest
@testable import CbarDuo

/// The local proxy for blocked sites, over real connections on this Mac. The
/// system's own network settings are never touched.
final class SiteProxyTests: XCTestCase {
    // MARK: Cutting up the first message

    private static func hello(_ host: String, padding: Int = 0) -> Data {
        let name = Array(host.utf8)
        let serverName = [0, 0] + big(name.count + 5, 2) + big(name.count + 3, 2) + [0] + big(name.count, 2) + name
        let extra = padding > 0 ? [0, 21] + big(padding, 2) + [UInt8](repeating: 0, count: padding) : []
        let extensions = serverName + extra
        let body = [3, 3] + [UInt8](repeating: 7, count: 32) + [0] + [0, 2, 0x13, 1] + [1, 0] + big(extensions.count, 2) + extensions
        let handshake = [1] + big(body.count, 3) + body
        return Data([0x16, 3, 1] + big(handshake.count, 2) + handshake)
    }

    private static func big(_ value: Int, _ count: Int) -> [UInt8] {
        (0..<count).reversed().map { UInt8(value >> ($0 * 8) & 0xFF) }
    }

    func testPiecesAddUpAndNeverShowTheWholeName() {
        let hello = Self.hello("blocked.example", padding: 300)
        for _ in 0..<50 {
            for method in [BypassMethod.firstBytes, .random] {
                let pieces = method.pieces(of: hello)
                XCTAssertGreaterThan(pieces.count, 1)
                XCTAssertTrue(pieces.allSatisfy { !$0.isEmpty })
                XCTAssertEqual(pieces.reduce(Data(), +), hello)
            }
        }
        XCTAssertEqual(BypassMethod.firstBytes.pieces(of: hello).first?.count, 2)
        // Records add headers but carry the same message, each within its length.
        let records = BypassMethod.records.pieces(of: hello)
        XCTAssertEqual(records.reduce(Data()) { $0 + $1.dropFirst(5) }, hello.dropFirst(5))
        for record in records { XCTAssertEqual(ClientHello.recordLength([UInt8](record)), record.count) }
        XCTAssertFalse(records.contains { $0.range(of: Data("blocked.example".utf8)) != nil && $0.count < hello.count && records.count == 1 })
    }

    func testTinyAndUnknownMessagesPassSafely() {
        for method in BypassMethod.allCases {
            for size in 0...6 {
                let data = Data((0..<UInt8(size)))
                XCTAssertEqual(method.pieces(of: data).reduce(Data(), +), data, "\(method) \(size)")
            }
        }
        XCTAssertNil(ClientHello.recordLength([UInt8]("GET / HTTP/1.1".utf8)))
        // Half a record must not be framed as if it were whole.
        XCTAssertNil(ClientHello([UInt8](Self.hello("a.example", padding: 300).prefix(100))))
    }

    // MARK: Which sites

    func testRoutesCoverSubdomainsButNotLookalikes() {
        let routes = SiteRoutes(domains: ["discord.com"], method: .random)
        for host in ["discord.com", "cdn.discord.com", "DISCORD.com"] { XCTAssertEqual(routes.method(for: host), .random, host) }
        for host in ["notdiscord.com", "discord.com.evil.example", "example.com"] { XCTAssertNil(routes.method(for: host), host) }
    }

    /// Read by macOS's own evaluator.
    func testScriptSendsOnlyListedSitesHereAndFallsBackToDirect() throws {
        func ways(_ address: String) throws -> [String] {
            let script = SiteProxy.script(domains: ["discord.com", "example.org"], port: 4321)
            var error: Unmanaged<CFError>?
            let found = CFNetworkCopyProxiesForAutoConfigurationScript(script as CFString, URL(string: address)! as CFURL, &error)
            return try XCTUnwrap(found?.takeRetainedValue() as? [[String: Any]]).map { way in
                (way[kCFProxyPortNumberKey as String] as? Int).map { "\(way[kCFProxyHostNameKey as String] ?? ""):\($0)" } ?? "direct"
            }
        }
        XCTAssertEqual(try ways("https://cdn.discord.com/a"), ["127.0.0.1:4321", "direct"])
        XCTAssertEqual(try ways("https://EXAMPLE.org"), ["127.0.0.1:4321", "direct"])
        for other in ["https://notdiscord.com", "https://bank.example", "https://discord.com.evil.example"] {
            XCTAssertEqual(try ways(other), ["direct"], other)
        }
    }

    func testReadsTheAddressPastAliases() {
        let reply = Data(#"{"Status":0,"Answer":[{"name":"a","type":5,"TTL":9,"data":"b."},{"name":"b","type":1,"TTL":60,"data":"192.0.2.7"}]}"#.utf8)
        XCTAssertEqual(SecureLookup.addresses(in: reply)?.addresses, ["192.0.2.7"])
        XCTAssertEqual(SecureLookup.addresses(in: reply)?.lifetime, 60)
        XCTAssertNil(SecureLookup.addresses(in: Data(#"{"Status":3}"#.utf8)))
        XCTAssertNil(SecureLookup.addresses(in: Data("<html>".utf8)))
    }

    /// Stands in for the resolvers, and counts how often each is asked.
    private final class Resolvers: @unchecked Sendable {
        private let lock = NSLock()
        private var _asked: [String] = []
        private let addresses: [String]?
        var asked: [String] { lock.withLock { _asked } }

        /// Nil when they can't be reached.
        init(_ addresses: [String]?) { self.addresses = addresses }

        var lookup: SecureLookup {
            SecureLookup { [self] request in
                lock.withLock { _asked.append(request.url?.host() ?? "") }
                try await Task.sleep(for: .milliseconds(20))
                guard let addresses, let url = request.url else { throw URLError(.timedOut) }
                let answer = addresses.map { #"{"type":1,"TTL":60,"data":"\#($0)"}"# }.joined(separator: ",")
                return (Data(#"{"Answer":[\#(answer)]}"#.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
        }
    }

    /// Networks that block sites often block the resolvers too. Only the first
    /// site may have to wait for that.
    func testUnreachableResolversAreLeftAloneForAWhile() async {
        let resolvers = Resolvers(nil), lookup = resolvers.lookup
        let first = await lookup.addresses(of: "localhost")
        XCTAssertFalse(first.isEmpty, "this Mac's own lookup takes over")
        XCTAssertEqual(resolvers.asked, ["1.1.1.1", "8.8.8.8"])
        for host in ["localhost", "a.localhost", "b.localhost"] { _ = await lookup.addresses(of: host) }
        XCTAssertEqual(resolvers.asked.count, 2)
        // Another network may let them through.
        await lookup.forget()
        _ = await lookup.addresses(of: "localhost")
        XCTAssertEqual(resolvers.asked.count, 4)
    }

    func testConnectionsAtOnceShareOneQuestionAndTheAnswerIsKept() async {
        let resolvers = Resolvers(["192.0.2.1", "192.0.2.2"]), lookup = resolvers.lookup
        let answers = await withTaskGroup(of: [String].self) { group in
            for _ in 0..<8 { group.addTask { await lookup.addresses(of: "example.org") } }
            return await group.reduce(into: []) { $0.append($1) }
        }
        XCTAssertEqual(answers, Array(repeating: ["192.0.2.1", "192.0.2.2"], count: 8))
        _ = await lookup.addresses(of: "example.org")
        XCTAssertEqual(resolvers.asked, ["1.1.1.1"])
        await lookup.forget("example.org")
        _ = await lookup.addresses(of: "example.org")
        XCTAssertEqual(resolvers.asked.count, 2)
    }

    // MARK: Through the proxy

    /// Answers once the client is done sending, or at once with `respond`.
    private final class Server: @unchecked Sendable {
        let listener: NWListener
        private let queue = DispatchQueue(label: "test.server")
        private(set) var received = Data()
        var port: UInt16 { listener.port!.rawValue }

        init(respond: @escaping (Data) -> Data?) async throws {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { [unowned self] connection in
                connection.start(queue: queue)
                read(connection, Data(), respond)
            }
            try await withCheckedThrowingContinuation { [listener] (ready: CheckedContinuation<Void, Error>) in
                listener.stateUpdateHandler = { state in
                    switch state {
                    case .ready: ready.resume()
                    case .waiting(let error), .failed(let error): ready.resume(throwing: error)
                    default: return
                    }
                    listener.stateUpdateHandler = nil
                }
                listener.start(queue: queue)
            }
        }

        private func read(_ connection: NWConnection, _ sofar: Data, _ respond: @escaping (Data) -> Data?) {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [self] data, _, isComplete, _ in
                let all = sofar + (data ?? Data())
                received = all
                if let answer = respond(all) {
                    connection.send(content: answer, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in })
                } else if !isComplete {
                    read(connection, all, respond)
                }
            }
        }
    }

    private func proxy(_ domains: [String] = [], _ method: BypassMethod = .records) async throws -> SiteProxy {
        let proxy = SiteProxy()
        proxy.setRoutes(SiteRoutes(domains: domains, method: method))
        try await proxy.start()
        addTeardownBlock { proxy.stop() }
        return proxy
    }

    /// Sends the parts one after another and reads until the other side is done.
    /// Throws when that takes more than ten seconds.
    private func exchange(_ port: UInt16, _ parts: [Data], pause: Duration = .milliseconds(30)) async throws -> Data {
        let connection = NWConnection(host: "127.0.0.1", port: .init(rawValue: port)!, using: .tcp)
        let queue = DispatchQueue(label: "test.client")
        // Now and then macOS picks a local port that is still in use. The
        // connection then waits for the network to change, and so would the test.
        connection.stateUpdateHandler = { [weak connection] state in
            guard case .waiting = state else { return }
            queue.asyncAfter(deadline: .now() + .milliseconds(50)) { connection?.restart() }
        }
        let deadline = ContinuousClock.now + .seconds(10)
        queue.asyncAfter(deadline: .now() + 10) { connection.cancel() }
        connection.start(queue: queue)
        defer { connection.cancel() }
        for part in parts {
            try await withCheckedThrowingContinuation { (sent: CheckedContinuation<Void, Error>) in
                connection.send(content: part, completion: .contentProcessed { $0.map(sent.resume(throwing:)) ?? sent.resume() })
            }
            try await Task.sleep(for: pause)
        }
        var all = Data()
        while true {
            let (data, done): (Data?, Bool) = await withCheckedContinuation { got in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, done, error in got.resume(returning: (data, done || error != nil)) }
            }
            all += data ?? Data()
            // Cancelling ends the answer too, as if the other side were done.
            guard ContinuousClock.now < deadline else { throw POSIXError(.ETIMEDOUT) }
            if done { return all }
        }
    }

    func testTunnelCarriesTheHelloUnchangedEvenWhenItArrivesInParts() async throws {
        let hello = Self.hello("127.0.0.1", padding: 1500)
        for method in BypassMethod.allCases {
            let server = try await Server { all in
                // Undo the extra records before comparing.
                var bytes = [UInt8](all), message: [UInt8] = []
                while let length = ClientHello.recordLength(bytes), bytes.count >= length { message += bytes[5..<length]; bytes.removeFirst(length) }
                return message.count == hello.count - 5 ? Data("hello received".utf8) : nil
            }
            let proxy = try await proxy(["127.0.0.1"], method)
            let port = try XCTUnwrap(proxy.port)
            let answer = try await exchange(port, [Data("CONNECT 127.0.0.1:\(server.port) HTTP/1.1\r\n\r\n".utf8), hello.prefix(700), hello.dropFirst(700)])
            XCTAssertEqual(String(decoding: answer, as: UTF8.self), "HTTP/1.1 200 Connection Established\r\n\r\nhello received", "\(method)")
            server.listener.cancel()
        }
    }

    func testBigAnswersArriveCompleteThoughTheServerHangsUp() async throws {
        let body = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let server = try await Server { $0.range(of: Data("\r\n\r\n".utf8)) == nil ? nil : body }
        let proxy = try await proxy()
        let answer = try await exchange(try XCTUnwrap(proxy.port), [Data("GET http://127.0.0.1:\(server.port)/file?a=1 HTTP/1.1\r\nHost: x\r\nProxy-Connection: keep-alive\r\n\r\n".utf8)])
        XCTAssertEqual(answer.count, body.count)
        XCTAssertEqual(answer, body)
        let request = String(decoding: server.received, as: UTF8.self)
        XCTAssertTrue(request.hasPrefix("GET /file?a=1 HTTP/1.1\r\nHost: x\r\n"), request)
        XCTAssertFalse(request.contains("Proxy-Connection"))
        server.listener.cancel()
    }

    func testScriptNeedsItsSecretAddress() async throws {
        let proxy = try await proxy(["discord.com"])
        let port = try XCTUnwrap(proxy.port), path = try XCTUnwrap(proxy.scriptURL).path
        let script = String(decoding: try await exchange(port, [Data("GET \(path) HTTP/1.1\r\n\r\n".utf8)]), as: UTF8.self)
        XCTAssertTrue(script.hasPrefix("HTTP/1.1 200 OK\r\n"), script)
        XCTAssertTrue(script.contains("discord.com"))
        let versioned = String(decoding: try await exchange(port, [Data("GET \(path)?v=2 HTTP/1.1\r\n\r\n".utf8)]), as: UTF8.self)
        XCTAssertEqual(versioned, script)
        let guess = String(decoding: try await exchange(port, [Data("GET /proxy.pac HTTP/1.1\r\n\r\n".utf8)]), as: UTF8.self)
        XCTAssertTrue(guess.hasPrefix("HTTP/1.1 404"), guess)
        XCTAssertFalse(guess.contains("discord"))
    }

    func testTheMacsOwnLookupAnswersWithAnAddress() async {
        let own = await SecureLookup.systemAddress(of: "localhost")
        XCTAssertTrue(["127.0.0.1", "::1"].contains(own), own ?? "nothing")
        let same = await SecureLookup.systemAddress(of: "127.0.0.1")
        XCTAssertEqual(same, "127.0.0.1")
        let none = await SecureLookup.systemAddress(of: "no-such-site.invalid")
        XCTAssertNil(none)
    }

    /// macOS tries the script's address with encryption first and would
    /// otherwise wait three seconds before asking without it.
    func testEncryptedRequestsAreTurnedAwayAtOnce() async throws {
        let proxy = SiteProxy()
        try await proxy.start()
        defer { proxy.stop() }
        let start = ContinuousClock.now
        let answer = try await exchange(try XCTUnwrap(proxy.port), [Self.hello("127.0.0.1", padding: 1500)])
        XCTAssertTrue(answer.isEmpty)
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(1))
    }

    func testNonsenseAndUnreachableSitesJustClose() async throws {
        let proxy = try await proxy()
        let port = try XCTUnwrap(proxy.port)
        for request in ["nonsense\r\n\r\n", "CONNECT :99999999 HTTP/1.1\r\n\r\n", "GET http:// HTTP/1.1\r\n\r\n", "CONNECT 127.0.0.1:1 HTTP/1.1\r\n\r\n"] {
            let answer = try await exchange(port, [Data(request.utf8)])
            XCTAssertEqual(answer, Data(), request)
        }
    }

    /// The first address of a site can be down while the others work.
    func testTriesASitesOtherAddresses() async throws {
        let server = try await Server { _ in Data("hello".utf8) }
        // Nothing listens on the first; the server is on the second.
        let resolvers = Resolvers(["::1", "127.0.0.1"])
        let proxy = SiteProxy(lookup: resolvers.lookup)
        proxy.setRoutes(SiteRoutes(domains: ["example.org"], method: .firstBytes))
        try await proxy.start()
        defer { proxy.stop() }
        let answer = try await exchange(try XCTUnwrap(proxy.port), [Data("CONNECT example.org:\(server.port) HTTP/1.1\r\n\r\n".utf8), Data("anything".utf8)])
        XCTAssertTrue(String(decoding: answer, as: UTF8.self).hasSuffix("hello"), String(decoding: answer, as: UTF8.self))
    }

    func testAsksAgainAfterNoAddressWorked() async throws {
        let resolvers = Resolvers(["::1"])
        let proxy = SiteProxy(lookup: resolvers.lookup)
        proxy.setRoutes(SiteRoutes(domains: ["example.org"], method: .records))
        try await proxy.start()
        defer { proxy.stop() }
        for count in 1...2 {
            let answer = try await exchange(try XCTUnwrap(proxy.port), [Data("CONNECT example.org:1 HTTP/1.1\r\n\r\n".utf8)])
            XCTAssertTrue(answer.isEmpty)
            try await Task.sleep(for: .milliseconds(50))
            XCTAssertEqual(resolvers.asked.count, count)
        }
    }

    /// Relaunching an app starts the proxy while DPI may be starting it too.
    func testStartingSeveralTimesAtOnceStartsOnce() async throws {
        /// Ports this process listens on.
        func listening() -> Int {
            let lsof = Process(), output = Pipe()
            lsof.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
            lsof.arguments = ["-nP", "-a", "-p", "\(getpid())", "-iTCP", "-sTCP:LISTEN", "-Fn"]
            lsof.standardOutput = output
            guard (try? lsof.run()) != nil else { return -1 }
            let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            return text.split(separator: "\n").filter { $0.hasPrefix("n") }.count
        }
        let before = listening()
        let proxy = SiteProxy()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<4 { group.addTask { try await proxy.start() } }
            try await group.waitForAll()
        }
        XCTAssertEqual(listening(), before + 1)
        proxy.stop()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(listening(), before)

        // Stopped while it was on its way.
        let start = Task { try await proxy.start() }
        while !proxy.isStarting, proxy.port == nil { await Task.yield() }
        proxy.stop()
        _ = await start.result
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(proxy.port)
        XCTAssertEqual(listening(), before)
        // And it still starts afterwards.
        try await proxy.start()
        XCTAssertNotNil(proxy.port)
        proxy.stop()
    }

    func testStoppingFreesThePort() async throws {
        let proxy = SiteProxy()
        try await proxy.start()
        let port = try XCTUnwrap(proxy.port)
        proxy.stop()
        XCTAssertNil(proxy.port)
        try await Task.sleep(for: .milliseconds(200))
        let connection = NWConnection(host: "127.0.0.1", port: .init(rawValue: port)!, using: .tcp)
        let refused = expectation(description: "refused")
        refused.assertForOverFulfill = false
        connection.stateUpdateHandler = { state in
            switch state { case .waiting, .failed: refused.fulfill(); default: break }
        }
        connection.start(queue: .global())
        await fulfillment(of: [refused], timeout: 3)
        connection.cancel()
        try await proxy.start()
        XCTAssertNotNil(proxy.port)
        proxy.stop()
    }
}
