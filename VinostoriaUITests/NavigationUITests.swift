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
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label == %@", "ホーム")).firstMatch.exists)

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
    func testScanImportsPhotoFromSystemLibrary() throws {
        guard ProcessInfo.processInfo.environment["VINOSTORIA_SCAN_PICKER_TEST"] == "1" else {
            throw XCTSkip("Run on a disposable simulator seeded with one test image.")
        }

        let app = XCUIApplication()
        app.launchEnvironment["VINOSTORIA_GUEST_UI_TEST"] = "1"
        app.launch()
        app.buttons["tab.scan"].tap()

        let library = app.buttons["scan.library"]
        XCTAssertTrue(library.waitForExistence(timeout: 5))
        app.buttons["ラベル"].tap()
        XCTAssertEqual(app.staticTexts["screen.scan"].label, "ラベルを枠に合わせてください")
        library.tap()

        let fixture = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
        guard fixture.waitForExistence(timeout: 10) else {
            XCTFail("The system photo picker did not show an image on the disposable simulator.")
            return
        }
        fixture.tap()

        XCTAssertTrue(app.descendants(matching: .any)["scan.preview"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["scan.retake"].tap()
        XCTAssertTrue(library.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["screen.scan"].label, "ラベルを枠に合わせてください")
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
