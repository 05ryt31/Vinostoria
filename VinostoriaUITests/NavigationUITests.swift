import XCTest

final class NavigationUITests: XCTestCase {
    @MainActor
    func testOnboardingCanStartTheFirstScan() {
        let app = freshOnboardingApplication()
        app.launch()

        advanceToWineSurvey(app)
        app.buttons["onboarding.frequency.occasional"].tap()
        app.buttons["onboarding.next"].tap()
        app.buttons["onboarding.scan"].tap()

        XCTAssertTrue(app.buttons["ageConfirmation.confirm"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["scan.close"].exists)
    }

    @MainActor
    func testOnboardingOpensScanDirectlyAfterAgeWasConfirmed() {
        let app = freshOnboardingApplication()
        app.launchArguments += ["-vinostoria.minimumAgeConfirmed", "YES"]
        app.launch()

        advanceToWineSurvey(app)
        app.buttons["onboarding.frequency.occasional"].tap()
        app.buttons["onboarding.next"].tap()
        app.buttons["onboarding.scan"].tap()

        XCTAssertTrue(app.buttons["scan.close"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["ageConfirmation.confirm"].exists)
    }

    @MainActor
    func testOnboardingCanBeCompletedWithoutStartingAScan() {
        let app = freshOnboardingApplication()
        app.launch()

        advanceToWineSurvey(app)
        app.buttons["onboarding.frequency.occasional"].tap()
        app.buttons["onboarding.next"].tap()
        app.buttons["onboarding.later"].tap()
        XCTAssertTrue(app.buttons["home.scan"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["ageConfirmation.confirm"].exists)

        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["home.scan"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["onboarding.next"].exists)
    }

    @MainActor
    func testOnboardingRequiresWineFrequencyBeforeAdvancingAndKeepsItWhenSwipingBack() {
        continueAfterFailure = false
        let app = freshOnboardingApplication()
        app.launch()

        let next = app.buttons["onboarding.next"]
        let progress = app.descendants(matching: .any)["onboarding.progress"].firstMatch
        let survey = app.staticTexts["あなたとワインの物語"]
        let features = app.staticTexts["Vinostoriaでできること"]
        let scan = app.buttons["onboarding.scan"]

        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        XCTAssertEqual(progress.value as? String, "1 / 4")
        XCTAssertFalse(app.buttons["onboarding.back"].exists)
        attachOnboardingScreenshot(app, name: "onboarding-welcome")
        app.swipeLeft()
        XCTAssertTrue(features.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(progress.value as? String, "2 / 4")
        attachOnboardingScreenshot(app, name: "onboarding-features")
        app.swipeLeft()
        XCTAssertTrue(survey.wait(for: \.isHittable, toEqual: true, timeout: 5))

        XCTAssertEqual(progress.value as? String, "3 / 4")
        XCTAssertFalse(next.isEnabled)
        XCTAssertEqual(app.textFields.count, 0, "The survey only asks about wine frequency.")
        XCTAssertFalse(app.buttons["スキップ"].exists)
        attachOnboardingScreenshot(app, name: "onboarding-survey")

        app.swipeLeft()
        XCTAssertTrue(survey.isHittable)
        XCTAssertFalse(scan.exists)
        app.swipeRight()
        XCTAssertTrue(features.isHittable)
        app.swipeLeft()
        XCTAssertTrue(survey.isHittable)
        XCTAssertFalse(next.isEnabled)

        let monthly = app.buttons["onboarding.frequency.monthly"]
        monthly.tap()
        XCTAssertTrue(monthly.isSelected)
        XCTAssertTrue(next.isEnabled)
        attachOnboardingScreenshot(app, name: "onboarding-survey-answered")
        app.swipeLeft()
        XCTAssertTrue(scan.waitForExistence(timeout: 5))
        XCTAssertEqual(progress.value as? String, "4 / 4")
        XCTAssertFalse(app.buttons["onboarding.back"].exists)
        attachOnboardingScreenshot(app, name: "onboarding-scan")
        app.swipeRight()
        XCTAssertTrue(monthly.waitForExistence(timeout: 5))
        XCTAssertTrue(monthly.isSelected)
        app.swipeRight()
        XCTAssertTrue(features.waitForExistence(timeout: 5))
        app.swipeLeft()
        XCTAssertTrue(monthly.waitForExistence(timeout: 5))
        XCTAssertTrue(monthly.isSelected)

        let rarely = app.buttons["onboarding.frequency.rarely"]
        rarely.tap()
        XCTAssertTrue(rarely.isSelected)
        XCTAssertFalse(monthly.isSelected)
    }

    @MainActor
    func testMyPageDisplayNameCanBeEditedAfterOnboardingAndRelaunch() {
        continueAfterFailure = false
        let app = freshOnboardingApplication()
        launchPastOnboarding(app)
        app.buttons["tab.myPage"].tap()
        let name = app.staticTexts["account.profileName"]
        XCTAssertTrue(name.wait(for: \.label, toEqual: "名前は未設定", timeout: 5))
        setMyPageDisplayName("Misa", in: app)

        app.terminate()
        app.launch()
        app.buttons["tab.myPage"].tap()
        XCTAssertTrue(name.wait(for: \.label, toEqual: "Misa", timeout: 5))

        app.buttons["account.editDisplayName"].tap()
        app.buttons["account.clearDisplayName"].tap()
        app.buttons["account.saveDisplayName"].tap()
        XCTAssertTrue(name.wait(for: \.label, toEqual: "名前は未設定", timeout: 5))
    }

    @MainActor
    private func setMyPageDisplayName(_ name: String, in app: XCUIApplication) {
        app.buttons["account.editDisplayName"].tap()
        let input = app.textFields["account.displayNameInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        input.typeText(name)
        XCTAssertEqual(input.value as? String, name)
        app.buttons["account.saveDisplayName"].tap()
        XCTAssertTrue(app.staticTexts["account.profileName"].wait(for: \.label, toEqual: name, timeout: 5))
    }

    @MainActor
    private func attachOnboardingScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func advanceToWineSurvey(_ app: XCUIApplication) {
        let next = app.buttons["onboarding.next"]
        next.tap()
        next.tap()
        XCTAssertTrue(app.staticTexts["あなたとワインの物語"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func freshOnboardingApplication() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["VINOSTORIA_GUEST_UI_TEST"] = "1"
        app.launchEnvironment["VINOSTORIA_AGE_UI_TEST_SUITE"] = "vinostoria.onboarding-ui-test.\(UUID().uuidString)"
        return app
    }

    @MainActor
    private func launchPastOnboarding(_ app: XCUIApplication) {
        app.launch()
        let next = app.buttons["onboarding.next"]
        if next.exists {
            advanceToWineSurvey(app)
            app.buttons["onboarding.frequency.occasional"].tap()
            next.tap()
            app.buttons["onboarding.later"].tap()
        }
    }

    @MainActor
    func testTabNavigationAndScanDismissal() {
        let app = applicationWithConfirmedAge()
        app.launchEnvironment["VINOSTORIA_GUEST_UI_TEST"] = "1"
        launchPastOnboarding(app)

        XCTAssertTrue(app.staticTexts["screen.home"].exists)
        XCTAssertEqual(app.buttons["tab.home"].label, "ホーム")
        XCTAssertEqual(app.buttons["tab.scan"].label, "スキャン")

        for tab in ["worldMap", "encyclopedia", "myPage", "home", "worldMap"] {
            app.buttons["tab.\(tab)"].tap()
            XCTAssertTrue(app.staticTexts["screen.\(tab)"].waitForExistence(timeout: 3))
            if tab == "myPage" {
                XCTAssertTrue(app.staticTexts["account.signedOut"].waitForExistence(timeout: 5))
                let appleButton = app.descendants(matching: .any)["auth.apple"].firstMatch
                XCTAssertTrue(appleButton.waitForExistence(timeout: 5), "The signed-out state did not render the Apple sign-in button.")
            }
        }

        app.buttons["tab.scan"].tap()
        XCTAssertTrue(app.buttons["scan.close"].waitForExistence(timeout: 5))
        app.buttons["scan.close"].tap()
        XCTAssertTrue(app.staticTexts["screen.worldMap"].waitForExistence(timeout: 5))

        app.buttons["tab.myPage"].tap()
        XCTAssertTrue(app.staticTexts["account.guest"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["account.profileName"].wait(for: \.label, toEqual: "ゲスト", timeout: 5))
        XCTAssertFalse(app.staticTexts["account.recordCount"].exists)
        XCTAssertTrue(app.buttons["account.editDisplayName"].exists)
        let ageVerification = app.descendants(matching: .any)["account.ageVerification"].firstMatch
        XCTAssertEqual(ageVerification.label, "年齢確認")
        XCTAssertEqual(ageVerification.value as? String, "確認済み")
        XCTAssertFalse(app.buttons["account.signOut"].exists)
        let guestAppleButton = app.descendants(matching: .any)["auth.apple"].firstMatch
        XCTAssertTrue(guestAppleButton.waitForExistence(timeout: 5))
    }

    @MainActor
    func testGuestCanDeleteTheirAccountFromMyPage() {
        continueAfterFailure = false
        let app = applicationWithConfirmedAge()
        app.launchEnvironment["VINOSTORIA_GUEST_UI_TEST"] = "1"
        launchPastOnboarding(app)

        app.buttons["tab.scan"].tap()
        XCTAssertTrue(app.buttons["scan.close"].waitForExistence(timeout: 5))
        app.buttons["scan.close"].tap()
        app.buttons["tab.myPage"].tap()
        XCTAssertTrue(app.staticTexts["account.guest"].waitForExistence(timeout: 5))

        let delete = app.buttons["account.delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        XCTAssertTrue(app.buttons["account.deletion.confirm"].waitForExistence(timeout: 5))
        app.buttons["キャンセル"].tap()
        XCTAssertTrue(app.buttons["account.deletion.confirm"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["account.guest"].exists, "Cancelling must keep the guest account.")

        delete.tap()
        app.buttons["account.deletion.confirm"].tap()
        XCTAssertTrue(app.staticTexts["account.deletion.finished"].waitForExistence(timeout: 5))
        app.buttons["閉じる"].tap()
        XCTAssertTrue(app.staticTexts["account.signedOut"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["account.delete"].exists)
    }

    @MainActor
    func testWineTermsAreReadableBeforeSigningInOrScanning() {
        let app = XCUIApplication()
        app.launchEnvironment["VINOSTORIA_GUEST_UI_TEST"] = "1"
        launchPastOnboarding(app)

        app.buttons["tab.encyclopedia"].tap()
        let guide = app.buttons["encyclopedia.wineTerms"]
        XCTAssertTrue(guide.waitForExistence(timeout: 5))
        guide.tap()

        XCTAssertTrue(app.staticTexts["テロワール"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["土地の気候や土、地形、ぶどうの育て方が合わさって、ワインにその土地らしさが生まれます。"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["wineTerms.source.terroir"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts["ヴィンテージ"].exists)
        XCTAssertTrue(app.staticTexts["ワインに使ったぶどうを収穫した年のことです。"].exists)

        app.buttons["tab.myPage"].tap()
        XCTAssertTrue(app.staticTexts["account.signedOut"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testFirstScanConfirmsAgeBeforeGuestAndPersistsOnThisDevice() {
        let app = XCUIApplication()
        app.launchEnvironment["VINOSTORIA_GUEST_UI_TEST"] = "1"
        app.launchEnvironment["VINOSTORIA_AGE_UI_TEST_SUITE"] = "vinostoria.age-ui-test.\(UUID().uuidString)"
        launchPastOnboarding(app)

        let homeScan = app.buttons["home.scan"]
        let tabScan = app.buttons["tab.scan"]
        let confirm = app.buttons["ageConfirmation.confirm"]
        let cancel = app.buttons["ageConfirmation.cancel"]
        let closeScanner = app.buttons["scan.close"]
        let ageStatus = app.descendants(matching: .any)["account.ageVerification"].firstMatch

        XCTAssertTrue(homeScan.waitForExistence(timeout: 5))
        homeScan.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertFalse(closeScanner.exists)
        XCTAssertTrue(app.staticTexts["20歳未満の方はご利用いただけません。"].exists)
        let initialPrompt = XCTAttachment(screenshot: app.screenshot())
        initialPrompt.name = "first-scan-age-confirmation"
        initialPrompt.lifetime = .keepAlways
        add(initialPrompt)
        cancel.tap()
        XCTAssertTrue(confirm.wait(for: \.exists, toEqual: false, timeout: 5))

        app.buttons["tab.myPage"].tap()
        XCTAssertTrue(app.staticTexts["account.signedOut"].waitForExistence(timeout: 5))
        XCTAssertEqual(ageStatus.value as? String, "未確認")

        tabScan.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(closeScanner.waitForExistence(timeout: 5))
        closeScanner.tap()
        XCTAssertTrue(app.staticTexts["account.guest"].waitForExistence(timeout: 5))
        XCTAssertEqual(ageStatus.value as? String, "確認済み")

        app.terminate()
        launchPastOnboarding(app)
        XCTAssertTrue(homeScan.waitForExistence(timeout: 5))
        homeScan.tap()
        XCTAssertTrue(closeScanner.waitForExistence(timeout: 5))
        XCTAssertFalse(confirm.exists)
    }

    @MainActor
    func testMyPageShowsMemberStatusAndSignsOut() {
        continueAfterFailure = false
        let app = freshOnboardingApplication()
        launchPastOnboarding(app)
        app.buttons["tab.myPage"].tap()
        setMyPageDisplayName("Local name", in: app)

        app.terminate()
        app.launchEnvironment["VINOSTORIA_GUEST_UI_TEST"] = nil
        app.launchEnvironment["VINOSTORIA_MEMBER_UI_TEST"] = "1"
        app.launch()

        app.buttons["tab.myPage"].tap()
        XCTAssertTrue(app.staticTexts["screen.myPage"].waitForExistence(timeout: 5))
        let memberStatus = app.staticTexts["account.member"]
        XCTAssertTrue(memberStatus.waitForExistence(timeout: 5))
        XCTAssertEqual(memberStatus.label, "Appleでサインイン済みです。")

        let profileName = app.staticTexts["account.profileName"]
        let recordCount = app.staticTexts["account.recordCount"]
        let editName = app.buttons["account.editDisplayName"]
        let input = app.textFields["account.displayNameInput"]
        let saveName = app.buttons["account.saveDisplayName"]
        XCTAssertTrue(recordCount.waitForExistence(timeout: 5))
        XCTAssertEqual(recordCount.label, "記録したワイン 0本")
        XCTAssertEqual(profileName.label, "名前は未設定")

        editName.tap()
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, "Local name")

        app.buttons["キャンセル"].tap()
        XCTAssertTrue(input.waitForNonExistence(timeout: 5))
        XCTAssertEqual(profileName.label, "名前は未設定")

        editName.tap()
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, "Local name")
        saveName.tap()
        XCTAssertTrue(profileName.wait(for: \.label, toEqual: "Local name", timeout: 5))

        editName.tap()
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        let clearName = app.buttons["account.clearDisplayName"]
        XCTAssertTrue(clearName.waitForExistence(timeout: 5))
        clearName.tap()
        input.tap()
        input.typeText("Misaki")
        saveName.tap()
        XCTAssertTrue(profileName.wait(for: \.label, toEqual: "Misaki", timeout: 5))

        XCTAssertTrue(editName.waitForExistence(timeout: 5))
        editName.tap()
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, "Misaki")
        XCTAssertTrue(clearName.waitForExistence(timeout: 5))
        clearName.tap()
        saveName.tap()
        XCTAssertTrue(profileName.wait(for: \.label, toEqual: "名前は未設定", timeout: 5))

        app.buttons["account.signOut"].tap()
        let confirmation = app.sheets.firstMatch.buttons["ログアウト"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.tap()

        XCTAssertTrue(app.staticTexts["account.signedOut"].waitForExistence(timeout: 5))
        XCTAssertFalse(memberStatus.exists)
        XCTAssertFalse(recordCount.exists)
        XCTAssertTrue(profileName.wait(for: \.label, toEqual: "Local name", timeout: 5))
        XCTAssertTrue(editName.exists)
        XCTAssertFalse(app.buttons["account.signOut"].exists)
        let appleButton = app.descendants(matching: .any)["auth.apple"].firstMatch
        XCTAssertTrue(appleButton.waitForExistence(timeout: 5), "The signed-out state did not render the Apple sign-in button.")
    }

    @MainActor
    func testScanImportsPhotoFromSystemLibrary() throws {
        guard ProcessInfo.processInfo.environment["VINOSTORIA_SCAN_PICKER_TEST"] == "1" else {
            throw XCTSkip("Run on a disposable simulator seeded with one test image.")
        }

        let app = applicationWithConfirmedAge()
        app.launchEnvironment["VINOSTORIA_GUEST_UI_TEST"] = "1"
        launchPastOnboarding(app)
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

        let app = applicationWithConfirmedAge()
        app.launchEnvironment["VINOSTORIA_SUPABASE_URL"] = url
        app.launchEnvironment["VINOSTORIA_SUPABASE_PUBLISHABLE_KEY"] = key
        launchPastOnboarding(app)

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

        let app = applicationWithConfirmedAge()
        app.launchEnvironment["VINOSTORIA_GUEST_UI_TEST"] = "1"
        launchPastOnboarding(app)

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
        assertText("Test Maison", in: producer)
        app.buttons["scan.confirmManual"].tap()

        XCTAssertTrue(app.staticTexts["scan.storyCover"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", wineName)).firstMatch.exists)
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testManualDraftsStaySeparateAndCanContinueToTastingWithoutAStory() {
        let app = openCandidateReview()
        let manual = app.buttons["scan.manual"]
        manual.tap()

        XCTAssertTrue(app.staticTexts["scan.manualEntry"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))
        assertCloseOnRight(in: app)
        let name = app.textFields["scan.wineName"]
        let producer = app.textFields["scan.producer"]
        let vintage = app.textFields["scan.vintage"]
        assertText("2021", in: vintage)
        enter("Test Pinot", in: name)
        enter("Test Maison", in: producer)

        let back = app.buttons["scan.backToCandidates"]
        guard back.waitForExistence(timeout: 5) else {
            XCTFail("The manual form did not offer a return to its candidates.")
            return
        }
        XCTAssertLessThan(back.frame.midX, app.frame.midX)
        back.tap()
        XCTAssertTrue(app.staticTexts["scan.candidates"].waitForExistence(timeout: 5))
        assertCloseOnRight(in: app)
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))

        let differentVintage = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
            "scan.candidate.", "ラフォーレ"
        )).firstMatch
        XCTAssertTrue(differentVintage.waitForExistence(timeout: 5))
        XCTAssertTrue(differentVintage.label.contains("2020"))
        differentVintage.tap()
        XCTAssertTrue(app.staticTexts["scan.confirmVintage"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.images["scan.preview"].exists)
        XCTAssertFalse(name.exists)
        XCTAssertFalse(producer.exists)
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5))
        XCTAssertEqual(wheel.value as? String, "2021年")
        XCTAssertTrue(app.buttons["scan.unknownVintage"].exists)
        XCTAssertTrue(app.buttons["scan.confirmNonVintage"].exists)
        back.tap()

        XCTAssertTrue(manual.waitForExistence(timeout: 5))
        manual.tap()

        XCTAssertTrue(app.staticTexts["scan.manualEntry"].waitForExistence(timeout: 5))
        assertText("Test Pinot", in: name)
        assertText("Test Maison", in: producer)
        assertText("2021", in: vintage)
        XCTAssertEqual(name.label, "ワイン名")
        XCTAssertEqual(producer.label, "生産者")
        XCTAssertEqual(vintage.label, "収穫年（任意）")
        app.buttons["scan.confirmManual"].tap()
        XCTAssertTrue(app.staticTexts["scan.storyCover"].waitForExistence(timeout: 5))
        let enteredWine = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Test Pinot")).firstMatch
        XCTAssertTrue(enteredWine.exists)
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))

        XCTAssertTrue(app.staticTexts["story.unavailable"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["story.read"].exists)
        app.buttons["story.taste"].tap()
        XCTAssertTrue(app.staticTexts["scan.tasting"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["story.tastingFocus"].exists)
        XCTAssertTrue(enteredWine.exists)

        app.buttons["scan.beginRecord"].tap()
        let save = app.buttons["record.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        app.buttons["4つ星"].tap()
        if !save.isHittable { app.swipeUp() }
        save.tap()
        let appleButton = app.descendants(matching: .any)["auth.apple"].firstMatch
        XCTAssertTrue(appleButton.waitForExistence(timeout: 5))
        app.buttons["キャンセル"].tap()
        XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        XCTAssertFalse(app.staticTexts["record.saved"].exists)
    }

    @MainActor
    private func backFromAchievementDetail(in app: XCUIApplication) {
        let back = app.navigationBars.buttons.matching(NSPredicate(
            format: "identifier != %@", "achievements.close"
        )).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
    }

    @MainActor
    private func readAndVerifyScannedStory(in app: XCUIApplication) {
        let candidates = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "scan.candidate."))
        let candidate = candidates.matching(NSPredicate(format: "label CONTAINS %@", "2021年")).firstMatch
        XCTAssertTrue(candidate.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(candidates.count, 3)
        XCTAssertTrue(candidate.label.contains("ジャコバン"))
        XCTAssertTrue(candidate.label.contains("ルイ・ジャド"))
        XCTAssertFalse(candidate.label.contains("%"))
        candidate.tap()

        XCTAssertTrue(app.staticTexts["scan.storyCover"].waitForExistence(timeout: 5))
        assertCloseOnRight(in: app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "ジャコバン")).firstMatch.exists)
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["この1本の発見は3つ"].exists)
        app.buttons["story.read"].tap()

        assertStoryCard("grape", number: 1, source: "ぶどうの資料", in: app)
        let pager = app.scrollViews["story.pager"].firstMatch
        XCTAssertTrue(pager.exists)
        pager.swipeLeft()
        assertStoryCard("land", number: 2, source: "土地の資料", in: app)
        XCTAssertEqual(app.staticTexts["story.landMap"].label, "ブルゴーニュのある国")
        app.buttons["story.next"].tap()
        assertStoryCard("maker", number: 3, source: "造り手の資料", in: app)
        app.buttons["story.next"].tap()
        assertStoryCard("glass", number: 4, source: "味わいの資料", in: app)
        let focus = "最初の一口は、口に含んだときの軽さに注目。"
        XCTAssertEqual(app.staticTexts["story.tastingFocus"].label, focus)
        assertCloseOnRight(in: app)

        app.buttons["story.next"].tap()
        let summary = app.staticTexts["story.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertEqual(summary.label, "この1本の発見は3つ")
        XCTAssertEqual(app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "story.discovery.")
        ).count, 3)
        let viewAchievements = app.buttons["achievements.notice.open"]
        XCTAssertTrue(viewAchievements.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["物語のはじまり"].exists)
        viewAchievements.tap()
        let progress = app.descendants(matching: .any)["achievements.progress"].firstMatch
        XCTAssertTrue(progress.wait(for: \.label, toEqual: "全2個のうち1個を取得済み", timeout: 5))
        let firstBottle = app.buttons["achievements.badge.1"]
        XCTAssertTrue(firstBottle.waitForExistence(timeout: 5))
        XCTAssertTrue(firstBottle.label.contains("未取得"))
        firstBottle.tap()
        XCTAssertTrue(app.staticTexts["初めてワインを1本記録する"].waitForExistence(timeout: 5))
        backFromAchievementDetail(in: app)
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        app.buttons["achievements.close"].tap()
        XCTAssertTrue(app.staticTexts["story.summary"].waitForExistence(timeout: 5))
        app.buttons["story.taste"].tap()

        XCTAssertTrue(app.staticTexts["scan.tasting"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["story.tastingFocus"].label, focus)
        XCTAssertTrue(app.images["scan.preview"].exists)
        assertCloseOnRight(in: app)
    }

    @MainActor
    func testScannedStoryLeadsToTastingSaveRetryAndMap() {
        let app = openCandidateReview(recording: true, verifyEmptyMap: true)
        readAndVerifyScannedStory(in: app)
        let beginRecord = app.buttons["scan.beginRecord"]
        XCTAssertTrue(beginRecord.waitForExistence(timeout: 5))
        beginRecord.tap()
        assertCloseOnRight(in: app)
        XCTAssertTrue(app.images["scan.preview"].exists)
        let save = app.buttons["record.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled)
        app.buttons["4つ星"].tap()
        XCTAssertTrue(save.isEnabled)
        if !save.isHittable { app.swipeUp() }
        save.tap()

        let failure = app.alerts["記録を保存できませんでした"]
        XCTAssertTrue(failure.waitForExistence(timeout: 5))
        failure.buttons["閉じる"].tap()
        let back = app.buttons["record.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        let backToStory = app.buttons["scan.backToStory"]
        XCTAssertTrue(backToStory.waitForExistence(timeout: 5))
        backToStory.tap()
        assertStoryCard("glass", number: 4, source: "味わいの資料", in: app)
        app.buttons["story.next"].tap()
        XCTAssertTrue(app.staticTexts["story.summary"].waitForExistence(timeout: 5))
        app.buttons["story.taste"].tap()
        XCTAssertTrue(beginRecord.waitForExistence(timeout: 5))
        beginRecord.tap()
        XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        if !save.isHittable { app.swipeUp() }
        save.tap()
        XCTAssertTrue(app.staticTexts["record.saved"].waitForExistence(timeout: 5))
        let openCollection = app.buttons["achievements.celebration.open"]
        XCTAssertTrue(openCollection.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["achievements.celebration.close"].exists)
        openCollection.tap()
        let achievementProgress = app.descendants(matching: .any)["achievements.progress"].firstMatch
        XCTAssertTrue(achievementProgress.wait(for: \.label, toEqual: "全2個のうち2個を取得済み", timeout: 5))
        app.buttons["achievements.badge.1"].tap()
        let relatedRecord = app.buttons["achievements.detail.record"]
        XCTAssertTrue(relatedRecord.waitForExistence(timeout: 5))
        relatedRecord.tap()
        XCTAssertTrue(app.staticTexts["record.detailName"].waitForExistence(timeout: 5))
        backFromAchievementDetail(in: app)
        backFromAchievementDetail(in: app)
        app.buttons["achievements.close"].tap()
        XCTAssertTrue(app.images["scan.preview"].exists)
        assertCloseOnRight(in: app)
        XCTAssertTrue(app.staticTexts["discovery.firstRecord"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["最初の一本"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["物語のはじまり"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["discovery.newCountry"].label, "フランス")
        XCTAssertEqual(app.staticTexts["discovery.newRegion"].label, "ブルゴーニュ")
        let discoveryMap = app.buttons["discovery.map"]
        if !discoveryMap.isHittable { app.swipeUp() }
        XCTAssertTrue(discoveryMap.wait(for: \.isHittable, toEqual: true, timeout: 5))
        discoveryMap.tap()
        XCTAssertTrue(app.staticTexts["screen.worldMap"].waitForExistence(timeout: 5))
        let france = app.buttons["map.country.FR"]
        XCTAssertTrue(france.waitForExistence(timeout: 5))
        let zoom = app.buttons["map.zoom"]
        XCTAssertTrue(zoom.waitForExistence(timeout: 5))
        zoom.tap()
        XCTAssertTrue(zoom.label.contains("全体へ"))
        let worldMarker = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "map.marker.", "ブルゴーニュ"
        )).firstMatch
        XCTAssertTrue(worldMarker.waitForExistence(timeout: 5))
        zoom.tap()
        XCTAssertTrue(zoom.label.contains("拡大"))
        france.tap()
        let listedSubregion = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "map.region.", "シャブリ"
        )).firstMatch
        XCTAssertTrue(listedSubregion.waitForExistence(timeout: 5))
        let burgundy = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "map.region.")).firstMatch
        XCTAssertTrue(burgundy.waitForExistence(timeout: 5))
        XCTAssertTrue(burgundy.label.contains("ブルゴーニュ"))
        burgundy.tap()
        let bottle = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "map.record.")).firstMatch
        XCTAssertTrue(bottle.waitForExistence(timeout: 5))
        app.buttons["tab.myPage"].tap()
        XCTAssertTrue(app.staticTexts["screen.myPage"].waitForExistence(timeout: 5))
        app.buttons["tab.worldMap"].tap()
        XCTAssertTrue(bottle.waitForExistence(timeout: 5))
        let recordID = bottle.identifier
        let subregionMarker = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "map.marker.", "シャブリ"
        )).firstMatch
        XCTAssertTrue(subregionMarker.waitForExistence(timeout: 5))
        subregionMarker.tap()
        XCTAssertTrue(app.navigationBars["シャブリ"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons[recordID].waitForExistence(timeout: 5))
        app.navigationBars["シャブリ"].buttons.firstMatch.tap()
        let burgundyBar = app.navigationBars["ブルゴーニュ"]
        XCTAssertTrue(burgundyBar.waitForExistence(timeout: 5))
        burgundyBar.buttons.firstMatch.tap()
        XCTAssertTrue(listedSubregion.waitForExistence(timeout: 5))
        listedSubregion.tap()
        XCTAssertTrue(app.navigationBars["シャブリ"].waitForExistence(timeout: 5))
        let listedBottle = app.buttons[recordID]
        XCTAssertTrue(listedBottle.waitForExistence(timeout: 5))
        listedBottle.tap()
        XCTAssertTrue(app.staticTexts["record.detailName"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.images["record.photo"].waitForExistence(timeout: 5))

        app.buttons["tab.encyclopedia"].tap()
        let grapeGuide = app.buttons["encyclopedia.grapeGuide"]
        XCTAssertTrue(grapeGuide.waitForExistence(timeout: 5))
        grapeGuide.tap()
        let progress = app.staticTexts["grapeGuide.progress"]
        XCTAssertTrue(progress.wait(for: \.label, toEqual: "2品種のうち1品種を発見", timeout: 5))
        let pinotNoir = app.buttons["grapeGuide.pinot-noir"]
        XCTAssertTrue(pinotNoir.waitForExistence(timeout: 5))
        pinotNoir.tap()
        XCTAssertTrue(app.staticTexts["Pinot Noir"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["発見済み"].exists)
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["tab.home"].tap()
        let latest = app.buttons["home.latestStory"]
        XCTAssertTrue(latest.waitForExistence(timeout: 5))
        app.buttons["tab.myPage"].tap()
        let logOut = app.buttons["account.signOut"]
        XCTAssertTrue(logOut.waitForExistence(timeout: 5))
        logOut.tap()
        let confirmation = app.sheets.firstMatch.buttons["ログアウト"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.tap()
        XCTAssertTrue(app.staticTexts["account.signedOut"].waitForExistence(timeout: 5))
        app.buttons["tab.home"].tap()
        XCTAssertTrue(latest.wait(for: \.exists, toEqual: false, timeout: 5))
        app.buttons["tab.worldMap"].tap()
        XCTAssertTrue(app.staticTexts["map.empty"].waitForExistence(timeout: 5))
        XCTAssertFalse(france.exists)
        app.buttons["tab.encyclopedia"].tap()
        if grapeGuide.isHittable { grapeGuide.tap() }
        XCTAssertTrue(progress.wait(for: \.label, toEqual: "2品種のうち0品種を発見", timeout: 5))
    }

    @MainActor
    func testReturningTasterCanOpenAndFindTheNewRecordFromHome() {
        let app = openCandidateReview(recording: true, hasPreviousRecord: true, startAtHome: true)
        openQuickRecord(in: app)
        let save = app.buttons["record.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        app.buttons["4つ星"].tap()
        if !save.isHittable { app.swipeUp() }
        save.tap()
        XCTAssertTrue(app.staticTexts["record.saved"].waitForExistence(timeout: 5))

        let connection = app.descendants(matching: .any)["discovery.connection"].firstMatch
        XCTAssertTrue(connection.waitForExistence(timeout: 5))
        XCTAssertTrue(connection.label.contains("同じ銘柄"))
        XCTAssertTrue(connection.label.contains("2020年"))
        XCTAssertTrue(connection.label.contains("2021年"))
        XCTAssertFalse(app.staticTexts["discovery.firstRecord"].exists)
        XCTAssertFalse(app.buttons["discovery.map"].exists)
        app.buttons["discovery.record"].tap()
        XCTAssertTrue(app.staticTexts["record.detail"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["record.detailName"].exists)
        let style = app.descendants(matching: .any)["record.style"].firstMatch
        XCTAssertTrue(style.waitForExistence(timeout: 5))
        XCTAssertEqual(style.value as? String, "赤")
        let reread = app.buttons["record.reread"]
        XCTAssertTrue(reread.waitForExistence(timeout: 5))
        for _ in 1...3 where !reread.isHittable { app.swipeUp() }
        reread.tap()
        assertStoryCard("grape", number: 1, source: "ぶどうの資料", in: app)
        XCTAssertFalse(app.buttons["story.taste"].exists)
        app.buttons["record.closeReplay"].tap()
        XCTAssertTrue(reread.waitForExistence(timeout: 5))
        app.buttons["scan.close"].tap()

        let latestStory = app.buttons["home.latestStory"]
        XCTAssertTrue(latestStory.waitForExistence(timeout: 8))
        if !latestStory.isHittable { app.swipeUp() }
        latestStory.tap()
        assertStoryCard("grape", number: 1, source: "ぶどうの資料", in: app)
        app.buttons["record.closeReplay"].tap()
        XCTAssertTrue(app.staticTexts["record.detailName"].waitForExistence(timeout: 5))
        let back = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()

        let search = app.textFields["home.collectionSearch"]
        for _ in 1...3 where !search.isHittable { app.swipeUp() }
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["home.regionFilter"].exists)
        XCTAssertTrue(app.buttons["home.grapeFilter"].exists)
        enter("VinostoriaMissing", in: search, submit: true)
        XCTAssertTrue(app.staticTexts["home.noResults"].waitForExistence(timeout: 5))
        app.swipeDown()
        app.buttons["tab.myPage"].tap()
        app.buttons["tab.home"].tap()
        for _ in 1...3 where !search.isHittable { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["home.noResults"].waitForExistence(timeout: 5))
        assertText("VinostoriaMissing", in: search)
        app.buttons["検索をクリア"].tap()
        enter("2021", in: search)

        let record = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "home.record.")).firstMatch
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        if !record.isHittable { app.swipeUp() }
        record.tap()
        XCTAssertTrue(app.staticTexts["record.detailName"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.images["record.photo"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func openQuickRecord(in app: XCUIApplication) {
        let candidate = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "scan.candidate."))
            .matching(NSPredicate(format: "label CONTAINS %@", "2021年")).firstMatch
        XCTAssertTrue(candidate.waitForExistence(timeout: 5))
        candidate.tap()

        let read = app.buttons["story.read"]
        XCTAssertTrue(read.waitForExistence(timeout: 5))
        read.tap()
        for _ in 1...4 {
            let next = app.buttons["story.next"]
            XCTAssertTrue(next.waitForExistence(timeout: 5))
            next.tap()
        }
        let taste = app.buttons["story.taste"]
        XCTAssertTrue(taste.wait(for: \.isHittable, toEqual: true, timeout: 5))
        taste.tap()

        let beginRecord = app.buttons["scan.beginRecord"]
        guard beginRecord.wait(for: \.isHittable, toEqual: true, timeout: 5) else {
            XCTFail("The tasting screen must open quick recording")
            return
        }
        beginRecord.tap()
    }

    @MainActor
    private func assertStoryCard(
        _ theme: String, number: Int, source: String, in app: XCUIApplication,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let progress = app.staticTexts["story.progress.\(theme)"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5), file: file, line: line)
        XCTAssertEqual(progress.label, "4枚中\(number)枚目", file: file, line: line)
        let citation = app.descendants(matching: .any)["story.source.\(theme)"].firstMatch
        XCTAssertTrue(citation.waitForExistence(timeout: 5), file: file, line: line)
        XCTAssertTrue(citation.label.contains(source), file: file, line: line)
        XCTAssertFalse(app.pageIndicators.firstMatch.exists, file: file, line: line)
    }

    @MainActor
    private func openCandidateReview(
        recording: Bool = false,
        hasPreviousRecord: Bool = false,
        verifyEmptyMap: Bool = false,
        startAtHome: Bool = false
    ) -> XCUIApplication {
        let app = applicationWithConfirmedAge()
        app.launchEnvironment["VINOSTORIA_CANDIDATE_UI_TEST"] = "1"
        if recording {
            app.launchEnvironment["VINOSTORIA_RECORD_UI_TEST"] = "1"
        }
        if hasPreviousRecord {
            app.launchEnvironment["VINOSTORIA_DISCOVERY_UI_TEST"] = "returning"
        }
        launchPastOnboarding(app)

        if verifyEmptyMap {
            app.buttons["tab.worldMap"].tap()
            XCTAssertTrue(app.staticTexts["map.empty"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["map.country.FR"].exists)
        }
        if startAtHome {
            XCTAssertTrue(app.staticTexts["screen.home"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.staticTexts["ホーム"].exists)
            XCTAssertFalse(app.buttons["home.latestStory"].exists)
            XCTAssertFalse(app.textFields["home.collectionSearch"].exists)
            let homeScan = app.buttons["home.scan"]
            XCTAssertTrue(homeScan.waitForExistence(timeout: 5))
            homeScan.tap()
        } else {
            app.buttons["tab.scan"].tap()
        }
        let shutter = app.buttons["scan.shutter"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 5))
        assertCloseOnRight(in: app)
        XCTAssertTrue(shutter.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        XCTAssertTrue(shutter.wait(for: \.isHittable, toEqual: true, timeout: 5))
        shutter.tap()

        let identify = app.buttons["scan.identify"]
        XCTAssertTrue(identify.wait(for: \.isHittable, toEqual: true, timeout: 15))
        assertCloseOnRight(in: app)
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))
        identify.tap()

        XCTAssertTrue(app.staticTexts["scan.candidates"].waitForExistence(timeout: 20))
        assertCloseOnRight(in: app)
        XCTAssertTrue(app.images["scan.preview"].waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    private func applicationWithConfirmedAge() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-vinostoria.minimumAgeConfirmed", "YES"]
        return app
    }

    @MainActor
    private func assertCloseOnRight(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let close = app.buttons["scan.close"]
        XCTAssertTrue(close.exists, file: file, line: line)
        XCTAssertGreaterThan(close.frame.midX, app.frame.midX, file: file, line: line)
    }

    @MainActor
    private func enter(
        _ text: String, in field: XCUIElement, submit: Bool = false,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let keyboard = XCUIApplication().keyboards.firstMatch
        field.tap()
        if !keyboard.waitForExistence(timeout: 3) {
            field.tap()
        }
        field.typeText(String(text.dropLast()))
        let finalCharacter = String(text.suffix(1))
        let finalKey = keyboard.keys[finalCharacter]
        if finalKey.exists {
            finalKey.tap()
        } else {
            field.typeText(finalCharacter)
        }
        if submit { field.typeText("\n") }
        assertText(text, in: field, file: file, line: line)
    }

    @MainActor
    private func assertText(_ text: String, in field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let entered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: field)
        if XCTWaiter.wait(for: [entered], timeout: 5) != .completed {
            XCTAssertEqual(field.value as? String, text, file: file, line: line)
        }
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

        let app = applicationWithConfirmedAge()
        app.launchEnvironment["VINOSTORIA_SUPABASE_URL"] = url
        app.launchEnvironment["VINOSTORIA_SUPABASE_PUBLISHABLE_KEY"] = key

        for _ in 0..<2 {
            launchPastOnboarding(app)
            XCTAssertTrue(app.staticTexts["screen.home"].waitForExistence(timeout: 5))
            app.buttons["tab.scan"].tap()
            XCTAssertTrue(app.buttons["scan.close"].waitForExistence(timeout: 10))
            app.terminate()
        }
    }
}
