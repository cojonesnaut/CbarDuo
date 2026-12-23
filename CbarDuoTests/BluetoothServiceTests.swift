import XCTest
@testable import CbarDuo

/// Until macOS's Bluetooth question is answered, nothing may touch
/// `IOBluetooth`: that stops the app, and with it the menu bar icon.
@MainActor
final class BluetoothServiceTests: XCTestCase {
    private var isUndecided = false
    private var reads = 0
    private var questions: [@MainActor () -> Void] = []
    private var statuses: [BluetoothStatus] = []

    private func makeService() -> BluetoothService {
        let service = BluetoothService(
            isUndecided: { [unowned self] in isUndecided },
            read: { [unowned self] in reads += 1; return BluetoothStatus(isAvailable: true, isPoweredOn: true) },
            ask: { [unowned self] in questions.append($0) }
        )
        service.onStatusChange = { [unowned self] in statuses.append($0) }
        return service
    }

    func testDecidedReadsAtOnceAndNeverAsks() {
        let service = makeService()
        service.start()
        service.requestAccess()
        XCTAssertEqual(statuses, [BluetoothStatus(isAvailable: true, isPoweredOn: true)])
        XCTAssertTrue(questions.isEmpty)
    }

    func testUndecidedStartsWithoutReadingOrAsking() {
        isUndecided = true
        let service = makeService()
        service.start()
        service.refresh()
        XCTAssertEqual(reads, 0)
        XCTAssertTrue(statuses.isEmpty)
        XCTAssertTrue(questions.isEmpty)
    }

    func testAsksOnceAndReadsAfterTheAnswer() throws {
        isUndecided = true
        let service = makeService()
        service.start()
        service.requestAccess()
        service.requestAccess()
        XCTAssertEqual(questions.count, 1)
        XCTAssertEqual(reads, 0)

        isUndecided = false
        try XCTUnwrap(questions.first)()
        XCTAssertEqual(statuses.count, 1)
    }

    /// macOS applies it when it opens the app; nothing else would notice if it
    /// went missing.
    func testAppAsksForSpaceEfficientMemory() {
        let environment = Bundle.main.object(forInfoDictionaryKey: "LSEnvironment") as? [String: String]
        XCTAssertEqual(environment?["MallocSpaceEfficient"], "1")
    }
}
