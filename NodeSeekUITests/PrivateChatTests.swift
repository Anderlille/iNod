import XCTest

@MainActor
final class PrivateChatTests: XCTestCase {
    private let owner = Int.random(in: 100_000...999_999)
    private let peer = ForumFixture.peerID
    private var path: String { "/api/notification/message/with/\(peer)" }
    private let post = "POST /api/notification/message/send"

    override func setUpWithError() throws { continueAfterFailure = false }

    private func conversation(count: Int, unreadID: Int? = nil, incoming: Bool = false, receipt: Bool = false, sent: [String] = []) throws -> Data {
        var rows: [[String: Any]] = (1...count).map { id in
            ["id": id, "senderID": id.isMultiple(of: 2) ? owner : peer, "receiverID": id.isMultiple(of: 2) ? peer : owner,
             "content": "这是一条用来检查聊天位置的消息，第 \(id) 条。", "isMarkdown": false,
             "createdAt": "2026-12-03T05:00:00Z", "viewed": id != unreadID]
        }
        if incoming {
            rows.append(["id": 9001, "senderID": peer, "receiverID": owner, "content": "来信测试", "isMarkdown": false,
                         "createdAt": "2026-12-03T06:00:00Z", "viewed": receipt])
        }
        if receipt {
            // Old rows also expose the receipt so the test can detect an early write while scrolled away.
            for i in rows.indices where i < count { rows[i]["content"] = "官网已收到已读请求" }
            // The fake site acknowledges the read receipt in a follow-up message.
            rows.append(["id": 9003, "senderID": peer, "receiverID": owner, "content": "已收到阅读回执", "isMarkdown": false,
                         "createdAt": "2026-12-03T06:01:00Z", "viewed": true])
        }
        for (index, content) in sent.enumerated() {
            rows.append(["id": 9002 + index, "senderID": owner, "receiverID": peer, "content": content, "isMarkdown": true,
                         "createdAt": "2026-12-03T06:00:00Z", "viewed": true])
        }
        return try JSONSerialization.data(withJSONObject: ["peer": ["id": peer, "name": ForumFixture.peerName], "items": rows])
    }

    private func launch(count: Int = 4, unreadID: Int? = nil, incoming: Bool = false, steps: [String: [[String: Any]]] = [:]) throws -> XCUIApplication {
        let success = Data(#"{"success":true}"#.utf8)
        var steps = steps
        if incoming {
            steps[path] = [["data": try conversation(count: count).base64EncodedString()],
                           ["delayMilliseconds": 1200]]
        }
        let app = ForumFixture.launch(opensConversation: true, signedInAsAuthor: true, authorID: owner,
                                     assetResponses: [path: try conversation(count: count, unreadID: unreadID, incoming: incoming), post: success,
                                                      "POST /api/notification/message/markViewed": success], responseSteps: steps)
        XCTAssertTrue(ForumFixture.element("message-\(count)", in: app).waitForExistence(timeout: 12), app.debugDescription)
        return app
    }

    private func editor(_ app: XCUIApplication) -> XCUIElement {
        let types = [XCUIElement.ElementType.textView, .textField].map(\.rawValue)
        return app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND elementType IN %@", "写私信", types)).firstMatch
    }

    private func startSending(in app: XCUIApplication) {
        let field = editor(app)
        field.tap()
        field.typeText("smooth-send")
        let send = app.buttons["发送"]
        waitForButtonAboveKeyboard(send, in: app)
        send.tap()
    }

    func testSlowSendKeepsKeyboardAndNextDraft() throws {
        let first = try conversation(count: 4, sent: ["smooth-send"]).base64EncodedString()
        let both = try conversation(count: 4, sent: ["smooth-send", "next draft"]).base64EncodedString()
        let app = try launch(steps: [post: [
            ["delayMilliseconds": 6500, "subsequentResponses": [path: first]],
            ["subsequentResponses": [path: both]]
        ]])
        startSending(in: app)
        XCTAssertTrue(ForumFixture.element("outgoing-message", in: app).waitForExistence(timeout: 2))
        XCTAssertTrue(editor(app).isEnabled)
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        capture("发送等待中", app)
        editor(app).typeText("next draft")
        XCTAssertTrue(ForumFixture.element("message-9002", in: app).waitForExistence(timeout: 10))
        XCTAssertEqual(editor(app).value as? String, "next draft")
        let send = app.buttons["发送"]
        waitForButtonAboveKeyboard(send, in: app)
        send.tap()
        XCTAssertTrue(ForumFixture.element("message-9003", in: app).waitForExistence(timeout: 10), app.debugDescription)
    }

    func testRetryResendsOriginalWithoutOverwritingNextDraft() throws {
        try checkRetry { _, button in button.tap() }
    }

    func testRetryAtItsVisiblePositionWithKeyboardOpen() throws {
        try checkRetry { app, button in
            let frame = button.frame
            let origin = app.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: frame.midX - app.frame.minX, dy: frame.midY - app.frame.minY)).tap()
        }
    }

    private func checkRetry(tap: (XCUIApplication, XCUIElement) -> Void) throws {
        let acknowledged = try conversation(count: 4, sent: ["smooth-send"]).base64EncodedString()
        let app = try launch(steps: [post: [["error": "本次测试发送失败"], ["subsequentResponses": [path: acknowledged]]]])
        startSending(in: app)
        XCTAssertTrue(app.staticTexts["本次测试发送失败"].waitForExistence(timeout: 4))
        let field = editor(app)
        field.typeText("another draft")
        let retry = app.buttons["重试"]
        waitForButtonAboveKeyboard(retry, in: app)
        XCTAssertLessThanOrEqual(retry.frame.maxY, field.frame.minY)
        tap(app, retry)
        XCTAssertTrue(ForumFixture.element("message-9002", in: app).waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertFalse(ForumFixture.element("outgoing-message", in: app).exists)
        XCTAssertEqual(editor(app).value as? String, "another draft")
    }

    private func waitForButtonAboveKeyboard(_ button: XCUIElement, in app: XCUIApplication) {
        let keyboard = app.keyboards.firstMatch
        let field = editor(app)
        // typeText may return coordinates from before the keyboard moved the composer.
        let ready = NSPredicate { _, _ in
            guard keyboard.exists, button.isEnabled, button.isHittable else { return false }
            let keys = keyboard.frame.intersection(app.frame)
            return !keys.isEmpty && field.frame.maxY <= keys.minY && button.frame.maxY <= keys.minY
        }
        let positioned = XCTNSPredicateExpectation(predicate: ready, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [positioned], timeout: 8), .completed, app.debugDescription)
    }

    func testIncomingAtBottomHasNoJumpButton() throws {
        let app = try launch(incoming: true)
        let incoming = ForumFixture.element("message-9001", in: app)
        XCTAssertTrue(incoming.waitForExistence(timeout: 8))
        XCTAssertTrue(incoming.isHittable)
        XCTAssertTrue(app.buttons["新消息"].waitForNonExistence(timeout: 3))
        capture("聊天底部收到来信", app)
    }

    func testReadingHistoryWaitsForVisibilityBeforeMarkingRead() throws {
        let count = 36
        let incoming = try conversation(count: count, incoming: true).base64EncodedString()
        let acknowledged = try conversation(count: count, incoming: true, receipt: true).base64EncodedString()
        // The fake peer replies when the reader reaches the oldest unread message.
        let app = try launch(count: count, unreadID: 1, steps: [
            "POST /api/notification/message/markViewed": [
                ["subsequentResponses": [path: incoming]], ["subsequentResponses": [path: acknowledged]]
            ]
        ])
        let newest = ForumFixture.element("message-\(count)", in: app)
        XCTAssertTrue(newest.wait(for: \.isHittable, toEqual: true, timeout: 6))
        let oldest = ForumFixture.element("message-1", in: app)
        let scroll = app.scrollViews.firstMatch
        for _ in 0..<8 {
            if oldest.isHittable { break }
            scroll.swipeDown()
        }
        XCTAssertTrue(oldest.isHittable)
        XCTAssertFalse(newest.isHittable)
        let jump = app.buttons["新消息"]
        XCTAssertTrue(jump.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertFalse(ForumFixture.element("message-9001", in: app).isHittable)
        let early = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true"),
                                              object: app.staticTexts["官网已收到已读请求"].firstMatch)
        early.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [early], timeout: 6), .completed)
        jump.tap()
        XCTAssertTrue(ForumFixture.element("message-9001", in: app).wait(for: \.isHittable, toEqual: true, timeout: 4))
        XCTAssertTrue(ForumFixture.element("message-9003", in: app).waitForExistence(timeout: 9), app.debugDescription)
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
