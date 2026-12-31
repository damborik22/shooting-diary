import XCTest

/// Uses the app as on the first day: it is empty, and a session is written down on the range
final class FirstDayTests: XCTestCase {
    private let app = XCUIApplication()

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    override func setUp() {
        continueAfterFailure = false
        // an iPad is used on its side
        XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
    }

    private func shot(_ name: String) {
        try? FileManager.default.createDirectory(atPath: "/tmp/shots", withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/shots/\(isPad ? "pad-" : "")run-\(name).png"))
    }

    private func tap(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), label, file: file, line: line)
        button.tap()
    }

    func testFirstSession() {
        app.launch()
        XCTAssertTrue(app.staticTexts["Deník je zatím prázdný"].waitForExistence(timeout: 20))
        shot("1-empty")
        tap("Nové sezení")
        tap("Terč")
        tap("Nekrytě ležící figura")
        shot("2-new")
        tap("Začít střílet")

        let board = app.descendants(matching: .any)["board"].firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        for spot in [(0.5, 0.5), (0.45, 0.52), (0.62, 0.5), (0.5, 0.75), (0.05, 0.95)] {
            board.coordinate(withNormalizedOffset: CGVector(dx: spot.0, dy: spot.1)).tap()
        }
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '42'")).firstMatch.waitForExistence(timeout: 5), "10 + 10 + 9 + 8 + 5")
        shot("3-drill")
        tap("Uložit a znovu")
        XCTAssertTrue(app.navigationBars["Drill 2"].waitForExistence(timeout: 5))
        tap("Mimo terč")
        tap("Zpět o ránu")
        tap("Hotovo")
        shot("4-session")
        XCTAssertTrue(app.buttons["Znovu stejný"].waitForExistence(timeout: 5), "an empty second drill goes away without a question")
        tap("Ukončit a zhodnotit")
        tap("Spokojenost 4")
        tap("Hotovo")
        XCTAssertTrue(app.buttons["Nové sezení"].waitForExistence(timeout: 5))

        // it is still there after the app is closed
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '8,40'")).firstMatch.waitForExistence(timeout: 20)
            || app.buttons.matching(NSPredicate(format: "label CONTAINS '8,40'")).firstMatch.exists)
        shot("5-home")
    }
}
