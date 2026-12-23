import XCTest
@testable import CbarDuo

/// The licenses of the code CbarDuo includes require their notices in every
/// copy, so the app has to carry them.
final class LicenseNoticeTests: XCTestCase {
    private func text(_ name: String, _ ext: String?) throws -> String {
        let url = try XCTUnwrap(Bundle(for: AppDelegate.self).url(forResource: name, withExtension: ext), name)
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testAppCarriesItsLicense() throws {
        XCTAssertTrue(try text("LICENSE", nil).contains("Copyright (c) 2026 Mike Li"))
    }

    func testAppCarriesThirdPartyNotices() throws {
        let notices = try text("THIRD_PARTY_NOTICES", "md")
        XCTAssertTrue(notices.contains("Copyright (c) 2026 pantafive"))
        XCTAssertTrue(notices.contains("Copyright (c) 2026 Ali Akpoyraz"))
        XCTAssertTrue(notices.contains("Andy Matuschak"))
    }
}
