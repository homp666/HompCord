import XCTest

final class NavigationTests: XCTestCase {
    @MainActor
    func testDraftSurvivesOpeningChannelsAndSwipingBack() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()

        let draft = app.descendants(matching: .any).matching(identifier: "chat.draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 30))
        draft.tap()
        draft.typeText("12345")
        let back = app.buttons["chat.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(app.buttons["Homp House"].waitForExistence(timeout: 5))
        app.swipeLeft()
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        XCTAssertEqual(draft.value as? String, "12345")
        XCTAssertTrue(app.tabBars.firstMatch.exists)
    }
}
