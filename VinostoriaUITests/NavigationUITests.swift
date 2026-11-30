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
    func testImportedLabelOpensMatchingStoryCover() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["VINOSTORIA_IDENTIFICATION_UI_TEST"] == "1",
              let url = environment["VINOSTORIA_LIVE_TEST_URL"],
              let key = environment["VINOSTORIA_LIVE_TEST_PUBLISHABLE_KEY"] else {
            throw XCTSkip("Run on a simulator seeded with the Louis Jadot 2021 label and a local wine catalog.")
        }

        let app = XCUIApplication()
        app.launchEnvironment["VINOSTORIA_SUPABASE_URL"] = url
        app.launchEnvironment["VINOSTORIA_SUPABASE_PUBLISHABLE_KEY"] = key
        app.launch()

        openImportedLabel(in: app)

        XCTAssertTrue(app.staticTexts["scan.storyCover"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "ジャコバン")).firstMatch.exists)
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testImportedLabelCanContinueWhenCatalogIsUnavailable() throws {
        guard ProcessInfo.processInfo.environment["VINOSTORIA_IDENTIFICATION_UI_TEST"] == "1" else {
            throw XCTSkip("Run on a simulator seeded with the Louis Jadot 2021 label.")
        }

        let app = XCUIApplication()
        app.launchEnvironment["VINOSTORIA_GUEST_UI_TEST"] = "1"
        app.launch()

        openImportedLabel(in: app)

        XCTAssertTrue(app.staticTexts["scan.manualEntry"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["scan.backToCandidates"].exists)
        XCTAssertEqual(app.textFields["scan.vintage"].value as? String, "2021")
        let wineName = "Test Pinot"
        let wine = app.textFields["scan.wineName"]
        wine.tap()
        wine.typeText(wineName)
        let producer = app.textFields["scan.producer"]
        producer.tap()
        producer.typeText("Test Maison")
        XCTAssertEqual(wine.value as? String, wineName)
        XCTAssertEqual(producer.value as? String, "Test Maison")
        app.buttons["scan.confirmManual"].tap()

        XCTAssertTrue(app.staticTexts["scan.storyCover"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", wineName)).firstMatch.exists)
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testCandidateSelectionKeepsTheImportedPhotoOnTheStoryCover() throws {
        let app = try openCandidateReview()
        let candidates = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "scan.candidate."))
        let candidate = candidates.matching(NSPredicate(format: "label CONTAINS %@", "ジャコバン")).firstMatch
        XCTAssertTrue(candidate.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(candidates.count, 3)
        XCTAssertTrue(candidate.label.contains("ルイ・ジャド"))
        XCTAssertTrue(candidate.label.contains("2021"))
        XCTAssertFalse(candidate.label.contains("%"))

        candidate.tap()

        XCTAssertTrue(app.staticTexts["scan.storyCover"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "ジャコバン")).firstMatch.exists)
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testManualEntryCanReopenCandidatesAndKeepItsDraft() throws {
        let app = try openCandidateReview()
        let manual = app.buttons["scan.manual"]
        manual.tap()

        XCTAssertTrue(app.staticTexts["scan.manualEntry"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))
        let name = app.textFields["scan.wineName"]
        let producer = app.textFields["scan.producer"]
        let vintage = app.textFields["scan.vintage"]
        XCTAssertEqual(vintage.value as? String, "2021")
        name.tap()
        name.typeText("Test Pinot")
        producer.tap()
        producer.typeText("Test Maison")
        XCTAssertEqual(name.value as? String, "Test Pinot")
        XCTAssertEqual(producer.value as? String, "Test Maison")

        let back = app.buttons["scan.backToCandidates"]
        guard back.waitForExistence(timeout: 5) else {
            XCTFail("The manual form did not offer a return to its candidates.")
            return
        }
        back.tap()
        XCTAssertTrue(app.staticTexts["scan.candidates"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))
        manual.tap()

        XCTAssertTrue(app.staticTexts["scan.manualEntry"].waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Test Pinot")
        XCTAssertEqual(producer.value as? String, "Test Maison")
        XCTAssertEqual(vintage.value as? String, "2021")
        XCTAssertEqual(name.label, "ワイン名")
        XCTAssertEqual(producer.label, "生産者")
        XCTAssertEqual(vintage.label, "収穫年（任意）")
        app.buttons["scan.confirmManual"].tap()
        XCTAssertTrue(app.staticTexts["scan.storyCover"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Test Pinot")).firstMatch.exists)
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func openCandidateReview() throws -> XCUIApplication {
        let environment = ProcessInfo.processInfo.environment
        guard environment["VINOSTORIA_CANDIDATE_UI_TEST"] == "1",
              let url = environment["VINOSTORIA_LIVE_TEST_URL"],
              let key = environment["VINOSTORIA_LIVE_TEST_PUBLISHABLE_KEY"] else {
            throw XCTSkip("Seed a disposable simulator with a label showing only Louis Jadot and the year 2021, and use the local seeded catalog.")
        }

        let app = XCUIApplication()
        app.launchEnvironment["VINOSTORIA_SUPABASE_URL"] = url
        app.launchEnvironment["VINOSTORIA_SUPABASE_PUBLISHABLE_KEY"] = key
        app.launch()

        openImportedLabel(in: app)

        XCTAssertTrue(app.staticTexts["scan.candidates"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    private func openImportedLabel(in app: XCUIApplication) {
        app.buttons["tab.scan"].tap()
        let library = app.buttons["scan.library"]
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        library.tap()
        let fixture = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
        XCTAssertTrue(fixture.waitForExistence(timeout: 10))
        fixture.tap()
        let identify = app.buttons["scan.identify"]
        XCTAssertTrue(identify.waitForExistence(timeout: 10))
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))
        identify.tap()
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
