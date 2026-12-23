import XCTest
@testable import Hotovo

final class HotovoTests: XCTestCase {
    func testMoneyUsesCentsAndRejectsInvalidAmounts() {
        XCTAssertEqual(Money.parse("24,31"), 2431)
        XCTAssertEqual(Money.parse("1 234,56"), 123456)
        XCTAssertEqual(Money.parse("-0,50", signed: true), -50)
        XCTAssertNil(Money.parse("-1"))
        XCTAssertNil(Money.parse("1,999"))
        XCTAssertNil(Money.parse("nan"))
        XCTAssertEqual(Money.parse(Money.input(1235)), 1235)
    }
    func testLegacyBackupMigratesWithoutInventingItems() throws {
        let json = #"{"app":"hotovo","version":1,"records":[{"id":"old","type":"expense","amount":2300,"date":"2026-10-25","category":"Potraviny","note":"Kaufland"}]}"#
        let entries = try JSONDecoder().decode(Backup.self, from: Data(json.utf8)).validated()
        XCTAssertEqual(entries.count, 1); XCTAssertEqual(entries[0].store, "Kaufland"); XCTAssertEqual(entries[0].amount, 2300); XCTAssertTrue(entries[0].items.isEmpty)
    }
    func testBackupRoundTripKeepsHierarchyAndProducts() throws {
        let record = Entry(amount: 2431, date: "2026-10-31", category: "Potraviny", store: "Kaufland", items: [ReceiptItem(name: "Mlieko", quantity: "2", unitPriceCents: 100, totalCents: 200)])
        let data = try JSONEncoder().encode(Backup(records: [record]))
        let restored = try JSONDecoder().decode(Backup.self, from: data).validated()
        XCTAssertEqual(restored, [record])
    }
    func testRejectsCorruptDuplicateAndFutureBackup() throws {
        var entry = Entry(amount: 100, date: "2026-02-31", category: "Potraviny")
        XCTAssertThrowsError(try Backup(records: [entry]).validated())
        entry.date = "2026-10-31"
        XCTAssertThrowsError(try Backup(records: [entry, entry]).validated())
        XCTAssertThrowsError(try Backup(version: 99, records: []).validated())
        entry.items = [ReceiptItem(name: "invalid", totalCents: Int.min)]
        XCTAssertFalse(entry.valid)
    }
    func testTotalsExcludeTaxAndPaymentChange() {
        let draft = ReceiptParser.parse(text: "LIDL\n03.11.2026\nNA ÚHRADU EUR 12,35\nHOTOVOST 20,00\nVYDAT 7,65\nSadzba: Základ: DPH:\nSPOLU 10,00 2,35")
        XCTAssertEqual(draft.amount, 1235); XCTAssertEqual(draft.date, "2026-11-03"); XCTAssertEqual(draft.store, "Lidl")
        XCTAssertNil(ReceiptParser.parse(text: "SPOLU:\n12,30").amount)
        XCTAssertNil(ReceiptParser.parse(text: "SPOLU 12,00\nCELKOM 15,00").amount)
        XCTAssertNil(ReceiptParser.parse(text: "Tovar 100,00\nTovar 20,00").amount)
    }
    func testKauflandColumnGeometryAndStoreInFooter() {
        func block(_ s: String, _ x: Double, _ y: Double) -> OCRBlock { OCRBlock(text: s, x: x, y: y, width: 0.2, height: 0.018) }
        let blocks = [block("NA ÚHRADU EUR", 0.1, 0.50), block("KARTA", 0.1, 0.47), block("SPOLU:", 0.1, 0.27), block("31-10-2026", 0.1, 0.85), block("Základ:", 0.5, 0.41), block("12,30", 0.5, 0.38), block("21,83", 0.5, 0.27), block("24,31", 0.82, 0.501), block("24,31", 0.82, 0.47), block("DPH:", 0.82, 0.41), block("2,48", 0.82, 0.27), block("Kaufland Card XTRA:", 0.1, 0.20)]
        let draft = ReceiptParser.parse(text: "", blocks: blocks)
        XCTAssertEqual(draft.amount, 2431); XCTAssertEqual(draft.store, "Kaufland"); XCTAssertEqual(draft.date, "2026-10-31")
    }
    func testProductsWeightQuantityAndDiscount() {
        let text = "Kaufland\n31-10-2026 20:52:50\nMlieko 2 ks 2,00 F\nRyba\n0,435 KG * 12,90 5,61 E\nZľava -1,00 F\nNA ÚHRADU EUR 6,61"
        let draft = ReceiptParser.parse(text: text)
        XCTAssertEqual(draft.items.count, 3)
        XCTAssertEqual(draft.items[0].name, "Mlieko"); XCTAssertEqual(draft.items[0].quantity, "2")
        XCTAssertEqual(draft.items[1].name, "Ryba"); XCTAssertEqual(draft.items[1].quantity, "0,435"); XCTAssertEqual(draft.items[1].unit, "kg"); XCTAssertEqual(draft.items[1].totalCents, 561)
        XCTAssertEqual(draft.items[2].totalCents, -100)
        XCTAssertEqual(draft.items.reduce(0) { $0 + $1.totalCents }, 661)
    }
    func testMissingDateAndUnknownStoreStayEmpty() {
        let draft = ReceiptParser.parse(text: "mestská časť Nové Mesto\n31.02.2026\nNA ÚHRADU EUR 24,31")
        XCTAssertNil(draft.date); XCTAssertEqual(draft.store, "")
    }
}

final class CurrencyTests: XCTestCase {
    func testCZKPurchaseToEURAndUSD() throws {
        let entry = Entry(amount: 25000, date: "2026-12-01", category: "Potraviny", currency: "CZK", unitsPerEUR: "25")
        XCTAssertTrue(entry.valid)
        XCTAssertEqual(entry.converted(to: AppSettings()), 1000)
        let usd = AppSettings(defaultCurrency: "EUR", balanceCurrency: "USD", usdPerEUR: "1.1", czkPerEUR: "25")
        XCTAssertTrue(usd.valid)
        XCTAssertEqual(entry.converted(to: usd), 1100)
        XCTAssertEqual(entry.amount, 25000)
        XCTAssertEqual(entry.unitsPerEUR, "25")
    }
    func testStoredRateDoesNotChangeWithDefaults() {
        let entry = Entry(amount: 25000, date: "2026-12-01", category: "Potraviny", currency: "CZK", unitsPerEUR: "25")
        let changedDefaults = AppSettings(defaultCurrency: "CZK", balanceCurrency: "EUR", usdPerEUR: "", czkPerEUR: "30")
        XCTAssertEqual(entry.converted(to: changedDefaults), 1000)
    }
    func testRatesRejectZeroAndInvalidAndUseDecimalRounding() {
        for bad in ["0", "-1", "nan", "inf", "1001", "0.0000001", "1.1234567", "", "1x"] { XCTAssertNil(FX.rate(bad), bad) }
        XCTAssertEqual(FX.rate("25,5"), Decimal(string: "25.5"))
        XCTAssertEqual(FX.convert(1, fromRate: 2, toRate: 1), 1)
        XCTAssertEqual(FX.convert(100, fromRate: 3, toRate: 1), 33)
        XCTAssertFalse(AppSettings(defaultCurrency: "USD").valid)
        XCTAssertFalse(AppSettings(balanceCurrency: "CZK").valid)
        XCTAssertTrue(AppSettings().valid)
    }
    func testV2MigrationDefaultsToEUR() throws {
        let text = #"{"app":"hotovo","version":2,"records":[{"id":"legacy","type":"expense","amount":2431,"date":"2026-10-31","category":"Potraviny","store":"Kaufland","note":"","items":[],"receiptText":""}]}"#
        let backup = try JSONDecoder().decode(Backup.self, from: Data(text.utf8))
        let entry = try XCTUnwrap(backup.validated().first)
        XCTAssertEqual(entry.currency, "EUR"); XCTAssertEqual(entry.unitsPerEUR, "1")
        XCTAssertEqual(entry.converted(to: AppSettings()), 2431)
    }
    func testNewBackupPreservesRatesAndSettings() throws {
        let entry = Entry(amount: 25000, date: "2026-12-01", category: "Potraviny", currency: "CZK", unitsPerEUR: "25")
        let settings = AppSettings(defaultCurrency: "CZK", balanceCurrency: "USD", usdPerEUR: "1.1", czkPerEUR: "25")
        let data = try JSONEncoder().encode(Backup(settings: settings, records: [entry]))
        let decoded = try JSONDecoder().decode(Backup.self, from: data)
        XCTAssertEqual(decoded.version, 3); XCTAssertEqual(decoded.settings, settings)
        XCTAssertEqual(try decoded.validated(), [entry])
    }
    func testRepeatCreatesIndependentDraftAndDoesNotSaveIt() {
        let original = Entry(amount: 25000, date: "2026-10-31", category: "Potraviny", store: "Kaufland", items: [ReceiptItem(name: "Mlieko", totalCents: 25000)], receiptText: "old receipt", currency: "CZK", unitsPerEUR: "25")
        var copy = original.repeated(on: "2026-12-01")
        XCTAssertNotEqual(copy.id, original.id); XCTAssertNotEqual(copy.items[0].id, original.items[0].id)
        XCTAssertEqual(copy.date, "2026-12-01"); XCTAssertEqual(original.date, "2026-10-31")
        XCTAssertEqual(copy.receiptText, ""); XCTAssertEqual(copy.currency, "CZK")
        copy.items[0].name = "Changed"
        XCTAssertEqual(original.items[0].name, "Mlieko")
    }
    func testInvalidRateBackupRejected() throws {
        var bad = Entry(amount: 100, date: "2026-12-01", category: "Potraviny", currency: "CZK", unitsPerEUR: "0")
        XCTAssertFalse(bad.valid)
        bad.unitsPerEUR = "25"; bad.currency = "GBP"; XCTAssertFalse(bad.valid)
        bad.currency = "EUR"; bad.unitsPerEUR = "25"; XCTAssertFalse(bad.valid)
        XCTAssertThrowsError(try Backup(settings: AppSettings(balanceCurrency: "USD"), records: []).validated())
    }
}

final class SaveRegressionTests: XCTestCase {
    func testForeignReceiptSavesWithStoredRateWithoutConfirmationFlag() throws {
        let source = Entry(amount: 0, date: "2026-12-07", category: "Potraviny", store: "Kaufland", currency: "CZK", unitsPerEUR: "25")
        let saved = try EntryPreparation.prepare(source, amountText: "250,00", date: Day.date("2026-12-07")!, dateConfirmed: true, rateText: "25")
        XCTAssertEqual(saved.amount, 25000); XCTAssertEqual(saved.unitsPerEUR, "25"); XCTAssertTrue(saved.valid)
        XCTAssertEqual(saved.converted(to: AppSettings()), 1000)
    }
    func testInvalidAmountAndMissingRateAreSpecificErrors() {
        let source = Entry(amount: 0, date: "2026-12-07", category: "Potraviny", store: "Lidl", currency: "USD")
        XCTAssertThrowsError(try EntryPreparation.prepare(source, amountText: "", date: Date(), dateConfirmed: true, rateText: "1.1")) { XCTAssertTrue($0.localizedDescription.contains("sumu")) }
        XCTAssertThrowsError(try EntryPreparation.prepare(source, amountText: "10", date: Date(), dateConfirmed: true, rateText: "")) { XCTAssertTrue($0.localizedDescription.contains("kurz")) }
    }
    func testMissingStoreAndDateProduceActionableErrors() {
        let source = Entry(amount: 0, date: "2026-12-07", category: "Potraviny")
        XCTAssertThrowsError(try EntryPreparation.prepare(source, amountText: "10", date: Date(), dateConfirmed: true, rateText: "1")) { XCTAssertTrue($0.localizedDescription.contains("Obchody")) }
        XCTAssertThrowsError(try EntryPreparation.prepare(source, amountText: "10", date: Date(), dateConfirmed: false, rateText: "1")) { XCTAssertTrue($0.localizedDescription.contains("dátum")) }
    }
    func testInvalidRecognizedItemIdentifiesTheBadRow() {
        let source = Entry(amount: 100, date: "2026-12-07", category: "Potraviny", store: "Tesco", items: [ReceiptItem(name: "Broken", quantity: "abc", totalCents: 100)])
        XCTAssertThrowsError(try EntryPreparation.prepare(source, amountText: "1", date: Date(), dateConfirmed: true, rateText: "1")) {
            XCTAssertTrue($0.localizedDescription.contains("č. 1")); XCTAssertTrue($0.localizedDescription.contains("Broken"))
        }
    }
    func testChangingIncomeTypeDropsReceiptProductsAndStore() throws {
        let source = Entry(type: "income", amount: 0, date: "2026-12-07", category: "Výplata", store: "Old", items: [ReceiptItem(name: "old", totalCents: 100)], receiptText: "old")
        let entry = try EntryPreparation.prepare(source, amountText: "1000", date: Date(), dateConfirmed: true, rateText: "")
        XCTAssertEqual(entry.amount, 100000); XCTAssertEqual(entry.unitsPerEUR, "1"); XCTAssertTrue(entry.items.isEmpty); XCTAssertTrue(entry.store.isEmpty)
    }
    func testUnicodeMinusDiscountIsAccepted() { XCTAssertEqual(Money.parse("−2,50", signed: true), -250) }
}
final class StorageRegressionTests: XCTestCase {
    private func temporaryFile() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("hotovo-native-v2.json") }
    @MainActor func testSaveUpdateDeleteAndReload() async throws {
        let url = temporaryFile(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = FinanceStore(fileURL: url)
        var entry = Entry(amount: 1000, date: "2026-12-07", category: "Potraviny", store: "Lidl")
        try await store.save(entry); XCTAssertEqual(store.records.count, 1); XCTAssertFalse(store.isWriting)
        entry.amount = 2000; try await store.save(entry); XCTAssertEqual(store.records.count, 1)
        let loaded = FinanceStore(fileURL: url); XCTAssertEqual(loaded.records.first?.amount, 2000)
        try await store.delete(entry.id); XCTAssertTrue(store.records.isEmpty)
        XCTAssertTrue(FinanceStore(fileURL: url).records.isEmpty)
    }
    @MainActor func testExportImportAndCancelAreIndependentOfLiveData() async throws {
        let url = temporaryFile(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = FinanceStore(fileURL: url)
        let entry = Entry(amount: 25000, date: "2026-12-07", category: "Potraviny", currency: "CZK", unitsPerEUR: "25")
        try await store.save(entry)
        let settings = AppSettings(defaultCurrency: "CZK", balanceCurrency: "USD", usdPerEUR: "1.1", czkPerEUR: "25")
        try await store.updateSettings(settings)
        let data = try await store.backupData(); let backup = try JSONDecoder().decode(Backup.self, from: data)
        XCTAssertEqual(backup.settings, settings); XCTAssertEqual(try backup.validated(), [entry])
        try await store.delete(entry.id)
        // Merely reading an import must not replace records before user confirmation.
        let sourceURL = url.deletingLastPathComponent().appendingPathComponent("import.json"); try data.write(to: sourceURL)
        let pending = try await store.importData(sourceURL); XCTAssertTrue(store.records.isEmpty)
        try await store.restore(pending); XCTAssertEqual(store.records, [entry]); XCTAssertEqual(store.settings, settings)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.deletingLastPathComponent().appendingPathComponent("hotovo-previous.json").path))
    }
    @MainActor func testFailedWriteKeepsRecordsAndResetsBusyFlag() async throws {
        let folder = temporaryFile().deletingLastPathComponent(); defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("data.json"); let store = FinanceStore(fileURL: url)
        // Replace the parent directory with a regular file, so a real filesystem write fails.
        try FileManager.default.removeItem(at: folder); try Data("block".utf8).write(to: folder)
        do { try await store.save(Entry(amount: 100, date: "2026-12-07", category: "Ostatné")); XCTFail("Expected write failure") } catch {}
        XCTAssertTrue(store.records.isEmpty); XCTAssertFalse(store.isWriting)
    }
    @MainActor func testUnreadableStoreIsNeverSilentlyReplaced() async throws {
        let url = temporaryFile(); defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = Data("not a backup".utf8); try original.write(to: url)
        let store = FinanceStore(fileURL: url)
        do { try await store.save(Entry(amount: 100, date: "2026-12-07", category: "Ostatné")); XCTFail("Expected load guard") } catch {}
        XCTAssertEqual(try Data(contentsOf: url), original)
        let exported = try await store.backupData(); XCTAssertEqual(exported, original)
    }
}

final class ExpenseChartTests: XCTestCase {
    func testEmptyAndIncomeOnlyChartsStayEmpty() {
        XCTAssertTrue(ExpenseBreakdown.make([], settings: AppSettings()).isEmpty)
        let income = Entry(type: "income", amount: 10000, date: "2026-12-07", category: "Výplata")
        XCTAssertTrue(ExpenseBreakdown.make([income], settings: AppSettings()).isEmpty)
    }
    func testCategorySumsAndStableOrder() {
        let entries = [Entry(amount: 1000, date: "2026-12-07", category: "Bývanie"), Entry(amount: 1500, date: "2026-12-07", category: "Potraviny"), Entry(amount: 500, date: "2026-12-07", category: "Potraviny")]
        let parts = ExpenseBreakdown.make(entries, settings: AppSettings())
        XCTAssertEqual(parts.map(\.category), ["Potraviny", "Bývanie"])
        XCTAssertEqual(parts.map(\.cents), [2000, 1000])
    }
    func testMixedCurrenciesMatchBalanceConversion() {
        let records = [Entry(amount: 25000, date: "2026-12-07", category: "Potraviny", currency: "CZK", unitsPerEUR: "25"), Entry(amount: 1100, date: "2026-12-07", category: "Doprava", currency: "USD", unitsPerEUR: "1.1")]
        let settings = AppSettings(defaultCurrency: "EUR", balanceCurrency: "USD", usdPerEUR: "1.1", czkPerEUR: "25")
        let parts = ExpenseBreakdown.make(records, settings: settings)
        XCTAssertEqual(parts.map(\.cents), [1100, 1100])
        XCTAssertEqual(parts.reduce(0) { $0 + $1.cents }, records.reduce(0) { $0 + $1.converted(to: settings) })
    }
    func testSelectedMonthDoesNotIncludeOtherMonths() {
        let records = [Entry(amount: 1000, date: "2026-11-07", category: "Potraviny"), Entry(amount: 2000, date: "2026-12-07", category: "Potraviny")]
        let current = records.filter { $0.date.hasPrefix("2026-12") }
        XCTAssertEqual(ExpenseBreakdown.make(current, settings: AppSettings()).first?.cents, 2000)
        XCTAssertEqual(ExpenseBreakdown.make(records, settings: AppSettings()).first?.cents, 3000)
    }
    func testAmountsRoundingToZeroDoNotCreateFakeSegments() {
        let tiny = Entry(amount: 1, date: "2026-12-07", category: "Potraviny", currency: "CZK", unitsPerEUR: "25")
        XCTAssertTrue(ExpenseBreakdown.make([tiny], settings: AppSettings()).isEmpty)
    }
}

final class StatisticsTests: XCTestCase {
    private func date(_ s: String) -> Date { Day.date(s)! }
    func testWeekStartsMondayAndExcludesFollowingMonday() {
        let range = SpendingStatistics.interval(.week, around: date("2026-12-09"))
        XCTAssertEqual(Day.string(range.start), "2026-12-07")
        XCTAssertEqual(Day.string(range.end), "2026-12-14")
        let records = [Entry(amount: 100, date: "2026-12-06", category: "Potraviny"), Entry(amount: 200, date: "2026-12-07", category: "Potraviny"), Entry(amount: 300, date: "2026-12-13", category: "Potraviny"), Entry(amount: 400, date: "2026-12-14", category: "Potraviny")]
        XCTAssertEqual(SpendingStatistics.records(records, interval: range).map(\.amount), [200, 300])
    }
    func testMonthLeapDayAndZeroBuckets() {
        XCTAssertEqual(SpendingStatistics.buckets([], settings: AppSettings(), period: .month, around: date("2024-02-20")).count, 29)
        XCTAssertEqual(SpendingStatistics.buckets([], settings: AppSettings(), period: .month, around: date("2026-02-20")).count, 28)
        XCTAssertEqual(SpendingStatistics.buckets([], settings: AppSettings(), period: .week, around: date("2026-12-07")).count, 7)
        XCTAssertEqual(SpendingStatistics.buckets([], settings: AppSettings(), period: .year, around: date("2026-12-07")).count, 12)
    }
    func testMovingFromMonthEndDoesNotSkipFebruary() {
        let feb = SpendingStatistics.move(date("2026-01-31"), period: .month, by: 1)
        XCTAssertEqual(Day.string(feb), "2026-02-01")
        let march = SpendingStatistics.move(feb, period: .month, by: 1)
        XCTAssertEqual(Day.string(march), "2026-03-01")
    }
    func testYearAndWeekAcrossYearBoundary() {
        let week = SpendingStatistics.interval(.week, around: date("2027-01-01"))
        XCTAssertEqual(Day.string(week.start), "2026-12-28"); XCTAssertEqual(Day.string(week.end), "2027-01-04")
        let year = SpendingStatistics.interval(.year, around: date("2026-12-31"))
        XCTAssertEqual(Day.string(year.start), "2026-01-01"); XCTAssertEqual(Day.string(year.end), "2027-01-01")
    }
    func testMixedCurrenciesTrendAndPieHaveSameTotal() {
        let entries = [Entry(amount: 25000, date: "2026-12-01", category: "Potraviny", currency: "CZK", unitsPerEUR: "25"), Entry(amount: 1100, date: "2026-12-31", category: "Doprava", currency: "USD", unitsPerEUR: "1.1"), Entry(type: "income", amount: 100000, date: "2026-12-01", category: "Výplata"), Entry(amount: 7000, date: "2027-01-01", category: "Zdravie")]
        let buckets = SpendingStatistics.buckets(entries, settings: AppSettings(), period: .month, around: date("2026-12-10"))
        XCTAssertEqual(buckets.count, 31); XCTAssertEqual(buckets.first?.cents, 1000); XCTAssertEqual(buckets.last?.cents, 1000)
        let selected = SpendingStatistics.records(entries, interval: SpendingStatistics.interval(.month, around: date("2026-12-10")))
        XCTAssertEqual(buckets.reduce(0) { $0 + $1.cents }, ExpenseBreakdown.make(selected, settings: AppSettings()).reduce(0) { $0 + $1.cents })
    }
    func testYearGroupsMonthsWithoutSkippingEmptyMonths() {
        let records = [Entry(amount: 100, date: "2026-01-01", category: "Potraviny"), Entry(amount: 200, date: "2026-01-31", category: "Potraviny"), Entry(amount: 400, date: "2026-12-31", category: "Potraviny")]
        let buckets = SpendingStatistics.buckets(records, settings: AppSettings(), period: .year, around: date("2026-08-01"))
        XCTAssertEqual(buckets.count, 12); XCTAssertEqual(buckets[0].cents, 300); XCTAssertEqual(buckets[1].cents, 0); XCTAssertEqual(buckets[11].cents, 400)
    }
}

final class WidgetSnapshotTests: XCTestCase {
    func testMonthlySumsCountsAndFX() {
        let records = [Entry(amount: 25000, date: "2026-12-01", category: "Potraviny", currency: "CZK", unitsPerEUR: "25"), Entry(type: "income", amount: 11000, date: "2026-12-02", category: "Výplata", currency: "USD", unitsPerEUR: "1.1"), Entry(amount: 300, date: "2026-11-30", category: "Potraviny")]
        let snapshot = WidgetSnapshotBuilder.make(records: records, settings: AppSettings())
        let december = snapshot.month(at: Day.date("2026-12-15")!)
        XCTAssertEqual(december.expenseCents, 1000); XCTAssertEqual(december.incomeCents, 10000)
        XCTAssertEqual(december.expenseCount, 1); XCTAssertEqual(december.incomeCount, 1)
        XCTAssertEqual(snapshot.month(at: Day.date("2026-11-01")!).expenseCents, 300)
    }
    func testEmptyAndMonthRolloverNeverReuseOldTotals() throws {
        let snapshot = WidgetSnapshotBuilder.make(records: [Entry(amount: 100, date: "2026-12-31", category: "Potraviny")], settings: AppSettings())
        XCTAssertEqual(snapshot.month(at: Day.date("2027-01-01")!).expenseCents, 0)
        let data = try JSONEncoder().encode(snapshot)
        XCTAssertEqual(try JSONDecoder().decode(WidgetSnapshot.self, from: data), snapshot)
        XCTAssertTrue(snapshot.valid)
    }
    func testDeletingAndChangingBalanceCurrencyReflectInSnapshot() {
        let settings = AppSettings(defaultCurrency: "EUR", balanceCurrency: "CZK", usdPerEUR: "", czkPerEUR: "25")
        let entry = Entry(amount: 1000, date: "2026-12-01", category: "Potraviny")
        let snapshot = WidgetSnapshotBuilder.make(records: [entry], settings: settings)
        XCTAssertEqual(snapshot.currency, "CZK"); XCTAssertEqual(snapshot.months[0].expenseCents, 25000)
        XCTAssertTrue(WidgetSnapshotBuilder.make(records: [], settings: settings).months.isEmpty)
    }
}
