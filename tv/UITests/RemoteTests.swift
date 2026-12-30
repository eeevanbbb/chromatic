import XCTest

/// Drives the app with a simulated Siri Remote. Swipes cannot be simulated, so the pointer stays put.
final class RemoteTests: XCTestCase {
    let app = XCUIApplication(), remote = XCUIRemote.shared
    override func setUp() { continueAfterFailure = false; app.launch(); sleep(2); remote.press(.select); sleep(1) }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    private func focus(_ name: String) {
        for _ in 0..<14 { if app.buttons[name].exists, app.buttons[name].hasFocus { return }; remote.press(.down) }
        XCTFail("could not reach \(name)")
    }

    func testMenu() {
        remote.press(.select, forDuration: 2)
        shot("pour")
        remote.press(.playPause); sleep(1)
        XCTAssertTrue(app.buttons["Bounce"].exists, "Play/Pause opens the menu")
        shot("menu")
        focus("Reset to defaults"); remote.press(.select)
        remote.press(.up); remote.press(.up); remote.press(.up)
        focus("Bounce")
        let was = app.buttons["Bounce"].value as? String
        remote.press(.right); sleep(1)
        XCTAssertEqual(was, "0.72"); XCTAssertEqual(app.buttons["Bounce"].value as? String, "0.80")
        focus("Rain"); remote.press(.select); sleep(1)
        XCTAssertTrue(app.buttons["Rain intensity"].exists, "rain shows its intensity")
        focus("Rain intensity"); remote.press(.right)
        shot("menu-rain")
        focus("Reset to defaults"); remote.press(.select); sleep(1)
        XCTAssertFalse(app.buttons["Rain intensity"].exists, "reset turns rain off")
        focus("Remote and keyboard"); remote.press(.select); sleep(1)
        shot("help")
        remote.press(.menu); sleep(1)
        XCTAssertTrue(app.buttons["Bounce"].exists, "Back returns to settings")
        remote.press(.menu); sleep(1)
        XCTAssertFalse(app.buttons["Bounce"].exists, "Back closes the menu")
        XCTAssertEqual(app.state, .runningForeground)
        shot("dial-hidden"); remote.press(.left); shot("dial-shown"); sleep(3)
        shot("gravity-left")
        remote.press(.playPause, forDuration: 1.2)
        shot("clearing")
        XCTAssertFalse(app.buttons["Bounce"].exists, "holding Play/Pause clears instead of opening the menu")
    }

    func testDrawingAndBack() {
        remote.press(.playPause); sleep(1)
        remote.press(.select); sleep(1)                    // Draw has focus first
        XCTAssertFalse(app.buttons["Bounce"].exists)
        remote.press(.select); sleep(1); shot("peg")
        remote.press(.menu); sleep(1)
        XCTAssertEqual(app.state, .runningForeground, "Back leaves drawing first")
        remote.press(.menu); sleep(3); shot("after-back")
        XCTAssertNotEqual(app.state, .runningForeground, "then Back leaves the app")
    }
}
