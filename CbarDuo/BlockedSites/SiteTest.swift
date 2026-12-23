import Foundation
import Network

/// Whether a site opens on this network, and what it takes. Changes no settings.
enum SiteTest {
    enum Result: Equatable, Sendable {
        case notBlocked
        case opens(with: BypassMethod)
        case fails
    }

    static func run(_ host: String, trying first: BypassMethod) async -> Result {
        if await opens(host, through: nil) { return .notBlocked }
        for method in [first] + BypassMethod.allCases.filter({ $0 != first }) {
            let proxy = SiteProxy()
            proxy.setRoutes(SiteRoutes(domains: [host], method: method))
            guard (try? await proxy.start()) != nil, let port = proxy.port else { return .fails }
            defer { proxy.stop() }
            if await opens(host, through: port) { return .opens(with: method) }
        }
        return .fails
    }

    /// Only up to the secure connection, which is where sites are blocked.
    /// Always over TCP: the newer QUIC often isn't filtered, so testing with it
    /// would call sites open that most apps can't reach.
    static func opens(_ host: String, through port: UInt16?) async -> Bool {
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_tls_server_name(tls.securityProtocolOptions, host)
        let parameters = NWParameters(tls: tls)
        var target = host
        if let port, let nwPort = NWEndpoint.Port(rawValue: port) {
            let context = NWParameters.PrivacyContext(description: "CbarDuo site test")
            context.proxyConfigurations = [ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "127.0.0.1", port: nwPort))]
            parameters.setPrivacyContext(context)
        } else {
            // By address, or it would go through CbarDuo while that is on.
            guard let address = await SecureLookup.systemAddress(of: host) else { return false }
            target = address
            parameters.preferNoProxies = true
        }
        let connection = NWConnection(host: NWEndpoint.Host(target), port: 443, using: parameters)
        defer { connection.cancel() }
        let queue = DispatchQueue(label: "com.cojonesnaut.cbarduo.site-test")
        return await withCheckedContinuation { continuation in
            var waiting: CheckedContinuation<Bool, Never>? = continuation
            func answer(_ opens: Bool) {
                waiting?.resume(returning: opens)
                waiting = nil
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: answer(true)
                case .failed, .waiting, .cancelled: answer(false)
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 8) { answer(false) }
        }
    }
}
