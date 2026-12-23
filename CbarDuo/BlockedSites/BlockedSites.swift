// Adapted from Lithe (https://github.com/aliakpoyraz/lithe).
// Copyright (c) 2026 Ali Akpoyraz. MIT License — see THIRD_PARTY_NOTICES.md.

import AppKit
import Combine

/// One change to the system setting at a time, and none after `close`, so that
/// quitting in the middle of turning on can't leave it on.
private final class OrderedSetting: SystemProxySetting, @unchecked Sendable {
    private let setting: SystemProxySetting
    private let lock = NSLock()
    private var isClosed = false

    init(_ setting: SystemProxySetting) {
        self.setting = setting
    }

    func otherProxy() -> String? { setting.otherProxy() }
    func connections() -> [String] { setting.connections() }
    func turnOn(_ script: URL) -> [String] { lock.withLock { isClosed ? [] : setting.turnOn(script) } }
    func isOn(_ script: URL, for connections: [String]) -> Bool { setting.isOn(script, for: connections) }
    func turnOff() { lock.withLock { setting.turnOff() } }

    func close() {
        lock.withLock {
            isClosed = true
            setting.turnOff()
        }
    }
}

/// Opens the listed sites on networks that block them: decides when, runs the
/// local proxy, and points macOS at it.
///
/// The proxy always runs before macOS is told about it and stops after macOS
/// has forgotten it.
@MainActor
final class BlockedSites: ObservableObject {
    static let shared = BlockedSites()

    enum Status: Equatable {
        case off
        /// Automatic, and nothing asks for it now.
        case waiting
        case starting
        case on
        /// No network, so nothing to set yet; carries on when there is one.
        case offline
        /// Someone else has a proxy set; carries on when they are done.
        case paused(otherProxy: String)
        case failed
    }

    @Published var config: BlockedSitesConfig {
        didSet { if config != oldValue { configChanged(from: oldValue) } }
    }
    @Published private(set) var status = Status.off
    /// What made Automatic turn it on.
    @Published private(set) var reason: String?

    /// The Wi-Fi network's name, where macOS lets CbarDuo see it.
    var network: String? {
        didSet { if network != oldValue { evaluate() } }
    }

    private let defaults: UserDefaults
    private let system: OrderedSetting
    private let proxy = SiteProxy()
    private let runningApps: () -> Set<String>
    private let now: () -> Date
    private var isStarted = false
    private var isWanted = false
    private var work: Task<Void, Never>?
    private var monitor: NetworkSettingsMonitor?
    private var appsObserver: AnyCancellable?
    private var timer: Timer?
    /// Apps opened with the proxy as their own setting. They keep using it even
    /// when it is off, so it stays there for them, passing everything along.
    private var relaunched: [NSRunningApplication] = []
    /// Between quitting an app and opening it again, when the rule that turned
    /// this on may not apply for a moment.
    private var relaunching = 0
    private var isProxyNeeded: Bool { isWanted || relaunching > 0 || !relaunched.isEmpty }

    init(
        defaults: UserDefaults = .standard,
        system: SystemProxySetting = AutomaticProxySetting(),
        runningApps: @escaping () -> Set<String> = { Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)) },
        now: @escaping () -> Date = Date.init
    ) {
        self.defaults = defaults
        self.system = OrderedSetting(system)
        self.runningApps = runningApps
        self.now = now
        let saved = defaults.data(forKey: PreferenceKeys.blockedSites)
        config = saved.flatMap { try? JSONDecoder().decode(BlockedSitesConfig.self, from: $0) } ?? BlockedSitesConfig()
        proxy.onFailure = { [weak self] in
            Task { @MainActor in self?.restart() }
        }
    }

    // MARK: Lifecycle

    func start() {
        guard !isStarted else { return }
        isStarted = true
        // Left over if CbarDuo didn't quit properly.
        let system = system
        work = Task { await Task.detached { system.turnOff() }.value }

        // The launch and quit notifications leave out menu bar apps; this list
        // has them all.
        appsObserver = NSWorkspace.shared.publisher(for: \.runningApplications)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.appsChanged() } }
        monitor = NetworkSettingsMonitor { [weak self] in
            MainActor.assumeIsolated { self?.networkSettingsChanged() }
        }
        evaluate()
    }

    /// Before quitting: macOS must not be left asking a proxy that is gone.
    func shutdown() {
        guard isStarted else { return }
        isWanted = false
        work?.cancel()
        system.close()
        proxy.stop()
    }

    // MARK: Deciding

    private func evaluate() {
        guard isStarted else { return }
        watchTheClock()
        let match = config.mode == .automatic ? matchingRule() : nil
        if match != reason { reason = match }
        let wanted = !config.routes.domains.isEmpty && (config.mode == .on || match != nil)
        guard wanted != isWanted else {
            if !wanted { status = config.mode == .automatic ? .waiting : .off }
            return
        }
        isWanted = wanted
        enqueue { wanted ? await self.turnOn() : await self.turnOff() }
    }

    /// The name of the first rule that applies.
    private func matchingRule() -> String? {
        let running = runningApps()
        if let app = config.rules.apps.first(where: running.contains) { return Self.appName(app) }
        if let network, config.rules.networks.contains(network) { return network }
        if let hours = config.rules.hours {
            let time = Calendar.current.dateComponents([.hour, .minute], from: now())
            if hours.contains((time.hour ?? 0) * 60 + (time.minute ?? 0)) { return localized("Time of Day") }
        }
        return nil
    }

    /// A look every half minute, and only when a time is set.
    private func watchTheClock() {
        let needed = config.mode == .automatic && config.rules.hours != nil
        guard needed != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard needed else { return }
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluate() }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func configChanged(from old: BlockedSitesConfig) {
        if config.mode != .off, config.lastMode != config.mode { config.lastMode = config.mode }
        if let data = try? JSONEncoder().encode(config) { defaults.set(data, forKey: PreferenceKeys.blockedSites) }
        if config.routes != old.routes, isWanted, !config.routes.domains.isEmpty {
            proxy.setRoutes(config.routes)
            // Apps keep the script they have until its address changes.
            if config.routes.domains != old.routes.domains { enqueue { await self.pointSystemHere() } }
        }
        evaluate()
    }

    private func appsChanged() {
        if relaunched.contains(where: \.isTerminated) {
            relaunched.removeAll(where: \.isTerminated)
            if !isProxyNeeded { proxy.stop() }
        }
        if config.mode == .automatic { evaluate() }
    }

    /// Called by `monitor`; tests call it themselves.
    func networkSettingsChanged() {
        guard isWanted else { return }
        // Another proxy came or went, or another connection is in use now.
        enqueue {
            await SecureLookup.shared.forget()
            await self.turnOn()
        }
    }

    private func restart() {
        guard isWanted else { return }
        enqueue { await self.turnOn() }
    }

    // MARK: On and off

    /// One change at a time, in order.
    private func enqueue(_ change: @escaping @MainActor () async -> Void) {
        let previous = work
        work = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            await change()
        }
    }

    private func turnOn() async {
        guard isWanted else { return }
        let system = system
        if let other = await Task.detached(operation: { system.otherProxy() }).value {
            await Task.detached { system.turnOff() }.value
            // The other proxy doesn't see what relaunched apps do.
            if relaunching == 0, relaunched.isEmpty { proxy.stop() }
            pointedAt = nil
            if isWanted { status = .paused(otherProxy: other) }
            return
        }
        if status != .on { status = .starting }
        proxy.setRoutes(config.routes)
        do {
            try await proxy.start()
        } catch {
            return await giveUp()
        }
        await pointSystemHere()
    }

    /// The script's address, the connections it was set for, and the ones that
    /// took it.
    private var pointedAt: (address: URL, connections: [String], accepted: [String])?
    private var scriptVersion = 0
    /// When it was last set again after someone else had switched it off.
    private var setAgain: [Date] = []

    private func pointSystemHere() async {
        guard isWanted, let script = proxy.scriptURL else { return }
        let domains = config.routes.domains
        let system = system
        let connections = await Task.detached { system.connections() }.value
        guard isWanted else { return }
        // Everything stays ready for when there is a network again.
        guard !connections.isEmpty else { return status = .offline }
        if lastDomains != domains { scriptVersion += 1; lastDomains = domains }
        let address = script.appending(queryItems: [URLQueryItem(name: "v", value: String(scriptVersion))])
        if let pointedAt, pointedAt.address == address, pointedAt.connections == connections {
            // Setting it again would only report another change.
            let isStillOn = await Task.detached { system.isOn(address, for: pointedAt.accepted) }.value
            guard isWanted else { return }
            if isStillOn { return status = .on }
            // Someone else switched it off, as some VPNs do when they connect.
            // Not over and over, though, against something that insists.
            setAgain.removeAll { now().timeIntervalSince($0) > 60 }
            guard setAgain.count < 3 else { return status = .failed }
            setAgain.append(now())
        }
        let accepted = await Task.detached { system.turnOn(address) }.value
        guard isWanted else { return }
        guard !accepted.isEmpty else { return await giveUp() }
        pointedAt = (address, connections, accepted)
        status = .on
    }

    private func giveUp() async {
        let system = system
        await Task.detached { system.turnOff() }.value
        stopProxyUnlessNeeded()
        pointedAt = nil
        if isWanted { status = .failed }
    }

    private var lastDomains: [String] = []

    private func turnOff() async {
        guard !isWanted else { return }
        let system = system
        await Task.detached { system.turnOff() }.value
        pointedAt = nil
        guard !isWanted else { return }
        stopProxyUnlessNeeded()
        status = config.mode == .automatic ? .waiting : .off
    }

    private func stopProxyUnlessNeeded() {
        // While turned on but unable to run, only those apps need it either.
        relaunching > 0 || !relaunched.isEmpty ? proxy.setRoutes(SiteRoutes()) : proxy.stop()
    }

    // MARK: Apps that go their own way

    /// Some apps, such as Discord's updater, ignore macOS's proxy setting and
    /// only follow one they are started with. This quits such an app and opens
    /// it with one; nothing else on the Mac is affected.
    func relaunch(_ app: String) async {
        guard let location = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return }
        if !config.rules.apps.contains(app) { config.rules.apps.append(app) }
        if config.mode == .off { config.mode = .automatic }
        relaunching += 1
        defer {
            relaunching -= 1
            if !isProxyNeeded { proxy.stop() }
        }
        guard (try? await proxy.start()) != nil, let port = proxy.port else { return }
        proxy.setRoutes(config.routes)

        let running = NSRunningApplication.runningApplications(withBundleIdentifier: app)
        running.forEach { $0.terminate() }
        for _ in 0..<40 where running.contains(where: { !$0.isTerminated }) { try? await Task.sleep(for: .milliseconds(250)) }
        // Asking to save something, for example. Then it stays as it is.
        guard running.allSatisfy(\.isTerminated) else { return }

        let options = NSWorkspace.OpenConfiguration()
        options.environment = Self.environment(port: port)
        if let opened = try? await NSWorkspace.shared.openApplication(at: location, configuration: options), !opened.isTerminated {
            relaunched.append(opened)
        }
    }

    static func environment(port: UInt16) -> [String: String] {
        let address = "http://127.0.0.1:\(port)"
        return ["HTTPS_PROXY": address, "https_proxy": address, "HTTP_PROXY": address, "http_proxy": address,
                "NO_PROXY": "localhost,127.0.0.1", "no_proxy": "localhost,127.0.0.1"]
    }

    static func appName(_ app: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: app)
            .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? app
    }
}
