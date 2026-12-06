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

    /// Кнопка подтверждения в диалоге (ищем по идентификатору, иначе — последнюю «Удалить» на экране)
    private func confirm(_ app: XCUIApplication) {
        let byId = app.buttons["confirmDelete"]
        if byId.waitForExistence(timeout: 3) { byId.tap(); return }
        let all = app.buttons.matching(NSPredicate(format: "label == 'Удалить'"))
        XCTAssertTrue(all.firstMatch.waitForExistence(timeout: 3), "нет кнопки подтверждения")
        all.element(boundBy: all.count - 1).tap()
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
        let swipe = app.buttons["swipeDelete"]
        if swipe.waitForExistence(timeout: 3) { swipe.tap() } else { app.buttons["Удалить"].firstMatch.tap() }
        confirm(app)
        assertAlive(app, "после удаления свайпом")
        XCTAssertEqual(rows(app).count, before - 1)
    }

    func testMultiDelete() {
        let app = launch("history")
        XCTAssertTrue(rows(app).firstMatch.waitForExistence(timeout: 10))
        let before = rows(app).count
        app.buttons["Выбрать"].tap()
        rows(app).element(boundBy: 0).tap()
        rows(app).element(boundBy: 1).tap()
        let del = app.buttons["deleteSelected"]
        XCTAssertTrue(del.waitForExistence(timeout: 3))
        del.tap()
        confirm(app)
        assertAlive(app, "после удаления нескольких")
        XCTAssertEqual(rows(app).count, before - 2)
    }

    func testDeleteFromEditScreen() {
        let app = launch("edit")
        let del = app.buttons["deleteWorkout"]
        for _ in 0..<8 where !del.isHittable { app.swipeUp() }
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
