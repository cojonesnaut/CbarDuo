import Foundation
import SystemConfiguration

/// What turning blocked sites on changes in macOS. Tests use a stand-in, so
/// they never touch the real setting.
protocol SystemProxySetting: Sendable {
    /// Whoever else has a proxy set, as "address:port"; nil when nobody does.
    func otherProxy() -> String?
    func turnOn(_ script: URL) -> Bool
    /// Puts back what was there before. Does nothing if it was never on.
    func turnOff()
}

/// Uses macOS's "Automatic proxy configuration", which asks a script about each
/// address, instead of sending everything through a proxy.
struct AutomaticProxySetting: SystemProxySetting {
    /// What each connection had before, on disk from before anything changes
    /// until it is put back, so that it survives a crash.
    struct Saved: Codable, Equatable {
        var address: String?
        var isOn: Bool
    }

    var file = URL.applicationSupportDirectory.appending(path: "CbarDuo/automatic-proxy.json")

    func otherProxy() -> String? {
        Self.otherProxy(in: SCDynamicStoreCopyProxies(nil) as? [String: Any] ?? [:])
    }

    static func otherProxy(in settings: [String: Any]) -> String? {
        for kind in ["HTTPS", "HTTP", "SOCKS"] where settings[kind + "Enable"] as? Int == 1 {
            let port = (settings[kind + "Port"] as? Int).map { ":\($0)" } ?? ""
            return (settings[kind + "Proxy"] as? String ?? "?") + port
        }
        if settings["ProxyAutoConfigEnable"] as? Int == 1, let address = settings["ProxyAutoConfigURLString"] as? String, !isOurs(address) {
            return URL(string: address)?.host() ?? address
        }
        return nil
    }

    /// Scripts from `SiteProxy`, whichever run they are from.
    static func isOurs(_ address: String) -> Bool {
        guard let url = URL(string: address), url.host() == "127.0.0.1", url.pathExtension == "pac" else { return false }
        return UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil
    }

    func turnOn(_ script: URL) -> Bool {
        let services = NetworkServices.active()
        guard !services.isEmpty else { return false }
        var saved = load() ?? [:]
        for service in services where saved[service] == nil {
            var before = Self.parse(NetworkServices.setup("-getautoproxyurl", service).output)
            if before.address.map(Self.isOurs) == true { before = Saved(address: nil, isOn: false) }
            saved[service] = before
        }
        guard store(saved) else { return false }
        // A connection that doesn't take it, such as some VPNs, isn't a failure
        // as long as another one does.
        return services.map { NetworkServices.setup("-setautoproxyurl", $0, script.absoluteString).succeeded }.contains(true)
    }

    func turnOff() {
        guard let saved = load() else { return }
        for (service, before) in saved {
            // Changed by someone else in the meantime: theirs now.
            guard Self.parse(NetworkServices.setup("-getautoproxyurl", service).output).address.map(Self.isOurs) == true else { continue }
            if let address = before.address {
                NetworkServices.setup("-setautoproxyurl", service, address)
            }
            NetworkServices.setup("-setautoproxystate", service, before.isOn ? "on" : "off")
        }
        try? FileManager.default.removeItem(at: file)
    }

    static func parse(_ output: String) -> Saved {
        var saved = Saved(address: nil, isOn: false)
        for line in output.split(separator: "\n") {
            if line.hasPrefix("URL: ") {
                let address = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                saved.address = address.isEmpty || address == "(null)" ? nil : address
            }
            if line.hasPrefix("Enabled: ") { saved.isOn = line.hasSuffix("Yes") }
        }
        return saved
    }

    private func load() -> [String: Saved]? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Saved].self, from: $0) }
    }

    private func store(_ saved: [String: Saved]) -> Bool {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? JSONEncoder().encode(saved).write(to: file, options: .atomic)) != nil
    }
}
