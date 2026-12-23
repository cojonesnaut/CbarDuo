import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings → Network: blocked sites, when they turn on, and DNS.
struct NetworkSettingsPage: View {
    @ObservedObject var blockedSites = BlockedSites.shared
    @StateObject private var dns = DNSSetting()
    @State private var typed = ""
    @State private var isTypedWrong = false
    @State private var results: [UUID: SiteTest.Result] = [:]
    @State private var testing: UUID?
    @State private var test: Task<Void, Never>?

    var body: some View {
        statusCard
        sitesCard
        if blockedSites.config.mode == .automatic { automaticCard }
        dnsCard
    }

    // MARK: Blocked sites

    private var statusCard: some View {
        SettingsCard(
            title: localized("Enable DPI"),
            symbol: "lock.open",
            footer: localized("Only the listed sites go through CbarDuo, on this Mac. Everything else connects as usual.")
        ) {
            SettingsRow(title: blockedSites.statusTitle, hint: blockedSites.statusDetail) {
                SettingsSegmentedControl(
                    selection: $blockedSites.config.mode,
                    options: [(.off, localized("Off")), (.automatic, localized("Automatic")), (.on, localized("On"))]
                )
                .accessibilityLabel(localized("Enable DPI"))
            }
        }
    }

    private var sitesCard: some View {
        SettingsCard(title: localized("Sites"), symbol: "globe") {
            ForEach($blockedSites.config.sites) { $site in
                SettingsRow(title: site.name, hint: hint(for: site)) {
                    HStack(spacing: 10) {
                        if testing == site.id { ProgressView().controlSize(.small) }
                        removeButton(site.name) { blockedSites.config.sites.removeAll { $0.id == site.id } }
                        Toggle(site.name, isOn: $site.isEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                }
            }
            HStack(spacing: 8) {
                TextField(localized("Add a site, like example.com"), text: $typed)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .onSubmit(add)
                    .onChange(of: typed) { isTypedWrong = false }
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(SettingsGlass.wash, in: Capsule())
                    .overlay { if isTypedWrong { Capsule().strokeBorder(.red.opacity(0.7)) } }
                Button(localized("Add"), action: add)
                    .settingsButtonStyle()
                    .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.vertical, 8)
            SettingsRow(title: localized("Method")) {
                Picker(localized("Method"), selection: $blockedSites.config.method) {
                    ForEach(BypassMethod.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
            SettingsRow(title: localized("Test"), hint: localized("If a site stays blocked, test it or try another method.")) {
                Button(test == nil ? localized("Test Sites") : localized("Testing…"), action: runTest)
                    .settingsButtonStyle()
                    .disabled(test != nil || blockedSites.config.sites.isEmpty)
            }
        }
        .onDisappear {
            test?.cancel()
            test = nil
        }
    }

    private func hint(for site: BlockedSite) -> String? {
        let addresses = site.domains.count > 1 ? localized("%@ and %d more", site.domains[0], site.domains.count - 1) : nil
        guard let result = results[site.id] else { return addresses }
        switch result {
        case .notBlocked: return localized("Not blocked on this network")
        case .opens(let method) where method == blockedSites.config.method: return localized("Blocked, and opens with CbarDuo")
        case .opens(let method): return localized("Blocked, but opens with the method “%@”", method.title)
        case .fails: return localized("Doesn’t open with any method")
        }
    }

    private func add() {
        guard let site = BlockedSite(typed: typed) else { return isTypedWrong = true }
        let isCovered = blockedSites.config.sites.contains { known in site.domains.allSatisfy(known.domains.contains) }
        if !isCovered { blockedSites.config.sites.append(site) }
        typed = ""
    }

    private func runTest() {
        results = [:]
        test = Task {
            for site in blockedSites.config.sites {
                testing = site.id
                let result = await SiteTest.run(site.domains[0], trying: blockedSites.config.method)
                if Task.isCancelled { break }
                results[site.id] = result
            }
            testing = nil
            test = nil
        }
    }

    // MARK: Automatic

    private var automaticCard: some View {
        SettingsCard(
            title: localized("Automatic"),
            symbol: "wand.and.stars",
            footer: localized("Turns on while any of these applies.")
        ) {
            ForEach(blockedSites.config.rules.apps, id: \.self) { app in
                let name = BlockedSites.appName(app)
                SettingsRow(title: name) {
                    Button(localized("Relaunch")) { Task { await blockedSites.relaunch(app) } }
                        .settingsButtonStyle()
                        .help(localized("Some apps, like Discord’s updater, only use this when started with it. This quits the app and opens it again."))
                    removeButton(name) { blockedSites.config.rules.apps.removeAll { $0 == app } }
                }
            }
            SettingsRow(title: localized("Apps"), hint: localized("While one of them is running.")) {
                Button(localized("Add App…"), action: chooseApp).settingsButtonStyle()
            }
            ForEach(blockedSites.config.rules.networks, id: \.self) { network in
                SettingsRow(title: network) {
                    removeButton(network) { blockedSites.config.rules.networks.removeAll { $0 == network } }
                }
            }
            SettingsRow(title: localized("Wi-Fi Networks"), hint: localized("While connected to one of them.")) {
                Button(localized("Add This Network")) {
                    if let network = blockedSites.network { blockedSites.config.rules.networks.append(network) }
                }
                .settingsButtonStyle()
                .disabled(blockedSites.network.map(blockedSites.config.rules.networks.contains) ?? true)
            }
            SettingsRow(title: localized("Time of Day")) {
                if blockedSites.config.rules.hours != nil {
                    time(\.from).accessibilityLabel(localized("From"))
                    Text(verbatim: "–").foregroundStyle(.secondary)
                    time(\.to).accessibilityLabel(localized("To"))
                }
                Toggle(localized("Time of Day"), isOn: Binding(
                    get: { blockedSites.config.rules.hours != nil },
                    set: { blockedSites.config.rules.hours = $0 ? .init() : nil }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }
        }
    }

    private func time(_ part: WritableKeyPath<BlockedSitesRules.Hours, Int>) -> some View {
        DatePicker("", selection: Binding(
            get: {
                let minutes = blockedSites.config.rules.hours?[keyPath: part] ?? 0
                return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
            },
            set: {
                let time = Calendar.current.dateComponents([.hour, .minute], from: $0)
                blockedSites.config.rules.hours?[keyPath: part] = (time.hour ?? 0) * 60 + (time.minute ?? 0)
            }
        ), displayedComponents: .hourAndMinute)
        .labelsHidden()
        .fixedSize()
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = .applicationDirectory
        panel.begin { response in
            guard response == .OK, let app = panel.url.flatMap(Bundle.init(url:))?.bundleIdentifier,
                  !blockedSites.config.rules.apps.contains(app)
            else { return }
            blockedSites.config.rules.apps.append(app)
        }
    }

    // MARK: DNS

    private var dnsCard: some View {
        SettingsCard(
            title: localized("DNS"),
            symbol: "server.rack",
            footer: localized("Looks up the addresses of sites, for every connection in use. Stays set after CbarDuo quits.")
        ) {
            SettingsRow(
                title: localized("Server"),
                hint: dns.addresses.isEmpty ? localized("Chosen by your router") : dns.addresses.joined(separator: ", ")
            ) {
                Picker(localized("Server"), selection: Binding(
                    get: { dns.server },
                    set: { server in if let server { Task { await dns.choose(server) } } }
                )) {
                    ForEach(DNSServer.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                    if dns.server == nil { Text(localized("Custom")).tag(DNSServer?.none) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
        }
        .task { await dns.refresh() }
    }

    private func removeButton(_ name: String, _ remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            Image(systemName: "trash")
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(localized("Remove"))
        .accessibilityLabel(localized("Remove") + " " + name)
    }
}

extension BlockedSites {
    var statusTitle: String {
        switch status {
        case .off: localized("Off")
        case .waiting, .offline: localized("Waiting")
        case .starting: localized("Starting…")
        case .on: localized("On")
        case .paused: localized("Paused")
        case .failed: localized("Couldn’t Start")
        }
    }

    var statusDetail: String {
        if config.mode != .off, config.routes.domains.isEmpty { return localized("Add a site first.") }
        switch status {
        case .off: return localized("Opens sites your network blocks, without a VPN.")
        case .waiting: return localized("Turns on when it is needed.")
        case .offline: return localized("Continues when there is a network connection.")
        case .starting, .on:
            guard let reason else { return localized("The listed sites are being opened.") }
            return localized("On because of %@.", reason)
        case .paused(let proxy): return localized("Another app is using the proxy setting (%@). Continues when it stops.", proxy)
        case .failed: return localized("macOS didn’t accept the proxy setting.")
        }
    }
}

/// The switch in the popover's Network tab, once the feature has been used.
struct BlockedSitesRow: View {
    @ObservedObject var blockedSites = BlockedSites.shared

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(localized("Enable DPI"))
                    .font(PopoverFont.toggle)
                Text(blockedSites.status == .on ? blockedSites.statusDetail : blockedSites.statusTitle)
                    .font(PopoverFont.toggleNote)
                    .foregroundStyle(PopoverColor.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Toggle(localized("Enable DPI"), isOn: Binding(
                get: { blockedSites.config.mode != .off },
                set: { blockedSites.config.mode = $0 ? blockedSites.config.lastMode ?? .on : .off }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .frame(minHeight: 32)
    }
}
