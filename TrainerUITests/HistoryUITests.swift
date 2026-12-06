import XCTest

/// Нажимает реальные кнопки в симуляторе: ловит падения интерфейса, которые юнит-тесты не видят
final class HistoryUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ screen: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-demo", "-screen", screen]
        app.launch()
        return app
    }

    private func rows(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "historyRow")
    }

    /// Кнопка подтверждения в диалоге: первая нажимаемая с нашим id, иначе — последняя «Удалить»
    private func confirm(_ app: XCUIApplication) {
        let byId = app.buttons.matching(identifier: "confirmDelete")
        let byLabel = app.buttons.matching(NSPredicate(format: "label == 'Удалить'"))
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            for q in [byId, byLabel] {
                for i in stride(from: q.count - 1, through: 0, by: -1) {
                    let b = q.element(boundBy: i)
                    if b.exists && b.isHittable { b.tap(); return }
                }
            }
            usleep(200_000)
        }
        print(app.debugDescription)
        XCTFail("нет кнопки подтверждения")
    }

    private func assertAlive(_ app: XCUIApplication, _ msg: String) {
        sleep(2)
        XCTAssertEqual(app.state, .runningForeground, "приложение упало: \(msg)")
    }

    func testSwipeDelete() {
        let app = launch("history")
        let first = rows(app).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        let before = rows(app).count
        first.swipeLeft()
        let swipe = app.buttons["swipeDelete"].firstMatch
        if swipe.waitForExistence(timeout: 3) { swipe.tap() } else { app.buttons["Удалить"].firstMatch.tap() }
        confirm(app)
        XCTAssertTrue(app.staticTexts["Удалено: 1"].waitForExistence(timeout: 4), "удаление прошло")
        assertAlive(app, "после удаления свайпом")
        XCTAssertGreaterThan(before, 0)
    }

    func testMultiDelete() {
        let app = launch("history")
        XCTAssertTrue(rows(app).firstMatch.waitForExistence(timeout: 10))
        let before = rows(app).count
        app.buttons["Выбрать"].tap()
        rows(app).element(boundBy: 0).tap()
        rows(app).element(boundBy: 1).tap()
        let del = app.buttons["deleteSelected"].firstMatch
        XCTAssertTrue(del.waitForExistence(timeout: 3))
        if !del.isEnabled { print(app.debugDescription) }
        XCTAssertTrue(del.isEnabled, "строки не выбрались")
        del.tap()
        confirm(app)
        XCTAssertTrue(app.staticTexts["Удалено: 2"].waitForExistence(timeout: 4), "удалились обе")
        assertAlive(app, "после удаления нескольких")
        XCTAssertGreaterThan(before, 1)
    }

    func testDeleteFromEditScreen() {
        let app = launch("edit")
        let del = app.buttons["deleteWorkout"].firstMatch
        XCTAssertTrue(app.buttons["Лёгкая"].waitForExistence(timeout: 10))
        // кнопка в самом низу списка: листаем, пока её рамка не окажется на экране
        let screen = app.windows.firstMatch.frame
        for _ in 0..<12 {
            if del.exists, !del.frame.isEmpty, screen.contains(del.frame) { break }
            app.swipeUp()
        }
        XCTAssertTrue(del.waitForExistence(timeout: 5))
        del.tap()
        confirm(app)
        assertAlive(app, "после удаления из экрана тренировки")
        XCTAssertTrue(rows(app).firstMatch.waitForExistence(timeout: 5), "вернулись в список истории")
    }

    func testEditSetAndChangePeriod() {
        let app = launch("edit")
        let light = app.buttons["Лёгкая"]
        XCTAssertTrue(light.waitForExistence(timeout: 10))
        light.tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("5")
        app.swipeDown()
        assertAlive(app, "после правки подхода и смены периода")
    }
}
