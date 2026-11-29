import XCTest

final class NavigationUITests: XCTestCase {
    @MainActor
    func testAppleButtonAppearsForSignedOutAccount() {
        let app = XCUIApplication()
        app.launchEnvironment["VINOSTORIA_GUEST_UI_TEST"] = "1"
        app.launch()

        app.buttons["tab.myPage"].tap()
        XCTAssertTrue(app.staticTexts["account.signedOut"].waitForExistence(timeout: 5))
        let appleButton = app.descendants(matching: .any)["auth.apple"].firstMatch
        XCTAssertTrue(appleButton.waitForExistence(timeout: 5), "The signed-out state did not render the Apple sign-in button.")
    }

    @MainActor
    func testTabNavigationAndScanDismissal() {
        let app = XCUIApplication()
        app.launchEnvironment["VINOSTORIA_GUEST_UI_TEST"] = "1"
        app.launch()

        XCTAssertTrue(app.staticTexts["screen.home"].exists)

        for tab in ["worldMap", "encyclopedia", "myPage", "home", "worldMap"] {
            app.buttons["tab.\(tab)"].tap()
            XCTAssertTrue(app.staticTexts["screen.\(tab)"].waitForExistence(timeout: 3))
            if tab == "myPage" {
                XCTAssertTrue(app.staticTexts["account.signedOut"].waitForExistence(timeout: 5))
            }
        }

        app.buttons["tab.scan"].tap()
        XCTAssertTrue(app.buttons["scan.close"].waitForExistence(timeout: 5))
        app.buttons["scan.close"].tap()
        XCTAssertTrue(app.staticTexts["screen.worldMap"].waitForExistence(timeout: 5))

        app.buttons["tab.myPage"].tap()
        XCTAssertTrue(app.staticTexts["account.guest"].waitForExistence(timeout: 5))
        let guestAppleButton = app.descendants(matching: .any)["auth.apple"].firstMatch
        XCTAssertTrue(guestAppleButton.waitForExistence(timeout: 5))
    }

    @MainActor
    func testLocalSupabaseGuestSurvivesRelaunch() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let url = environment["VINOSTORIA_LIVE_TEST_URL"],
              let key = environment["VINOSTORIA_LIVE_TEST_PUBLISHABLE_KEY"] else {
            throw XCTSkip("Set the local Supabase test URL and publishable key to run this check.")
        }

        let app = XCUIApplication()
        app.launchEnvironment["VINOSTORIA_SUPABASE_URL"] = url
        app.launchEnvironment["VINOSTORIA_SUPABASE_PUBLISHABLE_KEY"] = key

        for _ in 0..<2 {
            app.launch()
            XCTAssertTrue(app.staticTexts["screen.home"].waitForExistence(timeout: 5))
            app.buttons["tab.scan"].tap()
            XCTAssertTrue(app.buttons["scan.close"].waitForExistence(timeout: 10))
            app.terminate()
        }
    }
}
