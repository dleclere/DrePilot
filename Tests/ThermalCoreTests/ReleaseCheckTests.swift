#if SWIFT_PACKAGE
import Foundation
import XCTest
@testable import DrePilot

final class ReleaseCheckTests: XCTestCase {
    private func fixture(_ tag: String, draft: Bool = false, prerelease: Bool = false) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "tag_name": tag, "draft": draft, "prerelease": prerelease,
            "html_url": "https://example.invalid/unsafe"
        ])
    }

    func testNumericComparisonAndOfficialDestination() throws {
        let result = try ReleaseCheck.evaluate(fixture("v1.10.0"), current: "1.9.9")
        XCTAssertEqual(result, .available(try XCTUnwrap(ReleaseVersion("1.10.0")),
            try XCTUnwrap(URL(string: "https://github.com/dleclere/DrePilot/releases/tag/v1.10.0"))))
        XCTAssertEqual(try ReleaseCheck.evaluate(fixture("v1.9.9"), current: "1.10.0"),
                       .current(try XCTUnwrap(ReleaseVersion("1.10.0"))))
        XCTAssertEqual(try ReleaseCheck.evaluate(fixture("v1.9.9"), current: "1.9.9"),
                       .current(try XCTUnwrap(ReleaseVersion("1.9.9"))))
    }

    func testRejectsMalformedTagsAndNonReleases() throws {
        for tag in ["1.2.3", "v1.2", "v01.2.3", "v1.2.3-beta", "v1.2.3/evil",
                    "v1.2.3?x", "v1.2.4294967296", "v１.2.3", "v1..3"] {
            XCTAssertThrowsError(try ReleaseCheck.evaluate(fixture(tag), current: "1.0.0"), tag)
        }
        XCTAssertThrowsError(try ReleaseCheck.evaluate(fixture("v2.0.0", draft: true), current: "1.0.0"))
        XCTAssertThrowsError(try ReleaseCheck.evaluate(fixture("v2.0.0", prerelease: true), current: "1.0.0"))
        XCTAssertThrowsError(try ReleaseCheck.evaluate(fixture("v2.0.0"), current: "unknown"))
    }

    func testRejectsInvalidAndOversizedResponses() throws {
        XCTAssertThrowsError(try ReleaseCheck.evaluate(Data("{}".utf8), current: "1.0.0"))
        XCTAssertThrowsError(try ReleaseCheck.evaluate(Data(repeating: 32, count: ReleaseCheck.maximumBytes + 1), current: "1.0.0"))
    }
}
#endif
