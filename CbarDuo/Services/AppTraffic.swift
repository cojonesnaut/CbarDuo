import Darwin
import Foundation

/// An app and how fast it is using the network.
struct AppTraffic: Identifiable, Equatable {
    let pid: pid_t
    let name: String
    let speed: NetworkSpeed
    var id: pid_t { pid }
}

/// The Mac's open connections and what each has carried, from macOS's own
/// `nettop`. One look takes about 10 ms, so it is only asked while its answer
/// is on screen.
enum ConnectionList {
    struct Connection: Equatable, Sendable {
        let pid: pid_t
        /// What `nettop` calls the process: macOS doesn't tell apps the names
        /// of its own services.
        var process = ""
        /// Protocol and both ends, e.g. "tcp4 192.168.1.20:60830<->1.2.3.4:443".
        let name: String
        let bytes: TrafficBytes
        /// Carries another app's traffic, which is counted there.
        var isRelay = false
    }

    static func current() async -> [Connection]? {
        await Task.detached(priority: .utility) {
            read().map { creditingApps(in: parse($0), own: getpid()) }
        }.value
    }

    private static func read() -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        // One look, as plain numbers, without looking up names.
        process.arguments = ["-L", "1", "-n", "-x", "-J", "bytes_in,bytes_out"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        // It never should, but one that hangs must not be waited for.
        let deadline = DispatchWorkItem { process.terminate() }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3, execute: deadline)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        deadline.cancel()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }

    /// Each process ("Google Chrome He.1234,…") is followed by its connections.
    static func parse(_ text: String) -> [Connection] {
        var pid: pid_t?
        var process = ""
        var connections: [Connection] = []
        for line in text.split(separator: "\n") {
            // Names can hold commas; the two numbers are always last.
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.count >= 4 else { continue }
            let name = fields.dropLast(3).joined(separator: ",")
            if name.contains("<->") {
                guard let pid else { continue }
                let bytes = TrafficBytes(received: UInt64(fields[fields.count - 3]) ?? 0, sent: UInt64(fields[fields.count - 2]) ?? 0)
                connections.append(Connection(pid: pid, process: process, name: name, bytes: bytes))
            } else {
                let dot = name.lastIndex(of: ".") ?? name.startIndex
                pid = pid_t(name[dot...].dropFirst())
                process = String(name[..<dot])
            }
        }
        return connections
    }

    /// Leaves out what stays on this Mac. Sites opened with Enable DPI go
    /// through CbarDuo: those count for the app that opened them, not for
    /// CbarDuo, and not twice. CbarDuo's end stays in the list as a relay: it
    /// can outlive the app's, and must not look new then.
    static func creditingApps(in connections: [Connection], own: pid_t) -> [Connection] {
        let mine = connections.filter { $0.pid == own && isLocal($0) }
        let listening = Set(mine.filter { $0.name.hasSuffix("<->*:*") }.map { ends(of: $0).0 })
        let isRelaying = mine.contains { !$0.name.hasSuffix("<->*:*") }
        return connections.compactMap { connection in
            var connection = connection
            connection.isRelay = connection.pid == own && isRelaying
            let isOwnProxy = connection.pid != own && listening.contains(ends(of: connection).1)
            return !isLocal(connection) || isOwnProxy ? connection : nil
        }
    }

    private static func ends(of connection: Connection) -> (Substring, Substring) {
        let address = connection.name.drop { $0 != " " }.dropFirst()
        guard let arrow = address.range(of: "<->") else { return (address, "") }
        return (address[..<arrow.lowerBound], address[arrow.upperBound...])
    }

    private static func isLocal(_ connection: Connection) -> Bool {
        let (near, far) = ends(of: connection)
        return [near, far].contains { $0.hasPrefix("127.") || $0.hasPrefix("::1.") }
    }
}

/// Compares one look at the connections with the one before.
struct AppTrafficMeter {
    private struct Key: Hashable {
        let pid: pid_t
        let name: String
    }

    private var last: (connections: [Key: TrafficBytes], time: TimeInterval)?
    /// Apps stay listed once seen, so the list doesn't jump with every pause.
    private var seen: [pid_t: (name: String, total: UInt64)] = [:]

    /// Busiest first; nil on the first look. `owner` gives the app a helper
    /// process belongs to.
    mutating func update(
        _ connections: [ConnectionList.Connection],
        at time: TimeInterval,
        owner: (pid_t) -> pid_t,
        name: (pid_t, String?) -> String
    ) -> [AppTraffic]? {
        var now: [Key: TrafficBytes] = [:]
        var relays: Set<Key> = []
        var processes: [pid_t: String] = [:]
        for connection in connections {
            let key = Key(pid: connection.pid, name: connection.name)
            now[key, default: TrafficBytes()] += connection.bytes
            if connection.isRelay { relays.insert(key) }
            processes[connection.pid] = connection.process
        }
        defer { last = (now, time) }
        guard let last, time > last.time else { return nil }

        var used: [pid_t: TrafficBytes] = [:]
        for (key, bytes) in now where !relays.contains(key) {
            // A connection that wasn't there before opened in the meantime.
            let more = bytes.since(last.connections[key] ?? TrafficBytes())
            guard more != TrafficBytes() else { continue }
            used[owner(key.pid), default: TrafficBytes()] += more
        }
        for (pid, bytes) in used {
            seen[pid, default: (name(pid, processes[pid]), 0)].total += bytes.sum
        }
        return seen.map { pid, app in
            AppTraffic(pid: pid, name: app.name, speed: (used[pid] ?? TrafficBytes()).speed(over: time - last.time))
        }
        .sorted { one, other in
            let speeds = (one.speed.total, other.speed.total)
            if speeds.0 != speeds.1 { return speeds.0 > speeds.1 }
            let totals = (seen[one.pid]?.total ?? 0, seen[other.pid]?.total ?? 0)
            return totals.0 != totals.1 ? totals.0 > totals.1 : one.pid < other.pid
        }
    }
}

extension NetworkSpeed {
    var total: Double { downloadBytesPerSecond + uploadBytesPerSecond }
}
