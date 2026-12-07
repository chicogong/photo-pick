#if targetEnvironment(simulator)
import XCTest

@MainActor final class ScreenTests: XCTestCase {
    let app = XCUIApplication()

    private func ready(_ button: String) -> XCUIElement {
        let element = app.buttons[button]
        let p = NSPredicate(format: "exists == true AND enabled == true AND hittable == true")
        expect(element, p)
        return element
    }

    private func expect(_ element: XCUIElement, _ predicate: NSPredicate) {
        if element.exists && predicate.evaluate(with: element) { return }
        let condition = XCTNSPredicateExpectation(predicate: predicate, object: element)
        if XCTWaiter.wait(for: [condition], timeout: 12) != .completed {
            capture("unexpected-state")
            XCTFail("\(element) \(predicate)\n\(app.debugDescription)")
        }
    }

    private func count(_ expected: Int) {
        let label = app.descendants(matching: .any).matching(identifier: "count").firstMatch
        expect(label, NSPredicate(format: "label == %@", "待删除 \(expected)"))
    }

    private func swipe(_ x: CGFloat, _ y: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: x, dy: y)))
    }

    private func flick(_ dx: CGFloat, speed: XCUIGestureVelocity = .fast, hold: TimeInterval = 0) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.60, dy: 0.50))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: 0)),
                    withVelocity: speed, thenHoldForDuration: hold)
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testScreeningOnFreshSimulator() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PHOTOPICK_DISPOSABLE"] == "YES")
        continueAfterFailure = false
        app.launch()
        ready("允许访问照片").tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let fullAccess = springboard.buttons.matching(NSPredicate(
            format: "label IN %@", ["Allow Full Access", "Allow Access to All Photos", "允许完全访问"]
        )).firstMatch
        XCTAssertTrue(fullAccess.waitForExistence(timeout: 15), springboard.alerts.debugDescription)
        expect(fullAccess, NSPredicate(format: "hittable == true"))
        fullAccess.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        // A newly booted simulator can still be presenting the sheet on its
        // first tap. Retry only while the actual Full Access control is present.
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: fullAccess)
        if XCTWaiter.wait(for: [dismissed], timeout: 3) == .timedOut, fullAccess.exists, fullAccess.isHittable {
            fullAccess.tap()
        }
        ready("创建待删除相簿").tap()
        _ = ready("mark")
        count(0)
        capture("browser")
        let position = app.descendants(matching: .any).matching(identifier: "position").firstMatch
        let first = position.label
        swipe(0, -4)
        count(0)
        XCTAssertEqual(position.label, first)
        let upStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.50))
        ready("review-settings").tap()
        let distance = app.sliders["mark-distance"]
        let value = app.staticTexts["mark-distance-value"]
        expect(value, NSPredicate(format: "label == '16 点'"))
        distance.adjust(toNormalizedSliderPosition: 1)
        expect(value, NSPredicate(format: "label == '72 点'"))
        let trial = app.descendants(matching: .any).matching(identifier: "mark-distance-trial").firstMatch
        let sample = trial.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        sample.press(forDuration: 0.05, thenDragTo: sample.withOffset(CGVector(dx: 0, dy: -22)), withVelocity: .slow, thenHoldForDuration: 0.2)
        expect(trial, NSPredicate(format: "value == '已取消'"))
        ready("完成").tap()
        upStart.press(forDuration: 0.05, thenDragTo: upStart.withOffset(CGVector(dx: 0, dy: -22)), withVelocity: .slow, thenHoldForDuration: 0.2)
        count(0)
        ready("review-settings").tap()
        distance.adjust(toNormalizedSliderPosition: 0)
        expect(value, NSPredicate(format: "label == '8 点'"))
        sample.press(forDuration: 0.05, thenDragTo: sample.withOffset(CGVector(dx: 0, dy: -12)), withVelocity: .slow, thenHoldForDuration: 0.2)
        expect(trial, NSPredicate(format: "value == '已触发'"))
        ready("完成").tap()
        count(0) // The practice area never writes an album.
        app.terminate()
        app.launch()
        ready("review-settings").tap()
        expect(value, NSPredicate(format: "label == '8 点'"))
        ready("完成").tap()
        for (dy, speed, pause) in [(-12.0, XCUIGestureVelocity.slow, 0.3), (-24.0, .fast, 0.0)] {
            _ = ready("mark")
            upStart.press(forDuration: 0.05, thenDragTo: upStart.withOffset(CGVector(dx: 0, dy: dy)),
                          withVelocity: speed, thenHoldForDuration: pause)
            count(1)
            ready("undo").tap()
            count(0)
            XCTAssertEqual(position.label, first)
        }
        XCTAssertFalse(app.buttons["preview-next"].exists)
        flick(-20, speed: .slow, hold: 0.4)
        XCTAssertEqual(position.label, first)
        flick(-45)
        expect(position, NSPredicate(format: "label BEGINSWITH '2 /'"))
        capture("neighbors")
        ready("asset-info").tap()
        _ = ready("完成")
        capture("details")
        ready("完成").tap()
        flick(45)
        expect(position, NSPredicate(format: "label == %@", first))
        ready("save").tap()
        ready("创建临时收藏相簿").tap()
        expect(ready("save"), NSPredicate(format: "label == '移出临时收藏'"))
        XCTAssertFalse(app.buttons["mark"].isEnabled)
        swipe(0, -130)
        XCTAssertEqual(position.label, first)
        count(0)
        XCTAssertEqual(position.label, first)
        app.navigationBars.buttons.firstMatch.tap()
        ready("temporary").tap()
        expect(position, NSPredicate(format: "label == '1 / 1'"))
        app.terminate()
        app.launch()
        expect(ready("save"), NSPredicate(format: "label == '移出临时收藏'"))
        ready("save").tap()
        expect(position, NSPredicate(format: "label == '0 / 0'"))
        app.navigationBars.buttons.firstMatch.tap()
        ready("all").tap()
        _ = ready("mark")
        XCTAssertEqual(position.label, first)
        ready("grid").tap()
        for i in [0, 2, 5] {
            expect(ready("tile-\(i)"), NSPredicate(format: "value == '预览就绪'"))
        }
        capture("grid")
        ready("tile-8").tap()
        _ = ready("mark")
        let startOfHold = position.label
        ready("review-settings").tap()
        let repeatToggle = app.switches["repeat-enabled"]
        XCTAssertEqual(repeatToggle.value as? String, "0")
        let switchPoint = repeatToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
        switchPoint.tap()
        expect(repeatToggle, NSPredicate(format: "value == '1'"))
        capture("settings")
        ready("完成").tap()
        ready("mark").tap()
        count(1)
        ready("undo").tap()
        count(0)
        _ = ready("mark")
        // A physical press spans successive rendered assets without retargeting the finger.
        let point = ready("mark").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        point.press(forDuration: 2.8)
        let tray = ready("count")
        let heldCount = try XCTUnwrap(Int(tray.label.components(separatedBy: " ").last ?? ""))
        XCTAssertTrue((2...4).contains(heldCount), tray.label)
        Thread.sleep(forTimeInterval: 1.3)
        count(heldCount)
        for i in (0..<heldCount).reversed() {
            ready("undo").tap()
            count(i)
        }
        XCTAssertEqual(position.label, startOfHold)
        ready("review-settings").tap()
        XCTAssertEqual(repeatToggle.value as? String, "1")
        switchPoint.tap()
        expect(repeatToggle, NSPredicate(format: "value == '0'"))
        ready("完成").tap()
        ready("grid").tap()
        XCTAssertFalse(app.sliders.firstMatch.exists)
        ready("定位").tap()
        ready("末尾").tap()
        expect(ready("tile-181"), NSPredicate(format: "value == '预览就绪'"))
        capture("showcase-grid")
        ready("tile-181").tap()
        _ = ready("mark")
        XCTAssertTrue(position.label.hasPrefix("182 /"))
        _ = ready("asset-info")
        capture("showcase-review")
        count(0)
        ready("grid").tap()
        _ = ready("tile-181")
        ready("close-grid").tap()
        XCTAssertTrue(position.label.hasPrefix("182 /"))
        ready("restart").tap()
        _ = ready("mark")
        XCTAssertEqual(position.label, first)
        swipe(0, -160)
        count(1)
        _ = ready("undo")
        XCTAssertNotEqual(position.label, first)
        swipe(0, 160)
        _ = ready("tile-1")
        XCTAssertFalse(ready("close-grid").label.isEmpty)
        ready("close-grid").tap()
        count(1)
        ready("undo").tap()
        count(0)
        _ = ready("mark")
        XCTAssertEqual(position.label, first)
        swipe(-150, 0)
        _ = ready("undo")
        let second = position.label
        XCTAssertNotEqual(second, first)
        ready("undo").tap()
        _ = ready("mark")
        XCTAssertEqual(position.label, first)
        ready("keep").tap()
        _ = ready("mark")
        app.terminate()
        app.launch()
        _ = ready("mark")
        XCTAssertEqual(position.label, second)

        app.navigationBars.buttons.firstMatch.tap()
        _ = ready("screenshots")
        capture("sidebar")
        ready("videos").tap()
        _ = ready("mark") // requires a real first video frame
        let videos = Int(position.label.components(separatedBy: " / ").last ?? "") ?? 0
        XCTAssertTrue((1...10).contains(videos))
        for _ in 1..<videos {
            ready("keep").tap()
            _ = ready("mark")
        }
        _ = ready("暂停")
        ready("暂停").tap()
        ready("播放").tap()
        ready("静音").tap()
        ready("打开声音").tap()
        capture("video")
        ready("mark").tap()
        count(1)
        XCTAssertTrue(app.buttons["从头浏览"].waitForExistence(timeout: 10))
        ready("undo").tap()
        count(0)
        _ = ready("mark")
        XCTAssertTrue(app.buttons["暂停"].exists)

        // Return to the album we left earlier, navigate back, then explicitly restart.
        app.navigationBars.buttons.firstMatch.tap()
        ready("all").tap()
        _ = ready("mark")
        XCTAssertEqual(position.label, second)
        swipe(140, 0)
        expect(position, NSPredicate(format: "label == %@", first))
        ready("keep").tap()
        ready("restart").tap()
        XCTAssertEqual(position.label, first)

        // Pending is an ordinary source with its own cursor, even after relaunch.
        // Use the generated landscapes for distributable pending-review screenshots.
        ready("grid").tap()
        ready("定位").tap()
        ready("末尾").tap()
        ready("tile-181").tap()
        ready("mark").tap()
        count(1)
        ready("mark").tap()
        count(2)
        ready("grid").tap()
        XCTAssertTrue(app.buttons["tile-181"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tile-181"].isEnabled)
        ready("close-grid").tap()
        for expected in 3...5 {
            ready("mark").tap()
            count(expected)
        }
        ready("count").tap()
        _ = ready("tile-0")
        capture("pending")
        ready("photos-guide").tap()
        _ = ready("知道了")
        capture("guide")
        ready("知道了").tap()
        ready("选择").tap()
        for index in [3, 4] {
            let button = app.buttons["tile-\(index)"]
            expect(button, NSPredicate(format: "enabled == true AND value == '预览就绪'"))
            button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            expect(app.staticTexts["已选 \(index - 2) 项"], NSPredicate(format: "exists == true"))
        }
        ready("保留所选").tap()
        ready("取消待删除标记").tap()
        expect(app.staticTexts["共 3 项"], NSPredicate(format: "exists == true"))
        ready("tile-2").tap()
        expect(position, NSPredicate(format: "label == '3 / 3'"))
        capture("showcase-pending")
        ready("mark").tap() // 保留这张
        expect(position, NSPredicate(format: "label == '2 / 2'"))
        swipe(150, 0)
        ready("keep").tap()
        expect(position, NSPredicate(format: "label == '2 / 2'"))
        app.terminate()
        app.launch()
        _ = ready("mark")
        XCTAssertEqual(position.label, "2 / 2")
    }
}
#endif
