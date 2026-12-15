import XCTest
import ThermalCore
@testable import DrePilot

final class LayoutTests: XCTestCase {
    func testMinimumUsesSingleColumnAndFitsSheets() {
        let compact = DrePilotLayout(window: DrePilotLayout.minimum)
        XCTAssertTrue(compact.stacked)
        XCTAssertTrue(compact.tight)
        XCTAssertTrue(compact.short)
        XCTAssertTrue(compact.splitHeader(preview: false, multiple: false))
        XCTAssertGreaterThanOrEqual(compact.contentWidth, 320)
        XCTAssertLessThan(compact.sheetWidth(460), compact.window.width)
    }

    func testDefaultKeepsTwoColumnsAndFitsHeader() {
        let standard = DrePilotLayout(window: DrePilotLayout.initial)
        XCTAssertFalse(standard.stacked)
        XCTAssertFalse(standard.splitHeader(preview: true, multiple: false))
        XCTAssertFalse(standard.splitHeader(preview: false, multiple: false))
        XCTAssertEqual(standard.sheetWidth(450), 450)
        let middle = DrePilotLayout(window: CGSize(width: 745, height: 580))
        XCTAssertTrue(middle.splitHeader(preview: false, multiple: true))
    }

    func testContinuousResizeLeavesRoomForControls() {
        for width in stride(from: 360, through: 2400, by: 5) {
            let layout = DrePilotLayout(window: CGSize(width: width, height: 600))
            XCTAssertLessThanOrEqual(layout.contentWidth + layout.margin * 2, CGFloat(width) + 0.001)
            if !layout.stacked {
                XCTAssertGreaterThan(layout.contentWidth - layout.dialColumn - layout.gap, 350)
                for height in [250.0, 380.0, 600.0, 900.0] {
                    XCTAssertLessThanOrEqual(layout.dialDiameter(height: height) + 44, layout.dialColumn)
                }
            }
        }
    }

    func testWideLayoutsBoundTextAndScaleDial() {
        let wide = DrePilotLayout(window: CGSize(width: 1920, height: 1040))
        let regular = DrePilotLayout(window: DrePilotLayout.initial)
        XCTAssertTrue(wide.large)
        XCTAssertLessThan(wide.contentWidth, 1200)
        XCTAssertGreaterThan(wide.dialDiameter(height: 800), regular.dialDiameter(height: 480))
    }

    private final class SessionLookup: SessionStore {
        func read() throws -> Session? {
            XCTAssertFalse(Thread.isMainThread, "Reading a saved session must not block window resizing")
            return nil
        }
        func save(_ session: Session) throws { XCTFail("Unexpected save") }
        func clear() throws { XCTFail("Unexpected clear") }
    }

    @MainActor func testRestoreLeavesMainThreadFree() async {
        let model = Controller(storage: SessionLookup())
        await model.restore()
        XCTAssertFalse(model.restoring)
        XCTAssertFalse(model.signedIn)
        XCTAssertNil(model.warning)
    }
}
