import XCTest

@MainActor
final class PageSwipeTests: XCTestCase {
    func testRefreshBadgeSitsFourPointsBelowPinnedBar() throws {
        try checkRefreshBadge(afterReturningFromPost: false)
    }

    func testFirstPullAfterReturningFromPostShowsRefreshBadge() throws {
        try checkRefreshBadge(afterReturningFromPost: true)
    }

    func testSingleDragCanScrollToTopAndRefresh() throws {
        try checkRefreshBadge(afterReturningFromPost: false, dragFromBelow: 280)
    }

    func testScrollDistanceDoesNotCountTowardRefresh() throws {
        try checkRefreshBadge(afterReturningFromPost: false, dragFromBelow: 150, expectsRefresh: false)
    }

    private func checkRefreshBadge(afterReturningFromPost: Bool, dragFromBelow: CGFloat? = nil,
                                   expectsRefresh: Bool = true) throws {
        continueAfterFailure = false
        let pin: [String: Any] = [
            "id": 400, "title": ForumFixture.announcementTitle, "author": "楼主", "authorID": 101,
            "avatar": "", "category": "日常", "categoryKey": "daily", "views": 100, "replies": 6,
            "activityDate": "2025-01-04T12:00:00.000Z", "pinned": true
        ]
        var post = pin
        post["id"] = ForumFixture.threadID
        post["title"] = ForumFixture.threadTitle
        post["pinned"] = false
        var posts = [post]
        if dragFromBelow != nil {
            for index in 1...14 {
                var row = post
                row["id"] = 500 + index
                row["title"] = "读书笔记第 \(index) 篇"
                posts.append(row)
            }
        }
        let feed: [String: Any] = ["posts": posts, "pinnedPosts": [pin], "hasNextPage": false]
        let data = try JSONSerialization.data(withJSONObject: feed).base64EncodedString()
        let app = ForumFixture.launch(responseSteps: [
            "https://www.nodeseek.com/?sortBy=replyTime": [
                ["data": data], ["data": data, "delayMilliseconds": 6000]
            ]
        ])
        let bar = app.buttons["展开置顶帖"]
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        if afterReturningFromPost {
            ForumFixture.postCard(ForumFixture.threadTitle, in: app).tap()
            let back = app.buttons["返回"]
            XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 5))
            back.tap()
            XCTAssertTrue(bar.wait(for: \.isHittable, toEqual: true, timeout: 5))
            // Pull immediately without scrolling away from the top and back first.
        }
        if dragFromBelow != nil {
            let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            middle.press(forDuration: 0.1, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -120)),
                         withVelocity: .slow, thenHoldForDuration: 0.4)
            XCTAssertFalse(bar.isHittable)
        }
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dragFromBelow ?? 140)),
                    withVelocity: .slow, thenHoldForDuration: 0.2)
        let badge = app.descendants(matching: .any)["refresh-badge"]
        if !expectsRefresh {
            XCTAssertTrue(bar.wait(for: \.isHittable, toEqual: true, timeout: 2))
            XCTAssertFalse(badge.waitForExistence(timeout: 1))
            return
        }
        XCTAssertTrue(badge.waitForExistence(timeout: 4))
        let frame = badge.frame
        XCTAssertEqual(frame.minY - bar.frame.maxY, 4, accuracy: 1)
        XCTAssertEqual(frame.midX, bar.frame.midX, accuracy: 1)
        XCTAssertEqual(frame.height, 22, accuracy: 1)
        capture(app, named: afterReturningFromPost ? "feed-refresh-after-return" : "feed-refresh-below-pins")
    }

    func testSwipingLeftOnThreadOpensAuthorProfile() {
        continueAfterFailure = false
        let app = ForumFixture.launchThread()
        let thread = app.scrollViews.containing(.staticText, identifier: ForumFixture.threadTitle).firstMatch
        XCTAssertTrue(thread.exists)

        thread.swipeLeft()
        let profile = ForumFixture.title("个人主页", in: app)
        let openedProfile = profile.waitForExistence(timeout: 5)
        capture(app, named: "thread-swipe")
        XCTAssertTrue(openedProfile)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "周末读书会发起人"))
            .firstMatch.waitForExistence(timeout: 5))
        capture(app, named: "author-profile")

        profile.buttons.firstMatch.tap()
        XCTAssertTrue(thread.waitForExistence(timeout: 5))
    }

    func testSwipingAcrossInboxSwitchesBetweenNoticesAndMessages() {
        continueAfterFailure = false
        let app = openInbox()
        let messagesSearch = app.textFields["搜索私聊或找人"]
        XCTAssertTrue(messagesSearch.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let messages = app.buttons["私聊"]
        let activity = app.buttons["互动"]
        XCTAssertTrue(messages.isSelected)
        XCTAssertLessThan(messages.frame.maxX, activity.frame.minX)
        XCTAssertEqual(app.staticTexts["通知"].firstMatch.frame.minX, messages.frame.minX, accuracy: 2)

        app.swipeLeft()
        let emptyNotices = app.staticTexts["暂无互动通知"]
        XCTAssertTrue(emptyNotices.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(activity.isSelected)
        capture(app, named: "activity-empty")

        app.swipeRight()
        XCTAssertTrue(messagesSearch.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(messages.isSelected)
        capture(app, named: "inbox-swipe")
    }

    func testSwipeLeftOnUnreadNoticeShowsActionAndSwipeRightOpensMessages() {
        continueAfterFailure = false
        let app = openInbox(showsUnreadNotice: true)
        app.buttons["互动"].tap()
        let row = app.cells.containing(.staticText, identifier: ForumFixture.threadTitle).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        capture(app, named: "unread-inbox")

        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -85, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0)
        let markAsRead = app.buttons["标为已读"]
        let messagesSearch = app.textFields["搜索私聊或找人"]
        XCTAssertTrue(markAsRead.waitForExistence(timeout: 5))
        XCTAssertFalse(messagesSearch.isHittable)
        XCTAssertTrue(app.buttons["互动"].isSelected)

        let close = row.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
        close.press(forDuration: 0.05, thenDragTo: close.withOffset(CGVector(dx: 85, dy: 0)))
        XCTAssertTrue(markAsRead.waitForNonExistence(timeout: 5))
        row.swipeRight()
        XCTAssertTrue(messagesSearch.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    func testInboxTabsCanBeTappedWithLargerTextInDarkMode() {
        continueAfterFailure = false
        let app = openInbox(showsUnreadNotice: true, dark: true,
                            extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityLarge"])
        let activity = app.buttons["互动"]
        let messages = app.buttons["私聊"]
        XCTAssertTrue(activity.waitForExistence(timeout: 5))
        XCTAssertTrue(messages.isSelected)
        activity.tap()
        XCTAssertTrue(messages.isHittable)
        let notice = app.cells.containing(.staticText, identifier: ForumFixture.threadTitle).firstMatch
        XCTAssertTrue(notice.wait(for: \.isHittable, toEqual: true, timeout: 5))
        capture(app, named: "unread-inbox-dark-large-text")

        messages.tap()
        let messagesSearch = app.textFields["搜索私聊或找人"]
        XCTAssertTrue(messagesSearch.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(messages.isSelected)
        XCTAssertFalse(notice.isHittable)
        capture(app, named: "messages-dark-large-text")

        activity.tap()
        XCTAssertTrue(notice.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    private func openInbox(showsUnreadNotice: Bool = false, dark: Bool = false,
                           extraArguments: [String] = []) -> XCUIApplication {
        let app = ForumFixture.launch(dark: dark, signedInAsAuthor: true, showsUnreadNotice: showsUnreadNotice,
                                      extraArguments: extraArguments)
        let notifications = ForumFixture.tab("通知", in: app)
        XCTAssertTrue(notifications.waitForExistence(timeout: 10))
        notifications.tap()
        return app
    }

    private func capture(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
