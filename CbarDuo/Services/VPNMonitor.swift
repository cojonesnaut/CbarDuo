import Foundation
import SystemConfiguration

/// Tells whether a VPN is connected and reports when that may have changed.
///
/// macOS keeps several `utun` interfaces of its own at all times, but those
/// only carry IPv6. A VPN's tunnel has an IPv4 service, or is the interface
/// traffic is routed through.
@MainActor
final class VPNMonitor {
    var onChange: (() -> Void)?

    private static let ipv4Services = "State:/Network/Service/[^/]+/IPv4"
    private var store: SCDynamicStore?

    /// Network path updates miss a VPN that carries only some traffic, and can
    /// arrive before a disconnected VPN's service is gone.
    func start() {
        guard store == nil else { return }
        var context = SCDynamicStoreContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        store = SCDynamicStoreCreate(nil, "CbarDuo VPN" as CFString, { _, _, info in
            guard let info else { return }
            let monitor = Unmanaged<VPNMonitor>.fromOpaque(info).takeUnretainedValue()
            // Delivered on the main queue, set below.
            MainActor.assumeIsolated { monitor.onChange?() }
        }, &context)
        guard let store else { return }
        SCDynamicStoreSetNotificationKeys(store, nil, [Self.ipv4Services] as CFArray)
        SCDynamicStoreSetDispatchQueue(store, .main)
    }

    deinit {
        if let store { SCDynamicStoreSetDispatchQueue(store, nil) }
    }

    /// - Parameter routedInterface: the interface traffic currently uses.
    func isActive(routedInterface: String?) -> Bool {
        Self.isActive(routedInterface: routedInterface, services: ipv4Services())
    }

    // MARK: - Decision

    struct Service: Equatable {
        var interface: String
        /// For `ppp` interfaces: "L2TP" is a VPN, "PPPoE" is a DSL line.
        var pppType: String?
    }

    nonisolated static func isActive(routedInterface: String?, services: [Service]) -> Bool {
        if let routedInterface, isTunnel(routedInterface) { return true }
        return services.contains { isTunnel($0.interface) || $0.pppType == "L2TP" }
    }

    /// `utun` for most VPN apps, `ipsec` for macOS's own IKEv2, `tun` and
    /// `tap` for older clients.
    private nonisolated static func isTunnel(_ interface: String) -> Bool {
        ["utun", "ipsec", "tun", "tap"].contains { interface.hasPrefix($0) }
    }

    // MARK: - Reading

    private func ipv4Services() -> [Service] {
        guard let store else { return [] }
        let keys = SCDynamicStoreCopyKeyList(store, Self.ipv4Services as CFString) as? [String] ?? []
        return keys.compactMap { key in
            guard let interface = dictionary(key)?["InterfaceName"] as? String else { return nil }
            guard interface.hasPrefix("ppp") else { return Service(interface: interface) }
            let setup = key.replacingOccurrences(of: "State:", with: "Setup:")
                .replacingOccurrences(of: "/IPv4", with: "/Interface")
            return Service(interface: interface, pppType: dictionary(setup)?["SubType"] as? String)
        }
    }

    private func dictionary(_ key: String) -> [String: Any]? {
        store.flatMap { SCDynamicStoreCopyValue($0, key as CFString) as? [String: Any] }
    }
}
