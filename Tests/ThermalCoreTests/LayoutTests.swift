import AppKit
import XCTest
import ThermalCore
@testable import DrePilot

final class LayoutTests: XCTestCase {
    @MainActor func testStatusItemSeparatesQuickControlsFromCommands() {
        XCTAssertTrue(MenuBarItem.showsCommands(type: .rightMouseUp, modifiers: []))
        XCTAssertTrue(MenuBarItem.showsCommands(type: .leftMouseUp, modifiers: .control))
        XCTAssertFalse(MenuBarItem.showsCommands(type: .leftMouseUp, modifiers: []))
        XCTAssertFalse(MenuBarItem.showsCommands(type: .leftMouseUp, modifiers: .option))
        XCTAssertFalse(MenuBarItem.showsCommands(type: nil, modifiers: .control))
    }

    @MainActor func testQuickPanelStaysAnchoredAsContentAndDisplayChange() {
        // A secondary display above and to the left of the main one.
        let screen = NSRect(x: -1440, y: 900, width: 1440, height: 900)
        func panel(_ x: CGFloat, _ height: CGFloat) -> NSRect {
            let anchor = NSRect(x: x, y: 1774, width: 64, height: 22)
            return QuickPanel.placement(anchor: anchor, screen: screen,
                                        size: NSSize(width: HeaterMenu.width, height: height))
        }
        let eco = panel(-600, 147)
        XCTAssertEqual(eco.minX, -600)
        XCTAssertEqual(eco.maxY, 1769)
        XCTAssertEqual(panel(-600, 69).maxY, eco.maxY)
        XCTAssertEqual(panel(-110, 147).maxX, -46)
        XCTAssertEqual(panel(-64, 147).maxX, screen.maxX - 6)
        XCTAssertEqual(panel(screen.minX, 147).minX, screen.minX + 6)
    }

    func testMinimumUsesSingleColumnAndFitsSheets() {
        let compact = DrePilotLayout(window: DrePilotLayout.minimum)
        XCTAssertTrue(compact.stacked)
        XCTAssertTrue(compact.tight)
        XCTAssertTrue(compact.short)
        XCTAssertGreaterThanOrEqual(compact.contentWidth, 320)
        XCTAssertLessThan(compact.sheetWidth(460), compact.window.width)
    }

    func testDefaultKeepsTwoColumnsAndFitsSheets() {
        let standard = DrePilotLayout(window: DrePilotLayout.initial)
        XCTAssertFalse(standard.stacked)
        XCTAssertEqual(standard.sheetWidth(450), 450)
    }

    func testWindowShortcutsFollowDisplayedPageOrder() {
        XCTAssertEqual((1...4).compactMap(Page.numbered), [.controls, .history, .comfort, .device])
        XCTAssertNil(Page.numbered(0))
        XCTAssertNil(Page.numbered(5))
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
