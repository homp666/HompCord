import XCTest

final class NavigationTests: XCTestCase {
    @MainActor
    func testDraftSurvivesOpeningChannelsAndSwipingBack() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()

        let draft = app.textViews["chat.draft"]
        XCTAssertTrue(draft.waitForExistence(timeout: 30))
        draft.tap()
        draft.typeText("12345")
        let back = app.buttons["chat.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 20))
        back.tap()
        XCTAssertTrue(app.buttons["Homp House"].waitForExistence(timeout: 20))
        app.swipeLeft()
        XCTAssertTrue(draft.waitForExistence(timeout: 20))
        XCTAssertEqual(draft.value as? String, "12345")
        XCTAssertTrue(app.tabBars.firstMatch.exists)
        let send = app.buttons["chat.send"]
        XCTAssertTrue(send.isEnabled)
        send.tap()
        XCTAssertTrue(app.staticTexts["12345"].waitForExistence(timeout: 15))
        XCTAssertFalse(send.isEnabled)
    }
}

extension NavigationTests {
    @MainActor
    func testSettingsNitroAndOfflineStatus() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--demo", "--settings"]
        app.launch()
        let nitro = app.buttons["preferences.nitro"]
        XCTAssertTrue(nitro.waitForExistence(timeout: 30))
        if !nitro.isHittable { app.swipeUp() }
        nitro.tap()
        let gift = app.buttons["nitro.gift"]
        XCTAssertTrue(gift.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["nitro.subscribe"].exists)
        gift.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertTrue(alert.buttons["Відкрити Discord"].exists)
        alert.buttons["Скасувати"].tap()
        app.buttons["preferences.back"].tap()
        let status = app.buttons["preferences.connection"]
        XCTAssertTrue(status.waitForExistence(timeout: 15))
        status.tap()
        XCTAssertTrue(app.staticTexts["Демо без підключення"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["Підключено до Discord"].exists)
    }
}

extension NavigationTests {
    @MainActor
    func testDemoCallNeverOpensMicrophoneOrDials() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--demo", "--demo-dm"]
        app.launch()
        let phone = app.buttons["call.dm"]
        XCTAssertTrue(phone.waitForExistence(timeout: 30))
        phone.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertTrue(alert.staticTexts["Для дзвінків і трансляцій увійдіть у Discord. У демо мікрофон вимкнений."].exists)
        XCTAssertFalse(app.buttons["Завершити"].exists)
        alert.buttons.firstMatch.tap()
        // The system alert can still cover the header after tap() returns.
        XCTAssertTrue(alert.waitForNonExistence(timeout: 10))
        XCTAssertTrue(phone.wait(for: \.isHittable, toEqual: true, timeout: 15))
        phone.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertTrue(alert.staticTexts["Для дзвінків і трансляцій увійдіть у Discord. У демо мікрофон вимкнений."].exists)
    }
}
