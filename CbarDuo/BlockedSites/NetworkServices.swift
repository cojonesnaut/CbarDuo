import Foundation
import SystemConfiguration

/// The network settings macOS keeps for each connection (Wi-Fi, a cable, …),
/// changed with its own `networksetup`, which needs no password on an
/// administrator's account.
enum NetworkServices {
    /// Names of the connections in use, the one carrying traffic first.
    static func active() -> [String] {
        guard let store = SCDynamicStoreCreate(nil, "CbarDuo" as CFString, nil, nil),
              let preferences = SCPreferencesCreate(nil, "CbarDuo" as CFString, nil),
              let services = SCNetworkServiceCopyAll(preferences) as? [SCNetworkService]
        else { return [] }
        let keys = SCDynamicStoreCopyKeyList(store, "State:/Network/Service/[^/]+/IPv4" as CFString) as? [String] ?? []
        let connected = Set(keys.compactMap { $0.split(separator: "/").dropLast().last.map(String.init) })
        let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        let primary = global?["PrimaryService"] as? String
        return services.compactMap { service -> (id: String, name: String)? in
            guard SCNetworkServiceGetEnabled(service),
                  let id = SCNetworkServiceGetServiceID(service) as String?, connected.contains(id),
                  let name = SCNetworkServiceGetName(service) as String?
            else { return nil }
            return (id, name)
        }
        .sorted { ($0.id == primary ? 0 : 1) < ($1.id == primary ? 0 : 1) }
        .map(\.name)
    }

    @discardableResult
    static func setup(_ arguments: String...) -> (succeeded: Bool, output: String) {
        setup(arguments)
    }

    @discardableResult
    static func setup(_ arguments: [String]) -> (succeeded: Bool, output: String) {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = output
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return (false, "") }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus == 0, String(decoding: data, as: UTF8.self))
    }
}

/// Tells when the proxy settings or the connection in use change, whoever
/// changed them.
final class NetworkSettingsMonitor {
    private let store: SCDynamicStore?
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        // The store only keeps a plain pointer back, so it is set up in two steps.
        let box = Unmanaged<Box>.passRetained(Box())
        var context = SCDynamicStoreContext(version: 0, info: box.toOpaque(), retain: nil, release: nil, copyDescription: nil)
        store = SCDynamicStoreCreate(nil, "CbarDuo" as CFString, { _, _, info in
            info.map { Unmanaged<Box>.fromOpaque($0).takeUnretainedValue().monitor?.onChange() }
        }, &context)
        self.box = box
        box.takeUnretainedValue().monitor = self
        guard let store else { return }
        SCDynamicStoreSetNotificationKeys(store, ["State:/Network/Global/Proxies", "State:/Network/Global/IPv4"] as CFArray, nil)
        SCDynamicStoreSetDispatchQueue(store, .main)
    }

    deinit {
        store.map { _ = SCDynamicStoreSetDispatchQueue($0, nil) }
        box.release()
    }

    private final class Box { weak var monitor: NetworkSettingsMonitor? }
    private let box: Unmanaged<Box>
}
