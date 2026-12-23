// Adapted from Lithe (https://github.com/aliakpoyraz/lithe).
// Copyright (c) 2026 Ali Akpoyraz. MIT License — see THIRD_PARTY_NOTICES.md.

import Foundation

enum DNSServer: String, CaseIterable, Sendable {
    case automatic, cloudflare, google, quad9

    var addresses: [String] {
        switch self {
        case .automatic: []
        case .cloudflare: ["1.1.1.1", "1.0.0.1"]
        case .google: ["8.8.8.8", "8.8.4.4"]
        case .quad9: ["9.9.9.9", "149.112.112.112"]
        }
    }

    var title: String {
        switch self {
        case .automatic: localized("Automatic")
        case .cloudflare: "Cloudflare"
        case .google: "Google"
        case .quad9: "Quad9"
        }
    }

    /// Nil for servers that aren't one of these.
    init?(addresses: [String]) {
        guard let match = Self.allCases.first(where: { Set($0.addresses) == Set(addresses) }) else { return nil }
        self = match
    }

    /// `networksetup` answers with a sentence when none are set.
    static func parse(_ output: String) -> [String] {
        output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.contains(" ") }
    }
}

/// The DNS servers macOS uses, for every connection in use. Kept by macOS, so
/// a choice stays after CbarDuo quits.
@MainActor
final class DNSSetting: ObservableObject {
    /// Empty when the router decides.
    @Published private(set) var addresses: [String] = []

    var server: DNSServer? { DNSServer(addresses: addresses) }

    func refresh() async {
        addresses = await Task.detached {
            NetworkServices.active().first.map { DNSServer.parse(NetworkServices.setup("-getdnsservers", $0).output) } ?? []
        }.value
    }

    func choose(_ server: DNSServer) async {
        addresses = server.addresses
        await Task.detached {
            for service in NetworkServices.active() {
                NetworkServices.setup(["-setdnsservers", service] + (server.addresses.isEmpty ? ["empty"] : server.addresses))
            }
        }.value
        // What macOS really took.
        await refresh()
    }
}
