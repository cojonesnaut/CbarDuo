import SwiftUI

/// The popover's Network tab, laid out like DuoBar's network page: the
/// current rate, the speeds and the apps behind them, connection details and a
/// link to Network settings.
struct NetworkDetailView: View {
    @ObservedObject var statusStore: SystemStatusStore
    let onOpenNetworkSettings: () -> Void

    @ObservedObject private var traffic = NetworkTrafficMonitor.shared
    @ObservedObject private var blockedSites = BlockedSites.shared
    @AppStorage(PreferenceKeys.networkSpeedInBits) private var inBits = false

    var body: some View {
        let network = statusStore.status.network
        let speed = (network.isConnected ? traffic.rate : nil) ?? .zero
        VStack(spacing: PopoverStyle.spacing) {
            card(network, speed)
            PopoverFooterButton(
                title: localized("Network Settings…"),
                symbol: "gearshape",
                action: onOpenNetworkSettings
            )
            .padding(.top, 2)
        }
        .onAppear { traffic.viewAppeared() }
        .onDisappear { traffic.viewDisappeared() }
    }

    private func card(_ network: NetworkStatus, _ speed: NetworkSpeed) -> some View {
        PopoverCard(
            title: localized("Network"),
            symbol: "network",
            value: NetworkRateFormatter.rate(speed.downloadBytesPerSecond + speed.uploadBytesPerSecond, inBits: inBits)
        ) {
            if blockedSites.config.lastMode != nil {
                BlockedSitesRow()
                PopoverDivider()
            }

            speeds(speed)
            PopoverDivider()
            appsUsingNetwork
            PopoverDivider()
            session
            PopoverDivider()

            VStack(spacing: 0) {
                infoRow(localized("Connection"), connectionText(network))
                if network.isConnected, network.transport == .wifi, let ssid = network.ssid {
                    infoRow(localized("Network Name"), ssid)
                }
                infoRow(localized("IP Address"), network.isConnected ? (displayedIPAddress ?? "–") : "–")
            }
        }
    }

    /// Marketing captures show a placeholder instead of the Mac's real address.
    private var displayedIPAddress: String? {
        #if DEBUG
        if MarketingCaptureMode.isEnabled { return "192.168.1.20" }
        #endif
        return traffic.ipAddress
    }

    // MARK: Speeds

    private func speeds(_ speed: NetworkSpeed) -> some View {
        HStack(spacing: 12) {
            speedColumn(localized("Download"), symbol: "arrow.down", color: .accentColor, speed.downloadBytesPerSecond)
            PopoverColor.divider.frame(width: 1, height: 28)
            speedColumn(localized("Upload"), symbol: "arrow.up", color: .green, speed.uploadBytesPerSecond)
            Button { inBits.toggle() } label: {
                Text(localized(inBits ? "b/s" : "B/s"))
                    .font(PopoverFont.value)
                    .foregroundStyle(PopoverColor.secondary)
                    .padding(.horizontal, 7)
                    .frame(minHeight: 22)
                    .background(SettingsGlass.wash, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help(localized(inBits ? "Show speeds in bytes" : "Show speeds in bits"))
            .accessibilityLabel(localized(inBits ? "Show speeds in bytes" : "Show speeds in bits"))
        }
    }

    private func speedColumn(_ title: String, symbol: String, color: Color, _ value: Double) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 1) {
                Text(NetworkRateFormatter.rate(value, inBits: inBits))
                    .font(PopoverFont.title)
                    .monospacedDigit()
                Text(title)
                    .font(PopoverFont.detail)
                    .foregroundStyle(PopoverColor.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Apps

    private var appsUsingNetwork: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(localized("Apps using network"))
                .font(PopoverFont.subheading)
                .foregroundStyle(PopoverColor.tertiary)
            if let apps = traffic.apps, !apps.isEmpty {
                ForEach(apps) { app in appRow(app) }
            } else {
                Text(traffic.apps == nil ? localized("Calculating…") : localized("No apps using the network"))
                    .font(PopoverFont.row)
                    .foregroundStyle(PopoverColor.tertiary)
                    .frame(height: 20)
            }
        }
    }

    private func appRow(_ app: AppTraffic) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: ProcessIcon.icon(for: app.pid))
                .resizable()
                .frame(width: 14, height: 14)
            Text(app.name)
                .font(PopoverFont.row)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            transfer(NetworkRateFormatter.compact(app.speed.downloadBytesPerSecond, inBits: inBits),
                     NetworkRateFormatter.compact(app.speed.uploadBytesPerSecond, inBits: inBits))
        }
        .frame(height: 20)
        .help(app.name)
        .accessibilityElement(children: .combine)
    }

    private var session: some View {
        HStack(spacing: 8) {
            Text(localized("This session"))
                .font(PopoverFont.row)
                .foregroundStyle(PopoverColor.tertiary)
            Spacer(minLength: 8)
            transfer(NetworkRateFormatter.amount(traffic.session.received),
                     NetworkRateFormatter.amount(traffic.session.sent))
        }
        .frame(height: 24)
        .help(localized("Since CbarDuo started"))
        .accessibilityElement(children: .combine)
    }

    private func transfer(_ download: String, _ upload: String) -> some View {
        Text(verbatim: "↓\(download)  ↑\(upload)")
            .font(PopoverFont.value)
            .foregroundStyle(PopoverColor.secondary)
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .accessibilityLabel("\(localized("Download")) \(download), \(localized("Upload")) \(upload)")
    }

    // MARK: Connection

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(PopoverFont.row)
                .foregroundStyle(PopoverColor.tertiary)
            Spacer(minLength: 8)
            Text(value)
                .font(PopoverFont.value)
                .foregroundStyle(PopoverColor.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .frame(height: 24)
        .accessibilityElement(children: .combine)
    }

    private func connectionText(_ network: NetworkStatus) -> String {
        guard network.isAvailable else { return localized("Unavailable") }
        guard network.isConnected else {
            return network.isWiFiPoweredOn == false ? localized("Wi-Fi disabled") : localized("Not connected")
        }
        switch network.transport {
        case .wifi: return localized("Wi-Fi")
        case .ethernet: return localized("Ethernet")
        case .other: return network.interfaceName ?? localized("Connected")
        case .none: return localized("Not connected")
        }
    }
}
