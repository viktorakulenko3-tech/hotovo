import XCTest

// Run in Xcode on an iPhone simulator. Each launch uses an isolated temporary store.
// Real receipt OCR/camera and system document dialogs have additional manual checks.
final class HotovoUITests: XCTestCase {
    var app: XCUIApplication!
    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication(); app.launchArguments = ["--ui-testing", "-AppleLanguages", "(sk)", "-AppleLocale", "sk_SK"]
        app.launch()
    }
    func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
    func tap(_ id: String) { let b = button(id); XCTAssertTrue(b.waitForExistence(timeout: 10), id); for _ in 0..<4 { if b.isHittable { break }; app.swipeUp() }; b.tap() }
    func open(_ action: String) { tap("main.addMenu"); tap(action) }
    func fillAmount(_ value: String) { let field = app.textFields["entry.amount"]; XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText(value) }
    func chooseStore() { tap("entry.store"); app.buttons["Kaufland"].firstMatch.tap() }
    func testInvalidSaveShowsAnAlertImmediatelyAndCancelWorks() {
        open("menu.add"); tap("entry.save")
        XCTAssertTrue(app.alerts["Záznam sa neuložil"].waitForExistence(timeout: 3))
        app.alerts.buttons["OK"].tap(); tap("entry.cancel")
        XCTAssertTrue(button("main.addMenu").waitForExistence(timeout: 3))
    }
    func testSaveEditAndDelete() {
        open("menu.add"); fillAmount("12,35"); chooseStore(); tap("entry.save")
        let row = app.staticTexts["Kaufland"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10)); for _ in 0..<4 { if row.isHittable { break }; app.swipeUp() }; row.tap()
        tap("detail.edit"); tap("entry.cancel"); tap("detail.delete")
        app.buttons["Odstrániť"].firstMatch.tap()
        XCTAssertTrue(button("main.addMenu").waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Kaufland"].exists)
    }
    func testItemValidationAddAndSave() {
        app.terminate(); app.launchArguments.append("--ui-test-receipt"); app.launch()
        app.swipeUp(); tap("entry.addItem"); tap("item.save")
        XCTAssertTrue(app.alerts["Tovar sa neuložil"].waitForExistence(timeout: 3)); app.alerts.buttons["OK"].tap()
        app.textFields["item.name"].tap(); app.textFields["item.name"].typeText("Mlieko")
        app.textFields["item.total"].tap(); app.textFields["item.total"].typeText("2,50")
        tap("item.save"); tap("entry.save")
        XCTAssertTrue(app.staticTexts["Kaufland"].firstMatch.waitForExistence(timeout: 10))
    }
    func testRepeatOpensOnlyAfterPickerDismissesAndCancelsCleanly() {
        open("menu.add"); fillAmount("10"); chooseStore(); tap("entry.save")
        open("menu.repeat")
        let source = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'repeat.entry.'")).firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 5)); source.tap()
        XCTAssertTrue(button("entry.save").waitForExistence(timeout: 10)); tap("entry.cancel")
        XCTAssertTrue(button("main.addMenu").waitForExistence(timeout: 5))
    }
    func testSettingsAndMenuReopenRepeatedly() {
        for _ in 0..<3 { open("menu.settings"); tap("settings.save"); XCTAssertTrue(button("main.addMenu").waitForExistence(timeout: 10)) }
        open("menu.add"); tap("entry.cancel"); open("menu.settings"); tap("settings.cancel")
    }
    func testPhotoPickerCancellationDoesNotLeaveAppBlocked() {
        open("menu.photo")
        let cancel = app.buttons["Zrušiť"].firstMatch
        if cancel.waitForExistence(timeout: 5) { cancel.tap() }
        else if app.buttons["Cancel"].firstMatch.waitForExistence(timeout: 3) { app.buttons["Cancel"].firstMatch.tap() }
        else if app.buttons["Close"].firstMatch.waitForExistence(timeout: 3) { app.buttons["Close"].firstMatch.tap() }
        else { XCTFail("System photo picker close control was not found"); return }
        open("menu.add"); tap("entry.cancel")
    }
    func testForeignSaveHasNoConfirmationSwitch() {
        open("menu.settings"); tap("settings.defaultCurrency")
        app.buttons["CZK – Česká koruna"].firstMatch.tap()
        let rate = app.textFields["settings.czk"]; rate.tap(); rate.typeText("25")
        tap("settings.save")
        open("menu.add"); fillAmount("250"); chooseStore()
        XCTAssertFalse(app.switches["Potvrdzujem kurz pre tento dátum"].exists)
        tap("entry.save")
        XCTAssertTrue(app.staticTexts["Kaufland"].firstMatch.waitForExistence(timeout: 10))
    }
    func testInvalidSettingsShowsVisibleError() {
        open("menu.settings"); tap("settings.defaultCurrency")
        app.buttons["CZK – Česká koruna"].firstMatch.tap(); tap("settings.save")
        XCTAssertTrue(app.alerts["Nastavenia sa neuložili"].waitForExistence(timeout: 3))
        app.alerts.buttons["OK"].tap(); tap("settings.cancel")
    }
    func testTabsCategoryNavigationAndHistoryMenu() {
        app.tabBars.buttons["Kategórie"].tap()
        let food = app.staticTexts["Potraviny"].firstMatch; for _ in 0..<4 { if food.isHittable { break }; app.swipeUp() }; food.tap()
        XCTAssertTrue(app.staticTexts["Kaufland"].firstMatch.waitForExistence(timeout: 5))
        app.staticTexts["Kaufland"].firstMatch.tap()
        app.tabBars.buttons["História"].tap(); open("menu.add"); tap("entry.cancel")
        app.tabBars.buttons["Záloha"].tap()
        XCTAssertTrue(button("backup.export").waitForExistence(timeout: 5))
        XCTAssertTrue(button("backup.import").exists)
    }

    func testChartHeadingOnOverviewAndCategories() {
        XCTAssertTrue(app.staticTexts["Výdavky podľa kategórií"].firstMatch.waitForExistence(timeout: 5))
        app.tabBars.buttons["Kategórie"].tap()
        XCTAssertTrue(app.staticTexts["Výdavky podľa kategórií"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["statistics.previous"].exists)
    }

    func testManualEntryHasNoProductBlock() {
        open("menu.add"); app.swipeUp()
        XCTAssertFalse(app.buttons["entry.addItem"].exists)
        XCTAssertFalse(app.staticTexts["Tovary z nákupu"].exists)
        tap("entry.cancel")
    }
    func testStatisticsPeriodsAndNavigation() {
        app.tabBars.buttons["Kategórie"].tap()
        let periods = app.segmentedControls["statistics.period"]
        XCTAssertTrue(periods.waitForExistence(timeout: 5))
        periods.buttons["Týždeň"].tap(); tap("statistics.previous"); tap("statistics.next")
        periods.buttons["Rok"].tap(); tap("statistics.previous"); tap("statistics.current")
        periods.buttons["Mesiac"].tap()
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Dynamika výdavkov"].waitForExistence(timeout: 5))
    }

}
