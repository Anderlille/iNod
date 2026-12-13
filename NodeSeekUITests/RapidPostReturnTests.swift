import XCTest

@MainActor
final class RapidPostReturnTests: XCTestCase {
    func testFeedZoomSettingSwitchesReaderAndReturnsToCard() {
        continueAfterFailure = false
        for useUIKit in [true, false] {
            let app = ForumFixture.launch(extraArguments: [
                "--ui-test-zoom-route", "-feed.useUIKitZoom", useUIKit ? "YES" : "NO"
            ])
            let card = ForumFixture.postCard(ForumFixture.threadTitle, in: app)
            XCTAssertTrue(card.waitForExistence(timeout: 8))
            card.tap()
            let back = app.buttons[useUIKit ? "uikit-zoom-back" : "swiftui-zoom-back"]
            XCTAssertTrue(back.waitForExistence(timeout: 5))
            XCTAssertTrue(ForumFixture.threadText("周六下午两点开始读书。", in: app).waitForExistence(timeout: 5))
            back.tap()
            XCTAssertTrue(card.wait(for: \.isHittable, toEqual: true, timeout: 3))
            XCTAssertTrue(ForumFixture.tab("社区", in: app).isHittable)
            app.terminate()
        }
    }

    func testQuickReturnWhileReadingRestoresBottomTabs() {
        continueAfterFailure = false
        let app = ForumFixture.launch(signedInAsAuthor: true, responseSteps: [
            "https://www.nodeseek.com/post-123-1": [["delayMilliseconds": 3000]]
        ])
        let card = ForumFixture.postCard(ForumFixture.threadTitle, in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        card.tap()
        app.buttons["返回"].tap()
        // Check the bar before any long wait for the feed could mask a late restore.
        for name in ["社区", "通知", "我的"] {
            XCTAssertTrue(ForumFixture.tab(name, in: app).isHittable, name)
        }
        XCTAssertTrue(card.isHittable)
        ForumFixture.tab("通知", in: app).tap()
        XCTAssertTrue(app.buttons["私聊"].waitForExistence(timeout: 2))
    }

    func testEdgeReturnWithImmediateResponseRestoresFeed() {
        continueAfterFailure = false
        let app = ForumFixture.launch()
        let card = ForumFixture.postCard(ForumFixture.threadTitle, in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.45))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.45))
        card.tap()
        edge.press(forDuration: 0, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(card.isHittable)
        XCTAssertTrue(ForumFixture.tab("社区", in: app).isHittable)
        XCTAssertFalse(app.buttons["返回"].exists)
    }

    func testQuickReturnFromReopenedPostKeepsFeedScrollable() {
        continueAfterFailure = false
        let opening = "周六下午两点开始读书。"
        let app = ForumFixture.launch(openingMarkdown: opening)
        let card = ForumFixture.postCard(ForumFixture.threadTitle, in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        card.tap()
        let body = ForumFixture.threadText(opening, in: app)
        XCTAssertTrue(body.waitForExistence(timeout: 5))
        let back = app.buttons["返回"]
        back.tap()
        XCTAssertTrue(card.wait(for: \.isHittable, toEqual: true, timeout: 3))

        // Reopen and return without waiting for the body.
        card.tap()
        back.tap()
        XCTAssertTrue(card.wait(for: \.isHittable, toEqual: true, timeout: 2))
        XCTAssertTrue(ForumFixture.tab("社区", in: app).isHittable)
        let second = ForumFixture.postCard(ForumFixture.announcementTitle, in: app)
        let before = second.frame.minY
        app.swipeUp()
        XCTAssertTrue(!second.isHittable || second.frame.minY < before)
    }

    func testCanReturnFromAPostByTappingBackOrSwipingDown() {
        continueAfterFailure = false
        let opening = "周六下午两点开始读书。"
        let app = ForumFixture.launch(openingMarkdown: opening)

        let card = ForumFixture.postCard(ForumFixture.threadTitle, in: app)
        let back = app.buttons["返回"]
        let body = ForumFixture.threadText(opening, in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 8))

        let isSplit = ForumFixture.element("feed-detail-placeholder", in: app).exists
        let community = ForumFixture.tab("社区", in: app)
        let account = ForumFixture.tab("我的", in: app)
        let hasSideTabs = UIDevice.current.userInterfaceIdiom == .phone && community.frame.maxY <= account.frame.minY
        card.tap()
        if isSplit {
            XCTAssertTrue(body.waitForExistence(timeout: 5))
            XCTAssertTrue(card.isHittable, "The feed card stays reachable beside the open thread.")
            let more = app.buttons["更多"]
            XCTAssertTrue(more.waitForExistence(timeout: 5))
            more.tap()
            let close = app.buttons["关闭帖子"]
            XCTAssertTrue(close.waitForExistence(timeout: 5))
            close.tap()
            XCTAssertTrue(ForumFixture.element("feed-detail-placeholder", in: app).waitForExistence(timeout: 5))
            card.tap()
            XCTAssertTrue(body.waitForExistence(timeout: 5))
            return
        }
        XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 5))
        if hasSideTabs {
            XCTAssertGreaterThan(back.frame.minX, app.buttons["更多"].frame.maxX)
            XCTAssertEqual(back.frame.midX, community.frame.midX, accuracy: 3)
            let screenshot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
            screenshot.name = "Folded thread"
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }
        back.tap()
        XCTAssertTrue(card.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(back.exists)
        XCTAssertFalse(body.exists)
        if hasSideTabs {
            XCTAssertFalse(card.isSelected)
            return
        }

        card.tap()
        XCTAssertTrue(body.waitForExistence(timeout: 5))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.36))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
        start.press(forDuration: 0, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(card.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(back.exists)
    }
}
