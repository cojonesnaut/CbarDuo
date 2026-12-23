import Foundation

/// One entry in the list: a site, or a service with several addresses.
struct BlockedSite: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var domains: [String]
    var isEnabled = true

    static let discord = BlockedSite(name: "Discord", domains: [
        "discord.com", "discord.gg", "discordapp.com", "discordapp.net", "discord.media",
        "discord.dev", "discord.new", "discord.gift", "dis.gd",
    ])

    init(id: UUID = UUID(), name: String, domains: [String], isEnabled: Bool = true) {
        self.id = id
        self.name = name
        self.domains = domains
        self.isEnabled = isEnabled
    }

    /// From what someone types or pastes: an address, with or without the rest
    /// of a link. Nil when there is no site name in it.
    init?(typed text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let link = text.contains("://") ? text : "https://" + text
        guard var host = URLComponents(string: link)?.encodedHost?.lowercased() else { return nil }
        for prefix in ["*.", "www."] where host.hasPrefix(prefix) { host.removeFirst(prefix.count) }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        guard labels.count > 1, host.count < 254,
              labels.allSatisfy({ !$0.isEmpty && $0.unicodeScalars.allSatisfy(allowed.contains) }),
              // An address of numbers has no name to hide.
              labels.last?.allSatisfy(\.isNumber) == false
        else { return nil }
        self.init(name: host, domains: [host])
    }
}

/// When it turns on by itself.
struct BlockedSitesRules: Codable, Equatable {
    /// Bundle identifiers; on while one of them runs.
    var apps: [String] = []
    /// Wi-Fi names; on while connected to one of them.
    var networks: [String] = []
    /// Minutes after midnight; on from the first to the second, past midnight too.
    var hours: Hours?

    struct Hours: Codable, Equatable {
        var from = 18 * 60
        var to = 23 * 60

        func contains(_ minute: Int) -> Bool {
            from <= to ? (from..<to).contains(minute) : minute >= from || minute < to
        }
    }
}

struct BlockedSitesConfig: Codable, Equatable {
    enum Mode: String, Codable, CaseIterable {
        case off, automatic, on
    }

    var mode = Mode.off
    /// What the switch in the popover goes back to. Nil until it was first used.
    var lastMode: Mode?
    var method = BypassMethod.records
    var sites = [BlockedSite.discord]
    var rules = BlockedSitesRules()

    init() {}

    /// Anything missing or unknown, such as from another version, falls back to
    /// its default instead of losing the rest.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        mode = (try? saved.decode(Mode.self, forKey: .mode)) ?? mode
        lastMode = try? saved.decode(Mode.self, forKey: .lastMode)
        method = (try? saved.decode(BypassMethod.self, forKey: .method)) ?? method
        sites = (try? saved.decode([BlockedSite].self, forKey: .sites)) ?? sites
        rules = (try? saved.decode(BlockedSitesRules.self, forKey: .rules)) ?? rules
    }

    var routes: SiteRoutes {
        SiteRoutes(domains: sites.filter(\.isEnabled).flatMap(\.domains), method: method)
    }
}
