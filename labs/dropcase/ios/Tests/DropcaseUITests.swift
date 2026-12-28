import XCTest

final class DropcaseUITests: XCTestCase {
    @MainActor
    func testFirstDailyTutorial() {
        let app = XCUIApplication()
        app.launchArguments += ["-didPractice", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["daily-challenge"].waitForExistence(timeout: 15))
        app.buttons["daily-challenge"].tap()
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 4))
        attachScreen("First practice")
        app.buttons["Skip"].tap()
        XCTAssertTrue(app.staticTexts["daily-clue"].waitForExistence(timeout: 4))
    }

    @MainActor
    func testDailyRetry() {
        let app = XCUIApplication()
        app.launchArguments += ["-didPractice", "YES"]
        app.launch()
        let daily = app.buttons["daily-challenge"]
        XCTAssertTrue(daily.waitForExistence(timeout: 15))
        daily.tap()
        let field = app.descendants(matching: .any)["playing-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let first = field.label
        let clue = app.staticTexts["daily-clue"]
        XCTAssertTrue(clue.label.contains("letters"))
        let hint = clue.label
        XCTAssertGreaterThan(clue.frame.midY, field.frame.maxY)
        let bulb = app.buttons["daily-hint"]
        XCTAssertTrue(bulb.waitForExistence(timeout: 10))
        XCTAssertFalse(clue.exists)
        bulb.tap()
        XCTAssertTrue(clue.waitForExistence(timeout: 2))
        XCTAssertEqual(clue.label, hint)
        drop(field)
        app.buttons["Pause"].tap()
        let resume = app.buttons["Resume"].frame
        let restart = app.buttons["Start over"].frame
        XCTAssertGreaterThan(resume.minY, app.buttons["Words"].frame.maxY)
        XCTAssertEqual(resume.minX, app.buttons["How to play"].frame.minX, accuracy: 1)
        XCTAssertEqual(restart.maxX, app.buttons["Info"].frame.maxX, accuracy: 1)
        XCTAssertEqual(resume.midY, restart.midY, accuracy: 1)
        attachScreen("Pause actions")
        app.buttons["Start over"].tap()
        wait(field, NSPredicate(format: "label == %@", first))
        XCTAssertEqual(clue.label, hint)
    }

    @MainActor
    func testReturnHome() {
        let app = XCUIApplication()
        app.launchArguments += ["-didPractice", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 15))
        app.buttons["Play"].tap()
        app.buttons["Pause"].tap()
        app.buttons["Home"].tap()
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Resume"].exists)
        app.buttons["Home"].tap()
        app.buttons["Return home"].tap()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 4))
        app.buttons["Settings"].tap()
        app.buttons["Info"].tap()
        app.buttons["Privacy"].tap()
        XCTAssertTrue(app.staticTexts["privacy-title"].waitForExistence(timeout: 4))
    }

    @MainActor
    func testHomeSettings() {
        let app = XCUIApplication()
        app.launchArguments += ["-didPractice", "YES"]
        app.launch()
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        XCTAssertTrue(app.switches["Sound"].exists)
        XCTAssertTrue(app.switches["Haptics"].exists)
        XCTAssertFalse(app.buttons["Resume"].exists)
        let width = app.buttons["Words"].frame.width
        XCTAssertEqual(app.buttons["How to play"].frame.width, width, accuracy: 1)
        XCTAssertEqual(app.buttons["Info"].frame.width, width, accuracy: 1)
        XCTAssertGreaterThan(app.buttons["Done"].frame.minY, app.buttons["Words"].frame.maxY)
        XCTAssertEqual(app.buttons["Done"].frame.minX, app.buttons["How to play"].frame.minX, accuracy: 1)
        XCTAssertEqual(app.buttons["Done"].frame.maxX, app.buttons["Info"].frame.maxX, accuracy: 1)
        attachScreen("Home settings")
        for name in ["Words", "How to play", "Info"] {
            app.buttons[name].tap()
            app.buttons["Back"].tap()
        }
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 4))
        attachScreen("Home menu")
    }

    @MainActor
    func testRankings() {
        let app = XCUIApplication()
        app.launchArguments += ["-didPractice", "YES", "-useGameCenter", "NO"]
        app.launch()
        let link = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Rankings'")).firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 15))
        link.tap()
        XCTAssertTrue(app.buttons["Connect"].exists)
        app.buttons["Today"].tap()
        attachScreen("Daily rankings")
        let deletion = app.buttons["Delete scores"]
        wait(deletion, NSPredicate(format: "enabled == true"))
        deletion.tap()
        let keep = app.buttons["Keep scores"]
        XCTAssertTrue(keep.waitForExistence(timeout: 4))
        keep.tap()
        app.buttons["Privacy"].tap()
        XCTAssertTrue(app.staticTexts["privacy-title"].waitForExistence(timeout: 4))
        app.buttons["Done"].tap()
        app.buttons["Back"].tap()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 4))
    }

    @MainActor
    func testPosters() {
        let app = XCUIApplication()
        app.launchArguments += ["-didPractice", "YES"]
        app.launch()
        func acknowledgeIcon() {
            let ok = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["OK"].firstMatch
            if ok.waitForExistence(timeout: 2) {
                ok.tap()
                wait(ok, NSPredicate(format: "exists == false"))
                XCTAssertTrue(app.wait(for: .runningForeground, timeout: 4))
                // SpringBoard still intercepts touches during the alert dismissal.
                RunLoop.current.run(until: Date().addingTimeInterval(0.55))
            }
        }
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
        acknowledgeIcon()
        XCTAssertTrue(relief.isSelected)
        app.buttons["Words"].tap()
        app.buttons["Dictionary"].tap()
        XCTAssertTrue(app.staticTexts["JELLY"].waitForExistence(timeout: 3))
        attachScreen("Relief dictionary")
        app.buttons["Back"].tap()
        app.buttons["How to play"].tap()
        attachScreen("Help move")
        let practice = app.descendants(matching: .any)["practice-board"].firstMatch
        practice.tap()
        XCTAssertTrue(app.buttons["Move"].isSelected)
        practice.swipeRight()
        XCTAssertTrue(app.buttons["Flip"].isSelected)
        practice.tap()
        XCTAssertTrue(app.buttons["Drop"].isSelected)
        practice.swipeDown()
        XCTAssertTrue(app.buttons["Clear"].isSelected)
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
        acknowledgeIcon()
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
        acknowledgeIcon()
    }

    @MainActor
    func testFirstWordAndRestart() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-didPractice", "YES"]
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
        // The sorted collection is lazy and can extend beyond the viewport.
        let saved = app.textFields["Search saved words"]
        saved.tap()
        saved.typeText(firstWord)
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
        app.launchArguments += ["-didPractice", "YES"]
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

    #if compiler(>=6.4) && targetEnvironment(simulator)
    @MainActor
    func testFoldDuringRound() throws {
        guard let hinge = XCUIDevice.shared.hinge else { throw XCTSkip("Needs iPhone Duo") }
        // 27.1 exposes a hinge proxy, but fails both angle operations.
        guard #available(iOS 27.2, *) else { throw XCTSkip("This simulator runtime cannot drive the hinge") }
        let previous = hinge.angle
        defer { hinge.angle = previous }
        hinge.angle = 0
        let app = XCUIApplication()
        app.launchArguments += ["-didPractice", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 15))
        app.buttons["Play"].tap()
        let board = app.descendants(matching: .any)["playing-field"].firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        drop(board)
        wait(board, NSPredicate(format: "value == %@", "1 placed"))
        let outer = app.windows.firstMatch.frame.width
        attachScreen("Duo closed")
        hinge.angle = .pi
        wait(app.windows.firstMatch, NSPredicate { obj, _ in (obj as? XCUIElement)?.frame.width ?? 0 > outer + 50 })
        if app.buttons["Resume"].exists { app.buttons["Resume"].tap() }
        wait(board, NSPredicate(format: "value == %@", "1 placed"))
        attachScreen("Duo open")
        drop(board)
        wait(board, NSPredicate(format: "value == %@", "2 placed"))
        hinge.angle = 0
        wait(app.windows.firstMatch, NSPredicate { obj, _ in (obj as? XCUIElement)?.frame.width ?? 10000 < outer + 20 })
        if app.buttons["Resume"].exists { app.buttons["Resume"].tap() }
        wait(board, NSPredicate(format: "value == %@", "2 placed"))
        attachScreen("Duo closed again")
    }
    #endif

    @MainActor
    func testTabletRotationPreservesRound() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("Needs an iPad") }
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication()
        app.launchArguments += ["-didPractice", "YES"]
        app.launch()
        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        play.tap()

        let board = app.descendants(matching: .any)["playing-field"].firstMatch
        let score = app.staticTexts["game-score"]
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(score.frame.minY, board.frame.maxY)
        drop(board)
        wait(board, NSPredicate(format: "value == %@", "1 placed"))
        attachScreen("Portrait gameplay")

        XCUIDevice.shared.orientation = .landscapeLeft
        let landscapeFooter = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            score.exists && board.exists && board.frame.width > board.frame.height && score.frame.minY > board.frame.maxY
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [landscapeFooter], timeout: 8), .completed)
        XCTAssertEqual(board.value as? String, "1 placed")
        XCTAssertEqual(score.frame.minX - board.frame.minX, 24, accuracy: 1)
        XCTAssertEqual(board.frame.maxX - app.staticTexts["game-next"].frame.maxX, 24, accuracy: 1)
        XCTAssertLessThan(board.frame.maxX - app.buttons["Pause"].frame.midX, 37)
        XCTAssertGreaterThan(app.buttons["Pause"].frame.width, 48)
        attachScreen("Landscape gameplay")
        swipe(board, from: CGVector(dx: 0.12, dy: 0.35), to: CGVector(dx: 0.12, dy: 0.65))
        wait(board, NSPredicate(format: "value == %@", "2 placed"))

        app.buttons["Pause"].tap()
        let resume = app.buttons["Resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 4))
        XCTAssertTrue(resume.isHittable)
        resume.tap()
        XCTAssertTrue(board.waitForExistence(timeout: 4))
        XCTAssertEqual(board.value as? String, "2 placed")
    }

    @MainActor
    func testGameOverAndPlayAgain() {
        let app = XCUIApplication()
        app.launchArguments += ["-didPractice", "YES"]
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
        let words = app.buttons["Words"].frame
        XCTAssertGreaterThan(words.minY, app.frame.height * 0.8)
        XCTAssertEqual(words.midY, app.buttons["Rankings"].exists ? app.buttons["Rankings"].frame.midY : app.buttons["Post score"].frame.midY, accuracy: 1)
        XCTAssertGreaterThan(words.minY, app.buttons["Daily Challenge"].frame.maxY)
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
