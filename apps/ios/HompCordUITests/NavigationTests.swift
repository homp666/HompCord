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
