import XCTest

final class ScreenshotTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
    }

    func testCaptureAppStoreScreenshots() throws {
        XCTAssertTrue(app.otherElements["homeScreen"].waitForExistence(timeout: 60), "home did not appear")
        let firstPost = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'points'")).firstMatch
        XCTAssertTrue(firstPost.waitForExistence(timeout: 60), "LessWrong feed did not load")
        capture("01-home-lesswrong")

        let picker = app.segmentedControls["forumPicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10), "source picker missing")
        picker.buttons["EA Forum"].tap()
        waitForFeed(picker.buttons["EA Forum"])
        capture("02-home-ea")
        picker.buttons["Alignment"].tap()
        waitForFeed(picker.buttons["Alignment"])
        capture("03-home-alignment")
        picker.buttons["LessWrong"].tap()
        waitForFeed(picker.buttons["LessWrong"])

        let post = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'points'")).firstMatch
        XCTAssertTrue(post.waitForExistence(timeout: 30), "LessWrong feed did not return")
        post.tap()
        let listen = app.buttons["Listen to this post"]
        XCTAssertTrue(listen.waitForExistence(timeout: 60), "article did not load")
        _ = app.webViews.firstMatch.waitForExistence(timeout: 20)
        capture("04-article")
        listen.tap()
        XCTAssertTrue(app.navigationBars["Now Playing"].waitForExistence(timeout: 20), "narration did not open")
        capture("05-now-playing")
        app.buttons["Done"].tap()

        app.tabBars.buttons["Library"].tap()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 15), "library did not appear")
        capture("06-library")
        app.tabBars.buttons["You"].tap()
        capture("07-you")
    }

    private func waitForFeed(_ button: XCUIElement) {
        XCTAssertTrue(button.waitForExistence(timeout: 10), "forum tab missing")
        let deadline = Date().addingTimeInterval(45)
        while Date() < deadline {
            if button.isSelected && !app.activityIndicators.firstMatch.exists { break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        RunLoop.current.run(until: Date().addingTimeInterval(2))
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
