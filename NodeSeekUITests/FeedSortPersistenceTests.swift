import XCTest

#if !targetEnvironment(macCatalyst)
@MainActor
final class FeedSortPersistenceTests: XCTestCase {
    func testCommunitySortSurvivesRelaunch() throws {
        continueAfterFailure = false
        let app = ForumFixture.launch()
        XCTAssertTrue(ForumFixture.postCard(ForumFixture.threadTitle, in: app).waitForExistence(timeout: 10))

        let newPosts = openSortPicker(in: app).buttons["新帖子"]
        newPosts.tap()
        XCTAssertTrue(newPosts.isSelected)
        app.buttons["完成"].tap()

        // Relaunch without the fixture's per-launch sort, so the app reads the sort it saved.
        app.terminate()
        if let index = app.launchArguments.firstIndex(of: "-feed.sort") {
            app.launchArguments.removeSubrange(index...index + 1)
        }
        app.launch()
        XCTAssertTrue(ForumFixture.postCard(ForumFixture.threadTitle, in: app).waitForExistence(timeout: 10))

        let picker = openSortPicker(in: app)
        recordScreen("重启后的排序")
        XCTAssertTrue(picker.buttons["新帖子"].isSelected, "The community feed should keep 新帖子 after a relaunch")
        XCTAssertFalse(picker.buttons["新评论"].isSelected)

        // Leave the saved sort as other tests expect it.
        picker.buttons["新评论"].tap()
        XCTAssertTrue(picker.buttons["新评论"].isSelected)
    }

    private func recordScreen(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func openSortPicker(in app: XCUIApplication) -> XCUIElement {
        let categories = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "选择版块")).firstMatch
        XCTAssertTrue(categories.waitForExistence(timeout: 5))
        categories.tap()
        let picker = app.segmentedControls.firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        return picker
    }
}
#endif
