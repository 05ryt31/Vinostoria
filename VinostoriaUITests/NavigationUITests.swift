import XCTest

final class NavigationUITests: XCTestCase {
    @MainActor
    func testTabNavigationAndScanDismissal() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.staticTexts["screen.home"].exists)

        for tab in ["worldMap", "encyclopedia", "myPage", "home", "worldMap"] {
            app.buttons["tab.\(tab)"].tap()
            XCTAssertTrue(app.staticTexts["screen.\(tab)"].waitForExistence(timeout: 3))
        }

        app.buttons["tab.scan"].tap()
        XCTAssertTrue(app.buttons["scan.close"].waitForExistence(timeout: 5))
        app.buttons["scan.close"].tap()
        XCTAssertTrue(app.staticTexts["screen.worldMap"].waitForExistence(timeout: 5))
    }
}
