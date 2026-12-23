import XCTest
@testable import CbarDuo

/// When blocked sites turn on and off, against a stand-in for macOS's setting.
@MainActor
final class BlockedSitesTests: XCTestCase {
    private final class Setting: SystemProxySetting, @unchecked Sendable {
        private let lock = NSLock()
        private var _other: String?
        private var _accepts = true
        private var _script: URL?
        private var _log: [String] = []
        private var _connections = ["Wi-Fi"]
        var delay: TimeInterval = 0
        var other: String? { get { lock.withLock { _other } } set { lock.withLock { _other = newValue } } }
        var accepts: Bool { get { lock.withLock { _accepts } } set { lock.withLock { _accepts = newValue } } }
        var script: URL? { lock.withLock { _script } }
        var log: [String] { lock.withLock { _log } }
        var network: [String] { get { lock.withLock { _connections } } set { lock.withLock { _connections = newValue } } }
        /// As if a VPN app or System Settings had done it.
        func switchOffFromOutside() { lock.withLock { _script = nil } }

        func otherProxy() -> String? { other }
        func connections() -> [String] { network }
        func isOn(_ script: URL, for connections: [String]) -> Bool { self.script == script }
        func turnOn(_ script: URL) -> [String] {
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            return lock.withLock { _log.append("on"); if _accepts { _script = script }; return _accepts ? _connections : [] }
        }
        func turnOff() { lock.withLock { _log.append("off"); _script = nil } }
    }

    private var setting: Setting!
    private var apps: Set<String> = []
    private var time = Date(timeIntervalSince1970: 0)
    private var defaults: UserDefaults!
    private var made: [BlockedSites] = []

    override func setUp() async throws {
        setting = Setting()
        defaults = UserDefaults(suiteName: "BlockedSitesTests")
        defaults.removePersistentDomain(forName: "BlockedSitesTests")
    }

    override func tearDown() async throws {
        made.forEach { $0.shutdown() }
        made = []
        defaults.removePersistentDomain(forName: "BlockedSitesTests")
    }

    private func make() -> BlockedSites {
        let sites = BlockedSites(defaults: defaults, system: setting, runningApps: { [unowned self] in apps }, now: { [unowned self] in time })
        sites.start()
        made.append(sites)
        return sites
    }

    private func wait(_ what: String, line: UInt = #line, until done: () -> Bool) async throws {
        for _ in 0..<150 where !done() { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(done(), what, line: line)
    }

    private func answers(_ url: URL) async -> String? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        configuration.timeoutIntervalForRequest = 2
        return (try? await URLSession(configuration: configuration).data(from: url)).flatMap { String(data: $0.0, encoding: .utf8) }
    }

    func testOffByDefaultAndTouchesNothingButLeftovers() async throws {
        let sites = make()
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(sites.status, .off)
        XCTAssertEqual(setting.log, ["off"], "only what a crash may have left")
        XCTAssertNil(sites.config.lastMode)
    }

    func testOnAnswersBeforeTheSystemIsPointedHereAndOffReversesIt() async throws {
        let sites = make()
        sites.config.mode = .on
        try await wait("on") { sites.status == .on }
        let script = try XCTUnwrap(setting.script)
        let answer = await answers(script)
        XCTAssertTrue(answer?.contains("discord.com") == true)

        sites.config.mode = .off
        try await wait("off") { sites.status == .off && setting.script == nil }
        let gone = await answers(script)
        XCTAssertNil(gone)
    }

    func testNewSiteGetsTheScriptANewAddress() async throws {
        let sites = make()
        sites.config.mode = .on
        try await wait("on") { sites.status == .on }
        let first = try XCTUnwrap(setting.script)
        sites.config.sites.append(try XCTUnwrap(BlockedSite(typed: "example.org")))
        try await wait("new address") { setting.script != nil && setting.script != first }
        let answer = await answers(try XCTUnwrap(setting.script))
        XCTAssertTrue(answer?.contains("example.org") == true)
        // The method is only used here, so macOS needn't hear about it.
        let count = setting.log.count
        sites.config.method = .random
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(setting.log.count, count)
    }

    func testStepsAsideForAnotherProxyAndNeverOverwritesIt() async throws {
        setting.other = "127.0.0.1:18080"
        let sites = make()
        sites.config.mode = .on
        try await wait("paused") { sites.status == .paused(otherProxy: "127.0.0.1:18080") }
        XCTAssertFalse(setting.log.contains("on"))
        XCTAssertNil(setting.script)
    }

    func testSetsItAgainWhenSomethingElseSwitchedItOff() async throws {
        let sites = make()
        sites.config.mode = .on
        try await wait("on") { sites.status == .on }
        let script = try XCTUnwrap(setting.script)
        setting.switchOffFromOutside()
        sites.networkSettingsChanged()
        try await wait("set again") { setting.script == script && sites.status == .on }
    }

    /// Against something that insists it gives up, and says so.
    func testDoesNotFightOverTheSetting() async throws {
        let sites = make()
        sites.config.mode = .on
        try await wait("on") { sites.status == .on }
        for _ in 0..<3 {
            setting.switchOffFromOutside()
            sites.networkSettingsChanged()
            try await wait("set again") { setting.script != nil }
        }
        setting.switchOffFromOutside()
        let count = setting.log.count
        for _ in 0..<5 { sites.networkSettingsChanged() }
        try await wait("gave up") { sites.status == .failed }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(setting.log.count, count)
        // A while later it is worth another try.
        time += 61
        sites.networkSettingsChanged()
        try await wait("on later") { sites.status == .on && setting.script != nil }
    }

    func testWaitsWithoutANetworkInsteadOfFailing() async throws {
        setting.network = []
        let sites = make()
        sites.config.mode = .on
        try await wait("offline") { sites.status == .offline }
        XCTAssertFalse(setting.log.contains("on"))
        setting.network = ["Wi-Fi"]
        sites.networkSettingsChanged()
        try await wait("on") { sites.status == .on }

        // Gone again for a moment: the same script goes on.
        let script = setting.script
        setting.network = []
        sites.networkSettingsChanged()
        try await wait("offline again") { sites.status == .offline }
        setting.network = ["Wi-Fi"]
        sites.networkSettingsChanged()
        try await wait("back") { sites.status == .on }
        XCTAssertEqual(setting.script, script)
        // Another connection gets it too.
        let count = setting.log.count
        setting.network = ["Ethernet", "Wi-Fi"]
        sites.networkSettingsChanged()
        try await wait("both") { setting.log.count == count + 1 && sites.status == .on }
    }

    func testRefusedSettingLeavesNothingBehind() async throws {
        setting.accepts = false
        let sites = make()
        sites.config.mode = .on
        try await wait("failed") { sites.status == .failed }
        XCTAssertEqual(setting.log.last, "off")
    }

    func testQuittingWhileTurningOnStillEndsOff() async throws {
        setting.delay = 0.3
        let sites = make()
        sites.config.mode = .on
        try await Task.sleep(for: .milliseconds(200))
        sites.shutdown()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(setting.script)
        XCTAssertEqual(setting.log.last, "off")
    }

    func testQuickSwitchingEndsWhereItWasLeft() async throws {
        let sites = make()
        for mode in [BlockedSitesConfig.Mode.on, .off, .on, .off, .on] { sites.config.mode = mode }
        try await wait("on") { sites.status == .on && setting.script != nil }
        for mode in [BlockedSitesConfig.Mode.off, .on, .off] { sites.config.mode = mode }
        try await wait("off") { sites.status == .off && setting.script == nil }
    }

    func testAutomaticFollowsAppsNetworksAndTime() async throws {
        let sites = make()
        sites.config.rules = BlockedSitesRules(apps: ["com.example.chat"], networks: ["Dorm"], hours: nil)
        sites.config.mode = .automatic
        try await wait("waiting") { sites.status == .waiting }

        apps = ["com.example.chat"]
        sites.network = "Home"
        try await wait("app") { sites.status == .on }
        XCTAssertEqual(sites.reason, "com.example.chat")

        apps = []
        sites.network = "Dorm"
        try await wait("network") { sites.reason == "Dorm" }
        XCTAssertEqual(sites.status, .on)

        sites.network = nil
        try await wait("waiting again") { sites.status == .waiting && setting.script == nil }

        time = Calendar.current.date(bySettingHour: 23, minute: 30, second: 0, of: Date())!
        sites.config.rules.hours = .init(from: 22 * 60, to: 60)
        try await wait("time") { sites.status == .on }
    }

    func testNoSitesMeansNothingToTurnOn() async throws {
        let sites = make()
        sites.config.sites = []
        sites.config.mode = .on
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(sites.status, .off)
        XCTAssertNil(setting.script)
    }

    func testChoicesAreKept() throws {
        let sites = make()
        sites.config.rules.networks = ["Dorm"]
        sites.config.mode = .automatic
        sites.config.mode = .off
        let again = BlockedSites(defaults: defaults, system: setting)
        XCTAssertEqual(again.config, sites.config)
        XCTAssertEqual(again.config.lastMode, .automatic)
    }

    func testSettingsFromAnotherVersionKeepWhatIsUnderstood() throws {
        let saved = #"{"mode":"on","method":"from-the-future","sites":[],"extra":1}"#
        let config = try JSONDecoder().decode(BlockedSitesConfig.self, from: Data(saved.utf8))
        XCTAssertEqual(config.mode, .on)
        XCTAssertEqual(config.method, .records)
        XCTAssertEqual(config.sites, [])
        XCTAssertEqual(config.rules, BlockedSitesRules())
    }

    func testHoursPastMidnight() {
        let night = BlockedSitesRules.Hours(from: 22 * 60, to: 60), day = BlockedSitesRules.Hours(from: 540, to: 1020)
        XCTAssertTrue(night.contains(23 * 60) && night.contains(0) && !night.contains(60) && !night.contains(720))
        XCTAssertTrue(day.contains(540) && !day.contains(1020))
    }

    func testTypedSites() {
        for (typed, host) in ["example.com": "example.com", " https://www.Example.com/a?b#c ": "example.com", "*.cdn.example.org": "cdn.example.org",
                              "https://örnek.com": "xn--rnek-4qa.com", "example.com:8443/x": "example.com"] {
            XCTAssertEqual(BlockedSite(typed: typed)?.domains, [host], typed)
        }
        // Nothing that could break out of the script, either.
        for bad in ["", "localhost", "two words.com", "1.2.3.4", "a..b", "\"];alert(1);//.com", "exa\"mple.com", "https://"] {
            XCTAssertNil(BlockedSite(typed: bad), bad)
        }
    }

    // MARK: macOS's setting

    func testRecognizesItsOwnScriptAndOthersProxies() {
        let ours = "http://127.0.0.1:50123/\(UUID().uuidString).pac?v=3"
        XCTAssertTrue(AutomaticProxySetting.isOurs(ours))
        for other in ["http://127.0.0.1:50123/proxy.pac", "http://wpad.example/\(UUID().uuidString).pac", ""] { XCTAssertFalse(AutomaticProxySetting.isOurs(other), other) }
        XCTAssertNil(AutomaticProxySetting.otherProxy(in: ["HTTPSEnable": 0, "HTTPSProxy": "127.0.0.1", "HTTPSPort": 18080]))
        XCTAssertNil(AutomaticProxySetting.otherProxy(in: ["ProxyAutoConfigEnable": 1, "ProxyAutoConfigURLString": ours]))
        XCTAssertEqual(AutomaticProxySetting.otherProxy(in: ["HTTPSEnable": 1, "HTTPSProxy": "127.0.0.1", "HTTPSPort": 18080]), "127.0.0.1:18080")
        XCTAssertEqual(AutomaticProxySetting.otherProxy(in: ["ProxyAutoConfigEnable": 1, "ProxyAutoConfigURLString": "http://wpad.example/a.pac"]), "wpad.example")
        XCTAssertEqual(AutomaticProxySetting.otherProxy(in: ["ProxyAutoDiscoveryEnable": 1]), "Auto Proxy Discovery")
    }

    func testReadsWhatNetworksetupSays() {
        XCTAssertEqual(AutomaticProxySetting.parse("URL: (null)\nEnabled: No\n"), .init(address: nil, isOn: false))
        XCTAssertEqual(AutomaticProxySetting.parse("URL: http://wpad.example/a.pac\nEnabled: Yes\n"), .init(address: "http://wpad.example/a.pac", isOn: true))
        XCTAssertEqual(DNSServer.parse("There aren't any DNS Servers set on Wi-Fi.\n"), [])
        XCTAssertEqual(DNSServer(addresses: DNSServer.parse("1.0.0.1\n1.1.1.1\n")), .cloudflare)
        XCTAssertEqual(DNSServer(addresses: []), .automatic)
        XCTAssertNil(DNSServer(addresses: ["192.0.2.1"]))
    }

    func testTurningOffWithNothingSavedChangesNothing() {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        AutomaticProxySetting(file: file).turnOff()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
}
