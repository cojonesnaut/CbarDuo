// Adapted from Lithe (https://github.com/aliakpoyraz/lithe).
// Copyright (c) 2026 Ali Akpoyraz. MIT License — see THIRD_PARTY_NOTICES.md.

import Foundation

/// Looks up the addresses of blocked sites over HTTPS, because the network
/// that blocks a site often also gives out a wrong address for it.
actor SecureLookup {
    static let shared = SecureLookup()

    /// Cloudflare, then Google. Reached by address, so nothing has to be looked
    /// up first; their certificates cover those addresses.
    private static let resolvers = ["https://1.1.1.1/dns-query", "https://8.8.8.8/resolve"]

    private var known: [String: (address: String, until: Date)] = [:]

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 4
        // Never through the proxy that is asking.
        configuration.connectionProxyDictionary = [:]
        return URLSession(configuration: configuration)
    }()

    /// Nil when neither answers; the system's own lookup is used then.
    func address(of host: String) async -> String? {
        if let entry = known[host], entry.until > Date() { return entry.address }
        for resolver in Self.resolvers {
            guard var url = URLComponents(string: resolver) else { continue }
            url.queryItems = [URLQueryItem(name: "name", value: host), URLQueryItem(name: "type", value: "A")]
            guard let url = url.url else { continue }
            var request = URLRequest(url: url)
            request.setValue("application/dns-json", forHTTPHeaderField: "Accept")
            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let found = Self.address(in: data)
            else { continue }
            known[host] = (found.address, Date().addingTimeInterval(min(max(found.lifetime, 30), 3600)))
            return found.address
        }
        return nil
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

    static func address(in data: Data) -> (address: String, lifetime: Double)? {
        struct Reply: Decodable {
            struct Record: Decodable {
                let type: Int
                let data: String
                let TTL: Double?
            }
            let Answer: [Record]?
        }
        // Type 1 is an address; aliases on the way to it are listed too.
        guard let record = try? JSONDecoder().decode(Reply.self, from: data).Answer?.first(where: { $0.type == 1 }) else { return nil }
        return (record.data, record.TTL ?? 300)
    }
}
