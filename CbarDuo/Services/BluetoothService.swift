import CoreBluetooth
import Foundation
import IOBluetooth

@MainActor
final class BluetoothService {
    var onStatusChange: ((BluetoothStatus) -> Void)?

    private let isUndecided: () -> Bool
    private let read: @MainActor () -> BluetoothStatus
    private let ask: @MainActor (@escaping @MainActor () -> Void) -> Void
    private var hasAsked = false
    private var observers: [NSObjectProtocol] = []

    init(
        isUndecided: @escaping () -> Bool = { CBCentralManager.authorization == .notDetermined },
        read: @escaping @MainActor () -> BluetoothStatus = { BluetoothService.readStatus() },
        ask: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void = { BluetoothPermission.shared.ask(then: $0) }
    ) {
        self.isUndecided = isUndecided
        self.read = read
        self.ask = ask
    }

    func start() {
        guard observers.isEmpty else { return }

        let center = NotificationCenter.default
        let names = [
            Notification.Name.IOBluetoothHostControllerPoweredOn,
            Notification.Name.IOBluetoothHostControllerPoweredOff
        ]

        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.refresh()
                }
            }
        }

        refresh()
    }

    /// Does nothing until the person has answered macOS's Bluetooth question:
    /// `IOBluetooth` would ask it by itself, and hold up the whole app until
    /// it is answered.
    func refresh() {
        guard !isUndecided() else { return }
        onStatusChange?(read())
    }

    /// Asks for Bluetooth if that hasn't been decided yet, without waiting for
    /// the answer. Called once the menu bar icon is up.
    func requestAccess() {
        guard isUndecided(), !hasAsked else { return }
        hasAsked = true
        ask { [weak self] in self?.refresh() }
    }

    private static func readStatus() -> BluetoothStatus {
        guard let controller = IOBluetoothHostController.default() else { return .unavailable }
        return BluetoothStatus(
            isAvailable: true,
            isPoweredOn: controller.powerState == kBluetoothHCIPowerStateON
        )
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }
}

/// Core Bluetooth asks the same question as `IOBluetooth`, but reports the
/// answer later instead of waiting for it.
@MainActor
final class BluetoothPermission: NSObject, CBCentralManagerDelegate {
    static let shared = BluetoothPermission()

    private var manager: CBCentralManager?
    private var onAnswer: (@MainActor () -> Void)?

    func ask(then onAnswer: @escaping @MainActor () -> Void) {
        self.onAnswer = onAnswer
        manager = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            guard CBCentralManager.authorization != .notDetermined else { return }
            onAnswer?()
            onAnswer = nil
            // Only needed for the question.
            manager = nil
        }
    }
}
