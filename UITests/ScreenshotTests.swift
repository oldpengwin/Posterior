import XCTest

final class ScreenshotTests: XCTestCase {
    @MainActor
    func testCaptureAppStoreScreenshots() throws {
        let app = XCUIApplication()
        continueAfterFailure = false
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()

        let home = app.descendants(matching: .any).matching(identifier: "homeScreen").firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 60), "home did not appear")
        let firstPost = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'points'")).firstMatch
        XCTAssertTrue(firstPost.waitForExistence(timeout: 60), "LessWrong feed did not load")
        capture("01-home-lesswrong")

        selectForum("EA Forum", id: "eaForum", app: app)
        capture("02-home-ea")
        selectForum("Alignment Forum", id: "alignmentForum", app: app)
        capture("03-home-alignment")
        selectForum("LessWrong", id: "lessWrong", app: app)

        let post = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'points'")).firstMatch
        XCTAssertTrue(post.waitForExistence(timeout: 30), "LessWrong feed did not return")
        post.tap()
        let listen = app.buttons["Listen to this post"]
        XCTAssertTrue(listen.waitForExistence(timeout: 120), "article did not load")
        let loadingArticle = app.descendants(matching: .any)
            .matching(identifier: "articleLoading")
            .firstMatch
        if loadingArticle.waitForExistence(timeout: 5) {
            let finishedLoading = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == false"),
                object: loadingArticle
            )
            XCTAssertEqual(
                XCTWaiter().wait(for: [finishedLoading], timeout: 120),
                .completed,
                "article did not finish loading"
            )
        }
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 20), "article web view missing")
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        capture("04-article")
        listen.tap()
        XCTAssertTrue(app.navigationBars["Now Playing"].waitForExistence(timeout: 20), "narration did not open")
        XCTAssertTrue(app.buttons["Pause narration"].waitForExistence(timeout: 120), "narration did not start")
        capture("05-now-playing")
        app.buttons["Done"].tap()

        selectTab("Library", app: app)
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 15), "library did not appear")
        capture("06-library")
        selectTab("You", app: app)
        XCTAssertTrue(app.navigationBars["You"].waitForExistence(timeout: 15), "you did not appear")
        capture("07-you")
    }

    @MainActor
    private func selectTab(_ title: String, app: XCUIApplication) {
        let tab = app.tabBars.buttons[title]
        if tab.waitForExistence(timeout: 3) {
            tab.tap()
        } else {
            app.buttons[title].firstMatch.tap()
        }
    }

    @MainActor
    private func forumMenu(_ app: XCUIApplication) -> XCUIElement {
        let byIdentifier = app.buttons["forumMenu"]
        if byIdentifier.exists {
            return byIdentifier
        }
        return app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH[c] 'Forum:'"))
            .firstMatch
    }

    @MainActor
    private func selectForum(_ title: String, id: String, app: XCUIApplication) {
        let menu = forumMenu(app)
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "forum menu missing")
        menu.tap()
        let option = app.buttons["forum-option-\(id)"]
        if option.waitForExistence(timeout: 8) {
            option.tap()
        } else if app.buttons[title].firstMatch.waitForExistence(timeout: 5) {
            app.buttons[title].firstMatch.tap()
        } else {
            let fallback = app.menuItems[title].firstMatch
            XCTAssertTrue(fallback.waitForExistence(timeout: 8), "\(title) option missing")
            fallback.tap()
        }
        waitForFeed(title: title, app: app)
    }

    @MainActor
    private func waitForFeed(title: String, app: XCUIApplication) {
        let menu = forumMenu(app)
        let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'points'")).firstMatch
        let deadline = Date().addingTimeInterval(90)
        var lastRetry = Date.distantPast
        while Date() < deadline {
            if menu.label.contains("Forum: \(title)"), rows.exists { break }
            let retry = app.buttons["Try Again"]
            if retry.exists, Date().timeIntervalSince(lastRetry) > 10 {
                retry.tap()
                lastRetry = Date()
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        XCTAssertTrue(menu.label.contains("Forum: \(title)"), "\(title) did not select: \(menu.label)")
        XCTAssertTrue(rows.exists, "\(title) feed did not load")
        RunLoop.current.run(until: Date().addingTimeInterval(2))
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
