import XCTest

final class LettrixUITests: XCTestCase {
    @MainActor
    func testPosters() {
        let app = XCUIApplication()
        app.launch()
        let relief = app.buttons["Relief poster"]
        let punch = app.buttons["Punch poster"]
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 15))
        app.buttons["Play"].tap()
        XCTAssertFalse(relief.exists)
        XCTAssertFalse(app.buttons["How to play"].exists)
        app.buttons["Pause"].tap()
        for name in ["Sound", "Haptics"] {
            let toggle = app.switches[name]
            XCTAssertTrue(toggle.exists)
            let initial = toggle.value as? String
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
            XCTAssertNotEqual(toggle.value as? String, initial)
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
            XCTAssertEqual(toggle.value as? String, initial)
        }
        attachScreen("Gloss pause menu")
        app.buttons["Words"].tap()
        app.buttons["Dictionary"].tap()
        let search = app.textFields["Search the dictionary"]
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.tap()
        search.typeText("lust")
        XCTAssertTrue(app.staticTexts["LUST"].waitForExistence(timeout: 4))
        attachScreen("Search words")
        app.buttons["Sources"].tap()
        app.buttons["Back"].tap()
        app.buttons["Back"].tap()
        relief.tap()
        XCTAssertTrue(relief.isSelected)
        app.buttons["Words"].tap()
        app.buttons["Dictionary"].tap()
        XCTAssertTrue(app.staticTexts["JELLY"].waitForExistence(timeout: 3))
        attachScreen("Relief dictionary")
        app.buttons["Back"].tap()
        app.buttons["How to play"].tap()
        attachScreen("Help move")
        for tab in ["Flip", "Drop", "Clear"] {
            app.buttons[tab].tap()
            XCTAssertTrue(app.buttons[tab].isSelected)
        }
        attachScreen("Help clear")
        app.buttons["Got it"].tap()
        app.buttons["Info"].tap()
        attachScreen("Info points")
        app.buttons["Bonuses"].tap()
        XCTAssertTrue(app.staticTexts["Chain reactions"].exists)
        app.buttons["Levels"].tap()
        XCTAssertTrue(app.staticTexts["Picking up speed"].exists)
        app.buttons["Back"].tap()
        app.buttons["Resume"].tap()
        let board = app.descendants(matching: .any)["playing-field"].firstMatch
        drop(board)
        wait(board, NSPredicate(format: "value == %@", "1 placed"))
        attachScreen("Relief board")
        app.buttons["Pause"].tap()
        punch.tap()
        XCTAssertTrue(punch.isSelected)
        attachScreen("Pause controls")
        app.buttons["Resume"].tap()
        XCTAssertEqual(board.value as? String, "1 placed")
        attachScreen("Punch board")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 15))
        app.buttons["Play"].tap()
        app.buttons["Pause"].tap()
        XCTAssertTrue(punch.isSelected)
        app.buttons["Gloss poster"].tap()
    }

    @MainActor
    func testFirstWordAndRestart() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-traceFrames")
        app.launch()
        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 15), app.debugDescription)
        attachScreen("Gloss splash")
        play.tap()

        let board = app.descendants(matching: .any)["playing-field"].firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["flip"].exists)
        let first = board.label
        let center = board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.tap()
        wait(board, NSPredicate(format: "label != %@", first))
        for _ in 0..<3 { center.tap() }
        wait(board, NSPredicate(format: "label == %@", first))

        XCTAssertFalse(app.buttons["Drop"].exists)
        XCTAssertFalse(app.buttons["Move left"].exists)
        XCTAssertFalse(app.buttons["Move right"].exists)
        for column in 0...2 {
            wait(board, NSPredicate(format: "label BEGINSWITH %@", "Falling "))
            for _ in 0..<column { swipe(board, from: CGVector(dx: 0.22, dy: 0.4), to: CGVector(dx: 0.78, dy: 0.4)) }
            drop(board)
            if column < 2 {
                wait(board, NSPredicate(format: "value == %@", "\(column + 1) placed"))
            }
        }

        let score = app.staticTexts["game-score"]
        wait(score, NSPredicate(format: "label != %@", "Score 0"))
        XCTAssertTrue(app.staticTexts["word-meaning"].waitForExistence(timeout: 3))
        let firstWord = String(app.staticTexts["word-meaning"].label.prefix(3))
        attachScreen("Gloss after the first word")

        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 3))
        app.buttons["Words"].tap()
        XCTAssertTrue(app.buttons["This round"].exists)
        XCTAssertTrue(app.staticTexts[firstWord].waitForExistence(timeout: 2))
        attachScreen("Words this round")
        app.buttons["Collection"].tap()
        XCTAssertTrue(app.staticTexts[firstWord].waitForExistence(timeout: 2))
        app.buttons["Back"].tap()
        app.buttons["Resume"].tap()
        XCTAssertTrue(board.waitForExistence(timeout: 3))

        app.buttons["Pause"].tap()
        app.buttons["Start over"].tap()
        wait(score, NSPredicate(format: "label == %@", "Score 0"))
        attachScreen("Gloss new board")
    }

    @MainActor
    func testPlayfieldGestures() {
        let app = XCUIApplication()
        app.launch()
        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        play.tap()

        let board = app.descendants(matching: .any)["playing-field"].firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 3))
        let originalLetter = board.label
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.48)).tap()
        XCTAssertNotEqual(board.label, originalLetter)
        XCTAssertTrue(board.label.hasSuffix("column 3"))

        let farRight = board.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.50))
        let farLeft = board.coordinate(withNormalizedOffset: CGVector(dx: 0.14, dy: 0.51))
        farRight.press(forDuration: 0.06, thenDragTo: farLeft, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(board.label.hasSuffix("column 2"), board.label)

        let downStart = board.coordinate(withNormalizedOffset: CGVector(dx: 0.63, dy: 0.33))
        let downEnd = board.coordinate(withNormalizedOffset: CGVector(dx: 0.79, dy: 0.65))
        downStart.press(forDuration: 0.06, thenDragTo: downEnd, withVelocity: .fast, thenHoldForDuration: 0)
        wait(board, NSPredicate(format: "value == %@", "1 placed"))
        attachScreen("Swipe drop stays in column two")
    }

    @MainActor
    func testGameOverAndPlayAgain() {
        let app = XCUIApplication()
        app.launch()
        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        play.tap()

        let board = app.descendants(matching: .any)["playing-field"].firstMatch
        let again = app.buttons["Play again"]
        for _ in 0..<40 {
            if again.exists { break }
            if board.exists { drop(board) }
        }
        XCTAssertTrue(again.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Game over"].exists)
        attachScreen("Gloss game over")
        again.tap()
        wait(app.staticTexts["game-score"], NSPredicate(format: "label == %@", "Score 0"))
    }

    private func swipe(_ board: XCUIElement, from: CGVector, to: CGVector) {
        board.coordinate(withNormalizedOffset: from).press(forDuration: 0.06,
            thenDragTo: board.coordinate(withNormalizedOffset: to), withVelocity: .fast, thenHoldForDuration: 0)
    }

    private func drop(_ board: XCUIElement) {
        swipe(board, from: CGVector(dx: 0.5, dy: 0.35), to: CGVector(dx: 0.5, dy: 0.65))
    }

    private func wait(_ element: XCUIElement, _ predicate: NSPredicate) {
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 6), .completed, element.debugDescription)
    }

    private func attachScreen(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
