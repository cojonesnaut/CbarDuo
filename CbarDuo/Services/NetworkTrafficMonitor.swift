import Combine
import Darwin
import Foundation

/// What the Network tab shows: the speed right now, the apps behind it, and how
/// much has gone through since CbarDuo started. All of it changes together,
/// every two seconds. While nobody is looking it only adds up the connection's
/// byte counters, on `HistoryClock`'s slow tick.
@MainActor
final class NetworkTrafficMonitor: ObservableObject {
    static let shared = NetworkTrafficMonitor()
    /// Rows in the list of apps.
    static let appLimit = 3
    /// Less than this in two seconds is only connections being kept open.
    private static let quietBytes: UInt64 = 4_000

    /// nil means "no reading yet" (offline, or just connected).
    @Published private(set) var rate: NetworkSpeed?
    @Published private(set) var session = TrafficBytes()
    /// The busiest apps first; nil until there are two readings to compare.
    @Published private(set) var apps: [AppTraffic]?
    @Published private(set) var ipAddress: String?

    private var isStarted = false
    private var interfaceName: String?
    private var meter = TrafficMeter()
    private var visibleViews = 0
    /// A closed popover keeps its content for a while, so a tab in it counts
    /// as visible longer than it is.
    private var isPopoverShown = false
    private var popoverObserver: AnyCancellable?
    private var following: Task<Void, Never>?
    var isFollowing: Bool { following != nil }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        HistoryClock.shared.subscribe { [weak self] _ in
            guard let self, !self.isFollowing else { return }
            self.sample()
        }
        popoverObserver = PopoverPresentationState.shared.$isShown.sink { [weak self] shown in
            self?.isPopoverShown = shown
            self?.followIfVisible()
        }
    }

    /// The interface whose traffic is measured; nil while offline.
    func setInterface(_ name: String?) {
        guard name != interfaceName else { return }
        // Whatever the old one carried since the last tick.
        sample()
        interfaceName = name
        meter.pause()
        sample()
        if isFollowing { publish() }
    }

    func viewAppeared() {
        visibleViews += 1
        if visibleViews == 1 { apps = nil }
        followIfVisible()
    }

    func viewDisappeared() {
        visibleViews = max(visibleViews - 1, 0)
        followIfVisible()
    }

    private func followIfVisible() {
        let isVisible = visibleViews > 0 && isPopoverShown
        guard isVisible != isFollowing else { return }
        if isVisible {
            publish()
            following = Task { [weak self] in await self?.follow() }
        } else {
            following?.cancel()
            following = nil
        }
    }

    private func sample() {
        meter.add(interfaceName.flatMap(TrafficBytes.init(interface:)), at: ProcessInfo.processInfo.systemUptime)
    }

    private func publish() {
        if rate != meter.rate { rate = meter.rate }
        if session != meter.total { session = meter.total }
        // Addresses change on DHCP renewals without an interface change.
        let address = interfaceName.flatMap(Self.ipv4Address(for:))
        if address != ipAddress { ipAddress = address }
    }

    private func follow() async {
        var meter = AppTrafficMeter()
        var before = self.meter.total
        var isQuiet = false
        var skipped = 0
        // The first look only gives something to compare with.
        if let connections = await ConnectionList.current() { update(&meter, with: connections) }
        try? await Task.sleep(for: .seconds(1))
        while !Task.isCancelled {
            // While next to nothing moves, a look would show the same again.
            sample()
            if isQuiet, skipped < 3, self.meter.total.since(before).sum < Self.quietBytes {
                skipped += 1
            } else {
                skipped = 0
                before = self.meter.total
                let connections = await ConnectionList.current()
                guard !Task.isCancelled else { return }
                if let connections, let found = update(&meter, with: connections) {
                    let shown = Array(found.prefix(Self.appLimit))
                    if shown != apps { apps = shown }
                    isQuiet = found.reduce(0) { $0 + $1.speed.total } < Double(Self.quietBytes) / 2
                }
            }
            publish()
            try? await Task.sleep(for: .seconds(2))
        }
    }

    @discardableResult
    private func update(_ meter: inout AppTrafficMeter, with connections: [ConnectionList.Connection]) -> [AppTraffic]? {
        meter.update(connections, at: ProcessInfo.processInfo.systemUptime,
                     owner: ResponsibleProcess.app(behind:),
                     name: { ResponsibleProcess.name(of: $0, fallback: $1) })
    }

    nonisolated static func ipv4Address(for name: String) -> String? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return nil }
        defer { freeifaddrs(head) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            let item = entry.pointee
            if let address = item.ifa_addr,
               address.pointee.sa_family == UInt8(AF_INET),
               String(cString: item.ifa_name) == name {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count),
                               nil, 0, NI_NUMERICHOST) == 0 {
                    return String(cString: host)
                }
            }
            cursor = item.ifa_next
        }
        return nil
    }
}

struct TrafficBytes: Equatable, Sendable {
    var received: UInt64 = 0
    var sent: UInt64 = 0
    var sum: UInt64 { received + sent }

    static func += (total: inout TrafficBytes, more: TrafficBytes) {
        total.received += more.received
        total.sent += more.sent
    }

    /// What was added since `earlier`. A counter that went back has started
    /// over; what it lost is not known, so that counts as nothing.
    func since(_ earlier: TrafficBytes) -> TrafficBytes {
        TrafficBytes(received: received > earlier.received ? received - earlier.received : 0,
                     sent: sent > earlier.sent ? sent - earlier.sent : 0)
    }

    func speed(over seconds: TimeInterval) -> NetworkSpeed {
        NetworkSpeed(downloadBytesPerSecond: Double(received) / seconds, uploadBytesPerSecond: Double(sent) / seconds)
    }
}

extension TrafficBytes {
    /// Everything an interface has carried. Asked for one interface, macOS
    /// gives exact numbers; its list of all of them starts over every 4 GB.
    init?(interface name: String) {
        let index = if_nametoindex(name)
        guard index > 0 else { return nil }
        var query = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(index), IFDATA_GENERAL]
        var data = ifmibdata()
        var size = MemoryLayout<ifmibdata>.size
        guard sysctl(&query, UInt32(query.count), &data, &size, nil, 0) == 0 else { return nil }
        self.init(received: data.ifmd_data.ifi_ibytes, sent: data.ifmd_data.ifi_obytes)
    }
}

/// Adds up an interface's counters, and works out the speed between readings.
struct TrafficMeter {
    /// Readings closer together than this say nothing about the speed.
    static let shortestGap: TimeInterval = 0.25

    private(set) var total = TrafficBytes()
    private(set) var rate: NetworkSpeed?
    private var last: (bytes: TrafficBytes, time: TimeInterval)?

    /// Another interface comes next: its counter has nothing to do with this one's.
    mutating func pause() {
        last = nil
        rate = nil
    }

    mutating func add(_ bytes: TrafficBytes?, at time: TimeInterval) {
        guard let bytes else { return pause() }
        guard let last else {
            self.last = (bytes, time)
            return
        }
        guard time - last.time >= Self.shortestGap else { return }
        let more = bytes.since(last.bytes)
        total += more
        rate = more.speed(over: time - last.time)
        self.last = (bytes, time)
    }
}

enum NetworkRateFormatter {
    /// "0 B/s", "640 KB/s", "2.4 MB/s", "1.25 GB/s", or the same in bits.
    static func rate(_ bytesPerSecond: Double, inBits: Bool = false) -> String {
        let (value, step) = scaled(bytesPerSecond, inBits: inBits)
        let units = inBits ? ["%@ b/s", "%@ Kb/s", "%@ Mb/s", "%@ Gb/s"] : ["%@ B/s", "%@ KB/s", "%@ MB/s", "%@ GB/s"]
        return localized(units[step], number(value, decimals: max(step - 1, 0)))
    }

    /// For lists, next to a unit shown elsewhere: "8B", "640K", "2.4M".
    static func compact(_ bytesPerSecond: Double, inBits: Bool = false) -> String {
        let (value, step) = scaled(bytesPerSecond, inBits: inBits)
        return number(value, decimals: step > 0 && value < 9.95 ? 1 : 0) + [inBits ? "b" : "B", "K", "M", "G"][step]
    }

    /// "809 KB", "27 MB", "1.25 GB".
    static func amount(_ bytes: UInt64) -> String {
        let (value, step) = scaled(Double(bytes), inBits: false)
        switch step {
        case 0: return localized("%@ KB", number(value / 1000, decimals: 0))
        case 1: return localized("%@ KB", number(value, decimals: 0))
        case 2: return localized("%@ MB", number(value, decimals: value < 9.95 ? 1 : 0))
        default: return localized("%@ GB", number(value, decimals: 2))
        }
    }

    /// The value in the largest unit that keeps it at 1 or more, up to giga.
    private static func scaled(_ bytes: Double, inBits: Bool) -> (value: Double, step: Int) {
        var value = max(0, bytes) * (inBits ? 8 : 1)
        var step = 0
        while value >= 999.5, step < 3 {
            value /= 1000
            step += 1
        }
        return (value, step)
    }

    private static func number(_ value: Double, decimals: Int) -> String {
        value.formatted(.number.precision(.fractionLength(decimals)).locale(AppLanguage.current.formatLocale))
    }
}
