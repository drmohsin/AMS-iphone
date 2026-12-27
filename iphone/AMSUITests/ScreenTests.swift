import XCTest

/// Uses the app like a teacher, with made-up students, and keeps a picture of every screen.
final class ScreenTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
    }

    private func picture(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name + ".png"
        a.lifetime = .keepAlways
        add(a)
    }

    private func text(_ part: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func see(_ part: String, _ line: UInt = #line) {
        XCTAssertTrue(text(part).waitForExistence(timeout: 10), "Not on the screen: " + part, line: line)
    }

    private func openCourse() {
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'EE-457'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        if !card.isHittable { app.swipeUp() }
        card.tap()
        see("Week 6, Class 1")
    }

    func testMarkAndLockAttendance() {
        _ = text("Welcome").waitForExistence(timeout: 20)
        picture("1-welcome")
        openCourse()
        see("not saved yet")
        app.buttons["Student 1, Absent"].tap()
        see("29 present, 1 absent")
        picture("2-attendance")
        app.buttons["Save and lock attendance"].tap()
        XCTAssertTrue(app.alerts.buttons["Save and lock"].waitForExistence(timeout: 10))
        picture("3-lock-question")
        app.alerts.buttons["Save and lock"].tap()
        see("saved and locked")
        XCTAssertFalse(app.buttons["Student 1, Absent"].isEnabled)
        picture("4-locked")
    }

    func testPerformanceAndReport() {
        openCourse()
        app.tabBars.buttons["Performance"].tap()
        see("Week 5:")
        app.buttons["Next week"].tap()
        see("Everyone has 0")
        app.buttons["Student 1, mark 4"].tap()
        see("1 above 0")
        picture("5-performance")
        app.tabBars.buttons["Summary"].tap()
        see("15 of 48 classes taken")
        picture("6-summary")
        app.buttons["PDF report"].tap()
        // The iPhone's own viewer names its close button differently from one iOS version to another.
        let names = ["Done", "Close", "done", "close", "xmark", "QLOverlayDoneButtonAccessibilityIdentifier"]
        let close = app.buttons.matching(NSPredicate(format: "label IN %@ OR identifier IN %@", names, names)).firstMatch
        let opened = close.waitForExistence(timeout: 60)
        picture("7-pdf-report")
        let parts = XCTAttachment(string: app.debugDescription)
        parts.name = "7-pdf-report-parts.txt"
        parts.lifetime = .keepAlways
        add(parts)
        XCTAssertTrue(opened, "The report did not open, or its close button has another name")
        close.tap()
        XCTAssertTrue(app.buttons["Send Report"].waitForExistence(timeout: 10))
        app.buttons["Send Report"].tap()
        XCTAssertTrue(app.textFields["name@university.edu"].waitForExistence(timeout: 10))
        picture("8-email")
    }

    func testStudentsSetupAndDelete() {
        openCourse()
        app.tabBars.buttons["Students"].tap()
        see("30 students")
        app.buttons["Add student"].tap()
        XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 10))
        app.buttons["Save"].tap()
        see("Enter the student's name.")
        app.buttons["Cancel"].tap()
        picture("9-students")
        app.tabBars.buttons["Setup"].tap()
        see("Course code")
        picture("10-setup")
        for _ in 0..<4 where !app.buttons["Delete this course"].isHittable { app.swipeUp() }
        app.buttons["Delete this course"].tap()
        XCTAssertTrue(app.alerts.buttons["Delete"].waitForExistence(timeout: 10))
        picture("11-delete-question")
        app.alerts.buttons["Delete"].tap()
        see("Welcome")
        XCTAssertFalse(text("EE-457").exists)
    }
}
