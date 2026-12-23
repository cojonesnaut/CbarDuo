// Adapted from Lithe (https://github.com/aliakpoyraz/lithe).
// Copyright (c) 2026 Ali Akpoyraz. MIT License — see THIRD_PARTY_NOTICES.md.

import Foundation

/// Looks up the addresses of blocked sites over HTTPS, because the network
/// that blocks a site often also gives out a wrong address for it.
actor SecureLookup {
    static let shared = SecureLookup()

    /// Cloudflare, then Google. Reached by address, so nothing has to be looked
    /// up first; their certificates cover those addresses.
    static let resolvers = ["https://1.1.1.1/dns-query", "https://8.8.8.8/resolve"]
    /// How long one that didn't answer is left alone. Networks that block sites
    /// often block these too, and every site would wait for them again.
    static let rest: TimeInterval = 300

    private let fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse)
    private var known: [String: (addresses: [String], until: Date)] = [:]
    private var resting: [String: Date] = [:]
    private var asking: [String: Task<[String], Never>] = [:]

    init(fetch: (@Sendable (URLRequest) async throws -> (Data, URLResponse))? = nil) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 3
        // Never through the proxy that is asking.
        configuration.connectionProxyDictionary = [:]
        let session = URLSession(configuration: configuration)
        self.fetch = fetch ?? { try await session.data(for: $0) }
    }

    /// Where the site is, best first: what the resolvers say, or this Mac's own
    /// lookup when neither can be reached.
    func addresses(of host: String) async -> [String] {
        if let entry = known[host], entry.until > Date() { return entry.addresses }
        // An app opens several connections at once; one question is enough.
        if let task = asking[host] { return await task.value }
        let task = Task { await ask(for: host) }
        asking[host] = task
        defer { asking[host] = nil }
        return await task.value
    }

    /// After none of a site's addresses worked, or on another network.
    func forget(_ host: String? = nil) {
        if let host {
            known[host] = nil
        } else {
            known = [:]
            resting = [:]
        }
    }

    private func ask(for host: String) async -> [String] {
        for resolver in Self.resolvers where resting[resolver].map({ $0 < Date() }) ?? true {
            guard var url = URLComponents(string: resolver) else { continue }
            url.queryItems = [URLQueryItem(name: "name", value: host), URLQueryItem(name: "type", value: "A")]
            guard let url = url.url else { continue }
            var request = URLRequest(url: url)
            request.setValue("application/dns-json", forHTTPHeaderField: "Accept")
            guard let (data, response) = try? await fetch(request) else {
                resting[resolver] = Date().addingTimeInterval(Self.rest)
                continue
            }
            guard (response as? HTTPURLResponse)?.statusCode == 200, let found = Self.addresses(in: data) else { continue }
            known[host] = (found.addresses, Date().addingTimeInterval(min(max(found.lifetime, 30), 3600)))
            return found.addresses
        }
        return await Self.systemAddress(of: host).map { [$0] } ?? []
    }

    /// What this Mac's own lookup says. Connecting to an address instead of a
    /// name is the only sure way past the proxy setting: `preferNoProxies`
    /// still tries the proxy when connecting directly fails.
    static func systemAddress(of host: String) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var hints = addrinfo()
                hints.ai_socktype = SOCK_STREAM
                var found: UnsafeMutablePointer<addrinfo>?
                defer { found.map { freeaddrinfo($0) } }
                var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                guard getaddrinfo(host, nil, &hints, &found) == 0, let first = found?.pointee,
                      getnameinfo(first.ai_addr, first.ai_addrlen, &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST) == 0
                else { return continuation.resume(returning: nil) }
                continuation.resume(returning: String(cString: name))
            }
        }
    }

    static func addresses(in data: Data) -> (addresses: [String], lifetime: Double)? {
        struct Reply: Decodable {
            struct Record: Decodable {
                let type: Int
                let data: String
                let TTL: Double?
            }
            let Answer: [Record]?
        }
        // Type 1 is an address; aliases on the way to it are listed too.
        let records = (try? JSONDecoder().decode(Reply.self, from: data))?.Answer?.filter { $0.type == 1 } ?? []
        guard !records.isEmpty else { return nil }
        return (records.map(\.data), records.compactMap(\.TTL).min() ?? 300)
    }
}
